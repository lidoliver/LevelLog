-- LevelingJournal: Art
-- Visual pieces built from Blizzard's own game art (loaded from the game's files by path, atlas
-- name or file ID, nothing copied into this addon):
--   * MapView  - a zone's world map, drawn from the same map tiles the world map uses
--                (C_Map.GetMapArtLayerTextures), as a banner or a small map with markers.
--                Classic-style maps are a blank base plus one overlay image per area. Leveling Journal
--                draws them all (fully explored) from Data/MapData.lua, Blizzard's own overlay
--                table; for maps not in it, only the areas you've explored, like the world map.
--   * RankBar  - a progress bar in the style of the profession skill bar.
--   * Icon     - inline icons for list cells (quest !, ?, done tick, skull, star).
-- Layout idea (zone art behind headers, map with markers) inspired by the look of Dungeon
-- Journal by Exehn; none of its files or code are used. See CREDITS.md.
-- Original code.

local _, ns = ...

local Art = {}
ns.Art = Art

---------------------------------------------------------------------------
-- Icons for text: |T...|t (texture file) or |A...|a (atlas).
---------------------------------------------------------------------------
local function Texture(path, size, gray)
    if gray then
        -- |Tpath:height:width:offsetX:offsetY:texW:texH:left:right:top:bottom:r:g:b|t
        return ("|T%s:%d:%d:0:0:16:16:0:16:0:16:140:140:140|t"):format(path, size, size)
    end
    return ("|T%s:%d:%d|t"):format(path, size, size)
end

Art.ICON = {
    available = Texture("Interface\\GossipFrame\\AvailableQuestIcon", 14),
    locked = Texture("Interface\\GossipFrame\\AvailableQuestIcon", 14, true),
    active = Texture("Interface\\GossipFrame\\ActiveQuestIcon", 14),
    done = Texture("Interface\\RaidFrame\\ReadyCheck-Ready", 13),
    elite = Texture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull", 12),
    star = "|A:auctionhouse-icon-favorite:12:12|a",
}

---------------------------------------------------------------------------
-- MapView
---------------------------------------------------------------------------
local MapView = {}

---Show a zone's map. mode "cover" fills the whole view (cropping, for banners);
---"fit" shows the whole map (letterboxed, for a small map with markers).
---@return boolean shown false when the game has no map art for it
function MapView:SetMap(uiMapID, mode)
    self.uiMapID = uiMapID
    for _, tile in ipairs(self.tiles) do tile:Hide() end
    for _, tile in ipairs(self.overlayTiles) do tile:Hide() end
    self:ClearMarkers()
    local layers = uiMapID and C_Map.GetMapArtLayers(uiMapID)
    local layer = layers and layers[1]
    local files = layer and C_Map.GetMapArtLayerTextures(uiMapID, 1)
    if not layer or not files or #files == 0 then
        self.layer = nil
        return false
    end
    self.layer = layer

    local width, height = self:GetSize()
    local scaleX, scaleY = width / layer.layerWidth, height / layer.layerHeight
    local scale = (mode == "cover") and math.max(scaleX, scaleY) or math.min(scaleX, scaleY)
    self.scale = scale
    -- Centre the map in the view.
    self.offsetX = (width - layer.layerWidth * scale) / 2
    self.offsetY = (height - layer.layerHeight * scale) / 2

    -- Tiles come row by row, left to right.
    local columns = math.ceil(layer.layerWidth / layer.tileWidth)
    for i, fileID in ipairs(files) do
        local tile = self.tiles[i]
        if not tile then
            tile = self.canvas:CreateTexture(nil, "BACKGROUND")
            self.tiles[i] = tile
        end
        local column, row = (i - 1) % columns, math.floor((i - 1) / columns)
        tile:SetTexture(fileID, nil, nil, "TRILINEAR") -- smooth when shrunk
        tile:SetSize(layer.tileWidth * scale, layer.tileHeight * scale)
        tile:ClearAllPoints()
        tile:SetPoint("TOPLEFT", self.canvas, "TOPLEFT",
            self.offsetX + column * layer.tileWidth * scale, -(self.offsetY + row * layer.tileHeight * scale))
        tile:Show()
    end
    self:DrawExplored(uiMapID, layer, scale)
    return true
