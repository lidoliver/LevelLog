-- LevelLog: UI
-- The main window: a Blizzard-style frame with five tabs.
--   Zones    - every zone that fits the chosen level. Click one to see its quests.
--   Dungeons - dungeons for the chosen level. Right-click one to mark it done.
--   Quests  - the quests in one zone with level, difficulty, XP, where it starts, status,
--             under a bar showing how far through the zone you are and what's left.
--             Click a quest for its details.
--   Quest log - your quests, laid out like the game's own quest log, with where to go next.
--   Details - one quest: where it starts and ends (with map pin buttons), objectives with drop
--             chances, and the whole quest chain around it.
-- Built from Blizzard's own templates (ButtonFrameTemplate, WowScrollBoxList, MinimalScrollBar) by
-- calling them, not copying them. The look (wood, gold, parchment, picture tabs) is in Theme.lua.
-- Original code.

local _, ns = ...

local UI = {}
ns.UI = UI

local WIDTH, HEIGHT = 860, 610
local TAB_ROW_HEIGHT = 36
local ROW_HEIGHT = 24
local COL_GAP = 6
local JOURNAL_ICON = "Interface\\Icons\\INV_Misc_Book_07" -- same as the AddOns list icon (.toc)

local TAB_ZONES, TAB_DUNGEONS, TAB_QUESTS, TAB_LOG, TAB_DETAILS = 1, 2, 3, 4, 5
local TAB_NAMES = { "Zones", "Dungeons", "Quests", "Quest log", "Details" }
-- Pictures from the game's Group Finder: the open road, a dungeon, the wilds, a scenario, a hall.
local TAB_PICTURES = { "groupfinder-button-questing", "groupfinder-button-dungeons",
    "groupfinder-button-custom-pve", "groupfinder-button-scenarios", "groupfinder-button-delves" }

local frame                 -- created on first open
local state = {
    level = nil,            -- level being planned for; nil = your own level
    zone = nil,             -- areaId shown on the Quests tab
    quest = nil,            -- questId shown on the Details tab
    tab = TAB_ZONES,
}
local zoneCache = {}        -- [level] = rows from Zones.Evaluate, cleared when anything changes

local function PlanLevel()
    return state.level or UnitLevel("player")
end

local function HideTooltip()
    GameTooltip:Hide()
end

local function Color(hex, text)
    return "|cff" .. hex .. text .. "|r"
end

local Theme = ns.Theme

---------------------------------------------------------------------------
-- A scrolling list with a header row and fixed columns. Click a column title to sort by it,
-- click again to flip the order. The chosen sort is remembered per list (settings.sort[key]).
-- columns: { { title, width, justify, sort = fn(row) -> value, descFirst } }
-- handlers: { format(row) -> {cells}, onClick(row, mouseButton), onEnter(owner, row) }
---------------------------------------------------------------------------
local SORT_ARROW = "Interface\\Buttons\\UI-SortArrow"

