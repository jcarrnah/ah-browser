-- RXP Tweaks: every time RestedXP rewrites its "RXPTargeting" macro, rewrite it again:
--   * after each /targetexact, "/targetlasttarget [dead]" so a corpse never replaces a live target
--   * your own extra targets on top (they win when they're around)
-- RXP's other lines (like its "/tm" raid marker) are kept as RXP wrote them.
-- Nothing in RXP is changed, so RXP updates don't undo this.
local ADDON, ns = ...
local T = {}
ns.T = T
_G.RXPTweaks = T

local MACRO = "RXPTargeting"
local MAX = 255
local REVERT = "/targetlasttarget [dead]"
local DEFAULTS = { enabled = true, skipDead = true, extras = {} }

local function say(...) print("|cff8fd3ffRXP Tweaks|r:", ...) end

-- RXP's macro -> target names (lowest priority first: later lines win) and its other lines
function T.Parse(body)
  local targets, tail, comment = {}, {}, nil
  for line in (body or ""):gmatch("[^\n]+") do
    local name = line:match("^/targetexact%s+(.-)%s*$")
    if name and name ~= "" then
      targets[#targets + 1] = name
    elseif line == REVERT then
      -- RXP's single revert at the end; we put one after every target instead
    elseif line:match("^//") then
      comment = line
    else
      tail[#tail + 1] = line
    end
  end
  return targets, tail, comment
end

-- the new macro body, cut down to 255 characters by dropping the lowest-priority targets
function T.Build(body, db)
  local targets, tail, comment = T.Parse(body)
  local seen, list = {}, {}
  local function add(n)
    local k = n:lower()
    if not seen[k] then seen[k] = true; list[#list + 1] = n end
  end
  -- extras go last so they win; a name already in RXP's list moves up to the extras' place
  local extra = {}
  for _, n in ipairs(db.extras or {}) do extra[n:lower()] = true end
  for _, n in ipairs(targets) do if not extra[n:lower()] then add(n) end end
  for _, n in ipairs(db.extras or {}) do add(n) end
  if #list == 0 then return comment or body end

  local function render(from)
    local out = {}
    if db.skipDead then out[1] = "/cleartarget [dead]" end
    for i = from, #list do
      out[#out + 1] = "/targetexact " .. list[i]
      if db.skipDead then out[#out + 1] = REVERT end
    end
    for _, l in ipairs(tail) do out[#out + 1] = l end
    if not db.skipDead then out[#out + 1] = REVERT end
    return table.concat(out, "\n")
  end
  for from = 1, #list do
    local text = render(from)
    if #text <= MAX then return text, #list - from + 1, #list end
  end
  return render(#list):sub(1, MAX), 1, #list
end

local busy, pending
T.lastBody = nil -- the macro exactly as RXP last wrote it

function T.Apply()
  local db = RXPTweaksDB
  if not db or not db.enabled or not T.lastBody then return end
  if InCombatLockdown and InCombatLockdown() then pending = true return end
  if not GetMacroInfo(MACRO) then return end
  local text, kept, total = T.Build(T.lastBody, db)
  T.kept, T.total = kept, total
  if text == GetMacroBody(MACRO) then return end
  busy = true
  EditMacro(MACRO, MACRO, nil, text)
  busy = false
end

-- RXP calls EditMacro(name, name, nil, body); ours runs right after it
hooksecurefunc("EditMacro", function(which, name, icon, body)
  if busy then return end
  if which ~= MACRO and name ~= MACRO then return end
  if type(body) ~= "string" then return end
  T.lastBody = body
  T.Apply()
end)

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_REGEN_ENABLED")
f:SetScript("OnEvent", function(_, event, arg)
  if event == "ADDON_LOADED" and arg == ADDON then
    RXPTweaksDB = RXPTweaksDB or {}
    for k, v in pairs(DEFAULTS) do
      if RXPTweaksDB[k] == nil then RXPTweaksDB[k] = type(v) == "table" and {} or v end
    end
  elseif event == "PLAYER_REGEN_ENABLED" and pending then
    pending = false
    T.Apply()
  end
end)

-- if RXP's body is unknown (e.g. right after login), rebuild from the macro as it stands
local function refresh()
  if not T.lastBody and GetMacroInfo(MACRO) then T.lastBody = GetMacroBody(MACRO) end
  T.Apply()
end

local function findExtra(name)
  for i, n in ipairs(RXPTweaksDB.extras) do if n:lower() == name:lower() then return i end end
end

SLASH_RXPTWEAKS1 = "/rxpt"
SlashCmdList.RXPTWEAKS = function(msg)
  local db = RXPTweaksDB
  local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = cmd:lower()
  if cmd == "on" or cmd == "off" then
    db.enabled = (cmd == "on")
    say(db.enabled and "on." or "off. RXP's next step change puts its own macro back.")
    if db.enabled then refresh() end
  elseif cmd == "dead" then
    db.skipDead = not db.skipDead
    say("skip dead mobs: " .. (db.skipDead and "on" or "off"))
    refresh()
  elseif cmd == "add" and rest ~= "" then
    if not findExtra(rest) then table.insert(db.extras, rest) end
    say("always target: " .. table.concat(db.extras, ", "))
    refresh()
  elseif (cmd == "remove" or cmd == "del") and rest ~= "" then
    local i = findExtra(rest)
    if i then table.remove(db.extras, i); say("removed " .. rest) else say(rest .. " isn't on the list") end
    refresh()
  elseif cmd == "clear" then
    wipe(db.extras)
    say("extra targets cleared")
    refresh()
  elseif cmd == "show" then
    if not GetMacroInfo(MACRO) then say("there's no " .. MACRO .. " macro yet (RXP makes it on a step with targets)") return end
    say(MACRO .. (T.total and T.kept < T.total and (" (room for " .. T.kept .. " of " .. T.total .. " targets)") or "") .. ":")
    for line in (GetMacroBody(MACRO) or ""):gmatch("[^\n]+") do print("   " .. line) end
  else
    say((db.enabled and "|cff5fd38aon|r" or "|cffff6b6boff|r") .. ", skip dead " .. (db.skipDead and "on" or "off") ..
      ", extra targets: " .. (#db.extras > 0 and table.concat(db.extras, ", ") or "none"))
    print("   /rxpt on | off            turn the tweaks on or off")
    print("   /rxpt dead                toggle skipping dead mobs")
    print("   /rxpt add <name>          always target this too (wins when it's around)")
    print("   /rxpt remove <name>       take it off   |   /rxpt clear   empty the list")
    print("   /rxpt show                print the macro as it is now")
  end
end
