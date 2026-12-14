-- LevelLog: Source
-- The only file that talks to QuestieDB. Everything else asks this file, so if
-- QuestieDB's API changes, this is the one place to fix.
--
-- QuestieDB is a separate addon (GPL-3.0 / see its LICENSE.md) that the player installs.
-- We call its public API at runtime (LibQuestieDB, documented in its src/api.lua). We do not copy
-- its code or data into this addon. See CREDITS.md.
-- Original code.

local _, ns = ...

local Source = {}
ns.Source = Source

-- The QuestieDB contract version this file was written against (LibQuestieDB.RequireContract).
local CONTRACT = 5

local floor = math.floor

---True when bit `bitValue` (a power of two) is set in `mask`.
---Forever's race masks go past 32 bits (Skyborne races are 2^32 and 2^33), and WoW's bit
---library works on 32-bit numbers, so we test bits with plain arithmetic instead.
---@param mask number
---@param bitValue number
---@return boolean
local function HasBit(mask, bitValue)
    return floor(mask / bitValue) % 2 == 1
end
Source.HasBit = HasBit

---QuestieDB ships some zone tables as Lua source text ("return { ... }") that the reader
---loads when needed. Load one, or return an empty table.
local function LoadTable(text)
    if type(text) == "table" then return text end
    if type(text) ~= "string" then return {} end
    local chunk = loadstring(text)
    if not chunk then return {} end
    local ok, result = pcall(chunk)
    return ok and type(result) == "table" and result or {}
end

---Copy `override` over `base` (override wins).
local function Merge(base, override)
    for k, v in pairs(override) do base[k] = v end
    return base
end

---Connect to QuestieDB. Returns false and a message when it's missing or too old/new.
---@return boolean ok
---@return string? message
function Source.Init()
    local lib = rawget(_G, "LibQuestieDB")
    if type(lib) ~= "table" or not lib.Quest then
        return false, "QuestieDB is not loaded. Install and enable QuestieDB (it comes with Questie)."
    end
    local ok, message = lib.RequireContract(CONTRACT)
    if not ok then return false, message end

    Source.lib = lib
    Source.Quest = lib.Quest
    Source.Npc = lib.Npc
    Source.Item = lib.Item
    Source.version = C_AddOns.GetAddOnMetadata(lib.addonName or "QuestieDB", "Version") or "?"

    local zoneDB = lib.Support.Get("ZoneDB")
    local zp = zoneDB and zoneDB.private or {}
    Source.subToParent = Merge(LoadTable(zp.subZoneToParentZone), LoadTable(zp.subZoneToParentZoneOverride))
    Source.areaToUiMap = Merge(LoadTable(zp.areaIdToUiMapId), LoadTable(zp.areaIdToUiMapIdOverride))
    Source.uiMapToArea = Merge(LoadTable(zp.uiMapIdToAreaId), LoadTable(zp.uiMapIdToAreaIdOverride))

    -- Dungeons: { [areaId] = { name, alternativeAreaIds, parentZone, entrances } }
    Source.dungeons = zp.dungeons or {}
    Source.dungeonAlias = {}
    for areaId, entry in pairs(Source.dungeons) do
        for _, alt in ipairs(entry[2] or {}) do
            Source.dungeonAlias[alt] = areaId
        end
    end

    -- Quest XP: { [questId] = { questLevel, xp } }, the full reward at the quest's own level.
    local questXP = lib.Support.Get("QuestXP")
    Source.questXP = questXP and questXP.db or {}

    Source.player = Source.ReadPlayer()
    Source.ownRaceBits, Source.otherRaceBits = Source.FactionRaceBits()
    return true
end

