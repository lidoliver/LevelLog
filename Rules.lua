-- LevelingJournal: Rules
-- Game rules for experience and difficulty, written as plain functions so they can be
-- tested outside the game.
--
-- The numbers (mob XP formula, zero-difference values, gray levels, quest XP penalty and
-- the XP-per-level table) are facts about how the classic game works, as documented on
-- Warcraft Wiki (warcraft.wiki.gg: "Mob experience", "Quest experience", "Experience to level").
-- The code is our own. See CREDITS.md.
--
-- WoW Forever may have changed some of these. That's why the addon also learns real numbers
-- while you play (XP needed per level from UnitXPMax, your own XP/hour per zone) and prefers
-- those when it has them.

local _, ns = ...

local Rules = {}
ns.Rules = Rules

local floor, max, min = math.floor, math.max, math.min

---------------------------------------------------------------------------
-- XP needed to go from level N to N+1, classic values. Only a fallback:
-- LevelingJournalDB.xpToLevel holds what this client actually told us.
---------------------------------------------------------------------------
local CLASSIC_XP_TO_LEVEL = {
    400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600,                        -- 1-10
    8800, 10100, 11400, 12900, 14400, 16000, 17700, 19400, 21300, 23200,             -- 11-20
    25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400,            -- 21-30
    50800, 54500, 58600, 62800, 67100, 71600, 76100, 80800, 85700, 90700,            -- 31-40
    95800, 101000, 106300, 111800, 117500, 123200, 129100, 135100, 141200, 147500,   -- 41-50
    153900, 160400, 167100, 173900, 180800, 187900, 195000, 202300, 209800,          -- 51-59
}

