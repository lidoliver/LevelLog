-- LevelingJournal: QuestXP
-- What quests really give on Forever. QuestieDB's XP numbers are classic's, but Forever pays
-- more for some quests (dungeon quests get a bonus Blizzard has already tuned more than once).
-- So we read the real reward from the game: quests in your log, the quest giver's window, the
-- hand-in window, and quests we ask the game about in the background (dungeon quests near
-- your level, the zone and quest you open in Leveling Journal). A quest we've read uses its real value; any
-- other quest is scaled by how far off the data was for the quests we've seen of the same
-- kind: done inside a dungeon (Quests.Static's inDungeon) or not.
-- Original code.

local _, ns = ...

local QuestXP = {}
ns.QuestXP = QuestXP

-- Ratios outside this range are more likely bad data than a real bonus; they're left out.
local MIN_RATIO, MAX_RATIO = 0.5, 5

local ratios -- cached { dungeon = { ratio, samples }, zone = { ratio, samples } }

local function Seen()
    return ns.db and ns.db.questXP or {}
end

---The game's reward as a base value: the level penalty for being far above the quest undone.
---@return number?
local function SeenBase(questId, static)
    local seen = Seen()[questId]
    if not seen or not static.level then return nil end
    local factor = ns.Rules.QuestXP(seen.level, static.level, 1)
    if factor <= 0 then return nil end
    return seen.xp / factor
end

local function Median(list)
    table.sort(list)
    local n = #list
    if n == 0 then return nil end
    if n % 2 == 1 then return list[(n + 1) / 2] end
    return (list[n / 2] + list[n / 2 + 1]) / 2
end

---How far off the data is, per kind of quest, from the quests we've seen.
---@return table { dungeon = { ratio, samples }, zone = { ratio, samples } }
function QuestXP.Ratios()
    if ratios then return ratios end
    local samples = { dungeon = {}, zone = {} }
    for questId in pairs(Seen()) do
        local static = ns.Quests.Static(questId)
        local base = static and static.baseXP and static.baseXP > 0 and SeenBase(questId, static)
        if base then
            local ratio = base / static.baseXP
            if ratio >= MIN_RATIO and ratio <= MAX_RATIO then
                local list = static.inDungeon and samples.dungeon or samples.zone
                list[#list + 1] = ratio
            end
        end
    end
    ratios = {}
    for kind, list in pairs(samples) do
        ratios[kind] = { ratio = Median(list) or 1, samples = #list }
    end
    return ratios
end

---Base XP of a quest (before the level penalty), as Forever really pays it.
---@param static table from Quests.Static (or an Info table)
---@return number? xp
---@return "game"|"scaled"|"data"|nil source
function QuestXP.Base(static)
    local seen = SeenBase(static.id, static)
    if seen then return seen, "game" end
    if not static.baseXP then return nil end
    local kind = QuestXP.Ratios()[static.inDungeon and "dungeon" or "zone"]
    return static.baseXP * kind.ratio, kind.samples > 0 and "scaled" or "data"
end

-- Tell the window a few seconds after learning, so a batch of answers redraws it once.
local firePending = false
local function FireSoon()
    if firePending then return end
    firePending = true
    C_Timer.After(3, function()
        firePending = false
        ns.Fire("LZ_QUEST_XP_LEARNED")
    end)
end

---Remember what the game says a quest gives at your level.
---@param questId number?
---@param xp number?
local function Learn(questId, xp)
    if not questId or questId == 0 or not xp or xp <= 0 or not ns.db then return end
    local level = UnitLevel("player")
    local seen = Seen()
    local old = seen[questId]
    if old and old.xp == xp and old.level == level then return end
    seen[questId] = { xp = xp, level = level }
    ratios = nil
    FireSoon()
end

-- Quest giver and hand-in windows.
local function FromDialog()
    Learn(GetQuestID(), GetRewardXP())
end
ns.On("QUEST_DETAIL", FromDialog)
ns.On("QUEST_COMPLETE", FromDialog)

-- Your quest log: read on login and a moment after it changes.
local scanPending = false
local function ScanLog()
    scanPending = false
    for i = 1, C_QuestLog.GetNumQuestLogEntries() do
        local entry = C_QuestLog.GetInfo(i)
        if entry and not entry.isHeader and entry.questID then
            Learn(entry.questID, GetQuestLogRewardXP(entry.questID))
        end
    end
end
local function ScanSoon()
    if scanPending then return end
    scanPending = true
    C_Timer.After(2, ScanLog)
end
ns.On("PLAYER_ENTERING_WORLD", ScanSoon)
ns.On("QUEST_LOG_UPDATE", ScanSoon)

---------------------------------------------------------------------------
-- Asking the game about quests you don't have. The client can fetch any quest's data from
-- the server (C_QuestLog.RequestLoadQuestByID); QUEST_DATA_LOAD_RESULT says when it arrived,
-- and GetQuestLogRewardXP then gives the real reward, also for quests not in your log.
-- We learned that this works on Forever by reading how ForeverDungeonJournal shows quest XP;
-- this is our own code (see CREDITS.md). A few at a time, so we don't flood the server.
---------------------------------------------------------------------------
local ASK_PER_TICK, TICK_SECONDS = 3, 0.25
local queue, queued, asked, waiting = {}, {}, {}, {}
local ticking = false

local function Tick()
    for _ = 1, ASK_PER_TICK do
        local questId = table.remove(queue, 1)
        if not questId then break end
        queued[questId] = nil
        asked[questId] = true
        local xp = GetQuestLogRewardXP(questId)
        if xp and xp > 0 then
            Learn(questId, xp)
        else
            waiting[questId] = true
            C_QuestLog.RequestLoadQuestByID(questId)
        end
    end
    if #queue > 0 then
        C_Timer.After(TICK_SECONDS, Tick)
    else
        ticking = false
    end
end

ns.On("QUEST_DATA_LOAD_RESULT", function(questId, success)
    if not waiting[questId] then return end
    waiting[questId] = nil
    if success then Learn(questId, GetQuestLogRewardXP(questId)) end
end)

---Ask the game what a quest really gives (once per session).
---@param questId number?
function QuestXP.Ask(questId)
    if not questId or asked[questId] or queued[questId] then return end
    if UnitLevel("player") >= GetMaxPlayerLevel() then return end -- no XP at max level
    queued[questId] = true
    queue[#queue + 1] = questId
    if not ticking then
        ticking = true
        C_Timer.After(TICK_SECONDS, Tick)
    end
end

---Ask about a zone's quests that matter around `level` (not gray, at most 10 levels up).
---@param areaId number
---@param level integer
function QuestXP.AskZone(areaId, level)
    local zone = ns.Index.zones[areaId]
    if not zone then return end
    local gray = ns.Rules.GrayLevel(level)
    for _, questId in ipairs(zone.quests) do
        if not asked[questId] and not queued[questId] then
            local static = ns.Quests.Static(questId)
            if static and static.forPlayer and static.level > gray and static.reqLevel <= level + 10 then
                QuestXP.Ask(questId)
            end
        end
    end
end

-- Dungeon quests near your level, once the quests are warmed up and again as you level.
local function AskDungeons()
    if not ns.Index.ready then return end
    local level = UnitLevel("player")
    for areaId in pairs(ns.Index.zones) do
        if ns.Source.IsDungeon(areaId) then QuestXP.AskZone(areaId, level) end
    end
end
ns.On("LZ_QUESTS_WARM", AskDungeons) -- after the warm-up, so it doesn't add to it
ns.On("PLAYER_LEVEL_UP", function() C_Timer.After(1, AskDungeons) end)

ns.AddCommand("xp", "how quest XP on Forever compares to the quest data", function()
    local r = QuestXP.Ratios()
    local count = 0
    for _ in pairs(Seen()) do count = count + 1 end
    ns.Print(("Quest rewards read from the game: %d quests%s."):format(count,
        #queue > 0 and (" (still asking about %d)"):format(#queue) or ""))
    for _, kind in ipairs({ "zone", "dungeon" }) do
        local k = r[kind]
        local label = kind == "dungeon" and "Dungeon quests" or "Other quests"
        if k.samples > 0 then
            print(("  %s: the game gives %.2fx the data's XP (from %d quests)."):format(label, k.ratio, k.samples))
        else
            print(("  %s: none seen yet, using the data as is."):format(label))
        end
    end
end)

-- Exposed so the offline tests can clear the cache.
function QuestXP._Reset() ratios = nil end
