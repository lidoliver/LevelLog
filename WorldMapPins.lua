-- LevelLog: WorldMapPins
-- Draws mob, item, object and turn-in pins on the World Map ONLY for currently tracked quests.
-- Pin colours and numbers match LevelLog's quest tracker (QuestTracker.lua). Completed objectives
-- drop off the map automatically; completed quests show only their turn-in marker.
-- Uses Blizzard's public MapCanvasDataProviderMixin / MapCanvasPinMixin APIs. Original code.

local _, ns = ...

local WorldMapPins = {}
ns.WorldMapPins = WorldMapPins

local PIN_TEMPLATE = "LevelLogMapPinTemplate"
local MIN_PIN_DIST = 2.8      -- minimum spacing (map %) between stylized spawn pins
local MAX_PINS_PER_OBJ = 24   -- cap per objective so huge zones stay clean and fast

local OBJECTIVE_ICONS = {
    kill = "Interface\\Cursor\\Attack",        -- stylized sword for mobs
    item = "Interface\\Cursor\\LootAll",       -- stylized loot bag for item drops
    object = "Interface\\WorldMap\\GEAR_64GREY", -- crisp World Map gear/cog for interactables
}

local hoveredQuestID = nil

local function IsEnabled()
    return ns.db and ns.db.settings and ns.db.settings.trackedMapPins ~= false
end

