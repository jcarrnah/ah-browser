-- PortalPro core: settings, chat decisions, tickets, trades, stats.
local ADDON, ns = ...
local P = ns.Parse
local PP = {}
ns.PP = PP
_G.PortalPro = PP

PP.VERSION = "1.0.0"
PP.RUNE = 17032 -- Rune of Portals

-- ------------------------------------------------------------------ defaults
PP.DEFAULT_MESSAGES = {
  join = "Hi {name}! Portal to {city} coming up. I'm at {where}, look for the star.",
  askDest = "Hi {name}! Where to? I can do {cities}.",
  askWhere = "Hi {name}! I'm in {where}, are you here too? Reply yes and I'll invite you.",
  cantDo = "Sorry {name}, I can only portal to {cities}.",
  wrongCity = "Sorry {name}, I'm in {where} so I can't reach you. Safe travels!",
  portalUp = "{city} portal is up, click it!",
  thanks = "Thanks for the tip, safe travels!",
  noTip = "Safe travels!",
  ad = "WTS {portals}, {pricing}! I'm at {where}, {ask}.",
  joinPaid = "Hi {name}! Portal to {city} is {price}. Open a trade with me and I'll cast it right away. I'm at {where}.",
  payReminder = "Still waiting on {owed} for the {city} portal. Open a trade with me when you're ready.",
  noPay = "No payment, so I'm removing you from the group. Whisper me if you still want a portal.",
  underpaid = "Got {paid}, thanks! The {city} portal is {price}, so {owed} to go.",
  paidFull = "Payment received, opening your {city} portal now!",
  deal = "Deal, {price} for the {city} portal. Open a trade with me when you're ready.",
  declineOffer = "Sorry {name}, portals are {price}. Whisper me if that works for you!",
  needKeyword = "Hi {name}! Whisper me \"{keyword}\" for an invite.",
  waitTurn = "Hi {name}! I'm porting someone right now, you're #{line} in line. I'll invite you as soon as they're through.",
}

local DEFAULTS = {
  -- what to listen to
  scanSay = true, scanYell = true, scanWhisper = true, scanGeneral = true, scanTrade = true, scanOther = true,
  -- who to invite
  onlyMyCity = true,        -- skip riders who say they are in another city
  tradeUnknown = "invite",  -- Trade call that doesn't say where the rider is: invite | ask | skip
  noDestination = "invite", -- no city named: invite (and ask on join) | skip
  bareCityWhisper = true,   -- a whisper of just "org pls" counts
  bareCitySay = false,      -- a /say of just "uc?" counts
  keyword = "inv",          -- whisper this to get an invite
  keywordRequired = true,   -- whispers without the keyword don't get invited
  ignoreMages = true, mageMinLevel = 40,
  cooldown = 120,
  autoCancelWrongCity = true,
  -- group
  convertToRaid = true, maxTickets = 8, inviteTimeout = 90,
  oneAtATime = "off",       -- one customer at a time: off | line (wait their turn) | skip (ignore while busy)
  waitTimeout = 600,        -- drop someone who has waited in line this long (s)
  -- after the invite
  whisperJoin = true, whisperPortalUp = true, whisperThanks = true,
  -- price: 0 = tips only
  citiesIncludeHere = false,
  thankEmote = true,
  lowball = "ask",          -- offer below the price: ask (approve in the queue) | skip | accept
  hideAutoWhispers = false, -- keep PortalPro's automatic whispers out of the chat window
  price = 0, payFirst = true, payTimeout = 180, banSkippers = true,
  markStar = true, kickAfterTravel = true,
  -- safety
  afkGuard = true, afkLeaves = 3, pauseWhenAFK = true, pauseInInstance = true, dryRun = false, startOn = false,
  -- feedback
  sound = true, flash = true, openOnJoin = true, minRunes = 5,
  messages = {},
  triggers = {}, block = {}, aliases = {}, banned = {},
  stats = { copper = 0, trips = 0, casts = 0, days = {}, cities = {}, tippers = {} },
  history = {},
  minimap = { angle = 200, hide = false },
  pos = nil, scale = 1, tab = 1,
}

local function copyDefaults(dst, src)
  for k, v in pairs(src) do
    if type(v) == "table" then
      if type(dst[k]) ~= "table" then dst[k] = {} end
      copyDefaults(dst[k], v)
    elseif dst[k] == nil then
      dst[k] = v
    end
  end
end

-- ------------------------------------------------------------------ helpers
local issecret = issecretvalue
local function readable(v) if issecret and issecret(v) then return nil end return v end
PP.Readable = readable

function PP.Print(...) print("|cff8fa8ffPortalPro|r:", ...) end
function PP.Debug(...) if PP.db and PP.db.debug then PP.Print("|cff888888[dbg]|r", ...) end end

-- Forever has no realms: "Cline-Gloomhaunt", "Cline Gloomhaunt" and UnitName's
-- separate "Cline", "Gloomhaunt" all name the same character.
function PP.Key(name)
  if type(name) ~= "string" or name == "" then return nil end
  return (name:lower():gsub("[%s%-]+", " "))
end
function PP.Display(name)
  if type(name) ~= "string" then return "?" end
  return (name:gsub("%-", " "))
end
function PP.First(name)
  if type(name) ~= "string" then return "" end
  return name:match("^[^%s%-]+") or name
end

function PP.Money(c)
  c = math.floor(c or 0)
  local g, s, cp = math.floor(c / 10000), math.floor((c % 10000) / 100), c % 100
  local t = {}
  if g > 0 then t[#t + 1] = g .. "|cffffd700g|r" end
  if s > 0 then t[#t + 1] = s .. "|cffc7c7cfs|r" end
  if cp > 0 or #t == 0 then t[#t + 1] = cp .. "|cffeda55fc|r" end
  return table.concat(t, " ")
end
function PP.MoneyPlain(c)
  c = math.floor(c or 0)
  local g, s = math.floor(c / 10000), math.floor((c % 10000) / 100)
  if g > 0 then return s > 0 and (g .. "g " .. s .. "s") or (g .. "g") end
  if s > 0 then return s .. "s" end
  return (c % 100) .. "c"
end

function PP.Today() return date("%Y-%m-%d") end
function PP.Ago(t)
  local d = time() - (t or time())
  if d < 60 then return d .. "s" end
  if d < 3600 then return math.floor(d / 60) .. "m" end
  return math.floor(d / 3600) .. "h"
end

local function sendChat(msg, chatType, target)
  if not msg or msg == "" then return end
  msg = msg:sub(1, 255)
  if C_ChatInfo and C_ChatInfo.SendChatMessage then
    C_ChatInfo.SendChatMessage(msg, chatType, nil, target)
  else
    SendChatMessage(msg, chatType, nil, target)
  end
end
PP.SendChat = sendChat

function PP.Whisper(t, which, extra)
  local text = PP.Format(PP.db.messages[which] or PP.DEFAULT_MESSAGES[which], t, extra)
  if text == "" then return end -- emptied on the Messages tab: don't send it
  PP.autoSent = PP.autoSent or {}
  PP.autoSent[text:sub(1, 255)] = GetTime()
  if PP.db.dryRun then PP.Print("|cff888888(dry run) would whisper " .. PP.Display(t.author) .. ":|r " .. text) return end
  sendChat(text, "WHISPER", t.author)
end

function PP.PlayAlert()
  if PP.db.sound and PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.READY_CHECK) or 8960, "Master") end
end

-- ------------------------------------------------------------------ portals, cities
local bookFound -- key -> spellID, found by name in the spellbook (other client IDs)

