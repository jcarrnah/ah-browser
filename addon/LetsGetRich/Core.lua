-- LetsGetRich: shared AH prices across accounts (Share.lua), item details for the AH Browser site (Items.lua)
-- and graphics presets per character (Graphics.lua, GraphicsUI.lua). This file: saved data, events, /lgr.
local ADDON, ns = ...

ns.PREFIX = "|cff33ccffLetsGetRich|r: "
function ns.Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage(ns.PREFIX .. tostring(msg))
end

-- tiny event bus: ns.On("PLAYER_LOGIN", fn). "LOADED" fires on our own ADDON_LOADED, after the saved data is set up.
local handlers = {}
local frame = CreateFrame("Frame")
ns.frame = frame
function ns.On(event, fn)
  if not handlers[event] then
    handlers[event] = {}
    if event ~= "LOADED" then frame:RegisterEvent(event) end
  end
  table.insert(handlers[event], fn)
end
local function Fire(event, ...)
  for _, fn in ipairs(handlers[event] or {}) do
    local ok, err = pcall(fn, ...)
    if not ok then ns.Print("error in " .. event .. ": " .. tostring(err)) end
  end
end
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(_, event, ...)
  if event == "ADDON_LOADED" then
    if ... ~= ADDON then return Fire(event, ...) end
    LetsGetRichDB = type(LetsGetRichDB) == "table" and LetsGetRichDB or {}
    LetsGetRichCharDB = type(LetsGetRichCharDB) == "table" and LetsGetRichCharDB or {}
    ns.db, ns.char = LetsGetRichDB, LetsGetRichCharDB
    ns.db.version = 2
    Fire("LOADED")
  else
    Fire(event, ...)
  end
end)

function ns.After(sec, fn)
  if C_Timer and C_Timer.After then C_Timer.After(sec, fn) else fn() end
end

SLASH_LETSGETRICH1 = "/lgr"
SlashCmdList.LETSGETRICH = function(msg)
  msg = (msg or ""):lower():match("^%s*(.-)%s*$")
  if msg == "items" then
    ns.Items.Status()
  elseif msg == "items off" or msg == "items on" then
    ns.db.itemsOff = msg == "items off" or nil
    ns.Print(ns.db.itemsOff and "Item lookups off (on this account)." or "Item lookups on: they start at the next login.")
  elseif msg == "share" or msg == "" then
    ns.Share.Status()
  else
    ns.Print("/lgr - what the last /reload took from your other account   /lgr items [on|off] - item details for the site   /gfx - graphics")
  end
end

function LetsGetRich_OnAddonCompartmentClick()
  ns.GraphicsUI.Toggle()
end
