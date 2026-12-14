-- Offline report: ranks zones at several levels using the real installed QuestieDB.
-- Run: QDB=<QuestieDB folder> luajit tools/zones-report.lua   (FACTION=Horde for Horde)
-- Loads LevelLog's logic files offline on top of the QuestieDB harness, with WoW API stubs.
local here = arg[0]:match("^(.*)/") or "."
package.path = here .. "/?.lua;" .. package.path
dofile(here .. "/qdb.lua")
local enumNames = {}
local Lib = _G.LibQuestieDB
for k, v in pairs(Lib.Enum.zoneIDs) do enumNames[v] = k end
C_Map = { GetAreaInfo = function(a) return enumNames[a] end, GetBestMapForUnit = function() return nil end, GetMapInfo = function() return nil end }
C_QuestLog = { IsQuestFlaggedCompleted = function() return false end, GetLogIndexForQuestID = function() return nil end,
  RequestLoadQuestByID = function() end }
GetQuestLogRewardXP = function() return 0 end
UnitLevel = UnitLevel or function() return 1 end -- QuestXP asks about dungeon quests once the index is built
UnitRace = function() if os.getenv("FACTION") == "Horde" then return "Orc", "Orc", 2 end return "Human", "Human", 1 end
UnitClass = function() return "Warrior", "WARRIOR", 1 end
GetMaxPlayerLevel = function() return 60 end
IsInInstance = function() return false end
C_Timer = { NewTicker = function() end, After = function() end }
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
SlashCmdList = {}
local ns = {}
local dir = here .. "/../"
for _, f in ipairs({"Core.lua","Source.lua","Rules.lua","Index.lua","Quests.lua","QuestXP.lua","Tracker.lua","Zones.lua","Map.lua"}) do
  assert(loadfile(dir .. f))("LevelLog", ns)
end
ns.db = { xpToLevel = {}, settings = {}, questXP = {} }
ns.char = { zones = {}, killGaps = {}, dungeonsDone = {} }
assert(ns.Source.Init())
local t0 = os.clock(); ns.Index.Start(true); print(("index built in %.2fs"):format(os.clock() - t0))
UnitLevel = function() return 1 end
for _, level in ipairs({5, 15, 25, 35, 45, 55}) do
  local rows = ns.Zones.Evaluate(level, 0)
  print(("== %s level %d"):format(os.getenv("FACTION") or "Alliance", level))
  local shown, d = 0, {}
  for _, r in ipairs(rows) do
    if r.fit == "dungeon" then d[#d+1] = r.name .. " " .. r.band.low .. "-" .. r.band.high
    elseif (r.fit == "good" or r.fit == "few") and shown < 6 then print((ns.Zones.FormatRow(r):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))); shown = shown + 1 end
  end
  print("  dungeons: " .. table.concat(d, ", "))
end
