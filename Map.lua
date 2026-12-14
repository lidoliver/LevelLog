-- LevelLog: Map
-- Where quests start and end: map positions, place names ("Sentinel Hill" instead of an NPC
-- name), and map pins.
--   Pins use the game's own map pin (C_Map.SetUserWaypoint), the same one you get from
--   Ctrl-clicking the map, so it also shows on the minimap and in the world.
--   Place names come from, in order: what the game called the place when you stood at that
--   NPC (learned while you play), the area name the world map shows at that spot (needs the
--   area explored on this character), the nearest flight point, or the zone with coordinates.
-- Original code.

local _, ns = ...

local Map = {}
ns.Map = Map

-- Within this distance (fraction of the zone map) of a flight point, you're "at" that town.
local TOWN_RADIUS = 0.07

local taxiCache = {}   -- [uiMapID] = { { name, x, y } }
local placeCache = {}  -- [questId .. ":start" / ":end"] = place text

---The game map for a QuestieDB area (a subzone falls back to its zone's map).
---@param areaId number
---@return number? uiMapID
local function UiMapFor(areaId)
    local Source = ns.Source
    local uiMapID = Source.areaToUiMap[areaId]
    if not uiMapID or uiMapID == 0 then
        uiMapID = Source.areaToUiMap[Source.ParentZone(areaId)]
    end
    if uiMapID == 0 then return nil end
    return uiMapID
end

Map.UiMapFor = UiMapFor

---First usable spawn point, preferring one in `preferredZone`.
---QuestieDB coordinates are percentages (0-100); -1,-1 means "inside an instance".
---@return table? { areaId, x, y }
local function PickSpawn(spawns, preferredZone)
    if not spawns then return nil end
    local fallback
    for areaId, points in pairs(spawns) do
        for _, point in ipairs(points) do
            local x, y = point[1], point[2]
            if x and y and x >= 0 and y >= 0 and UiMapFor(areaId) then
                local spot = { areaId = areaId, x = x, y = y }
                if preferredZone and ns.Source.ParentZone(areaId) == preferredZone then
                    return spot
                end
                fallback = fallback or spot
                break
            end
        end
    end
    return fallback
end

---Where an NPC or object from a startedBy/finishedBy list stands.
---@param list table { [1] = npcIds, [2] = objectIds }
---@param preferredZone number?
---@return table? { areaId, x, y, name, npcId? }
local function Locate(list, preferredZone)
    if not list then return nil end
    local Source = ns.Source
    for _, npcId in ipairs(list[1] or {}) do
        local spot = PickSpawn(Source.Npc.spawns(npcId), preferredZone)
        if spot then
            spot.name, spot.npcId = Source.Npc.name(npcId), npcId
            return spot
        end
    end
    local Object = Source.lib.Object
    for _, objectId in ipairs(list[2] or {}) do
        local spot = PickSpawn(Object.spawns(objectId), preferredZone)
        if spot then
            spot.name = Object.name(objectId)
            return spot
        end
    end
    return nil
end

---Where a quest starts: its quest giver (NPC) or the object you click (wanted posters...).
---Quests that start from an item you loot have no fixed place.
---@param info table from Quests.Static
---@return table? spot
function Map.QuestStart(info)
    return Locate(ns.Source.Quest.startedBy(info.id), info.zone)
end

---Where you hand a quest in.
---@param info table from Quests.Static
---@return table? spot
function Map.QuestEnd(info)
    return Locate(ns.Source.Quest.finishedBy(info.id), info.zone)
end

---------------------------------------------------------------------------
-- Place names
---------------------------------------------------------------------------

---Flight points on a map: { name = "Sentinel Hill", x, y } (0-1 map coordinates).
local function TaxiNodes(uiMapID)
    local nodes = taxiCache[uiMapID]
    if nodes then return nodes end
    nodes = {}
    if C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap then
        for _, node in ipairs(C_TaxiMap.GetTaxiNodesForMap(uiMapID) or {}) do
            if node.name and node.position then
                -- "Sentinel Hill, Westfall" -> "Sentinel Hill"
                nodes[#nodes + 1] = { name = node.name:match("^([^,]+)") or node.name,
                    x = node.position.x, y = node.position.y }
            end
        end
    end
    taxiCache[uiMapID] = nodes
    return nodes
end

---Name of the explored area at a map position: what the world map shows when you hover there.
local function ExploredAreaName(uiMapID, x, y)
    if not (C_MapExplorationInfo and C_MapExplorationInfo.GetExploredAreaIDsAtPosition) then return nil end
    for _, areaID in ipairs(C_MapExplorationInfo.GetExploredAreaIDsAtPosition(uiMapID, CreateVector2D(x, y)) or {}) do
        local name = C_Map.GetAreaInfo(areaID)
        if name and name ~= "" then return name end
    end
    return nil
end

---A readable name for where a spot is.
---@param spot table from QuestStart/QuestEnd
---@return string name
---@return boolean named false when it's only the zone with coordinates (may improve later)
function Map.PlaceName(spot)
    local Source = ns.Source
    local zoneName = Source.ZoneName(Source.ParentZone(spot.areaId))
    local learned = spot.npcId and ns.db.places[spot.npcId]
    if learned and learned ~= "" then return learned, true end

    local uiMapID = UiMapFor(spot.areaId)
    if uiMapID then
        local x, y = spot.x / 100, spot.y / 100
        local explored = ExploredAreaName(uiMapID, x, y)
        if explored and explored ~= zoneName then return explored, true end
        local best, bestDistance
        for _, node in ipairs(TaxiNodes(uiMapID)) do
            local distance = math.sqrt((node.x - x) ^ 2 + (node.y - y) ^ 2)
            if distance < TOWN_RADIUS and (not bestDistance or distance < bestDistance) then
                best, bestDistance = node.name, distance
            end
        end
        if best then return best, true end
    end
    -- A subzone QuestieDB already knows (spawn stored under it) is a fine name too.
    if Source.ParentZone(spot.areaId) ~= spot.areaId then
        return Source.ZoneName(spot.areaId), true
    end
    return ("%s (%.0f, %.0f)"):format(zoneName, spot.x, spot.y), false
end

---Place and zone in one line: "Sentinel Hill, Westfall", or "Westfall (56, 48)" when the
---place has no name.
---@param spot table
---@return string
function Map.Where(spot)
    local place, named = Map.PlaceName(spot)
    if not named then return place end
    local zoneName = ns.Source.ZoneName(ns.Source.ParentZone(spot.areaId))
    if place == zoneName then return place end
    return ("%s, %s"):format(place, zoneName)
end

---Where a quest starts, as text: "Sentinel Hill", "Elwynn Forest (42, 65)", or the item.
---@param info table from Quests.Static
---@return string
function Map.StartPlace(info)
    local key = info.id .. ":start"
    local cached = placeCache[key]
    if cached then return cached end
    local spot = Map.QuestStart(info)
    local text, named = "?", true
    if spot then
        text, named = Map.PlaceName(spot)
    elseif info.startsFromItem then
        text = "Item: " .. (info.starter or "?")
    end
    if named then placeCache[key] = text end -- coordinates may turn into a name once explored
    return text
end

-- Learn place names: when a quest giver talks to you, remember the subzone you're standing in
-- for that NPC. Account-wide, kept in LevelLogDB.places.
local function LearnPlace()
    local guid = UnitGUID("npc")
    if not guid or (issecretvalue and issecretvalue(guid)) then return end
    local kind, _, _, _, _, idText = strsplit("-", guid)
    local npcId = tonumber(idText)
    if (kind ~= "Creature" and kind ~= "Vehicle") or not npcId then return end
    local place = GetSubZoneText()
    if not place or place == "" or (issecretvalue and issecretvalue(place)) then return end
    if ns.db.places[npcId] ~= place then
        ns.db.places[npcId] = place
        placeCache = {}
    end
end
for _, event in ipairs({ "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "GOSSIP_SHOW", "QUEST_GREETING" }) do
    ns.On(event, LearnPlace)
end

---------------------------------------------------------------------------
-- Where the objectives are: spawn points of what you kill, loot or click
---------------------------------------------------------------------------

-- More points than this for one objective add nothing on a small map.
local MAX_POINTS_PER_OBJECTIVE = 150

---Spawn points of NPCs or objects on one map, appended to `points`.
local function AddSpawns(points, ids, spawnsOf, uiMapID)
    for _, id in ipairs(ids or {}) do
        for areaId, list in pairs(spawnsOf(id) or {}) do
            if UiMapFor(areaId) == uiMapID then
                for _, point in ipairs(list) do
                    if #points >= MAX_POINTS_PER_OBJECTIVE then return end
                    local x, y = point[1], point[2]
                    if x and y and x >= 0 and y >= 0 then points[#points + 1] = { x, y } end
                end
            end
        end
    end
end

-- Spawn points closer than this (in map percent) count as the same camp.
local CAMP_RADIUS = 6

---Where most of an objective's spawn points are: the subzone at the busiest camp, or its
---coordinates when that part of the map isn't explored yet.
---@param points table[] { {x, y} } in map percent, from Map.ObjectivePoints
---@param uiMapID number
---@return string? place
---@return number? x
---@return number? y
function Map.ObjectivePlace(points, uiMapID)
    if not points or #points == 0 then return nil end
    local best, bestCount = points[1], -1
    for _, p in ipairs(points) do
        local near = 0
        for _, other in ipairs(points) do
            if (p[1] - other[1]) ^ 2 + (p[2] - other[2]) ^ 2 < CAMP_RADIUS ^ 2 then near = near + 1 end
        end
        if near > bestCount then best, bestCount = p, near end
    end
    local x, y = best[1], best[2]
    local mapInfo = C_Map.GetMapInfo(uiMapID)
    local name = ExploredAreaName(uiMapID, x / 100, y / 100)
    if name and name ~= (mapInfo and mapInfo.name) then return name, x, y end
    return ("%.0f, %.0f"):format(x, y), x, y
end

---Collect raw { [areaId] = { {x, y} } } points on `uiMapID`, appended to `points`.
local function AddRawSpawns(points, spawns, uiMapID)
    if type(spawns) ~= "table" then return end
    for areaId, list in pairs(spawns) do
        if UiMapFor(areaId) == uiMapID and type(list) == "table" then
            for _, point in ipairs(list) do
                if #points >= MAX_POINTS_PER_OBJECTIVE then return end
                local x, y = point[1], point[2]
                if x and y and x >= 0 and y >= 0 then points[#points + 1] = { x, y } end
            end
        end
    end
end

---Where a quest's objectives are on one map: mobs to kill, mobs or objects that drop the items,
---objects to use, trigger locations and extra/source-item interactables.
---@param info table from Quests.Static
---@param uiMapID number
---@return table[] { { name, kind = "kill"|"item"|"object", points = { {x, y} }, elsewhere = bool } }
function Map.ObjectivePoints(info, uiMapID)
    local Source = ns.Source
    local Quest, Item, Object = Source.Quest, Source.Item, Source.lib.Object
    local result = {}
    local function Add(name, kind, npcs, objects)
        local points = {}
        AddSpawns(points, npcs, Source.Npc.spawns, uiMapID)
        AddSpawns(points, objects, Object.spawns, uiMapID)
        result[#result + 1] = { name = name or "?", kind = kind, points = points,
            elsewhere = #points == 0 and (#(npcs or {}) + #(objects or {})) > 0 }
    end
    local listedItems = {}
    for _, o in ipairs(info.objectives) do
        if o.kind == "kill" then
            Add(o.name, "kill", o.npcs, nil)
        else
            listedItems[o.item] = true
            Add(o.name, "item", o.npcs or Item.npcDrops(o.item), Item.objectDrops(o.item))
        end
    end
    -- Objectives the kill estimate leaves out: items that only come from world objects, and
    -- direct object interactables.
    local objectives = Quest.objectives(info.id) or {}
    local hasUnlocatedItem = false
    for _, objective in ipairs(objectives[3] or {}) do
        local itemId = objective[1]
        if not listedItems[itemId] then
            local objDrops = Item.objectDrops(itemId)
            if objDrops and #objDrops > 0 then
                listedItems[itemId] = true
                Add(Item.name(itemId), "object", nil, objDrops)
            else
                hasUnlocatedItem = true
            end
        end
    end
    for _, objective in ipairs(objectives[2] or {}) do
        Add(objective[2] or Object.name(objective[1]), "object", nil, { objective[1] })
    end
    -- Required source items (e.g. "Wood Bundle" world objects that produce the quest's objective item).
    if hasUnlocatedItem and Quest.requiredSourceItems then
        for _, itemId in ipairs(Quest.requiredSourceItems(info.id) or {}) do
            if not listedItems[itemId] then
                local objDrops = Item.objectDrops(itemId)
                local npcDrops = Item.npcDrops(itemId)
                if objDrops and #objDrops > 0 then
                    listedItems[itemId] = true
                    Add(Item.name(itemId), "object", nil, objDrops)
                elseif npcDrops and #npcDrops > 0 then
                    listedItems[itemId] = true
                    Add(Item.name(itemId), "item", npcDrops, nil)
                end
            end
        end
    end
    -- Trigger endpoints (e.g. "Place the grim message", explore/use spots).
    local trig = Quest.triggerEnd and Quest.triggerEnd(info.id)
    if type(trig) == "table" and type(trig[2]) == "table" then
        local points = {}
        AddRawSpawns(points, trig[2], uiMapID)
        local hasAny = next(trig[2]) ~= nil
        if #points > 0 or hasAny then
            result[#result + 1] = { name = trig[1] or info.name, kind = "object", points = points,
                elsewhere = #points == 0 and hasAny }
        end
    end
    -- Extra objectives (QuestieDB interactables, special items/altars/spots).
    local extras = Quest.extraObjectives and Quest.extraObjectives(info.id)
    if type(extras) == "table" then
        for _, ex in ipairs(extras) do
            if type(ex) == "table" then
                local points, npcs, objects = {}, {}, {}
                if type(ex[1]) == "table" then AddRawSpawns(points, ex[1], uiMapID) end
                if type(ex[5]) == "table" then
                    for _, ref in ipairs(ex[5]) do
                        if ref[1] == "object" then objects[#objects + 1] = ref[2]
                        elseif ref[1] == "monster" then npcs[#npcs + 1] = ref[2] end
                    end
                end
                AddSpawns(points, npcs, Source.Npc.spawns, uiMapID)
                AddSpawns(points, objects, Object.spawns, uiMapID)
                local kind = (#objects > 0 or type(ex[1]) == "table") and "object" or "kill"
                local hasAny = type(ex[1]) == "table" and next(ex[1]) ~= nil or (#npcs + #objects) > 0
                if #points > 0 or hasAny then
                    result[#result + 1] = { name = ex[3] or info.name, kind = kind, points = points,
                        elsewhere = #points == 0 and hasAny }
                end
            end
        end
    end
    return result
end

---------------------------------------------------------------------------
-- Pins
---------------------------------------------------------------------------

---Pin a spot on the map, make it the tracked pin, and open the map there.
---@param spot table
---@param what string what the pin is for, for the chat message
local function Pin(spot, what)
    local Source = ns.Source
    local uiMapID = UiMapFor(spot.areaId)
    if not uiMapID or not C_Map.CanSetUserWaypointOnMap(uiMapID) then
        ns.Print(("Can't put a pin on the map for %s."):format(Source.ZoneName(spot.areaId)))
        return
    end
    C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(uiMapID, spot.x / 100, spot.y / 100))
    C_SuperTrack.SetSuperTrackedUserWaypoint(true)
    ns.Print(("Pinned %s (%s): %s at %.1f, %.1f"):format(what, spot.name or "?", Map.Where(spot), spot.x, spot.y))
    if InCombatLockdown() then
        ns.Print("Open the map after combat to see it.")
        return
    end
    OpenWorldMap(uiMapID)
end

---Pin where a quest starts.
---@param info table from Quests.Static / Quests.Info
function Map.PinQuestStart(info)
    local spot = Map.QuestStart(info)
    if spot then return Pin(spot, "start of " .. info.name) end
    if info.startsFromItem then
        ns.Print(("%s starts from an item (%s), so it has no fixed place."):format(info.name, info.starter or "?"))
    else
        ns.Print(("No map position known for where %s starts."):format(info.name))
    end
end

---Pin where a quest is handed in.
---@param info table from Quests.Static / Quests.Info
function Map.PinQuestEnd(info)
    local spot = Map.QuestEnd(info)
    if spot then return Pin(spot, "turn-in of " .. info.name) end
    ns.Print(("No map position known for where %s is handed in."):format(info.name))
end
