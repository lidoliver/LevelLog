-- LevelLog: Core
-- Namespace, event dispatch, saved data and the /ll slash command.
-- Original code. Anything borrowed is credited in CREDITS.md and at the spot it's used.

local ADDON_NAME, ns = ...

ns.name = ADDON_NAME
ns.version = C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version") or "dev"

-- Bump these when the shape of the saved tables changes, and add a migration step.
local DB_SCHEMA = 1
local CHAR_SCHEMA = 1

---Print to chat with the addon's coloured prefix.
function ns.Print(...)
    print("|cff7fd47fLevelLog|r", ...)
end

---------------------------------------------------------------------------
-- Events: one hidden frame receives every event and fans it out to the
-- functions registered with ns.On, so each file can listen independently.
-- ns.Fire sends our own internal messages (names start with "LL_") the same way.
---------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local handlers = {}

---Run fn every time event fires. Several handlers per event are fine.
---@param event string
---@param fn function
function ns.On(event, fn)
    local list = handlers[event]
    if not list then
        list = {}
        handlers[event] = list
        if not event:find("^LL_") then
            eventFrame:RegisterEvent(event)
        end
    end
    list[#list + 1] = fn
end

---Send an internal message to everything registered with ns.On.
---@param message string
function ns.Fire(message, ...)
    local list = handlers[message]
    if not list then return end
    for _, fn in ipairs(list) do
        fn(...)
    end
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    for _, fn in ipairs(handlers[event]) do
        fn(...)
    end
end)

---------------------------------------------------------------------------
-- Saved data. WoW loads these from WTF/.../SavedVariables just before
-- ADDON_LOADED fires for us, and writes them back on logout or /reload.
---------------------------------------------------------------------------
--
-- LevelLogDB (account-wide) = {
--   schema     = 1,
--   xpToLevel  = { [level] = xp needed to reach level+1, learned from UnitXPMax },
--   places     = { [npcId] = subzone name where you met that quest giver, e.g. "Goldshire" },
--   questXP    = { [questId] = { xp, level } }: quest rewards read from the game (QuestXP.lua),
--   settings   = { showDone, showDoneDungeons, showOutleveled, cards,
--                  sort = { [listKey] = { index = column, ascending = bool } } },
-- }
--
-- LevelLogCharDB (this character) = {
--   schema        = 1,
--   zones         = { [areaId] = { seconds, xp, questXP, kills, killXP, quests } },
--   killGaps      = { seconds between kills (<= 2 min), newest last, at most 100 },
--   dungeonsDone  = { [areaId] = true for dungeons you marked done (right-click in the Zones tab) },
-- }
---------------------------------------------------------------------------
ns.On("ADDON_LOADED", function(name)
    if name ~= ADDON_NAME then return end

    LevelLogDB = LevelLogDB or {}
    local db = LevelLogDB
    db.schema = db.schema or DB_SCHEMA
    db.xpToLevel = db.xpToLevel or {}
    db.places = db.places or {}
    db.questXP = db.questXP or {} -- [questId] = { xp, level }: rewards read from the game
    db.settings = db.settings or {}
    db.settings.bar = nil -- the old floating bar (removed); progress lives in the window now
    if db.settings.showDone == nil then db.settings.showDone = false end
    db.settings.showDungeons = nil -- dungeons have their own tab now
    if db.settings.showDoneDungeons == nil then db.settings.showDoneDungeons = false end
    if db.settings.showOutleveled == nil then db.settings.showOutleveled = false end
    if db.settings.cards == nil then db.settings.cards = true end -- card view on Zones/Dungeons
    if db.settings.zoneSort == nil then db.settings.zoneSort = "best" end
    if db.settings.questTracker == nil then db.settings.questTracker = true end
    if db.settings.trackedMapPins == nil then db.settings.trackedMapPins = true end
    if db.settings.trackerCollapsed == nil then db.settings.trackerCollapsed = false end
    if db.settings.trackerNumbers == nil then db.settings.trackerNumbers = false end
    db.settings.sort = db.settings.sort or {}
    ns.db = db

    LevelLogCharDB = LevelLogCharDB or {}
    local char = LevelLogCharDB
    char.schema = char.schema or CHAR_SCHEMA
    char.zones = char.zones or {}
    char.killGaps = char.killGaps or {}
    char.accepted, char.questMinutes = nil, nil -- old accept-to-turn-in pace, replaced
    char.dungeonsDone = char.dungeonsDone or {}
    ns.char = char
end)

ns.On("PLAYER_LOGIN", function()
    local ok, err = ns.Source.Init()
    if not ok then
        ns.Print("|cffff6060can't start:|r " .. err)
        return
    end
    ns.Index.Start()
end)

---------------------------------------------------------------------------
-- Slash commands: other files add subcommands with ns.AddCommand.
---------------------------------------------------------------------------
local commands, commandOrder = {}, {}

---@param name string    subcommand typed after /ll
---@param help string    one line shown in /ll help
---@param fn fun(args: string)
function ns.AddCommand(name, help, fn)
    commands[name] = { help = help, fn = fn }
    commandOrder[#commandOrder + 1] = name
end

local function ShowHelp()
    ns.Print(("v%s commands:"):format(ns.version))
    print("  /ll  open or close the window")
    for _, name in ipairs(commandOrder) do
        print(("  /ll %s  %s"):format(name, commands[name].help))
    end
end

SLASH_LEVELLOG1 = "/ll"
SLASH_LEVELLOG2 = "/levellog"
SLASH_LEVELLOG3 = "/lj" -- the old names (Leveling Journal, Levelzone) still work
SLASH_LEVELLOG4 = "/lz"
SlashCmdList.LEVELLOG = function(msg)
    local cmd, rest = strtrim(msg or ""):match("^(%S*)%s*(.*)$")
    cmd = cmd:lower()
    if cmd == "" then
        ns.UI.Toggle()
        return
    end
    local entry = commands[cmd]
    if entry then
        entry.fn(rest)
    else
        ShowHelp()
    end
end

ns.AddCommand("help", "list commands", ShowHelp)

---------------------------------------------------------------------------
-- Small shared helpers.
---------------------------------------------------------------------------

---12345 -> "12.3k", 950 -> "950".
---@param n number
---@return string
function ns.Short(n)
    n = n or 0
    if n >= 1000000 then return ("%.1fm"):format(n / 1000000) end
    if n >= 10000 then return ("%.0fk"):format(n / 1000) end
    if n >= 1000 then return ("%.1fk"):format(n / 1000) end
    return tostring(math.floor(n + 0.5))
end

---Minutes -> "45m" or "2h 10m".
---@param minutes number
---@return string
function ns.Duration(minutes)
    minutes = math.floor((minutes or 0) + 0.5)
    if minutes < 60 then return minutes .. "m" end
    local h, m = math.floor(minutes / 60), minutes % 60
    if m == 0 then return h .. "h" end
    return ("%dh %dm"):format(h, m)
end
