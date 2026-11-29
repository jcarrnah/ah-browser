-- luajit tests/sim_test.lua   (run from the addon folder)
-- Loads the whole addon against a fake WoW API and plays chat / group / trade scenarios.

-- ------------------------------------------------------------------ fake API
local scripts = {}          -- frame -> { event = fn }
local function stub(kind)
  local o = { _kind = kind, _shown = true, _text = "", _attr = {}, _scripts = {} }
  return setmetatable(o, { __index = function(t, k)
    if not k:match("^%u") then return nil end -- only methods (Capitalised) exist on real frames
    local fn = function(self, ...) return nil end
    if k == "SetScript" then fn = function(self, ev, f) self._scripts[ev] = f end
    elseif k == "HookScript" then fn = function(self, ev, f) self._scripts[ev] = self._scripts[ev] or f end
    elseif k == "GetScript" then fn = function(self, ev) return self._scripts[ev] end
    elseif k == "CreateFontString" or k == "CreateTexture" then fn = function() return stub(k) end
    elseif k == "GetCheckedTexture" then fn = function() return stub("tex") end
    elseif k == "SetText" then fn = function(self, s)
      self._text = s
      if self._scripts.OnTextChanged then self._scripts.OnTextChanged(self, false) end -- the client fires it too
    end
    elseif k == "Insert" then fn = function(self, s) self:SetText((self._text or "") .. s) end
    elseif k == "GetText" then fn = function(self) return self._text end
    elseif k == "SetShown" then fn = function(self, v) self._shown = v and true or false end
    elseif k == "Show" then fn = function(self) self._shown = true end
    elseif k == "Hide" then fn = function(self) self._shown = false end
    elseif k == "IsShown" then fn = function(self) return self._shown end
    elseif k == "IsEnabled" then fn = function() return true end
    elseif k == "SetAttribute" then fn = function(self, a, v) self._attr[a] = v end
    elseif k == "GetAttribute" then fn = function(self, a) return self._attr[a] end
    elseif k == "GetFont" then fn = function() return "Fonts\\FRIZQT__.TTF", 12, "" end
    elseif k == "GetStringWidth" or k == "GetWidth" then fn = function() return 100 end
    elseif k == "GetChecked" then fn = function(self) return self._checked end
    elseif k == "SetChecked" then fn = function(self, v) self._checked = v end
    elseif k == "HasFocus" then fn = function() return false end
    elseif k == "GetPoint" then fn = function() return "CENTER", nil, "CENTER", 0, 0 end
    elseif k == "GetCenter" then fn = function() return 0, 0 end
    elseif k == "GetEffectiveScale" then fn = function() return 1 end
    end
    rawset(t, k, fn)
    return fn
  end })
end

CreateFrame = function(kind, name) local f = stub(kind); if name then _G[name] = f end; return f end
UIParent, Minimap, GameTooltip = stub("f"), stub("f"), stub("f")
hooksecurefunc = function() end
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
date, time = os.date, os.time
local clock = 1000
GetTime = function() return clock end
issecretvalue = nil
ChatFontNormal = {}
RAID_CLASS_COLORS = setmetatable({}, { __index = function() return { r = 1, g = 1, b = 1, colorStr = "ffffffff" } end })
SOUNDKIT = { READY_CHECK = 1 }
PlaySound = function() end
FlashClientIcon = function() end
StaticPopupDialogs, SlashCmdList = {}, {}
StaticPopup_Show = function() end
YES, NO = "Yes", "No"
ERR_TRADE_COMPLETE = "Trade complete."
ERR_DECLINE_GROUP_S = "%s declines your group invitation."
ERR_ALREADY_IN_GROUP_S = "%s is already in a group."
InCombatLockdown = function() return false end
IsInInstance = function() return false end
UnitIsAFK = function() return false end
GetRealZoneText, GetZoneText, GetSubZoneText = function() return "Orgrimmar" end, function() return "Orgrimmar" end, function() return "Valley of Strength" end
GetChannelList = function() return 2, "Trade - City", false end
UnitFactionGroup = function() return "Horde" end

local world = {
  map = 1454,                       -- Orgrimmar
  known = { [11417] = true, [11418] = true }, -- Portal: Orgrimmar, Portal: Undercity
  party = {},                       -- list of { name, guid, class, x, y, inst }
  invites = {}, whispers = {}, channel = {}, kicks = {},
  classByGuid = {},
  tradeMoney = 0, npc = nil,
}
C_Map = { GetBestMapForUnit = function() return world.map end, GetMapInfo = function() return nil end }
IsPlayerSpell = function(id) return world.known[id] == true end
C_Spell = { GetSpellName = function(id) return ({ [11417] = "Portal: Orgrimmar", [11418] = "Portal: Undercity", [11420] = "Portal: Thunder Bluff" })[id] end,
  GetSpellTexture = function() return 1 end }