---XP needed to finish `level`.
---@param level integer
---@return number
function Rules.XpToLevel(level)
    local learned = ns.db and ns.db.xpToLevel[level]
    return learned or CLASSIC_XP_TO_LEVEL[level] or CLASSIC_XP_TO_LEVEL[#CLASSIC_XP_TO_LEVEL]
end

---How many levels `gainedXP` is worth, starting at `level` with `currentXP` already in the bar.
---Returns a fractional number of levels, e.g. 1.4.
---@param level integer
---@param currentXP number
---@param gainedXP number
---@param maxLevel integer?
---@return number
function Rules.LevelsFromXP(level, currentXP, gainedXP, maxLevel)
    maxLevel = maxLevel or 60
    local levels, pool = 0, gainedXP
    local into = currentXP or 0
    while pool > 0 and level < maxLevel do
        local need = Rules.XpToLevel(level) - into
        if pool >= need then
            pool = pool - need
            levels = levels + (1 - into / Rules.XpToLevel(level))
            level, into = level + 1, 0
        else
            levels = levels + pool / Rules.XpToLevel(level)
            pool = 0
        end
    end
    return levels
end

---------------------------------------------------------------------------
-- Mob XP
---------------------------------------------------------------------------

---Highest mob level that gives no XP ("gray") for a player of `level`.
---@param level integer
---@return integer
function Rules.GrayLevel(level)
    if level <= 5 then return 0 end
    if level <= 39 then return level - floor(level / 10) - 5 end
    if level <= 59 then return level - floor(level / 5) - 1 end
    return level - 9
end

---"Zero difference": how far below you a mob's XP fades out.
---@param level integer
---@return integer
function Rules.ZeroDifference(level)
    if level <= 7 then return 5 end
    if level <= 9 then return 6 end
    if level <= 11 then return 7 end
    if level <= 15 then return 8 end
    if level <= 19 then return 9 end
    if level <= 29 then return 11 end
    if level <= 39 then return 12 end
    if level <= 44 then return 13 end
    if level <= 49 then return 14 end
    if level <= 54 then return 15 end
    if level <= 59 then return 16 end
    return 17
end

---XP for killing one mob (no rested bonus, solo).
---@param playerLevel integer
---@param mobLevel number
---@param elite boolean?
---@return number
function Rules.MobXP(playerLevel, mobLevel, elite)
    mobLevel = floor(mobLevel + 0.5)
    if mobLevel <= Rules.GrayLevel(playerLevel) then return 0 end
    local base = playerLevel * 5 + 45
    local xp
    if mobLevel >= playerLevel then
        xp = base * (1 + 0.05 * min(mobLevel - playerLevel, 4))
    else
        xp = base * (1 - (playerLevel - mobLevel) / Rules.ZeroDifference(playerLevel))
    end
    xp = max(xp, 0)
    if elite then xp = xp * 2 end
    return xp
end

---------------------------------------------------------------------------
-- Quest XP: full XP up to 5 levels above the quest, then it drops off.
---------------------------------------------------------------------------
local QUEST_PENALTY = { [6] = 0.8, [7] = 0.6, [8] = 0.4, [9] = 0.2 }

---@param playerLevel integer
---@param questLevel integer
---@param baseXP number
---@return number
function Rules.QuestXP(playerLevel, questLevel, baseXP)
    local over = playerLevel - questLevel
    if over <= 5 then return baseXP end
    return baseXP * (QUEST_PENALTY[over] or 0.1)
end

---------------------------------------------------------------------------
-- Difficulty
---------------------------------------------------------------------------

---Blizzard's colour names for "how hard is level X for me", same thresholds as the game
---(5+ above red, 3-4 orange, within 4 yellow, then green until gray).
---@param playerLevel integer
---@param level integer
---@return "impossible"|"verydifficult"|"difficult"|"standard"|"trivial"
function Rules.ColorKey(playerLevel, level)
    local diff = level - playerLevel
    if diff >= 5 then return "impossible" end
    if diff >= 3 then return "verydifficult" end
    if diff >= -4 then return "difficult" end
    if level > Rules.GrayLevel(playerLevel) then return "standard" end
    return "trivial"
end

local FALLBACK_COLORS = {
    impossible = { r = 1, g = 0.1, b = 0.1 },
    verydifficult = { r = 1, g = 0.5, b = 0.25 },
    difficult = { r = 1, g = 0.82, b = 0 },
    standard = { r = 0.25, g = 0.75, b = 0.25 },
    trivial = { r = 0.5, g = 0.5, b = 0.5 },
}

---@return number r, number g, number b
function Rules.LevelColor(playerLevel, level)
    local key = Rules.ColorKey(playerLevel, level)
    local c = (QuestDifficultyColors and QuestDifficultyColors[key]) or FALLBACK_COLORS[key]
    return c.r, c.g, c.b
end

---Wrap text in the level colour.
function Rules.Colorize(playerLevel, level, text)
    local r, g, b = Rules.LevelColor(playerLevel, level)
    return ("|cff%02x%02x%02x%s|r"):format(r * 255, g * 255, b * 255, text)
end

-- Ratings shown in the UI, easiest first.
Rules.DIFFICULTY_LABELS = { "Trivial", "Easy", "Normal", "Hard", "Very hard" }

---How hard a quest is for a player of `playerLevel`: the level gap, plus one step for elite
---targets. Length is rated separately (Rules.QuestLength): a long quest isn't a hard one.
---Dungeon quests are always "Group".
---@param info table from ns.Quests.Info
---@param playerLevel integer
---@return integer score 1-5 (6 = group/dungeon)
---@return string label
function Rules.QuestDifficulty(info, playerLevel)
    if info.dungeon then return 6, "Group" end
    local gap = (info.level or playerLevel) - playerLevel
    local score
    if (info.level or playerLevel) <= Rules.GrayLevel(playerLevel) then score = 1
    elseif gap <= -3 then score = 2
    elseif gap <= 1 then score = 3
    elseif gap <= 3 then score = 4
    else score = 5 end
    if info.elite then score = score + 1 end
    score = min(score, 5)
    local label = Rules.DIFFICULTY_LABELS[score]
    if info.elite then label = label .. " (elite)" end
    return score, label
end

-- Length by estimated kills (item objectives already count as kills, see Quests.lua).
Rules.LENGTH_LABELS = { "Short", "Medium", "Long" }
local MEDIUM_KILLS, LONG_KILLS = 11, 21

---How long a quest takes, from its estimated number of kills. Quests with no kills
---(deliveries, talking, using objects) count as short. Quests that need a rare drop are
---labelled "Rare drops" instead: how long they take is luck.
---@param info table from ns.Quests.Static
---@return integer length 1 short, 2 medium, 3 long
---@return string label
function Rules.QuestLength(info)
    if info.rareDrops then return 3, "Rare drops" end
    local kills = info.kills or 0
    local length = (kills >= LONG_KILLS and 3) or (kills >= MEDIUM_KILLS and 2) or 1
    return length, Rules.LENGTH_LABELS[length]
end