local function known(id)
  if not id then return false end
  if C_SpellBook and C_SpellBook.IsSpellKnown then
    local ok, r = pcall(C_SpellBook.IsSpellKnown, id); if ok and r then return true end
  end
  if IsPlayerSpell then local ok, r = pcall(IsPlayerSpell, id); if ok and r then return true end end
  if IsSpellKnown then local ok, r = pcall(IsSpellKnown, id); if ok and r then return true end end
  return false
end

local function scanBook()
  bookFound = {}
  local sb = C_SpellBook
  if not (sb and sb.GetNumSpellBookSkillLines and sb.GetSpellBookSkillLineInfo and sb.GetSpellBookItemInfo) then return end
  local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
  local okN, lines = pcall(sb.GetNumSpellBookSkillLines)
  if not okN or type(lines) ~= "number" then return end
  for line = 1, lines do
    local ok, info = pcall(sb.GetSpellBookSkillLineInfo, line)
    if ok and info and info.itemIndexOffset and info.numSpellBookItems then
      for i = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
        local ok2, item = pcall(sb.GetSpellBookItemInfo, i, bank)
        local name = ok2 and item and readable(item.name)
        if type(name) == "string" and item.spellID then
          local n = name:lower()
          if n:find("portal", 1, true) then
            for key, c in pairs(P.CITIES) do
              if n:find(c.name:lower(), 1, true) then bookFound[key] = bookFound[key] or item.spellID end
            end
          end
        end
      end
    end
  end
end

function PP.ResetSpells() bookFound = nil end

function PP.PortalID(key)
  local c = key and P.CITIES[key]
  if not c then return nil end
  if known(c.portal) then return c.portal end
  if not bookFound then scanBook() end
  return bookFound and bookFound[key]
end

function PP.CanPortal(key) return PP.PortalID(key) ~= nil end

function PP.SpellName(id)
  if not id then return nil end
  if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
  if GetSpellInfo then return (GetSpellInfo(id)) end
end

function PP.SpellIcon(id)
  if not id then return nil end
  if C_Spell and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(id) end
  if GetSpellTexture then return GetSpellTexture(id) end
end