end

---Size of the image file holding n pixels of overlay art: the next power of two, 16 at least.
local function FileSize(n)
    local size = 16
    while size < n do size = size * 2 end
    return size
end

---The map's area overlays: all of them from MapData, or the explored ones from the game.
---@return table[] { textureWidth, textureHeight, offsetX, offsetY, fileDataIDs }
local function AreaOverlays(uiMapID)
    local data = ns.MapData and C_Map.GetMapArtID and ns.MapData.overlays[C_Map.GetMapArtID(uiMapID) or 0]
    if data then
        local areas = {}
        for i, entry in ipairs(data) do
            areas[i] = { textureWidth = entry[1], textureHeight = entry[2], offsetX = entry[3],
                offsetY = entry[4], fileDataIDs = { select(5, unpack(entry)) } }
        end
        return areas
    end
    local explored = {}
    if C_MapExplorationInfo and C_MapExplorationInfo.GetExploredMapTextures then
        for _, area in ipairs(C_MapExplorationInfo.GetExploredMapTextures(uiMapID) or {}) do
            if not area.isShownByMouseOver then explored[#explored + 1] = area end
        end
    end
    return explored
end

---Draw the map's areas on top of the blank base map. Each area image is cut into tiles the
---size of the base map's tiles; the last row and column are only partly used.
function MapView:DrawExplored(uiMapID, layer, scale)
    local used = 0
    local tileW, tileH = layer.tileWidth, layer.tileHeight
    for _, area in ipairs(AreaOverlays(uiMapID)) do
        local wide = math.ceil(area.textureWidth / tileW)
        local tall = math.ceil(area.textureHeight / tileH)
        for row = 1, tall do
            local pixelH = (row < tall) and tileH or (area.textureHeight - (tall - 1) * tileH)
            local fileH = (row < tall) and tileH or FileSize(pixelH)
            for column = 1, wide do
                local fileID = area.fileDataIDs[(row - 1) * wide + column]
                if fileID then
                    local pixelW = (column < wide) and tileW or (area.textureWidth - (wide - 1) * tileW)
                    local fileW = (column < wide) and tileW or FileSize(pixelW)
                    used = used + 1
                    local tile = self.overlayTiles[used]
                    if not tile then
                        tile = self.canvas:CreateTexture(nil, "BORDER")
                        self.overlayTiles[used] = tile
                    end
                    tile:SetDrawLayer("BORDER", area.isDrawOnTopLayer and 1 or 0)
                    tile:SetTexture(fileID, nil, nil, "TRILINEAR")
                    tile:SetTexCoord(0, pixelW / fileW, 0, pixelH / fileH)
                    tile:SetSize(pixelW * scale, pixelH * scale)
                    tile:ClearAllPoints()
                    tile:SetPoint("TOPLEFT", self.canvas, "TOPLEFT",
                        self.offsetX + (area.offsetX + (column - 1) * tileW) * scale,
                        -(self.offsetY + (area.offsetY + (row - 1) * tileH) * scale))
                    tile:Show()
                end
            end
        end
    end
end

function MapView:ClearMarkers()
    for _, marker in ipairs(self.markers) do marker:Hide() end
    for _, dot in ipairs(self.dots) do dot:Hide() end
    self.usedMarkers, self.usedDots = 0, 0
end

-- A soft round dot: the circular portrait mask, tinted.
Art.DOT = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

---Small coloured dots (spawn points), below the clickable markers. Points are { x, y } in 0-100.
function MapView:AddDots(points, r, g, b, size)
    if not self.layer then return end
    size = size or 5
    for _, point in ipairs(points) do
        self.usedDots = self.usedDots + 1
        local dot = self.dots[self.usedDots]
        if not dot then
            dot = self.canvas:CreateTexture(nil, "OVERLAY")
            dot:SetTexture(Art.DOT)
            self.dots[self.usedDots] = dot
        end
        dot:SetVertexColor(r, g, b, 0.9)
        dot:SetSize(size, size)
        dot:ClearAllPoints()
        dot:SetPoint("CENTER", self.canvas, "TOPLEFT",
            self.offsetX + point[1] / 100 * self.layer.layerWidth * self.scale,
            -(self.offsetY + point[2] / 100 * self.layer.layerHeight * self.scale))
        dot:Show()
    end
end

---An inline coloured dot for text (legends).
function Art.DotIcon(r, g, b, size)
    size = size or 9
    return ("|T%s:%d:%d:0:0:16:16:0:16:0:16:%d:%d:%d|t"):format(Art.DOT, size, size, r * 255, g * 255, b * 255)
end

---Put a clickable marker on the map. x, y are percentages (0-100) on this map.
function MapView:AddMarker(x, y, icon, tooltip, onClick)
    if not self.layer then return end
    self.usedMarkers = self.usedMarkers + 1
    local marker = self.markers[self.usedMarkers]
    if not marker then
        marker = CreateFrame("Button", nil, self)
        marker:SetSize(18, 18)
        marker:SetFrameLevel(self:GetFrameLevel() + 3)
        marker.icon = marker:CreateTexture(nil, "OVERLAY")
        marker.icon:SetAllPoints()
        marker:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
        marker:SetScript("OnEnter", function(button)
            GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
            for i, line in ipairs(button.tooltip) do
                if i == 1 then GameTooltip:AddLine(line) else GameTooltip:AddLine(line, 1, 1, 1, true) end
            end
            GameTooltip:AddLine("Click to pin it on your map.", 0, 1, 0)
            GameTooltip:Show()
        end)
        marker:SetScript("OnLeave", function() GameTooltip:Hide() end)
        self.markers[self.usedMarkers] = marker
    end
    marker.icon:SetTexture(icon)
    marker.tooltip = tooltip
    marker:SetScript("OnClick", onClick)
    marker:ClearAllPoints()
    marker:SetPoint("CENTER", self.canvas, "TOPLEFT",
        self.offsetX + x / 100 * self.layer.layerWidth * self.scale,
        -(self.offsetY + y / 100 * self.layer.layerHeight * self.scale))
    marker:Show()
end

---A view of a zone's map art. Clips to its own size; without width/height it fills its parent
---(the size is read each time SetMap is called).
---@param parent Frame
---@param width number?
---@param height number?
---@return Frame view with :SetMap(uiMapID, mode), :AddMarker(x, y, icon, tooltipLines, onClick), :ClearMarkers()
function Art.CreateMapView(parent, width, height)
    local view = CreateFrame("Frame", nil, parent)
    if width and height then view:SetSize(width, height) else view:SetAllPoints() end
    view:SetClipsChildren(true)
    view.canvas = CreateFrame("Frame", nil, view)
    view.canvas:SetAllPoints()
    view.tiles, view.overlayTiles, view.markers, view.dots = {}, {}, {}, {}
    view.usedMarkers, view.usedDots = 0, 0
    for name, fn in pairs(MapView) do view[name] = fn end
    return view
end

---The loading screen of a dungeon or raid, from MapData. Falls back through the dungeon's
---other area ids, the way QuestieDB groups them.
---@param areaId number
---@return number? fileID
---@return integer? kind 1 = classic (4:3 squeezed into a square file), 2 = 16:9 letterboxed
function Art.LoadingScreen(areaId)
    local screens = ns.MapData and ns.MapData.loadingScreens
    if not screens then return nil end
    local entry = screens[areaId] or screens[ns.Source.dungeonAlias[areaId] or 0]
    if not entry then
        local dungeon = ns.Source.dungeons[areaId]
        for _, alt in ipairs(dungeon and dungeon[2] or {}) do
            entry = entry or screens[alt]
        end
    end
    if not entry then return nil end
    return entry[1], entry[2]
end

-- The picture part of each kind of loading screen (texture coordinates), measured from the
-- files: classic ones have the WoW logo band on top and a frame around; Forever's have bars.
local SCREEN_ART = {
    [1] = { left = 0.03, right = 0.97, top = 0.24, bottom = 0.81, aspect = 4 / 3 },
    [2] = { left = 0, right = 1, top = 0.195, bottom = 0.85, aspect = 16 / 9 },
}

---Texture coordinates that show a loading screen's picture in a box of `boxAspect`
---(width / height) without stretching: the picture area, trimmed evenly on its long side.
---@param kind integer from Art.LoadingScreen
---@param boxAspect number
---@return number left, number right, number top, number bottom
function Art.LoadingScreenCrop(kind, boxAspect)
    local art = SCREEN_ART[kind] or SCREEN_ART[1]
    local w, h = art.right - art.left, art.bottom - art.top
    -- How wide the picture area really is on screen, as width / height.
    local areaAspect = (w * art.aspect) / h
    local left, right, top, bottom = art.left, art.right, art.top, art.bottom
    if areaAspect > boxAspect then
        local keep = w * boxAspect / areaAspect
        left = art.left + (w - keep) / 2
        right = left + keep
    else
        local keep = h * areaAspect / boxAspect
        top = art.top + (h - keep) / 2
        bottom = top + keep
    end
    return left, right, top, bottom
end

---------------------------------------------------------------------------
-- RankBar: the profession skill bar's background, frame and rounded mask around our own fill.
-- Falls back to a plain status bar if this client doesn't have those atlases.
---------------------------------------------------------------------------
local RANK_BAR_WIDTH, RANK_BAR_HEIGHT = 453, 29  -- the atlas art's own size
local FILL_WIDTH, FILL_HEIGHT = 441, 18

local function HasAtlas(name)
    return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil
end

---@param parent Frame
---@return Frame bar with :SetProgress(fraction, text), and .width
function Art.CreateRankBar(parent)
    local bar = CreateFrame("Frame", nil, parent)
    local fancy = HasAtlas("Professions-skillbar-bg") and HasAtlas("Professions-skillbar-frame")
        and HasAtlas("Professions-skillbar-mask")

    if fancy then
        bar:SetSize(RANK_BAR_WIDTH, RANK_BAR_HEIGHT)
        local background = bar:CreateTexture(nil, "ARTWORK", nil, 1)
        background:SetAtlas("Professions-skillbar-bg", true)
        background:SetPoint("TOPLEFT")
        bar.fill = bar:CreateTexture(nil, "ARTWORK", nil, 2)
        bar.fill:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
        bar.fill:SetPoint("TOPLEFT", 5, -3)
        bar.fill:SetHeight(FILL_HEIGHT)
        local mask = bar:CreateMaskTexture()
        mask:SetAtlas("Professions-skillbar-mask", true)
        mask:SetPoint("LEFT", bar, "TOPLEFT", 6, -3 - FILL_HEIGHT / 2)
        bar.fill:AddMaskTexture(mask)
        local border = bar:CreateTexture(nil, "ARTWORK", nil, 3)
        border:SetAtlas("Professions-skillbar-frame", true)
        border:SetPoint("TOPLEFT")
        bar.fillWidth = FILL_WIDTH
        bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        bar.text:SetPoint("CENTER", bar, "TOPLEFT", 5 + FILL_WIDTH / 2, -3 - FILL_HEIGHT / 2)
    else
        bar:SetSize(RANK_BAR_WIDTH, 16)
        local background = bar:CreateTexture(nil, "BACKGROUND")
        background:SetAllPoints()
        background:SetColorTexture(0, 0, 0, 0.6)
        bar.fill = bar:CreateTexture(nil, "ARTWORK")
        bar.fill:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
        bar.fill:SetPoint("TOPLEFT")
        bar.fill:SetHeight(16)
        bar.fillWidth = RANK_BAR_WIDTH
        bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        bar.text:SetPoint("CENTER")
    end
    bar.fill:SetVertexColor(0.25, 0.7, 0.2)
    bar.width = bar:GetWidth()

    function bar:SetProgress(fraction, text)
        fraction = math.max(0, math.min(1, fraction or 0))
        self.fill:SetShown(fraction > 0)
        self.fill:SetWidth(math.max(1, self.fillWidth * fraction))
        self.fill:SetTexCoord(0, fraction, 0, 1)
        self.text:SetText(text or "")
    end
    return bar
end
