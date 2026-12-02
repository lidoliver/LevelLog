-- Levelzone: Zones
-- Ranks zones for a level: zone level range, enemy levels, quests you can still do,
-- the XP they're worth, how long that takes at your pace, and how good a fit it is.
-- Original code.

local _, ns = ...

local Zones = {}
ns.Zones = Zones

-- Zones whose range is this far away from your level aren't listed at all.
local HIDE_DISTANCE = 10
local RECOMMEND_COUNT = 3

-- A zone's levelling quests usually span about 10 levels. Quests outside the busiest
-- 10-level window (e.g. Redridge's level-60 Forever quests) don't stretch its range.
local BAND_WINDOW = 10
-- Enemy territory: the other faction has this many times more faction-only quests than you.
local ENEMY_RATIO = 3
local ENEMY_MIN_QUESTS = 10

Zones.FIT_ORDER = { good = 1, few = 2, dungeon = 3, high = 4, low = 5, enemy = 6 }
Zones.FIT_LABELS = {
    good = "|cff40c040Good|r",
    few = "|cffffd100Few quests|r",
    dungeon = "|cff8080ffDungeon|r",
    high = "|cffff8040Too high|r",
    low = "|cff808080Too low|r",
    enemy = "|cffc04040Enemy zone|r",
}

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

---Evaluate every zone for a player of `level` with `currentXP` in the bar.
---@param level integer
---@param currentXP number?
---@return table[] rows  best first
function Zones.Evaluate(level, currentXP)
    local Index, Quests, Rules, Source, Tracker = ns.Index, ns.Quests, ns.Rules, ns.Source, ns.Tracker
    local minutesPerQuest, paceMeasured = Tracker.MinutesPerQuest()
    local maxLevel = GetMaxPlayerLevel and GetMaxPlayerLevel() or 60
    local here = Source.CurrentZone()
    local showDungeons = not ns.db or ns.db.settings.showDungeons
    local rows = {}

    for areaId, zone in pairs(Index.zones) do
        local dungeon = Source.IsDungeon(areaId)
        local facts = ZoneFacts(areaId, zone)
        local questBand = facts.band
        local mobBand = Index.MobBand(areaId)
        local gameBand = GameBand(areaId)
        local band = gameBand or (questBand.inWindow >= 3 and questBand) or
            (mobBand and { low = mobBand.low, high = mobBand.high }) or nil

        local listed = band and questBand.count > 0 and (showDungeons or not dungeon)
            and band.low - HIDE_DISTANCE <= level and band.high + HIDE_DISTANCE >= level
        if listed then
            local count, questXP, killXP, unknownXP = 0, 0, 0, 0
            for _, questId in ipairs(zone.quests) do
                local info = Quests.Info(questId, level)
                if info and info.forPlayer and not info.profession and Quests.InRange(info, level) then
                    local status = Quests.Status(info, level)
                    if status ~= "done" and status ~= "skipped" then
                        count = count + 1
                        if info.xp then questXP = questXP + info.xp else unknownXP = unknownXP + 1 end
                        killXP = killXP + info.killXP
                    end
                end
            end

            local totalXP = questXP + killXP
            local minutes = count * minutesPerQuest
            local measured = Tracker.ZoneStats(areaId)

            -- Order matters: a level-20 dungeon is "Dungeon" for a level 18, not "Good".
            local gray = Rules.GrayLevel(level)
            local fit
            if facts.enemy then
                fit = "enemy"
            elseif band.high <= level - 3 or (mobBand and mobBand.median <= gray + 1) then
                fit = "low"
            elseif band.low > level + 3 or (mobBand and mobBand.low > level + 3) then
                fit = "high"
            elseif dungeon then
                fit = "dungeon"
            elseif count < 4 then
                fit = "few"
            else
                fit = "good"
            end

            rows[#rows + 1] = {
                areaId = areaId,
                name = Source.ZoneName(areaId),
                dungeon = dungeon,
                here = areaId == here,
                band = band,
                bandSource = gameBand and "game" or (band == questBand and "quests" or "mobs"),
                mobBand = mobBand,
                quests = count,
                unknownXP = unknownXP,
                questXP = questXP,
                killXP = killXP,
                totalXP = totalXP,
                minutes = minutes,
                paceMeasured = paceMeasured,
                xpPerHour = minutes > 0 and totalXP / minutes * 60 or 0,
                measuredXpPerHour = measured and measured.xpPerHour,
                measured = measured,
                levels = Rules.LevelsFromXP(level, currentXP or 0, totalXP, maxLevel),
                fit = fit,
            }
        end
    end

    table.sort(rows, function(a, b)
        local fa, fb = Zones.FIT_ORDER[a.fit], Zones.FIT_ORDER[b.fit]
        if fa ~= fb then return fa < fb end
        if a.totalXP ~= b.totalXP then return a.totalXP > b.totalXP end
        return a.name < b.name
    end)

    local recommended = 0
    for _, row in ipairs(rows) do
        if row.fit == "good" and not row.dungeon and recommended < RECOMMEND_COUNT then
            row.recommended = true
            recommended = recommended + 1
        end
    end
    return rows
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
        r.levels, rate, Zones.FIT_LABELS[r.fit])
end

ns.AddCommand("zones", "best zones for your level (or: /lz zones 25)", function(args)
    if not ns.Index.ready then
        ns.Print(("Still indexing QuestieDB (%d%%), try again in a moment."):format(ns.Index.progress * 100))
        return
    end
    local myLevel = UnitLevel("player")
    local level = tonumber(args) or myLevel
    level = math.max(1, math.min(level, GetMaxPlayerLevel()))
    local rows = Zones.Evaluate(level, level == myLevel and UnitXP("player") or 0)

    ns.Print(("Zones for level %d (* = recommended):"):format(level))
    local shown, dungeons = 0, {}
    for _, r in ipairs(rows) do
        if r.fit == "dungeon" then
            dungeons[#dungeons + 1] = ("%s %d-%d"):format(r.name, r.band.low, r.band.high)
        elseif (r.fit == "good" or r.fit == "few") and shown < SHOW_ZONES then
            print(Zones.FormatRow(r))
            shown = shown + 1
        end
    end
    if shown == 0 then print("  No zones with quests left for this level.") end
    if #dungeons > 0 then
        print("  Dungeons: " .. table.concat(dungeons, ", "))
    end
    local minutes, measured = ns.Tracker.MinutesPerQuest()
    print(("  Times use %s per quest (%s)."):format(ns.Duration(minutes),
        measured and "your measured pace" or "a default until you finish 5 quests"))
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