---Race bits that belong to the player's faction and to the other faction.
---Built from QuestieDB's faction masks, one bit at a time (see HasBit for why).
---@return number[] own
---@return number[] other
function Source.FactionRaceBits()
    local enum = Source.lib.Enum
    local masks = enum.factionRaceMasks or {}
    local ownMask = masks[Source.player.faction] or 0
    local otherMask = masks[Source.player.faction == "Horde" and "Alliance" or "Horde"] or 0
    local own, other = {}, {}
    for _, bitValue in pairs(enum.raceMaskById or {}) do
        if HasBit(ownMask, bitValue) then own[#own + 1] = bitValue end
        if HasBit(otherMask, bitValue) then other[#other + 1] = bitValue end
    end
    return own, other
end

---Which faction a quest is for: "both", "own" (player's faction only) or "other".
---@param questId number
---@return "both"|"own"|"other"
function Source.QuestSide(questId)
    local races = Source.Quest.requiredRaces(questId)
    if not races or races == 0 then return "both" end
    local own, other = false, false
    for _, bitValue in ipairs(Source.ownRaceBits) do
        if HasBit(races, bitValue) then own = true break end
    end
    for _, bitValue in ipairs(Source.otherRaceBits) do
        if HasBit(races, bitValue) then other = true break end
    end
    if own and other then return "both" end
    if other then return "other" end
    return own and "own" or "both"
end

---Who is playing: faction, race bit and class bit, used to filter quests.
function Source.ReadPlayer()
    local lib = Source.lib
    local _, _, raceID = UnitRace("player")
    local _, classFile = UnitClass("player")
    local faction = UnitFactionGroup("player")
    return {
        faction = faction,                                  -- "Alliance" / "Horde"
        factionLetter = faction == "Horde" and "H" or "A",  -- QuestieDB's friendlyToFaction spelling
        raceBit = lib.Enum.raceMaskById and lib.Enum.raceMaskById[raceID],
        classBit = lib.Enum.classKeys and lib.Enum.classKeys[classFile],
    }
end

---Walk subzones up to their zone ("Northshire Valley" -> "Elwynn Forest"), and dungeon
---wings to their dungeon.
---@param areaId number
---@return number
function Source.ParentZone(areaId)
    local alias = Source.dungeonAlias[areaId]
    if alias then return alias end
    for _ = 1, 5 do
        local parent = Source.subToParent[areaId]
        if not parent or parent == areaId or parent == 0 then break end
        areaId = parent
    end
    return areaId
end

---@param areaId number
---@return boolean
function Source.IsDungeon(areaId)
    return Source.dungeons[areaId] ~= nil
end

---Zone name in the client's language.
---@param areaId number
---@return string
function Source.ZoneName(areaId)
    local name = C_Map.GetAreaInfo(areaId)
    if name and name ~= "" then return name end
    local dungeon = Source.dungeons[areaId]
    return dungeon and dungeon[1] or ("Zone " .. areaId)
end

---QuestieDB only maps a dungeon's first floor: try the other floors of the same map group.
local function AreaFromMapGroup(uiMapID)
    local group = C_Map.GetMapGroupID(uiMapID)
    if not group then return nil end
    for _, member in ipairs(C_Map.GetMapGroupMembersInfo(group) or {}) do
        local areaId = Source.uiMapToArea[member.mapID]
        if areaId then return areaId end
    end
    return nil
end

local dungeonByName -- [localized name] = areaId, built on first use
---Inside an instance with no usable map: find the dungeon by the instance's name.
local function AreaFromInstanceName()
    local inInstance = IsInInstance()
    if not inInstance then return nil end
    if not dungeonByName then
        dungeonByName = {}
        for areaId in pairs(Source.dungeons) do
            local name = C_Map.GetAreaInfo(areaId)
            if name then dungeonByName[name:lower()] = areaId end
        end
    end
    local name = GetInstanceInfo()
    if not name then return nil end
    name = name:lower()
    return dungeonByName[name] or dungeonByName["the " .. name] or dungeonByName[name:gsub("^the ", "")]
end

---The area the player is standing in, as a QuestieDB zone id (or nil). Inside a dungeon this is
---the dungeon, on any of its floors.
---@return number?
function Source.CurrentZone()
    local uiMapID = C_Map.GetBestMapForUnit("player")
    local areaId
    -- Walk up from a subzone/floor map to its zone map.
    for _ = 1, 4 do
        if not uiMapID then break end
        local info = C_Map.GetMapInfo(uiMapID)
        if not info then break end
        if info.mapType == Enum.UIMapType.Dungeon then
            areaId = Source.uiMapToArea[uiMapID] or AreaFromMapGroup(uiMapID)
            break
        end
        if info.mapType == Enum.UIMapType.Zone then
            areaId = Source.uiMapToArea[uiMapID]
            break
        end
        uiMapID = info.parentMapID
    end
    areaId = areaId or AreaFromInstanceName()
    return areaId and Source.ParentZone(areaId) or nil
end

---Can this character ever take the quest (race and class)?
---@param questId number
---@return boolean
function Source.IsForPlayer(questId)
    local Quest, player = Source.Quest, Source.player
    local races = Quest.requiredRaces(questId)
    if races and races ~= 0 and player.raceBit and not HasBit(races, player.raceBit) then
        return false
    end
    local classes = Quest.requiredClasses(questId)
    if classes and classes ~= 0 and player.classBit and not HasBit(classes, player.classBit) then
        return false
    end
    return true
end

---Full XP for a quest at its own level, or nil when QuestieDB has no number for it.
---@param questId number
---@return number?
function Source.QuestBaseXP(questId)
    local entry = Source.questXP[questId]
    return entry and entry[2] or nil
end

---------------------------------------------------------------------------
-- Drop chances. QuestieDB ships three tables for quest items (read in place, not copied):
--   corrections  Questie's hand fixes; a value, or a pointer to one of the other two tables
--   cmangos      private-server data, good for items that only drop while on the quest
--   wowhead      Wowhead's crowd-sourced rates (collected by Questie's scripts)
-- We check them in that order, the same order Questie uses, for the reasons Questie gives in
-- the comments of its Database/DropTables/dropDB.lua (Wowhead doesn't filter its numbers to
-- players who were on the quest, so quest-only drops look too rare there). Our own code.
---------------------------------------------------------------------------
local POINTS_TO_WOWHEAD, POINTS_TO_CMANGOS = -1, -2
local drops -- loaded on first use: { corrections, cmangos, wowhead }

local function LoadDrops()
    local lib = Source.lib
    local data = lib.Support.Get("QuestieClassicItemDrops") or {}
    local corrections = lib.Support.Get("QuestieItemDropCorrections") or {}
    local keys = lib.Enum.dropCorrectionKeys or {}
    POINTS_TO_WOWHEAD = keys.WOWHEAD or POINTS_TO_WOWHEAD
    POINTS_TO_CMANGOS = keys.PSERVER or POINTS_TO_CMANGOS
    drops = {
        corrections = type(corrections.Era) == "table" and corrections.Era or {},
        cmangos = LoadTable(data.cmangosData),
        wowhead = LoadTable(data.wowheadData),
    }
end

local function Lookup(tbl, itemId, npcId)
    local byNpc = tbl[itemId]
    return byNpc and byNpc[npcId]
end

---Chance (in percent) that `npcId` drops `itemId`, and where the number came from.
---@param itemId number
---@param npcId number
---@return number? percent
---@return string? source "questie" | "cmangos" | "wowhead"
function Source.DropChance(itemId, npcId)
    if not drops then LoadDrops() end
    local corrected = Lookup(drops.corrections, itemId, npcId)
    if corrected then
        if corrected >= 0 then return corrected, "questie" end
        local pointed = (corrected == POINTS_TO_WOWHEAD and Lookup(drops.wowhead, itemId, npcId))
            or (corrected == POINTS_TO_CMANGOS and Lookup(drops.cmangos, itemId, npcId))
        if pointed then
            return pointed, corrected == POINTS_TO_WOWHEAD and "wowhead" or "cmangos"
        end
    end
    local value = Lookup(drops.cmangos, itemId, npcId)
    if value then return value, "cmangos" end
    value = Lookup(drops.wowhead, itemId, npcId)
    if value then return value, "wowhead" end
    return nil
end

---Average level of an NPC, or nil.
---@param npcId number
---@return number?
function Source.NpcLevel(npcId)
    local lo, hi = Source.Npc.minLevel(npcId), Source.Npc.maxLevel(npcId)
    if not lo and not hi then return nil end
    lo, hi = lo or hi, hi or lo
    return (lo + hi) / 2
end

---Is this NPC something the player fights (not friendly to their faction)?
---@param npcId number
---@return boolean
function Source.IsEnemy(npcId)
    local friendly = Source.Npc.friendlyToFaction(npcId)
    return not (friendly and friendly:find(Source.player.factionLetter, 1, true))
end

---Has this character finished the quest?
---@param questId number
---@return boolean
function Source.IsDone(questId)
    return C_QuestLog.IsQuestFlaggedCompleted(questId) == true
end

---Is the quest in the quest log right now?
---@param questId number
---@return boolean
function Source.IsActive(questId)
    return C_QuestLog.GetLogIndexForQuestID(questId) ~= nil
end
