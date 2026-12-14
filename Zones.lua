-- LevelLog: Zones
-- Ranks zones for a level: zone level range, enemy levels, quests you can still do,
-- the XP they're worth, how long that takes at your pace, and how good a fit it is.
-- Original code.

local _, ns = ...

local Zones = {}
ns.Zones = Zones

local RECOMMEND_COUNT = 3

-- A zone's levelling quests usually span about 10 levels. Quests outside the busiest
-- 10-level window (e.g. Redridge's level-60 Forever quests) don't stretch its range.
local BAND_WINDOW = 10
-- Enemy territory: the other faction has this many times more faction-only quests than you.
local ENEMY_RATIO = 3
local ENEMY_MIN_QUESTS = 10

Zones.FIT_ORDER = { good = 1, few = 2, dungeon = 3, later = 4, low = 5, done = 6 }
Zones.FIT_LABELS = {
    good = "|cff40c040Good|r",
    few = "|cffffd100Few quests|r",
    dungeon = "|cff40c040Your level|r",
    low = "|cff808080Outleveled|r",
    done = "|cff808080Done|r",
    later = "|cffff9933Back at %d|r",
}

-- "Later" quests count for a zone up to this many levels above you.
local LATER_WINDOW = 10
-- "Back at level X": the level where this many of the later quests are ready (or all, if fewer).
local BACK_AT_QUESTS = 3

---The Fit label of a zone row ("Back at 32" for zones done for now).
---@param r table row from Zones.Evaluate
---@return string
function Zones.FitLabel(r)
    if r.fit == "later" then return Zones.FIT_LABELS.later:format(r.backAt or 0) end
    return Zones.FIT_LABELS[r.fit]
end

---From the "now" levels of a zone's later quests: when to come back.
---@param nowLevels integer[]
---@return integer?
local function BackAt(nowLevels)
    if #nowLevels == 0 then return nil end
    table.sort(nowLevels)
    return nowLevels[math.min(BACK_AT_QUESTS, #nowLevels)]
end

---Whether you marked a dungeon as done (per character).
---@param areaId number
---@return boolean
function Zones.IsDungeonDone(areaId)
    return ns.char ~= nil and ns.char.dungeonsDone[areaId] == true
end

---Mark a dungeon done, or not done again.
---@param areaId number
---@return boolean done the new state
function Zones.ToggleDungeonDone(areaId)
    local done = not Zones.IsDungeonDone(areaId)
    ns.char.dungeonsDone[areaId] = done or nil
    return done
end

local zoneFacts = {} -- [areaId] = { band = {low, high, count}, enemy = bool }, same all session

local function Percentile(sorted, p)
    if #sorted == 0 then return nil end
    local i = math.max(1, math.min(#sorted, math.floor(#sorted * p + 0.5)))
    return sorted[i]
end

---The busiest BAND_WINDOW-level stretch of `sorted` levels, trimmed to its 10th-90th percentile.
local function DensestBand(sorted)
    local bestFirst, bestLast, j = 1, 0, 1
    for i = 1, #sorted do
        while sorted[i] - sorted[j] >= BAND_WINDOW do j = j + 1 end
        if i - j > bestLast - bestFirst then bestFirst, bestLast = j, i end
    end
    local window = {}
    for i = bestFirst, bestLast do window[#window + 1] = sorted[i] end
    return Percentile(window, 0.10), Percentile(window, 0.90), #window
end

---Facts about a zone that don't depend on your level: its quest level range and whether
---it belongs to the other faction.
local function ZoneFacts(areaId, zone)
    local facts = zoneFacts[areaId]
    if facts then return facts end
    local levels, own, other = {}, 0, 0
    for _, questId in ipairs(zone.quests) do
        local side = ns.Source.QuestSide(questId)
        if side == "own" then own = own + 1 elseif side == "other" then other = other + 1 end
        local info = ns.Quests.Static(questId)
        if info and info.forPlayer and not info.profession then
            levels[#levels + 1] = info.level
        end
    end
    table.sort(levels)
    local low, high, inWindow = DensestBand(levels)
    facts = {
        band = { low = low, high = high, count = #levels, inWindow = inWindow },
        enemy = other >= ENEMY_MIN_QUESTS and other >= own * ENEMY_RATIO,
    }
    zoneFacts[areaId] = facts
    return facts
end

---The game's own level range for a zone, if this client has one.
local function GameBand(areaId)
    local uiMapID = ns.Source.areaToUiMap[areaId]
    if not uiMapID or uiMapID <= 0 or not C_Map.GetMapLevels then return nil end
    local low, high = C_Map.GetMapLevels(uiMapID)
    if low and high and low > 0 and high >= low then
        return { low = low, high = high }
    end
    return nil
end

---Is this a city or other non-levelling place (Stormwind, Moonglade, battlegrounds)?
---Cities have plenty of quests but almost no enemies (guards are friendly to you). Places
---QuestieDB can't put on a map (profession or holiday categories) don't count either.
local CITY_ENEMY_WEIGHT = 150
---Is this a zone you level in (not a city)? Also used by the tracker for active time.
---@param areaId number
---@param zone table? Index.zones entry
---@return boolean
function Zones.IsLevellingZone(areaId, zone)
    zone = zone or ns.Index.zones[areaId]
    if not zone then return false end
    if ns.Source.IsDungeon(areaId) then return true end
    if not ns.Source.areaToUiMap[areaId] then return false end
    -- 0 means QuestieDB has no enemy spawns there yet (some new Forever zones): keep those.
    return zone.mobWeight == 0 or zone.mobWeight >= CITY_ENEMY_WEIGHT
end

---Evaluate every zone for a player of `level` with `currentXP` in the bar.
---Leaves out the other faction's zones, cities, zones too high for you, and (unless the
---"Outleveled" setting is on) zones you've outlevelled. Dungeons are in the same list (row.dungeon);
---done or outlevelled ones only with the "showDoneDungeons" setting. Sorted by zone level.
---@param level integer
---@param currentXP number?
---@return table[] rows
function Zones.Evaluate(level, currentXP)
    local Index, Quests, Rules, Source, Tracker = ns.Index, ns.Quests, ns.Rules, ns.Source, ns.Tracker
    local maxLevel = GetMaxPlayerLevel and GetMaxPlayerLevel() or 60
    local here = Source.CurrentZone()
    local settings = ns.db and ns.db.settings or {}
    local gray = Rules.GrayLevel(level)
    local rows = {}

    for areaId, zone in pairs(Index.zones) do
        local dungeon = Source.IsDungeon(areaId)
        local facts = ZoneFacts(areaId, zone)
        local questBand = facts.band
        local mobBand = Index.MobBand(areaId)
        local gameBand = GameBand(areaId)
        local band = gameBand or (questBand.inWindow >= 3 and questBand) or
            (mobBand and { low = mobBand.low, high = mobBand.high }) or nil

        local markedDone = dungeon and Zones.IsDungeonDone(areaId)
        local outleveled = band and (band.high <= level - 3 or (mobBand and mobBand.median <= gray + 1))
        local tooHigh = band and (band.low > level + 3 or (mobBand and mobBand.low > level + 3))
        local listed = band and questBand.count > 0
            and not facts.enemy
            and Zones.IsLevellingZone(areaId, zone)
            and not tooHigh
            and (dungeon and (settings.showDoneDungeons or not (outleveled or markedDone))
                or (not dungeon and (settings.showOutleveled or not outleveled)))
        local count, questXP, killXP, unknownXP, minutes = 0, 0, 0, 0, 0
        local later, group, nowLevels, nowLevelSum, activeQuests = 0, 0, {}, 0, 0
        if listed then
            for _, questId in ipairs(zone.quests) do
                local info = Quests.Info(questId, level)
                if info and info.forPlayer and not info.profession and info.level > gray
                    and info.level <= level + LATER_WINDOW then
                    local status = Quests.Status(info, level)
                    if status ~= "done" and status ~= "skipped" then
                        -- Dungeons are group content anyway: every quest there counts.
                        local stage = dungeon and (Quests.InRange(info, level) and "now" or "later")
                            or Quests.Stage(info, level)
                        if stage == "now" then
                            count = count + 1
                            nowLevelSum = nowLevelSum + info.level
                            if status == "active" then activeQuests = activeQuests + 1 end
                            if info.xp then questXP = questXP + info.xp else unknownXP = unknownXP + 1 end
                            killXP = killXP + info.killXP
                            minutes = minutes + Tracker.QuestMinutes(info)
                        elseif stage == "group" then
                            group = group + 1
                        else
                            later = later + 1
                            nowLevels[#nowLevels + 1] = Quests.NowLevel(info)
                        end
                    end
                end
            end

            -- A dungeon is only worth listing for its quests: once you've done them all (or they're
            -- gone gray), it has nothing left for you here.
            if dungeon and count == 0 and not markedDone then listed = false end
        end
        if listed then
            local totalXP = questXP + killXP
            local measured = Tracker.ZoneStats(areaId)

            local fit
            if markedDone then
                fit = "done"
            elseif outleveled then
                fit = "low"
            elseif dungeon then
                fit = "dungeon"
            elseif count == 0 and later > 0 then
                fit = "later" -- done for now: come back at backAt
            elseif count < 4 then
                fit = "few"
            else
                fit = "good"
            end

            local row = {
                areaId = areaId,
                name = Source.ZoneName(areaId),
                dungeon = dungeon,
                here = areaId == here,
                band = band,
                bandSource = gameBand and "game" or (band == questBand and "quests" or "mobs"),
                mobBand = mobBand,
                quests = count,
                activeQuests = activeQuests,
                avgQuestLevel = count > 0 and (nowLevelSum / count) or ((band.low + band.high) / 2),
                later = later,       -- quests for a later visit (orange/red, or not yet)
                group = group,       -- elite quests, not counted as solo levelling
                backAt = BackAt(nowLevels),
                unknownXP = unknownXP,
                questXP = questXP,
                killXP = killXP,
                totalXP = totalXP,
                minutes = minutes,
                xpPerHour = minutes > 0 and totalXP / minutes * 60 or 0,
                measuredXpPerHour = measured and measured.xpPerHour,
                measured = measured,
                levels = Rules.LevelsFromXP(level, currentXP or 0, totalXP, maxLevel),
                fit = fit,
            }
            row.score = Zones.Score(row, level)
            rows[#rows + 1] = row
        end
    end

    table.sort(rows, Zones.ByOptimal)
    local zoneRank, dungeonRank = 0, 0
    for _, row in ipairs(rows) do
        if row.fit == "good" then
            zoneRank = zoneRank + 1
            row.rank = zoneRank
            row.recommended = zoneRank <= RECOMMEND_COUNT
            row.best = zoneRank == 1
        elseif row.fit == "dungeon" then
            dungeonRank = dungeonRank + 1
            row.rank = dungeonRank
            row.best = dungeonRank == 1
        end
    end
    return rows
end

---How good a zone is to level in right now: combines XP/hour, quest pool staying power
---(diminishing returns so tiny zones don't beat real hubs and huge green zones don't drown out
---sharper on-level ones), alignment of remaining quests to your level, and a small nudge when
---you already have active quests in the zone.
---@param row table
---@param level integer
---@return number
function Zones.Score(row, level)
    if row.quests <= 0 then return 0 end
    -- Always use the remaining-quests rate (already scaled to your pace), not past measured XP/h,
    -- so standing around/exploring or burst turn-ins don't skew zone rankings.
    local rate = row.xpPerHour
    local volume
    if row.dungeon then
        volume = row.quests / (row.quests + 3)
    else
        volume = (row.levels / (row.levels + 0.7)) * (row.quests / (row.quests + 8))
    end
    local diff = row.avgQuestLevel - level
    local levelFit = 1
    if diff < -1 then
        levelFit = math.max(0.45, 1 - 0.09 * (-1 - diff))
    elseif diff > 0.5 then
        levelFit = math.max(0.65, 1 - 0.10 * (diff - 0.5))
    end
    local momentum = 1 + math.min(0.08, (row.activeQuests or 0) * 0.02)
    return rate * volume * levelFit * momentum
end

---Optimal order: best fit tier first, then highest score (or soonest return level for "later").
function Zones.ByOptimal(a, b)
    local fa, fb = Zones.FIT_ORDER[a.fit] or 9, Zones.FIT_ORDER[b.fit] or 9
    if fa ~= fb then return fa < fb end
    if a.fit == "later" then
        local ba, bb = a.backAt or 999, b.backAt or 999
        if ba ~= bb then return ba < bb end
        if (a.later or 0) ~= (b.later or 0) then return (a.later or 0) > (b.later or 0) end
    elseif (a.score or 0) ~= (b.score or 0) then
        return (a.score or 0) > (b.score or 0)
    end
    return Zones.ByLevel(a, b)
end

---Order by zone level, then name.
function Zones.ByLevel(a, b)
    if a.band.low ~= b.band.low then return a.band.low < b.band.low end
    if a.band.high ~= b.band.high then return a.band.high < b.band.high end
    return a.name < b.name
end

---Quests in one zone for a level, lowest level first, with status and numbers.
---@param areaId number
---@param level integer
---@param showDone boolean?
---@return table[]
function Zones.QuestList(areaId, level, showDone)
    local zone = ns.Index.zones[areaId]
    local rows = {}
    if not zone then return rows end
    for _, questId in ipairs(zone.quests) do
        local info = ns.Quests.Info(questId, level)
        if info and info.forPlayer and not info.profession then
            info.status = ns.Quests.Status(info, level)
            local hidden = (info.status == "done" or info.status == "skipped"
                or info.level <= ns.Rules.GrayLevel(level))
            if showDone or not hidden then
                rows[#rows + 1] = info
            end
        end
    end
    return rows
end

---------------------------------------------------------------------------
-- Zone progress: how far through a zone you are, and what's realistically left.
---------------------------------------------------------------------------

-- Quests this far outside the zone's level range don't belong to its levelling
-- (e.g. Redridge's level-60 Forever quests).
local POOL_MARGIN = 2

---How far through a zone you are and what's realistically left.
---"Realistically": remaining quests are played in level order while your level goes up with
---the XP they give; a quest that has turned gray by the time you'd reach it is left out.
---@param areaId number
---@param level integer
---@param currentXP number
---@return table? progress { areaId, name, band, done, total, questsLeft, xpLeft, minutesLeft,
---  killsLeft, finishLevel, grayed, locked, fraction, next }
function Zones.Progress(areaId, level, currentXP)
    local Index, Quests, Rules = ns.Index, ns.Quests, ns.Rules
    local zone = Index.zones[areaId]
    if not zone then return nil end
    local dungeon = ns.Source.IsDungeon(areaId)
    local facts = ZoneFacts(areaId, zone)
    local band = GameBand(areaId) or (facts.band.inWindow >= 3 and facts.band) or nil
    if not band or not band.low then return nil end

    -- The zone's levelling quests for you, and which you've already done.
    local done, remaining = 0, {}
    for _, questId in ipairs(zone.quests) do
        local info = Quests.Static(questId)
        if info and info.forPlayer and not info.profession
            and info.level >= band.low - POOL_MARGIN and info.level <= band.high + POOL_MARGIN then
            local status = Quests.Status(info, level)
            if status == "done" then
                done = done + 1
            elseif status ~= "skipped" then
                remaining[#remaining + 1] = info
            end
        end
    end
    table.sort(remaining, function(a, b)
        if a.level ~= b.level then return a.level < b.level end
        return a.id < b.id
    end)

    -- Play the remaining quests in level order. Quests that need a higher level wait for a
    -- later pass, so a couple of passes let the simulated levels unlock them.
    local maxLevel = GetMaxPlayerLevel and GetMaxPlayerLevel() or 60
    local simLevel, simXP = level, currentXP or 0
    local taken = {}
    local questsLeft, xpLeft, killsLeft, grayed, minutesLeft = 0, 0, 0, 0, 0
    -- Out of zones you only play "now" quests; group ones (and what they unlock) stay undone,
    -- later ones wait until the simulated level gets there. Dungeons take everything.
    local function Ready(info)
        if info.reqLevel > simLevel then return false end
        if dungeon then return true end
        if Quests.Stage(info, simLevel) == "now" then return true end
        -- Its chain waits on a quest done earlier in this same simulation: fine.
        if info.elite or info.level > simLevel + Quests.NOW_ABOVE then return false end
        for _, pre in ipairs((Index.Predecessors(info.id))) do
            if not taken[pre] and not ns.Source.IsDone(pre) and ns.Source.IsForPlayer(pre) then return false end
        end
        return true
    end
    for _ = 1, 3 do
        local progressed = false
        for _, info in ipairs(remaining) do
            if not taken[info.id] and info.level > Rules.GrayLevel(simLevel) and Ready(info) then
                taken[info.id] = true
                progressed = true
                local baseXP = ns.QuestXP.Base(info)
                local gain = (baseXP and Rules.QuestXP(simLevel, info.level, baseXP) or 0)
                if info.targetLevel and info.kills > 0 then
                    gain = gain + info.kills * Rules.MobXP(simLevel, info.targetLevel, false)
                end
                questsLeft, xpLeft, killsLeft = questsLeft + 1, xpLeft + gain, killsLeft + info.kills
                minutesLeft = minutesLeft + ns.Tracker.QuestMinutes(info)
                simXP = simXP + gain
                while simLevel < maxLevel and simXP >= Rules.XpToLevel(simLevel) do
                    simXP = simXP - Rules.XpToLevel(simLevel)
                    simLevel = simLevel + 1
                end
            end
        end
        if not progressed then break end
    end
    local locked, group, nowLevels = 0, 0, {}
    for _, info in ipairs(remaining) do
        if not taken[info.id] then
            if info.level <= Rules.GrayLevel(simLevel) then
                grayed = grayed + 1
            elseif not dungeon and Quests.Stage(info, simLevel) == "group" then
                group = group + 1
            else
                locked = locked + 1
                nowLevels[#nowLevels + 1] = Quests.NowLevel(info)
            end
        end
    end

    local total = done + questsLeft
    return {
        areaId = areaId,
        name = ns.Source.ZoneName(areaId),
        band = band,
        done = done,
        total = total,
        questsLeft = questsLeft,
        xpLeft = xpLeft,
        killsLeft = killsLeft,
        minutesLeft = minutesLeft,
        finishLevel = simLevel + simXP / Rules.XpToLevel(simLevel),
        grayed = grayed,   -- quests you'll have outlevelled before you get to them
        locked = locked,   -- quests for a later visit: higher level than you'll reach here
        group = group,     -- elite quests (and their follow-ups) left for a group
        backAt = BackAt(nowLevels), -- level to come back at for the later quests
        fraction = total > 0 and done / total or 1,
    }
end

---Where to go after this zone: the best recommended zone at the level you'll finish at.
---@param progress table from Zones.Progress
---@param rows table[]? Zones.Evaluate rows for that level, if the caller has them cached
---@return table? row from Zones.Evaluate
function Zones.NextZone(progress, rows)
    local level = math.floor(progress.finishLevel)
    local best
    for _, row in ipairs(rows or Zones.Evaluate(level, 0)) do
        if row.areaId ~= progress.areaId and not row.dungeon and row.fit == "good" then
            if not best or Zones.ByOptimal(row, best) then
                best = row
            end
        end
    end
    return best
end

local SHOW_ZONES = 6

---One chat line for a zone row.
---@param r table row from Zones.Evaluate
---@return string
function Zones.FormatRow(r)
    local mobs = r.mobBand and ("%d-%d"):format(r.mobBand.low, r.mobBand.high) or "?"
    local rate = r.measuredXpPerHour and (", you: %s XP/h"):format(ns.Short(r.measuredXpPerHour)) or ""
    return ("%s%s%s  lvl %d-%d, mobs %s, %d quests, ~%s XP in ~%s (%.1f levels)%s  %s"):format(
        r.recommended and "|cff40c040*|r " or "  ", r.name, r.here and " |cff7fd47f(here)|r" or "",
        r.band.low, r.band.high, mobs, r.quests, ns.Short(r.totalXP), ns.Duration(r.minutes),
        r.levels, rate, Zones.FitLabel(r))
end

ns.AddCommand("zones", "best zones for your level (or: /ll zones 25)", function(args)
    if not ns.Index.ready then
        ns.Print(("Still indexing QuestieDB (%d%%), try again in a moment."):format(ns.Index.progress * 100))
        return
    end
    local myLevel = UnitLevel("player")
    local level = tonumber(args) or myLevel
    level = math.max(1, math.min(level, GetMaxPlayerLevel()))
    local rows = Zones.Evaluate(level, level == myLevel and UnitXP("player") or 0)

    ns.Print(("Zones for level %d, best first (* = top pick):"):format(level))
    local shown, dungeons = 0, {}
    for _, r in ipairs(rows) do
        if r.fit == "dungeon" then
            dungeons[#dungeons + 1] = ("%s %d-%d"):format(r.name, r.band.low, r.band.high)
        elseif shown < SHOW_ZONES then
            print(Zones.FormatRow(r))
            shown = shown + 1
        end
    end
    if shown == 0 then print("  No zones with quests left for this level.") end
    if #dungeons > 0 then
        print("  Dungeons: " .. table.concat(dungeons, ", "))
    end
    print(("  Times use your pace: %s."):format(ns.Tracker.PaceText()))
end)

ns.AddCommand("here", "how this zone fits your level", function()
    if not ns.Index.ready then
        ns.Print(("Still indexing QuestieDB (%d%%), try again in a moment."):format(ns.Index.progress * 100))
        return
    end
    local here = ns.Source.CurrentZone()
    for _, r in ipairs(Zones.Evaluate(UnitLevel("player"), UnitXP("player"))) do
        if r.areaId == here then
            ns.Print(Zones.FormatRow(r))
            return
        end
    end
    ns.Print("This zone isn't in the list for your level (no quests for you here, or far from your level).")
end)
