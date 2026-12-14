-- LevelLog: Theme
-- The window's look: dark wood behind the lists, wood bands for headings, gold frames round cards
-- and pictures, a parchment page for a quest, and a row of picture tabs. Everything drawn is the
-- game's own art, looked up by atlas name; a plain colour stands in where a client lacks an atlas.
-- The look is inspired by OneMoreQuest (Vidlec, GPL-3.0); none of its code or images are used.
-- Original code.

local _, ns = ...

local Theme = {}
ns.Theme = Theme

Theme.BACKGROUND = { 0.085, 0.065, 0.048 }
Theme.CARD = { 0.14, 0.105, 0.072 }
Theme.CARD_BEST = { 0.195, 0.148, 0.084 }
Theme.CARD_FOOTER = { 0.075, 0.055, 0.038, 0.88 }
Theme.WOOD = { 0.24, 0.17, 0.1 }
Theme.GOLD = { 0.88, 0.72, 0.26 }
Theme.TAN = { 0.74, 0.66, 0.52 }
Theme.CREAM = { 0.95, 0.91, 0.82 }
Theme.HOVER = { 1, 0.84, 0.45, 0.12 }
Theme.PARCHMENT = { 0.85, 0.79, 0.64 }
Theme.INK = { 0.21, 0.14, 0.05 }

-- Row surface fills and borders for dark lists.
Theme.ROW_EVEN = { 0.132, 0.098, 0.068, 0.9 }
Theme.ROW_ODD = { 0.106, 0.078, 0.054, 0.9 }
Theme.ROW_ACTIVE = { 0.205, 0.155, 0.065, 0.94 }
Theme.ROW_READY = { 0.095, 0.178, 0.102, 0.94 }
Theme.ROW_GROUP = { 0.148, 0.105, 0.168, 0.9 }
Theme.ROW_MUTED = { 0.095, 0.074, 0.056, 0.78 }
Theme.DIVIDER = { 0.34, 0.25, 0.15, 0.42 }

-- Text colour codes for writing on parchment.
Theme.INK_HEX = "36240d"
Theme.INK_SOFT_HEX = "6e5a3c"
Theme.INK_RED_HEX = "9a3510"
Theme.INK_BLUE_HEX = "1c4580"
Theme.INK_GREEN_HEX = "2c6a18"

---@return table? info the atlas's file and coordinates, nil when this client doesn't have it
local function AtlasInfo(atlas)
    local info = C_Texture.GetAtlasInfo(atlas)
    if info and info.file then return info end
    return nil
end

---Show part of an atlas: l, r, t, b are fractions of the atlas (0-1), not of its file.
---@return boolean found
function Theme.AtlasPart(texture, atlas, l, r, t, b)
    local info = AtlasInfo(atlas)
    if not info then return false end
    local w = info.rightTexCoord - info.leftTexCoord
    local h = info.bottomTexCoord - info.topTexCoord
    texture:SetTexture(info.file)
    texture:SetTexCoord(info.leftTexCoord + l * w, info.leftTexCoord + r * w,
        info.topTexCoord + t * h, info.topTexCoord + b * h)
    return true
end

---@return boolean found
function Theme.Atlas(texture, atlas, useAtlasSize)
    if not AtlasInfo(atlas) then return false end
    texture:SetAtlas(atlas, useAtlasSize)
    return true
end

---A flat colour over the whole frame.
function Theme.Fill(frame, color, layer, sublevel)
    local texture = frame:CreateTexture(nil, layer or "BACKGROUND", nil, sublevel or 0)
    texture:SetAllPoints()
    texture:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
    return texture
end

---The dark wood strip the game puts over its quest page, stretched over the frame.
function Theme.WoodBand(frame, layer, sublevel)
    local texture = frame:CreateTexture(nil, layer or "BACKGROUND", nil, sublevel or 1)
    texture:SetAllPoints()
    if not Theme.Atlas(texture, "questlog-reward-top-frame") then
        texture:SetColorTexture(Theme.WOOD[1], Theme.WOOD[2], Theme.WOOD[3], 1)
    end
    return texture
end

---The quest page's parchment, stretched over the frame.
function Theme.Parchment(frame)
    local texture = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    texture:SetAllPoints()
    if not Theme.Atlas(texture, "QuestDetailsBackgrounds") then
        texture:SetColorTexture(Theme.PARCHMENT[1], Theme.PARCHMENT[2], Theme.PARCHMENT[3], 1)
    end
    return texture
