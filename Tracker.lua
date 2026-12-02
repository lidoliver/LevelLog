-- Levelzone: Tracker
-- Learns from how you actually play, so estimates get better over time:
--   * time spent and XP earned in each zone (quest XP and kill XP kept apart)
--     Everything comes from the XP bar (UnitXP), not from chat text: each gain that isn't a
--     quest reward counts as one kill. That works with any chat settings and language, and
--     the XP bar is never hidden from addons the way combat text can be. Small extras (XP for
--     discovering an area) land in kill XP too.
--   * how long your quests take, accept to turn-in
--   * how much XP each level really needs on this client (UnitXPMax)
-- Original code.

local _, ns = ...

local Tracker = {}
ns.Tracker = Tracker

-- Until you've finished this many quests, use the default pace.
local MIN_QUESTS_FOR_PACE = 5
local DEFAULT_MINUTES_PER_QUEST = 8
-- Ignore quests that took longer than this (you logged off, went elsewhere...).
local MAX_QUEST_MINUTES = 90
local KEEP_QUEST_TIMES = 60
-- Only show measured XP/hour after this much active time in a zone.
local MIN_SECONDS_FOR_RATE = 15 * 60
local TICK_SECONDS = 10

-- How long to wait before sorting an XP gain into quest or kill XP: the quest turn-in event and
-- the XP bar update don't always arrive in the same order.
local SORT_DELAY = 1

local lastXP, lastMax, lastLevel
local pendingGains = {}   -- { { zone, amount } } waiting to be sorted
local pendingQuestXP = 0  -- quest rewards in the same window
local sortScheduled = false

local function ZoneRecord(areaId)
    local zones = ns.char.zones
    local record = zones[areaId]
    if not record then
        record = { seconds = 0, xp = 0, questXP = 0, kills = 0, killXP = 0, quests = 0 }
        zones[areaId] = record
    end
    return record
end

---Sort the waiting XP gains: quest rewards first, whatever is left of each gain is a kill.
local function SortGains()
    sortScheduled = false
    for _, gain in ipairs(pendingGains) do
        local fromQuest = math.min(gain.amount, pendingQuestXP)
        pendingQuestXP = pendingQuestXP - fromQuest
        local fromKill = gain.amount - fromQuest
        if fromKill > 0 and gain.zone then
            local record = ZoneRecord(gain.zone)
            record.kills = record.kills + 1
            record.killXP = record.killXP + fromKill
        end
    end
    pendingGains = {}
    pendingQuestXP = 0
end

local function SortSoon()
    if sortScheduled then return end
    sortScheduled = true
    C_Timer.After(SORT_DELAY, SortGains)
end

