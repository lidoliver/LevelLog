-- Levelzone: UI
-- The main window: a Blizzard-style frame with three tabs.
--   Zones    - every zone that fits the chosen level. Click one to see its quests.
--   Dungeons - dungeons for the chosen level. Right-click one to mark it done.
--   Quests  - the quests in one zone with level, difficulty, XP, where it starts, status,
--             under a bar showing how far through the zone you are and what's left.
--             Click a quest for its details.
--   Details - one quest: where it starts and ends (with map pin buttons), objectives with drop
--             chances, and the whole quest chain around it.
-- Built from Blizzard's own templates (ButtonFrameTemplate, PanelTabButtonTemplate,
-- WowScrollBoxList, MinimalScrollBar) by calling them, not copying them.
-- Original code.

local _, ns = ...

local UI = {}
ns.UI = UI

local WIDTH, HEIGHT = 820, 520
local ROW_HEIGHT = 18
local COL_GAP = 6
local MAP_ICON = "Interface\\Icons\\INV_Misc_Map_01"

local TAB_ZONES, TAB_DUNGEONS, TAB_QUESTS, TAB_DETAILS = 1, 2, 3, 4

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
    header:SetHeight(16)
    local headerButtons = {}
    local x = 4
    for index, col in ipairs(columns) do
        local button = CreateFrame("Button", nil, header)
        button:SetPoint("LEFT", header, "LEFT", x, 0)
        button:SetSize(col.width, 16)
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
        button:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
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
    scrollBox:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -2)
    scrollBox:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -24, 4)

    local scrollBar = CreateFrame("EventFrame", nil, list, "MinimalScrollBar")
    scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 8, 0)
    scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 8, 0)

    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(ROW_HEIGHT)
    view:SetElementInitializer("Button", function(button, row)
        if not button.cells then
            button.cells = {}
            local cx = 4
            for i, col in ipairs(columns) do
                local cell = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                cell:SetPoint("LEFT", button, "LEFT", cx, 0)
                cell:SetWidth(col.width)
                cell:SetJustifyH(col.justify or "LEFT")
                cell:SetWordWrap(false)
                button.cells[i] = cell
                cx = cx + col.width + COL_GAP
            end
            button:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
            button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            button:SetScript("OnClick", function(self, mouseButton)
                if handlers.onClick then handlers.onClick(self.row, mouseButton) end
            end)
            button:SetScript("OnEnter", function(self)
                if handlers.onEnter then handlers.onEnter(self, self.row) end
            end)
            button:SetScript("OnLeave", HideTooltip)
        end
        button.row = row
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
        scrollBox:SetDataProvider(CreateDataProvider(Sorted(rows)), ScrollBoxConstants.RetainScrollPosition)
        empty:SetText(#rows == 0 and (text or "") or "")
    end

    function list:ScrollToTop()
        scrollBox:ScrollToBegin()
    end

    return list
end

---------------------------------------------------------------------------
-- Zones tab
---------------------------------------------------------------------------
local ZONE_COLUMNS = {
    { title = "Zone", width = 190, sort = function(r) return r.name end },
    { title = "Level", width = 50, justify = "CENTER", sort = function(r) return r.band.low * 100 + r.band.high end },
    { title = "Enemies", width = 56, justify = "CENTER", sort = function(r) return r.mobBand and r.mobBand.median or 0 end },
    { title = "Quests", width = 46, justify = "RIGHT", descFirst = true, sort = function(r) return r.quests end },
    { title = "XP", width = 56, justify = "RIGHT", descFirst = true, sort = function(r) return r.totalXP end },
    { title = "Time", width = 56, justify = "RIGHT", sort = function(r) return r.minutes end },
    { title = "XP/hour", width = 56, justify = "RIGHT", descFirst = true,
        sort = function(r) return r.measuredXpPerHour or r.xpPerHour end },
    { title = "Levels", width = 46, justify = "RIGHT", descFirst = true, sort = function(r) return r.levels end },
    { title = "Fit", width = 90, justify = "CENTER",
        sort = function(r) return ns.Zones.FIT_ORDER[r.fit] * 10 + (r.recommended and 0 or 1) end },
}

local function FormatZone(r)
    local level = PlanLevel()
    local name = r.name
    if r.recommended then name = Color("40c040", "* ") .. name end
    if r.here then name = name .. Color("7fd47f", " (here)") end
    local mobs = r.mobBand
        and ns.Rules.Colorize(level, r.mobBand.median, ("%d-%d"):format(r.mobBand.low, r.mobBand.high)) or "?"
    local rate = r.measuredXpPerHour and Color("7fd47f", ns.Short(r.measuredXpPerHour)) or ns.Short(r.xpPerHour)
    return {
        name,
        ns.Rules.Colorize(level, math.floor((r.band.low + r.band.high) / 2), ("%d-%d"):format(r.band.low, r.band.high)),
        mobs,
        tostring(r.quests),
        ns.Short(r.totalXP),
        ns.Duration(r.minutes),
        rate,
        ("%.1f"):format(r.levels),
        ns.Zones.FIT_LABELS[r.fit],
    }
end

local BAND_SOURCES = {
    game = "from the game",
    quests = "from its quest levels",
    mobs = "from its enemy levels",
}

local function ZoneTooltip(owner, r)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(r.name)
    GameTooltip:AddDoubleLine("Zone level", ("%d-%d (%s)"):format(r.band.low, r.band.high, BAND_SOURCES[r.bandSource]),
        1, 1, 1, 1, 1, 1)
    if r.mobBand then
        GameTooltip:AddDoubleLine("Enemies", ("%d-%d, mostly %d, %d%% elite"):format(
            r.mobBand.low, r.mobBand.high, r.mobBand.median, r.mobBand.eliteShare * 100 + 0.5), 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:AddDoubleLine("Quests left for you", tostring(r.quests), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("Quest XP", ns.Short(r.questXP), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("Kill XP from objectives", "~" .. ns.Short(r.killXP), 1, 1, 1, 1, 1, 1)
    if r.unknownXP > 0 then
        GameTooltip:AddLine(("%d quests have no XP data and count as 0."):format(r.unknownXP), 0.6, 0.6, 0.6, true)
    end
    GameTooltip:AddLine(" ")
    local minutes = ns.Tracker.MinutesPerQuest()
    GameTooltip:AddLine(("Time assumes %s per quest (%s)."):format(ns.Duration(minutes),
        r.paceMeasured and "your pace" or "default until you finish 5 quests"), 0.6, 0.6, 0.6, true)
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
-- Quests tab
---------------------------------------------------------------------------
local STATUS_ORDER = { available = 1, active = 2, level = 3, locked = 4, skipped = 5, done = 6 }

local QUEST_COLUMNS = {
    { title = "Lvl", width = 30, justify = "CENTER", sort = function(q) return q.level end },
    { title = "Quest", width = 220, sort = function(q) return q.name end },
    { title = "Difficulty", width = 96, sort = function(q) return q.difficulty end },
    { title = "Length", width = 76, sort = function(q) return q.kills end },
    { title = "XP", width = 46, justify = "RIGHT", descFirst = true, sort = function(q) return q.xp or 0 end },
    { title = "Starts at", width = 150, sort = function(q) return ns.Map.StartPlace(q) end },
    { title = "Status", width = 84, sort = function(q) return STATUS_ORDER[q.status] or 9 end },
}

local STATUS_TEXT = {
    available = Color("40c040", "Available"),
    active = Color("ffd100", "In quest log"),
    done = Color("808080", "Done"),
    skipped = Color("808080", "Not available"),
    locked = Color("a0a0a0", "Locked"),
}

local DIFFICULTY_COLORS = { "808080", "40c040", "ffd100", "ff8040", "ff2020", [6] = "8080ff" }
local LENGTH_COLORS = { "c0c0c0", "ffffff", "ffd100" }

local function FormatQuest(q)
    local level = PlanLevel()
    local status = STATUS_TEXT[q.status] or ""
    if q.status == "level" then status = Color("ff8040", "From level " .. q.reqLevel) end
    return {
        ns.Rules.Colorize(level, q.level, tostring(q.level)),
        q.name,
        Color(DIFFICULTY_COLORS[q.difficulty] or "ffffff", q.difficultyLabel),
        Color(q.rareDrops and "ff8040" or LENGTH_COLORS[q.length],
            (q.kills > 0 and not q.rareDrops) and ("%s (%d)"):format(q.lengthLabel, q.kills) or q.lengthLabel),
        q.xp and ns.Short(q.xp) or "?",
        ns.Map.StartPlace(q),
        status,
    }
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

local function StatusText(q)
    if q.status == "level" then return Color("ff8040", "From level " .. q.reqLevel) end
    return STATUS_TEXT[q.status] or ""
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
    GameTooltip:AddLine(("Quest ID %d"):format(q.id), 0.5, 0.5, 0.5)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click for details and the quest chain.", 0, 1, 0)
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
local PROGRESS_HEIGHT = 40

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
    local minutes, measured = ns.Tracker.MinutesPerQuest()
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(("Left = the remaining quests done in level order, levelling as you go. Time assumes %s per quest (%s).")
        :format(ns.Duration(minutes), measured and "your pace" or "default until you finish 5 quests"),
        0.6, 0.6, 0.6, true)
    GameTooltip:Show()
end

local function CreateProgress(parent)
    local box = CreateFrame("Frame", nil, parent)
    box:SetPoint("TOPLEFT", 10, -6)
    box:SetPoint("TOPRIGHT", -10, -6)
    box:SetHeight(PROGRESS_HEIGHT - 6)
    box:EnableMouse(true)
    box:SetScript("OnEnter", ProgressTooltip)
    box:SetScript("OnLeave", HideTooltip)

    local bar = CreateFrame("StatusBar", nil, box)
    bar:SetPoint("TOPLEFT", 2, -2)
    bar:SetPoint("TOPRIGHT", -2, -2)
    bar:SetHeight(14)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetStatusBarColor(0.25, 0.75, 0.25)
    bar:SetMinMaxValues(0, 1)
    local background = bar:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(0, 0, 0, 0.5)
    local border = CreateFrame("Frame", nil, bar, "BackdropTemplate")
    border:SetPoint("TOPLEFT", -2, 2)
    border:SetPoint("BOTTOMRIGHT", 2, -2)
    border:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 10 })
    border:SetBackdropBorderColor(0.6, 0.6, 0.6, 0.9)
    box.bar = bar

    box.barText = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    box.barText:SetPoint("CENTER")
    box.detail = box:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    box.detail:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -4)
    box.detail:SetPoint("RIGHT", box, "RIGHT")
    box.detail:SetJustifyH("LEFT")
    box.detail:SetWordWrap(false)
    return box
end

---Fill the progress bar for a zone. `nextRows` is the cached zone ranking used to suggest
---where to go next (passed in so this doesn't rank every zone again).
local function FillProgress(box, p, nextRows)
    box.progress = p
    ---@type table?
    local nextZone = p and nextRows and ns.Zones.NextZone(p, nextRows(math.floor(p.finishLevel))) or nil
    box.nextZone = nextZone
    if not p or p.total == 0 then
        box.bar:SetValue(0)
        box.barText:SetText("No levelling quests here for this level")
        box.detail:SetText("")
        return
    end
    box.bar:SetValue(p.fraction)
    box.barText:SetText(("%d of %d quests done (%.0f%%)"):format(p.done, p.total, p.fraction * 100))
    local after = nextZone and ("  |  Then: |cffffffff%s|r"):format(nextZone.name) or ""
    if p.questsLeft == 0 then
        box.detail:SetText("Nothing worth doing left here" .. after)
    else
        box.detail:SetText(("~%s XP and ~%s left (%d quests)  |  You'll be level %d when done%s"):format(
            ns.Short(p.xpLeft), ns.Duration(p.minutesLeft), p.questsLeft, math.floor(p.finishLevel), after))
    end
end

---------------------------------------------------------------------------
-- Details tab
---------------------------------------------------------------------------
local CHAIN_COLUMNS = {
    { title = "#", width = 22, justify = "RIGHT" },
    { title = "Lvl", width = 30, justify = "CENTER" },
    { title = "Quest", width = 220 },
    { title = "Zone", width = 130 },
    { title = "Starts at", width = 140 },
    { title = "XP", width = 46, justify = "RIGHT" },
    { title = "Status", width = 84 },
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
    d.meta:SetText(("Needs level %d  |  %s  |  %s  |  %s  |  %s XP  |  %s"):format(q.reqLevel,
        Color(DIFFICULTY_COLORS[q.difficulty] or "ffffff", q.difficultyLabel),
        (q.kills > 0 and not q.rareDrops) and ("%s (%d kills)"):format(q.lengthLabel, q.kills) or q.lengthLabel,
        q.elite and Color("ff8040", "Elite targets") or "No elites",
        q.xp and ns.Short(q.xp) or "?", StatusText(q)))

    local start = Map.QuestStart(q)
    if start then
        d.start:SetText(("Starts: |cffffffff%s|r, %s"):format(start.name or "?", Map.Where(start)))
    elseif q.startsFromItem then
        d.start:SetText(("Starts: from the item |cffffffff%s|r (drops, no fixed place)"):format(q.starter or "?"))
    else
        d.start:SetText("Starts: unknown")
    end
    d.pinStart:SetEnabled(start ~= nil)

    local finish = Map.QuestEnd(q)
    if finish then
        d.finish:SetText(("Hand in: |cffffffff%s|r, %s"):format(finish.name or "?", Map.Where(finish)))
    else
        d.finish:SetText("Hand in: unknown")
    end
    d.pinEnd:SetEnabled(finish ~= nil)

    local lines = {}
    for _, text in ipairs(Source.Quest.objectivesText(questId) or {}) do
        lines[#lines + 1] = Color("c0c0c0", text)
    end
    for _, o in ipairs(q.objectives) do
        local left, right = ObjectiveText(o)
        lines[#lines + 1] = ("  %s  |cffa0a0a0(%s)|r"):format(left, right)
    end
    if q.rareDrops then
        lines[#lines + 1] = Color("ff8040", "  Rare drops are luck: you find them, buy them or skip the quest.")
    end
    d.objectives:SetText(table.concat(lines, "\n"))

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
            #nextNames > 0 and ("  |  Next: |cffffffff%s|r"):format(table.concat(nextNames, " or "))
                or "  |  This is the last step"))
        d.chainList:SetRows(chain.steps, "")
    end
end

local function ShowDetails(questId)
    state.quest = questId
    state.tab = TAB_DETAILS
    PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
    UI.Refresh()
end

local function CreateDetails(parent)
    local d = CreateFrame("Frame", nil, parent)
    d:SetAllPoints()
    d.empty = d:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    d.empty:SetPoint("CENTER")
    d.empty:SetText("Pick a quest on the Quests tab.")

    local c = CreateFrame("Frame", nil, d)
    c:SetAllPoints()
    d.content = c

    d.title = c:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    d.title:SetPoint("TOPLEFT", 12, -10)
    d.title:SetPoint("RIGHT", c, "RIGHT", -140, 0)
    d.title:SetJustifyH("LEFT")

    local back = CreateSmallButton(c, "< Quests", 90, function()
        state.tab = TAB_QUESTS
        UI.Refresh()
    end)
    back:SetPoint("TOPRIGHT", -12, -8)

    d.meta = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    d.meta:SetPoint("TOPLEFT", d.title, "BOTTOMLEFT", 0, -6)

    d.start = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    d.start:SetPoint("TOPLEFT", d.meta, "BOTTOMLEFT", 0, -12)
    d.pinStart = CreateSmallButton(c, "Pin on map", 100, function()
        local q = ns.Quests.Static(state.quest)
        if q then ns.Map.PinQuestStart(q) end
    end)
    d.pinStart:SetPoint("LEFT", d.start, "RIGHT", 10, 0)

    d.finish = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    d.finish:SetPoint("TOPLEFT", d.start, "BOTTOMLEFT", 0, -12)
    d.pinEnd = CreateSmallButton(c, "Pin on map", 100, function()
        local q = ns.Quests.Static(state.quest)
        if q then ns.Map.PinQuestEnd(q) end
    end)
    d.pinEnd:SetPoint("LEFT", d.finish, "RIGHT", 10, 0)

    d.objectives = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    d.objectives:SetPoint("TOPLEFT", d.finish, "BOTTOMLEFT", 0, -12)
    d.objectives:SetPoint("RIGHT", c, "RIGHT", -12, 0)
    d.objectives:SetJustifyH("LEFT")
    d.objectives:SetSpacing(2)
    d.objectives:SetMaxLines(8)

    d.chainHeading = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    d.chainHeading:SetPoint("TOPLEFT", d.objectives, "BOTTOMLEFT", 0, -14)
    d.chainHeading:SetPoint("RIGHT", c, "RIGHT", -12, 0)
    d.chainHeading:SetJustifyH("LEFT")

    local chainBox = CreateFrame("Frame", nil, c)
    chainBox:SetPoint("TOPLEFT", d.chainHeading, "BOTTOMLEFT", -6, -2)
    chainBox:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", 0, 0)
    d.chainList = CreateList(chainBox, "chain", CHAIN_COLUMNS, {
        format = FormatChainStep,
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

    if not ns.Index.ready then
        frame.status:SetText(("Reading QuestieDB... %d%%"):format(ns.Index.progress * 100))
        frame.zoneList:SetRows({}, "Reading quest data, one moment...")
        frame.questList:SetRows({}, "Reading quest data, one moment...")
        return
    end

    local minutes, measured = ns.Tracker.MinutesPerQuest()
    frame.status:SetText(("Pace: %s per quest (%s)  |  Data: QuestieDB %s"):format(
        ns.Duration(minutes), measured and "yours" or "default", ns.Source.version))

    frame.zoneList:SetShown(state.tab == TAB_ZONES)
    frame.dungeonList:SetShown(state.tab == TAB_DUNGEONS)
    frame.questBox:SetShown(state.tab == TAB_QUESTS)
    frame.details:SetShown(state.tab == TAB_DETAILS)
    frame.outleveledCheck:SetShown(state.tab == TAB_ZONES)
    frame.doneDungeonsCheck:SetShown(state.tab == TAB_DUNGEONS)
    frame.doneCheck:SetShown(state.tab == TAB_QUESTS)
    PanelTemplates_SetTab(frame, state.tab)

    if state.tab == TAB_ZONES or state.tab == TAB_DUNGEONS then
        local wantDungeons = state.tab == TAB_DUNGEONS
        local rows = {}
        for _, row in ipairs(ZoneRows(level)) do
            if row.dungeon == wantDungeons then rows[#rows + 1] = row end
        end
        if wantDungeons then
            frame.heading:SetText(("Dungeons for level %d"):format(level))
            frame.dungeonList:SetRows(rows, "No dungeons with quests left for this level.")
        else
            frame.heading:SetText(("Zones for level %d"):format(level))
            frame.zoneList:SetRows(rows, "No zones with quests for this level.")
        end
    elseif state.tab == TAB_DETAILS then
        FillDetails(state.quest)
    else
        state.zone = state.zone or DefaultZone(level)
        if not state.zone then
            frame.heading:SetText("Quests")
            frame.questList:SetRows({}, "Pick a zone on the Zones tab.")
            return
        end
        local rows = ns.Zones.QuestList(state.zone, level, ns.db.settings.showDone)
        frame.heading:SetText(("%s: %d quests"):format(ns.Source.ZoneName(state.zone), #rows))
        FillProgress(frame.progress,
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
    frame = CreateFrame("Frame", "LevelzoneFrame", UIParent, "ButtonFrameTemplate")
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
    frame:SetTitle("Levelzone")
    frame:SetPortraitToAsset(MAP_ICON)
    frame:Hide()
    tinsert(UISpecialFrames, "LevelzoneFrame") -- Escape closes it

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
    local prevLevel = CreateSmallButton(frame, "<", 24, function() SetPlanLevel(PlanLevel() - 1) end)
    prevLevel:SetPoint("RIGHT", frame.levelText, "LEFT", -6, 0)
    local levelLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    levelLabel:SetPoint("RIGHT", prevLevel, "LEFT", -6, 0)
    levelLabel:SetText("Plan for level")

    -- One filter per tab, all in the same spot (the label sits right of the box).
    frame.outleveledCheck = CreateCheck(frame, "Outleveled", function(checked) ns.db.settings.showOutleveled = checked; zoneCache = {} end)
    frame.outleveledCheck:SetPoint("RIGHT", levelLabel, "LEFT", -90, 0)
    frame.outleveledCheck:SetChecked(ns.db.settings.showOutleveled)
    frame.doneDungeonsCheck = CreateCheck(frame, "Done and outleveled", function(checked) ns.db.settings.showDoneDungeons = checked; zoneCache = {} end)
    frame.doneDungeonsCheck:SetPoint("RIGHT", levelLabel, "LEFT", -150, 0)
    frame.doneDungeonsCheck:SetChecked(ns.db.settings.showDoneDungeons)
    frame.doneCheck = CreateCheck(frame, "Done and gray", function(checked) ns.db.settings.showDone = checked end)
    frame.doneCheck:SetPoint("RIGHT", levelLabel, "LEFT", -110, 0)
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
    frame.zoneList = CreateList(frame.Inset, "zones", ZONE_COLUMNS, {
        format = FormatZone,
        onEnter = ZoneTooltip,
        onClick = function(row, mouseButton)
            if mouseButton ~= "RightButton" then OpenZoneQuests(row) end
        end,
    })
    frame.dungeonList = CreateList(frame.Inset, "dungeons", ZONE_COLUMNS, {
        format = FormatZone,
        onEnter = ZoneTooltip,
        onClick = function(row, mouseButton)
            if mouseButton ~= "RightButton" then return OpenZoneQuests(row) end
            local done = ns.Zones.ToggleDungeonDone(row.areaId)
            ns.Print(done and ("%s marked as done. Tick \"Done and outleveled\" to see it again."):format(row.name)
                or ("%s marked as not done."):format(row.name))
            HideTooltip()
            UI.Invalidate()
        end,
    })
    frame.questBox = CreateFrame("Frame", nil, frame.Inset)
    frame.questBox:SetAllPoints()
    frame.progress = CreateProgress(frame.questBox)
    local questListHolder = CreateFrame("Frame", nil, frame.questBox)
    questListHolder:SetPoint("TOPLEFT", 0, -PROGRESS_HEIGHT)
    questListHolder:SetPoint("BOTTOMRIGHT")
    frame.questList = CreateList(questListHolder, "quests", QUEST_COLUMNS, {
        format = FormatQuest,
        onEnter = QuestTooltip,
        onClick = function(q) ShowDetails(q.id) end,
    })
    frame.details = CreateDetails(frame.Inset)

    -- Tabs under the frame, like Blizzard's windows.
    local tabNames = { "Zones", "Dungeons", "Quests", "Details" }
    for i, name in ipairs(tabNames) do
        local tab = CreateFrame("Button", "LevelzoneFrameTab" .. i, frame, "PanelTabButtonTemplate")
        tab:SetID(i)
        tab:SetText(name)
        tab:SetScript("OnClick", function(self) SetTab(self:GetID()) end)
    end
    frame.Tabs[1]:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 5, 2)
    PanelTemplates_SetNumTabs(frame, #tabNames)
    PanelTemplates_AnchorTabs(frame)
    PanelTemplates_SetTab(frame, state.tab)

    frame:SetScript("OnShow", function()
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
        UI.Invalidate()
    end)
    frame:SetScript("OnHide", function()
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE)
    end)
end

function UI.Toggle()
    if not ns.Source.lib then
        ns.Print("QuestieDB isn't available, so there's nothing to show.")
        return
    end
    if not frame then Build() end
    frame:SetShown(not frame:IsShown())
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
ns.On("LZ_INDEX_PROGRESS", function(progress)
    if frame and frame:IsShown() then
        frame.status:SetText(("Reading QuestieDB... %d%%"):format(progress * 100))
    end
end)
ns.On("LZ_INDEX_READY", UI.Invalidate)
for _, event in ipairs({ "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_REMOVED", "PLAYER_LEVEL_UP",
    "ZONE_CHANGED_NEW_AREA" }) do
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
-- global to call; this small table is Levelzone's only global besides its saved data.
---------------------------------------------------------------------------
BINDING_NAME_LEVELZONE_TOGGLE = "Open / close Levelzone"
BINDING_NAME_LEVELZONE_QUESTS = "Quests in this zone"

Levelzone = {
    Toggle = function() UI.Toggle() end,
    ShowQuests = function() UI.ShowQuestsHere() end,
}