end

---An engraved line on parchment: a brown line with a pale one under it.
function Theme.Rule(parent)
    local rule = CreateFrame("Frame", nil, parent)
    rule:SetHeight(2)
    local dark = rule:CreateTexture(nil, "ARTWORK")
    dark:SetPoint("TOPLEFT")
    dark:SetPoint("TOPRIGHT")
    dark:SetHeight(1)
    dark:SetColorTexture(0.42, 0.3, 0.15, 0.7)
    local light = rule:CreateTexture(nil, "ARTWORK")
    light:SetPoint("BOTTOMLEFT")
    light:SetPoint("BOTTOMRIGHT")
    light:SetHeight(1)
    light:SetColorTexture(1, 0.96, 0.85, 0.5)
    return rule
end

---Text that sits on parchment: ink colour, no shadow.
function Theme.InkText(parent, font)
    local text = parent:CreateFontString(nil, "OVERLAY", font or "GameFontNormal")
    text:SetTextColor(Theme.INK[1], Theme.INK[2], Theme.INK[3])
    text:SetShadowOffset(0, 0)
    return text
end

-- The gold frame of the newer quest log, cut into nine pieces so the corners keep their size.
local FRAME_ATLAS = "questlog-frame"
local FRAME_MARGIN = 24 / 107 -- the corner's share of the art
local PIECES = {
    -- point, l, r, t, b of the art
    { "TOPLEFT", 0, FRAME_MARGIN, 0, FRAME_MARGIN },
    { "TOPRIGHT", 1 - FRAME_MARGIN, 1, 0, FRAME_MARGIN },
    { "BOTTOMLEFT", 0, FRAME_MARGIN, 1 - FRAME_MARGIN, 1 },
    { "BOTTOMRIGHT", 1 - FRAME_MARGIN, 1, 1 - FRAME_MARGIN, 1 },
}