---Every XP gain goes through here: counted for the zone now, sorted into quest/kill a moment later.
local function AddGain(amount)
    if amount <= 0 then return end
    local zone = ns.Source.lib and ns.Source.CurrentZone()
    if zone then
        ZoneRecord(zone).xp = ZoneRecord(zone).xp + amount
    end
    pendingGains[#pendingGains + 1] = { zone = zone, amount = amount }
    SortSoon()
end

local function LearnLevel()
    local level = UnitLevel("player")
    local need = UnitXPMax("player")
    if need and need > 0 and level < GetMaxPlayerLevel() then
        ns.db.xpToLevel[level] = need
    end
    lastXP, lastMax, lastLevel = UnitXP("player"), need, level
end

---Is the player actually out levelling (not AFK, resting, flying or dead)?
local function IsActive()
    return not UnitIsAFK("player") and not IsResting() and not UnitOnTaxi("player")
        and not UnitIsDeadOrGhost("player") and UnitLevel("player") < GetMaxPlayerLevel()
end

ns.On("PLAYER_LOGIN", function()
    LearnLevel()
    C_Timer.NewTicker(TICK_SECONDS, function()
        if not ns.Source.lib or not IsActive() then return end
        local zone = ns.Source.CurrentZone()
        if zone then
            local record = ZoneRecord(zone)
            record.seconds = record.seconds + TICK_SECONDS
        end
    end)
end)

ns.On("PLAYER_LEVEL_UP", function()
    -- UnitXPMax isn't updated yet when this fires; read it a moment later.
    C_Timer.After(1, function()
        if lastXP and lastMax then
            AddGain((lastMax - lastXP) + UnitXP("player"))
        end
        LearnLevel()
    end)
end)

ns.On("PLAYER_XP_UPDATE", function(unit)
    if unit and unit ~= "player" then return end
    local level, xp = UnitLevel("player"), UnitXP("player")
    if level ~= lastLevel then return end -- PLAYER_LEVEL_UP handles the crossing
    local gained = xp - (lastXP or xp)
    lastXP = xp
    AddGain(gained)
end)

ns.On("QUEST_ACCEPTED", function(questId)
    if questId then ns.char.accepted[questId] = time() end
end)

ns.On("QUEST_TURNED_IN", function(questId, xpReward)
    local zone = ns.Source.lib and ns.Source.CurrentZone()
    if zone then
        local record = ZoneRecord(zone)
        record.quests = record.quests + 1
        record.questXP = record.questXP + (xpReward or 0)
    end
    -- The XP bar gain for this reward is (or soon will be) waiting in pendingGains.
    if xpReward and xpReward > 0 and UnitLevel("player") < GetMaxPlayerLevel() then
        pendingQuestXP = pendingQuestXP + xpReward
        SortSoon()
    end
    local accepted = ns.char.accepted[questId]
    ns.char.accepted[questId] = nil
    if accepted then
        local minutes = (time() - accepted) / 60
        if minutes > 0 and minutes <= MAX_QUEST_MINUTES then
            local list = ns.char.questMinutes
            list[#list + 1] = minutes
            while #list > KEEP_QUEST_TIMES do table.remove(list, 1) end
        end
    end
end)

---Typical minutes per quest for you: the median of your recent quests, or a default.
---@return number minutes
---@return boolean measured
function Tracker.MinutesPerQuest()
    local list = ns.char and ns.char.questMinutes or {}
    if #list < MIN_QUESTS_FOR_PACE then return DEFAULT_MINUTES_PER_QUEST, false end
    local sorted = {}
    for i, v in ipairs(list) do sorted[i] = v end
    table.sort(sorted)
    local mid = math.floor(#sorted / 2) + 1
    return sorted[mid], true
end

---What you've actually earned in a zone. `xpPerHour` is nil until there's enough time.
---@param areaId number
---@return table? record { seconds, xp, questXP, kills, killXP, quests, xpPerHour }
function Tracker.ZoneStats(areaId)
    local record = ns.char and ns.char.zones[areaId]
    if not record then return nil end
    local result = {}
    for k, v in pairs(record) do result[k] = v end
    if record.seconds >= MIN_SECONDS_FOR_RATE then
        result.xpPerHour = record.xp / record.seconds * 3600
    end
    return result
end

ns.AddCommand("stats", "what you've earned in this zone so far", function()
    local zone = ns.Source.lib and ns.Source.CurrentZone()
    if not zone then
        ns.Print("I don't know which zone this is.")
        return
    end
    local s = Tracker.ZoneStats(zone)
    if not s then
        ns.Print(("No data for %s yet."):format(ns.Source.ZoneName(zone)))
        return
    end
    ns.Print(("%s: %s active, %s XP (%s from %d quests, %s from %d kills)%s"):format(
        ns.Source.ZoneName(zone), ns.Duration(s.seconds / 60), ns.Short(s.xp),
        ns.Short(s.questXP), s.quests, ns.Short(s.killXP), s.kills,
        s.xpPerHour and (", " .. ns.Short(s.xpPerHour) .. " XP/hour") or ""))
    local minutes, measured = Tracker.MinutesPerQuest()
    ns.Print(("Your quest pace: %s per quest (%s)."):format(ns.Duration(minutes),
        measured and "measured" or "default until you finish 5 quests"))
end)

ns.AddCommand("resetstats", "forget this character's zone and quest-pace data", function()
    ns.char.zones, ns.char.accepted, ns.char.questMinutes = {}, {}, {}
    ns.Print("Zone and quest-pace data cleared for this character.")
end)

-- Exposed for the offline tests.
Tracker._AddGain, Tracker._SortGains = AddGain, SortGains