C_Item = { GetItemCount = function() return 20 end }
C_Timer = { NewTicker = function(_, fn) world.tick = fn end, After = function(_, fn) fn() end }
C_ChatInfo = { SendChatMessage = function(msg, kind, _, target)
  if kind == "WHISPER" then table.insert(world.whispers, { to = target, msg = msg })
  else table.insert(world.channel, { kind = kind, target = target, msg = msg }) end
end }
C_PartyInfo = {
  InviteUnit = function(name) table.insert(world.invites, name) end,
  -- protected on Forever: an addon calling it is blocked
  UninviteUnit = function() error("ADDON_ACTION_BLOCKED: UninviteUnit") end,
  ConvertToRaid = function() world.raid = true end,
}
UnitName = function(u)
  if u == "player" then return "Magey" end
  if u == "NPC" then return world.npc and world.npc.name end
  local i = tonumber((u or ""):match("party(%d)"))
  return i and world.party[i] and world.party[i].name
end
UnitGUID = function(u)
  if u == "player" then return "Player-me" end
  if u == "NPC" then return world.npc and world.npc.guid end
  local i = tonumber((u or ""):match("party(%d)"))
  return i and world.party[i] and world.party[i].guid
end
UnitClass = function(u)
  if u == "player" then return "Mage", "MAGE" end
  local i = tonumber((u or ""):match("party(%d)"))
  local p = i and world.party[i]
  return p and p.class, p and p.class
end
UnitPosition = function(u)
  if u == "player" then return 0, 0, 0, 1 end
  local i = tonumber((u or ""):match("party(%d)"))
  local p = i and world.party[i]
  if p then return p.x or 5, p.y or 5, 0, p.inst or 1 end
end
GetPlayerInfoByGUID = function(g) local c = world.classByGuid[g]; return c, c end
IsInGroup = function() return #world.party > 0 end
IsInRaid = function() return world.raid == true end
UnitIsGroupLeader = function() return true end
GetNumGroupMembers = function() return #world.party > 0 and #world.party + 1 or 0 end
GetNumSubgroupMembers = function() return #world.party end
GetTargetTradeMoney = function() return world.tradeMoney end
world.filters = {}
ChatFrame_AddMessageEventFilter = function(ev, fn) world.filters[ev] = fn end
world.stars = 0
SetRaidTarget = function(unit, i)
  if world.starProtected then
    -- the real client reports the block as UNKNOWN() during the call
    PP.frame._scripts.OnEvent(PP.frame, "ADDON_ACTION_BLOCKED", "PortalPro", "UNKNOWN()")
    return
  end
  if unit == "player" and i == 1 then world.stars = world.stars + 1; world.starred = true end