-- the portals this character can open, in display order
function PP.MyPortals()
  local t = {}
  for _, k in ipairs(P.ORDER) do if PP.CanPortal(k) then t[#t + 1] = k end end
  return t
end

-- the portals worth advertising: all you know, minus the city you stand in
-- (nobody in Org needs a portal to Org) unless the setting says otherwise
function PP.OfferedPortals()
  local mine = PP.MyPortals()
  if PP.db.citiesIncludeHere then return mine end
  local here = PP.CityHere()
  local t = {}
  for _, k in ipairs(mine) do if k ~= here then t[#t + 1] = k end end
  if #t == 0 then return mine end
  return t
end

function PP.CityName(key) return key and P.CITIES[key] and P.CITIES[key].name or "?" end
function PP.CityTag(key) return key and P.CITIES[key] and P.CITIES[key].tag or "?" end

function PP.CityList(keys, sep)
  local t = {}
  for _, k in ipairs(keys or PP.MyPortals()) do t[#t + 1] = PP.CityName(k) end
  if #t == 0 then return "nowhere yet" end
  if sep then return table.concat(t, sep) end
  if #t == 1 then return t[1] end
  return table.concat(t, ", ", 1, #t - 1) .. " or " .. t[#t]
end

local MAP_CITY = {}
for k, c in pairs(P.CITIES) do MAP_CITY[c.map] = k end

-- Which capital am I standing in (nil outside the capitals).
function PP.CityHere()
  local mapID = C_Map and C_Map.GetBestMapForUnit and readable(C_Map.GetBestMapForUnit("player"))
  local guard = 0
  while mapID and guard < 3 do
    if MAP_CITY[mapID] then return MAP_CITY[mapID] end
    local info = C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
    mapID = info and info.parentMapID
    guard = guard + 1
  end
  local zone = GetRealZoneText and GetRealZoneText()
  if zone then
    for k, c in pairs(P.CITIES) do if zone == c.name then return k end end
  end
end

function PP.Where()
  local city = PP.CityHere()
  local sub = GetSubZoneText and GetSubZoneText() or ""
  local zone = city and PP.CityName(city) or (GetZoneText and GetZoneText()) or "?"
  if sub ~= "" and sub ~= zone then return zone .. " (" .. sub .. ")" end
  return zone
end

function PP.Runes()
  if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(PP.RUNE) or 0 end
  if GetItemCount then return GetItemCount(PP.RUNE) or 0 end
  return 0
end

-- copper still owed by a customer (0 when there is no price or it is paid)
-- the price for one customer: a deal you made with them (t.price), else the normal price
function PP.Price(t)
  if t and t.price then return t.price end
  return PP.db.price or 0
end

function PP.Owed(t)
  local price = PP.Price(t)
  if price <= 0 then return 0 end
  return math.max(0, price - (t.paid or 0))
end

-- the portal button stays locked until they pay
function PP.Locked(t)
  return PP.db.payFirst and PP.Owed(t) > 0
end

function PP.JoinMessage(t) return PP.Price(t) > 0 and "joinPaid" or "join" end

-- "40s", "1g 20s", "1.5g", "2g", "40" (plain number = silver) -> copper, or nil
function PP.ParseMoney(s)
  if type(s) ~= "string" then return nil end
  s = s:lower():gsub("%s+", "")
  if s == "" then return nil end
  if s:match("^%d+%.?%d*$") then return math.floor(tonumber(s) * 100 + 0.5) end
  local total, any = 0, false
  local unit = { g = 10000, s = 100, c = 1 }
  for num, u in s:gmatch("(%d+%.?%d*)([gsc])") do
    any = true
    total = total + tonumber(num) * unit[u]
  end
  if not any or s:gsub("%d+%.?%d*[gsc]", "") ~= "" then return nil end
  return math.floor(total + 0.5)
end

-- Make a deal with one customer: charge them `copper` instead of the normal price.
function PP.SetPrice(t, copper)
  t.price = copper
  t.payStart, t.reminded = time(), nil
  if t.removeOutcome == "nopay" then t.removeFlag, t.removeOutcome = nil, nil end -- they're paying after all
  PP.AddLog({ verdict = "invite", name = t.author, class = t.class, dest = t.dest,
    reason = "price set to " .. PP.MoneyPlain(copper) .. " for them" })
  if t.state == "joined" then
    if PP.Owed(t) == 0 then
      PP.Whisper(t, (t.paid or 0) > 0 and "paidFull" or "deal")
    else
      PP.Whisper(t, "deal")
    end
  end
  PP.Refresh()
end

-- back to the normal price for this customer
function PP.ClearPrice(t)
  t.price = nil
  PP.Refresh()
end

function PP.Thank(t)
  PP.Whisper(t, "thanks")
  t.thanked = true
  local emote = (C_ChatInfo and C_ChatInfo.PerformEmote) or DoEmote
  local u = PP.UnitFor(t)
  if emote and u and PP.db.thankEmote then pcall(emote, "THANK", u) end
end

function PP.Format(text, t, extra)
  text = text or ""
  local offered = PP.OfferedPortals()
  local repl = {
    name = t and PP.First(t.author) or "",
    city = t and t.dest and PP.CityName(t.dest) or "your city",
    cities = PP.CityList(PP.OfferedPortals()),
    where = PP.Where(),
    -- advert helpers that read right for one city or several, tips or a price
    portals = (#offered == 1 and "portal to " or "portals to ") .. PP.CityList(offered),
    pricing = (PP.db.price or 0) > 0
      and (PP.MoneyPlain(PP.db.price) .. (#offered > 1 and " each" or ""))
      or "tips welcome",
    keyword = PP.db.keyword or "",
    ask = PP.KeywordOn()
      and (#offered == 1 and ('whisper "' .. PP.db.keyword .. '" for an invite')
        or ('whisper "' .. PP.db.keyword .. '" and your city'))
      or (#offered == 1 and "whisper me for an invite" or "whisper me your city"),
    price = PP.Price(t) > 0 and PP.MoneyPlain(PP.Price(t)) or "free",
    paid = PP.MoneyPlain(t and t.paid or 0),
    owed = PP.MoneyPlain(t and PP.Owed(t) or 0),
    line = tostring(t and PP.LinePos(t) or 1),
  }
  if extra then for k, v in pairs(extra) do repl[k] = v end end
  return (text:gsub("{(%a+)}", function(k) return repl[k] or ("{" .. k .. "}") end))
end

-- ------------------------------------------------------------------ state
PP.tickets = {}   -- ordered list of customers we are dealing with
PP.log = {}       -- recent decisions, newest first
PP.active = {}    -- city key -> GetTime() when the portal we opened closes
PP.cooldown = {}  -- name key -> time() of last invite
PP.leavesUnpaid = 0

local LOG_MAX = 150
function PP.AddLog(e)
  e.t = time()
  table.insert(PP.log, 1, e)
  while #PP.log > LOG_MAX do table.remove(PP.log) end
  PP.Refresh()
end

function PP.Refresh()
  if PP.RefreshUI then PP.RefreshUI() end
end

function PP.Paused()
  if not PP.enabled then return "off" end
  if PP.db.pauseInInstance and IsInInstance and IsInInstance() then return "in an instance" end
  if PP.db.pauseWhenAFK and UnitIsAFK and UnitIsAFK("player") then return "you are AFK" end
  if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then return "chat lockdown" end
end

function PP.SetEnabled(on, why)
  PP.enabled = on and true or false
  PP.char.enabled = PP.enabled
  if on then
    PP.leavesUnpaid = 0
    local mine = PP.MyPortals()
    if #mine == 0 then PP.Print("|cffff6060You don't know any portal spells yet.|r") end
    local runes = PP.Runes()
    if runes < (PP.db.minRunes or 0) then PP.Print("|cffffa040Only " .. runes .. " Rune of Portals left.|r") end
  end
  PP.Print(PP.enabled and "|cff40ff40ON|r" or ("|cffff6060OFF|r" .. (why and (" - " .. why) or "")))
  PP.Refresh()
end

function PP.FindTicket(author, guid)
  local key = PP.Key(author)
  for i, t in ipairs(PP.tickets) do
    if (guid and t.guid == guid) or (key and t.key == key) then return t, i end
  end
end

function PP.ActiveTickets()
  local n = 0
  for _, t in ipairs(PP.tickets) do if t.state ~= "asking" and t.state ~= "offer" then n = n + 1 end end
  return n
end

-- party/raid unit token for a ticket
function PP.UnitFor(t)
  local prefix, count = "party", GetNumSubgroupMembers and GetNumSubgroupMembers() or 0
  if IsInRaid and IsInRaid() then prefix, count = "raid", GetNumGroupMembers() end
  for i = 1, count do
    local u = prefix .. i
    local g = readable(UnitGUID(u))
    if g and t.guid and g == t.guid then return u end
    if not t.guid then
      local a, b = UnitName(u)
      a, b = readable(a), readable(b)
      if a and (PP.Key(a) == t.key or (b and b ~= "" and PP.Key(a .. " " .. b) == t.key)) then return u end
    end
  end
end

function PP.IsBanned(author)
  return PP.db.banned[PP.Key(author) or ""] ~= nil
end

function PP.Ban(author, reason)
  local k = PP.Key(author)
  if not k then return end
  PP.db.banned[k] = { name = PP.Display(author), reason = reason or "", t = time() }
  PP.Print(PP.Display(author) .. " banned" .. (reason and reason ~= "" and (": " .. reason) or "") .. ".")
  PP.Refresh()
end

function PP.Unban(key)
  PP.db.banned[key] = nil
  PP.Refresh()
end

-- ------------------------------------------------------------------ group
local function groupSize()
  if IsInRaid and IsInRaid() then return GetNumGroupMembers(), 40 end
  local n = GetNumGroupMembers and GetNumGroupMembers() or 0
  return n, 5
end

local function canInvite()
  if not (IsInGroup and IsInGroup()) then return true end
  if UnitIsGroupLeader and UnitIsGroupLeader("player") then return true end
  if IsInRaid() and UnitIsGroupAssistant and UnitIsGroupAssistant("player") then return true end
  return false
end

-- true, or false + reason
function PP.RoomForOne()
  if not canInvite() then return false, "you are not the group leader" end
  local n, max = groupSize()
  if n >= max then
    if max == 5 and PP.db.convertToRaid and not PP.db.raidBlocked then
      local convert = (C_PartyInfo and C_PartyInfo.ConvertToRaid) or ConvertToRaid
      if convert and PP.Try("raid", convert) then return true end
    end
    return false, "group is full"
  end
  return true
end

local function inviteUnit(author)
  local f = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
  f(author)
end

-- Forever protects UninviteUnit: addon code can't remove group members (ADDON_BLOCKED).
-- So we only flag the customer; the queue's secure "x" button removes them on your click.
-- reason: shown in the queue. outcome: how the ticket is recorded when they leave.
local function flagRemove(t, reason, outcome)
  if t.removeFlag then return end
  t.removeFlag, t.removeOutcome = reason or "remove", outcome
  PP.Print(PP.Display(t.author) .. ": " .. (reason or "remove") .. ". Click the red |cffff6b6bx|r in the queue to remove them.")
  PP.Refresh()
end
PP.FlagRemove = flagRemove

-- ------------------------------------------------------------------ tickets
function PP.NewTicket(d)
  local t = {
    author = d.author, key = PP.Key(d.author), guid = d.guid, class = d.class,
    dest = d.dest, from = d.from, msg = d.msg, source = d.source,
    state = d.state or "invited", invitedAt = time(), paid = 0,
  }
  table.insert(PP.tickets, t)
  PP.cooldown[t.key] = time()
  return t
end

-- One at a time: the customer being served right now (invited, or in the group and not yet gone).
function PP.Busy(except)
  for _, t in ipairs(PP.tickets) do
    if t ~= except and (t.state == "invited" or (t.state == "joined" and not t.travelled and not t.removeFlag)) then
      return t
    end
  end
end

function PP.OneAtATime() return PP.db.oneAtATime == "line" or PP.db.oneAtATime == "skip" end

-- their place in line (1 = next)
function PP.LinePos(t)
  local n = 0
  for _, x in ipairs(PP.tickets) do
    if x.state == "waiting" then n = n + 1; if x == t then return n end end
  end
end

-- Invite now, or put them in line when someone else is being served.
function PP.InviteOrWait(t)
  if PP.OneAtATime() and PP.Busy(t) then
    t.state, t.waitAt = "waiting", time()
    PP.Whisper(t, "waitTurn", { line = tostring(PP.LinePos(t) or 1) })
    return "wait"
  end
  PP.Invite(t)
  return "invite"
end

-- the next one in line, once nobody is being served
function PP.NextInLine()
  if not PP.OneAtATime() or PP.Busy() or not PP.enabled or PP.Paused() then return end
  for _, t in ipairs(PP.tickets) do
    if t.state == "waiting" then
      if PP.RoomForOne() then
        PP.Invite(t)
        PP.AddLog({ verdict = "invite", name = t.author, msg = t.msg, class = t.class, dest = t.dest,
          reason = "their turn (waited " .. PP.Ago(t.waitAt) .. ")" })
      end
      return
    end
  end
end

function PP.Invite(t)
  if PP.db.dryRun then
    PP.Print("|cff888888(dry run) would invite " .. PP.Display(t.author) .. "|r")
  else
    inviteUnit(t.author)
  end
  t.state, t.invitedAt = "invited", time()
  PP.PlayAlert()
end

-- Close a ticket and remember how it went.
function PP.Close(t, outcome)
  for i, x in ipairs(PP.tickets) do
    if x == t then table.remove(PP.tickets, i) break end
  end
  if t.state ~= "asking" and t.state ~= "invited" and t.state ~= "waiting" or outcome == "paid" then
    table.insert(PP.db.history, 1, { t = time(), name = PP.Display(t.author), class = t.class, dest = t.dest,
      from = t.from, paid = t.paid or 0, outcome = outcome })
    while #PP.db.history > 300 do table.remove(PP.db.history) end
  end
  t.closed = outcome
  PP.recent = PP.recent or {}
  table.insert(PP.recent, 1, t)
  while #PP.recent > 10 do table.remove(PP.recent) end
  PP.Refresh()
end

-- Drop a customer. In the group: flag for removal (see flagRemove). Otherwise: close now.
function PP.Cancel(t, whisperWhich, reason, outcome)
  if whisperWhich then PP.Whisper(t, whisperWhich) end
  if t.state == "joined" and PP.UnitFor(t) then
    flagRemove(t, reason or "removed", outcome or "cancelled")
  else
    PP.Close(t, outcome or "cancelled")
  end
end

function PP.SetDest(t, key)
  t.dest = key
  if t.state == "joined" then
    t.payStart = t.payStart or time()
    if PP.db.whisperJoin then PP.Whisper(t, PP.JoinMessage(t)) end
  end
  PP.Refresh()
end

-- choose one destination we can do out of "uc or org"
local function pickChoice(choices, here)
  for _, k in ipairs(choices or {}) do
    if k ~= here and PP.CanPortal(k) then return k end
  end
end

-- ------------------------------------------------------------------ chat decisions
local SOURCE = {
  CHAT_MSG_SAY = "say", CHAT_MSG_YELL = "yell", CHAT_MSG_WHISPER = "whisper",
  CHAT_MSG_PARTY = "party", CHAT_MSG_PARTY_LEADER = "party", CHAT_MSG_RAID = "party", CHAT_MSG_RAID_LEADER = "party",
}
local LOCAL_CHANNEL = { [1] = true, [22] = true } -- General, LocalDefense: the zone I am in
local TRADE_CHANNEL = { [2] = true }               -- shared by every capital of a faction

local function sourceOf(event, zoneChannelID)
  if event == "CHAT_MSG_CHANNEL" then
    if LOCAL_CHANNEL[zoneChannelID or 0] then return "general" end
    if TRADE_CHANNEL[zoneChannelID or 0] then return "trade" end
    return "channel"
  end
  return SOURCE[event]
end

local SCAN = { say = "scanSay", yell = "scanYell", whisper = "scanWhisper", general = "scanGeneral",
  trade = "scanTrade", channel = "scanOther" }

-- Decide what to do with a request. Pure decision: returns
--   { act = "invite" | "ask" | "skip", reason = string, dest = key, from = key }
-- A player's level, when the game lets us see it: target, mouseover, focus, a nameplate or the group.
-- Chat itself never carries the level, so this is nil for someone far away.
function PP.LevelOf(guid)
  if not guid then return nil end
  local function try(u)
    if readable(UnitGUID(u)) == guid then
      local l = readable(UnitLevel(u))
      if l and l > 0 then return l end
    end
  end
  for _, u in ipairs({ "target", "mouseover", "focus" }) do
    local l = try(u); if l then return l end
  end
  if C_NamePlate and C_NamePlate.GetNamePlates then
    local ok, plates = pcall(C_NamePlate.GetNamePlates)
    for _, plate in ipairs(ok and plates or {}) do
      local u = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
      local l = u and try(u); if l then return l end
    end
  end
  local prefix, n = "party", GetNumSubgroupMembers and GetNumSubgroupMembers() or 0
  if IsInRaid and IsInRaid() then prefix, n = "raid", GetNumGroupMembers() end
  for i = 1, n do local l = try(prefix .. i); if l then return l end end
end

function PP.Decide(req, src, class, author, guid)
  local here = PP.CityHere()
  local wide = (src == "trade" or src == "channel")
  local dest = req.dest
  if not dest and req.choices then
    dest = pickChoice(req.choices, here)
    if not dest then
      return { act = "skip", reason = "wants " .. PP.CityList(req.choices, "/") .. ", none you can do" }
    end
  end
  if PP.IsBanned(author) then return { act = "skip", reason = "banned" } end
  if PP.db.ignoreMages and class == "MAGE" then
    -- mages learn their own portals at 40; younger mages are customers like anyone else
    local lvl = PP.LevelOf(guid)
    if lvl and lvl >= (PP.db.mageMinLevel or 40) then
      return { act = "skip", reason = "sender is a level " .. lvl .. " mage" }
    end
  end
  if PP.db.onlyMyCity and req.from and req.from ~= here then
    return { act = "skip", dest = dest, from = req.from,
      reason = "is in " .. PP.CityName(req.from) .. (here and (", you're in " .. PP.CityName(here)) or ", you're not there") }
  end
  if dest and not PP.CanPortal(dest) then
    return { act = "skip", reason = "wants " .. PP.CityName(dest) .. ", you don't have that portal", dest = dest }
  end
  if dest and dest == here then
    return { act = "skip", reason = "wants " .. PP.CityName(dest) .. ", where you already are", dest = dest }
  end
  if not dest and PP.db.noDestination == "skip" then
    return { act = "skip", reason = "no city named" }
  end
  if #PP.MyPortals() == 0 then return { act = "skip", reason = "you know no portals" } end
  if not dest then
    -- only one place you can send them: no need to ask where to
    local offered = PP.OfferedPortals()
    if #offered == 1 and offered[1] ~= here then dest = offered[1] end
  end
  if PP.db.onlyMyCity then
    if not req.from and wide then
      if PP.db.tradeUnknown == "skip" then
        return { act = "skip", dest = dest, reason = "Trade call doesn't say where they are" }
      elseif PP.db.tradeUnknown == "ask" then
        return { act = "ask", dest = dest, reason = "asked where they are" }
      end
    end
  end
  if PP.ActiveTickets() >= (PP.db.maxTickets or 8) then return { act = "skip", dest = dest, reason = "queue is full" } end
  -- a lowball offer ("wtb port uc 30s" when you charge 1g)
  local price = PP.db.price or 0
  if price > 0 and req.offer and req.offer < price then
    local what = "offers " .. PP.MoneyPlain(req.offer) .. " (your price " .. PP.MoneyPlain(price) .. ")"
    if PP.db.lowball == "skip" then
      return { act = "skip", dest = dest, from = req.from, reason = what }
    elseif PP.db.lowball == "accept" then
      return { act = "invite", dest = dest, from = req.from, reason = what .. ", accepted", price = req.offer }
    end
    return { act = "approve", dest = dest, from = req.from, reason = what .. ": approve or decline in the queue",
      offer = req.offer }
  end
  return { act = "invite", dest = dest, from = req.from, reason = req.why }
end

local function classOf(guid)
  if not guid or not GetPlayerInfoByGUID then return nil end
  local ok, _, class = pcall(GetPlayerInfoByGUID, guid)
  return ok and readable(class) or nil
end
PP.ClassOf = classOf

-- ------------------------------------------------------------------ whisper conversations
-- Every whisper in and out this session, by person, for the Whispers tab.
PP.convos, PP.convoList = {}, {}
function PP.AddWhisper(author, text, mine, guid)
  author, text = readable(author), readable(text)
  local k = PP.Key(author)
  if not k or not text then return end
  local c = PP.convos[k]
  if not c then
    c = { author = author, key = k, lines = {}, unread = 0 }
    PP.convos[k] = c
  end
  if not mine then
    c.author, c.guid = author, guid or c.guid
    c.class = c.class or classOf(guid)
  end
  table.insert(c.lines, { t = time(), mine = mine, text = text, auto = mine and PP.autoSent and PP.autoSent[text] ~= nil })
  while #c.lines > 60 do table.remove(c.lines, 1) end
  c.last = time()
  if not mine and not (PP.ShowingConvo and PP.ShowingConvo(k)) then c.unread = c.unread + 1 end
  for i, x in ipairs(PP.convoList) do if x == c then table.remove(PP.convoList, i) break end end
  table.insert(PP.convoList, 1, c)
  while #PP.convoList > 40 do
    local old = table.remove(PP.convoList)
    PP.convos[old.key] = nil
  end
  PP.Refresh()
end

function PP.Unread()
  local n = 0
  for _, c in ipairs(PP.convoList) do n = n + c.unread end
  return n
end

-- reply typed in the Whispers tab
function PP.Reply(author, text)
  if not author or not text or text == "" then return end
  sendChat(text, "WHISPER", author)
end

-- Customer we already have says something: destination, "im in uc", "yes"...
function PP.FollowUp(t, msg)
  local here = PP.CityHere()
  local origin = P.StatedOrigin(msg)
  if t.state == "offer" then
    -- they raise their offer: at or above the price, invite them straight away
    local o = P.Offer(msg)
    if o then
      t.offer = o
      if o >= (PP.db.price or 0) then
        t.state, t.offer = "invited", nil
        local ok = PP.RoomForOne()
        if ok then PP.InviteOrWait(t) end
      end
      PP.Refresh()
    end
    return
  end
  if t.state == "asking" then
    local clean = P.Clean(msg) or ""
    if (origin and origin == here) or clean:find("%f[%w]ye?s+%f[%W]") or clean:find("%f[%w]yep%f[%W]")
      or clean:find("%f[%w]yeah?%f[%W]") or clean:find("%f[%w]ok%f[%W]") or clean:find("%f[%w]y%f[%W]") then
      local ok, why = PP.RoomForOne()
      if not ok then PP.AddLog({ verdict = "skip", name = t.author, msg = msg, reason = why }) return end
      local how = PP.InviteOrWait(t)
      PP.AddLog({ verdict = how == "wait" and "wait" or "invite", name = t.author, msg = msg, dest = t.dest, class = t.class,
        reason = "confirmed they're here" .. (how == "wait" and ", in line" or "") })
    elseif origin and origin ~= here then
      PP.AddLog({ verdict = "skip", name = t.author, msg = msg, reason = "said they're in " .. PP.CityName(origin) })
      PP.Close(t, "wrongcity")
      return
    elseif clean:find("%f[%w]no%f[%W]") or clean:find("%f[%w]nope%f[%W]") then
      PP.Close(t, "wrongcity")
      return
    end
  elseif origin and here and origin ~= here and PP.db.autoCancelWrongCity then
    PP.AddLog({ verdict = "skip", name = t.author, msg = msg, reason = "turned out to be in " .. PP.CityName(origin) })
    PP.Cancel(t, "wrongCity", "in another city", "wrongcity")
    return
  end
  -- a destination in the reply
  local d, _, _, choices = P.Reply(msg)
  if not d and choices then d = pickChoice(choices, here) end
  if d and d ~= t.dest and d ~= here and d ~= origin then
    if PP.CanPortal(d) then
      PP.SetDest(t, d)
    elseif not t.dest then
      PP.AddLog({ verdict = "skip", name = t.author, msg = msg, reason = "wants " .. PP.CityName(d) .. ", you don't have that portal" })
      if PP.db.autoCancelWrongCity then PP.Cancel(t, "cantDo", "wants a city you can't do", "cancelled") end
    end
  end
  PP.Refresh()
end

-- the invite keyword: whispers need it when keywordRequired is on
function PP.KeywordOn()
  return PP.db.keywordRequired and type(PP.db.keyword) == "string" and PP.db.keyword ~= ""
end

function PP.HasKeyword(msg)
  local k = PP.db.keyword
  if type(k) ~= "string" or k == "" or type(msg) ~= "string" then return false end
  local clean = P.Clean(msg)
  return clean ~= nil and P.Has(clean, { k:lower() }) ~= nil
end

function PP.OnChat(event, msg, author, zoneChannelID, guid)
  msg, author, guid = readable(msg), readable(author), readable(guid)
  if not msg or not author then return end
  local me = UnitName("player")
  if PP.Key(author) == PP.Key(me) or (guid and guid == readable(UnitGUID("player"))) then return end
  local src = sourceOf(event, zoneChannelID)
  if not src then return end

  local t = PP.FindTicket(author, guid)
  if t then PP.FollowUp(t, msg) return end
  if src == "party" then return end
  if PP.Paused() or not PP.db[SCAN[src]] then return end

  local opts = {
    whisper = (src == "whisper"),
    bareCity = (src == "whisper" and PP.db.bareCityWhisper) or (src == "say" and PP.db.bareCitySay),
    block = PP.db.block, triggers = PP.db.triggers,
  }
  local hasKey = opts.whisper and PP.HasKeyword(msg)
  if hasKey then
    -- the keyword alone ("inv") is a request; "inv org" also names the city
    opts.triggers = { PP.db.keyword }
    for _, w in ipairs(PP.db.triggers or {}) do opts.triggers[#opts.triggers + 1] = w end
  end
  local req = P.Request(msg, opts)
  if not req then return end

  local key = PP.Key(author)
  local last = PP.cooldown[key]
  if last and time() - last < (PP.db.cooldown or 120) then return end

  if opts.whisper and not hasKey and PP.KeywordOn() then
    -- a port whisper without the keyword: tell them the keyword, don't invite
    PP.cooldown[key] = time()
    PP.AddLog({ verdict = "skip", name = author, msg = msg, guid = guid, source = src, class = classOf(guid),
      reason = "whisper without the keyword '" .. PP.db.keyword .. "', told them" })
    PP.Whisper({ author = author }, "needKeyword")
    return
  end

  local class = classOf(guid)
  local d = PP.Decide(req, src, class, author, guid)
  local entry = { name = author, msg = msg, reason = d.reason, dest = d.dest, from = d.from or req.from,
    class = class, guid = guid, source = src, channel = PP.lastChannel }

  if d.act == "skip" then
    entry.verdict = "skip"
    PP.cooldown[key] = time() -- don't log the same person every message
    PP.AddLog(entry)
    return
  end
  local busy = PP.db.oneAtATime == "skip" and PP.Busy()
  if busy then
    -- not cooled down: they can ask again once you're free
    entry.verdict, entry.reason = "skip", "one at a time, busy with " .. PP.Display(busy.author)
    PP.AddLog(entry)
    return
  end
  local ok, why = PP.RoomForOne()
  if not ok then
    entry.verdict, entry.reason = "skip", why
    PP.AddLog(entry)
    return
  end
  local tk = PP.NewTicket({ author = author, guid = guid, class = class, dest = d.dest, from = req.from,
    msg = msg, source = src,
    state = (d.act == "ask" and "asking") or (d.act == "approve" and "offer") or "invited" })
  tk.price = d.price
  if d.act == "approve" then
    tk.offer = d.offer
    entry.verdict = "offer"
    PP.PlayAlert()
    PP.Print(PP.Display(author) .. " offers " .. PP.Money(d.offer) .. " for " .. (d.dest and PP.CityName(d.dest) or "a portal") ..
      ". Approve or decline it in the queue.")
    if PP.OnOffer then PP.OnOffer(tk) end
  elseif d.act == "ask" then
    PP.Whisper(tk, "askWhere")
    entry.verdict = "ask"
  elseif PP.InviteOrWait(tk) == "wait" then
    entry.verdict = "wait"
    entry.reason = "in line #" .. (PP.LinePos(tk) or 1) .. ", busy with " .. PP.Display(PP.Busy(tk).author)
  else
    entry.verdict = PP.db.dryRun and "dry" or "invite"
  end
  PP.AddLog(entry)
end

-- A lowball offer waiting for you: invite them at the price they offered...
function PP.ApproveOffer(t)
  local ok, why = PP.RoomForOne()
  if not ok then PP.Print("Can't invite: " .. why) return end
  t.price = t.offer
  local how = PP.InviteOrWait(t)
  PP.AddLog({ verdict = how == "wait" and "wait" or "invite", name = t.author, msg = t.msg, class = t.class, dest = t.dest,
    reason = "offer of " .. PP.MoneyPlain(t.offer or 0) .. " approved" .. (how == "wait" and ", in line" or "") })
  PP.Refresh()
end

-- ...or turn it down (optionally telling them the real price).
function PP.DeclineOffer(t, tell)
  if tell then PP.Whisper(t, "declineOffer") end
  PP.Close(t, "declined")
end

-- Manually invite someone from the activity log ("invite anyway").
function PP.InviteFromLog(e)
  if PP.FindTicket(e.name, e.guid) then return end
  local ok, why = PP.RoomForOne()
  if not ok then PP.Print("Can't invite: " .. why) return end
  local dest = e.dest
  if dest and not PP.CanPortal(dest) then dest = nil end
  local tk = PP.NewTicket({ author = e.name, guid = e.guid, class = e.class, dest = dest, from = e.from,
    msg = e.msg, source = e.source })
  PP.Invite(tk)
  e.verdict, e.reason = "invite", "invited by hand"
  PP.Refresh()
end

-- ------------------------------------------------------------------ roster, proximity
local function distance(u)
  local x1, y1, _, i1 = UnitPosition("player")
  local x2, y2, _, i2 = UnitPosition(u)
  x1, y1, x2, y2, i1, i2 = readable(x1), readable(y1), readable(x2), readable(y2), readable(i1), readable(i2)
  if not (x1 and x2) then return nil end
  if i1 ~= i2 then return math.huge end
  return math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
end

function PP.OnRoster()
  for i = #PP.tickets, 1, -1 do
    local t = PP.tickets[i]
    local u = PP.UnitFor(t)
    if u and t.state == "invited" then
      t.state, t.joinedAt = "joined", time()
      if not t.guid then t.guid = readable(UnitGUID(u)) end
      if not t.class then local _, c = UnitClass(u); t.class = readable(c) end
      -- now the level is visible: a mage who can portal himself was not a customer
      local lvl = readable(UnitLevel(u))
      if PP.db.ignoreMages and t.class == "MAGE" and lvl and lvl >= (PP.db.mageMinLevel or 40) then
        PP.AddLog({ verdict = "skip", name = t.author, msg = t.msg, class = t.class, dest = t.dest,
          reason = "joined: level " .. lvl .. " mage" })
        flagRemove(t, "level " .. lvl .. " mage", "mage")
      else
        if PP.db.flash and FlashClientIcon then FlashClientIcon() end
        PP.AutoStar()
        if t.dest then t.payStart = time() end
        if PP.db.whisperJoin then PP.Whisper(t, t.dest and PP.JoinMessage(t) or "askDest") end
      end
      if PP.OnJoin then PP.OnJoin(t) end
    elseif not u and (t.state == "joined") then
      if (t.paid or 0) > 0 then
        PP.Close(t, "paid")
      elseif t.removeOutcome then
        PP.Close(t, t.removeOutcome)
      else
        PP.Close(t, t.travelled and "unpaid" or "left")
        PP.CountUnpaid()
      end
    end
  end
  PP.Refresh()
end

function PP.CountUnpaid()
  if not PP.db.afkGuard then return end
  PP.leavesUnpaid = PP.leavesUnpaid + 1
  if PP.leavesUnpaid >= (PP.db.afkLeaves or 3) and PP.enabled then
    PP.SetEnabled(false, PP.leavesUnpaid .. " customers in a row left without paying (AFK guard)")
  end
end

local function tick()
  local now = time()
  for i = #PP.tickets, 1, -1 do
    local t = PP.tickets[i]
    if t.state == "invited" and now - t.invitedAt > (PP.db.inviteTimeout or 90) then
      PP.AddLog({ verdict = "skip", name = t.author, reason = "didn't accept the invite", dest = t.dest, class = t.class })
      PP.Close(t, "noaccept")
    elseif t.state == "asking" and now - t.invitedAt > 120 then
      PP.Close(t, "noanswer")
    elseif t.state == "offer" and now - t.invitedAt > 300 then
      PP.Close(t, "noanswer")
    elseif t.state == "waiting" and now - (t.waitAt or now) > (PP.db.waitTimeout or 600) then
      PP.AddLog({ verdict = "skip", name = t.author, msg = t.msg, class = t.class, dest = t.dest,
        reason = "waited too long in line" })
      PP.Close(t, "noanswer")
    elseif t.state == "joined" then
      local u = PP.UnitFor(t)
      local dist = u and distance(u)
      if dist then
        t.dist = dist
        if dist < 30 then t.near = true end
        -- they were next to us and are suddenly far away / on another continent: they took the portal
        if t.near and dist > 300 and not t.travelled then
          t.travelled = true
          t.travelledAt = now
        end
      end
      -- took the portal without paying the price: never again
      if t.travelled and not t.banned and PP.Owed(t) > 0 and (t.paid or 0) == 0 and PP.db.banSkippers then
        t.banned = true
        PP.Ban(t.author, "took a portal without paying")
      end
      -- price set, nothing paid: remind halfway, remove at the timeout
      local limit = PP.db.payTimeout or 0
      if limit > 0 and t.payStart and not t.travelled and not t.removeFlag and PP.Owed(t) > 0 and (t.paid or 0) == 0 then
        local waited = now - t.payStart
        if waited >= limit / 2 and not t.reminded then
          t.reminded = true
          PP.Whisper(t, "payReminder")
        elseif waited >= limit then
          PP.AddLog({ verdict = "skip", name = t.author, msg = t.msg, class = t.class, dest = t.dest,
            reason = "didn't pay within " .. limit .. "s" })
          PP.Whisper(t, "noPay")
          flagRemove(t, "didn't pay", "nopay")
        end
      end
      -- went through after paying: say thanks once (tips are thanked at the trade already)
      if t.travelled and (t.paid or 0) > 0 and not t.thanked and PP.db.whisperThanks then
        PP.Thank(t)
      end
      if t.travelled and PP.db.kickAfterTravel and now - (t.travelledAt or now) >= 4 then
        flagRemove(t, "took the portal")
      end
    end
  end
  for k, untilT in pairs(PP.active) do
    if GetTime() >= untilT then PP.active[k] = nil end
  end
  PP.NextInLine()
  if PP.TickUI then PP.TickUI() end
end

-- ------------------------------------------------------------------ star
-- Put the star raid marker on me when a customer joins (like ThicPortals did).
-- If this client protects SetRaidTarget, the game reports ADDON_ACTION_BLOCKED once;
-- we remember that and leave the star to the secure buttons (portal, trade, star).
-- Calls the game may block. The block report names the function "UNKNOWN()" on this
-- client, so we remember what we were doing instead, and give that thing up for good.
local TRY_TEXT = {
  star = "place raid markers by themselves. The star goes on when you click a portal, trade or the flashing star button in the queue",
  raid = "turn the group into a raid, so a full party of 5 stops new invites. Convert to raid yourself to take more",
}
function PP.Try(what, fn, ...)
  PP.doing, PP.doingAt, PP.lastTry = what, GetTime(), what
  local ok = pcall(fn, ...)
  PP.doing = nil
  return ok and not PP.db[what .. "Blocked"]
end

local function giveUp(what)
  local key = what .. "Blocked"
  if PP.db[key] then return end
  PP.db[key] = true
  PP.Print("This client doesn't let addons " .. (TRY_TEXT[what] or what) .. ".")
end
PP.GiveUp = giveUp

function PP.AutoStar()
  if not PP.db.markStar or PP.db.starBlocked or not SetRaidTarget then return end
  if not (IsInGroup and IsInGroup()) then return end
  if GetRaidTargetIndex and readable(GetRaidTargetIndex("player")) == 1 then return end
  PP.Try("star", SetRaidTarget, "player", 1)
  -- belt and braces: if the star isn't there a moment later, it was refused
  if C_Timer and C_Timer.After and GetRaidTargetIndex then
    C_Timer.After(1.5, function()
      if IsInGroup() and not PP.db.starBlocked and readable(GetRaidTargetIndex("player")) ~= 1 then giveUp("star") end
    end)
  end
end

function PP.OnBlocked(addon, fn)
  if addon ~= ADDON then return end
  local what = PP.doing
  if not what and PP.lastTry and GetTime() - (PP.doingAt or 0) < 1 then what = PP.lastTry end
  if not what and type(fn) == "string" then
    if fn:find("SetRaidTarget") then what = "star" elseif fn:find("ConvertToRaid") then what = "raid" end
  end
  if what then
    giveUp(what)
  else
    PP.Print("The game blocked an action (" .. tostring(fn) .. "). Please send a screenshot of the error.")
  end
end

-- ------------------------------------------------------------------ portals cast
function PP.OnSpell(spellID)
  for _, k in ipairs(P.ORDER) do
    if PP.PortalID(k) == spellID then
      PP.active[k] = GetTime() + 60
      local s = PP.db.stats
      s.casts = (s.casts or 0) + 1
      local day = PP.Day()
      day.casts = (day.casts or 0) + 1
      for _, t in ipairs(PP.tickets) do
        if t.state == "joined" and t.dest == k and not t.toldUp then
          t.toldUp = true
          if PP.db.whisperPortalUp then PP.Whisper(t, "portalUp") end
        end
      end
      local runes = PP.Runes()
      if runes < (PP.db.minRunes or 0) then PP.Print("|cffffa040Runes of Portals left: " .. runes .. "|r") end
      PP.Refresh()
      return
    end
  end
end

-- ------------------------------------------------------------------ trades
function PP.Day()
  local d = PP.Today()
  local s = PP.db.stats
  s.days[d] = s.days[d] or { copper = 0, trips = 0, casts = 0 }
  return s.days[d]
end

local trade -- { t = ticket, money = copper }
function PP.OnTradeShow()
  trade = nil
  local guid = readable(UnitGUID("NPC"))
  local a, b = UnitName("NPC")
  a, b = readable(a), readable(b)
  local full = a and ((b and b ~= "") and (a .. " " .. b) or a)
  local function match(t)
    return (guid and t.guid == guid) or (full and (t.key == PP.Key(full) or t.key == PP.Key(a)))
  end
  for _, t in ipairs(PP.tickets) do if match(t) then trade = { t = t, money = 0 } break end end
  if not trade and PP.recent then
    for _, t in ipairs(PP.recent) do
      if match(t) then trade = { t = t, money = 0, late = true } break end
    end
  end
  if trade then PP.leavesUnpaid = 0 end
end

function PP.OnTradeMoney()
  if trade then trade.money = readable(GetTargetTradeMoney and GetTargetTradeMoney()) or trade.money end
end

function PP.OnTradeComplete()
  if not trade then return end
  local t, money = trade.t, trade.money or 0
  trade = nil
  t.paid = (t.paid or 0) + money
  if money > 0 then
    local s = PP.db.stats
    s.copper = s.copper + money
    s.trips = s.trips + 1
    local day = PP.Day()
    day.copper, day.trips = day.copper + money, day.trips + 1
    if t.dest then s.cities[t.dest] = (s.cities[t.dest] or 0) + 1 end
    local name = PP.Display(t.author)
    s.tippers[name] = s.tippers[name] or { copper = 0, count = 0 }
    s.tippers[name].copper = s.tippers[name].copper + money
    s.tippers[name].count = s.tippers[name].count + 1
    PP.Print("Received " .. PP.Money(money) .. " from " .. name .. ".")
    if t.closed then
      -- paid after leaving the group: fix the history entry
      for _, h in ipairs(PP.db.history) do
        if h.name == name and time() - h.t < 600 then h.paid, h.outcome = t.paid, "paid" break end
      end
    end
  end
  local price = PP.Price(t)
  if price > 0 and money > 0 and not t.closed and not t.travelled then
    -- paying for the portal: confirm, or say what's missing
    PP.Whisper(t, PP.Owed(t) > 0 and "underpaid" or "paidFull")
  elseif PP.db.whisperThanks then
    PP.Whisper(t, money > 0 and "thanks" or "noTip")
    if money > 0 then t.thanked = true end
  end
  PP.Refresh()
end

-- ------------------------------------------------------------------ system messages
local function toPattern(fmt)
  if type(fmt) ~= "string" then return nil end
  fmt = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
  fmt = fmt:gsub("%%s", "(.+)"):gsub("%%d", "%%d+")
  return "^" .. fmt .. "$"
end
local SYS
local function systemPatterns()
  SYS = {}
  local function add(g, outcome) local p = toPattern(_G[g]); if p then SYS[#SYS + 1] = { p, outcome } end end
  add("ERR_DECLINE_GROUP_S", "declined")
  add("ERR_ALREADY_IN_GROUP_S", "in a group")
  add("ERR_BAD_PLAYER_NAME_S", "not found")
  add("ERR_CHAT_PLAYER_NOT_FOUND_S", "not found")
end

function PP.OnSystem(msg)
  msg = readable(msg)
  if not msg then return end
  if not SYS then systemPatterns() end
  for _, s in ipairs(SYS) do
    local who = msg:match(s[1])
    if who then
      local t = PP.FindTicket(who)
      if not t then
        local k = PP.Key(who)
        for _, x in ipairs(PP.tickets) do
          if k and (x.key:find(k, 1, true) == 1) then t = x break end
        end
      end
      if t and t.state == "invited" then
        PP.AddLog({ verdict = "skip", name = t.author, reason = s[2], dest = t.dest, class = t.class })
        PP.Close(t, s[2])
      end
      return
    end
  end
end

-- ------------------------------------------------------------------ advert
function PP.TradeChannel()
  local list = { GetChannelList() }
  -- id, name, disabled triples
  for i = 1, #list, 3 do
    local id, name = list[i], list[i + 1]
    if type(name) == "string" and name:lower():find("^trade") then return id end
  end
end

function PP.Advertise()
  local text = PP.Format(PP.db.messages.ad or PP.DEFAULT_MESSAGES.ad)
  local chan = PP.TradeChannel()
  if not chan then PP.Print("You're not in a Trade channel. Posted to /say instead."); sendChat(text, "SAY") return end
  sendChat(text, "CHANNEL", chan)
  PP.lastAd = time()
end

-- What chat PortalPro can hear: only channels this character has joined reach addons.
function PP.ListChannels()
  local on = function(key) return PP.db[key] and "|cff5fd38alistening|r" or "|cffff6b6bnot listening|r (Settings)" end
  PP.Print("Joined channels (addons only hear these):")
  local list = { GetChannelList() }
  local n = 0
  for i = 1, #list, 3 do
    local id, name = list[i], list[i + 1]
    if type(name) == "string" then
      n = n + 1
      local low = name:lower()
      local kind, key
      if low:find("^trade") then kind, key = "Trade", "scanTrade"
      elseif low:find("^general") or low:find("^localdefense") then kind, key = "your zone", "scanGeneral"
      else kind, key = "other", "scanOther" end
      print(("   %d. %s  -  %s, %s"):format(id, name, kind, on(key)))
    end
  end
  if n == 0 then print("   none") end
  print("   Say " .. on("scanSay") .. ", Yell " .. on("scanYell") .. ", Whispers " .. on("scanWhisper"))
end

-- ------------------------------------------------------------------ events
local f = CreateFrame("Frame")
PP.frame = f
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGIN")

local CHAT = { "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_WHISPER", "CHAT_MSG_CHANNEL", "CHAT_MSG_PARTY",
  "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER" }

f:SetScript("OnEvent", function(_, event, ...)
  if event == "ADDON_LOADED" then
    if ... ~= ADDON then return end
    PortalProDB = PortalProDB or {}
    PortalProChar = PortalProChar or {}
    copyDefaults(PortalProDB, DEFAULTS)
    -- the old fixed advert becomes the smart one (a custom advert is left alone)
    if PortalProDB.messages and PortalProDB.messages.ad == "WTS portals to {cities}! I'm at {where}, whisper me your city." then
      PortalProDB.messages.ad = nil
    end
    copyDefaults(PortalProDB.messages, PP.DEFAULT_MESSAGES)
    PP.db, PP.char = PortalProDB, PortalProChar
    PP.db.starBlocked = PP.db.starBlocked or PP.db.autoStarBlocked
    -- 1.0.x shipped a 90s payment timeout; move untouched settings to the longer default
    if not PP.db.payTimeoutV2 then
      if PP.db.payTimeout == 90 then PP.db.payTimeout = 180 end
      PP.db.payTimeoutV2 = true
    end
    P.SetExtraAliases(PP.db.aliases)
    return
  end
  if event == "PLAYER_LOGIN" then
    for _, e in ipairs(CHAT) do f:RegisterEvent(e) end
    f:RegisterEvent("CHAT_MSG_WHISPER_INFORM")
    -- optional: hide PortalPro's own automatic whispers from the chat window
    local addFilter = ChatFrame_AddMessageEventFilter or (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter)
    if addFilter then
      addFilter("CHAT_MSG_WHISPER_INFORM", function(_, _, msg)
        msg = readable(msg)
        local sent = msg and PP.autoSent and PP.autoSent[msg]
        if PP.db.hideAutoWhispers and sent and GetTime() - sent < 30 then return true end
      end)
    end
    for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "TRADE_SHOW", "TRADE_MONEY_CHANGED", "TRADE_ACCEPT_UPDATE",
      "UI_INFO_MESSAGE", "UNIT_SPELLCAST_SUCCEEDED", "SPELLS_CHANGED", "PLAYER_REGEN_ENABLED", "CHAT_MSG_SYSTEM",
      "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN",
      "ZONE_CHANGED", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED_INDOORS", "BAG_UPDATE_DELAYED", "PLAYER_ENTERING_WORLD" }) do
      f:RegisterEvent(e)
    end
    PP.enabled = PP.db.startOn and true or false
    C_Timer.NewTicker(1, tick)
    if PP.InitUI then PP.InitUI() end
    PP.Print("v" .. PP.VERSION .. " loaded. |cffffffff/pp|r opens the window. Currently " ..
      (PP.enabled and "|cff40ff40ON|r" or "|cffff6060OFF|r") .. ".")
    return
  end
  if event == "CHAT_MSG_CHANNEL" then
    local msg, author, _, channelName, _, _, zoneChannelID, _, _, _, _, guid = ...
    PP.lastChannel = readable(channelName)
    PP.OnChat(event, msg, author, zoneChannelID, guid)
    PP.lastChannel = nil
  elseif event == "CHAT_MSG_WHISPER_INFORM" then
    -- a whisper I sent: only for the conversation view, never a request
    local msg, target = ...
    PP.AddWhisper(target, msg, true)
  elseif event:find("^CHAT_MSG_") and event ~= "CHAT_MSG_SYSTEM" then
    if event == "CHAT_MSG_WHISPER" then
      local msg, author, _, _, _, _, _, _, _, _, _, guid = ...
      PP.AddWhisper(author, msg, false, readable(guid))
    end
    local msg, author, _, _, _, _, _, _, _, _, _, guid = ...
    PP.OnChat(event, msg, author, nil, guid)
  elseif event == "CHAT_MSG_SYSTEM" then
    PP.OnSystem((...))
  elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
    PP.OnBlocked(...)
  elseif event == "GROUP_ROSTER_UPDATE" then
    PP.OnRoster()
  elseif event == "TRADE_SHOW" then
    PP.OnTradeShow()
  elseif event == "TRADE_MONEY_CHANGED" or event == "TRADE_ACCEPT_UPDATE" then
    PP.OnTradeMoney()
  elseif event == "UI_INFO_MESSAGE" then
    local _, msg = ...
    if readable(msg) and msg == ERR_TRADE_COMPLETE then PP.OnTradeComplete() end
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    local unit, _, spellID = ...
    if unit == "player" then PP.OnSpell(spellID) end
  elseif event == "SPELLS_CHANGED" then
    PP.ResetSpells()
    PP.Refresh()
  else
    PP.Refresh()
  end
end)

-- ------------------------------------------------------------------ slash
SLASH_PORTALPRO1, SLASH_PORTALPRO2 = "/pp", "/portalpro"
SlashCmdList.PORTALPRO = function(input)
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = cmd:lower()
  if cmd == "on" then PP.SetEnabled(true)
  elseif cmd == "off" then PP.SetEnabled(false)
  elseif cmd == "toggle" then PP.SetEnabled(not PP.enabled)
  elseif cmd == "ad" then PP.Advertise()
  elseif cmd == "test" then
    -- same filters as live chat (blocked words, always-a-request phrases), heard in Trade
    local req, why = P.Request(rest, { whisper = false, block = PP.db.block, triggers = PP.db.triggers })
    if not req then PP.Print("Not a request: " .. tostring(why)) return end
    local d = PP.Decide(req, "trade", nil, "Tester")
    PP.Print(("dest=%s from=%s -> %s (%s)"):format(tostring(req.dest), tostring(req.from), d.act, tostring(d.reason)))
  elseif cmd == "channels" then PP.ListChannels()
  elseif cmd == "ban" and rest ~= "" then PP.Ban(rest, "manual")
  elseif cmd == "debug" then PP.db.debug = not PP.db.debug; PP.Print("debug " .. tostring(PP.db.debug))
  elseif cmd == "help" then
    PP.Print("/pp - window | on | off | toggle | ad (advertise in Trade) | channels | test <message> | ban <name>")
  else
    if PP.ToggleUI then PP.ToggleUI() end
  end
end
