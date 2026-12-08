-- Fake WoW API for the tests. dofile("tests/stubs.lua") then Load(); run from the addon folder.
local frames = {}
CreateFrame = function()
  local f = { events = {} }
  function f:RegisterEvent(e) self.events[e] = true end
  function f:UnregisterEvent(e) self.events[e] = nil end
  function f:SetScript(_, fn) self.fn = fn end
  frames[#frames + 1] = f
  return f
end
function Fire(event, ...) for _, f in ipairs(frames) do if f.fn then f.fn(f, event, ...) end end end
C_Timer = { After = function(_, fn) fn() end }
SlashCmdList = {}
Chat = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) Chat[#Chat + 1] = m end }
date = os.date
time = os.time
combat = false
InCombatLockdown = function() return combat end
CVars = {}
SetCalls = {}
GetCVar = function(n) return CVars[n] end
SetCVar = function(n, v) CVars[n] = tostring(v); SetCalls[#SetCalls + 1] = n end
ConsoleExec = function() end
GetZoneText = function() return "Orgrimmar" end
GetSubZoneText = function() return "Valley of Strength" end
IsAddOnLoaded = function() return false end
instance = nil -- "party", "raid"... when inside one
IsInInstance = function() return instance ~= nil, instance or "none" end
GetCVarDefault = function(n) return CVarDefaults and CVarDefaults[n] end

fails, total = 0, 0
function check(label, cond)
  total = total + 1
  if not cond then fails = fails + 1; io.write("FAIL  " .. label .. "\n") end
end
function finish(name)
  io.write(string.format("%s: %d/%d passed\n", name, total - fails, total))
  os.exit(fails == 0 and 0 or 1)
end

function Load()
  local ns = {}
  for _, f in ipairs({ "Core.lua", "Share.lua", "Items.lua", "Graphics.lua" }) do
    assert(loadfile(f))("LetsGetRich", ns)
  end
  ns.GraphicsUI = { Toggle = function() end, ToggleMore = function() end }
  return ns
end
