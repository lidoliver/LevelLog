-- LevelLog: Tracker
-- Learns from how you actually play, so estimates get better over time:
--   * time spent and XP earned in each zone (quest XP and kill XP kept apart)
--     Everything comes from the XP bar (UnitXP), not from chat text: each gain that isn't a
--     quest reward counts as one kill. That works with any chat settings and language, and
--     the XP bar is never hidden from addons the way combat text can be. Small extras (XP for
--     discovering an area) land in kill XP too.
--   * your pace: seconds per kill (gaps between kills) and a fixed time per quest for travel,
--     talking and handing in (active time minus killing time, per quest). A quest's time is
--     then: fixed time + its estimated kills x seconds per kill.
--   * how much XP each level really needs on this client (UnitXPMax)
-- Original code.

local _, ns = ...

local Tracker = {}
ns.Tracker = Tracker

-- Pace defaults, used until you have data. Your own numbers are blended in gradually: after
-- KILL_WEIGHT kill gaps (QUEST_WEIGHT quests) they count as much as the default, then more.
local DEFAULT_SECONDS_PER_KILL = 30
local DEFAULT_QUEST_MINUTES = 3
local KILL_WEIGHT, QUEST_WEIGHT = 10, 3
-- A longer gap between two kills is travel or a break, not fighting: it isn't a kill gap.
local MAX_KILL_GAP = 120
local KEEP_KILL_GAPS = 100
-- Measured fixed time per quest is kept within these bounds (minutes).
local MIN_QUEST_MINUTES, MAX_QUEST_MINUTES = 0.5, 20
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
local lastKillTime
local paceCache          -- Tracker.Pace() result, cleared when new data comes in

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
            -- Time since the previous kill: fight + loot + recover.
            local gap = lastKillTime and gain.time - lastKillTime
            if gap and gap >= 0 and gap <= MAX_KILL_GAP then
                local gaps = ns.char.killGaps
                gaps[#gaps + 1] = gap
                while #gaps > KEEP_KILL_GAPS do table.remove(gaps, 1) end
            end
            lastKillTime = gain.time
            paceCache = nil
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
    pendingGains[#pendingGains + 1] = { zone = zone, amount = amount, time = GetTime() }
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

-- During chat lockdown (boss fights, M+, battlegrounds) UnitIsAFK returns a secret boolean, and
-- testing one with `if`/`or` is a Lua error. A flag we can't read counts as false.
local function Known(flag)
    if issecretvalue and issecretvalue(flag) then return false end
    return flag
end

---Is the player actually out levelling (not AFK, flying or dead)? Rest areas count in
---levelling zones (quest hubs like Sentinel Hill have an inn), not in cities.
---@param zone number?
local function IsActive(zone)
    if Known(UnitIsAFK("player")) or Known(UnitOnTaxi("player")) or Known(UnitIsDeadOrGhost("player"))
        or UnitLevel("player") >= GetMaxPlayerLevel() then
        return false
    end
    return not IsResting() or (zone ~= nil and ns.Zones.IsLevellingZone(zone))
end

ns.On("PLAYER_LOGIN", function()
    LearnLevel()
    C_Timer.NewTicker(TICK_SECONDS, function()
        if not ns.Source.lib then return end
        local zone = ns.Source.CurrentZone()
        if zone and IsActive(zone) then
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

ns.On("QUEST_TURNED_IN", function(_, xpReward)
    local zone = ns.Source.lib and ns.Source.CurrentZone()
    if zone then
        local record = ZoneRecord(zone)
        record.quests = record.quests + 1
        record.questXP = record.questXP + (xpReward or 0)
        paceCache = nil
    end
    -- The XP bar gain for this reward is (or soon will be) waiting in pendingGains.
    if xpReward and xpReward > 0 and UnitLevel("player") < GetMaxPlayerLevel() then
        pendingQuestXP = pendingQuestXP + xpReward
        SortSoon()
    end
end)

local function Median(list)
    local sorted = {}
    for i, v in ipairs(list) do sorted[i] = v end
    table.sort(sorted)
    local n = #sorted
    if n % 2 == 1 then return sorted[(n + 1) / 2] end
    return (sorted[n / 2] + sorted[n / 2 + 1]) / 2
end

---Blend a measured value with its default: `samples` worth of data against `weight` of default.
local function Blend(measured, samples, default, weight)
    if not measured or samples <= 0 then return default end
    return (measured * samples + default * weight) / (samples + weight)
end

---Your pace, blended from defaults and what you've done.
---@return table pace { secondsPerKill, questMinutes, killSamples, questSamples, source }
---  source: "default", "partly yours" or "yours"
function Tracker.Pace()
    if paceCache then return paceCache end
    local char = ns.char
    local gaps = char and char.killGaps or {}
    local killSamples = #gaps
    local secondsPerKill = Blend(killSamples > 0 and Median(gaps) or nil, killSamples,
        DEFAULT_SECONDS_PER_KILL, KILL_WEIGHT)

    -- Fixed time per quest: active time not spent killing, per quest handed in.
    local seconds, kills, quests = 0, 0, 0
    for _, record in pairs(char and char.zones or {}) do
        seconds, kills, quests = seconds + record.seconds, kills + record.kills, quests + record.quests
    end
    local measuredQuest
    if quests > 0 then
        measuredQuest = (seconds - kills * secondsPerKill) / quests / 60
        measuredQuest = math.max(MIN_QUEST_MINUTES, math.min(MAX_QUEST_MINUTES, measuredQuest))
    end
    local questMinutes = Blend(measuredQuest, quests, DEFAULT_QUEST_MINUTES, QUEST_WEIGHT)

    local source = "default"
    if killSamples >= KILL_WEIGHT and quests >= QUEST_WEIGHT then
        source = "yours"
    elseif killSamples > 0 or quests > 0 then
        source = "partly yours"
    end
    paceCache = { secondsPerKill = secondsPerKill, questMinutes = questMinutes,
        killSamples = killSamples, questSamples = quests, source = source }
    return paceCache
end

---How long one quest takes you: fixed time + its estimated kills x seconds per kill.
---@param info table from Quests.Static / Quests.Info (uses .kills)
---@return number minutes
function Tracker.QuestMinutes(info)
    local pace = Tracker.Pace()
    return pace.questMinutes + (info.kills or 0) * pace.secondsPerKill / 60
end

---"~28s per kill + ~3m per quest (yours)"
---@return string
function Tracker.PaceText()
    local pace = Tracker.Pace()
    return ("~%.0fs per kill + ~%s per quest (%s)"):format(pace.secondsPerKill,
        ns.Duration(pace.questMinutes), pace.source)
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
    local pace = Tracker.Pace()
    ns.Print(("Your pace: %s, from %d kill gaps and %d quests."):format(Tracker.PaceText(),
        pace.killSamples, pace.questSamples))
end)

ns.AddCommand("resetstats", "forget this character's zone and quest-pace data", function()
    ns.char.zones, ns.char.killGaps = {}, {}
    paceCache = nil
    ns.Print("Zone and quest-pace data cleared for this character.")
end)

-- Exposed for the offline tests.
Tracker._AddGain, Tracker._SortGains = AddGain, SortGains