---Thin dense spawn points so every camp stays visible without stacking pins on top of each other.
---@param points table[] { {x, y} } in 0-100 map coordinates
---@param minDist number
---@return table[]
local function ThinPoints(points, minDist)
    local kept = {}
    local minDistSq = minDist * minDist
    for _, p in ipairs(points) do
        local tooClose = false
        for _, k in ipairs(kept) do
            local dx, dy = p[1] - k[1], p[2] - k[2]
            if dx * dx + dy * dy < minDistSq then
                tooClose = true
                break
            end
        end
        if not tooClose then
            kept[#kept + 1] = p
            if #kept >= MAX_PINS_PER_OBJ then break end
        end
    end
    return kept
end

---Match a QuestieDB objective against the game's live C_QuestLog.GetQuestObjectives entry.
---@return table? live { text, finished, type }
local function MatchLiveObjective(liveList, name, index, totalMapObjs)
    if not liveList or #liveList == 0 then return nil end
    if name and name ~= "" then
        local low = name:lower()
        local stem = #low > 4 and low:sub(1, #low - 2) or low
        for _, live in ipairs(liveList) do
            local text = live.text and live.text:lower()
            if text and (text:find(low, 1, true) or text:find(stem, 1, true)) then
                return live
            end
        end
    end
    if #liveList == totalMapObjs and liveList[index] then
        return liveList[index]
    end
    return nil
end

---Find a quest's drop chance metadata for an item objective, if known.
local function ObjectiveExtra(info, obj)
    if not info or not info.objectives then return nil end
    for _, o in ipairs(info.objectives) do
        if o.name == obj.name and o.kind == "item" and o.chance then
            return ("%.0f%% drop"):format(o.chance * 100)
        end
    end
    return nil
end

---Project a (0-100) point from `zoneMapID` onto a parent map (e.g. continent) using GetMapRectOnMap.
local function ProjectToMap(zoneMapID, xPct, yPct, parentMapID)
    if not zoneMapID or not C_Map.GetMapRectOnMap then return nil end
    local minX, maxX, minY, maxY = C_Map.GetMapRectOnMap(zoneMapID, parentMapID)
    if not minX or not maxX or not minY or not maxY then return nil end
    if maxX <= minX or maxY <= minY then return nil end
    return minX + (xPct / 100) * (maxX - minX), minY + (yPct / 100) * (maxY - minY)
end

---Find the first zone uiMapID and camp coordinates for an incomplete quest (for continent view).
local function QuestPrimaryCamp(entry)
    local info = entry.info
    if not info then return nil end
    local tried = {}
    local function TryMap(uiMapID)
        if not uiMapID or tried[uiMapID] then return nil end
        tried[uiMapID] = true
        local objs = ns.Map.ObjectivePoints(info, uiMapID)
        for i, obj in ipairs(objs) do
            local live = MatchLiveObjective(entry.objectives, obj.name, i, #objs)
            if (not live or not live.finished) and obj.points and #obj.points > 0 then
                local place, x, y = ns.Map.ObjectivePlace(obj.points, uiMapID)
                if x and y then return uiMapID, x, y, place, live and live.text or obj.name end
            end
        end
        return nil
    end

    if info.zone then
        local m, x, y, place, label = TryMap(ns.Map.UiMapFor(info.zone))
        if m then return m, x, y, place, label end
    end
    -- Cross-zone objectives: check where the quest's objective NPCs spawn.
    local Source = ns.Source
    for _, o in ipairs(info.objectives or {}) do
        for _, npcId in ipairs(o.npcs or {}) do
            for areaId in pairs(Source.Npc.spawns(npcId) or {}) do
                local m, x, y, place, label = TryMap(ns.Map.UiMapFor(areaId))
                if m then return m, x, y, place, label end
            end
        end
    end
    local start = ns.Map.QuestStart(info)
    if start then
        local uiMapID = ns.Map.UiMapFor(start.areaId)
        if uiMapID then return uiMapID, start.x, start.y, ns.Map.PlaceName(start), nil end
    end
    return nil
end

---------------------------------------------------------------------------
-- MapCanvas Pin Mixin (referenced by WorldMapPins.xml)
---------------------------------------------------------------------------
LevelLogMapPinMixin = CreateFromMixins(MapCanvasPinMixin)

function LevelLogMapPinMixin:OnLoad()
    self:SetScalingLimits(1, 0.85, 1.35)

    self.outer = self:CreateTexture(nil, "BACKGROUND", nil, 0)
    self.outer:SetTexture(ns.Art.DOT)
    self.outer:SetPoint("CENTER")

    self.inner = self:CreateTexture(nil, "BORDER", nil, 0)
    self.inner:SetTexture(ns.Art.DOT)
    self.inner:SetPoint("CENTER")

    self.icon = self:CreateTexture(nil, "ARTWORK", nil, 1)
    self.icon:SetPoint("CENTER")
    self.icon:Hide()

    self.num = self:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    self.num:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
    self.num:SetPoint("CENTER", self, "CENTER", 1, 0.5)
    self.num:SetJustifyH("CENTER")
    self.num:SetJustifyV("MIDDLE")
    self.num:Hide()

    self.highlight = self:CreateTexture(nil, "HIGHLIGHT")
    self.highlight:SetTexture("Interface\\Buttons\\UI-Common-MouseHilight")
    self.highlight:SetBlendMode("ADD")
    self.highlight:SetAllPoints()
end

function LevelLogMapPinMixin:ApplyHover(activeQuestID)
    local d = self.data
    if not d then return end
    local isHovered = activeQuestID ~= nil and activeQuestID == d.questID
    local dimOthers = activeQuestID ~= nil and not isHovered
    local super = d.superTracked

    local base = self.baseSize or 18
    self:SetSize(base, base)
    self:SetAlpha(dimOthers and 0.22 or 1)
    if self.inner then self.inner:SetDesaturated(dimOthers) end
    if self.icon then self.icon:SetDesaturated(dimOthers) end

    if d.kind == "turnin" then
        self.icon:SetSize(20, 20)
        self.outer:SetShown(super)
        if super then
            self.outer:SetSize(24, 24)
            self.outer:SetVertexColor(0.96, 0.82, 0.30, 0.8)
        end
    elseif d.kind == "summary" then
        self.outer:SetSize(base, base)
        self.inner:SetSize(base - 4, base - 4)
        if super or isHovered then
            self.outer:SetVertexColor(0.96, 0.82, 0.30, 1)
        else
            self.outer:SetVertexColor(0.14, 0.10, 0.06, 0.95)
        end
    else
        self.outer:SetSize(base, base)
        self.inner:SetSize(base - 4, base - 4)
        self.icon:SetSize(base - 6, base - 6)
        if super or isHovered then
            self.outer:SetVertexColor(0.96, 0.82, 0.30, 1)
        else
            self.outer:SetVertexColor(0.14, 0.10, 0.06, 0.94)
        end
    end

    self:UseFrameLevelType((isHovered or d.kind == "turnin" or super)
        and "PIN_FRAME_LEVEL_SUPER_TRACKED_QUEST" or "PIN_FRAME_LEVEL_ACTIVE_QUEST")
    if self.ApplyFrameLevel then self:ApplyFrameLevel() end
end

function LevelLogMapPinMixin:OnReleased()
    self:SetAlpha(1)
    if self.inner then self.inner:SetDesaturated(false) end
    if self.icon then self.icon:SetDesaturated(false) end
    MapCanvasPinMixin.OnReleased(self)
end

function LevelLogMapPinMixin:OnAcquired(data)
    self.data = data
    self:SetPosition(data.x, data.y)

    local super = data.superTracked
    if data.kind == "turnin" then
        self.baseSize = 22
        self.icon:SetTexture("Interface\\GossipFrame\\ActiveQuestIcon")
        self.icon:SetTexCoord(0, 1, 0, 1)
        self.icon:SetVertexColor(1, 1, 1, 1)
        self.icon:Show()
        self.num:Hide()
        self.inner:Hide()
    elseif data.kind == "summary" then
        local c = data.color
        local showNumbers = ns.db and ns.db.settings and ns.db.settings.trackerNumbers == true
        self.baseSize = showNumbers and 20 or 16
        self.icon:Hide()
        self.outer:Show()
        self.inner:SetVertexColor(c[1] * 0.9, c[2] * 0.9, c[3] * 0.9, 0.94)
        self.inner:Show()
        if showNumbers then
            local idx = data.index or 0
            self.num:SetFont(STANDARD_TEXT_FONT, idx >= 10 and 9 or 10, "OUTLINE")
            local xOff = (idx >= 2 and idx <= 9) and 1.2 or 0.5
            self.num:ClearAllPoints()
            self.num:SetPoint("CENTER", self, "CENTER", xOff, 0.5)
            self.num:SetText(idx > 0 and tostring(idx) or "")
            self.num:Show()
        else
            self.num:Hide()
        end
    else
        local c = data.color
        self.baseSize = super and 21 or 19
        self.outer:Show()
        self.inner:SetVertexColor(c[1], c[2], c[3], 0.92)
        self.inner:Show()
        self.num:Hide()
        local iconPath = OBJECTIVE_ICONS[data.kind] or OBJECTIVE_ICONS.kill
        self.icon:SetTexture(iconPath)
        self.icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)
        self.icon:SetVertexColor(0.98, 0.95, 0.88, 1)
        self.icon:Show()
    end
    self:ApplyHover(hoveredQuestID)
end

function LevelLogMapPinMixin:OnMouseEnter()
    local d = self.data
    if not d then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local showNumbers = ns.db and ns.db.settings and ns.db.settings.trackerNumbers == true
    local numTag = (showNumbers and d.index) and ("|cffffffff#%d|r  "):format(d.index) or ""
    GameTooltip:AddLine(("%s[%d] %s"):format(numTag, d.level, d.title), 1, 0.82, 0)
    if d.kind == "turnin" then
        GameTooltip:AddLine("Ready for turn-in", 0.35, 0.92, 0.45)
    elseif d.progress then
        local line = d.extra and (d.progress .. "  (" .. d.extra .. ")") or d.progress
        GameTooltip:AddLine(line, 1, 1, 1, true)
    elseif d.extra then
        GameTooltip:AddLine(d.extra, 0.82, 0.82, 0.82)
    end
    GameTooltip:Show()
end

function LevelLogMapPinMixin:OnMouseLeave()
    GameTooltip:Hide()
end

function LevelLogMapPinMixin:OnClick(button)
    if button ~= "LeftButton" then return end
    local d = self.data
    if not d then return end
    if d.kind == "summary" and d.zoneMapID then
        self:GetMap():SetMapID(d.zoneMapID)
    end
    if QuestMapFrame_OpenToQuestDetails and not InCombatLockdown() then
        QuestMapFrame_OpenToQuestDetails(d.questID)
    end
end

---------------------------------------------------------------------------
-- MapCanvas DataProvider
---------------------------------------------------------------------------
local provider = CreateFromMixins(MapCanvasDataProviderMixin)

function provider:RemoveAllData()
    self:GetMap():RemoveAllPinsByTemplate(PIN_TEMPLATE)
end

function provider:RefreshAllData()
    self:RemoveAllData()
    if not IsEnabled() or not ns.Index.ready then return end

    local map = self:GetMap()
    local mapID = map and map:GetMapID()
    if not mapID then return end

    local mapInfo = C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
    local isContinent = mapInfo and Enum and Enum.UIMapType and mapInfo.mapType == Enum.UIMapType.Continent
    local superID = C_SuperTrack.GetSuperTrackedQuestID()
    local tracked = ns.QuestTracker.TrackedQuests()

    for _, entry in ipairs(tracked) do
        local info = entry.info
        if info then
            local super = superID == entry.questID
            if isContinent then
                if entry.complete then
                    local finish = ns.Map.QuestEnd(info)
                    local zoneMapID = finish and ns.Map.UiMapFor(finish.areaId)
                    local cx, cy = ProjectToMap(zoneMapID, finish and finish.x or 0, finish and finish.y or 0, mapID)
                    if cx and cy then
                        map:AcquirePin(PIN_TEMPLATE, {
                            kind = "turnin",
                            x = cx, y = cy,
                            questID = entry.questID,
                            title = entry.title,
                            level = entry.level,
                            index = entry.index,
                            color = entry.color,
                            superTracked = super,
                            target = finish.name,
                            place = ns.Map.Where(finish),
                            zoneMapID = zoneMapID,
                        })
                    end
                else
                    local zoneMapID, xPct, yPct, place, progress = QuestPrimaryCamp(entry)
                    local cx, cy = ProjectToMap(zoneMapID, xPct, yPct, mapID)
                    if zoneMapID and cx and cy then
                        local zoneInfo = C_Map.GetMapInfo(zoneMapID)
                        map:AcquirePin(PIN_TEMPLATE, {
                            kind = "summary",
                            x = cx, y = cy,
                            questID = entry.questID,
                            title = entry.title,
                            level = entry.level,
                            index = entry.index,
                            color = entry.color,
                            superTracked = super,
                            progress = progress,
                            place = zoneInfo and zoneInfo.name or place,
                            zoneMapID = zoneMapID,
                        })
                    end
                end
            else
                if entry.complete then
                    local finish = ns.Map.QuestEnd(info)
                    if finish and ns.Map.UiMapFor(finish.areaId) == mapID then
                        map:AcquirePin(PIN_TEMPLATE, {
                            kind = "turnin",
                            x = finish.x / 100,
                            y = finish.y / 100,
                            questID = entry.questID,
                            title = entry.title,
                            level = entry.level,
                            index = entry.index,
                            color = entry.color,
                            superTracked = super,
                            target = finish.name,
                            place = ns.Map.Where(finish),
                        })
                    end
                else
                    local objs = ns.Map.ObjectivePoints(info, mapID)
                    for i, obj in ipairs(objs) do
                        local live = MatchLiveObjective(entry.objectives, obj.name, i, #objs)
                        if (not live or not live.finished) and obj.points and #obj.points > 0 then
                            local extra = ObjectiveExtra(info, obj)
                            local thinned = ThinPoints(obj.points, MIN_PIN_DIST)
                            for _, p in ipairs(thinned) do
                                map:AcquirePin(PIN_TEMPLATE, {
                                    kind = obj.kind,
                                    x = p[1] / 100,
                                    y = p[2] / 100,
                                    questID = entry.questID,
                                    title = entry.title,
                                    level = entry.level,
                                    index = entry.index,
                                    color = entry.color,
                                    superTracked = super,
                                    progress = live and live.text or obj.name,
                                    extra = extra,
                                })
                            end
                        end
                    end
                end
            end
        end
    end
end

local attached = false
local function Attach()
    if attached or not WorldMapFrame or not WorldMapFrame.AddDataProvider then return end
    attached = true
    WorldMapFrame:AddDataProvider(provider)
end

---Highlight all World Map pins belonging to `questID` with a golden glow (nil clears highlight).
---@param questID number?
function WorldMapPins.SetHoveredQuest(questID)
    if hoveredQuestID == questID then return end
    hoveredQuestID = questID
    if not WorldMapFrame or not WorldMapFrame:IsShown() or not WorldMapFrame.EnumeratePinsByTemplate then return end
    for pin in WorldMapFrame:EnumeratePinsByTemplate(PIN_TEMPLATE) do
        if pin.ApplyHover then pin:ApplyHover(hoveredQuestID) end
    end
end

local pendingRefresh = false
function WorldMapPins.Refresh()
    if not attached then Attach() end
    if WorldMapFrame and WorldMapFrame:IsShown() then
        provider:RefreshAllData()
    end
end

local function RefreshSoon()
    if pendingRefresh then return end
    pendingRefresh = true
    C_Timer.After(0.05, function()
        pendingRefresh = false
        WorldMapPins.Refresh()
    end)
end

ns.On("PLAYER_LOGIN", Attach)
for _, event in ipairs({
    "QUEST_WATCH_LIST_CHANGED", "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_TURNED_IN",
    "QUEST_REMOVED", "SUPER_TRACKING_CHANGED", "ZONE_CHANGED", "ZONE_CHANGED_NEW_AREA",
    "LL_INDEX_READY", "LL_QUESTS_WARM",
}) do
    ns.On(event, RefreshSoon)
end

ns.AddCommand("mappins", "toggle World Map pins for tracked quests", function()
    ns.db.settings.trackedMapPins = not IsEnabled()
    WorldMapPins.Refresh()
    ns.Print(IsEnabled() and "World Map pins for tracked quests enabled."
        or "World Map pins for tracked quests hidden.")
end)

-- Exposed for offline tests.
WorldMapPins._ThinPoints = ThinPoints
WorldMapPins._MatchLiveObjective = MatchLiveObjective
