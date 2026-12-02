-- Levelzone: Quests
-- Everything the UI shows about one quest: level, XP, kills, difficulty, status.
-- Facts that don't depend on your level are cached per quest; the rest is worked out
-- for whatever level you're planning for.
-- Original code.

local _, ns = ...

local Quests = {}
ns.Quests = Quests

local floor, max = math.floor, math.max

-- When the objective text has no numbers, assume this many kills/items per objective.
local DEFAULT_OBJECTIVE_COUNT = 8
-- Item objectives: drop rates aren't in the data, so assume each item takes this many kills.
local KILLS_PER_ITEM = 1.5

local static = {} -- [questId] = facts that never change

---Numbers in the objective text, e.g. "kill 15 Defias Trappers and 15 Defias Smugglers" -> 30.
---Ignores numbers above 100 (those are rarely counts).
local function CountFromText(lines)
    local total, found = 0, 0
    for _, line in ipairs(lines or {}) do
        for number in tostring(line):gmatch("(%d+)") do
            local n = tonumber(number)
            if n and n >= 1 and n <= 100 then
                total, found = total + n, found + 1
            end
        end
    end
    return total, found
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

    -- What you fight: creature objectives directly, item objectives through their drop sources.
    local objectives = Quest.objectives(questId) or {}
    local targets, elite = {}, false
    local creatureObjectives, itemObjectives = 0, 0
    for _, objective in ipairs(objectives[1] or {}) do
        creatureObjectives = creatureObjectives + 1
        targets[#targets + 1] = objective[1]
    end
    for _, objective in ipairs(objectives[5] or {}) do -- kill credit: several NPCs count as one
        creatureObjectives = creatureObjectives + 1
        targets[#targets + 1] = objective[2] or (objective[1] and objective[1][1])
    end
    for _, objective in ipairs(objectives[3] or {}) do
        local drops = Item.npcDrops(objective[1])
        if drops and drops[1] then
            itemObjectives = itemObjectives + 1
            targets[#targets + 1] = drops[1]
        end
    end

    local levelSum, levelCount = 0, 0
    for _, npcId in ipairs(targets) do
        local level = Source.NpcLevel(npcId)
        if level then levelSum, levelCount = levelSum + level, levelCount + 1 end
        local rank = Npc.rank(npcId)
        if rank == 1 or rank == 2 or rank == 3 then elite = true end
    end
    info.elite = elite
    info.targetLevel = levelCount > 0 and levelSum / levelCount or nil

    local objectiveCount = creatureObjectives + itemObjectives
    if objectiveCount > 0 then
        local total, found = CountFromText(Quest.objectivesText(questId))
        if found == 0 then total = DEFAULT_OBJECTIVE_COUNT * objectiveCount end
        -- Split the counted total between creature and item objectives by how many there are.
        local perObjective = total / max(found, objectiveCount)
        info.kills = floor(perObjective * creatureObjectives + perObjective * itemObjectives * KILLS_PER_ITEM + 0.5)
    else
        info.kills = 0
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
    info.xp = base.baseXP and Rules.QuestXP(playerLevel, base.level, base.baseXP) or nil
    if base.targetLevel and base.kills > 0 then
        info.killXP = base.kills * Rules.MobXP(playerLevel, base.targetLevel, false)
    else
        info.killXP = 0
    end
    info.difficulty, info.difficultyLabel = Rules.QuestDifficulty(base, playerLevel)
    return info
end

---Is this quest worth listing for someone of `playerLevel` (not gray, not far too high)?
---@param info table
---@param playerLevel integer
---@return boolean
function Quests.InRange(info, playerLevel)
    return info.level > ns.Rules.GrayLevel(playerLevel) and info.reqLevel <= playerLevel + 3
end

-- Exposed so the offline tests can clear the cache between runs.
function Quests._Reset() static = {} end
