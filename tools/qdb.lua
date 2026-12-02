-- Offline harness: loads the installed QuestieDB (Forever, baked) under LuaJIT with tiny WoW API stubs.
-- Test tool only; reads QuestieDB in place, nothing is copied.
local D = os.getenv("QDB")
local toc = D .. "/QuestieDB_Forever.toc"
local meta, files = {}, {}
for line in io.lines(toc) do
  local k, v = line:match("^## ([^:]+): ?(.*)$")
  if k then meta[k] = v
  elseif not line:match("^#") and line:match("%S") then files[#files+1] = line:gsub("\\", "/") end
end
dofile((arg[0]:match("^(.*)/") or ".") .. "/encoding.lua")
local function md(_, k) return meta[k] end
C_AddOns = { GetAddOnMetadata = md }
GetAddOnMetadata = md
UnitFactionGroup = function() return os.getenv("FACTION") or "Alliance" end
UnitClassBase = function() return "WARRIOR", 1 end
GetLocale = function() return "enUS" end
C_Seasons = { GetActiveSeason = function() return nil end }
local frameMT = { __index = function() return function() end end }
CreateFrame = function() return setmetatable({}, frameMT) end
print = print
local ns = {}
for _, f in ipairs(files) do
  local chunk = assert(loadfile(D .. "/" .. f))
  chunk("QuestieDB", ns)
end
return ns