---A gold frame round `frame`, drawn above its children. :SetTint(r, g, b) recolours it
---(nil = its own gold).
function Theme.GoldFrame(frame, corner, outset)
    corner, outset = corner or 12, outset or 3
    local border = CreateFrame("Frame", nil, frame)
    border:SetPoint("TOPLEFT", -outset, outset)
    border:SetPoint("BOTTOMRIGHT", outset, -outset)
    border:SetFrameLevel(frame:GetFrameLevel() + 10)
    local textures = {}
    local function Piece(l, r, t, b)
        local texture = border:CreateTexture(nil, "OVERLAY")
        if not Theme.AtlasPart(texture, FRAME_ATLAS, l, r, t, b) then
            texture:SetColorTexture(Theme.GOLD[1], Theme.GOLD[2], Theme.GOLD[3], 0.9)
        end
        textures[#textures + 1] = texture
        return texture
    end
    local m = FRAME_MARGIN
    for _, p in ipairs(PIECES) do
        local texture = Piece(p[2], p[3], p[4], p[5])
        texture:SetSize(corner, corner)
        texture:SetPoint(p[1])
    end
    local top = Piece(m, 1 - m, 0, m)
    top:SetPoint("TOPLEFT", corner, 0)
    top:SetPoint("TOPRIGHT", -corner, 0)
    top:SetHeight(corner)
    local bottom = Piece(m, 1 - m, 1 - m, 1)
    bottom:SetPoint("BOTTOMLEFT", corner, 0)
    bottom:SetPoint("BOTTOMRIGHT", -corner, 0)
    bottom:SetHeight(corner)
    local left = Piece(0, m, m, 1 - m)
    left:SetPoint("TOPLEFT", 0, -corner)
    left:SetPoint("BOTTOMLEFT", 0, corner)
    left:SetWidth(corner)
    local right = Piece(1 - m, 1, m, 1 - m)
    right:SetPoint("TOPRIGHT", 0, -corner)
    right:SetPoint("BOTTOMRIGHT", 0, corner)
    right:SetWidth(corner)

    function border:SetTint(r, g, b)
        for _, texture in ipairs(textures) do
            texture:SetDesaturated(r ~= nil)
            texture:SetVertexColor(r or 1, g or 1, b or 1)
        end
    end
    return border
end

---A 1px hairline border around `frame`. :SetColor(r, g, b, a) recolours it.
function Theme.Border(frame, color, thickness)
    thickness = thickness or 1
    local r, g, b, a = color[1], color[2], color[3], color[4] or 1
    local edges = {}
    local function Edge()
        local t = frame:CreateTexture(nil, "BORDER", nil, 3)
        t:SetColorTexture(r, g, b, a)
        edges[#edges + 1] = t
        return t
    end
    local top = Edge()
    top:SetPoint("TOPLEFT")
    top:SetPoint("TOPRIGHT")
    top:SetHeight(thickness)
    local bottom = Edge()
    bottom:SetPoint("BOTTOMLEFT")
    bottom:SetPoint("BOTTOMRIGHT")
    bottom:SetHeight(thickness)
    local left = Edge()
    left:SetPoint("TOPLEFT", 0, -thickness)
    left:SetPoint("BOTTOMLEFT", 0, thickness)
    left:SetWidth(thickness)
    local right = Edge()
    right:SetPoint("TOPRIGHT", 0, -thickness)
    right:SetPoint("BOTTOMRIGHT", 0, thickness)
    right:SetWidth(thickness)

    local controller = {}
    function controller:SetColor(nr, ng, nb, na)
        for _, t in ipairs(edges) do t:SetColorTexture(nr, ng, nb, na or 1) end
    end
    return controller
end

---A compact pill badge with tinted fill, border and text. :Set(text, r, g, b) updates or hides it.
function Theme.Badge(parent, font)
    local badge = CreateFrame("Frame", nil, parent)
    badge:SetHeight(16)
    badge.bg = badge:CreateTexture(nil, "BACKGROUND", nil, 2)
    badge.bg:SetAllPoints()
    badge.border = Theme.Border(badge, { 0.6, 0.5, 0.3, 0.6 }, 1)
    badge.text = badge:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    badge.text:SetPoint("CENTER", 0, 0)
    badge.text:SetShadowOffset(1, -1)
    badge:Hide()

    function badge:Set(text, r, g, b)
        if not text or text == "" then
            self:Hide()
            return
        end
        r, g, b = r or Theme.GOLD[1], g or Theme.GOLD[2], b or Theme.GOLD[3]
        self.text:SetText(text)
        self.text:SetTextColor(r, g, b)
        self.bg:SetColorTexture(r * 0.16, g * 0.16, b * 0.16, 0.88)
        self.border:SetColor(r, g, b, 0.55)
        self:SetWidth(math.ceil(self.text:GetStringWidth()) + 10)
        self:Show()
    end
    return badge
end

---A crisp vertical accent strip on the left edge of a row.
function Theme.LeftAccent(frame, width)
    local bar = frame:CreateTexture(nil, "ARTWORK", nil, 2)
    bar:SetPoint("TOPLEFT", 0, -1)
    bar:SetPoint("BOTTOMLEFT", 0, 1)
    bar:SetWidth(width or 3)
    bar:SetColorTexture(0, 0, 0, 0)
    return bar
end

---A soft gold glow when the mouse is over a button, with a gold mark down its left edge.
function Theme.Hover(button)
    local glow = button:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints()
    glow:SetColorTexture(Theme.HOVER[1], Theme.HOVER[2], Theme.HOVER[3], Theme.HOVER[4])
    local edge = button:CreateTexture(nil, "HIGHLIGHT")
    edge:SetPoint("TOPLEFT")
    edge:SetPoint("BOTTOMLEFT")
    edge:SetWidth(2)
    edge:SetColorTexture(Theme.GOLD[1], Theme.GOLD[2], Theme.GOLD[3], 0.9)
end

---------------------------------------------------------------------------
-- Picture tabs: one strip of pictures from the game's Group Finder, edge to edge. The open tab is
-- in full colour with a gold line under it, the others dimmed. A tab can show a count in its corner.
---------------------------------------------------------------------------
local TAB_DIM, TAB_HOVER, TAB_DISABLED = 0.42, 0.72, 0.24
local PICTURE_W, PICTURE_H = 290, 36 -- the Group Finder pictures' size

---@param names string[]
---@param pictures string[] atlas per tab
---@param onClick fun(index: number)
function Theme.CreatePictureTabs(parent, names, pictures, onClick)
    local row = CreateFrame("Frame", nil, parent)
    local tabs = {}
    Theme.Fill(row, { 0, 0, 0, 1 })

    local function Paint(tab)
        if tab.disabled then
            tab.picture:SetVertexColor(TAB_DISABLED, TAB_DISABLED, TAB_DISABLED)
            tab.picture:SetDesaturated(true)
            tab.line:Hide()
            tab.topLine:Hide()
            tab.label:SetTextColor(0.45, 0.42, 0.38)
            return
        end
        local shade = tab.selected and 1 or (tab:IsMouseOver() and TAB_HOVER or TAB_DIM)
        tab.picture:SetVertexColor(shade, shade, shade)
        tab.picture:SetDesaturated(not tab.selected and not tab:IsMouseOver())
        tab.line:SetShown(tab.selected)
        tab.topLine:SetShown(tab.selected)
        if tab.selected then
            tab.label:SetTextColor(1, 0.97, 0.88)
        elseif tab:IsMouseOver() then
            tab.label:SetTextColor(1, 0.92, 0.72)
        else
            tab.label:SetTextColor(Theme.TAN[1], Theme.TAN[2], Theme.TAN[3])
        end
    end

    for i, name in ipairs(names) do
        local tab = CreateFrame("Button", nil, row)
        tab.picture = tab:CreateTexture(nil, "BACKGROUND")
        tab.picture:SetAllPoints()
        tab.atlas = pictures[i]
        local scrim = tab:CreateTexture(nil, "BORDER")
        scrim:SetAllPoints()
        scrim:SetColorTexture(1, 1, 1, 1)
        scrim:SetGradient("HORIZONTAL", CreateColor(0, 0, 0, 0.72), CreateColor(0, 0, 0, 0.22))
        tab.label = tab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        tab.label:SetPoint("LEFT", 12, 0)
        tab.label:SetText(name)
        tab.label:SetShadowOffset(1, -1)
        tab.label:SetShadowColor(0, 0, 0, 1)
        tab.count = tab:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        tab.count:SetPoint("RIGHT", -10, 0)
        tab.count:SetShadowOffset(1, -1)
        tab.topLine = tab:CreateTexture(nil, "OVERLAY")
        tab.topLine:SetPoint("TOPLEFT")
        tab.topLine:SetPoint("TOPRIGHT")
        tab.topLine:SetHeight(1)
        tab.topLine:SetColorTexture(Theme.GOLD[1], Theme.GOLD[2], Theme.GOLD[3], 0.75)
        tab.line = tab:CreateTexture(nil, "OVERLAY")
        tab.line:SetPoint("BOTTOMLEFT")
        tab.line:SetPoint("BOTTOMRIGHT")
        tab.line:SetHeight(3)
        tab.line:SetColorTexture(Theme.GOLD[1], Theme.GOLD[2], Theme.GOLD[3], 1)
        local divider = tab:CreateTexture(nil, "OVERLAY")
        divider:SetPoint("TOPRIGHT")
        divider:SetPoint("BOTTOMRIGHT")
        divider:SetWidth(1)
        divider:SetColorTexture(0, 0, 0, 0.9)
        tab:SetScript("OnClick", function()
            if not tab.disabled then onClick(i) end
        end)
        tab:SetScript("OnEnter", Paint)
        tab:SetScript("OnLeave", Paint)
        tabs[i] = tab
    end

    ---Lay the tabs out edge to edge and crop each picture to its tab's shape (no stretching).
    local function Layout()
        local width, height = row:GetWidth(), row:GetHeight()
        if width <= 0 or height <= 0 then return end
        local tabWidth = width / #tabs
        for i, tab in ipairs(tabs) do
            tab:ClearAllPoints()
            tab:SetPoint("TOPLEFT", (i - 1) * tabWidth, 0)
            tab:SetSize(tabWidth, height)
            local share = math.min(1, (tabWidth / height) / (PICTURE_W / PICTURE_H))
            if not Theme.AtlasPart(tab.picture, tab.atlas, (1 - share) / 2, (1 + share) / 2, 0, 1) then
                tab.picture:SetColorTexture(Theme.WOOD[1], Theme.WOOD[2], Theme.WOOD[3], 1)
            end
            Paint(tab)
        end
    end
    row:SetScript("OnSizeChanged", Layout)
    row:SetScript("OnShow", Layout)

    function row:Select(index)
        for i, tab in ipairs(tabs) do
            tab.selected = i == index
            Paint(tab)
        end
    end

    function row:SetCount(index, text)
        tabs[index].count:SetText(text or "")
    end

    function row:SetEnabled(index, enabled)
        tabs[index].disabled = not enabled
        Paint(tabs[index])
    end

    return row
end
