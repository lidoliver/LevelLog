-- LevelLog: QuestTracker
-- Blizzard-style on-screen quest tracker, sorted easiest / lowest level first.
-- Uses WoW's native quest watch list so tracking/untracking stays in sync with the game's Quest
-- Log, LevelLog's Quest log tab, and WorldMapPins.lua. Draws only Blizzard's own atlases, fonts
-- and templates; original code.

local _, ns = ...

local QuestTracker = {}
ns.QuestTracker = QuestTracker

local TRACKER_WIDTH = 260
local HEADER_HEIGHT = 32
local ZONE_HEADER_HEIGHT = 24
local MIN_TRACKER_HEIGHT = 140
local SCROLL_STEP = 36
local GUTTER = 26
local BLOCK_SPACING = 6
local CLUSTER_SPACING = 12
local CLUSTER_RADIUS = 16 -- quests within this map % count as one area you can do together
local LINE_SPACING = 3
local ITEM_BUTTON_SPACE = 32

-- Warm, toned-down cartographic colours shared between the tracker badges and World Map pins.
QuestTracker.COLORS = {
    { 0.82, 0.66, 0.30 }, -- antique gold
    { 0.44, 0.62, 0.74 }, -- slate blue
    { 0.48, 0.68, 0.44 }, -- sage green
    { 0.78, 0.44, 0.36 }, -- terracotta
    { 0.64, 0.50, 0.72 }, -- dusty plum
    { 0.78, 0.56, 0.34 }, -- warm ochre
    { 0.42, 0.66, 0.62 }, -- weathered teal
    { 0.74, 0.48, 0.54 }, -- muted rose
}

local COLOR_HEADER = { 0.75, 0.61, 0 }
local COLOR_HEADER_SUPER = { 0.94, 0.78, 0.12 }
local COLOR_HEADER_HOVER = { 1, 0.82, 0 }
local COLOR_LINE = { 0.8, 0.8, 0.8 }
local COLOR_LINE_HOVER = { 1, 1, 1 }
local COLOR_COMPLETE = { 0.6, 0.6, 0.6 }
local COLOR_READY = { 0.45, 0.90, 0.50 }

local container
local blocks = {}
local zoneHeaders = {}
local blizzardHooked = false
local pendingHideBlizzard = false
local pendingRefresh = false
local capturedAnchor = nil

local function IsEnabled()
    return ns.db and ns.db.settings and ns.db.settings.questTracker ~= false
end

local function CompareEasy(a, b)
    if a.difficulty ~= b.difficulty then return a.difficulty < b.difficulty end
    if a.level ~= b.level then return a.level < b.level end
    if a.kills ~= b.kills then return a.kills < b.kills end
    return a.title < b.title
end

---Match an objective name against C_QuestLog.GetQuestObjectives so we skip finished objectives
---when finding where a quest's remaining work is located.
local function IsObjectiveFinished(liveList, name, index, totalObjs)
    if not liveList or #liveList == 0 then return false end
    if name and name ~= "" then
        local low = name:lower()
        local stem = #low > 4 and low:sub(1, #low - 2) or low
        for _, live in ipairs(liveList) do
            local text = live.text and live.text:lower()
            if text and (text:find(low, 1, true) or text:find(stem, 1, true)) then
                return live.finished == true
            end
        end
    end
    if #liveList == totalObjs and liveList[index] then
        return liveList[index].finished == true
    end
    return false
end

