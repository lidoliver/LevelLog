-- LevelingJournal: Index
-- One pass over QuestieDB after login builds the lookups QuestieDB doesn't have:
--   * which quests belong to each zone (subzones folded into their zone)
--   * how many enemies of each level live in each zone (weighted by spawn points)
--   * which quests a quest leads to (QuestieDB only stores the other direction)
-- The pass runs a little every frame so the game doesn't freeze, and is rebuilt each
-- session (a few seconds), so it can never go stale after a QuestieDB update.
-- Original code.

local _, ns = ...

local Index = {}
ns.Index = Index

Index.ready = false
Index.progress = 0
Index.zones = {}      -- [areaId] = { quests = {ids}, mobs = {[level] = weight}, mobWeight, eliteWeight }
Index.followers = {}  -- [questId] = { questIds that need it, are its next step, or it leads to }
Index.chainPrev = {}  -- [questId] = { questIds whose nextQuestInChain is this one }

-- Milliseconds of work per frame. Low enough to be invisible next to a 60 fps frame (16 ms).
local FRAME_BUDGET_MS = 6
-- A mob with hundreds of spawn points shouldn't drown out the rest of a zone.
local MAX_SPAWN_WEIGHT = 30

local min = math.min

local function Zone(areaId)
    local zone = Index.zones[areaId]
    if not zone then
        zone = { quests = {}, mobs = {}, mobWeight = 0, eliteWeight = 0 }
        Index.zones[areaId] = zone
    end
    return zone
end

