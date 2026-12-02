-- LevelingJournal: Quests
-- Everything the UI shows about one quest: level, XP, kills, difficulty, status.
-- Facts that don't depend on your level are cached per quest; the rest is worked out
-- for whatever level you're planning for.
-- Original code.

local _, ns = ...

local Quests = {}
ns.Quests = Quests

local floor, max, min, ceil = math.floor, math.max, math.min, math.ceil

-- When the objective text has no number for an objective, assume this many kills/items.
local DEFAULT_OBJECTIVE_COUNT = 8
-- Item objective with no known drop chance: assume each item takes this many kills.
local KILLS_PER_ITEM_GUESS = 1.5
-- Below this drop chance an item is a "rare drop": you find it, buy it or skip the quest, you
-- don't farm it. Rare drops are shown but not counted in kills, XP or time.
local RARE_DROP_CHANCE = 0.05
-- Even common drops: don't let one objective turn into more than this many kills.
local MAX_KILLS_PER_OBJECTIVE = 150

local static = {} -- [questId] = facts that never change

---Escape Lua pattern characters in a name.
local function Literal(text)
    return (text:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"))
end

-- Counts written as words ("Bring five Centipaar insect parts"). English only: QuestieDB's
-- objective text is English unless a translation is loaded, and then we fall back to digits.
local NUMBER_WORDS = {
    one = 1, two = 2, three = 3, four = 4, five = 5, six = 6, seven = 7, eight = 8, nine = 9,
    ten = 10, eleven = 11, twelve = 12, thirteen = 13, fourteen = 14, fifteen = 15, sixteen = 16,
    seventeen = 17, eighteen = 18, nineteen = 19, twenty = 20, thirty = 30, forty = 40, fifty = 50,
    dozen = 12,
}

---A count token: digits (1-100) or a number word.
local function ToCount(token)
    local n = tonumber(token) or NUMBER_WORDS[token:lower()]
    if n and n >= 1 and n <= 100 then return n end
    return nil
end

---The number written just before `name` in the objective text, e.g. "Bring 8 Painted Gnoll
---Armbands" -> 8 for "Painted Gnoll Armband". Matches without the last two letters, so plurals
---("Wolves" for "Wolf") still match, and ignores case ("five Centipaar insect parts").
---@param text string lowercased objective text
---@param name string?
---@return number?
local function CountFor(text, name)
    if not name or name == "" then return nil end
    name = name:lower()
    local stem = #name > 4 and name:sub(1, #name - 2) or name
    local token = text:match("(%w+)%s+" .. Literal(stem))
    return token and ToCount(token) or nil
end

-- Words after which a number is a name, not a count ("Page 18", "Chapter 2").
local NOT_A_COUNT_AFTER = { page = true, pages = true, chapter = true, level = true, part = true }

---All the counts in the objective text, summed.
local function TextTotal(text)
    local total, previous = 0, nil
    for token in text:gmatch("(%w+)") do
        if not (previous and NOT_A_COUNT_AFTER[previous]) then
            total = total + (ToCount(token) or 0)
        end
        -- "Pages 18, 20 and 21": stay in "page" mode over the list.
        if not (tonumber(token) or token == "and" or token == "or") then previous = token end
    end
    return total
end

---Which NPCs you'd realistically kill for an item: droppers with a known chance, preferably
---in the quest's zone, and not rares when normal mobs drop it too. Returns their average chance
---(0-1), average level, whether any is elite, the data source and the NPC ids kept.
local function DropTargets(itemId, zone)
    local Source = ns.Source
    local Npc = Source.Npc
    local candidates = {}
    for _, npcId in ipairs(Source.Item.npcDrops(itemId) or {}) do
        local chance, source = Source.DropChance(itemId, npcId)
        if chance and chance > 0 then
            local npcZone = Npc.zoneID(npcId)
            candidates[#candidates + 1] = {
                id = npcId, chance = chance / 100, source = source,
                rank = Npc.rank(npcId) or 0,
                local_ = zone and npcZone and Source.ParentZone(npcZone) == zone,
            }
        end
    end
    -- Narrow down step by step, but never to nothing.
    local function Keep(list, test)
        local kept = {}
        for _, c in ipairs(list) do if test(c) then kept[#kept + 1] = c end end
        return #kept > 0 and kept or list
    end
    candidates = Keep(candidates, function(c) return c.local_ end)
    candidates = Keep(candidates, function(c) return c.rank ~= 2 and c.rank ~= 4 end) -- skip rares
    if #candidates == 0 then return nil end

    local chanceSum, levelSum, levelCount, elite, npcs = 0, 0, 0, false, {}
    for _, c in ipairs(candidates) do
        npcs[#npcs + 1] = c.id
        chanceSum = chanceSum + c.chance
        local level = Source.NpcLevel(c.id)
        if level then levelSum, levelCount = levelSum + level, levelCount + 1 end
        if c.rank == 1 or c.rank == 3 then elite = true end
    end
    return {
        chance = chanceSum / #candidates,
        level = levelCount > 0 and levelSum / levelCount or nil,
        elite = elite,
        source = candidates[1].source,
        npcs = npcs,
    }
end

---Facts about a quest that don't depend on the player's level.
---@param questId number
---@return table?
function Quests.Static(questId)
    local cached = static[questId]
    if cached ~= nil then return cached or nil end

    local Source = ns.Source
    local Quest, Npc, Item = Source.Quest, Source.Npc, Source.Item
    if not Quest.Exists(questId) then
        static[questId] = false
        return nil
    end

    local zoneOrSort = Quest.zoneOrSort(questId)
    local zone = zoneOrSort and zoneOrSort > 0 and Source.ParentZone(zoneOrSort) or nil
    local info = {
        id = questId,
        name = Quest.name(questId) or ("Quest " .. questId),
        level = Quest.questLevel(questId),
        reqLevel = Quest.requiredLevel(questId) or 1,
        zone = zone,
        dungeon = zone and Source.IsDungeon(zone) or false,
        profession = Quest.requiredSkill(questId) ~= nil,
        baseXP = Source.QuestBaseXP(questId),
        forPlayer = Source.IsForPlayer(questId),
        exclusiveTo = Quest.exclusiveTo(questId),
    }
    if not info.level or info.level <= 0 then info.level = info.reqLevel end

    -- Who gives it.
    local startedBy = Quest.startedBy(questId)
    local starter = startedBy and startedBy[1] and startedBy[1][1]
    if starter then
        info.starter = Npc.name(starter)
    elseif startedBy and startedBy[3] and startedBy[3][1] then
        info.starter = Item.name(startedBy[3][1])
        info.startsFromItem = true
    end

    -- What you fight: kill objectives directly, item objectives through the mobs that drop them.
    local objectives = Quest.objectives(questId) or {}
    local list = {}
    for _, objective in ipairs(objectives[1] or {}) do
        list[#list + 1] = { kind = "kill", npc = objective[1], npcs = { objective[1] }, name = Npc.name(objective[1]) }
    end
    for _, objective in ipairs(objectives[5] or {}) do -- kill credit: several NPCs count as one
        local npc = objective[2] or (objective[1] and objective[1][1])
        list[#list + 1] = { kind = "kill", npc = npc, npcs = objective[1] or { npc }, name = objective[3] or Npc.name(npc) }
    end
    for _, objective in ipairs(objectives[3] or {}) do
        if Item.npcDrops(objective[1]) then
            list[#list + 1] = { kind = "item", item = objective[1], name = Item.name(objective[1]) }
        end
    end

    -- How many of each: matched by name in the objective text. Counts we couldn't match are
    -- shared out between the objectives we couldn't match either. Text with no count at all
    -- means one specific thing ("Bring Tharil'zun's Head", "kill Bellygrub"): count 1.
    -- Only with no text at all do we guess.
    local text = table.concat(Quest.objectivesText(questId) or {}, " "):lower()
    local matchedSum, unmatched = 0, 0
    for _, o in ipairs(list) do
        o.count = CountFor(text, o.name)
        -- Numbered items ("Green Hills of Stranglethorn - Page 18") are unique: one each.
        if not o.count and o.name and o.name:find("%d") then o.count = 1 end
        if o.count then matchedSum = matchedSum + o.count else unmatched = unmatched + 1 end
    end
    if unmatched > 0 then
        local leftover = TextTotal(text) - matchedSum
        local share, guessed
        if leftover > 0 then
            share = max(1, floor(leftover / unmatched + 0.5))
        elseif text ~= "" then
            share = 1
        else
            share, guessed = DEFAULT_OBJECTIVE_COUNT, true
        end
        for _, o in ipairs(list) do
            if not o.count then o.count, o.countGuessed = share, guessed end
        end
    end

    -- Turn every objective into kills, with the level of what you kill.
    local kills, levelSum, levelCount, elite, guessed, rare = 0, 0, 0, false, false, false
    for _, o in ipairs(list) do
        local level
        if o.kind == "kill" then
            o.kills = o.count
            level = Source.NpcLevel(o.npc)
            local rank = Npc.rank(o.npc)
            if rank == 1 or rank == 2 or rank == 3 then elite = true end
        else
            local target = DropTargets(o.item, zone)
            if target then
                o.chance, o.source, o.npcs = target.chance, target.source, target.npcs
                o.kills = min(ceil(o.count / target.chance), MAX_KILLS_PER_OBJECTIVE)
                o.rare = target.chance < RARE_DROP_CHANCE
                if o.rare then rare = true end
                level = target.level
                if target.elite then elite = true end
            else
                o.kills = ceil(o.count * KILLS_PER_ITEM_GUESS)
                o.chanceUnknown, guessed = true, true
                local dropper = Item.npcDrops(o.item)[1]
                level = dropper and Source.NpcLevel(dropper)
            end
        end
        if o.countGuessed then guessed = true end
        if not o.rare then kills = kills + o.kills end
        if level then levelSum, levelCount = levelSum + level, levelCount + 1 end
    end

    info.objectives = list
    info.kills = kills
    info.killsGuessed = guessed
    info.rareDrops = rare
    info.elite = elite
    info.targetLevel = levelCount > 0 and levelSum / levelCount or nil

    -- Done inside a dungeon, wherever QuestieDB files it: what you kill or loot spawns in one
    -- (The Defias Brotherhood is filed under Westfall, but VanCleef is in the Deadmines).
    info.inDungeon = info.dungeon
    for _, o in ipairs(list) do
        for _, npc in ipairs(not info.inDungeon and o.npcs or {}) do
            for areaId in pairs(Npc.spawns(npc) or {}) do
                if Source.IsDungeon(Source.ParentZone(areaId)) then info.inDungeon = true end
            end
        end
    end

    static[questId] = info
    return info
end

---Status of a quest for this character right now.
---@param info table from Quests.Static
---@param playerLevel integer
---@return "done"|"active"|"skipped"|"available"|"level"|"locked"
function Quests.Status(info, playerLevel)
    local Source = ns.Source
    local id = info.id
    if Source.IsDone(id) then return "done" end
    if Source.IsActive(id) then return "active" end
    for _, other in ipairs(info.exclusiveTo or {}) do
        if Source.IsDone(other) or Source.IsActive(other) then return "skipped" end
    end
    if not Quests.PrerequisitesMet(id) then return "locked" end
    if info.reqLevel > playerLevel then return "level" end
    return "available"
end

---All "group" prerequisites done, and at least one "any of" prerequisite done.
---@param questId number
---@return boolean
function Quests.PrerequisitesMet(questId)
    local Source = ns.Source
    local required, anyOf = ns.Index.Predecessors(questId)
    for _, id in ipairs(required) do
        if Source.IsForPlayer(id) and not Source.IsDone(id) then return false end
    end
    local anyEligible, anyDone = false, false
    for _, id in ipairs(anyOf) do
        if Source.IsForPlayer(id) then
            anyEligible = true
            if Source.IsDone(id) then anyDone = true break end
        end
    end
    return anyDone or not anyEligible
end

---Level-dependent numbers for a quest: XP you'd get, kill XP from its objectives,
---difficulty. Returns a new table (safe to keep).
---@param questId number
---@param playerLevel integer
---@return table?
function Quests.Info(questId, playerLevel)
    local base = Quests.Static(questId)
    if not base then return nil end
    local Rules = ns.Rules
    local info = setmetatable({}, { __index = base })
    local baseXP = ns.QuestXP.Base(base)
    info.xp = baseXP and Rules.QuestXP(playerLevel, base.level, baseXP) or nil
    if base.targetLevel and base.kills > 0 then
        info.killXP = base.kills * Rules.MobXP(playerLevel, base.targetLevel, false)
    else
        info.killXP = 0
    end
    info.difficulty, info.difficultyLabel = Rules.QuestDifficulty(base, playerLevel)
    info.length, info.lengthLabel = Rules.QuestLength(base)
    return info
end

-- A quest this many levels above you is still one to do now (yellow); orange and red wait.
Quests.NOW_ABOVE = 2

---Splits a zone's quests into visits: "now" (solo, fine at this level), "later" (orange or red,
---or you can't pick it up yet) and "group" (elite enemies: not counted as solo levelling).
---A quest whose chain waits on a group or later quest you haven't done waits with it.
---@param info table from Quests.Static / Quests.Info
---@param level integer
---@return "now"|"later"|"group"
function Quests.Stage(info, level, _depth)
    if info.elite then return "group" end
    local stage = "now"
    if info.reqLevel > level or info.level > level + Quests.NOW_ABOVE then stage = "later" end
    if stage == "now" and (_depth or 0) < 3 then
        local Source = ns.Source
        for _, pre in ipairs((ns.Index.Predecessors(info.id))) do
            local preInfo = not Source.IsDone(pre) and Source.IsForPlayer(pre) and Quests.Static(pre)
            if preInfo then
                local preStage = Quests.Stage(preInfo, level, (_depth or 0) + 1)
                if preStage ~= "now" then return preStage end
            end
        end
    end
    return stage
end

---The level at which a "later" quest becomes one to do now.
---@param info table
---@return integer
function Quests.NowLevel(info)
    return math.max(info.reqLevel, info.level - Quests.NOW_ABOVE)
end

---Is this quest worth listing for someone of `playerLevel` (not gray, not far too high)?
---@param info table
---@param playerLevel integer
---@return boolean
function Quests.InRange(info, playerLevel)
    return info.level > ns.Rules.GrayLevel(playerLevel) and info.reqLevel <= playerLevel + 3
end

---------------------------------------------------------------------------
-- Warm-up: the first time a quest is looked at, QuestieDB unpacks its data and we work out its
-- facts (about 4,800 quests, a noticeable freeze if done all at once when the window opens).
-- So after login we do it in the background, a few milliseconds per frame, like the index.
-- When it's done, LZ_QUESTS_WARM fires.
---------------------------------------------------------------------------
local WARM_BUDGET_MS = 4

function Quests.WarmUp()
    local ids = {}
    for _, zone in pairs(ns.Index.zones) do
        for _, questId in ipairs(zone.quests) do ids[#ids + 1] = questId end
    end
    local done = 0
    local driver = CreateFrame("Frame")
    driver:SetScript("OnUpdate", function(self)
        local start = debugprofilestop()
        while done < #ids and debugprofilestop() - start < WARM_BUDGET_MS do
            done = done + 1
            Quests.Static(ids[done])
        end
        if done >= #ids then
            self:SetScript("OnUpdate", nil)
            ns.Fire("LZ_QUESTS_WARM")
        end
    end)
end
ns.On("LZ_INDEX_READY", function() Quests.WarmUp() end)

-- Exposed so the offline tests can clear the cache between runs.
function Quests._Reset() static = {} end