---Primary map position { uiMapID, x, y } (0-100) for a tracked quest: its turn-in if complete,
---otherwise its first unfinished objective camp (preferring `playerMapID`).
local function QuestLocation(entry, playerMapID)
    local info = entry.info
    if not info then return nil end
    if entry.complete then
        local finish = ns.Map.QuestEnd(info)
        if finish then
            local uiMapID = ns.Map.UiMapFor(finish.areaId)
            if uiMapID then return { uiMapID = uiMapID, x = finish.x, y = finish.y } end
        end
    end

    local tried = {}
    local function CampOn(uiMapID)
        if not uiMapID or tried[uiMapID] then return nil end
        tried[uiMapID] = true
        local objs = ns.Map.ObjectivePoints(info, uiMapID)
        for i, obj in ipairs(objs) do
            if not IsObjectiveFinished(entry.objectives, obj.name, i, #objs)
                and obj.points and #obj.points > 0 then
                local _, x, y = ns.Map.ObjectivePlace(obj.points, uiMapID)
                if x and y then return { uiMapID = uiMapID, x = x, y = y } end
            end
        end
        return nil
    end

    if playerMapID then
        local spot = CampOn(playerMapID)
        if spot then return spot end
    end
    if info.zone then
        local spot = CampOn(ns.Map.UiMapFor(info.zone))
        if spot then return spot end
    end
    local Source = ns.Source
    for _, o in ipairs(info.objectives or {}) do
        for _, npcId in ipairs(o.npcs or {}) do
            for areaId in pairs(Source.Npc.spawns(npcId) or {}) do
                local spot = CampOn(ns.Map.UiMapFor(areaId))
                if spot then return spot end
            end
        end
    end
    local start = ns.Map.QuestStart(info)
    if start then
        local uiMapID = ns.Map.UiMapFor(start.areaId)
        if uiMapID then return { uiMapID = uiMapID, x = start.x, y = start.y } end
    end
    return nil
end

local function Dist(ax, ay, bx, by)
    local dx, dy = ax - bx, ay - by
    return math.sqrt(dx * dx + dy * dy)
end

---Group quests in one zone into geographic clusters (single-linkage within CLUSTER_RADIUS),
---sort quests easiest/lowest-level first inside each cluster, and chain the clusters by
---easiness + proximity so you knock out nearby quests together without running back and forth.
local function OrderZoneQuests(entries, startX, startY)
    local radiusSq = CLUSTER_RADIUS * CLUSTER_RADIUS
    local visited = {}
    local clusters = {}

    for i = 1, #entries do
        if not visited[i] then
            visited[i] = true
            local members = { entries[i] }
            local queue, head = { i }, 1
            while queue[head] do
                local cur = entries[queue[head]]
                head = head + 1
                for j = 1, #entries do
                    if not visited[j] then
                        local dx = cur.spot.x - entries[j].spot.x
                        local dy = cur.spot.y - entries[j].spot.y
                        if dx * dx + dy * dy <= radiusSq then
                            visited[j] = true
                            members[#members + 1] = entries[j]
                            queue[#queue + 1] = j
                        end
                    end
                end
            end
            table.sort(members, CompareEasy)
            local sx, sy = 0, 0
            for _, m in ipairs(members) do sx, sy = sx + m.spot.x, sy + m.spot.y end
            clusters[#clusters + 1] = {
                members = members,
                cx = sx / #members,
                cy = sy / #members,
                minDifficulty = members[1].difficulty,
                minLevel = members[1].level,
            }
        end
    end

    -- Chain clusters: easiest + closest to your current spot (or previous cluster).
    local ordered, used = {}, {}
    local curX, curY = startX, startY
    for _ = 1, #clusters do
        local bestIdx, bestKey
        for idx, cl in ipairs(clusters) do
            if not used[idx] then
                local d = (curX and curY) and Dist(curX, curY, cl.cx, cl.cy) or 0
                local key = cl.minDifficulty * 100 + cl.minLevel * 4 + d * 0.45
                if not bestKey or key < bestKey then
                    bestIdx, bestKey = idx, key
                end
            end
        end
        used[bestIdx] = true
        local cl = clusters[bestIdx]
        curX, curY = cl.cx, cl.cy
        for _, m in ipairs(cl.members) do
            ordered[#ordered + 1] = m
        end
    end
    return ordered, clusters
end

---Order a list of tracked quest entries: current zone first, nearby quests clustered together,
---easiest / lowest level first within and across clusters.
local function OrderQuests(list, playerMapID, playerX, playerY)
    local byZone, zoneOrder, unknown = {}, {}, {}
    for _, entry in ipairs(list) do
        local uiMapID = entry.spot and entry.spot.uiMapID
        if uiMapID then
            local bucket = byZone[uiMapID]
            if not bucket then
                bucket = {}
                byZone[uiMapID] = bucket
                zoneOrder[#zoneOrder + 1] = uiMapID
            end
            bucket[#bucket + 1] = entry
        else
            unknown[#unknown + 1] = entry
        end
    end

    -- Pre-sort each zone to find its easiest quest for zone ordering.
    local zoneEasy = {}
    for _, uiMapID in ipairs(zoneOrder) do
        table.sort(byZone[uiMapID], CompareEasy)
        zoneEasy[uiMapID] = byZone[uiMapID][1]
    end
    table.sort(zoneOrder, function(a, b)
        if (a == playerMapID) ~= (b == playerMapID) then return a == playerMapID end
        return CompareEasy(zoneEasy[a], zoneEasy[b])
    end)

    local ordered = {}
    local clusterId = 0
    for _, uiMapID in ipairs(zoneOrder) do
        local sx, sy
        if uiMapID == playerMapID then sx, sy = playerX, playerY end
        local zoneOrdered, clusters = OrderZoneQuests(byZone[uiMapID], sx, sy)
        -- Tag each quest with its cluster id so the UI can separate distinct areas subtly.
        local memberCluster = {}
        for _, cl in ipairs(clusters) do
            clusterId = clusterId + 1
            for _, m in ipairs(cl.members) do memberCluster[m] = clusterId end
        end
        for _, m in ipairs(zoneOrdered) do
            m.cluster = memberCluster[m]
            ordered[#ordered + 1] = m
        end
    end

    table.sort(unknown, CompareEasy)
    if #unknown > 0 then
        clusterId = clusterId + 1
        for _, m in ipairs(unknown) do
            m.cluster = clusterId
            ordered[#ordered + 1] = m
        end
    end
    return ordered
end

---Build a lookup of questID -> Quest Log zone header title as a fallback zone label.
local function LogHeaderMap()
    local map, header = {}, nil
    local count = C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetNumQuestLogEntries() or 0
    for i = 1, count do
        local info = C_QuestLog.GetInfo(i)
        if info then
            if info.isHeader then
                header = info.title
            elseif info.questID then
                map[info.questID] = header
            end
        end
    end
    return map
end

---Currently tracked quests, sorted by zone (current zone first), clustered nearby and easiest first.
---@return table[]
function QuestTracker.TrackedQuests()
    local playerLevel = UnitLevel("player")
    local playerMapID = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local playerX, playerY
    if playerMapID and C_Map.GetPlayerMapPosition then
        local pos = C_Map.GetPlayerMapPosition(playerMapID, "player")
        if pos then
            playerX, playerY = pos.x * 100, pos.y * 100
        end
    end
    local logHeaders = LogHeaderMap()

    local list = {}
    local numWatches = C_QuestLog.GetNumQuestWatches and C_QuestLog.GetNumQuestWatches() or 0
    for i = 1, numWatches do
        local questID = C_QuestLog.GetQuestIDForQuestWatchIndex(i)
        local logIndex = questID and C_QuestLog.GetLogIndexForQuestID(questID)
        local logInfo = logIndex and C_QuestLog.GetInfo(logIndex)
        if questID and logIndex and logInfo and not logInfo.isHeader and not logInfo.isHidden then
            local info = ns.Index.ready and ns.Quests.Info(questID, playerLevel) or nil
            local level = (info and info.level) or logInfo.level or playerLevel
            local difficulty = info and info.difficulty
            if not difficulty then
                difficulty = (ns.Rules.QuestDifficulty({ level = level, elite = false, dungeon = false }, playerLevel))
            end
            local complete = C_QuestLog.IsComplete(questID) == true
            local objectives = {}
            for _, o in ipairs(C_QuestLog.GetQuestObjectives(questID) or {}) do
                if o.text and o.text ~= "" then
                    objectives[#objectives + 1] = { text = o.text, finished = o.finished == true, type = o.type }
                end
            end
            local entry = {
                questID = questID,
                logIndex = logIndex,
                title = (info and info.name) or logInfo.title or ("Quest " .. questID),
                level = level,
                difficulty = difficulty,
                kills = info and info.kills or 0,
                elite = info and info.elite or false,
                info = info,
                complete = complete,
                isAutoComplete = logInfo.isAutoComplete == true,
                objectives = objectives,
            }
            entry.spot = QuestLocation(entry, playerMapID)
            local spotMap = entry.spot and entry.spot.uiMapID
            local mapInfo = spotMap and C_Map.GetMapInfo and C_Map.GetMapInfo(spotMap)
            entry.zoneName = (mapInfo and mapInfo.name)
                or (info and info.zone and ns.Source.ZoneName(info.zone))
                or logHeaders[questID] or "Other"
            list[#list + 1] = entry
        end
    end

    list = OrderQuests(list, playerMapID, playerX, playerY)
    for i, entry in ipairs(list) do
        entry.index = i
        entry.color = QuestTracker.COLORS[(i - 1) % #QuestTracker.COLORS + 1]
    end
    return list
end

QuestTracker._OrderQuests = OrderQuests

local function OpenQuestMap(entry)
    local uiMapID
    if entry.info then
        local spot = entry.complete and ns.Map.QuestEnd(entry.info) or ns.Map.QuestStart(entry.info)
        if spot then uiMapID = ns.Map.UiMapFor(spot.areaId) end
        if not uiMapID and entry.info.zone then uiMapID = ns.Map.UiMapFor(entry.info.zone) end
    end
    if not InCombatLockdown() then
        if QuestMapFrame_OpenToQuestDetails then
            QuestMapFrame_OpenToQuestDetails(entry.questID)
        elseif uiMapID and OpenWorldMap then
            OpenWorldMap(uiMapID)
        end
    elseif uiMapID then
        ns.Print("Open the map after combat to view this quest.")
    end
end

local function PinQuestSpot(entry)
    if not entry.info then return end
    if entry.complete then
        ns.Map.PinQuestEnd(entry.info)
        return
    end
    local uiMapID = entry.info.zone and ns.Map.UiMapFor(entry.info.zone)
    if uiMapID then
        for _, obj in ipairs(ns.Map.ObjectivePoints(entry.info, uiMapID)) do
            if obj.points and #obj.points > 0 then
                local _, x, y = ns.Map.ObjectivePlace(obj.points, uiMapID)
                if x and y and C_Map.CanSetUserWaypointOnMap(uiMapID) then
                    C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(uiMapID, x / 100, y / 100))
                    C_SuperTrack.SetSuperTrackedUserWaypoint(true)
                    if not InCombatLockdown() then OpenWorldMap(uiMapID) end
                    return
                end
            end
        end
    end
    ns.Map.PinQuestStart(entry.info)
end

local function ShowQuestMenu(owner, entry)
    if not MenuUtil or not MenuUtil.CreateContextMenu then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(("[%d] %s"):format(entry.level, entry.title))
        local questID = entry.questID
        if C_SuperTrack.GetSuperTrackedQuestID() ~= questID then
            root:CreateButton("Focus / Super-track", function()
                C_SuperTrack.SetSuperTrackedQuestID(questID)
            end)
        else
            root:CreateButton("Clear focus", function()
                C_SuperTrack.SetSuperTrackedQuestID(0)
            end)
        end
        root:CreateButton("Show on World Map", function() OpenQuestMap(entry) end)
        if entry.info then
            root:CreateButton("Open in LevelLog", function() ns.UI.ShowQuestDetails(questID) end)
            root:CreateButton(entry.complete and "Pin turn-in on map" or "Pin objective on map",
                function() PinQuestSpot(entry) end)
        end
        if C_QuestLog.IsPushableQuest and C_QuestLog.IsPushableQuest(questID) and IsInGroup() then
            root:CreateButton("Share quest", function()
                if QuestUtil and QuestUtil.ShareQuest then
                    QuestUtil.ShareQuest(questID)
                end
            end)
        end
        root:CreateButton("Stop tracking", function()
            C_QuestLog.RemoveQuestWatch(questID)
        end)
        if QuestMapQuestOptions_AbandonQuest then
            root:CreateButton("Abandon quest", function()
                QuestMapQuestOptions_AbandonQuest(questID)
            end)
        end
    end)
end

local function SetHeaderButtonArt(button, collapsed)
    local normal = collapsed and "ui-questtrackerbutton-expand-all" or "ui-questtrackerbutton-collapse-all"
    local pushed = collapsed and "ui-questtrackerbutton-expand-all-pressed" or "ui-questtrackerbutton-collapse-all-pressed"
    if not ns.Theme.Atlas(button:GetNormalTexture(), normal, true) then
        button:SetNormalTexture(collapsed and "Interface\\Buttons\\UI-PlusButton-Up"
            or "Interface\\Buttons\\UI-MinusButton-Up")
    end
    if not ns.Theme.Atlas(button:GetPushedTexture(), pushed, true) then
        button:SetPushedTexture(collapsed and "Interface\\Buttons\\UI-PlusButton-Down"
            or "Interface\\Buttons\\UI-MinusButton-Down")
    end
    if not ns.Theme.Atlas(button:GetHighlightTexture(), "ui-questtrackerbutton-red-highlight", true) then
        button:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    end
end

local function SetZoneButtonArt(button, collapsed)
    local normal = collapsed and "ui-questtrackerbutton-secondary-expand" or "ui-questtrackerbutton-secondary-collapse"
    local pushed = collapsed and "ui-questtrackerbutton-secondary-expand-pressed" or "ui-questtrackerbutton-secondary-collapse-pressed"
    if not ns.Theme.Atlas(button:GetNormalTexture(), normal, true) then
        button:SetNormalTexture(collapsed and "Interface\\Buttons\\UI-PlusButton-Up"
            or "Interface\\Buttons\\UI-MinusButton-Up")
    end
    if not ns.Theme.Atlas(button:GetPushedTexture(), pushed, true) then
        button:SetPushedTexture(collapsed and "Interface\\Buttons\\UI-PlusButton-Down"
            or "Interface\\Buttons\\UI-MinusButton-Down")
    end
    if not ns.Theme.Atlas(button:GetHighlightTexture(), "ui-questtrackerbutton-yellow-highlight", true) then
        button:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    end
end

local function ToggleZoneCollapsed(zoneKey)
    ns.db.settings.trackerZonesCollapsed = ns.db.settings.trackerZonesCollapsed or {}
    local map = ns.db.settings.trackerZonesCollapsed
    map[zoneKey] = not map[zoneKey] or nil
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    QuestTracker.Refresh()
end

local function PaintBlockColors(block, hovered)
    local entry = block.entry
    if not entry then return end
    local super = C_SuperTrack.GetSuperTrackedQuestID() == entry.questID
    local hc = hovered and COLOR_HEADER_HOVER or (super and COLOR_HEADER_SUPER or COLOR_HEADER)
    block.title:SetTextColor(hc[1], hc[2], hc[3])
    for _, line in ipairs(block.lines) do
        if line:IsShown() then
            local lc
            if line.isReady then
                lc = hovered and COLOR_LINE_HOVER or COLOR_READY
            elseif line.finished then
                lc = COLOR_COMPLETE
            else
                lc = hovered and COLOR_LINE_HOVER or COLOR_LINE
            end
            line.text:SetTextColor(lc[1], lc[2], lc[3])
            line.dash:SetTextColor(lc[1], lc[2], lc[3])
        end
    end
end

local function AcquireLine(block, index)
    local line = block.lines[index]
    if line then return line end
    line = CreateFrame("Frame", nil, block)
    line.dash = line:CreateFontString(nil, "OVERLAY", "ObjectiveTrackerLineFont")
    line.dash:SetPoint("TOPLEFT", 0, 0)
    line.dash:SetText(QUEST_DASH or "- ")
    line.text = line:CreateFontString(nil, "OVERLAY", "ObjectiveTrackerLineFont")
    line.text:SetPoint("TOPLEFT", line.dash, "TOPRIGHT", 0, 0)
    line.text:SetPoint("RIGHT", 0, 0)
    line.text:SetJustifyH("LEFT")
    line.text:SetWordWrap(true)
    block.lines[index] = line
    return line
end

local function AcquireBlock(index)
    local block = blocks[index]
    if block then return block end
    block = CreateFrame("Frame", nil, container.content)
    block.lines = {}

    -- Faint horizontal divider shown above a new geographic cluster so nearby quests read as a group.
    block.clusterLine = block:CreateTexture(nil, "BORDER")
    block.clusterLine:SetPoint("TOPLEFT", GUTTER, 7)
    block.clusterLine:SetPoint("TOPRIGHT", -6, 7)
    block.clusterLine:SetHeight(1)
    block.clusterLine:SetColorTexture(0.75, 0.62, 0.30, 0.28)
    block.clusterLine:Hide()

    -- Left POI badge button (numbered colour dot matching World Map pins, or ? when ready).
    -- All even pixel sizes (20 / 16 / 20) + SetAllPoints avoid half-pixel snapping offsets.
    local badge = CreateFrame("Button", nil, block)
    badge:SetSize(20, 20)
    badge:SetPoint("TOPLEFT", 2, 4)
    badge.ring = badge:CreateTexture(nil, "BACKGROUND")
    badge.ring:SetTexture(ns.Art.DOT)
    badge.ring:SetSize(20, 20)
    badge.ring:SetPoint("CENTER")
    badge.dot = badge:CreateTexture(nil, "BORDER")
    badge.dot:SetTexture(ns.Art.DOT)
    badge.dot:SetSize(16, 16)
    badge.dot:SetPoint("CENTER")
    badge.num = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    badge.num:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
    badge.num:SetPoint("CENTER", badge, "CENTER", 1, 0.5)
    badge.num:SetJustifyH("CENTER")
    badge.num:SetJustifyV("MIDDLE")
    badge.turnIn = badge:CreateTexture(nil, "OVERLAY")
    badge.turnIn:SetTexture("Interface\\GossipFrame\\ActiveQuestIcon")
    badge.turnIn:SetSize(18, 18)
    badge.turnIn:SetPoint("CENTER")
    badge.turnIn:Hide()
    badge:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    badge:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    badge:SetScript("OnClick", function(self, mouseButton)
        local entry = self:GetParent().entry
        if not entry then return end
        if mouseButton == "RightButton" then
            ShowQuestMenu(self, entry)
        else
            local cur = C_SuperTrack.GetSuperTrackedQuestID()
            C_SuperTrack.SetSuperTrackedQuestID(cur == entry.questID and 0 or entry.questID)
            PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        end
    end)
    badge:SetScript("OnEnter", function(self)
        local entry = self:GetParent().entry
        if not entry then return end
        PaintBlockColors(self:GetParent(), true)
        if ns.WorldMapPins then ns.WorldMapPins.SetHoveredQuest(entry.questID) end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(("[%d] %s"):format(entry.level, entry.title))
        if entry.info then
            GameTooltip:AddDoubleLine("Difficulty", entry.info.difficultyLabel, 1, 1, 1, 1, 1, 1)
            if entry.info.xp then
                GameTooltip:AddDoubleLine("XP", ns.Short(entry.info.xp), 1, 1, 1, 1, 0.88, 0.5)
            end
        end
        GameTooltip:Show()
    end)
    badge:SetScript("OnLeave", function(self)
        PaintBlockColors(self:GetParent(), false)
        if ns.WorldMapPins then ns.WorldMapPins.SetHoveredQuest(nil) end
        GameTooltip:Hide()
    end)
    block.badge = badge

    block.title = block:CreateFontString(nil, "OVERLAY", "ObjectiveTrackerLineFont")
    block.title:SetPoint("TOPLEFT", GUTTER, 0)
    block.title:SetPoint("RIGHT", -4, 0)
    block.title:SetJustifyH("LEFT")
    block.title:SetWordWrap(true)

    local hit = CreateFrame("Button", nil, block)
    hit:SetPoint("TOPLEFT", GUTTER, 2)
    hit:SetPoint("BOTTOMRIGHT", 0, 0)
    hit:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    hit:SetScript("OnEnter", function(self)
        local parent = self:GetParent()
        PaintBlockColors(parent, true)
        if parent.entry and ns.WorldMapPins then ns.WorldMapPins.SetHoveredQuest(parent.entry.questID) end
    end)
    hit:SetScript("OnLeave", function(self)
        PaintBlockColors(self:GetParent(), false)
        if ns.WorldMapPins then ns.WorldMapPins.SetHoveredQuest(nil) end
    end)
    hit:SetScript("OnClick", function(self, mouseButton)
        local entry = self:GetParent().entry
        if not entry then return end
        if ChatFrameUtil and ChatFrameUtil.TryInsertQuestLinkForQuestID
            and ChatFrameUtil.TryInsertQuestLinkForQuestID(entry.questID) then
            return
        end
        if mouseButton == "RightButton" then
            ShowQuestMenu(self, entry)
        elseif IsModifiedClick("QUESTWATCHTOGGLE") or IsShiftKeyDown() then
            C_QuestLog.RemoveQuestWatch(entry.questID)
        elseif entry.isAutoComplete and entry.complete and ShowQuestComplete then
            ShowQuestComplete(entry.questID)
        else
            OpenQuestMap(entry)
        end
    end)
    block.hit = hit

    -- Optional Blizzard quest item button (for quests with a usable quest item).
    local ok, itemBtn = pcall(CreateFrame, "Button", nil, block, "QuestObjectiveItemButtonTemplate")
    if ok and itemBtn then
        itemBtn:SetPoint("TOPRIGHT", -2, -2)
        itemBtn:Hide()
        block.itemBtn = itemBtn
    end

    blocks[index] = block
    return block
end

---Save the tracker's position always anchored to TOPRIGHT so collapsing or resizing never shifts the top edge.
local function SaveTopPosition()
    if not container then return end
    local top, right = container:GetTop(), container:GetRight()
    local screenW, screenH = UIParent:GetWidth(), UIParent:GetHeight()
    if not top or not right or not screenW or not screenH then return end
    local rightOffset = right - screenW
    local topOffset = top - screenH
    ns.db.settings.trackerPos = { rightOffset = rightOffset, topOffset = topOffset }
    container:ClearAllPoints()
    container:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", rightOffset, topOffset)
end

local function ApplyPosition()
    if not container then return end
    container:ClearAllPoints()
    local pos = ns.db and ns.db.settings and ns.db.settings.trackerPos
    if pos and pos.rightOffset and pos.topOffset then
        container:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", pos.rightOffset, pos.topOffset)
    elseif pos and pos.point then
        -- Migrate older centre/bottom-anchored saved position to TOPRIGHT once.
        container:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
        SaveTopPosition()
    elseif capturedAnchor then
        container:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", capturedAnchor.rightOffset, capturedAnchor.topOffset)
    else
        container:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -55, -240)
    end
end

local function MaxTrackerHeight()
    local screenH = UIParent:GetHeight() or 800
    local maxAllowed = math.max(MIN_TRACKER_HEIGHT, screenH - 120)
    local saved = ns.db and ns.db.settings and ns.db.settings.trackerMaxHeight
    if saved then
        return math.max(MIN_TRACKER_HEIGHT, math.min(maxAllowed, saved))
    end
    return math.max(320, math.min(maxAllowed, screenH - 300))
end

local function CaptureBlizzardAnchor()
    if capturedAnchor or not ObjectiveTrackerFrame then return end
    local top, right = ObjectiveTrackerFrame:GetTop(), ObjectiveTrackerFrame:GetRight()
    local screenW, screenH = UIParent:GetWidth(), UIParent:GetHeight()
    if top and right and screenW and screenH and right > 0 and top > 0 then
        local rightOffset = math.min(-20, right - screenW)
        local topOffset = math.min(-80, top - screenH)
        capturedAnchor = { rightOffset = rightOffset, topOffset = topOffset }
    end
end

local function HideBlizzardTracker()
    if not ObjectiveTrackerFrame then return end
    CaptureBlizzardAnchor()
    if not blizzardHooked then
        blizzardHooked = true
        ObjectiveTrackerFrame:HookScript("OnShow", function(self)
            if not IsEnabled() then return end
            if InCombatLockdown() then
                self:SetAlpha(0)
                pendingHideBlizzard = true
            else
                self:Hide()
            end
        end)
    end
    if InCombatLockdown() then
        ObjectiveTrackerFrame:SetAlpha(0)
        pendingHideBlizzard = true
    else
        ObjectiveTrackerFrame:SetAlpha(1)
        ObjectiveTrackerFrame:Hide()
        pendingHideBlizzard = false
    end
end

local function RestoreBlizzardTracker()
    if not ObjectiveTrackerFrame then return end
    pendingHideBlizzard = false
    ObjectiveTrackerFrame:SetAlpha(1)
    if not InCombatLockdown() then
        ObjectiveTrackerFrame:Show()
        if ObjectiveTrackerFrame.Update then ObjectiveTrackerFrame:Update() end
    end
end

local function ShowHeaderMenu(owner)
    if not MenuUtil or not MenuUtil.CreateContextMenu then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("LevelLog Quest Tracker")
        root:CreateButton(ns.db.settings.trackerCollapsed and "Expand tracker" or "Collapse tracker", function()
            ns.db.settings.trackerCollapsed = not ns.db.settings.trackerCollapsed
            QuestTracker.Refresh()
        end)
        root:CreateCheckbox("Show quest numbers",
            function() return ns.db.settings.trackerNumbers == true end,
            function()
                ns.db.settings.trackerNumbers = not (ns.db.settings.trackerNumbers == true)
                QuestTracker.Refresh()
                if ns.WorldMapPins then ns.WorldMapPins.Refresh() end
            end)
        root:CreateCheckbox("Show tracked pins on World Map",
            function() return ns.db.settings.trackedMapPins ~= false end,
            function()
                ns.db.settings.trackedMapPins = not (ns.db.settings.trackedMapPins ~= false)
                if ns.WorldMapPins then ns.WorldMapPins.Refresh() end
            end)
        root:CreateButton("Open LevelLog", function() ns.UI.Toggle() end)
        root:CreateButton("Reset position & size", function()
            ns.db.settings.trackerPos = nil
            ns.db.settings.trackerMaxHeight = nil
            ApplyPosition()
            QuestTracker.Refresh()
        end)
        root:CreateButton("Switch back to Blizzard tracker", function()
            ns.db.settings.questTracker = false
            QuestTracker.ApplyMode()
            ns.Print("Switched back to Blizzard's quest tracker. Use /ll tracker to enable LevelLog's again.")
        end)
    end)
end

local SCROLL_FADE_HOLD = 1.1 -- seconds the scrollbar stays visible after scrolling stops

local function SetScrollBarTarget(bar, targetAlpha, hold)
    if not bar then return end
    bar.targetAlpha = targetAlpha
    bar.holdRemaining = hold or 0
    if not bar:GetScript("OnUpdate") then
        bar:SetScript("OnUpdate", function(self, elapsed)
            if self.dragging or self.hovered then
                self.targetAlpha = 1
                self.holdRemaining = 0
            elseif self.holdRemaining > 0 then
                self.holdRemaining = self.holdRemaining - elapsed
                if self.holdRemaining <= 0 then
                    self.targetAlpha = 0
                end
            end
            local cur = self:GetAlpha()
            local target = self.targetAlpha or 0
            local speed = target > cur and 8 or 3.5
            local step = elapsed * speed
            if math.abs(target - cur) <= step then
                self:SetAlpha(target)
                if self.holdRemaining <= 0 and not self.dragging and not self.hovered then
                    self:SetScript("OnUpdate", nil)
                end
            elseif target > cur then
                self:SetAlpha(cur + step)
            else
                self:SetAlpha(cur - step)
            end
        end)
    end
end

local function RevealScrollBar(hold)
    if not container or not container.scrollBar or not container.scrollBar:IsShown() then return end
    SetScrollBarTarget(container.scrollBar, 1, hold)
end

local function UpdateScrollVisuals()
    if not container or not container.scroll then return end
    local scroll = container.scroll
    local viewH = scroll:GetHeight()
    local totalH = container.totalContentHeight or 0
    local maxScroll = math.max(0, totalH - viewH)
    local cur = math.max(0, math.min(maxScroll, scroll:GetVerticalScroll()))
    scroll:SetVerticalScroll(cur)

    local bar = container.scrollBar
    if maxScroll <= 1 then
        bar.holdRemaining = 0
        bar:SetScript("OnUpdate", nil)
        bar:SetAlpha(0)
        bar:Hide()
        return
    end
    bar:Show()
    local trackH = math.max(24, bar:GetHeight())
    local thumbH = math.max(26, math.floor(trackH * (viewH / totalH)))
    local travel = math.max(1, trackH - thumbH)
    local offset = (cur / maxScroll) * travel
    bar.thumb:SetHeight(thumbH)
    bar.thumb:ClearAllPoints()
    bar.thumb:SetPoint("TOP", bar, "TOP", 0, -offset)
end

local function ApplyContainerHeight(forceMax)
    if not container then return end
    local maxH = MaxTrackerHeight()
    local maxView = math.max(60, maxH - HEADER_HEIGHT - 14)
    local totalH = container.totalContentHeight or 10
    local viewH = forceMax and maxView or math.min(totalH, maxView)
    container.scroll:SetHeight(viewH)
    container.bg:SetHeight(viewH + 12)
    container:SetHeight(HEADER_HEIGHT + viewH + 14)
    UpdateScrollVisuals()
end

local function Build()
    if container then return end
    container = CreateFrame("Frame", "LevelLogQuestTrackerFrame", UIParent)
    container:SetSize(TRACKER_WIDTH, HEADER_HEIGHT)
    container:SetFrameStrata("LOW")
    container:SetClampedToScreen(true)
    container:SetMovable(true)

    -- Primary header bar matching Blizzard's ObjectiveTrackerContainerHeaderTemplate.
    local header = CreateFrame("Button", nil, container)
    header:SetSize(TRACKER_WIDTH, HEADER_HEIGHT)
    header:SetPoint("TOPLEFT")
    header:EnableMouse(true)
    header:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function()
        container:StartMoving()
    end)
    header:SetScript("OnDragStop", function()
        container:StopMovingOrSizing()
        SaveTopPosition()
    end)
    header:SetScript("OnClick", function(self, mouseButton)
        if mouseButton == "RightButton" then ShowHeaderMenu(self) end
    end)

    local headerBg = header:CreateTexture(nil, "BACKGROUND")
    headerBg:SetPoint("CENTER")
    if not ns.Theme.Atlas(headerBg, "ui-questtracker-primary-objective-header", true) then
        headerBg:SetAllPoints()
        headerBg:SetColorTexture(0.08, 0.06, 0.04, 0.72)
    end

    header.text = header:CreateFontString(nil, "ARTWORK", "ObjectiveTrackerHeaderFont")
    header.text:SetPoint("LEFT", 7, 0)
    header.text:SetWidth(210)
    header.text:SetJustifyH("LEFT")
    header.text:SetText("Quests")

    local minBtn = CreateFrame("Button", nil, header)
    minBtn:SetSize(18, 19)
    minBtn:SetPoint("RIGHT", -1, 0)
    minBtn:SetNormalTexture("Interface\\Buttons\\UI-MinusButton-Up")
    minBtn:SetPushedTexture("Interface\\Buttons\\UI-MinusButton-Down")
    minBtn:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    minBtn:SetScript("OnClick", function()
        ns.db.settings.trackerCollapsed = not ns.db.settings.trackerCollapsed
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        QuestTracker.Refresh()
    end)
    header.minBtn = minBtn
    container.header = header

    -- Soft dark backing behind the tracked quests (subtle, like Blizzard's tracker).
    local bg = container:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", header, "BOTTOMLEFT", -6, 2)
    bg:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 4, 2)
    bg:SetColorTexture(1, 1, 1, 1)
    bg:SetGradient("HORIZONTAL", CreateColor(0, 0, 0, 0.08), CreateColor(0, 0, 0, 0.36))
    container.bg = bg

    -- Scrollable content region; scroll wheel works anywhere over the quest list.
    local scroll = CreateFrame("ScrollFrame", nil, container)
    scroll:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -6)
    scroll:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, -6)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local viewH = self:GetHeight()
        local totalH = container.totalContentHeight or 0
        local maxScroll = math.max(0, totalH - viewH)
        if maxScroll <= 0 then return end
        local nextVal = math.max(0, math.min(maxScroll, self:GetVerticalScroll() - delta * SCROLL_STEP))
        self:SetVerticalScroll(nextVal)
        UpdateScrollVisuals()
        RevealScrollBar(SCROLL_FADE_HOLD)
    end)
    container.scroll = scroll

    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(TRACKER_WIDTH, 10)
    scroll:SetScrollChild(content)
    container.content = content

    -- Stylized Blizzard MinimalScrollBar art, hidden until actively scrolled, hovered or resized.
    local bar = CreateFrame("Frame", nil, container)
    bar:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", 5, 0)
    bar:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", 5, 0)
    bar:SetWidth(8)
    bar:SetAlpha(0)
    bar:EnableMouse(true)

    local trackTop = bar:CreateTexture(nil, "BACKGROUND")
    trackTop:SetPoint("TOP")
    local trackBot = bar:CreateTexture(nil, "BACKGROUND")
    trackBot:SetPoint("BOTTOM")
    local trackMid = bar:CreateTexture(nil, "BACKGROUND")
    if ns.Theme.Atlas(trackTop, "minimal-scrollbar-track-top", true)
        and ns.Theme.Atlas(trackBot, "minimal-scrollbar-track-bottom", true)
        and ns.Theme.Atlas(trackMid, "!minimal-scrollbar-track-middle", false) then
        trackMid:SetPoint("TOP", trackTop, "BOTTOM")
        trackMid:SetPoint("BOTTOM", trackBot, "TOP")
        trackMid:SetWidth(trackTop:GetWidth())
        trackTop:SetAlpha(0.75)
        trackMid:SetAlpha(0.75)
        trackBot:SetAlpha(0.75)
    else
        trackTop:Hide()
        trackBot:Hide()
        trackMid:SetAllPoints()
        trackMid:SetColorTexture(0.08, 0.06, 0.04, 0.55)
    end

    local thumb = CreateFrame("Button", nil, bar)
    thumb:SetWidth(8)
    thumb:SetPoint("TOP")
    local thumbTop = thumb:CreateTexture(nil, "ARTWORK")
    thumbTop:SetPoint("TOP")
    local thumbBot = thumb:CreateTexture(nil, "ARTWORK")
    thumbBot:SetPoint("BOTTOM")
    local thumbMid = thumb:CreateTexture(nil, "ARTWORK")
    local function PaintThumb(suffix)
        local topA = "minimal-scrollbar-small-thumb-top" .. suffix
        local midA = "minimal-scrollbar-small-thumb-middle" .. suffix
        local botA = "minimal-scrollbar-small-thumb-bottom" .. suffix
        if ns.Theme.Atlas(thumbTop, topA, true)
            and ns.Theme.Atlas(thumbBot, botA, true)
            and ns.Theme.Atlas(thumbMid, midA, false) then
            thumbMid:ClearAllPoints()
            thumbMid:SetPoint("TOP", thumbTop, "BOTTOM")
            thumbMid:SetPoint("BOTTOM", thumbBot, "TOP")
            thumbMid:SetWidth(thumbTop:GetWidth())
        else
            thumbTop:Hide()
            thumbBot:Hide()
            thumbMid:ClearAllPoints()
            thumbMid:SetAllPoints()
            local bright = suffix ~= ""
            thumbMid:SetColorTexture(bright and 0.95 or 0.78, bright and 0.80 or 0.64, bright and 0.36 or 0.28, 0.9)
        end
    end
    PaintThumb("")

    bar:SetScript("OnEnter", function()
        bar.hovered = true
        RevealScrollBar(0)
    end)
    bar:SetScript("OnLeave", function()
        bar.hovered = false
        if not bar.dragging then SetScrollBarTarget(bar, 0, 0.4) end
    end)
    thumb:SetScript("OnEnter", function()
        bar.hovered = true
        if not bar.dragging then PaintThumb("-over") end
        RevealScrollBar(0)
    end)
    thumb:SetScript("OnLeave", function()
        bar.hovered = false
        if not bar.dragging then
            PaintThumb("")
            SetScrollBarTarget(bar, 0, 0.4)
        end
    end)
    thumb:SetScript("OnMouseDown", function(_, mouseButton)
        if mouseButton ~= "LeftButton" then return end
        bar.dragging = true
        PaintThumb("-down")
        RevealScrollBar(0)
        local scale = container:GetEffectiveScale()
        local _, startY = GetCursorPosition()
        startY = startY / scale
        local startScroll = scroll:GetVerticalScroll()
        thumb:SetScript("OnUpdate", function()
            local _, curY = GetCursorPosition()
            curY = curY / scale
            local viewH = scroll:GetHeight()
            local totalH = container.totalContentHeight or 0
            local maxScroll = math.max(0, totalH - viewH)
            local travel = math.max(1, bar:GetHeight() - thumb:GetHeight())
            local nextVal = startScroll + ((startY - curY) / travel) * maxScroll
            scroll:SetVerticalScroll(math.max(0, math.min(maxScroll, nextVal)))
            UpdateScrollVisuals()
        end)
    end)
    thumb:SetScript("OnMouseUp", function()
        bar.dragging = false
        thumb:SetScript("OnUpdate", nil)
        PaintThumb(thumb:IsMouseOver() and "-over" or "")
        if not bar.hovered then SetScrollBarTarget(bar, 0, 0.6) end
    end)
    bar.thumb = thumb
    bar:Hide()
    container.scrollBar = bar

    -- Subtle outline shown only while dragging the bottom resize handle.
    local guide = CreateFrame("Frame", nil, container)
    guide:SetPoint("TOPLEFT", header, "BOTTOMLEFT", -4, 2)
    guide:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", 4, 0)
    ns.Theme.Border(guide, { 0.88, 0.72, 0.28, 0.55 }, 1)
    guide:Hide()
    container.resizeGuide = guide

    -- Bottom resize edge + subtle corner grip (drag up/down to set max height before scrolling).
    local function StartResize()
        local scale = container:GetEffectiveScale()
        local _, startY = GetCursorPosition()
        startY = startY / scale
        local startH = container:GetHeight()
        guide:Show()
        container:SetScript("OnUpdate", function()
            local _, curY = GetCursorPosition()
            curY = curY / scale
            local screenH = UIParent:GetHeight() or 800
            local maxAllowed = math.max(MIN_TRACKER_HEIGHT, screenH - 120)
            local newH = math.max(MIN_TRACKER_HEIGHT, math.min(maxAllowed, startH + (startY - curY)))
            ns.db.settings.trackerMaxHeight = math.floor(newH + 0.5)
            ApplyContainerHeight(true)
            RevealScrollBar(SCROLL_FADE_HOLD)
        end)
    end
    local function StopResize()
        container:SetScript("OnUpdate", nil)
        guide:Hide()
        ApplyContainerHeight(false)
    end

    local resizeBar = CreateFrame("Button", nil, container)
    resizeBar:SetPoint("BOTTOMLEFT", 0, -2)
    resizeBar:SetPoint("BOTTOMRIGHT", 0, -2)
    resizeBar:SetHeight(10)
    resizeBar:SetFrameLevel(scroll:GetFrameLevel() + 5)
    local resizeLine = resizeBar:CreateTexture(nil, "ARTWORK")
    resizeLine:SetPoint("LEFT", 10, 0)
    resizeLine:SetPoint("RIGHT", -16, 0)
    resizeLine:SetHeight(2)
    resizeLine:SetColorTexture(0.88, 0.72, 0.28, 0.6)
    resizeLine:Hide()
    local grip = resizeBar:CreateTexture(nil, "OVERLAY")
    grip:SetSize(12, 12)
    grip:SetPoint("BOTTOMRIGHT", 2, 1)
    grip:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetAlpha(0.28)
    resizeBar:SetScript("OnEnter", function()
        resizeLine:Show()
        grip:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
        grip:SetAlpha(0.95)
    end)
    resizeBar:SetScript("OnLeave", function()
        resizeLine:Hide()
        grip:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
        grip:SetAlpha(0.28)
    end)
    resizeBar:SetScript("OnMouseDown", function(_, mouseButton)
        if mouseButton == "LeftButton" then StartResize() end
    end)
    resizeBar:SetScript("OnMouseUp", StopResize)
    container.resizeBar = resizeBar

    ApplyPosition()
end

local function AcquireZoneHeader(index)
    local h = zoneHeaders[index]
    if h then return h end
    h = CreateFrame("Button", nil, container.content)
    h:SetSize(TRACKER_WIDTH, ZONE_HEADER_HEIGHT)
    h:RegisterForClicks("LeftButtonUp")
    local bg = h:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("CENTER")
    if not ns.Theme.Atlas(bg, "UI-QuestTracker-Secondary-Objective-Header", true) then
        bg:SetAllPoints()
        bg:SetColorTexture(0.08, 0.06, 0.04, 0.55)
    end
    h.text = h:CreateFontString(nil, "ARTWORK", "ObjectiveTrackerFont13")
    h.text:SetPoint("LEFT", 7, 0)
    h.text:SetPoint("RIGHT", -22, 0)
    h.text:SetJustifyH("LEFT")
    h.text:SetWordWrap(false)
    h.text:SetShadowOffset(1, -1)
    h.text:SetTextColor(0.92, 0.83, 0.58)
    local minBtn = CreateFrame("Button", nil, h)
    minBtn:SetSize(16, 16)
    minBtn:SetPoint("RIGHT", -1, 0)
    minBtn:SetNormalTexture("Interface\\Buttons\\UI-MinusButton-Up")
    minBtn:SetPushedTexture("Interface\\Buttons\\UI-MinusButton-Down")
    minBtn:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    minBtn:SetScript("OnClick", function()
        if h.zoneKey then ToggleZoneCollapsed(h.zoneKey) end
    end)
    h:SetScript("OnClick", function()
        if h.zoneKey then ToggleZoneCollapsed(h.zoneKey) end
    end)
    h:SetScript("OnEnter", function() h.text:SetTextColor(1, 0.92, 0.68) end)
    h:SetScript("OnLeave", function() h.text:SetTextColor(0.92, 0.83, 0.58) end)
    h.minBtn = minBtn
    zoneHeaders[index] = h
    return h
end

function QuestTracker.Refresh()
    if not container then return end
    if not IsEnabled() then
        container:Hide()
        return
    end

    local tracked = QuestTracker.TrackedQuests()
    if #tracked == 0 then
        container:Hide()
        return
    end

    container:Show()
    local collapsed = ns.db.settings.trackerCollapsed == true
    SetHeaderButtonArt(container.header.minBtn, collapsed)
    container.header.text:SetText(collapsed and ("Quests (%d)"):format(#tracked) or "Quests")
    container.scroll:SetShown(not collapsed)
    container.bg:SetShown(not collapsed)
    container.resizeBar:SetShown(not collapsed)
    if collapsed then
        container.scrollBar:Hide()
        container:SetHeight(HEADER_HEIGHT)
        return
    end

    local zoneCollapsed = ns.db.settings.trackerZonesCollapsed or {}
    local zoneCounts = {}
    for _, entry in ipairs(tracked) do
        local zk = entry.zoneName or "Other"
        zoneCounts[zk] = (zoneCounts[zk] or 0) + 1
    end

    local playerLevel = UnitLevel("player")
    local superID = C_SuperTrack.GetSuperTrackedQuestID()
    local y = 2
    local shownBlocks = 0
    local shownHeaders = 0
    local prevZone, prevCluster = nil, nil

    for _, entry in ipairs(tracked) do
        local zoneKey = entry.zoneName or "Other"
        local isZoneFolded = zoneCollapsed[zoneKey] == true
        local newZone = zoneKey ~= prevZone

        if newZone then
            if prevZone ~= nil then y = y + 4 end
            shownHeaders = shownHeaders + 1
            local zh = AcquireZoneHeader(shownHeaders)
            zh.zoneKey = zoneKey
            SetZoneButtonArt(zh.minBtn, isZoneFolded)
            local zc = zoneCounts[zoneKey] or 0
            zh.text:SetText(isZoneFolded and ("%s (%d)"):format(zoneKey, zc) or zoneKey)
            zh:ClearAllPoints()
            zh:SetPoint("TOPLEFT", 0, -y)
            zh:Show()
            y = y + ZONE_HEADER_HEIGHT + 4
            prevZone = zoneKey
            prevCluster = nil
        end

        if not isZoneFolded then
            local blockIdx = shownBlocks + 1
            local block = AcquireBlock(blockIdx)
            block.entry = entry
            local newCluster = (not newZone) and prevCluster ~= nil and entry.cluster ~= prevCluster
            if newCluster then y = y + (CLUSTER_SPACING - BLOCK_SPACING) end
            block.clusterLine:SetShown(newCluster)

            -- Quest item button (usable special item).
            local hasItem = false
            if block.itemBtn and GetQuestLogSpecialItemInfo then
                local link, _, _, showWhenComplete = GetQuestLogSpecialItemInfo(entry.logIndex)
                if link and (not entry.complete or showWhenComplete) then
                    hasItem = true
                    if not InCombatLockdown() then
                        pcall(block.itemBtn.SetUp, block.itemBtn, entry.logIndex)
                        block.itemBtn:Show()
                    end
                elseif not InCombatLockdown() then
                    block.itemBtn:Hide()
                end
            end

            local rightPad = hasItem and ITEM_BUTTON_SPACE or 8
            local textWidth = TRACKER_WIDTH - GUTTER - rightPad

            -- POI badge on the left.
            local super = superID == entry.questID
            local showNumbers = ns.db and ns.db.settings and ns.db.settings.trackerNumbers == true
            local c = entry.color
            if entry.complete then
                block.badge.turnIn:Show()
                block.badge.num:Hide()
                block.badge.dot:Hide()
                block.badge.ring:SetShown(super)
                if super then
                    block.badge.ring:SetSize(20, 20)
                    block.badge.ring:SetVertexColor(1, 0.85, 0.2, 0.95)
                end
            else
                block.badge.turnIn:Hide()
                block.badge.ring:SetSize(showNumbers and 20 or 16, showNumbers and 20 or 16)
                block.badge.dot:SetSize(showNumbers and 16 or 12, showNumbers and 16 or 12)
                if showNumbers then
                    block.badge.num:SetFont(STANDARD_TEXT_FONT, entry.index >= 10 and 9 or 10, "OUTLINE")
                    -- Measured optical centre for Friz Quadrata digits inside the 20px circle:
                    -- digits 2-9 carry extra right-side advance width so they need +1.2px X.
                    local xOff = (entry.index >= 2 and entry.index <= 9) and 1.2 or 0.5
                    block.badge.num:ClearAllPoints()
                    block.badge.num:SetPoint("CENTER", block.badge, "CENTER", xOff, 0.5)
                    block.badge.num:SetText(tostring(entry.index))
                    block.badge.num:Show()
                else
                    block.badge.num:Hide()
                end
                block.badge.dot:Show()
                block.badge.dot:SetVertexColor(c[1] * 0.9, c[2] * 0.9, c[3] * 0.9, 0.95)
                block.badge.ring:Show()
                if super then
                    block.badge.ring:SetVertexColor(1, 0.88, 0.22, 1)
                else
                    block.badge.ring:SetVertexColor(0.08, 0.06, 0.04, 0.9)
                end
            end

            block.title:SetWidth(textWidth)
            local lvlTag = ns.Rules.Colorize(playerLevel, entry.level, ("[%d]"):format(entry.level))
            block.title:SetText(lvlTag .. " " .. entry.title)
            local blockY = math.max(15, block.title:GetStringHeight()) + 2

            -- Objective lines (or "Ready for turn-in" when complete).
            local lineCount = 0
            local function AddLine(text, finished, isReady)
                lineCount = lineCount + 1
                local line = AcquireLine(block, lineCount)
                line.finished = finished
                line.isReady = isReady
                line:ClearAllPoints()
                line:SetPoint("TOPLEFT", GUTTER + 4, -blockY)
                line:SetWidth(textWidth - 4)
                line.text:SetText(text)
                local h = math.max(13, line.text:GetStringHeight())
                line:SetHeight(h)
                line:Show()
                blockY = blockY + h + LINE_SPACING
            end

            if entry.complete then
                local finish = entry.info and ns.Map.QuestEnd(entry.info)
                local where = finish and ns.Map.PlaceName(finish)
                AddLine(where and ("Ready for turn-in: " .. where) or "Ready for turn-in", false, true)
            elseif #entry.objectives > 0 then
                for _, o in ipairs(entry.objectives) do
                    AddLine(o.text, o.finished, false)
                end
            else
                AddLine("In progress", false, false)
            end

            for j = lineCount + 1, #block.lines do
                block.lines[j]:Hide()
            end

            if hasItem and blockY < 28 then blockY = 28 end

            block:ClearAllPoints()
            block:SetPoint("TOPLEFT", 0, -y)
            block:SetSize(TRACKER_WIDTH, blockY)
            block.hit:ClearAllPoints()
            block.hit:SetPoint("TOPLEFT", GUTTER, 2)
            block.hit:SetPoint("BOTTOMRIGHT", -rightPad, 0)
            block:Show()
            PaintBlockColors(block, false)

            y = y + blockY + BLOCK_SPACING
            prevCluster = entry.cluster
            shownBlocks = shownBlocks + 1
        end
    end

    for i = shownHeaders + 1, #zoneHeaders do
        zoneHeaders[i]:Hide()
    end
    for i = shownBlocks + 1, #blocks do
        blocks[i]:Hide()
        if blocks[i].itemBtn and not InCombatLockdown() then blocks[i].itemBtn:Hide() end
    end

    local contentHeight = math.max(10, y)
    container.totalContentHeight = contentHeight
    container.content:SetHeight(contentHeight)
    ApplyContainerHeight(false)
end

local function RefreshSoon()
    if pendingRefresh then return end
    pendingRefresh = true
    C_Timer.After(0.05, function()
        pendingRefresh = false
        QuestTracker.Refresh()
    end)
end

function QuestTracker.ApplyMode()
    Build()
    if IsEnabled() then
        HideBlizzardTracker()
        ApplyPosition()
        QuestTracker.Refresh()
    else
        container:Hide()
        RestoreBlizzardTracker()
    end
end

ns.On("PLAYER_LOGIN", function()
    -- Slight delay so EditMode finishes placing ObjectiveTrackerFrame before we mirror its anchor.
    C_Timer.After(0.5, function()
        QuestTracker.ApplyMode()
    end)
end)

ns.On("PLAYER_REGEN_ENABLED", function()
    if pendingHideBlizzard and IsEnabled() then
        HideBlizzardTracker()
    end
    RefreshSoon()
end)

for _, event in ipairs({
    "QUEST_WATCH_LIST_CHANGED", "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_TURNED_IN",
    "QUEST_REMOVED", "SUPER_TRACKING_CHANGED", "PLAYER_LEVEL_UP", "ZONE_CHANGED",
    "ZONE_CHANGED_NEW_AREA", "LL_INDEX_READY", "LL_QUESTS_WARM",
}) do
    ns.On(event, RefreshSoon)
end

ns.AddCommand("tracker", "toggle LevelLog's quest tracker (or: /ll tracker numbers | reset)", function(args)
    if args == "reset" then
        ns.db.settings.trackerPos = nil
        ns.db.settings.trackerMaxHeight = nil
        ApplyPosition()
        QuestTracker.Refresh()
        ns.Print("Quest tracker position and size reset.")
        return
    elseif args == "numbers" then
        ns.db.settings.trackerNumbers = not (ns.db.settings.trackerNumbers == true)
        QuestTracker.Refresh()
        if ns.WorldMapPins then ns.WorldMapPins.Refresh() end
        ns.Print(ns.db.settings.trackerNumbers and "Quest tracker numbers shown." or "Quest tracker numbers hidden.")
        return
    end
    ns.db.settings.questTracker = not IsEnabled()
    QuestTracker.ApplyMode()
    ns.Print(IsEnabled() and "LevelLog quest tracker enabled (clustered nearby, easiest first)."
        or "Switched back to Blizzard's quest tracker.")
end)