local function CreateList(parent, key, columns, handlers)
    local list = CreateFrame("Frame", nil, parent)
    list:SetAllPoints()
    ns.db.settings.sort = ns.db.settings.sort or {}
    local sortState = ns.db.settings.sort[key] -- { index, ascending } or nil = default order
    local currentRows, emptyText = {}, nil

    local header = CreateFrame("Frame", nil, list)
    header:SetPoint("TOPLEFT", 6, -6)
    header:SetPoint("TOPRIGHT", -24, -6)
    header:SetHeight(22)
    local band = CreateFrame("Frame", nil, list)
    band:SetPoint("TOPLEFT", 2, -3)
    band:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", 22, -2)
    Theme.WoodBand(band)
    header:SetFrameLevel(band:GetFrameLevel() + 1)
    local headerButtons = {}
    local x = 6
    for index, col in ipairs(columns) do
        local button = CreateFrame("Button", nil, header)
        button:SetPoint("LEFT", header, "LEFT", x, 0)
        button:SetSize(col.width, 20)
        local text = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        text:SetAllPoints()
        text:SetJustifyH(col.justify or "LEFT")
        text:SetText(col.title)
        local arrow = button:CreateTexture(nil, "OVERLAY")
        arrow:SetTexture(SORT_ARROW)
        arrow:SetSize(9, 8)
        arrow:SetPoint("LEFT", text, "CENTER", text:GetStringWidth() / 2 + 3, 0)
        if col.justify ~= "CENTER" then
            arrow:ClearAllPoints()
            if col.justify == "RIGHT" then
                arrow:SetPoint("RIGHT", text, "RIGHT", -text:GetStringWidth() - 3, 0)
            else
                arrow:SetPoint("LEFT", text, "LEFT", text:GetStringWidth() + 3, 0)
            end
        end
        arrow:Hide()
        button.arrow = arrow
        Theme.Hover(button)
        if col.sort then
            button:SetScript("OnClick", function()
                if sortState and sortState.index == index then
                    sortState.ascending = not sortState.ascending
                else
                    sortState = { index = index, ascending = not col.descFirst }
                end
                ns.db.settings.sort[key] = sortState
                PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
                list:SetRows(currentRows, emptyText)
            end)
        else
            button:Disable()
        end
        headerButtons[index] = button
        x = x + col.width + COL_GAP
    end

    local function UpdateArrows()
        for index, button in ipairs(headerButtons) do
            local active = sortState and sortState.index == index
            button.arrow:SetShown(active)
            if active then
                -- The texture points down; flip it for ascending.
                if sortState.ascending then
                    button.arrow:SetTexCoord(0, 0.5625, 1, 0)
                else
                    button.arrow:SetTexCoord(0, 0.5625, 0, 1)
                end
            end
        end
    end

    ---Sorted copy of rows by the chosen column; ties keep the default order.
    local function Sorted(rows)
        local col = sortState and columns[sortState.index]
        if not col or not col.sort then return rows end
        local ascending = sortState.ascending
        local keyed = {}
        for i, row in ipairs(rows) do keyed[i] = { row = row, value = col.sort(row), order = i } end
        table.sort(keyed, function(a, b)
            if a.value ~= b.value then
                if ascending then return a.value < b.value end
                return a.value > b.value
            end
            return a.order < b.order
        end)
        local out = {}
        for i, k in ipairs(keyed) do out[i] = k.row end
        return out
    end

    local scrollBox = CreateFrame("Frame", nil, list, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -4)
    scrollBox:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -24, 4)

    local scrollBar = CreateFrame("EventFrame", nil, list, "MinimalScrollBar")
    scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 8, 0)
    scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 8, 0)

    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(ROW_HEIGHT)
    view:SetElementInitializer("Button", function(button, entry)
        if not button.cells then
            button.bg = Theme.Fill(button, Theme.ROW_EVEN, "BACKGROUND", 0)
            button.accent = Theme.LeftAccent(button, 3)
            local sep = button:CreateTexture(nil, "BORDER")
            sep:SetPoint("BOTTOMLEFT", 4, 0)
            sep:SetPoint("BOTTOMRIGHT", -4, 0)
            sep:SetHeight(1)
            sep:SetColorTexture(Theme.DIVIDER[1], Theme.DIVIDER[2], Theme.DIVIDER[3], Theme.DIVIDER[4])
            button.cells = {}
            local cx = 8
            for i, col in ipairs(columns) do
                local cell = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                cell:SetPoint("LEFT", button, "LEFT", cx, 0)
                cell:SetWidth(col.width)
                cell:SetJustifyH(col.justify or "LEFT")
                cell:SetWordWrap(false)
                button.cells[i] = cell
                cx = cx + col.width + COL_GAP
            end
            Theme.Hover(button)
            button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            button:SetScript("OnClick", function(self, mouseButton)
                if handlers.onClick then handlers.onClick(self.row, mouseButton) end
            end)
            button:SetScript("OnEnter", function(self)
                if handlers.onEnter then handlers.onEnter(self, self.row) end
            end)
            button:SetScript("OnLeave", HideTooltip)
        end
        local row = entry.row
        button.row = row
        local style = handlers.style and handlers.style(row) or nil
        local fill = (style and style.fill) or (entry.idx % 2 == 0 and Theme.ROW_ODD or Theme.ROW_EVEN)
        button.bg:SetColorTexture(fill[1], fill[2], fill[3], fill[4] or 1)
        if style and style.accent then
            local a = style.accent
            button.accent:SetColorTexture(a[1], a[2], a[3], a[4] or 0.9)
        else
            button.accent:SetColorTexture(0, 0, 0, 0)
        end
        local cells = handlers.format(row)
        for i, cell in ipairs(button.cells) do
            cell:SetText(cells[i] or "")
        end
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)

    local empty = list:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    empty:SetPoint("CENTER", scrollBox, "CENTER")

    ---@param rows table[] in default order
    ---@param text string? shown when there are no rows
    function list:SetRows(rows, text)
        currentRows, emptyText = rows, text
        UpdateArrows()
        local ordered, wrapped = Sorted(rows), {}
        for i, row in ipairs(ordered) do wrapped[i] = { row = row, idx = i } end
        scrollBox:SetDataProvider(CreateDataProvider(wrapped), ScrollBoxConstants.RetainScrollPosition)
        empty:SetText(#rows == 0 and (text or "") or "")
    end

    function list:ScrollToTop()
        scrollBox:ScrollToBegin()
    end

    function list:ClearSort()
        sortState = nil
        ns.db.settings.sort[key] = nil
    end

    return list
end

---------------------------------------------------------------------------
-- Zones tab
---------------------------------------------------------------------------
local ZONE_COLUMNS = {
    { title = "Zone", width = 220, sort = function(r) return r.name end },
    { title = "Level", width = 52, justify = "CENTER", sort = function(r) return r.band.low * 100 + r.band.high end },
    { title = "Enemies", width = 58, justify = "CENTER", sort = function(r) return r.mobBand and r.mobBand.median or 0 end },
    { title = "Quests", width = 48, justify = "RIGHT", descFirst = true, sort = function(r) return r.quests end },
    { title = "XP", width = 58, justify = "RIGHT", descFirst = true, sort = function(r) return r.totalXP end },
    { title = "Time", width = 58, justify = "RIGHT", sort = function(r) return r.minutes end },
    { title = "XP/hour", width = 62, justify = "RIGHT", descFirst = true,
        sort = function(r) return r.xpPerHour end },
    { title = "Levels", width = 48, justify = "RIGHT", descFirst = true, sort = function(r) return r.levels end },
    { title = "Fit", width = 94, justify = "CENTER",
        sort = function(r) return ns.Zones.FIT_ORDER[r.fit] * 1000 - (r.score or 0) / 100000 end },
}

local function FormatZone(r)
    local level = PlanLevel()
    local name = r.name
    if r.best then
        name = ns.Art.ICON.star .. " " .. Color("ffe066", name)
    elseif r.recommended then
        name = ns.Art.ICON.star .. " " .. name
    end
    if r.here then name = name .. Color("7fd47f", " (here)") end
    local mobs = r.mobBand
        and ns.Rules.Colorize(level, r.mobBand.median, ("%d-%d"):format(r.mobBand.low, r.mobBand.high)) or "?"
    local rate = ns.Short(r.xpPerHour)
    local fitLabel = r.best and Color("ffd100", "Best pick") or ns.Zones.FitLabel(r)
    return {
        name,
        ns.Rules.Colorize(level, math.floor((r.band.low + r.band.high) / 2), ("%d-%d"):format(r.band.low, r.band.high)),
        mobs,
        tostring(r.quests),
        ns.Short(r.totalXP),
        ns.Duration(r.minutes),
        rate,
        ("%.1f"):format(r.levels),
        fitLabel,
    }
end

local function StyleZoneRow(r)
    if r.here then
        return { fill = Theme.ROW_READY, accent = { 0.3, 0.85, 0.45 } }
    elseif r.best then
        return { fill = Theme.ROW_ACTIVE, accent = Theme.GOLD }
    elseif r.recommended then
        return { accent = { 0.72, 0.56, 0.22, 0.8 } }
    elseif r.fit == "low" or r.fit == "done" then
        return { fill = Theme.ROW_MUTED }
    end
    return nil
end

local BAND_SOURCES = {
    game = "from the game",
    quests = "from its quest levels",
    mobs = "from its enemy levels",
}

local function ZoneTooltip(owner, r)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(r.name)
    if r.best then
        GameTooltip:AddLine(("#1 Best %s for level %d"):format(r.dungeon and "dungeon" or "zone", PlanLevel()),
            1, 0.84, 0.2)
    elseif r.rank and r.rank <= 3 then
        GameTooltip:AddLine(("Rank #%d %s for level %d"):format(r.rank, r.dungeon and "dungeon" or "zone", PlanLevel()),
            0.85, 0.75, 0.45)
    end
    GameTooltip:AddDoubleLine("Zone level", ("%d-%d (%s)"):format(r.band.low, r.band.high, BAND_SOURCES[r.bandSource]),
        1, 1, 1, 1, 1, 1)
    if r.quests > 0 and r.avgQuestLevel then
        GameTooltip:AddDoubleLine("Avg quest level", ("%.1f"):format(r.avgQuestLevel),
            1, 1, 1, ns.Rules.LevelColor(PlanLevel(), math.floor(r.avgQuestLevel + 0.5)))
    end
    if r.mobBand then
        GameTooltip:AddDoubleLine("Enemies", ("%d-%d, mostly %d, %d%% elite"):format(
            r.mobBand.low, r.mobBand.high, r.mobBand.median, r.mobBand.eliteShare * 100 + 0.5), 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:AddDoubleLine(r.dungeon and "Quests left for you" or "Quests to do now", tostring(r.quests), 1, 1, 1, 1, 1, 1)
    if (r.later or 0) > 0 then
        GameTooltip:AddDoubleLine("For a later visit", ("%d (back at level %d)"):format(r.later, r.backAt or 0),
            1, 1, 1, 1, 0.6, 0.2)
    end
    if (r.group or 0) > 0 then
        GameTooltip:AddDoubleLine("Elite, for a group", tostring(r.group), 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:AddDoubleLine("Quest XP", ns.Short(r.questXP), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("Kill XP from objectives", "~" .. ns.Short(r.killXP), 1, 1, 1, 1, 1, 1)
    if r.unknownXP > 0 then
        GameTooltip:AddLine(("%d quests have no XP data and count as 0."):format(r.unknownXP), 0.6, 0.6, 0.6, true)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(("Time: each quest's kills at %s."):format(ns.Tracker.PaceText()), 0.6, 0.6, 0.6, true)
    if r.measured and r.measured.seconds > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("You here so far", 0.5, 0.83, 0.5)
        GameTooltip:AddDoubleLine("Active time", ns.Duration(r.measured.seconds / 60), 1, 1, 1, 1, 1, 1)
        GameTooltip:AddDoubleLine("XP earned", ns.Short(r.measured.xp), 1, 1, 1, 1, 1, 1)
        if r.measuredXpPerHour then
            GameTooltip:AddDoubleLine("Your XP/hour", ns.Short(r.measuredXpPerHour), 1, 1, 1, 1, 1, 1)
        end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click to see the quests.", 0, 1, 0)
    if r.dungeon then
        GameTooltip:AddLine(r.fit == "done" and "Right-click: mark as not done." or
            "Right-click: mark as done (hides it; tick \"Done and outleveled\" to see it again).", 0, 1, 0, true)
    end
    GameTooltip:Show()
end

---------------------------------------------------------------------------
-- Card view for the Zones and Dungeons tabs: two cards per row, each with a picture (the zone's
-- map, or the dungeon's loading screen), rank/status badges, level info and a recessed stats footer.
---------------------------------------------------------------------------
local CARD_HEIGHT, CARD_GAP = 104, 8
local PICTURE_WIDTH, PICTURE_HEIGHT = 132, 82
local CARD_TINT_HERE = { 0.45, 0.95, 0.5 }
local CARD_TINT_BEST = { 1, 0.86, 0.35 }
local CARD_TINT_PLAIN = { 0.58, 0.46, 0.31 }

local function CreateCard(parent, handlers)
    local card = CreateFrame("Button", nil, parent)
    card.bg = Theme.Fill(card, Theme.CARD)
    Theme.Hover(card)
    card.frame = Theme.GoldFrame(card, 12, 2)
    card:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    card:SetScript("OnClick", function(self, mouseButton) handlers.onClick(self.row, mouseButton) end)
    card:SetScript("OnEnter", function(self) handlers.onEnter(self, self.row) end)
    card:SetScript("OnLeave", HideTooltip)

    local picture = CreateFrame("Frame", nil, card)
    picture:SetSize(PICTURE_WIDTH + 2, PICTURE_HEIGHT + 2)
    picture:SetPoint("LEFT", 10, 0)
    Theme.Fill(picture, { 0, 0, 0, 1 })
    Theme.Border(picture, { Theme.GOLD[1], Theme.GOLD[2], Theme.GOLD[3], 0.55 }, 1)
    card.map = ns.Art.CreateMapView(picture, PICTURE_WIDTH, PICTURE_HEIGHT)
    card.map:SetPoint("CENTER")
    card.screen = picture:CreateTexture(nil, "ARTWORK")
    card.screen:SetSize(PICTURE_WIDTH, PICTURE_HEIGHT)
    card.screen:SetPoint("CENTER")

    -- Rank pill overlaid on the top-left corner of the map thumbnail.
    local rankOverlay = CreateFrame("Frame", nil, picture)
    rankOverlay:SetAllPoints()
    rankOverlay:SetFrameLevel(card.map:GetFrameLevel() + 4)
    card.rankBadge = Theme.Badge(rankOverlay, "GameFontHighlightSmall")
    card.rankBadge:SetPoint("TOPLEFT", 4, -4)

    -- Top-right status pill ("BEST PICK", "HERE", "Back at 31", "Done", ...).
    card.statusBadge = Theme.Badge(card, "GameFontHighlightSmall")
    card.statusBadge:SetPoint("TOPRIGHT", -10, -10)

    card.name = card:CreateFontString(nil, "OVERLAY", "GameFontNormalMed2")
    card.name:SetPoint("TOPLEFT", picture, "TOPRIGHT", 12, -2)
    card.name:SetPoint("RIGHT", card.statusBadge, "LEFT", -6, 0)
    card.name:SetJustifyH("LEFT")
    card.name:SetWordWrap(false)
    card.name:SetShadowOffset(1, -1)

    card.levels = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    card.levels:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -7)
    card.levels:SetPoint("RIGHT", -10, 0)
    card.levels:SetJustifyH("LEFT")
    card.levels:SetWordWrap(false)

    -- Recessed footer bar for XP / levels / time / rate so stats sit cleanly separated.
    local footer = CreateFrame("Frame", nil, card)
    footer:SetPoint("BOTTOMLEFT", picture, "BOTTOMRIGHT", 12, 0)
    footer:SetPoint("BOTTOMRIGHT", -10, 10)
    footer:SetHeight(34)
    Theme.Fill(footer, Theme.CARD_FOOTER)
    Theme.Border(footer, Theme.DIVIDER, 1)

    card.xpLine = footer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    card.xpLine:SetPoint("TOPLEFT", 7, -4)
    card.xpLine:SetPoint("RIGHT", -7, 0)
    card.xpLine:SetJustifyH("LEFT")
    card.xpLine:SetWordWrap(false)

    card.paceLine = footer:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    card.paceLine:SetPoint("BOTTOMLEFT", 7, 4)
    card.paceLine:SetPoint("RIGHT", -7, 0)
    card.paceLine:SetJustifyH("LEFT")
    card.paceLine:SetWordWrap(false)

    card.picture = picture
    return card
end

local function FillCard(card, r)
    card.row = r
    local level = PlanLevel()

    -- Picture: a dungeon's loading screen, or the zone's map.
    local fileID, kind
    if r.dungeon then fileID, kind = ns.Art.LoadingScreen(r.areaId) end
    if fileID then
        card.screen:SetTexture(fileID, nil, nil, "TRILINEAR")
        card.screen:SetTexCoord(ns.Art.LoadingScreenCrop(kind, PICTURE_WIDTH / PICTURE_HEIGHT))
        card.screen:Show()
        card.map:Hide()
    else
        card.screen:Hide()
        card.map:Show()
        card.map:SetMap(ns.Map.UiMapFor(r.areaId), "cover")
    end

    -- Corner rank pill on the picture.
    if r.best then
        card.rankBadge:Set("#1", 1, 0.85, 0.22)
    elseif r.rank and r.rank <= 3 and (r.recommended or r.dungeon) then
        card.rankBadge:Set("#" .. r.rank, 0.86, 0.74, 0.48)
    else
        card.rankBadge:Set(nil)
    end

    -- Top-right status pill.
    if r.here then
        card.statusBadge:Set("HERE", 0.45, 0.92, 0.52)
    elseif r.best then
        card.statusBadge:Set("BEST PICK", 1, 0.84, 0.25)
    elseif r.fit == "later" then
        card.statusBadge:Set(("Back at %d"):format(r.backAt or 0), 1, 0.65, 0.25)
    elseif r.fit == "few" then
        card.statusBadge:Set("Few quests", 1, 0.82, 0.25)
    elseif r.fit == "low" then
        card.statusBadge:Set("Outleveled", 0.65, 0.65, 0.65)
    elseif r.fit == "done" then
        card.statusBadge:Set("Done", 0.6, 0.6, 0.6)
    else
        card.statusBadge:Set(nil)
    end

    card.name:ClearAllPoints()
    card.name:SetPoint("TOPLEFT", card.picture, "TOPRIGHT", 12, -1)
    if card.statusBadge:IsShown() then
        card.name:SetPoint("RIGHT", card.statusBadge, "LEFT", -6, 0)
    else
        card.name:SetPoint("RIGHT", card, "RIGHT", -10, 0)
    end
    if r.best then
        card.name:SetText(Color("ffe680", r.name))
    elseif r.fit == "low" or r.fit == "done" then
        card.name:SetText(Color("9a9082", r.name))
    else
        card.name:SetText(Color("f5ecd8", r.name))
    end

    local range = ns.Rules.Colorize(level, math.floor((r.band.low + r.band.high) / 2),
        ("Lv %d-%d"):format(r.band.low, r.band.high))
    local enemies = r.mobBand and ("  |cff665848·|r  Mobs " .. ns.Rules.Colorize(level, r.mobBand.median,
        ("%d-%d"):format(r.mobBand.low, r.mobBand.high))) or ""
    local qText = ("  |cff665848·|r  %s"):format(Color("e6dcc8", r.quests .. (r.quests == 1 and " quest" or " quests")))
    card.levels:SetText(range .. enemies .. qText)

    local xpCol = r.quests > 0 and Color("f0e6d2", ("~%s XP"):format(ns.Short(r.totalXP))) or Color("807466", "No quests now")
    local lvlCol = r.quests > 0 and Color("7fd47f", ("  +%.1f lvls"):format(r.levels)) or ""
    card.xpLine:SetText(xpCol .. lvlCol)

    if r.quests > 0 then
        local rate = Color("c2b39c", ns.Short(r.xpPerHour) .. " XP/h")
        card.paceLine:SetText(Color("a89882", "~" .. ns.Duration(r.minutes)) .. "  |cff55483a·|r  " .. rate)
    elseif (r.later or 0) > 0 then
        card.paceLine:SetText(Color("d98a42", ("%d quests waiting at level %d+"):format(r.later, r.backAt or 0)))
    else
        card.paceLine:SetText("")
    end

    -- Card surface & border tint: gold for #1 best, emerald where you are, bronze otherwise.
    local bg = r.best and Theme.CARD_BEST or Theme.CARD
    card.bg:SetColorTexture(bg[1], bg[2], bg[3], 1)
    local tint = (r.here and CARD_TINT_HERE) or (r.best and CARD_TINT_BEST)
        or (not r.recommended and CARD_TINT_PLAIN) or nil
    if tint then card.frame:SetTint(tint[1], tint[2], tint[3]) else card.frame:SetTint(nil) end
end

---A scrolling grid of cards with the same SetRows / ScrollToTop as CreateList.
---@param handlers table { onClick(row, mouseButton), onEnter(owner, row) }
local function CreateCards(parent, handlers)
    local cards = CreateFrame("Frame", nil, parent)
    cards:SetAllPoints()

    local scrollBox = CreateFrame("Frame", nil, cards, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT", 6, -6)
    scrollBox:SetPoint("BOTTOMRIGHT", -24, 4)
    local scrollBar = CreateFrame("EventFrame", nil, cards, "MinimalScrollBar")
    scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 8, 0)
    scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 8, 0)

    -- Each scroll element is one row holding two cards.
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(CARD_HEIGHT + CARD_GAP)
    view:SetElementInitializer("Frame", function(rowFrame, pair)
        if not rowFrame.left then
            rowFrame.left = CreateCard(rowFrame, handlers)
            rowFrame.left:SetPoint("TOPLEFT", 0, 0)
            rowFrame.left:SetPoint("BOTTOMRIGHT", rowFrame, "BOTTOM", -CARD_GAP / 2, CARD_GAP)
            rowFrame.right = CreateCard(rowFrame, handlers)
            rowFrame.right:SetPoint("TOPLEFT", rowFrame, "TOP", CARD_GAP / 2, 0)
            rowFrame.right:SetPoint("BOTTOMRIGHT", 0, CARD_GAP)
        end
        FillCard(rowFrame.left, pair[1])
        rowFrame.right:SetShown(pair[2] ~= nil)
        if pair[2] then FillCard(rowFrame.right, pair[2]) end
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)

    local empty = cards:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    empty:SetPoint("CENTER", scrollBox, "CENTER")

    function cards:SetRows(rows, text)
        local pairs_ = {}
        for i = 1, #rows, 2 do pairs_[#pairs_ + 1] = { rows[i], rows[i + 1] } end
        scrollBox:SetDataProvider(CreateDataProvider(pairs_), ScrollBoxConstants.RetainScrollPosition)
        empty:SetText(#rows == 0 and (text or "") or "")
    end

    function cards:ScrollToTop()
        scrollBox:ScrollToBegin()
    end

    return cards
end

---------------------------------------------------------------------------
-- Quests tab
---------------------------------------------------------------------------
local STATUS_TEXT = {
    available = ns.Art.ICON.available .. " " .. Color("40c040", "Available"),
    active = ns.Art.ICON.active .. " " .. Color("ffd100", "In quest log"),
    done = ns.Art.ICON.done .. " " .. Color("808080", "Done"),
    skipped = Color("808080", "Not available"),
    locked = ns.Art.ICON.locked .. " " .. Color("a0a0a0", "Locked"),
}

local DIFFICULTY_COLORS = { "808080", "40c040", "ffd100", "ff8040", "ff2020", [6] = "8080ff" }
local LENGTH_COLORS = { "b8ac9c", "e8dec8", "ffd100" }

local function StatusText(q)
    if q.status == "level" then return ns.Art.ICON.locked .. " " .. Color("ff8040", "From level " .. q.reqLevel) end
    return STATUS_TEXT[q.status] or ""
end

local function DifficultyText(q)
    -- The skull says "elite", so the label doesn't need to.
    local label = q.elite and q.difficultyLabel:gsub(" %(elite%)", "") or q.difficultyLabel
    local text = Color(DIFFICULTY_COLORS[q.difficulty] or "ffffff", label)
    if q.elite then text = ns.Art.ICON.elite .. " " .. text end
    return text
end

local QUEST_HEADER_HEIGHT, QUEST_ROW_HEIGHT = 28, 44
local QUEST_GROUPS = {
    { key = "active", title = "In your quest log", color = { 1, 0.84, 0.28 } },
    { key = "now",    title = "Available now",     color = { 0.42, 0.88, 0.50 } },
    { key = "group",  title = "Group & dungeon",   color = { 0.72, 0.65, 1.0 } },
    { key = "later",  title = "For later",         color = { 0.95, 0.62, 0.28 } },
    { key = "done",   title = "Done & gray",       color = { 0.55, 0.52, 0.48 } },
}
local QUEST_SORTS = {
    { title = "Grouped", width = 76 },
    { title = "Level", width = 62, sort = function(q) return q.level end },
    { title = "XP", width = 56, descFirst = true, sort = function(q) return q.xp or 0 end },
    { title = "Difficulty", width = 82, sort = function(q) return q.difficulty end },
    { title = "Length", width = 68, sort = function(q) return q.kills end },
    { title = "Starts at", width = 82, sort = function(q) return ns.Map.StartPlace(q) end },
}

local function QuestCategory(q, level)
    if q.status == "active" then return "active" end
    if q.status == "done" or q.status == "skipped" or q.level <= ns.Rules.GrayLevel(level) then
        return "done"
    end
    if not q.dungeon and (q.elite or q.inDungeon or ns.Quests.Stage(q, level) == "group") then
        return "group"
    end
    if q.status == "level" or q.status == "locked" or q.level > level + ns.Quests.NOW_ABOVE then
        return "later"
    end
    return "now"
end

---Rich, grouped quest list for the Quests tab: collapsible category sections, 2-line quest rows
---with left status accent strips, pill badges (READY, IN LOG, ELITE, DUNGEON, Chain), and a sort bar.
local function CreateQuestList(parent, handlers)
    local list = CreateFrame("Frame", nil, parent)
    list:SetAllPoints()
    ns.db.settings.sort = ns.db.settings.sort or {}
    ns.db.settings.questCollapsed = ns.db.settings.questCollapsed or {}
    local sortState = ns.db.settings.sort.quests
    if sortState and (not QUEST_SORTS[sortState.index] or not QUEST_SORTS[sortState.index].sort) then
        sortState = nil
    end
    local currentRows, emptyText = {}, nil

    -- Top sort strip inside a wood band.
    local bar = CreateFrame("Frame", nil, list)
    bar:SetPoint("TOPLEFT", 6, -4)
    bar:SetPoint("TOPRIGHT", -24, -4)
    bar:SetHeight(24)
    local band = CreateFrame("Frame", nil, list)
    band:SetPoint("TOPLEFT", 2, -2)
    band:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 22, -2)
    Theme.WoodBand(band)
    bar:SetFrameLevel(band:GetFrameLevel() + 1)

    local sortLabel = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    sortLabel:SetPoint("LEFT", 8, 0)
    sortLabel:SetText("Order:")
    sortLabel:SetTextColor(Theme.TAN[1], Theme.TAN[2], Theme.TAN[3])

    local sortButtons = {}
    local sx = 54
    for index, opt in ipairs(QUEST_SORTS) do
        local btn = CreateFrame("Button", nil, bar)
        btn:SetPoint("LEFT", bar, "LEFT", sx, 0)
        btn:SetSize(opt.width, 22)
        btn.label = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        btn.label:SetPoint("CENTER", opt.sort and -5 or 0, 0)
        btn.label:SetText(opt.title)
        btn.arrow = btn:CreateTexture(nil, "OVERLAY")
        btn.arrow:SetTexture(SORT_ARROW)
        btn.arrow:SetSize(8, 7)
        btn.arrow:SetPoint("LEFT", btn.label, "RIGHT", 3, 0)
        btn.arrow:Hide()
        btn.underline = btn:CreateTexture(nil, "OVERLAY")
        btn.underline:SetPoint("BOTTOMLEFT", 4, 0)
        btn.underline:SetPoint("BOTTOMRIGHT", -4, 0)
        btn.underline:SetHeight(2)
        btn.underline:SetColorTexture(Theme.GOLD[1], Theme.GOLD[2], Theme.GOLD[3], 1)
        btn.underline:Hide()
        Theme.Hover(btn)
        btn:SetScript("OnClick", function()
            if not opt.sort then
                sortState = nil
            elseif sortState and sortState.index == index then
                sortState.ascending = not sortState.ascending
            else
                sortState = { index = index, ascending = not opt.descFirst }
            end
            ns.db.settings.sort.quests = sortState
            PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
            list:SetRows(currentRows, emptyText)
        end)
        sortButtons[index] = btn
        sx = sx + opt.width + 4
    end

    local summaryText = bar:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    summaryText:SetPoint("RIGHT", -8, 0)

    local function UpdateSortBar()
        for index, btn in ipairs(sortButtons) do
            local active = (sortState == nil and index == 1) or (sortState and sortState.index == index)
            btn.underline:SetShown(active)
            if active then
                btn.label:SetTextColor(1, 0.92, 0.55)
            else
                btn.label:SetTextColor(Theme.TAN[1], Theme.TAN[2], Theme.TAN[3])
            end
            local showArrow = active and sortState ~= nil
            btn.arrow:SetShown(showArrow)
            if showArrow and sortState then
                if sortState.ascending then
                    btn.arrow:SetTexCoord(0, 0.5625, 1, 0)
                else
                    btn.arrow:SetTexCoord(0, 0.5625, 0, 1)
                end
            end
        end
    end

    local scrollBox = CreateFrame("Frame", nil, list, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -4)
    scrollBox:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -24, 4)
    local scrollBar = CreateFrame("EventFrame", nil, list, "MinimalScrollBar")
    scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 8, 0)
    scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 8, 0)

    local function ToggleGroup(key)
        local collapsed = ns.db.settings.questCollapsed
        collapsed[key] = not collapsed[key] or nil
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        list:SetRows(currentRows, emptyText)
    end

    local function BuildElements(rows)
        local level = PlanLevel()
        local decorated = {}
        for i, q in ipairs(rows) do
            local complete = q.status == "active" and C_QuestLog.IsComplete(q.id) or false
            decorated[i] = { q = q, category = QuestCategory(q, level), complete = complete, order = i }
        end

        local col = sortState and QUEST_SORTS[sortState.index]
        if sortState and col and col.sort then
            local ascending = sortState.ascending
            table.sort(decorated, function(a, b)
                local va, vb = col.sort(a.q), col.sort(b.q)
                if va ~= vb then
                    if ascending then return va < vb end
                    return va > vb
                end
                return a.order < b.order
            end)
            local elements = {}
            for i, d in ipairs(decorated) do
                elements[i] = { kind = "quest", q = d.q, category = d.category, complete = d.complete, idx = i }
            end
            return elements
        end

        local buckets = {}
        for _, g in ipairs(QUEST_GROUPS) do buckets[g.key] = {} end
        for _, d in ipairs(decorated) do
            local bucket = buckets[d.category]
            bucket[#bucket + 1] = d
        end

        local collapsed = ns.db.settings.questCollapsed
        local elements = {}
        for _, g in ipairs(QUEST_GROUPS) do
            local items = buckets[g.key]
            if #items > 0 then
                table.sort(items, function(a, b)
                    if a.complete ~= b.complete then return a.complete end
                    if a.q.level ~= b.q.level then return a.q.level < b.q.level end
                    return a.q.name < b.q.name
                end)
                local xpSum = 0
                for _, item in ipairs(items) do xpSum = xpSum + (item.q.xp or 0) end
                local folded = collapsed[g.key] == true
                elements[#elements + 1] = {
                    kind = "header", key = g.key, title = g.title, color = g.color,
                    count = #items, xp = xpSum, collapsed = folded,
                }
                if not folded then
                    for i, item in ipairs(items) do
                        elements[#elements + 1] = {
                            kind = "quest", q = item.q, category = item.category,
                            complete = item.complete, idx = i,
                        }
                    end
                end
            end
        end
        return elements
    end

    local function BuildHeader(button)
        local h = CreateFrame("Frame", nil, button)
        h:SetPoint("TOPLEFT", 0, -2)
        h:SetPoint("BOTTOMRIGHT", 0, 1)
        Theme.WoodBand(h)
        h.accent = Theme.LeftAccent(h, 3)
        h.fold = h:CreateTexture(nil, "ARTWORK")
        h.fold:SetSize(16, 16)
        h.fold:SetPoint("LEFT", 10, 0)
        h.title = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        h.title:SetPoint("LEFT", h.fold, "RIGHT", 6, 0)
        h.title:SetShadowOffset(1, -1)
        h.meta = h:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        h.meta:SetPoint("RIGHT", -12, 0)
        h.meta:SetTextColor(Theme.TAN[1], Theme.TAN[2], Theme.TAN[3])
        return h
    end

    local function BuildQuestRow(button)
        local r = CreateFrame("Frame", nil, button)
        r:SetAllPoints()
        r.bg = Theme.Fill(r, Theme.ROW_EVEN, "BACKGROUND", 0)
        r.accent = Theme.LeftAccent(r, 3)
        local sep = r:CreateTexture(nil, "BORDER")
        sep:SetPoint("BOTTOMLEFT", 4, 0)
        sep:SetPoint("BOTTOMRIGHT", -4, 0)
        sep:SetHeight(1)
        sep:SetColorTexture(Theme.DIVIDER[1], Theme.DIVIDER[2], Theme.DIVIDER[3], Theme.DIVIDER[4])

        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(16, 16)
        r.icon:SetPoint("LEFT", 11, 0)

        r.xp = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        r.xp:SetPoint("TOPRIGHT", -10, -7)
        r.xp:SetJustifyH("RIGHT")
        r.xp:SetWidth(72)

        r.time = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        r.time:SetPoint("BOTTOMRIGHT", -10, 6)
        r.time:SetJustifyH("RIGHT")
        r.time:SetWidth(72)

        r.badge1 = Theme.Badge(r, "GameFontHighlightSmall")
        r.badge1:SetPoint("RIGHT", r.xp, "LEFT", -8, 0)
        r.badge2 = Theme.Badge(r, "GameFontHighlightSmall")
        r.badge2:SetPoint("RIGHT", r.badge1, "LEFT", -5, 0)

        r.level = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        r.level:SetPoint("TOPLEFT", 34, -7)
        r.level:SetWidth(30)
        r.level:SetJustifyH("CENTER")

        r.title = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        r.title:SetPoint("TOPLEFT", r.level, "TOPRIGHT", 4, 1)
        r.title:SetJustifyH("LEFT")
        r.title:SetWordWrap(false)
        r.title:SetShadowOffset(1, -1)

        r.sub = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.sub:SetPoint("BOTTOMLEFT", 36, 6)
        r.sub:SetPoint("RIGHT", r.time, "LEFT", -10, 0)
        r.sub:SetJustifyH("LEFT")
        r.sub:SetWordWrap(false)

        return r
    end

    local function PaintQuestRow(r, e)
        local q = e.q
        local level = PlanLevel()
        local cat = e.category

        -- Surface fill, left accent bar, icon and title tint differentiate each quest category.
        local fill, accent, titleHex
        local iconPath, iconDesat = "Interface\\GossipFrame\\AvailableQuestIcon", false
        if cat == "active" and e.complete then
            fill, accent, titleHex = Theme.ROW_READY, { 0.28, 0.88, 0.45 }, "8ef0a2"
            iconPath = "Interface\\RaidFrame\\ReadyCheck-Ready"
        elseif cat == "active" then
            fill, accent, titleHex = Theme.ROW_ACTIVE, { 0.98, 0.78, 0.22 }, "ffe066"
            iconPath = "Interface\\GossipFrame\\ActiveQuestIcon"
        elseif cat == "done" then
            fill, accent, titleHex = Theme.ROW_MUTED, { 0.36, 0.34, 0.32 }, "787268"
            iconPath = q.status == "done" and "Interface\\RaidFrame\\ReadyCheck-Ready"
                or "Interface\\GossipFrame\\AvailableQuestIcon"
            iconDesat = true
        elseif cat == "group" then
            fill = Theme.ROW_GROUP
            if q.elite then
                accent, titleHex = { 0.92, 0.42, 0.30 }, "f4d8d0"
                iconPath = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
            else
                accent, titleHex = { 0.62, 0.56, 0.98 }, "e0daf8"
            end
        elseif cat == "later" then
            fill, accent, titleHex = Theme.ROW_MUTED, { 0.72, 0.50, 0.26 }, "b2a490"
            iconDesat = true
        else
            fill = e.idx % 2 == 0 and Theme.ROW_ODD or Theme.ROW_EVEN
            accent, titleHex = { 0.32, 0.78, 0.46 }, "f5ecd8"
        end

        r.bg:SetColorTexture(fill[1], fill[2], fill[3], fill[4] or 1)
        r.accent:SetColorTexture(accent[1], accent[2], accent[3], 0.92)
        r.icon:SetTexture(iconPath)
        r.icon:SetDesaturated(iconDesat)
        r.icon:SetVertexColor(iconDesat and 0.65 or 1, iconDesat and 0.65 or 1, iconDesat and 0.65 or 1)

        r.level:SetText(ns.Rules.Colorize(level, q.level, ("[%d]"):format(q.level)))
        r.title:SetText(Color(titleHex, q.name))

        -- Up to 2 crisp pill badges right of the title.
        local b1Text, b1r, b1g, b1b
        local b2Text, b2r, b2g, b2b
        if cat == "active" and e.complete then
            b1Text, b1r, b1g, b1b = "READY", 0.35, 0.92, 0.48
        elseif cat == "active" then
            b1Text, b1r, b1g, b1b = "IN LOG", 1, 0.82, 0.24
        elseif q.status == "level" then
            b1Text, b1r, b1g, b1b = "Lv " .. q.reqLevel .. "+", 1, 0.60, 0.25
        elseif q.status == "locked" then
            b1Text, b1r, b1g, b1b = "LOCKED", 0.68, 0.66, 0.62
        elseif q.status == "done" then
            b1Text, b1r, b1g, b1b = "DONE", 0.58, 0.58, 0.58
        elseif q.status == "skipped" then
            b1Text, b1r, b1g, b1b = "SKIPPED", 0.58, 0.58, 0.58
        elseif q.elite then
            b1Text, b1r, b1g, b1b = "ELITE", 0.96, 0.46, 0.34
        elseif q.inDungeon and not q.dungeon then
            b1Text, b1r, b1g, b1b = "DUNGEON", 0.68, 0.62, 1.0
        end

        if q.chain then
            local chainLabel = ("Chain %d/%d"):format(q.chain.position, q.chain.length)
            if not b1Text then
                b1Text, b1r, b1g, b1b = chainLabel, 0.48, 0.78, 0.96
            else
                b2Text, b2r, b2g, b2b = chainLabel, 0.48, 0.78, 0.96
            end
        elseif q.elite and b1Text and b1Text ~= "ELITE" then
            b2Text, b2r, b2g, b2b = "ELITE", 0.96, 0.46, 0.34
        end

        r.badge1:Set(b1Text, b1r, b1g, b1b)
        r.badge2:Set(b2Text, b2r, b2g, b2b)

        local rightEdge = r.xp
        if r.badge2:IsShown() then
            rightEdge = r.badge2
        elseif r.badge1:IsShown() then
            rightEdge = r.badge1
        end
        r.title:ClearAllPoints()
        r.title:SetPoint("TOPLEFT", r.level, "TOPRIGHT", 4, 1)
        r.title:SetPoint("RIGHT", rightEdge, "LEFT", -8, 0)

        if q.xp then
            local xpHex = (cat == "done" or cat == "later") and "8a8072" or "ffe082"
            r.xp:SetText(Color(xpHex, ns.Short(q.xp) .. " XP"))
        else
            r.xp:SetText(Color("787066", "? XP"))
        end
        r.time:SetText("~" .. ns.Duration(ns.Tracker.QuestMinutes(q)))

        -- Second line: difficulty · length · start/turn-in place · extra hint.
        local dot = "  |cff5a4d3f·|r  "
        local parts = {}
        local diffLabel = q.elite and q.difficultyLabel:gsub(" %(elite%)", "") or q.difficultyLabel
        parts[#parts + 1] = Color(DIFFICULTY_COLORS[q.difficulty] or "c0c0c0", diffLabel)
        local lenText = (q.kills > 0 and not q.rareDrops)
            and ("%s (%d kills)"):format(q.lengthLabel, q.kills) or q.lengthLabel
        parts[#parts + 1] = Color(q.rareDrops and "ff8040" or LENGTH_COLORS[q.length], lenText)
        if cat == "active" and e.complete then
            local finish = ns.Map.QuestEnd(q)
            local where = finish and ns.Map.PlaceName(finish) or ns.Map.StartPlace(q)
            parts[#parts + 1] = Color("58d670", "Turn in: " .. where)
        else
            parts[#parts + 1] = Color("b4a690", "Starts: ") .. Color("ded2bc", ns.Map.StartPlace(q))
        end
        if q.status == "locked" then
            parts[#parts + 1] = Color("968878", "Needs earlier quest")
        elseif q.chain and q.chain.hidden > 0 then
            parts[#parts + 1] = Color("7aa8c8", ("+%d follow-up%s"):format(q.chain.hidden,
                q.chain.hidden == 1 and "" or "s"))
        end
        r.sub:SetText(table.concat(parts, dot))
    end

    local function InitButton(button, e)
        if not button.headerParts then
            button.headerParts = BuildHeader(button)
            button.questParts = BuildQuestRow(button)
            Theme.Hover(button)
            button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            button:SetScript("OnClick", function(self, mouseButton)
                if self.element.kind == "header" then
                    ToggleGroup(self.element.key)
                elseif handlers.onClick then
                    handlers.onClick(self.element.q, mouseButton)
                end
            end)
            button:SetScript("OnEnter", function(self)
                if self.element.kind == "quest" and handlers.onEnter then
                    handlers.onEnter(self, self.element.q)
                end
            end)
            button:SetScript("OnLeave", HideTooltip)
        end
        button.element = e
        local isHeader = e.kind == "header"
        button.headerParts:SetShown(isHeader)
        button.questParts:SetShown(not isHeader)
        if isHeader then
            local h = button.headerParts
            if not Theme.Atlas(h.fold, e.collapsed and "campaign_headericon_closed" or "campaign_headericon_open") then
                h.fold:SetTexture(e.collapsed and "Interface\\Buttons\\UI-PlusButton-Up"
                    or "Interface\\Buttons\\UI-MinusButton-Up")
            end
            h.accent:SetColorTexture(e.color[1], e.color[2], e.color[3], 0.95)
            h.title:SetText(e.title)
            h.title:SetTextColor(e.color[1], e.color[2], e.color[3])
            local countText = e.count == 1 and "1 quest" or (e.count .. " quests")
            if e.xp > 0 then
                h.meta:SetText(("%s  ·  ~%s XP"):format(countText, ns.Short(e.xp)))
            else
                h.meta:SetText(countText)
            end
            return
        end
        PaintQuestRow(button.questParts, e)
    end

    local view = CreateScrollBoxListLinearView()
    view:SetElementExtentCalculator(function(_, e)
        return e.kind == "header" and QUEST_HEADER_HEIGHT or QUEST_ROW_HEIGHT
    end)
    view:SetElementInitializer("Button", InitButton)
    view:SetPadding(2, 6, 0, 0, 0)
    ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)

    local empty = list:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    empty:SetPoint("CENTER", scrollBox, "CENTER")

    function list:SetRows(rows, text)
        currentRows, emptyText = rows, text
        UpdateSortBar()
        summaryText:SetText(#rows > 0 and (#rows == 1 and "1 quest shown" or (#rows .. " quests shown")) or "")
        scrollBox:SetDataProvider(CreateDataProvider(BuildElements(rows)), ScrollBoxConstants.RetainScrollPosition)
        empty:SetText(#rows == 0 and (text or "") or "")
    end

    function list:ScrollToTop()
        scrollBox:ScrollToBegin()
    end

    return list
end

---Left and right text for one objective, e.g. "8 x Gnoll Paw", "28% drop: ~29 kills".
local function ObjectiveText(o)
    local count = (o.countGuessed and "~" or "") .. o.count
    local right
    if o.kind == "kill" then
        right = ("%s kills"):format(count)
    elseif o.rare then
        right = ("|cffff8040rare drop (%.1f%%), not counted|r"):format(o.chance * 100)
    elseif o.chance then
        right = ("%.0f%% drop: ~%d kills"):format(o.chance * 100, o.kills)
    else
        right = ("drop chance unknown: ~%d kills"):format(o.kills)
    end
    return ("%s x %s"):format(count, o.name or "?"), right
end

local STATUS_HELP = {
    available = "You can pick this up now.",
    active = "It's in your quest log.",
    done = "You've done this one.",
    skipped = "You took a quest that rules this one out.",
    locked = "You need to finish an earlier quest first.",
}

local function QuestTooltip(owner, q)
    local level = PlanLevel()
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(q.name)
    GameTooltip:AddDoubleLine("Quest level", tostring(q.level), 1, 1, 1, ns.Rules.LevelColor(level, q.level))
    GameTooltip:AddDoubleLine("Needs level", tostring(q.reqLevel), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("Difficulty", q.difficultyLabel, 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("Length", q.lengthLabel, 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("Time for you", "~" .. ns.Duration(ns.Tracker.QuestMinutes(q)), 1, 1, 1, 1, 1, 1)
    if q.xp then
        GameTooltip:AddDoubleLine(("XP at level %d"):format(level), ns.Short(q.xp), 1, 1, 1, 1, 1, 1)
    end
    if #q.objectives > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Objectives", 0.5, 0.83, 0.5)
        for _, o in ipairs(q.objectives) do
            local left, right = ObjectiveText(o)
            GameTooltip:AddDoubleLine(left, right, 1, 1, 1, 0.8, 0.8, 0.8)
        end
        GameTooltip:AddDoubleLine("Total", ("~%d kills, about %s XP"):format(q.kills, ns.Short(q.killXP)),
            1, 1, 1, 1, 1, 1)
        if q.rareDrops then
            GameTooltip:AddLine("Rare drops are luck: you find them, buy them or skip the quest.", 1, 0.5, 0.25, true)
        end
        if q.killsGuessed then
            GameTooltip:AddLine("~ means a guess: the data had no count or drop chance.", 0.6, 0.6, 0.6, true)
        end
    end
    if q.targetLevel then
        GameTooltip:AddDoubleLine("Enemy level", ("%.0f"):format(q.targetLevel), 1, 1, 1,
            ns.Rules.LevelColor(level, math.floor(q.targetLevel + 0.5)))
    end
    if q.starter then
        GameTooltip:AddDoubleLine(q.startsFromItem and "Starts from item" or "Quest giver", q.starter, 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:AddDoubleLine("Starts at", ns.Map.StartPlace(q), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddLine(" ")
    if q.status == "level" then
        GameTooltip:AddLine(("Opens at level %d."):format(q.reqLevel), 1, 0.5, 0.25)
    elseif STATUS_HELP[q.status] then
        GameTooltip:AddLine(STATUS_HELP[q.status], 0.8, 0.8, 0.8)
    end
    if q.elite then
        GameTooltip:AddLine("Has elite or boss targets: bring a group or be careful.", 1, 0.5, 0.25, true)
    end
    if q.chain then
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Quest chain", ("step %d of %d, ~%s XP left"):format(q.chain.position,
            q.chain.length, ns.Short(q.chain.xpLeft)), 0.5, 0.83, 0.5, 1, 1, 1)
        if q.chain.hidden > 0 then
            GameTooltip:AddLine(("%d later step%s of this chain %s folded into this row."):format(q.chain.hidden,
                q.chain.hidden == 1 and "" or "s", q.chain.hidden == 1 and "is" or "are"), 0.8, 0.8, 0.8, true)
        end
    end
    GameTooltip:AddLine(("Quest ID %d"):format(q.id), 0.5, 0.5, 0.5)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(q.chain and "Click for details and the whole chain." or "Click for details and the quest chain.", 0, 1, 0)
    GameTooltip:Show()
end

local function CreateCheck(parent, label, onClick)
    local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    check:SetSize(24, 24)
    check.Text:SetText(label)
    check:SetScript("OnClick", function(self)
        onClick(self:GetChecked())
        UI.Refresh()
    end)
    return check
end

local function CreateSmallButton(parent, text, width, onClick)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 22)
    button:SetText(text)
    button:SetScript("OnClick", onClick)
    return button
end

---------------------------------------------------------------------------
-- Zone progress bar (top of the Quests tab)
---------------------------------------------------------------------------
local PROGRESS_HEIGHT = 88

local function ProgressTooltip(owner)
    local p, nextZone = owner.progress, owner.nextZone
    if not p then return end
    GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(("%s (level %d-%d)"):format(p.name, p.band.low, p.band.high))
    GameTooltip:AddDoubleLine("Quests done", ("%d of %d"):format(p.done, p.total), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("Quests left worth doing", tostring(p.questsLeft), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("XP left", "~" .. ns.Short(p.xpLeft), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("Time left", "~" .. ns.Duration(p.minutesLeft), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("Kills along the way", "~" .. p.killsLeft, 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("You'll finish at level", ("%.1f"):format(p.finishLevel), 1, 1, 1, 1, 1, 1)
    if p.grayed > 0 then
        GameTooltip:AddLine(("%d quests here will be too low for you by the time you'd get to them, so they're left out.")
            :format(p.grayed), 0.6, 0.6, 0.6, true)
    end
    if p.locked > 0 then
        GameTooltip:AddLine(("%d quests need a higher level than you'll reach here."):format(p.locked),
            0.6, 0.6, 0.6, true)
    end
    if nextZone then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(("Then go to %s (%d-%d)."):format(nextZone.name, nextZone.band.low, nextZone.band.high),
            0.5, 0.83, 0.5, true)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(("Left = the remaining quests done in level order, levelling as you go. Time: each quest's kills at %s.")
        :format(ns.Tracker.PaceText()), 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
end

---The zone banner on top of the Quests tab: the zone's own map art behind its name, level
---range and the progress bar. Hover for the full breakdown.
local function CreateProgress(parent)
    local box = CreateFrame("Frame", nil, parent)
    box:SetPoint("TOPLEFT", 4, -4)
    box:SetPoint("TOPRIGHT", -4, -4)
    box:SetHeight(PROGRESS_HEIGHT - 8)
    box:EnableMouse(true)
    box:SetScript("OnEnter", ProgressTooltip)
    box:SetScript("OnLeave", HideTooltip)

    -- Layers, bottom to top: map art, then the overlay (shade + text + bar), then the border.
    -- Child frames draw above their parent, so each layer is its own frame.
    box.map = ns.Art.CreateMapView(box)
    local overlay = CreateFrame("Frame", nil, box)
    overlay:SetAllPoints()
    overlay:SetFrameLevel(box.map:GetFrameLevel() + 3)
    -- Darken the map, most on the left where the text is, plus a dark footer strip for details.
    local shade = overlay:CreateTexture(nil, "BACKGROUND")
    shade:SetAllPoints()
    shade:SetColorTexture(1, 1, 1, 1)
    shade:SetGradient("HORIZONTAL", CreateColor(0, 0, 0, 0.88), CreateColor(0, 0, 0, 0.42))
    local footerShade = overlay:CreateTexture(nil, "BORDER")
    footerShade:SetPoint("BOTTOMLEFT", 0, 0)
    footerShade:SetPoint("BOTTOMRIGHT", 0, 0)
    footerShade:SetHeight(24)
    footerShade:SetColorTexture(0.05, 0.035, 0.022, 0.76)
    local border = Theme.GoldFrame(box, 14, 3)
    border:SetFrameLevel(overlay:GetFrameLevel() + 5)
    box.bar = ns.Art.CreateRankBar(overlay)
    box.bar:SetPoint("TOPRIGHT", -10, -9)
    box.name = overlay:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    box.name:SetPoint("TOPLEFT", 12, -9)
    box.name:SetPoint("RIGHT", box.bar, "LEFT", -12, 0)
    box.name:SetJustifyH("LEFT")
    box.name:SetWordWrap(false)
    box.name:SetShadowOffset(1, -1)
    box.range = overlay:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    box.range:SetPoint("TOPLEFT", box.name, "BOTTOMLEFT", 0, -3)
    box.detail = overlay:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    box.detail:SetPoint("BOTTOMLEFT", 12, 7)
    box.detail:SetPoint("RIGHT", -12, 0)
    box.detail:SetJustifyH("LEFT")
    box.detail:SetWordWrap(false)
    return box
end

---Fill the banner for a zone. `nextRows` is the cached zone ranking used to suggest where to go
---next (passed in so this doesn't rank every zone again).
local function FillProgress(box, areaId, p, nextRows)
    box.progress = p
    ---@type table?
    local nextZone = p and nextRows and ns.Zones.NextZone(p, nextRows(math.floor(p.finishLevel))) or nil
    box.nextZone = nextZone

    box.map:SetMap(ns.Map.UiMapFor(areaId), "cover")
    box.name:SetText(ns.Source.ZoneName(areaId))
    if not p or p.total == 0 then
        box.range:SetText("")
        box.bar:SetProgress(0, "No levelling quests here for this level")
        box.detail:SetText("")
        return
    end
    box.range:SetText(("Level %d-%d"):format(p.band.low, p.band.high))
    box.bar:SetProgress(p.fraction, ("%d of %d quests done (%.0f%%)"):format(p.done, p.total, p.fraction * 100))
    local after = nextZone and ("  |  Then: |cffffffff%s|r"):format(nextZone.name) or ""
    local extra = {}
    if p.locked > 0 and p.backAt then extra[#extra + 1] = ("%d later (level %d+)"):format(p.locked, p.backAt) end
    if p.group > 0 then extra[#extra + 1] = ("%d elite"):format(p.group) end
    local extraText = #extra > 0 and ("  |  " .. table.concat(extra, ", ")) or ""
    if p.questsLeft == 0 and p.locked > 0 and p.backAt then
        box.detail:SetText(("|cffff9933Done for now:|r back at level %d for %d quests%s%s"):format(
            p.backAt, p.locked, p.group > 0 and (", %d elite"):format(p.group) or "", after))
    elseif p.questsLeft == 0 then
        box.detail:SetText("Nothing worth doing left here" .. extraText .. after)
    else
        box.detail:SetText(("~%s XP and ~%s left (%d quests)  |  Level %d when done%s%s"):format(
            ns.Short(p.xpLeft), ns.Duration(p.minutesLeft), p.questsLeft, math.floor(p.finishLevel), extraText, after))
    end
end

---------------------------------------------------------------------------
-- Quest log tab, laid out like the game's own quest log (the panel beside the world map): zone
-- headers you can fold, quest titles in difficulty colour, objectives under each quest, then where
-- to go. Zone headers are wood bands with the campaign log's fold icons.
---------------------------------------------------------------------------
local LOG_HEADER_HEIGHT, LOG_QUEST_HEIGHT, LOG_LINE_HEIGHT = 30, 26, 18
local LOG_INDENT = 24

local goToCache = {} -- [questId] = where its objectives are (doesn't change)

---Where to go for a quest you have: the hand-in when it's complete, else the objectives' camp.
local function GoTo(q, complete)
    if q.unknown then return nil end
    if complete then
        local finish = ns.Map.QuestEnd(q)
        return finish and ns.Map.PlaceName(finish) or nil
    end
    local cached = goToCache[q.id]
    if cached then return cached end
    local place = q.zone and ns.Source.ZoneName(q.zone) or nil
    local uiMapID = q.zone and ns.Map.UiMapFor(q.zone)
    if uiMapID then
        for _, objective in ipairs(ns.Map.ObjectivePoints(q, uiMapID)) do
            local name = ns.Map.ObjectivePlace(objective.points, uiMapID)
            if name then
                place = name
                break
            end
        end
    end
    goToCache[q.id] = place
    return place
end

---Your quest log as rows, under the game's own headers: QuestieDB's facts where it knows the
---quest, the game's progress and objective text.
local function LogRows(level)
    local rows, header = {}, nil
    for i = 1, C_QuestLog.GetNumQuestLogEntries() do
        local entry = C_QuestLog.GetInfo(i)
        if entry and entry.isHeader then
            header = entry.title
        elseif entry and not entry.isHidden and entry.questID then
            local id = entry.questID
            local q = ns.Quests.Info(id, level)
            if q then
                q.status = ns.Quests.Status(q, level)
            else
                q = { id = id, name = entry.title or ("Quest " .. id), level = entry.level, unknown = true }
            end
            q.zoneName = q.zone and ns.Source.ZoneName(q.zone) or ""
            q.header = header or q.zoneName
            q.complete = C_QuestLog.IsComplete(id)
            q.objectiveLines = {}
            for _, o in ipairs(C_QuestLog.GetQuestObjectives(id) or {}) do
                if o.text and o.text ~= "" then
                    q.objectiveLines[#q.objectiveLines + 1] = { text = o.text, finished = o.finished }
                end
            end
            q.goTo = GoTo(q, q.complete)
            if not q.unknown then
                local chain = ns.Chains.Build(id, level)
                if chain.length > 1 then
                    q.chainText = ("%d of %d"):format(chain.position, chain.length)
                end
            end
            rows[#rows + 1] = q
        end
    end
    return rows
end

---Flatten quests into header / quest / line elements, leaving out folded headers' quests.
local function LogElements(rows)
    local collapsed = ns.db.settings.logCollapsed
    local groups, order = {}, {}
    for _, q in ipairs(rows) do
        local group = groups[q.header]
        if not group then
            group = {}
            groups[q.header] = group
            order[#order + 1] = q.header
        end
        group[#group + 1] = q
    end
    local elements = {}
    for _, title in ipairs(order) do
        local folded = collapsed[title] == true
        elements[#elements + 1] = { kind = "header", title = title, count = #groups[title], collapsed = folded }
        if not folded then
            for i, q in ipairs(groups[title]) do
                elements[#elements + 1] = { kind = "quest", q = q, idx = i }
                if q.complete then
                    elements[#elements + 1] = { kind = "line", q = q, idx = i, ready = true,
                        text = q.goTo and ("Ready for turn-in: " .. q.goTo) or "Ready for turn-in" }
                else
                    for _, o in ipairs(q.objectiveLines) do
                        elements[#elements + 1] = { kind = "line", q = q, idx = i, text = o.text, finished = o.finished }
                    end
                    if q.goTo then
                        elements[#elements + 1] = { kind = "line", q = q, idx = i, goTo = true, text = "Go to: " .. q.goTo }
                    end
                end
            end
        end
    end
    return elements
end

---@param handlers table { onClick(q, mouseButton), onEnter(owner, q) }
local function CreateQuestLog(parent, handlers)
    local log = CreateFrame("Frame", nil, parent)
    log:SetAllPoints()
    ns.db.settings.logCollapsed = ns.db.settings.logCollapsed or {}
    local currentRows, emptyText = {}, nil

    local scrollBox = CreateFrame("Frame", nil, log, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT", 4, -4)
    scrollBox:SetPoint("BOTTOMRIGHT", -24, 4)
    local scrollBar = CreateFrame("EventFrame", nil, log, "MinimalScrollBar")
    scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 8, 0)
    scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 8, 0)

    local function ToggleHeader(title)
        local folded = ns.db.settings.logCollapsed
        folded[title] = not folded[title] or nil
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        log:SetRows(currentRows, emptyText)
    end

    -- Headers and quest titles share one pool of buttons, so each button carries the parts of both
    -- and shows the ones its row needs.
    local function BuildButton(button)
        local h = CreateFrame("Frame", nil, button)
        h:SetPoint("TOPLEFT", 0, -2)
        h:SetPoint("BOTTOMRIGHT", 0, 1)
        Theme.WoodBand(h)
        h.fold = h:CreateTexture(nil, "ARTWORK")
        h.fold:SetSize(18, 18)
        h.fold:SetPoint("LEFT", 8, 0)
        h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormalMed2")
        h.text:SetPoint("LEFT", h.fold, "RIGHT", 6, 0)
        h.text:SetShadowOffset(1, -1)
        h.count = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        h.count:SetPoint("RIGHT", -12, 0)
        h.count:SetTextColor(Theme.TAN[1], Theme.TAN[2], Theme.TAN[3])
        button.headerParts = h

        local q = CreateFrame("Frame", nil, button)
        q:SetAllPoints()
        q.bg = Theme.Fill(q, Theme.ROW_EVEN, "BACKGROUND", 0)
        q.accent = Theme.LeftAccent(q, 3)
        q.topRule = q:CreateTexture(nil, "BORDER")
        q.topRule:SetPoint("TOPLEFT", 0, 0)
        q.topRule:SetPoint("TOPRIGHT", 0, 0)
        q.topRule:SetHeight(1)
        q.topRule:SetColorTexture(Theme.DIVIDER[1], Theme.DIVIDER[2], Theme.DIVIDER[3], 0.6)
        q.text = q:CreateFontString(nil, "OVERLAY", "GameFontNormalLeft")
        q.text:SetPoint("LEFT", LOG_INDENT, -1)
        q.text:SetWordWrap(false)
        q.text:SetShadowOffset(1, -1)
        q.info = q:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        q.info:SetPoint("RIGHT", -10, -1)
        q.info:SetJustifyH("RIGHT")
        q.readyBadge = Theme.Badge(q, "GameFontHighlightSmall")
        q.readyBadge:SetPoint("RIGHT", q.info, "LEFT", -8, 0)
        q.check = q:CreateTexture(nil, "OVERLAY")
        if not Theme.Atlas(q.check, "questlog-icon-checkmark-yellow", true) then
            q.check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
            q.check:SetSize(14, 14)
        end
        q.check:SetPoint("LEFT", 7, -1)
        button.questParts = q

        Theme.Hover(button)
        button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        button:SetScript("OnClick", function(self, mouseButton)
            if self.element.kind == "header" then
                ToggleHeader(self.element.title)
            else
                handlers.onClick(self.element.q, mouseButton)
            end
        end)
        button:SetScript("OnEnter", function(self)
            if self.element.kind == "quest" then
                handlers.onEnter(self, self.element.q)
                if ns.WorldMapPins then ns.WorldMapPins.SetHoveredQuest(self.element.q.id) end
            end
        end)
        button:SetScript("OnLeave", function()
            HideTooltip()
            if ns.WorldMapPins then ns.WorldMapPins.SetHoveredQuest(nil) end
        end)
    end

    local function InitButton(button, e)
        if not button.headerParts then BuildButton(button) end
        button.element = e
        local isHeader = e.kind == "header"
        button.headerParts:SetShown(isHeader)
        button.questParts:SetShown(not isHeader)
        if isHeader then
            local h = button.headerParts
            if not Theme.Atlas(h.fold, e.collapsed and "campaign_headericon_closed" or "campaign_headericon_open") then
                h.fold:SetTexture(e.collapsed and "Interface\\Buttons\\UI-PlusButton-Up"
                    or "Interface\\Buttons\\UI-MinusButton-Up")
            end
            h.text:SetText(e.title)
            h.count:SetText(e.count == 1 and "1 quest" or (e.count .. " quests"))
            return
        end
        local q, parts = e.q, button.questParts
        local tracked = C_QuestLog.GetQuestWatchType and C_QuestLog.GetQuestWatchType(q.id) ~= nil
        local fill = q.complete and Theme.ROW_READY or ((e.idx or 1) % 2 == 0 and Theme.ROW_ODD or Theme.ROW_EVEN)
        parts.bg:SetColorTexture(fill[1], fill[2], fill[3], fill[4] or 1)
        if q.complete then
            parts.accent:SetColorTexture(0.28, 0.88, 0.45, 0.95)
            parts.readyBadge:Set(tracked and "READY · TRACKED" or "READY", 0.35, 0.92, 0.48)
        elseif tracked then
            parts.accent:SetColorTexture(Theme.GOLD[1], Theme.GOLD[2], Theme.GOLD[3], 0.9)
            parts.readyBadge:Set("TRACKED", 0.42, 0.80, 1.0)
        else
            parts.accent:SetColorTexture(Theme.GOLD[1], Theme.GOLD[2], Theme.GOLD[3], 0.35)
            parts.readyBadge:Set(nil)
        end
        parts.topRule:SetShown((e.idx or 1) > 1)
        local title = q.level and ("[%d] %s"):format(q.level, q.name) or q.name
        if q.unknown then
            parts.text:SetText(Color("a0a0a0", title))
        else
            parts.text:SetText(ns.Rules.Colorize(PlanLevel(), q.level, title))
        end
        parts.check:SetShown(q.complete)
        local info = {}
        if q.chainText then info[#info + 1] = Color("7ab8e0", "Chain " .. q.chainText) end
        if q.xp then info[#info + 1] = Color("e6cc7a", ns.Short(q.xp) .. " XP") end
        parts.info:SetText(table.concat(info, "   "))
        parts.text:ClearAllPoints()
        parts.text:SetPoint("LEFT", LOG_INDENT, -1)
        if parts.readyBadge:IsShown() then
            parts.text:SetPoint("RIGHT", parts.readyBadge, "LEFT", -8, 0)
        else
            parts.text:SetPoint("RIGHT", parts.info, "LEFT", -12, 0)
        end
    end

    local function InitLine(line, e)
        if not line.text then
            line.bg = Theme.Fill(line, Theme.ROW_EVEN, "BACKGROUND", 0)
            line.accent = Theme.LeftAccent(line, 3)
            line.dash = line:CreateFontString(nil, "OVERLAY", "ObjectiveFont")
            line.dash:SetPoint("TOPLEFT", LOG_INDENT + 10, -2)
            line.dash:SetText("- ")
            line.text = line:CreateFontString(nil, "OVERLAY", "ObjectiveFont")
            line.text:SetPoint("TOPLEFT", line.dash, "TOPRIGHT")
            line.text:SetPoint("RIGHT", -10, 0)
            line.text:SetWordWrap(false)
        end
        local fill = (e.q and e.q.complete) and Theme.ROW_READY
            or ((e.idx or 1) % 2 == 0 and Theme.ROW_ODD or Theme.ROW_EVEN)
        line.bg:SetColorTexture(fill[1], fill[2], fill[3], (fill[4] or 1) * 0.72)
        if e.q and e.q.complete then
            line.accent:SetColorTexture(0.28, 0.88, 0.45, 0.42)
        else
            line.accent:SetColorTexture(Theme.GOLD[1], Theme.GOLD[2], Theme.GOLD[3], 0.35)
        end
        line.text:SetText(e.text)
        if e.ready then
            line.text:SetTextColor(0.35, 0.88, 0.45)
        elseif e.goTo then
            line.text:SetTextColor(Theme.TAN[1], Theme.TAN[2], Theme.TAN[3])
        elseif e.finished then
            line.text:SetTextColor(0.5, 0.5, 0.5)
        else
            line.text:SetTextColor(0.92, 0.9, 0.86)
        end
        line.dash:SetTextColor(line.text:GetTextColor())
    end

    local view = CreateScrollBoxListLinearView()
    view:SetElementFactory(function(factory, e)
        if e.kind == "line" then
            factory("Frame", InitLine)
        else
            factory("Button", InitButton)
        end
    end)
    view:SetElementExtentCalculator(function(_, e)
        if e.kind == "header" then return LOG_HEADER_HEIGHT end
        return e.kind == "quest" and LOG_QUEST_HEIGHT or LOG_LINE_HEIGHT
    end)
    view:SetPadding(2, 8, 0, 0, 0)
    ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)

    local empty = log:CreateFontString(nil, "OVERLAY", "Game16Font")
    empty:SetPoint("CENTER", scrollBox, "CENTER")
    empty:SetTextColor(Theme.TAN[1], Theme.TAN[2], Theme.TAN[3])

    ---@param rows table[] from LogRows
    ---@param text string? shown when there are no rows
    function log:SetRows(rows, text)
        currentRows, emptyText = rows, text
        scrollBox:SetDataProvider(CreateDataProvider(LogElements(rows)), ScrollBoxConstants.RetainScrollPosition)
        empty:SetText(#rows == 0 and (text or "") or "")
    end

    return log
end

---------------------------------------------------------------------------
-- Details tab
---------------------------------------------------------------------------
local CHAIN_COLUMNS = {
    { title = "#", width = 22, justify = "RIGHT" },
    { title = "Lvl", width = 30, justify = "CENTER" },
    { title = "Quest", width = 250 },
    { title = "Zone", width = 134 },
    { title = "Starts at", width = 148 },
    { title = "XP", width = 48, justify = "RIGHT" },
    { title = "Status", width = 92 },
}

local DETAIL_MAP_WIDTH, DETAIL_MAP_HEIGHT = 225, 150
-- Dot colours for the objectives on the small map, in objective order.
local OBJECTIVE_COLORS = {
    { 1, 0.25, 0.25 }, { 1, 0.6, 0.1 }, { 0.75, 0.4, 1 }, { 0.3, 0.85, 1 }, { 0.4, 1, 0.4 },
}

local function FormatChainStep(q)
    local level = PlanLevel()
    local name = q.name
    if q.id == state.quest then name = Color("ffd100", "> " .. name) end
    return {
        tostring(q.index or ""),
        ns.Rules.Colorize(level, q.level, tostring(q.level)),
        name,
        q.zone and ns.Source.ZoneName(q.zone) or "",
        ns.Map.StartPlace(q),
        q.xp and ns.Short(q.xp) or "?",
        StatusText(q),
    }
end

local REWARD_ICON = 22

local function RewardButton(d, i)
    local b = d.rewardButtons[i]
    if b then return b end
    b = CreateFrame("Button", nil, d.content)
    b:SetSize(REWARD_ICON, REWARD_ICON)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.border = b:CreateTexture(nil, "OVERLAY")
    b.border:SetTexture("Interface\\Common\\WhiteIconFrame")
    b.border:SetAllPoints()
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    b.count:SetPoint("BOTTOMRIGHT", -1, 1)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.itemID then GameTooltip:SetItemByID(self.itemID) else GameTooltip:SetText(self.name or "?") end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", HideTooltip)
    d.rewardButtons[i] = b
    return b
end

local function RewardText(d, i)
    local t = d.rewardTexts[i]
    if t then return t end
    t = Theme.InkText(d.content, "GameFontHighlightSmall")
    d.rewardTexts[i] = t
    return t
end

---The rewards row: money, items, "Choose one:" items, reputation. Hover an item for its tooltip.
local function FillRewards(d, questId)
    local r = ns.Rewards.Get(questId)
    for _, b in ipairs(d.rewardButtons) do b:Hide() end
    for _, t in ipairs(d.rewardTexts) do t:Hide() end
    local buttons, texts, prev = 0, 0, d.rewardsLabel
    local function Place(region, gap)
        region:ClearAllPoints()
        region:SetPoint("LEFT", prev, "RIGHT", gap, 0)
        region:Show()
        prev = region
    end
    local function Text(s)
        texts = texts + 1
        local t = RewardText(d, texts)
        t:SetText(s)
        Place(t, 10)
    end
    local function Item(item)
        buttons = buttons + 1
        local b = RewardButton(d, buttons)
        b.itemID, b.name = item.itemID, item.name
        b.icon:SetTexture(item.texture or (item.itemID and C_Item.GetItemIconByID(item.itemID))
            or "Interface\\Icons\\INV_Misc_QuestionMark")
        b.count:SetText(item.count and item.count > 1 and item.count or "")
        local quality = item.quality or (item.itemID and C_Item.GetItemQualityByID(item.itemID))
        local color = quality and ITEM_QUALITY_COLORS[quality]
        b.border:SetShown(color ~= nil and quality >= 2)
        if color then b.border:SetVertexColor(color.r, color.g, color.b) end
        Place(b, buttons == 1 and 10 or 4)
    end
    if r.money > 0 then Text(GetMoneyString(r.money, true)) end
    for _, item in ipairs(r.items) do Item(item) end
    if #r.choices > 0 then
        Text("Choose one:")
        for _, item in ipairs(r.choices) do Item(item) end
    end
    for _, rep in ipairs(r.reputation) do
        Text(Color(Theme.INK_BLUE_HEX, ("%+d %s"):format(rep.value, rep.name)))
    end
    if not r.loaded and buttons == 0 and r.money == 0 then
        Text(Color(Theme.INK_SOFT_HEX, "Money and items: asking the game..."))
    elseif buttons == 0 and texts == 0 then
        Text(Color(Theme.INK_SOFT_HEX, "Only XP"))
    end
end

---Show one quest on the Details tab.
local function FillDetails(questId)
    local d = frame.details
    local level = PlanLevel()
    local q = questId and ns.Quests.Info(questId, level)
    d.content:SetShown(q ~= nil)
    d.empty:SetShown(q == nil)
    if not q then
        frame.heading:SetText("Details")
        return
    end
    q.status = ns.Quests.Status(q, level)
    local Source, Map = ns.Source, ns.Map
    local zoneName = q.zone and Source.ZoneName(q.zone) or "No zone"
    frame.heading:SetText(zoneName)

    d.title:SetText(ns.Rules.Colorize(level, q.level, ("[%d] %s"):format(q.level, q.name)))
    d.meta:SetText(("Needs level %d  |  %s  |  %s, ~%s  |  %s  |  %s XP  |  %s"):format(q.reqLevel,
        DifficultyText(q),
        (q.kills > 0 and not q.rareDrops) and ("%s (%d kills)"):format(q.lengthLabel, q.kills) or q.lengthLabel,
        ns.Duration(ns.Tracker.QuestMinutes(q)),
        q.elite and Color("ff8040", "Elite targets") or "No elites",
        q.xp and ns.Short(q.xp) or "?", StatusText(q)))

    local start = Map.QuestStart(q)
    if start then
        d.start:SetText(("Starts: |cff%s%s|r, %s"):format(Theme.INK_BLUE_HEX, start.name or "?", Map.Where(start)))
    elseif q.startsFromItem then
        d.start:SetText(("Starts: from the item |cff%s%s|r (drops, no fixed place)"):format(Theme.INK_BLUE_HEX, q.starter or "?"))
    else
        d.start:SetText("Starts: unknown")
    end
    d.pinStart:SetEnabled(start ~= nil)

    local finish = Map.QuestEnd(q)
    if finish then
        d.finish:SetText(("Hand in: |cff%s%s|r, %s"):format(Theme.INK_BLUE_HEX, finish.name or "?", Map.Where(finish)))
    else
        d.finish:SetText("Hand in: unknown")
    end
    d.pinEnd:SetEnabled(finish ~= nil)

    -- The small map: the zone where it starts (or ends, for quests from an item), with markers.
    local mapSpot = start or finish
    local uiMapID = mapSpot and Map.UiMapFor(mapSpot.areaId)
    local hasMap = uiMapID and d.map:SetMap(uiMapID, "fit") or false
    d.mapFrame:SetShown(hasMap)
    if hasMap then
        d.mapLabel:SetText(Source.ZoneName(Source.ParentZone(mapSpot.areaId)))
        -- Where the objectives are: a dot per spawn point, a colour per objective.
        local legend = {}
        for i, objective in ipairs(Map.ObjectivePoints(q, uiMapID)) do
            local color = OBJECTIVE_COLORS[(i - 1) % #OBJECTIVE_COLORS + 1]
            d.map:AddDots(objective.points, color[1], color[2], color[3])
            local name = objective.name
            local place = ns.Map.ObjectivePlace(objective.points, uiMapID)
            if objective.elsewhere then
                name = name .. " |cffa0a0a0(other zone)|r"
            elseif place then
                name = name .. " |cffa0a0a0- " .. place .. "|r"
            end
            legend[#legend + 1] = ns.Art.DotIcon(color[1], color[2], color[3]) .. " " .. name
        end
        d.mapLegend:SetText(table.concat(legend, "\n"))
        d.mapLegendBg:SetShown(#legend > 0)
        if start and Map.UiMapFor(start.areaId) == uiMapID then
            d.map:AddMarker(start.x, start.y, "Interface\\GossipFrame\\AvailableQuestIcon",
                { "Quest starts here", start.name or "?", Map.Where(start) },
                function() Map.PinQuestStart(q) end)
        end
        if finish and Map.UiMapFor(finish.areaId) == uiMapID then
            local x = finish.x
            -- Same spot as the start: nudge the ? so both stay visible.
            if start and math.abs(start.x - finish.x) < 1.5 and math.abs(start.y - finish.y) < 1.5 then x = x + 3 end
            d.map:AddMarker(x, finish.y, "Interface\\GossipFrame\\ActiveQuestIcon",
                { "Hand in here", finish.name or "?", Map.Where(finish) },
                function() Map.PinQuestEnd(q) end)
        end
    end

    local lines = {}
    for _, text in ipairs(Source.Quest.objectivesText(questId) or {}) do
        lines[#lines + 1] = text
    end
    for _, o in ipairs(q.objectives) do
        local left, right = ObjectiveText(o)
        lines[#lines + 1] = ("- %s  |cff%s(%s)|r"):format(left, Theme.INK_SOFT_HEX, (right:gsub("ff8040", Theme.INK_RED_HEX)))
    end
    if q.rareDrops then
        lines[#lines + 1] = Color(Theme.INK_RED_HEX, "Rare drops are luck: you find them, buy them or skip the quest.")
    end
    d.objectives:SetText(table.concat(lines, "\n"))

    FillRewards(d, questId)

    local chain = ns.Chains.Build(questId, level)
    for i, step in ipairs(chain.steps) do step.index = i end
    if chain.length <= 1 then
        d.chainHeading:SetText("Quest chain: none, this quest stands alone.")
        d.chainList:SetRows({}, "")
    else
        -- Every quest one step after this one: a chain can branch.
        local nextNames = {}
        for _, step in ipairs(chain.steps) do
            if step.step == 1 then nextNames[#nextNames + 1] = step.name end
        end
        d.chainHeading:SetText(("Quest chain: step %d of %d, %d done, ~%s XP left%s"):format(chain.position,
            chain.length, chain.done, ns.Short(chain.xpLeft),
            #nextNames > 0 and ("  |  Next: |cff%s%s|r"):format(Theme.INK_BLUE_HEX, table.concat(nextNames, " or "))
                or "  |  This is the last step"))
        d.chainList:SetRows(chain.steps, "")
    end
end

local function ShowDetails(questId)
    state.quest = questId
    if state.tab ~= TAB_DETAILS then state.back = state.tab end
    state.tab = TAB_DETAILS
    PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
    UI.Refresh()
end

local DETAIL_STRIP_HEIGHT = 58

---The Details tab: a quest page on parchment under a wood strip with the title, like the game's own
---quest page. The chain sits in a dark panel at the foot so its coloured rows stay readable.
local function CreateDetails(parent)
    local d = CreateFrame("Frame", nil, parent)
    d:SetAllPoints()
    d.empty = d:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    d.empty:SetPoint("CENTER")
    d.empty:SetTextColor(Theme.TAN[1], Theme.TAN[2], Theme.TAN[3])
    d.empty:SetText("Pick a quest on the Quests tab.")

    local c = CreateFrame("Frame", nil, d)
    c:SetAllPoints()
    d.content = c
    Theme.Parchment(c)

    local strip = CreateFrame("Frame", nil, c)
    strip:SetPoint("TOPLEFT")
    strip:SetPoint("TOPRIGHT")
    strip:SetHeight(DETAIL_STRIP_HEIGHT)
    Theme.WoodBand(strip)
    local filigree = strip:CreateTexture(nil, "OVERLAY")
    if Theme.Atlas(filigree, "banner-smallfiligree", true) then
        filigree:SetPoint("CENTER", strip, "BOTTOM", 0, 1)
    end

    d.title = strip:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    d.title:SetPoint("TOPLEFT", 14, -10)
    d.title:SetPoint("RIGHT", strip, "RIGHT", -110, 0)
    d.title:SetJustifyH("LEFT")
    d.title:SetWordWrap(false)
    d.title:SetShadowOffset(1, -1)

    local back = CreateSmallButton(strip, "< Back", 90, function()
        state.tab = state.back or TAB_QUESTS
        UI.Refresh()
    end)
    back:SetPoint("TOPRIGHT", -10, -8)

    d.meta = strip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    d.meta:SetPoint("TOPLEFT", d.title, "BOTTOMLEFT", 0, -7)
    d.meta:SetPoint("RIGHT", strip, "RIGHT", -14, 0)
    d.meta:SetJustifyH("LEFT")
    d.meta:SetWordWrap(false)

    -- Small map of where the quest starts and ends, top right, in a gold frame.
    d.mapFrame = CreateFrame("Frame", nil, c)
    d.mapFrame:SetSize(DETAIL_MAP_WIDTH + 6, DETAIL_MAP_HEIGHT + 6)
    d.mapFrame:SetPoint("TOPRIGHT", -16, -(DETAIL_STRIP_HEIGHT + 10))
    Theme.Fill(d.mapFrame, { 0, 0, 0, 1 })
    d.map = ns.Art.CreateMapView(d.mapFrame, DETAIL_MAP_WIDTH, DETAIL_MAP_HEIGHT)
    d.map:SetPoint("CENTER")
    Theme.GoldFrame(d.mapFrame, 12, 3):SetFrameLevel(d.map:GetFrameLevel() + 6)
    local labelFrame = CreateFrame("Frame", nil, d.mapFrame)
    labelFrame:SetAllPoints(d.map)
    labelFrame:SetFrameLevel(d.map:GetFrameLevel() + 2)
    local mapTopShade = labelFrame:CreateTexture(nil, "BACKGROUND")
    mapTopShade:SetPoint("TOPLEFT")
    mapTopShade:SetPoint("TOPRIGHT")
    mapTopShade:SetHeight(20)
    mapTopShade:SetColorTexture(0, 0, 0, 0.55)
    d.mapLabel = labelFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    d.mapLabel:SetPoint("TOPLEFT", 6, -4)
    d.mapLabel:SetShadowOffset(1, -1)
    -- Legend: one coloured dot per objective, bottom left.
    d.mapLegendBg = labelFrame:CreateTexture(nil, "BACKGROUND")
    d.mapLegendBg:SetPoint("BOTTOMLEFT")
    d.mapLegendBg:SetPoint("BOTTOMRIGHT")
    d.mapLegendBg:SetColorTexture(0, 0, 0, 0.62)
    d.mapLegend = labelFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    d.mapLegend:SetPoint("BOTTOMLEFT", 6, 4)
    d.mapLegend:SetPoint("RIGHT", -6, 0)
    d.mapLegend:SetJustifyH("LEFT")
    d.mapLegend:SetShadowOffset(1, -1)
    d.mapLegend:SetSpacing(1)
    d.mapLegendBg:SetPoint("TOP", d.mapLegend, "TOP", 0, 4)

    d.pinStart = CreateSmallButton(c, "Pin on map", 96, function()
        local q = ns.Quests.Static(state.quest)
        if q then ns.Map.PinQuestStart(q) end
    end)
    d.pinStart:SetPoint("TOPRIGHT", d.mapFrame, "TOPLEFT", -14, -2)
    d.start = Theme.InkText(c, "GameFontNormal")
    d.start:SetPoint("LEFT", c, "LEFT", 14, 0)
    d.start:SetPoint("RIGHT", d.pinStart, "LEFT", -10, 0)
    d.start:SetPoint("TOP", d.pinStart, "TOP", 0, -4)
    d.start:SetJustifyH("LEFT")
    d.start:SetWordWrap(false)

    d.pinEnd = CreateSmallButton(c, "Pin on map", 96, function()
        local q = ns.Quests.Static(state.quest)
        if q then ns.Map.PinQuestEnd(q) end
    end)
    d.pinEnd:SetPoint("TOPRIGHT", d.pinStart, "BOTTOMRIGHT", 0, -6)
    d.finish = Theme.InkText(c, "GameFontNormal")
    d.finish:SetPoint("LEFT", c, "LEFT", 14, 0)
    d.finish:SetPoint("RIGHT", d.pinEnd, "LEFT", -10, 0)
    d.finish:SetPoint("TOP", d.pinEnd, "TOP", 0, -4)
    d.finish:SetJustifyH("LEFT")
    d.finish:SetWordWrap(false)

    local objectivesLabel = Theme.InkText(c, "GameFontNormal")
    objectivesLabel:SetPoint("TOPLEFT", d.finish, "BOTTOMLEFT", 0, -14)
    objectivesLabel:SetText("Objectives")
    d.objectives = Theme.InkText(c, "GameFontHighlightSmall")
    d.objectives:SetPoint("TOPLEFT", objectivesLabel, "BOTTOMLEFT", 0, -6)
    d.objectives:SetPoint("RIGHT", d.mapFrame, "LEFT", -16, 0)
    d.objectives:SetJustifyH("LEFT")
    d.objectives:SetSpacing(3)
    d.objectives:SetMaxLines(5)

    local mapBottom = DETAIL_STRIP_HEIGHT + 10 + DETAIL_MAP_HEIGHT + 6
    local rule = Theme.Rule(c)
    rule:SetPoint("TOPLEFT", 14, -(mapBottom + 10))
    rule:SetPoint("RIGHT", c, "RIGHT", -14, 0)

    d.rewardsLabel = Theme.InkText(c, "GameFontNormal")
    d.rewardsLabel:SetPoint("TOPLEFT", c, "TOPLEFT", 14, -(mapBottom + 24))
    d.rewardsLabel:SetText("Rewards:")
    d.rewardButtons, d.rewardTexts = {}, {}

    d.chainHeading = Theme.InkText(c, "GameFontNormal")
    d.chainHeading:SetPoint("TOPLEFT", c, "TOPLEFT", 14, -(mapBottom + 54))
    d.chainHeading:SetPoint("RIGHT", c, "RIGHT", -14, 0)
    d.chainHeading:SetJustifyH("LEFT")

    local chainBox = CreateFrame("Frame", nil, c)
    chainBox:SetPoint("TOPLEFT", d.chainHeading, "BOTTOMLEFT", -2, -8)
    chainBox:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -12, 10)
    Theme.Fill(chainBox, Theme.BACKGROUND)
    Theme.GoldFrame(chainBox, 12, 2)
    d.chainList = CreateList(chainBox, "chain", CHAIN_COLUMNS, {
        format = FormatChainStep,
        style = function(q)
            if q.id == state.quest then
                return { fill = Theme.ROW_ACTIVE, accent = Theme.GOLD }
            elseif q.status == "done" or q.status == "skipped" then
                return { fill = Theme.ROW_MUTED }
            elseif q.status == "available" then
                return { accent = { 0.32, 0.78, 0.46, 0.85 } }
            elseif q.status == "active" then
                return { accent = { 0.95, 0.78, 0.22, 0.85 } }
            end
            return nil
        end,
        onEnter = QuestTooltip,
        onClick = function(q) ShowDetails(q.id) end,
    })
    return d
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------
local function ZoneRows(level)
    local rows = zoneCache[level]
    if not rows then
        rows = ns.Zones.Evaluate(level, level == UnitLevel("player") and UnitXP("player") or 0)
        zoneCache[level] = rows
    end
    return rows
end

local function DefaultZone(level)
    local here = ns.Source.CurrentZone()
    if here and ns.Index.zones[here] then return here end
    for _, row in ipairs(ZoneRows(level)) do
        if not row.dungeon then return row.areaId end
    end
    return nil
end

function UI.Refresh()
    if not frame or not frame:IsShown() then return end
    local level = PlanLevel()
    frame.levelText:SetText(tostring(level))
    frame.resetLevel:SetEnabled(state.level ~= nil)
    frame.tabRow:Select(state.tab)
    frame.tabRow:SetEnabled(TAB_DETAILS, state.quest ~= nil)
    local _, questCount = C_QuestLog.GetNumQuestLogEntries()
    frame.tabRow:SetCount(TAB_LOG, ("%d/%d"):format(questCount, C_QuestLog.GetMaxNumQuestsCanAccept()))

    if not ns.Index.ready then
        frame.status:SetText(("Reading QuestieDB... %d%%"):format(ns.Index.progress * 100))
        frame.zoneList:SetRows({}, "Reading quest data, one moment...")
        frame.zoneCards:SetRows({}, "Reading quest data, one moment...")
        frame.questList:SetRows({}, "Reading quest data, one moment...")
        return
    end

    frame.status:SetText(("Pace: %s  |  Data: QuestieDB %s"):format(ns.Tracker.PaceText(), ns.Source.version))

    local cards = ns.db.settings.cards
    local zoneSort = ns.db.settings.zoneSort or "best"
    frame.zoneList:SetShown(state.tab == TAB_ZONES and not cards)
    frame.dungeonList:SetShown(state.tab == TAB_DUNGEONS and not cards)
    frame.zoneCards:SetShown(state.tab == TAB_ZONES and cards)
    frame.dungeonCards:SetShown(state.tab == TAB_DUNGEONS and cards)
    frame.viewToggle:SetShown(state.tab == TAB_ZONES or state.tab == TAB_DUNGEONS)
    frame.viewToggle:SetText(cards and "List view" or "Card view")
    frame.sortToggle:SetShown(state.tab == TAB_ZONES or state.tab == TAB_DUNGEONS)
    frame.sortToggle:SetText(zoneSort == "level" and "Sort: Level" or "Sort: Best")
    frame.questBox:SetShown(state.tab == TAB_QUESTS)
    frame.details:SetShown(state.tab == TAB_DETAILS)
    frame.logList:SetShown(state.tab == TAB_LOG)
    frame.outleveledCheck:SetShown(state.tab == TAB_ZONES)
    frame.doneDungeonsCheck:SetShown(state.tab == TAB_DUNGEONS)
    frame.doneCheck:SetShown(state.tab == TAB_QUESTS)

    if state.tab == TAB_ZONES or state.tab == TAB_DUNGEONS then
        local wantDungeons = state.tab == TAB_DUNGEONS
        local rows = {}
        for _, row in ipairs(ZoneRows(level)) do
            if row.dungeon == wantDungeons then rows[#rows + 1] = row end
        end
        if zoneSort == "level" then
            table.sort(rows, ns.Zones.ByLevel)
        end
        if wantDungeons then
            frame.heading:SetText(("Dungeons for level %d"):format(level))
            local target = cards and frame.dungeonCards or frame.dungeonList
            target:SetRows(rows, "No dungeons with quests left for this level.")
        else
            frame.heading:SetText(("Zones for level %d"):format(level))
            local target = cards and frame.zoneCards or frame.zoneList
            target:SetRows(rows, "No zones with quests for this level.")
        end
    elseif state.tab == TAB_LOG then
        local rows = LogRows(level)
        frame.heading:SetText(("Quest log: %d/%d quests"):format(#rows, C_QuestLog.GetMaxNumQuestsCanAccept()))
        frame.logList:SetRows(rows, "Your quest log is empty.")
    elseif state.tab == TAB_DETAILS then
        ns.QuestXP.Ask(state.quest)
        FillDetails(state.quest)
    else
        state.zone = state.zone or DefaultZone(level)
        if not state.zone then
            frame.heading:SetText("Quests")
            frame.questList:SetRows({}, "Pick a zone on the Zones tab.")
            return
        end
        ns.QuestXP.AskZone(state.zone, level)
        local rows = ns.Chains.Fold(ns.Zones.QuestList(state.zone, level, ns.db.settings.showDone), level)
        -- No heading here: the zone banner below already names the zone.
        frame.heading:SetText("")
        FillProgress(frame.progress, state.zone,
            ns.Zones.Progress(state.zone, level, level == UnitLevel("player") and UnitXP("player") or 0),
            ZoneRows)
        frame.questList:SetRows(rows, "Nothing left here for this level.")
    end
end

---Forget cached rankings (quests done, level changed...) and redraw.
function UI.Invalidate()
    zoneCache = {}
    UI.Refresh()
end

local pending = false
---Invalidate a moment later, so a burst of events causes one refresh.
local function InvalidateSoon()
    if pending then return end
    pending = true
    C_Timer.After(0.5, function()
        pending = false
        UI.Invalidate()
    end)
end

local function SetTab(tab)
    state.tab = tab
    PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
    UI.Refresh()
end

local function SetPlanLevel(level)
    local mine = UnitLevel("player")
    level = math.max(1, math.min(level, GetMaxPlayerLevel()))
    state.level = level ~= mine and level or nil
    UI.Refresh()
end

---------------------------------------------------------------------------
-- Building the window (once, on first open)
---------------------------------------------------------------------------
local function Build()
    frame = CreateFrame("Frame", "LevelLogFrame", UIParent, "ButtonFrameTemplate")
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetTitle("LevelLog")
    frame:SetPortraitToAsset(JOURNAL_ICON)
    frame:Hide()
    tinsert(UISpecialFrames, "LevelLogFrame") -- Escape closes it

    -- The picture tabs sit over the content; the content (the inset) starts below them.
    frame.Inset:ClearAllPoints()
    frame.Inset:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -60 - TAB_ROW_HEIGHT - 2)
    frame.Inset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, 26)
    Theme.Fill(frame.Inset, Theme.BACKGROUND, "BACKGROUND", 7)
    frame.tabRow = Theme.CreatePictureTabs(frame, TAB_NAMES, TAB_PICTURES, function(index)
        if index == TAB_DETAILS and not state.quest then return end
        SetTab(index)
    end)
    frame.tabRow:SetPoint("TOPLEFT", frame, "TOPLEFT", 6, -60)
    frame.tabRow:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, -60)
    frame.tabRow:SetHeight(TAB_ROW_HEIGHT)

    -- Top bar: heading, level picker, filters.
    frame.heading = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.heading:SetPoint("TOPLEFT", frame, "TOPLEFT", 64, -34)

    frame.resetLevel = CreateSmallButton(frame, "Mine", 50, function() SetPlanLevel(UnitLevel("player")) end)
    frame.resetLevel:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, -30)
    local nextLevel = CreateSmallButton(frame, ">", 24, function() SetPlanLevel(PlanLevel() + 1) end)
    nextLevel:SetPoint("RIGHT", frame.resetLevel, "LEFT", -4, 0)
    frame.levelText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.levelText:SetPoint("RIGHT", nextLevel, "LEFT", -6, 0)
    frame.levelText:SetWidth(24)
    frame.levelText:SetJustifyH("CENTER")
    local prevLevel = CreateSmallButton(frame, "<", 24, function() SetPlanLevel(PlanLevel() - 1) end)
    prevLevel:SetPoint("RIGHT", frame.levelText, "LEFT", -6, 0)
    local levelLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    levelLabel:SetPoint("RIGHT", prevLevel, "LEFT", -6, 0)
    levelLabel:SetText("Plan for level")

    -- One filter per tab, anchored dynamically from each checkbox's label width so nothing overlaps.
    local function PlaceCheck(check)
        check:SetPoint("RIGHT", levelLabel, "LEFT", -(check.Text:GetStringWidth() + 24), 0)
    end
    frame.outleveledCheck = CreateCheck(frame, "Outleveled", function(checked) ns.db.settings.showOutleveled = checked; zoneCache = {} end)
    PlaceCheck(frame.outleveledCheck)
    frame.outleveledCheck:SetChecked(ns.db.settings.showOutleveled)
    frame.doneDungeonsCheck = CreateCheck(frame, "Done and outleveled", function(checked) ns.db.settings.showDoneDungeons = checked; zoneCache = {} end)
    PlaceCheck(frame.doneDungeonsCheck)
    frame.doneDungeonsCheck:SetChecked(ns.db.settings.showDoneDungeons)
    frame.doneCheck = CreateCheck(frame, "Done and gray", function(checked) ns.db.settings.showDone = checked end)
    PlaceCheck(frame.doneCheck)
    frame.doneCheck:SetChecked(ns.db.settings.showDone)

    -- Bottom bar.
    frame.status = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.status:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 12, 8)

    -- Lists live inside the inset.
    local function OpenZoneQuests(row)
        state.zone = row.areaId
        SetTab(TAB_QUESTS)
        frame.questList:ScrollToTop()
    end
    local zoneHandlers = {
        format = FormatZone,
        style = StyleZoneRow,
        onEnter = ZoneTooltip,
        onClick = function(row, mouseButton)
            if mouseButton ~= "RightButton" then OpenZoneQuests(row) end
        end,
    }
    local dungeonHandlers = {
        format = FormatZone,
        style = StyleZoneRow,
        onEnter = ZoneTooltip,
        onClick = function(row, mouseButton)
            if mouseButton ~= "RightButton" then return OpenZoneQuests(row) end
            local done = ns.Zones.ToggleDungeonDone(row.areaId)
            ns.Print(done and ("%s marked as done. Tick \"Done and outleveled\" to see it again."):format(row.name)
                or ("%s marked as not done."):format(row.name))
            HideTooltip()
            UI.Invalidate()
        end,
    }
    frame.zoneList = CreateList(frame.Inset, "zones", ZONE_COLUMNS, zoneHandlers)
    frame.dungeonList = CreateList(frame.Inset, "dungeons", ZONE_COLUMNS, dungeonHandlers)
    frame.zoneCards = CreateCards(frame.Inset, zoneHandlers)
    frame.dungeonCards = CreateCards(frame.Inset, dungeonHandlers)

    -- Cards/list and Best/Level toggles for the Zones and Dungeons tabs (bottom right).
    frame.viewToggle = CreateSmallButton(frame, "", 86, function()
        ns.db.settings.cards = not ns.db.settings.cards
        UI.Refresh()
    end)
    frame.viewToggle:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 4)
    frame.sortToggle = CreateSmallButton(frame, "", 92, function()
        ns.db.settings.zoneSort = (ns.db.settings.zoneSort == "level") and "best" or "level"
        ns.db.settings.sort.zones = nil
        ns.db.settings.sort.dungeons = nil
        frame.zoneList:ClearSort()
        frame.dungeonList:ClearSort()
        UI.Refresh()
    end)
    frame.sortToggle:SetPoint("RIGHT", frame.viewToggle, "LEFT", -6, 0)
    frame.questBox = CreateFrame("Frame", nil, frame.Inset)
    frame.questBox:SetAllPoints()
    frame.progress = CreateProgress(frame.questBox)
    local questListHolder = CreateFrame("Frame", nil, frame.questBox)
    questListHolder:SetPoint("TOPLEFT", 0, -PROGRESS_HEIGHT)
    questListHolder:SetPoint("BOTTOMRIGHT")
    frame.questList = CreateQuestList(questListHolder, {
        onEnter = QuestTooltip,
        onClick = function(q) ShowDetails(q.id) end,
    })
    frame.logList = CreateQuestLog(frame.Inset, {
        onEnter = function(owner, q) if not q.unknown then QuestTooltip(owner, q) end end,
        onClick = function(q, mouseButton)
            if mouseButton == "RightButton" or IsShiftKeyDown() then
                local tracked = C_QuestLog.GetQuestWatchType and C_QuestLog.GetQuestWatchType(q.id) ~= nil
                if tracked then
                    C_QuestLog.RemoveQuestWatch(q.id)
                else
                    C_QuestLog.AddQuestWatch(q.id)
                end
                PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
                return
            end
            if q.unknown then
                ns.Print(("%s isn't in QuestieDB's data, so there are no details for it."):format(q.name))
            else
                ShowDetails(q.id)
            end
        end,
    })
    frame.details = CreateDetails(frame.Inset)

    frame:SetScript("OnShow", function()
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
        UI.Invalidate()
    end)
    frame:SetScript("OnHide", function()
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE)
    end)
end

---On opening: the Quests tab of the zone or dungeon you're in, when it has quests in the data.
local function FollowPlayer()
    local here = ns.Index.ready and ns.Source.CurrentZone()
    if not here or not ns.Index.zones[here] then return end
    if state.zone ~= here then
        state.zone = here
        frame.questList:ScrollToTop()
    end
    state.tab = TAB_QUESTS
end

function UI.Toggle()
    if not ns.Source.lib then
        ns.Print("QuestieDB isn't available, so there's nothing to show.")
        return
    end
    if not frame then Build() end
    if frame:IsShown() then
        frame:Hide()
    else
        FollowPlayer()
        frame:Show()
    end
end

---Open the window on a tab (used by slash commands).
function UI.Show(tab)
    if not ns.Source.lib then return end
    if not frame then Build() end
    state.tab = tab or state.tab
    if frame:IsShown() then UI.Refresh() else frame:Show() end
end

---Open the window on one quest's details and chain.
---@param questId number
function UI.ShowQuestDetails(questId)
    state.quest = questId
    UI.Show(TAB_DETAILS)
end

---------------------------------------------------------------------------
-- Keep it current while open.
---------------------------------------------------------------------------
-- While indexing, only the status line changes; the lists stay as they are.
ns.On("LL_INDEX_PROGRESS", function(progress)
    if frame and frame:IsShown() then
        frame.status:SetText(("Reading QuestieDB... %d%%"):format(progress * 100))
    end
end)
ns.On("LL_INDEX_READY", UI.Invalidate)

-- Once the quests are worked out, build the (hidden) window too, so the first open is instant.
ns.On("LL_QUESTS_WARM", function()
    if not frame and ns.Source.lib then Build() end
end)

-- The Quest log tab follows your progress; Details redraws when a quest's rewards arrive.
local refreshPending = false
local function RefreshSoon()
    if refreshPending then return end
    refreshPending = true
    C_Timer.After(0.5, function()
        refreshPending = false
        UI.Refresh()
    end)
end
ns.On("QUEST_LOG_UPDATE", function()
    if frame and frame:IsShown() and state.tab == TAB_LOG then RefreshSoon() end
end)
ns.On("QUEST_WATCH_LIST_CHANGED", function()
    if frame and frame:IsShown() and state.tab == TAB_LOG then RefreshSoon() end
end)
ns.On("LL_REWARDS_LOADED", function(questId)
    if frame and frame:IsShown() and state.tab == TAB_DETAILS and state.quest == questId then RefreshSoon() end
end)
for _, event in ipairs({ "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_REMOVED", "PLAYER_LEVEL_UP",
    "ZONE_CHANGED_NEW_AREA", "LL_QUEST_XP_LEARNED" }) do
    ns.On(event, function()
        if frame and frame:IsShown() then InvalidateSoon() else zoneCache = {} end
    end)
end

---Open the window on the quests of the zone you're in.
function UI.ShowQuestsHere()
    state.zone = nil
    UI.Show(TAB_QUESTS)
end

ns.AddCommand("quests", "open the window on the quests of this zone", UI.ShowQuestsHere)

---------------------------------------------------------------------------
-- Keybinds (Bindings.xml). Key bindings run in the global environment, so they need a
-- global to call; this small table is LevelLog's only global besides its saved data.
---------------------------------------------------------------------------
-- The binding ids keep the addon's old name (Levelzone) on purpose: keys are saved by id, so
-- renaming them would drop keys people already bound.
BINDING_NAME_LEVELZONE_TOGGLE = "Open / close LevelLog"
BINDING_NAME_LEVELZONE_QUESTS = "Quests in this zone"

LevelLog = {
    Toggle = function() UI.Toggle() end,
    ShowQuests = function() UI.ShowQuestsHere() end,
}