local function AddLink(map, from, to)
    if not from or not to or from == to then return end
    local list = map[from]
    if not list then
        list = {}
        map[from] = list
    end
    for _, v in ipairs(list) do
        if v == to then return end
    end
    list[#list + 1] = to
end

local function IndexQuest(Source, Quest, questId)
    local zoneOrSort = Quest.zoneOrSort(questId)
    -- Negative values are quest categories (class, profession, holiday), not places.
    if zoneOrSort and zoneOrSort > 0 then
        local quests = Zone(Source.ParentZone(zoneOrSort)).quests
        quests[#quests + 1] = questId
    end
    for _, pre in ipairs(Quest.preQuestSingle(questId) or {}) do
        AddLink(Index.followers, pre, questId)
    end
    for _, pre in ipairs(Quest.preQuestGroup(questId) or {}) do
        AddLink(Index.followers, pre, questId)
    end
    local nextId = Quest.nextQuestInChain(questId)
    if nextId and nextId > 0 then
        AddLink(Index.followers, questId, nextId)
        AddLink(Index.chainPrev, nextId, questId)
    end
    local leadsTo = Quest.breadcrumbForQuestId(questId)
    if leadsTo and leadsTo > 0 then
        AddLink(Index.followers, questId, leadsTo)
    end
end

local function IndexNpc(Source, Npc, npcId)
    -- rank 0 normal, 1 elite. Rares (2, 4) and bosses (3) aren't what you level on.
    local rank = Npc.rank(npcId) or 0
    if rank > 1 then return end
    if not Source.IsEnemy(npcId) then return end
    local lo, hi = Npc.minLevel(npcId), Npc.maxLevel(npcId)
    if not lo or not hi or hi <= 1 then return end -- level 1 = critters and dummies
    local spawns = Npc.spawns(npcId)
    if not spawns then return end
    local span = hi - lo + 1
    for areaId, points in pairs(spawns) do
        local zone = Zone(Source.ParentZone(areaId))
        local weight = min(#points, MAX_SPAWN_WEIGHT)
        if weight > 0 then
            local per = weight / span
            for level = lo, hi do
                zone.mobs[level] = (zone.mobs[level] or 0) + per
            end
            zone.mobWeight = zone.mobWeight + weight
            if rank == 1 then zone.eliteWeight = zone.eliteWeight + weight end
        end
    end
end

---The whole build as a coroutine body. `yield` is called with progress 0-1 when it may pause.
local function Build(yield)
    local Source = ns.Source
    local Quest, Npc = Source.Quest, Source.Npc
    local questIds = Quest.GetAllIds()
    local npcIds = Npc.GetAllIds()
    local total = #questIds + #npcIds
    local done = 0

    for _, questId in ipairs(questIds) do
        IndexQuest(Source, Quest, questId)
        done = done + 1
        yield(done / total)
    end
    for _, npcId in ipairs(npcIds) do
        IndexNpc(Source, Npc, npcId)
        done = done + 1
        yield(done / total)
    end

    -- Quests in each zone, lowest level first.
    for _, zone in pairs(Index.zones) do
        table.sort(zone.quests, function(a, b)
            local la, lb = Quest.questLevel(a) or 0, Quest.questLevel(b) or 0
            if la ~= lb then return la < lb end
            return a < b
        end)
    end
end

---Start building in the background. `sync` builds immediately (used by the offline tests).
---@param sync boolean?
function Index.Start(sync)
    Index.ready, Index.progress = false, 0
    Index.zones, Index.followers, Index.chainPrev = {}, {}, {}

    if sync then
        Build(function() end)
        Index.ready, Index.progress = true, 1
        ns.Fire("LZ_INDEX_READY")
        return
    end

    local now = debugprofilestop
    local sliceStart = 0
    local routine = coroutine.create(function()
        Build(function(progress)
            if now() - sliceStart > FRAME_BUDGET_MS then
                Index.progress = progress
                coroutine.yield()
            end
        end)
    end)

    local driver = CreateFrame("Frame")
    driver:SetScript("OnUpdate", function(self)
        sliceStart = now()
        local ok, err = coroutine.resume(routine)
        if not ok then
            self:SetScript("OnUpdate", nil)
            ns.Print("|cffff6060index failed:|r " .. tostring(err))
            return
        end
        ns.Fire("LZ_INDEX_PROGRESS", Index.progress)
        if coroutine.status(routine) == "dead" then
            self:SetScript("OnUpdate", nil)
            Index.ready, Index.progress = true, 1
            ns.Fire("LZ_INDEX_READY")
        end
    end)
end

---Enemy levels in a zone: the 10th, 50th and 90th percentile by spawn weight, and the
---share of elites. Nil when we know no enemies there.
---@param areaId number
---@return table? band { low, median, high, eliteShare }
function Index.MobBand(areaId)
    local zone = Index.zones[areaId]
    if not zone or zone.mobWeight <= 0 then return nil end
    if zone.band then return zone.band end

    local levels = {}
    for level in pairs(zone.mobs) do levels[#levels + 1] = level end
    table.sort(levels)
    local total, running = 0, 0
    for _, level in ipairs(levels) do total = total + zone.mobs[level] end
    local low, median, high
    for _, level in ipairs(levels) do
        running = running + zone.mobs[level]
        if not low and running >= total * 0.10 then low = level end
        if not median and running >= total * 0.50 then median = level end
        if not high and running >= total * 0.90 then high = level end
    end
    zone.band = {
        low = low, median = median, high = high,
        eliteShare = zone.eliteWeight / zone.mobWeight,
    }
    return zone.band
end

---Quests that come after `questId` (need it, follow it, or it leads to).
---@param questId number
---@return number[]
function Index.Followers(questId)
    return Index.followers[questId] or {}
end

---Quests that come before `questId`: required ones first, then lead-ins.
---@param questId number
---@return number[] required  all must be done (group) -- see Chains for "any of"
---@return number[] anyOf     at least one must be done
---@return number[] optional  breadcrumbs that lead here, never required
function Index.Predecessors(questId)
    local Quest = ns.Source.Quest
    local anyOf = {}
    for _, id in ipairs(Quest.preQuestSingle(questId) or {}) do anyOf[#anyOf + 1] = id end
    -- A quest whose "next in chain" is this one is effectively required, but QuestieDB
    -- doesn't always list it as a prerequisite, so treat it as "any of".
    for _, id in ipairs(Index.chainPrev[questId] or {}) do
        local known = false
        for _, v in ipairs(anyOf) do if v == id then known = true end end
        if not known then anyOf[#anyOf + 1] = id end
    end
    return Quest.preQuestGroup(questId) or {}, anyOf, Quest.breadcrumbs(questId) or {}
end
