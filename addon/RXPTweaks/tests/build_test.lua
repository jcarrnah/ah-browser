-- luajit tests/build_test.lua   (run from the addon folder)
local macros, hooks, edits = {}, {}, 0
GetMacroInfo = function(n) return macros[n] and n or nil end
GetMacroBody = function(n) return macros[n] end
EditMacro = function(which, name, icon, body)
  macros[name] = body; edits = edits + 1
  for _, h in ipairs(hooks) do h(which, name, icon, body) end
end
hooksecurefunc = function(name, fn) assert(name == "EditMacro"); hooks[#hooks + 1] = fn end
local combat = false
InCombatLockdown = function() return combat end
local frame
CreateFrame = function()
  frame = { RegisterEvent = function() end, SetScript = function(self, _, fn) self.fn = fn end }
  return frame
end
SlashCmdList = {}
wipe = function(t) for k in pairs(t) do t[k] = nil end end
print = function() end

local ns = {}
assert(loadfile("RXPTweaks.lua"))("RXPTweaks", ns)
local T = ns.T
frame.fn(frame, "ADDON_LOADED", "RXPTweaks")

local fails, total = 0, 0
local function check(label, cond)
  total = total + 1
  if not cond then fails = fails + 1; io.write("FAIL  " .. label .. "\n") end
end

-- RXP writes its macro (same shape as RXPGuides/Targeting.lua UpdateMacro)
local rxp = "/targetexact Defias Thug\n/targetexact Kobold Vermin\n/tm !7\n/targetlasttarget [dead]"
macros.RXPTargeting = ""
EditMacro("RXPTargeting", "RXPTargeting", nil, rxp)
local body = macros.RXPTargeting
check("reverts after every target", body ==
  "/cleartarget [dead]\n/targetexact Defias Thug\n/targetlasttarget [dead]\n/targetexact Kobold Vermin\n/targetlasttarget [dead]\n/tm !7")
check("RXP's marker kept", body:find("/tm !7", 1, true) ~= nil)
check("remembered RXP's version", T.lastBody == rxp)

-- extras go last (they win), duplicates move
SlashCmdList.RXPTWEAKS("add Kobold Vermin")
SlashCmdList.RXPTWEAKS("add Mother Fang")
body = macros.RXPTargeting
local last = body:match("/targetexact ([^\n]+)\n/targetlasttarget %[dead%]\n/tm")
check("extra wins", last == "Mother Fang")
local _, count = body:gsub("Kobold Vermin", "")
check("no duplicate", count == 1)

-- long lists are trimmed from the lowest priority, under 255
SlashCmdList.RXPTWEAKS("clear")
local many = {}
for i = 1, 9 do many[#many + 1] = "/targetexact Some Long Mob Name " .. i end
EditMacro("RXPTargeting", "RXPTargeting", nil, table.concat(many, "\n") .. "\n/tm !7\n/targetlasttarget [dead]")
body = macros.RXPTargeting
check("fits in 255", #body <= 255)
check("keeps the top priority", body:find("Name 9", 1, true) ~= nil and body:find("Name 1\n", 1, true) == nil)
check("marker survives trimming", body:find("/tm !7", 1, true) ~= nil)
check("reports what fit", T.kept < T.total and T.total == 9)

-- skip dead off: RXP's shape, plus extras
SlashCmdList.RXPTWEAKS("dead")
EditMacro("RXPTargeting", "RXPTargeting", nil, rxp)
check("skip dead off", macros.RXPTargeting == "/targetexact Defias Thug\n/targetexact Kobold Vermin\n/tm !7\n/targetlasttarget [dead]")
SlashCmdList.RXPTWEAKS("dead")

-- a step with no targets: RXP's comment stays, unless there are extras
EditMacro("RXPTargeting", "RXPTargeting", nil, "//RestedXP - current step has no configured targets")
check("comment kept", macros.RXPTargeting:sub(1, 2) == "//")
SlashCmdList.RXPTWEAKS("add Mother Fang")
check("extras on an empty step", macros.RXPTargeting:find("/targetexact Mother Fang", 1, true) ~= nil)
SlashCmdList.RXPTWEAKS("clear")

-- in combat: wait for it to end
combat = true
SlashCmdList.RXPTWEAKS("add Rare Wolf")
check("no edit in combat", not macros.RXPTargeting:find("Rare Wolf", 1, true))
combat = false
frame.fn(frame, "PLAYER_REGEN_ENABLED")
check("applied after combat", macros.RXPTargeting:find("Rare Wolf", 1, true) ~= nil)

-- off: hands back RXP's macro on the next step
SlashCmdList.RXPTWEAKS("off")
EditMacro("RXPTargeting", "RXPTargeting", nil, rxp)
check("off leaves RXP alone", macros.RXPTargeting == rxp)

-- no endless loop on our own edit
SlashCmdList.RXPTWEAKS("on")
edits = 0
EditMacro("RXPTargeting", "RXPTargeting", nil, rxp)
check("one rewrite per RXP edit", edits == 2)

io.write(("%d/%d checks passed\n"):format(total - fails, total))
os.exit(fails == 0 and 0 or 1)