end
GetRaidTargetIndex = function(unit) return (unit == "player" and world.starred) and 1 or nil end
world.levels = {}  -- guid -> level, visible on a nameplate
C_NamePlate = { GetNamePlates = function()
  local t = {}
  for g in pairs(world.levels) do t[#t + 1] = { namePlateUnitToken = "nameplate:" .. g } end
  return t
end }
local baseGUID = UnitGUID
UnitGUID = function(u)
  local g = (u or ""):match("^nameplate:(.+)$")
  if g then return g end
  return baseGUID(u)
end
UnitLevel = function(u)
  local g = (u or ""):match("^nameplate:(.+)$")
  if g then return world.levels[g] end
  local i = tonumber((u or ""):match("party(%d)"))
  local p = i and world.party[i]
  return p and p.level or 60
end

-- ------------------------------------------------------------------ load
local ns = {}
local OUR_GLOBALS = { PortalProDB = true, PortalProChar = true, PortalPro = true,
  SLASH_PORTALPRO1 = true, SLASH_PORTALPRO2 = true }
local gameGlobals = {}
for k in pairs(_G) do gameGlobals[k] = true end
local taintedWrites = {}
addonEnv = setmetatable({}, {
  __index = _G,
  __newindex = function(_, k, v)
    if gameGlobals[k] or not OUR_GLOBALS[k] then taintedWrites[#taintedWrites + 1] = tostring(k) end
    rawset(_G, k, v)
  end,
})
for _, file in ipairs({ "Parse.lua", "Core.lua", "UI.lua" }) do
  -- every global the addon writes goes through here, so writes to game globals are caught:
  -- even re-assigning the same value taints it in the real client (see the ESC bug)
  local chunk = assert(loadfile(file))
  setfenv(chunk, addonEnv)
  chunk("PortalPro", ns)
end
local PP = ns.PP
local onEvent = PP.frame._scripts.OnEvent
local function fire(ev, ...) onEvent(PP.frame, ev, ...) end

local fails, total = 0, 0
local function check(label, cond)
  total = total + 1
  if not cond then fails = fails + 1; print("FAIL  " .. label) end
end
local function lastLog() return PP.log[1] or {} end

-- saved variables from an older version: the old fixed advert text
PortalProDB = { messages = { ad = "WTS portals to {cities}! I'm at {where}, whisper me your city." } }
fire("ADDON_LOADED", "PortalPro")
fire("PLAYER_LOGIN")
check("starts off", PP.enabled == false)
PP.SetEnabled(true)

local function trade(msg, author, guid)
  fire("CHAT_MSG_CHANNEL", msg, author, "", "2. Trade - City", author, "", 2, 2, "Trade", 0, 1, guid)
end
local function say(msg, author, guid) fire("CHAT_MSG_SAY", msg, author, "", "", author, "", 0, 0, "", 0, 1, guid) end
local function whisper(msg, author, guid) fire("CHAT_MSG_WHISPER", msg, author, "", "", author, "", 0, 0, "", 0, 1, guid) end

-- 1. the complaint: someone in UC wants Org, I'm in Org
trade("WTB port from UC to Org", "Bob-Smith", "G-bob")
check("UC->Org not invited", #world.invites == 0)
check("UC->Org logged as skip", lastLog().verdict == "skip" and lastLog().reason:find("Undercity") ~= nil)

-- 2. a portal I don't have
trade("wtb port to TB", "Tim-Bluff", "G-tim")
check("TB not invited", #world.invites == 0)
check("TB reason", (lastLog().reason or ""):find("don't have") ~= nil)

-- 3. a city I'm in
trade("wtb port org", "Olga-Grim", "G-olga")
check("Org (already here) not invited", #world.invites == 0)

-- 4. a good one
trade("wtb port uc", "Ann-Gale", "G-ann")
check("UC invited", world.invites[#world.invites] == "Ann-Gale")
check("ticket made", #PP.tickets == 1 and PP.tickets[1].dest == "UC")

-- 5. she joins
world.party[1] = { name = "Ann", guid = "G-ann", class = "WARRIOR" }
fire("GROUP_ROSTER_UPDATE")
check("joined", PP.tickets[1].state == "joined")
check("join whisper", world.whispers[#world.whispers].to == "Ann-Gale" and world.whispers[#world.whispers].msg:find("Undercity") ~= nil)

-- 6. portal cast -> portal up whisper
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 11418)
check("portal active", PP.active.UC ~= nil)
check("portal-up whisper", world.whispers[#world.whispers].msg:find("portal is up") ~= nil)

-- 7. she trades 2g
world.npc = { name = "Ann", guid = "G-ann" }
fire("TRADE_SHOW")
world.tradeMoney = 20000
fire("TRADE_MONEY_CHANGED")
fire("UI_INFO_MESSAGE", 0, "Trade complete.")
check("paid recorded", PP.tickets[1].paid == 20000)
check("stats copper", PP.db.stats.copper == 20000 and PP.db.stats.trips == 1)
check("thanks whisper", world.whispers[#world.whispers].msg:find("Thanks") ~= nil)

-- 8. she takes the portal: near, then far away -> kicked, then leaves
world.party[1].x, world.party[1].y = 3, 3
world.tick()
world.party[1].inst = 0
world.tick()
check("travelled", PP.tickets[1].travelled == true)
clock = clock + 10
local realTime = time
time = function() return realTime() + 10 end
world.tick()
time = realTime
check("flagged for removal after travel", PP.tickets[1].removeFlag == "took the portal")
table.remove(world.party, 1)
fire("GROUP_ROSTER_UPDATE")
check("ticket closed", #PP.tickets == 0)
check("history paid", PP.db.history[1] and PP.db.history[1].outcome == "paid")

-- 9. say request, then they reveal they are elsewhere
say("lf port to uc", "Carl-Stone", "G-carl")
check("say invited", world.invites[#world.invites] == "Carl-Stone")
world.party[1] = { name = "Carl", guid = "G-carl", class = "ROGUE" }
fire("GROUP_ROSTER_UPDATE")
whisper("oh wait im in tb", "Carl-Stone", "G-carl")
check("wrong city flagged", PP.tickets[1] and PP.tickets[1].removeOutcome == "wrongcity")
check("wrong city whisper", world.whispers[#world.whispers].msg:find("can't reach") ~= nil)
world.party = {}
fire("GROUP_ROSTER_UPDATE")
check("wrong city closed once removed", #PP.tickets == 0 and PP.db.history[1].outcome == "wrongcity")

-- 10. either city: uc or org, I'm in Org -> UC
trade("wtb port uc or org", "Dina-Moss", "G-dina")
check("choice picked UC", PP.tickets[1] and PP.tickets[1].dest == "UC")

-- 11. invite declined
fire("CHAT_MSG_SYSTEM", "Dina-Moss declines your group invitation.")
check("declined closed", #PP.tickets == 0)

-- 12. mages: 40+ skipped, under 40 served, unknown level checked on join
world.classByGuid["G-mage"] = "MAGE"
world.levels["G-mage"] = 52
trade("anyone wtb port to uc?", "Merl-Arc", "G-mage")
check("level 52 mage skipped", #PP.tickets == 0 and (lastLog().reason or ""):find("level 52 mage") ~= nil)
world.classByGuid["G-baby"] = "MAGE"
world.levels["G-baby"] = 24
trade("wtb port to uc", "Tiny-Arc", "G-baby")
check("level 24 mage invited", PP.tickets[1] and PP.tickets[1].author == "Tiny-Arc")
PP.Cancel(PP.tickets[1])
world.classByGuid["G-far"] = "MAGE"
trade("wtb port to uc", "Far-Arc", "G-far")
check("unknown-level mage invited", PP.tickets[1] and PP.tickets[1].author == "Far-Arc")
local wBefore = #world.whispers
world.party[1] = { name = "Far", guid = "G-far", class = "MAGE", level = 60 }
fire("GROUP_ROSTER_UPDATE")
check("60 mage flagged on join", PP.tickets[1] and PP.tickets[1].removeOutcome == "mage")
check("60 mage gets no join whisper", #world.whispers == wBefore)
-- the secure x button: macro removes them, PostClick closes the ticket
PP.UI.Toggle(true); PP.UI.Select(1)
local kick = PP.UI.rows[1].kick
check("x button runs /uninvite", kick._attr.type == "macro" and kick._attr.macrotext == "/uninvite Far-Arc")
kick._scripts.PostClick(kick, "LeftButton", false)
check("x click closes ticket", #PP.tickets == 0)
PP.UI.Toggle(false)
world.party = {}
fire("GROUP_ROSTER_UPDATE")

-- 12b. the screenshot: water, not a ride
trade("LF 60 mage water in UC, will tip", "Scoots-Mcgootz", "G-scoots")
check("mage water ignored", #PP.tickets == 0)

-- 13. no city named, more than one city on offer -> invite and ask on join
PP.db.citiesIncludeHere = true -- offers Org and UC
trade("wtb portal", "Eve-Hill", "G-eve")
PP.db.citiesIncludeHere = false
check("no-city invited", PP.tickets[1] and PP.tickets[1].dest == nil)
world.party[1] = { name = "Eve", guid = "G-eve", class = "PRIEST" }
fire("GROUP_ROSTER_UPDATE")
check("ask dest whisper", world.whispers[#world.whispers].msg:find("Where to") ~= nil)
whisper("undercity please", "Eve-Hill", "G-eve")
check("dest from reply", PP.tickets[1].dest == "UC")
check("join whisper after dest", world.whispers[#world.whispers].msg:find("Undercity") ~= nil)
-- asks for a city I can't do after having one: keep UC
whisper("actually tb?", "Eve-Hill", "G-eve")
check("keeps dest when asked for unknown", PP.tickets[1] and PP.tickets[1].dest == "UC")
PP.Cancel(PP.tickets[1]); world.party = {}; fire("GROUP_ROSTER_UPDATE")

-- 13b. no city named, only one city on offer (in Org, knows Org + UC) -> it's UC
trade("wtb portal", "Gil-Hill", "G-gil")
check("single city filled in", PP.tickets[1] and PP.tickets[1].dest == "UC")
world.party[1] = { name = "Gil", guid = "G-gil", class = "PRIEST" }
fire("GROUP_ROSTER_UPDATE")
check("single city: no 'where to'", world.whispers[#world.whispers].msg:find("Where to") == nil
  and world.whispers[#world.whispers].msg:find("Undercity") ~= nil)
PP.Cancel(PP.tickets[1]); world.party = {}; fire("GROUP_ROSTER_UPDATE")

-- 14. Trade 'ask first' mode
PP.db.tradeUnknown = "ask"
trade("wtb port uc", "Finn-Ash", "G-finn")
check("ask mode no invite yet", world.invites[#world.invites] ~= "Finn-Ash" and PP.tickets[1].state == "asking")
whisper("yes", "Finn-Ash", "G-finn")
check("ask mode invited on yes", world.invites[#world.invites] == "Finn-Ash")
PP.Cancel(PP.tickets[1])
PP.db.tradeUnknown = "invite"

-- 15. off = nothing
PP.SetEnabled(false)
trade("wtb port uc", "Gus-Oak", "G-gus")
check("off: no invite", world.invites[#world.invites] ~= "Gus-Oak")
PP.SetEnabled(true)

-- 16. AFK guard: 3 unpaid leavers turn it off
for i = 1, 3 do
  local n, g = "Leaver" .. i .. "-X", "G-l" .. i
  trade("wtb port uc", n, g)
  world.party[1] = { name = "Leaver" .. i, guid = g, class = "MAGE" == "x" and "MAGE" or "HUNTER" }
  fire("GROUP_ROSTER_UPDATE")
  world.party = {}
  fire("GROUP_ROSTER_UPDATE")
end
check("afk guard turned off", PP.enabled == false)
PP.SetEnabled(true)

-- 17. dry run
PP.db.dryRun = true
local before = #world.invites
trade("wtb port uc", "Hal-Dry", "G-hal")
check("dry run no invite", #world.invites == before and lastLog().verdict == "dry")
PP.Cancel(PP.tickets[1])
PP.db.dryRun = false

-- 18. advert goes to Trade
PP.Advertise()
local ad = world.channel[#world.channel]
check("advert posted", ad.kind == "CHANNEL" and ad.msg:find("Undercity") ~= nil)
check("advert leaves out my city", not ad.msg:find("portals to Orgrimmar"))
PP.db.citiesIncludeHere = true
PP.Advertise()
check("advert includes my city when on", world.channel[#world.channel].msg:find("Orgrimmar or Undercity") ~= nil)
check("advert, several cities", world.channel[#world.channel].msg:find("portals to") ~= nil
  and world.channel[#world.channel].msg:find('whisper "inv" and your city') ~= nil)
PP.db.citiesIncludeHere = false
check("advert, one city", ad.msg == 'WTS portal to Undercity, tips welcome! I\'m at Orgrimmar (Valley of Strength), whisper "inv" for an invite.')
PP.db.keywordRequired = false
PP.Advertise()
check("advert, no keyword", world.channel[#world.channel].msg:find("whisper me for an invite") ~= nil)
PP.db.keywordRequired = true
PP.db.price = 15000
PP.Advertise()
check("advert, priced", world.channel[#world.channel].msg:find("Undercity, 1g 50s!") ~= nil)
PP.db.citiesIncludeHere = true
PP.Advertise()
check("advert, priced each", world.channel[#world.channel].msg:find("1g 50s each") ~= nil)
PP.db.citiesIncludeHere = false
PP.db.price = 0
-- an advert saved with the old fixed text upgrades to the smart one
check("old advert migrates", PP.db.messages.ad == PP.DEFAULT_MESSAGES.ad)

-- 18a. invite keyword for whispers
local inv0, w0 = #world.invites, #world.whispers
whisper("port to uc pls", "Abe-Key", "G-abe")
check("whisper without keyword: no invite", #world.invites == inv0 and #PP.tickets == 0)
check("whisper without keyword: told the keyword", #world.whispers == w0 + 1
  and world.whispers[#world.whispers].msg:find('"inv"') ~= nil)
whisper("hey how are you", "Bo-Chat", "G-bo")
check("chat whisper: no reply", #world.whispers == w0 + 1)
whisper("inv", "Cy-Key", "G-cy")
check("keyword alone invites", world.invites[#world.invites] == "Cy-Key" and PP.tickets[1].dest == "UC")
PP.Cancel(PP.tickets[1])
whisper("INV uc pls", "Di-Key", "G-di")
check("keyword with a city", world.invites[#world.invites] == "Di-Key")
PP.Cancel(PP.tickets[1])
whisper("invite me", "Ed-Key", "G-ed")
check("'invite' is not the keyword 'inv'", world.invites[#world.invites] ~= "Ed-Key")
PP.db.keywordRequired = false
whisper("port to uc pls", "Fy-Key", "G-fy")
check("keyword off: plain whisper invites", world.invites[#world.invites] == "Fy-Key")
PP.Cancel(PP.tickets[1])
PP.db.keywordRequired = true

-- 18c. one at a time: line up
PP.db.oneAtATime = "line"
trade("wtb port uc", "Al-One", "G-al1")
check("first one invited", world.invites[#world.invites] == "Al-One")
trade("wtb port uc", "Bea-Two", "G-bea")
local bea = PP.FindTicket("Bea-Two")
check("second waits in line", bea and bea.state == "waiting" and world.invites[#world.invites] == "Al-One")
check("told their place", world.whispers[#world.whispers].to == "Bea-Two"
  and world.whispers[#world.whispers].msg:find("#1 in line") ~= nil)
check("logged as in line", lastLog().verdict == "wait")
trade("wtb port uc", "Cal-Three", "G-cal")
check("third is #2", PP.LinePos(PP.FindTicket("Cal-Three")) == 2)
world.party[1] = { name = "Al", guid = "G-al1", class = "WARRIOR" }
fire("GROUP_ROSTER_UPDATE")
world.tick()
check("still busy while Al is in group", bea.state == "waiting")
PP.FindTicket("Al-One").travelled = true
world.tick()
check("Bea invited once Al is through", bea.state == "invited" and world.invites[#world.invites] == "Bea-Two")
check("Cal still waiting", PP.FindTicket("Cal-Three").state == "waiting" and PP.LinePos(PP.FindTicket("Cal-Three")) == 1)
-- skip mode ignores new requests while busy, without a cooldown
PP.db.oneAtATime = "skip"
local nInv = #world.invites
trade("wtb port uc", "Dot-Four", "G-dot")
check("skip mode: ignored while busy", #world.invites == nInv and not PP.FindTicket("Dot-Four")
  and lastLog().reason:find("one at a time") ~= nil)
check("skip mode: no cooldown", PP.cooldown[PP.Key("Dot-Four")] == nil)
PP.db.oneAtATime = "off"
for i = #PP.tickets, 1, -1 do PP.Close(PP.tickets[i], "cancelled") end
world.party = {}; fire("GROUP_ROSTER_UPDATE")

-- 18b. price: locked until paid, underpaid, paid in full
PP.db.price = 20000 -- 2g
trade("wtb port uc", "Jo-Pay", "G-jo")
world.party[1] = { name = "Jo", guid = "G-jo", class = "PALADIN" }
fire("GROUP_ROSTER_UPDATE")
check("price in join whisper", world.whispers[#world.whispers].msg:find("is 2g") ~= nil)
check("locked before paying", PP.Locked(PP.tickets[1]))
PP.UI.Toggle(true); PP.UI.Select(1)
check("portal button disabled while owing", PP.UI.rows[1].portal._attr.macrotext == nil)
world.npc = { name = "Jo", guid = "G-jo" }
fire("TRADE_SHOW"); world.tradeMoney = 5000; fire("TRADE_MONEY_CHANGED"); fire("UI_INFO_MESSAGE", 0, "Trade complete.")
check("underpaid whisper", world.whispers[#world.whispers].msg:find("1g 50s to go") ~= nil)
check("still locked", PP.Locked(PP.tickets[1]))
fire("TRADE_SHOW"); world.tradeMoney = 15000; fire("TRADE_MONEY_CHANGED"); fire("UI_INFO_MESSAGE", 0, "Trade complete.")
check("paid-in-full whisper", world.whispers[#world.whispers].msg:find("Payment received") ~= nil)
check("unlocked", not PP.Locked(PP.tickets[1]))
PP.Refresh()
check("portal button armed after paying", (PP.UI.rows[1].portal._attr.macrotext or ""):find("Portal: Undercity") ~= nil)
PP.UI.Toggle(false)
PP.Cancel(PP.tickets[1]); world.party = {}; fire("GROUP_ROSTER_UPDATE")

-- 18c. price: never pays -> reminder, then removed
trade("wtb port uc", "Ned-Cheap", "G-ned")
world.party[1] = { name = "Ned", guid = "G-ned", class = "ROGUE" }
fire("GROUP_ROSTER_UPDATE")
local realTime2 = time
time = function() return realTime2() + 95 end
world.tick()
check("pay reminder", world.whispers[#world.whispers].msg:find("Still waiting") ~= nil)
time = function() return realTime2() + 185 end
world.tick()
time = realTime2
check("flagged for not paying", PP.tickets[1] and PP.tickets[1].removeOutcome == "nopay" and world.whispers[#world.whispers].msg:find("No payment") ~= nil)
world.party = {}; fire("GROUP_ROSTER_UPDATE")
check("no-pay closed once removed", #PP.tickets == 0 and PP.db.history[1].outcome == "nopay")

-- 18d. price: takes the portal without paying -> banned
trade("wtb port uc", "Sly-Fox", "G-sly")
world.party[1] = { name = "Sly", guid = "G-sly", class = "ROGUE", x = 3, y = 3 }
fire("GROUP_ROSTER_UPDATE")
world.tick()
world.party[1].inst = 0
world.tick()
check("skipper banned", PP.IsBanned("Sly-Fox"))
world.party = {}; fire("GROUP_ROSTER_UPDATE")
trade("wtb port uc", "Sly-Fox", "G-sly2")
PP.db.price = 0

-- 19. the window: open, every tab, with tickets in the queue
trade("wtb port uc", "Ivy-Vine", "G-ivy")
world.party[1] = { name = "Ivy", guid = "G-ivy", class = "DRUID" }
fire("GROUP_ROSTER_UPDATE")
PP.UI.Toggle(true)
for i = 1, 5 do PP.UI.Select(i) end
for i = 1, 7 do PP.UI.SelectPage(i) end
check("setup pages build and refresh", PP.db.setupPage == 7)
-- messages page: pick a message, edit, preview, save, don't send
PP.UI.SelectPage(6)
PP.UI.SelectMessage("portalUp")
local mbox = PP.UI.msgBox.edit
check("editor loads the message", mbox:GetText() == PP.db.messages.portalUp)
check("preview fills placeholders", (PP.UI.msgPreview._text or ""):find("Undercity portal is up") ~= nil)
mbox:SetText("Your {city}\nportal is up")
check("newlines become spaces", mbox:GetText() == "Your {city} portal is up")
mbox._scripts.OnEnterPressed(mbox)
check("enter saves", PP.db.messages.portalUp == "Your {city} portal is up")
PP.UI.SelectMessage("noTip")
check("switching message loads it", mbox:GetText() == PP.db.messages.noTip)
PP.db.messages.portalUp = PP.DEFAULT_MESSAGES.portalUp
check("message reset is its own popup", StaticPopupDialogs.PORTALPRO_RESET == nil)
-- advert page
PP.UI.SelectPage(5)
check("advert preview", (PP.UI.adPreview._text or ""):find("WTS portal to Undercity") ~= nil)
check("advert marked smart", (PP.UI.adState._text or ""):find("Smart advert") ~= nil)
PP.UI.adBox.edit:SetText("WTS ports {pricing}")
PP.UI.adBox.edit:Insert("{ask}")
PP.UI.adBox.edit._scripts.OnEnterPressed(PP.UI.adBox.edit)
check("advert saved custom", PP.db.messages.ad == "WTS ports {pricing}{ask}"
  and (PP.UI.adState._text or ""):find("Custom advert") ~= nil)
PP.db.messages.ad = PP.DEFAULT_MESSAGES.ad
PP.UI.Select(1)
local row = PP.UI.rows[1]
check("row shows ticket", row.ticket ~= nil and row._shown)
check("portal button macro", (row.portal._attr.macrotext or ""):find("/cast Portal: Undercity") ~= nil)
check("trade button macro", (row.trade._attr.macrotext or ""):find("@party1") ~= nil)
check("quick cast buttons", PP.UI.quick[1]._shown and PP.UI.quick[2]._shown and not PP.UI.quick[3]._shown)
world.tick()
PP.UI.SaveFilters()
SlashCmdList.PORTALPRO("test wtb port from uc to org")
SlashCmdList.PORTALPRO("help")
SlashCmdList.PORTALPRO("channels")
-- blocked words apply to live chat and to /pp test
PP.db.block = { "sleeping", "bag" }
local printed = {}
local realPrint = print
print = function(...) table.insert(printed, table.concat({ ... }, " ")) end
SlashCmdList.PORTALPRO("test wtb port sleeping bag")
print = realPrint
check("/pp test honours blocked words", (printed[#printed] or ""):find("blocked word") ~= nil)
local n = #PP.tickets
trade("wtb port sleeping bag uc", "Zed-Bag", "G-zed")
check("live chat honours blocked words", #PP.tickets == n)
PP.db.block = {}

-- 19b. star goes on automatically when a customer joins, unless the game blocks it
world.starred = false
world.party = {}; fire("GROUP_ROSTER_UPDATE")
for _, t in ipairs(PP.tickets) do PP.Close(t, "cancelled") end
local s0 = world.stars
trade("wtb port uc", "Mo-Star", "G-mo")
world.party[1] = { name = "Mo", guid = "G-mo", class = "HUNTER" }
fire("GROUP_ROSTER_UPDATE")
check("star set on join", world.stars == s0 + 1)
-- now the client protects it, and names it UNKNOWN()
world.starred = false
world.starProtected = true
world.party = {}; fire("GROUP_ROSTER_UPDATE")
PP.leavesUnpaid = 0
if not PP.enabled then PP.SetEnabled(true) end
trade("wtb port uc", "Pat-Star", "G-pat")
world.party[1] = { name = "Pat", guid = "G-pat", class = "HUNTER" }
fire("GROUP_ROSTER_UPDATE")
check("block remembered even as UNKNOWN()", PP.db.starBlocked == true)
world.starProtected = false
world.starred = false
world.party = {}; fire("GROUP_ROSTER_UPDATE")
trade("wtb port uc", "Ned-Star", "G-nedstar")
world.party[1] = { name = "Ned", guid = "G-nedstar", class = "HUNTER" }
fire("GROUP_ROSTER_UPDATE")
check("no more automatic star once blocked", world.stars == s0 + 1)
PP.db.starBlocked = nil
world.party = {}; fire("GROUP_ROSTER_UPDATE")
PP.leavesUnpaid = 0
if not PP.enabled then PP.SetEnabled(true) end

-- 20. money parsing
check("parse 40s", PP.ParseMoney("40s") == 4000)
check("parse 1g 20s", PP.ParseMoney("1g 20s") == 12000)
check("parse 1.5g", PP.ParseMoney("1.5g") == 15000)
check("parse 40 = silver", PP.ParseMoney("40") == 4000)
check("parse junk", PP.ParseMoney("lots") == nil and PP.ParseMoney("4x") == nil)

-- 21. haggling: price 1g, they only want to pay 40s
for _, t in ipairs(PP.tickets) do PP.Close(t, "cancelled") end
PP.tickets = {}
world.party = {}; fire("GROUP_ROSTER_UPDATE")
PP.db.price = 10000
trade("wtb port uc", "Kim-Low", "G-kim")
world.party[1] = { name = "Kim", guid = "G-kim", class = "HUNTER" }
fire("GROUP_ROSTER_UPDATE")
local kim = PP.tickets[1]
world.npc = { name = "Kim", guid = "G-kim" }
fire("TRADE_SHOW"); world.tradeMoney = 4000; fire("TRADE_MONEY_CHANGED"); fire("UI_INFO_MESSAGE", 0, "Trade complete.")
check("40s of 1g: still locked", PP.Locked(kim) and PP.Owed(kim) == 6000)
-- the "..." menu: find and click "Accept what they paid"
PP.UI.Toggle(true); PP.UI.Select(1)
local m = PP.UI.TicketMenu(PP.UI.rows[1].tell, kim)
local accept
for _, b in ipairs(m.items) do if b._shown and (b.label._text or ""):find("Accept what they paid") then accept = b end end
check("menu has accept-what-they-paid", accept ~= nil and accept.fn ~= nil)
accept._scripts.OnClick(accept)
check("accepted 40s: unlocked", not PP.Locked(kim) and PP.Price(kim) == 4000)
check("accepted 40s: paid-in-full whisper", world.whispers[#world.whispers].msg:find("Payment received") ~= nil)
PP.Refresh()
check("portal armed after deal", (PP.UI.rows[1].portal._attr.macrotext or ""):find("Portal: Undercity") ~= nil)
-- they go through: automatic thank-you
kim_party = world.party[1]; kim_party.x, kim_party.y = 3, 3
world.tick(); kim_party.inst = 0; world.tick()
check("thanked after paid trip", world.whispers[#world.whispers].msg:find("Thanks") ~= nil and kim.thanked)
check("no ban for a deal", not PP.IsBanned("Kim-Low"))
world.party = {}; fire("GROUP_ROSTER_UPDATE")

-- 22. custom price before paying, and free
trade("wtb port uc", "Lou-Cheap", "G-lou")
world.party[1] = { name = "Lou", guid = "G-lou", class = "HUNTER" }
fire("GROUP_ROSTER_UPDATE")
local lou = PP.tickets[1]
PP.SetPrice(lou, PP.ParseMoney("50s"))
check("deal whisper says 50s", world.whispers[#world.whispers].msg:find("Deal, 50s") ~= nil)
check("owes 50s", PP.Owed(lou) == 5000)
PP.SetPrice(lou, 0)
check("free: unlocked", not PP.Locked(lou))
PP.ClearPrice(lou)
check("back to normal", PP.Owed(lou) == 10000)
local t1 = PP.UI.TicketMenu(PP.UI.rows[1].tell, lou)
check("menu builds", t1 ~= nil)
PP.db.price = 0

-- 23. lowball offer waits for approval
for _, t in ipairs(PP.tickets) do PP.Close(t, "cancelled") end
world.party = {}; fire("GROUP_ROSTER_UPDATE")
PP.leavesUnpaid = 0
if not PP.enabled then PP.SetEnabled(true) end
PP.db.price = 10000
local inv0 = #world.invites
trade("wtb port to uc 30s", "Oli-Low", "G-oli")
local oli = PP.tickets[1]
check("lowball not invited", #world.invites == inv0 and oli and oli.state == "offer" and oli.offer == 3000)
check("lowball logged as offer", lastLog().verdict == "offer")
PP.UI.Toggle(true); PP.UI.Select(1)
check("approve button shown", PP.UI.rows[1].approve._shown)
PP.UI.rows[1].approve._scripts.OnClick(PP.UI.rows[1].approve)
check("approved: invited at 30s", world.invites[#world.invites] == "Oli-Low" and PP.Price(oli) == 3000 and oli.state == "invited")
PP.Close(oli, "cancelled")
-- decline with the real price
trade("wtb port to uc 20s", "Pip-Low", "G-pip")
PP.DeclineOffer(PP.tickets[1], true)
check("declined with whisper", #PP.tickets == 0 and world.whispers[#world.whispers].msg:find("portals are 1g") ~= nil)
-- raises the offer to the price: invited straight away
trade("wtb port to uc 50s", "Ray-Up", "G-ray")
whisper("ok fine 1g", "Ray-Up", "G-ray")
check("raised offer invited", world.invites[#world.invites] == "Ray-Up")
PP.Close(PP.tickets[1], "cancelled")
-- an offer at the price is a normal invite
trade("wtb port to uc 1g", "Sal-Fair", "G-sal")
check("offer at price invited", world.invites[#world.invites] == "Sal-Fair")
PP.Close(PP.tickets[1], "cancelled")
PP.db.price = 0

-- 24. whisper conversations
whisper("hey are you selling ports?", "Tia-Chat", "G-tia")
local convo = PP.convos[PP.Key("Tia-Chat")]
check("whisper recorded", convo and #convo.lines == 1 and convo.unread == 1)
fire("CHAT_MSG_WHISPER_INFORM", "yes, where to?", "Tia-Chat")
check("my reply recorded", #convo.lines == 2 and convo.lines[2].mine)
check("unread count", PP.Unread() >= 1)
PP.UI.Select(2)
check("opening clears unread", convo.unread == 0 or PP.UI.convoKey ~= convo.key)
PP.UI.convoKey = convo.key; PP.UI.RefreshWhispers()
check("selected convo read", convo.unread == 0)
-- my own whisper to a customer must not be read as their follow-up
trade("wtb port uc", "Uma-Cust", "G-uma")
local uma = PP.tickets[1]
fire("CHAT_MSG_WHISPER_INFORM", "im in tb lol", "Uma-Cust")
check("own whisper isn't a follow-up", PP.tickets[1] == uma and not uma.removeFlag)
-- hide auto whispers
PP.Whisper(uma, "thanks")
local f = world.filters["CHAT_MSG_WHISPER_INFORM"]
PP.db.hideAutoWhispers = true
check("auto whisper hidden", f and f(nil, "CHAT_MSG_WHISPER_INFORM", world.whispers[#world.whispers].msg) == true)
check("manual whisper shown", f and not f(nil, "CHAT_MSG_WHISPER_INFORM", "a message I typed myself"))
PP.db.hideAutoWhispers = false
-- quick reply from the whispers tab
PP.UI.convoKey = convo.key; PP.UI.RefreshWhispers()
local wb = #world.whispers
PP.UI.quickReplies[1]._scripts.OnClick(PP.UI.quickReplies[1])
check("quick thank you sent", #world.whispers == wb + 1 and world.whispers[#world.whispers].to == "Tia-Chat")
PP.Reply("Tia-Chat", "typed reply")
check("typed reply sent", world.whispers[#world.whispers].msg == "typed reply")

check("no game globals written (taint): " .. table.concat(taintedWrites, ", "), #taintedWrites == 0)

print(("%d/%d checks passed"):format(total - fails, total))
os.exit(fails == 0 and 0 or 1)
