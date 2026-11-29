-- PortalPro window: queue with one-click portal/trade buttons, activity log, stats, settings.
local ADDON, ns = ...
local PP = ns.PP
local P = ns.Parse

-- ------------------------------------------------------------------ look
local C = {
  bg      = { 0.06, 0.065, 0.085, 0.97 },
  panel   = { 0.10, 0.105, 0.135, 1 },
  row     = { 0.12, 0.125, 0.16, 1 },
  rowHi   = { 0.15, 0.16, 0.21, 1 },
  border  = { 0.20, 0.22, 0.30, 1 },
  accent  = { 0.48, 0.62, 1.00, 1 },
  btn     = { 0.16, 0.17, 0.22, 1 },
  btnHi   = { 0.22, 0.25, 0.34, 1 },
  on      = { 0.22, 0.62, 0.34, 1 },
  off     = { 0.55, 0.20, 0.22, 1 },
}
local HEX = {
  accent = "ff7a9eff", muted = "ff8a8fa3", good = "ff5fd38a", warn = "ffffb347", bad = "ffff6b6b",
  info = "ff6fc3ff", text = "ffe8eaf2", gold = "ffffd75e",
}
local function col(name, s) return "|c" .. HEX[name] .. s .. "|r" end

local BACKDROP = { bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 }
local function skin(f, bg, border)
  f:SetBackdrop(BACKDROP)
  f:SetBackdropColor(unpack(bg))
  f:SetBackdropBorderColor(unpack(border or C.border))
end

local function font(parent, template, size)
  local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
  if size then
    local path, _, flags = fs:GetFont()
    if path then fs:SetFont(path, size, flags) end
  end
  fs:SetJustifyH("LEFT")
  return fs
end

local function classHex(class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c then return c.colorStr or string.format("ff%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255) end
  return HEX.text
end
local function nameText(name, class) return "|c" .. classHex(class) .. PP.Display(name) .. "|r" end

local function tooltip(owner, title, lines)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:SetText(title, 1, 1, 1)
  for _, l in ipairs(lines or {}) do GameTooltip:AddLine(l, 0.8, 0.82, 0.9, true) end
  GameTooltip:Show()
end
local function hideTip() GameTooltip:Hide() end

local function Button(parent, text, w, h, template, name)
  local b = CreateFrame("Button", name, parent, template and (template .. ",BackdropTemplate") or "BackdropTemplate")
  b:SetSize(w, h)
  skin(b, C.btn)
  b.label = font(b, "GameFontHighlightSmall")
  b.label:SetPoint("CENTER")
  b.label:SetJustifyH("CENTER")
  b.label:SetText(text or "")
  b:SetScript("OnEnter", function(self)
    if self:IsEnabled() then self:SetBackdropColor(unpack(self.hiColor or C.btnHi)) end
    self:SetBackdropBorderColor(unpack(C.accent))
    if self.tip then tooltip(self, self.tip[1], { select(2, unpack(self.tip)) }) end
  end)
  b:SetScript("OnLeave", function(self)
    self:SetBackdropColor(unpack(self.baseColor or C.btn))
    self:SetBackdropBorderColor(unpack(C.border))
    hideTip()
  end)
  hooksecurefunc(b, "SetEnabled", function(self, on)
    self:SetAlpha(on and 1 or 0.35)
  end)
  return b
end

local function IconButton(parent, size, template, name)
  local b = Button(parent, "", size, size, template, name)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetPoint("TOPLEFT", 2, -2)
  b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b.count = font(b, "NumberFontNormalSmall")
  b.count:SetPoint("BOTTOMRIGHT", -1, 2)
  b.count:SetJustifyH("RIGHT")
  return b
end

local function Combat() return InCombatLockdown and InCombatLockdown() end

-- ------------------------------------------------------------------ widgets for settings
local function Check(parent, label, key, tip, onChange)
  local b = CreateFrame("CheckButton", nil, parent, "BackdropTemplate")
  b:SetSize(14, 14)
  skin(b, C.panel)
  b:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
  local ct = b:GetCheckedTexture()
  ct:ClearAllPoints(); ct:SetPoint("CENTER"); ct:SetSize(20, 20)
  b.text = font(b, "GameFontHighlightSmall")
  b.text:SetPoint("LEFT", b, "RIGHT", 6, 0)
  b.text:SetText(label)
  b:SetHitRectInsets(0, -(b.text:GetStringWidth() + 8), -2, -2)
  b:SetScript("OnClick", function(self)
    PP.db[key] = self:GetChecked() and true or false
    if onChange then onChange(PP.db[key]) end
    PP.Refresh()
  end)
  b:SetScript("OnEnter", function(self) self:SetBackdropBorderColor(unpack(C.accent)); if tip then tooltip(self, label, { tip }) end end)
  b:SetScript("OnLeave", function(self) self:SetBackdropBorderColor(unpack(C.border)); hideTip() end)
  b.Sync = function() b:SetChecked(PP.db[key] and true or false) end
  return b
end

local function Cycle(parent, label, key, options, tip, w)
  -- options: { {value, text}, ... }
  local b = Button(parent, "", w or 190, 18)
  b.label:ClearAllPoints(); b.label:SetPoint("LEFT", 6, 0)
  b.Sync = function()
    for _, o in ipairs(options) do
      if PP.db[key] == o[1] then b.label:SetText(label .. ": " .. col("accent", o[2])) end
    end
  end
  b:SetScript("OnClick", function()
    local idx = 1
    for i, o in ipairs(options) do if PP.db[key] == o[1] then idx = i end end
    PP.db[key] = options[idx % #options + 1][1]
    b.Sync()
    PP.Refresh()
  end)
  b.tip = { label, tip }
  return b
end

local function NumberBox(parent, label, key, tip, min, max, scale)
  scale = scale or 1
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(190, 20)
  local t = font(f, "GameFontHighlightSmall")
  t:SetPoint("LEFT")
  t:SetText(label)
  local e = CreateFrame("EditBox", nil, f, "BackdropTemplate")
  skin(e, C.panel)
  e:SetSize(48, 18)
  e:SetPoint("RIGHT")
  e:SetFontObject(ChatFontNormal)
  e:SetJustifyH("CENTER")
  e:SetAutoFocus(false)
  e:SetNumeric(true)
  e:SetMaxLetters(5)
  local function save()
    local v = tonumber(e:GetText())
    if v then PP.db[key] = math.max(min or 0, math.min(max or 99999, v)) * scale end
    e:SetText(tostring(math.floor(PP.db[key] / scale)))
    PP.Refresh()
    e:ClearFocus()
  end
  e:SetScript("OnEnterPressed", save)
  e:SetScript("OnEditFocusLost", save)
  e:SetScript("OnEscapePressed", function(self) self:SetText(tostring(math.floor(PP.db[key] / scale))); self:ClearFocus() end)
  e:SetScript("OnEnter", function(self) if tip then tooltip(self, label, { tip }) end end)
  e:SetScript("OnLeave", hideTip)
  f.Sync = function() if not e:HasFocus() then e:SetText(tostring(math.floor((PP.db[key] or 0) / scale))) end end
  return f
end

local function TextBox(parent, label, key, tip, width)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(190, 20)
  local t = font(f, "GameFontHighlightSmall")
  t:SetPoint("LEFT")
  t:SetText(label)
  local e = CreateFrame("EditBox", nil, f, "BackdropTemplate")
  skin(e, C.panel)
  e:SetSize(width or 80, 18)
  e:SetPoint("RIGHT")
  e:SetFontObject(ChatFontNormal)
  e:SetJustifyH("CENTER")
  e:SetAutoFocus(false)
  e:SetMaxLetters(24)
  local function save()
    local v = (e:GetText() or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if v ~= "" then PP.db[key] = v end
    e:SetText(PP.db[key] or "")
    PP.Refresh()
    e:ClearFocus()
  end
  e:SetScript("OnEnterPressed", save)
  e:SetScript("OnEditFocusLost", save)
  e:SetScript("OnEscapePressed", function(self) self:SetText(PP.db[key] or ""); self:ClearFocus() end)
  e:SetScript("OnEnter", function(self) if tip then tooltip(self, label, { tip }) end end)
  e:SetScript("OnLeave", hideTip)
  f.Sync = function() if not e:HasFocus() then e:SetText(PP.db[key] or "") end end
  return f
end

local function Heading(parent, text)
  local h = font(parent, "GameFontNormal")
  h:SetText(col("accent", text))
  return h
end

local function MultiBox(parent, w, h)
  local holder = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  holder:SetSize(w, h)
  skin(holder, C.panel)
  local sf = CreateFrame("ScrollFrame", nil, holder, "UIPanelScrollFrameTemplate")
  sf:SetPoint("TOPLEFT", 6, -6)
  sf:SetPoint("BOTTOMRIGHT", -26, 6)
  local e = CreateFrame("EditBox", nil, sf)
  e:SetMultiLine(true)
  e:SetAutoFocus(false)
  e:SetFontObject(ChatFontNormal)
  e:SetWidth(w - 36)
  e:SetHeight(h - 12)
  e:SetScript("OnEscapePressed", e.ClearFocus)
  sf:SetScrollChild(e)
  holder:EnableMouse(true)
  holder:SetScript("OnMouseDown", function() e:SetFocus() end)
  holder.edit = e
  return holder
end

-- ------------------------------------------------------------------ main frame
local UI = {}
PP.UI = UI
local W, H = 660, 470

local function savePos(f)
  local point, _, rel, x, y = f:GetPoint(1)
  PP.char.pos = { point, rel, x, y }
end

function UI.Build()
  local f = CreateFrame("Frame", "PortalProFrame", UIParent, "BackdropTemplate")
  UI.frame = f
  f:SetSize(W, H)
  f:SetFrameStrata("HIGH")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) if not Combat() then self:StartMoving() end end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePos(self) end)
  skin(f, C.bg, { 0.25, 0.28, 0.40, 1 })
  local pos = PP.char.pos
  if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else f:SetPoint("CENTER", 0, 60) end
  f:SetScale(PP.db.scale or 1)
  f:Hide()

  -- header
  local head = CreateFrame("Frame", nil, f, "BackdropTemplate")
  head:SetPoint("TOPLEFT", 1, -1)
  head:SetPoint("TOPRIGHT", -1, -1)
  head:SetHeight(40)
  skin(head, { 0.09, 0.10, 0.14, 1 }, { 0, 0, 0, 0 })
  local icon = head:CreateTexture(nil, "ARTWORK")
  icon:SetSize(26, 26)
  icon:SetPoint("LEFT", 10, 0)
  icon:SetTexture(UnitFactionGroup("player") == "Alliance" and "Interface\\Icons\\Spell_Arcane_PortalStormwind"
    or "Interface\\Icons\\Spell_Arcane_PortalOrgrimmar")
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  local title = font(head, "GameFontNormalLarge")
  title:SetPoint("LEFT", icon, "RIGHT", 8, 6)
  title:SetText(col("accent", "Portal") .. col("text", "Pro"))
  UI.sub = font(head, "GameFontHighlightSmall")
  UI.sub:SetPoint("LEFT", icon, "RIGHT", 8, -9)

  local close = Button(head, "x", 22, 22)
  close:SetPoint("RIGHT", -9, 0)
  close:SetScript("OnClick", function() UI.Toggle(false) end)

  local power = Button(head, "", 82, 24)
  power:SetPoint("RIGHT", close, "LEFT", -8, 0)
  power:SetScript("OnClick", function() PP.SetEnabled(not PP.enabled) end)
  power.tip = { "Turn PortalPro on or off", "Off: nothing is read or invited. Right click the minimap button does the same." }
  UI.power = power

  local dry = font(head, "GameFontHighlightSmall")
  dry:SetPoint("RIGHT", power, "LEFT", -10, 0)
  UI.dryText = dry

  -- tabs
  UI.tabs, UI.panels = {}, {}
  local names = { "Queue", "Whispers", "Activity", "Stats", "Setup" }
  local tw = math.floor((W - 20 - 4 * (#names - 1)) / #names)
  local x = 10
  for i, n in ipairs(names) do
    local tb = Button(f, n, tw, 22)
    tb:SetPoint("TOPLEFT", x, -48)
    x = x + tw + 4
    tb.name = n
    tb:SetScript("OnClick", function() UI.Select(i) end)
    UI.tabs[i] = tb
    local p = CreateFrame("Frame", nil, f)
    p:SetPoint("TOPLEFT", 10, -78)
    p:SetPoint("BOTTOMRIGHT", -10, 30)
    p:Hide()
    UI.panels[i] = p
  end

  -- footer: its own strip under a divider, so no page can run into it
  local strip = f:CreateTexture(nil, "ARTWORK")
  strip:SetColorTexture(unpack(C.border))
  strip:SetPoint("BOTTOMLEFT", 1, 26)
  strip:SetPoint("BOTTOMRIGHT", -1, 26)
  strip:SetHeight(1)
  UI.footer = font(f, "GameFontHighlightSmall")
  UI.footer:SetPoint("BOTTOMLEFT", 12, 10)
  UI.footer:SetPoint("BOTTOMRIGHT", -12, 10)

  UI.BuildQueue(UI.panels[1])
  UI.BuildWhispers(UI.panels[2])
  UI.BuildActivity(UI.panels[3])
  UI.BuildStats(UI.panels[4])
  UI.BuildSetup(UI.panels[5])
  -- older versions had Settings / Messages / Filters as tabs 5-7
  local tab = PP.db.tab or 1
  if tab > #names then
    PP.db.setupPage = (tab == 6 and 6) or (tab == 7 and 7) or PP.db.setupPage
    tab = 5
  end
  UI.Select(tab)
end

function UI.Select(i)
  if Combat() and (i == 1 or PP.db.tab == 1) and UI.frame:IsShown() then
    PP.Print("Can't switch away from the queue in combat.")
    return
  end
  PP.db.tab = i
  for j, p in ipairs(UI.panels) do
    p:SetShown(j == i)
    local tb = UI.tabs[j]
    tb.baseColor = (j == i) and { 0.20, 0.25, 0.42, 1 } or C.btn
    tb:SetBackdropColor(unpack(tb.baseColor))
    tb.label:SetText(j == i and col("text", tb.name) or col("muted", tb.name))
  end
  PP.Refresh()
end

function UI.Toggle(show)
  if Combat() then PP.Print("Can't open or close the window in combat.") return end
  if show == nil then show = not UI.frame:IsShown() end
  UI.frame:SetShown(show)
  if show then PP.Refresh() end
end
PP.ToggleUI = function() UI.Toggle() end

-- ------------------------------------------------------------------ queue
local ROWS = 6
function UI.BuildQueue(p)
  -- quick cast bar: one secure button per portal the mage knows
  local bar = CreateFrame("Frame", nil, p, "BackdropTemplate")
  bar:SetPoint("TOPLEFT")
  bar:SetPoint("TOPRIGHT")
  bar:SetHeight(42)
  skin(bar, C.panel)
  local lbl = font(bar, "GameFontHighlightSmall")
  lbl:SetPoint("LEFT", 10, 0)
  lbl:SetText(col("muted", "Cast"))
  UI.quick = {}
  for i = 1, #P.ORDER do
    local b = IconButton(bar, 32, "SecureActionButtonTemplate", "PortalProQuick" .. i)
    b:SetPoint("LEFT", 44 + (i - 1) * 38, 0)
    b:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
    b:SetAttribute("useOnKeyDown", false)
    b.timer = font(b, "GameFontHighlightSmall")
    b.timer:SetPoint("CENTER")
    b.timer:SetJustifyH("CENTER")
    b:HookScript("OnEnter", function(self)
      if self.key then
        tooltip(self, PP.SpellName(PP.PortalID(self.key)) or PP.CityName(self.key),
          { "Click to cast." .. (PP.db.markStar and " Puts a star on you too." or "") })
      end
    end)
    b:Hide()
    UI.quick[i] = b
  end
  local ad = Button(bar, "Advertise", 82, 24)
  ad:SetPoint("RIGHT", -10, 0)
  ad:SetScript("OnClick", function() PP.Advertise(); PP.Refresh() end)
  ad.tip = { "Post your advert in Trade", "Edit the text in Messages. Please don't spam: once every few minutes." }
  UI.adBtn = ad
  -- raid markers are protected here: only a secure click can put the star on you
  local star = Button(bar, "", 26, 24, "SecureActionButtonTemplate", "PortalProStar")
  star:SetPoint("RIGHT", ad, "LEFT", -8, 0)
  star:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
  star:SetAttribute("useOnKeyDown", false)
  star:SetAttribute("type", "macro")
  star:SetAttribute("macrotext", "/tm [@player] !1")
  star.icon = star:CreateTexture(nil, "ARTWORK")
  star.icon:SetPoint("TOPLEFT", 4, -4)
  star.icon:SetPoint("BOTTOMRIGHT", -4, 4)
  star.icon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_1")
  star.tip = { "Star on me", "Puts the star raid marker on you (needs a group). The portal, quick-cast and trade buttons do this too." }
  UI.starBtn = star
  UI.runes = font(bar, "GameFontHighlightSmall")
  UI.runes:SetPoint("RIGHT", star, "LEFT", -12, 0)
  UI.runes:SetJustifyH("RIGHT")

  UI.rows = {}
  for i = 1, ROWS do
    local r = CreateFrame("Frame", nil, p, "BackdropTemplate")
    r:SetPoint("TOPLEFT", 0, -50 - (i - 1) * 50)
    r:SetPoint("TOPRIGHT", 0, -50 - (i - 1) * 50)
    r:SetHeight(46)
    skin(r, C.row)
    r.stripe = r:CreateTexture(nil, "ARTWORK")
    r.stripe:SetPoint("TOPLEFT", 1, -1)
    r.stripe:SetPoint("BOTTOMLEFT", 1, 1)
    r.stripe:SetWidth(3)
    r.stripe:SetColorTexture(1, 1, 1, 1)
    r.name = font(r, "GameFontNormal")
    r.name:SetPoint("TOPLEFT", 12, -8)
    r.name:SetWidth(190)
    r.name:SetWordWrap(false)
    r.info = font(r, "GameFontHighlightSmall")
    r.info:SetPoint("TOPLEFT", 12, -27)
    r.info:SetWidth(245)
    r.info:SetWordWrap(false)

    -- destination: click to cycle through your portals
    r.dest = Button(r, "", 106, 22)
    r.dest:SetPoint("LEFT", 264, 0)
    r.dest:SetScript("OnClick", function(self, mouse)
      local t = r.ticket
      if not t then return end
      local mine = PP.MyPortals()
      if #mine == 0 then return end
      local idx = 0
      for j, k in ipairs(mine) do if k == t.dest then idx = j end end
      idx = (mouse == "RightButton") and (idx - 2) % #mine + 1 or idx % #mine + 1
      PP.SetDest(t, mine[idx])
    end)
    r.dest:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.dest.tip = { "Destination", "Click to change (right click goes back). The join whisper is sent again." }

    r.status = font(r, "GameFontHighlightSmall")
    r.status:SetPoint("LEFT", r.dest, "RIGHT", 10, 0)
    r.status:SetWidth(80)

    -- lowball offer waiting for you: approve (invite at their price); x declines
    r.approve = Button(r, "", 84, 30)
    r.approve:SetPoint("LEFT", r.dest, "RIGHT", 4, 0)
    r.approve.baseColor = { 0.18, 0.42, 0.26, 1 }
    r.approve:SetBackdropColor(unpack(r.approve.baseColor))
    r.approve.hiColor = { 0.24, 0.55, 0.34, 1 }
    r.approve:SetScript("OnClick", function() if r.ticket then PP.ApproveOffer(r.ticket) end end)
    r.approve.tip = { "Approve offer", "Invite them at the price they offered. The x declines; the ... menu can decline with a whisper." }
    r.approve:Hide()

    -- secure buttons: removing a group member is protected, so the click runs /uninvite itself
    local function closeAfterClick()
      local t = r.ticket
      if not t then return end
      local outcome = ((t.paid or 0) > 0 and "paid") or t.removeOutcome or (t.travelled and "unpaid") or "cancelled"
      PP.Close(t, outcome)
    end
    r.ban = Button(r, "Ban", 34, 22, "SecureActionButtonTemplate", "PortalProBan" .. i)
    r.ban:SetPoint("RIGHT", -8, 0)
    r.ban:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
    r.ban:SetAttribute("useOnKeyDown", false)
    r.ban:SetScript("PreClick", function(_, _, down)
      if not down and r.ticket then PP.Ban(r.ticket.author, "from queue") end
    end)
    r.ban:SetScript("PostClick", function(_, _, down) if not down then closeAfterClick() end end)
    r.ban.tip = { "Ban", "Never invite this player again and remove them." }
    r.kick = Button(r, "x", 22, 22, "SecureActionButtonTemplate", "PortalProKick" .. i)
    r.kick:SetPoint("RIGHT", r.ban, "LEFT", -4, 0)
    r.kick:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
    r.kick:SetAttribute("useOnKeyDown", false)
    r.kick:SetScript("PostClick", function(_, _, down) if not down then closeAfterClick() end end)
    r.kick.tip = { "Remove", "Drop this customer, and remove them from the group if they joined." }
    r.tell = Button(r, "...", 22, 22)
    r.tell:SetPoint("RIGHT", r.kick, "LEFT", -4, 0)
    r.tell:SetScript("OnClick", function(self) if r.ticket then UI.TicketMenu(self, r.ticket) end end)
    r.tell.tip = { "Whisper & price", "Thank them, quick whispers, or change what you charge them." }

    r.trade = IconButton(r, 32, "SecureActionButtonTemplate", "PortalProTrade" .. i)
    r.trade:SetPoint("RIGHT", r.tell, "LEFT", -8, 0)
    r.trade:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
    r.trade:SetAttribute("useOnKeyDown", false)
    r.trade.icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_02")
    r.trade:HookScript("OnEnter", function(self) tooltip(self, "Target & trade", { "Targets the customer and opens a trade." }) end)

    r.portal = IconButton(r, 32, "SecureActionButtonTemplate", "PortalProPortal" .. i)
    r.portal:SetPoint("RIGHT", r.trade, "LEFT", -6, 0)
    r.portal:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
    r.portal:SetAttribute("useOnKeyDown", false)
    r.portal:HookScript("OnEnter", function(self)
      local t = r.ticket
      if t and t.dest then
        tooltip(self, PP.SpellName(PP.PortalID(t.dest)) or "Portal", { PP.Locked(t)
          and ("Locked until they pay " .. PP.MoneyPlain(PP.Owed(t)) .. ". The quick-cast buttons at the top still work.")
          or "Click to cast." })
      end
    end)
    r:Hide()
    UI.rows[i] = r
  end
  UI.empty = font(p, "GameFontHighlight")
  UI.empty:SetPoint("CENTER", 0, -10)
  UI.empty:SetJustifyH("CENTER")
  UI.more = font(p, "GameFontHighlightSmall")
  UI.more:SetPoint("BOTTOMRIGHT", -4, 0)
  UI.more:SetJustifyH("RIGHT")
end

local function setPortal(b, key)
  local id = key and PP.PortalID(key)
  local name = id and PP.SpellName(id)
  if not id then
    b:SetAttribute("type", nil)
    b:SetAttribute("macrotext", nil)
    b:SetAttribute("spell", nil)
    b.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
    b:SetEnabled(false)
    return
  end
  if name then
    b:SetAttribute("type", "macro")
    b:SetAttribute("macrotext", "/cast " .. name .. (PP.db.markStar and "\n/tm [@player] !1" or ""))
  else
    b:SetAttribute("type", "spell")
    b:SetAttribute("spell", id)
  end
  b.icon:SetTexture(PP.SpellIcon(id) or "Interface\\Icons\\Spell_Arcane_PortalOrgrimmar")
  b:SetEnabled(true)
end

-- ------------------------------------------------------------------ popup menu
-- items: { text = , fn = , title = true (header), disabled = true }
function UI.Menu(anchor, items)
  local m = UI.menu
  if not m then
    m = CreateFrame("Frame", "PortalProMenu", UIParent, "BackdropTemplate")
    skin(m, { 0.08, 0.085, 0.11, 0.98 }, C.accent)
    m:SetFrameStrata("FULLSCREEN_DIALOG")
    m:SetClampedToScreen(true)
    m.items = {}
    -- a click anywhere else closes the menu
    m.catcher = CreateFrame("Button", nil, UIParent)
    m.catcher:SetAllPoints(UIParent)
    m.catcher:SetFrameStrata("FULLSCREEN")
    m.catcher:RegisterForClicks("AnyUp")
    m.catcher:SetScript("OnClick", function() m:Hide() end)
    m.catcher:Hide()
    m:SetScript("OnHide", function() m.catcher:Hide() end)
    UI.menu = m
  end
  for _, b in ipairs(m.items) do b:Hide() end
  local w = 230
  for i, it in ipairs(items) do
    local b = m.items[i]
    if not b then
      b = Button(m, "", w - 8, 20)
      b.label:ClearAllPoints()
      b.label:SetPoint("LEFT", 8, 0)
      b:SetScript("OnClick", function(self)
        m:Hide()
        if self.fn then self.fn() end
      end)
      m.items[i] = b
    end
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 21)
    b.fn = (not it.title and not it.disabled) and it.fn or nil
    b.label:SetText(it.title and col("accent", it.text) or (it.disabled and col("muted", it.text) or it.text))
    b.baseColor = it.title and { 0.08, 0.085, 0.11, 0 } or C.btn
    b:SetBackdropColor(unpack(b.baseColor))
    b:SetEnabled(not it.title and not it.disabled)
    if it.title then b:SetAlpha(1) end
    b:Show()
  end
  m:SetSize(w, #items * 21 + 7)
  m:ClearAllPoints()
  m:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -2)
  m.catcher:Show()
  m:Show()
  return m
end

StaticPopupDialogs.PORTALPRO_PRICE = {
  text = "What to charge %s?\n(e.g. 40s, 1g 20s, 1.5g)",
  button1 = ACCEPT or "Accept", button2 = CANCEL or "Cancel",
  hasEditBox = true, maxLetters = 12,
  OnShow = function(self)
    local eb = self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox())
    if eb then eb:SetText(""); eb:SetFocus() end
  end,
  OnAccept = function(self, t)
    local eb = self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox())
    local c = PP.ParseMoney(eb and eb:GetText())
    if c and t then PP.SetPrice(t, c) else PP.Print("Couldn't read that amount. Try 40s or 1g 20s.") end
  end,
  EditBoxOnEnterPressed = function(self)
    local p = self:GetParent()
    StaticPopupDialogs.PORTALPRO_PRICE.OnAccept(p, p.data)
    p:Hide()
  end,
  EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
  timeout = 0, whileDead = true, hideOnEscape = true,
}

-- the "..." menu on a queue row
function UI.TicketMenu(anchor, t)
  local items = { { text = PP.Display(t.author), title = true } }
  local function add(text, fn, disabled) items[#items + 1] = { text = text, fn = fn, disabled = disabled } end
  if t.state == "waiting" then
    add("Invite now (skip the line)", function()
      local ok, why = PP.RoomForOne()
      if not ok then PP.Print("Can't invite: " .. why) return end
      PP.Invite(t); PP.Refresh()
    end)
  end
  add("Thank you", function() PP.Thank(t) end)
  add("Portal is up", function() PP.Whisper(t, "portalUp") end, not t.dest)
  add("Where I am / how it works", function() PP.Whisper(t, PP.JoinMessage(t)) end, not t.dest)
  add("Remind them to pay", function() PP.Whisper(t, "payReminder") end, PP.Owed(t) == 0)
  if t.state == "offer" then
    items[#items + 1] = { text = "Offers " .. PP.MoneyPlain(t.offer or 0), title = true }
    add("Approve: invite at " .. PP.MoneyPlain(t.offer or 0), function() PP.ApproveOffer(t) end)
    add("Decline, tell them the price", function() PP.DeclineOffer(t, true) end)
    add("Decline quietly", function() PP.DeclineOffer(t, false) end)
  end
  add("Open a whisper...", function()
    local tell = ChatFrame_SendTell or (ChatFrameUtil and ChatFrameUtil.SendTell)
    if tell then tell(t.author) end
  end)
  local price = PP.Price(t)
  items[#items + 1] = { text = "Price: " .. (price > 0 and PP.MoneyPlain(price) or "free / tips") ..
    ((t.paid or 0) > 0 and ("  (paid " .. PP.MoneyPlain(t.paid) .. ")") or "") .. (t.price and "  - deal" or ""), title = true }
  local paid = t.paid or 0
  add("Accept what they paid (" .. PP.MoneyPlain(paid) .. ")", function() PP.SetPrice(t, paid) end,
    not (paid > 0 and PP.Owed(t) > 0))
  local base = PP.db.price or 0
  if base > 0 then
    local function silver(c) return math.floor(c / 100 + 0.5) * 100 end
    add("Charge 75% (" .. PP.MoneyPlain(silver(base * 0.75)) .. ")", function() PP.SetPrice(t, silver(base * 0.75)) end)
    add("Charge half (" .. PP.MoneyPlain(silver(base * 0.5)) .. ")", function() PP.SetPrice(t, silver(base * 0.5)) end)
  end
  add("Custom price...", function() StaticPopup_Show("PORTALPRO_PRICE", PP.Display(t.author), nil, t) end)
  add("Free this time", function() PP.SetPrice(t, 0) end, price == 0)
  if t.price then add("Back to normal price (" .. PP.MoneyPlain(base) .. ")", function() PP.ClearPrice(t) end) end
  return UI.Menu(anchor, items)
end

local STATUS = {
  asking = { "Asked where", "info" }, invited = { "Invited", "warn" }, joined = { "In group", "good" },
  waiting = { "In line", "info" },
}

function UI.RefreshQueue()
  if Combat() then UI.dirty = true return end
  UI.dirty = false
  local mine = PP.MyPortals()
  for i, b in ipairs(UI.quick) do
    local k = mine[i]
    b.key = k
    if k then setPortal(b, k); b:Show() else b:Hide() end
  end
  local runes = PP.Runes()
  UI.runes:SetText((runes < (PP.db.minRunes or 0) and col("bad", runes) or col("text", runes)) .. col("muted", " runes"))

  local list = PP.tickets
  for i, r in ipairs(UI.rows) do
    local t = list[i]
    r.ticket = t
    if t then
      local cc = RAID_CLASS_COLORS and t.class and RAID_CLASS_COLORS[t.class]
      if cc then r.stripe:SetVertexColor(cc.r, cc.g, cc.b) else r.stripe:SetVertexColor(0.5, 0.5, 0.6) end
      r.name:SetText(nameText(t.author, t.class))
      setPortal(r.portal, (not PP.Locked(t)) and t.dest or nil)
      if PP.Locked(t) and t.dest then
        r.portal.icon:SetTexture(PP.SpellIcon(PP.PortalID(t.dest)) or "Interface\\Icons\\INV_Misc_QuestionMark")
        r.portal.icon:SetDesaturated(true)
      else
        r.portal.icon:SetDesaturated(false)
      end
      local u = PP.UnitFor(t)
      if u then
        r.trade:SetAttribute("type", "macro")
        r.trade:SetAttribute("macrotext", (PP.db.markStar and "/tm [@player] !1\n" or "") ..
          "/target [@" .. u .. "]\n/trade")
        r.trade:SetEnabled(true)
      else
        r.trade:SetAttribute("type", nil)
        r.trade:SetEnabled(false)
      end
      r.dest:SetEnabled(#mine > 0)
      if t.state == "offer" then
        r.approve.label:SetText("|cffffffffApprove|r\n" .. col("gold", PP.MoneyPlain(t.offer or 0)))
        r.approve:Show()
      else
        r.approve:Hide()
      end
      -- x and Ban run /uninvite through the secure click when the customer is in the group
      for _, b in ipairs({ r.kick, r.ban }) do
        if u then
          b:SetAttribute("type", "macro")
          b:SetAttribute("macrotext", "/uninvite " .. t.author)
        else
          b:SetAttribute("type", nil)
          b:SetAttribute("macrotext", nil)
        end
      end
      r.kick.baseColor = t.removeFlag and { 0.62, 0.16, 0.18, 1 } or nil
      r.kick:SetBackdropColor(unpack(r.kick.baseColor or C.btn))
      r:SetBackdropBorderColor(unpack(t.removeFlag and { 0.85, 0.25, 0.28, 1 } or C.border))
      r:Show()
    else
      r:Hide()
    end
  end
  UI.TickQueue()
end

-- text that changes every second (safe in combat)
-- the game won't let addons star you, so flash the star button until you click it
function UI.TickStar()
  local b = UI.starBtn
  if not b then return end
  local idx = GetRaidTargetIndex and PP.Readable(GetRaidTargetIndex("player"))
  local need = PP.db.markStar and IsInGroup and IsInGroup() and idx ~= 1
  b.flash = need and not b.flash or false
  b.baseColor = b.flash and { 0.55, 0.45, 0.10, 1 } or nil
  b:SetBackdropColor(unpack(b.baseColor or C.btn))
  b:SetBackdropBorderColor(unpack(need and { 1, 0.82, 0.2, 1 } or C.border))
  b.tip = need and { "Click to put the star on you", "You're not starred. The game only lets you do this with a click: this button, a portal button or the trade button." }
    or { "Star on me", "Puts the star raid marker on you (needs a group). The portal, quick-cast and trade buttons do this too." }
end

function UI.TickQueue()
  if not UI.rows then return end
  UI.TickStar()
  for _, r in ipairs(UI.rows) do
    local t = r.ticket
    if t and r:IsShown() then
      local route = (t.from and (PP.CityTag(t.from) .. " > ") or "") .. (t.dest and PP.CityTag(t.dest) or "?")
      local msg = t.msg and ("\"" .. t.msg .. "\"") or ""
      r.dest.label:SetText(t.dest and col("text", PP.CityName(t.dest)) or col("warn", "Choose city"))
      local s
      local owed = PP.Owed(t)
      if t.state == "offer" then s = ""
      elseif t.state == "waiting" then s = col("info", "In line #" .. (PP.LinePos(t) or 1)) .. "\n" .. col("muted", "waited " .. PP.Ago(t.waitAt))
      elseif t.removeFlag then s = col("bad", "Remove: click x") .. "\n" .. col("muted", t.removeFlag)
      elseif owed > 0 and (t.paid or 0) > 0 then s = col("warn", "Paid " .. PP.MoneyPlain(t.paid) .. ", owes " .. PP.MoneyPlain(owed))
      elseif (t.paid or 0) > 0 then s = col("gold", "Paid " .. PP.MoneyPlain(t.paid))
      elseif t.travelled then s = col("bad", "Gone, unpaid")
      elseif owed > 0 and t.state == "joined" then s = col("warn", "Owes " .. PP.MoneyPlain(owed))
      elseif t.travelled then s = col("bad", "Gone, unpaid")
      elseif t.state == "joined" and t.near then s = col("good", "Next to you")
      elseif t.state == "joined" and t.dist and t.dist < 1e9 then s = col("good", "In group") .. col("muted", " " .. math.floor(t.dist) .. "y")
      else local st = STATUS[t.state] or { t.state, "muted" }; s = col(st[2], st[1]) end
      if t.dest and PP.active[t.dest] then
        s = s .. "\n" .. col("info", "portal up " .. math.max(0, math.floor(PP.active[t.dest] - GetTime())) .. "s")
      end
      r.status:SetText(s)
      r.info:SetText(col("muted", t.source or "") .. "  " .. col("text", PP.Ago(t.invitedAt)) .. "  " ..
        (t.from and col("info", route) .. "  " or "") .. col("muted", msg))
    end
  end
  for _, b in ipairs(UI.quick or {}) do
    local untilT = b.key and PP.active[b.key]
    b.timer:SetText(untilT and col("text", math.max(0, math.floor(untilT - GetTime()))) or "")
    b.icon:SetDesaturated(untilT ~= nil)
  end
  local n = #PP.tickets
  if n == 0 then
    local paused = PP.Paused()
    UI.empty:SetText(paused == "off" and (col("muted", "PortalPro is ") .. col("bad", "OFF") .. col("muted", ". Press ON to start."))
      or paused and col("warn", "Paused: " .. paused)
      or (col("muted", "Waiting for customers...") .. "\n" .. col("muted", "Portals: " .. PP.CityList(nil, ", "))))
  else
    UI.empty:SetText("")
  end
  UI.more:SetText(n > ROWS and col("warn", "+" .. (n - ROWS) .. " more waiting") or "")
end

-- ------------------------------------------------------------------ activity
local LOG_ROWS = 10
local VERDICT = {
  invite = { "INVITED", "good" }, skip = { "SKIPPED", "warn" }, ask = { "ASKED", "info" }, dry = { "DRY RUN", "muted" },
  offer = { "OFFER", "gold" }, wait = { "IN LINE", "info" },
}
function UI.BuildActivity(p)
  UI.logOffset, UI.logFilter = 0, "all"
  local filters = { { "all", "All" }, { "invite", "Invited" }, { "skip", "Skipped" } }
  UI.logFilterBtns = {}
  for i, fl in ipairs(filters) do
    local b = Button(p, fl[2], 70, 20)
    b:SetPoint("TOPLEFT", (i - 1) * 74, 0)
    b:SetScript("OnClick", function() UI.logFilter, UI.logOffset = fl[1], 0; UI.RefreshActivity() end)
    b.value = fl[1]
    UI.logFilterBtns[i] = b
  end
  local hint = font(p, "GameFontHighlightSmall")
  hint:SetPoint("TOPLEFT", 230, -4)
  hint:SetText(col("muted", "Every request PortalPro heard, and why it was or wasn't invited."))
  local clear = Button(p, "Clear", 60, 20)
  clear:SetPoint("TOPRIGHT")
  clear:SetScript("OnClick", function() wipe(PP.log); UI.RefreshActivity() end)

  UI.logRows = {}
  for i = 1, LOG_ROWS do
    local r = CreateFrame("Frame", nil, p, "BackdropTemplate")
    r:SetPoint("TOPLEFT", 0, -26 - (i - 1) * 32)
    r:SetPoint("TOPRIGHT", 0, -26 - (i - 1) * 32)
    r:SetHeight(30)
    skin(r, (i % 2 == 0) and C.row or C.panel, { 0, 0, 0, 0 })
    r.time = font(r, "GameFontHighlightSmall")
    r.time:SetPoint("TOPLEFT", 8, -4)
    r.time:SetWidth(40)
    r.tag = font(r, "GameFontHighlightSmall")
    r.tag:SetPoint("TOPLEFT", 50, -4)
    r.tag:SetWidth(64)
    r.name = font(r, "GameFontHighlightSmall")
    r.name:SetPoint("TOPLEFT", 116, -4)
    r.name:SetWidth(150)
    r.name:SetWordWrap(false)
    r.reason = font(r, "GameFontHighlightSmall")
    r.reason:SetPoint("TOPLEFT", 270, -4)
    r.reason:SetWidth(290)
    r.reason:SetWordWrap(false)
    r.msg = font(r, "GameFontHighlightSmall")
    r.msg:SetPoint("TOPLEFT", 116, -17)
    r.msg:SetWidth(450)
    r.msg:SetWordWrap(false)
    r.inv = Button(r, "Invite", 56, 20)
    r.inv:SetPoint("RIGHT", -6, 0)
    r.inv:SetScript("OnClick", function() if r.entry then PP.InviteFromLog(r.entry) end end)
    r.inv.tip = { "Invite anyway", "Invites them and opens a ticket, ignoring the reason it was skipped." }
    r:EnableMouse(true)
    r:SetScript("OnEnter", function(self)
      local e = self.entry
      if e then
        tooltip(self, PP.Display(e.name), { e.msg and ("\"" .. e.msg .. "\"") or "", e.reason or "",
          "|cff8a8fa3heard in " .. (e.channel or e.source or "?") .. "|r" })
      end
    end)
    r:SetScript("OnLeave", hideTip)
    UI.logRows[i] = r
  end
  p:EnableMouseWheel(true)
  p:SetScript("OnMouseWheel", function(_, d)
    UI.logOffset = math.max(0, UI.logOffset - d * 3)
    UI.RefreshActivity()
  end)
  UI.logEmpty = font(p, "GameFontHighlight")
  UI.logEmpty:SetPoint("CENTER")
  UI.logEmpty:SetJustifyH("CENTER")
end

function UI.RefreshActivity()
  local list = {}
  for _, e in ipairs(PP.log) do
    if UI.logFilter == "all" or e.verdict == UI.logFilter or (UI.logFilter == "invite" and e.verdict == "dry") then
      list[#list + 1] = e
    end
  end
  UI.logOffset = math.min(UI.logOffset, math.max(0, #list - LOG_ROWS))
  for _, b in ipairs(UI.logFilterBtns) do
    b.baseColor = (b.value == UI.logFilter) and { 0.20, 0.25, 0.42, 1 } or C.btn
    b:SetBackdropColor(unpack(b.baseColor))
  end
  for i, r in ipairs(UI.logRows) do
    local e = list[i + UI.logOffset]
    r.entry = e
    if e then
      local v = VERDICT[e.verdict] or { e.verdict or "?", "muted" }
      r.time:SetText(col("muted", date("%H:%M", e.t)))
      r.tag:SetText(col(v[2], v[1]))
      local route = e.dest and (" > " .. PP.CityTag(e.dest)) or ""
      if e.from then route = " " .. PP.CityTag(e.from) .. route end
      r.name:SetText(nameText(e.name, e.class) .. col("info", route))
      r.reason:SetText(col("text", e.reason or ""))
      r.msg:SetText(col("muted", e.msg or ""))
      r.inv:SetShown(e.verdict == "skip" and e.msg ~= nil and not PP.FindTicket(e.name, e.guid))
      r:Show()
    else
      r:Hide()
    end
  end
  UI.logEmpty:SetText(#list == 0 and col("muted", "Nothing yet. Requests heard in chat show up here.") or "")
end

-- ------------------------------------------------------------------ whispers
local CONVO_ROWS = 13
function UI.BuildWhispers(p)
  UI.convoRows = {}
  for i = 1, CONVO_ROWS do
    local b = Button(p, "", 176, 22)
    b:SetPoint("TOPLEFT", 0, -(i - 1) * 24)
    b.label:ClearAllPoints()
    b.label:SetPoint("LEFT", 8, 0)
    b.label:SetWidth(130)
    b.label:SetWordWrap(false)
    b.badge = font(b, "GameFontHighlightSmall")
    b.badge:SetPoint("RIGHT", -6, 0)
    b.badge:SetJustifyH("RIGHT")
    b:SetScript("OnClick", function(self)
      if self.convo then UI.convoKey = self.convo.key; UI.RefreshWhispers() end
    end)
    b:Hide()
    UI.convoRows[i] = b
  end
  local x, w = 186, W - 20 - 186
  UI.convoHead = font(p, "GameFontNormal")
  UI.convoHead:SetPoint("TOPLEFT", x, -2)
  UI.convoHead:SetWidth(w)
  local box = CreateFrame("Frame", nil, p, "BackdropTemplate")
  box:SetPoint("TOPLEFT", x, -20)
  box:SetSize(w, 226)
  skin(box, C.panel)
  local hist = CreateFrame("ScrollingMessageFrame", nil, box)
  hist:SetPoint("TOPLEFT", 8, -6)
  hist:SetPoint("BOTTOMRIGHT", -8, 6)
  hist:SetFontObject(ChatFontNormal)
  hist:SetJustifyH("LEFT")
  hist:SetFading(false)
  hist:SetMaxLines(120)
  hist:EnableMouseWheel(true)
  hist:SetScript("OnMouseWheel", function(self, d) if d > 0 then self:ScrollUp() else self:ScrollDown() end end)
  UI.convoHist = hist

  local e = CreateFrame("EditBox", nil, p, "BackdropTemplate")
  skin(e, C.panel)
  e:SetPoint("TOPLEFT", x, -252)
  e:SetSize(w, 22)
  e:SetFontObject(ChatFontNormal)
  e:SetTextInsets(8, 8, 0, 0)
  e:SetAutoFocus(false)
  e:SetMaxLetters(255)
  e:SetScript("OnEnterPressed", function(self)
    local c = UI.convoKey and PP.convos[UI.convoKey]
    if c and self:GetText() ~= "" then PP.Reply(c.author, self:GetText()) end
    self:SetText("")
  end)
  e:SetScript("OnEscapePressed", e.ClearFocus)
  UI.convoReply = e
  local hint = font(p, "GameFontHighlightSmall")
  hint:SetPoint("TOPLEFT", x, -278)
  hint:SetText(col("muted", "Type a reply and press Enter, or use a quick reply:"))

  -- quick replies work for anyone; for a customer they fill in their city and price
  local quick = {
    { "Thank you", function(c, t) if t then PP.Thank(t) else PP.Whisper({ author = c.author }, "thanks") end end },
    { "Where I am", function(c, t) PP.Whisper(t or { author = c.author }, t and t.dest and PP.JoinMessage(t) or "askDest") end },
    { "Portal up", function(c, t) PP.Whisper(t or { author = c.author }, "portalUp") end, true },
    { "Invite", function(c, t)
        if t then return end
        local d = P.Reply(c.lines[#c.lines] and c.lines[#c.lines].text or "")
        PP.InviteFromLog({ name = c.author, guid = c.guid, class = c.class, dest = d, source = "whisper",
          msg = c.lines[#c.lines] and c.lines[#c.lines].text })
      end },
    { "Ban", function(c) PP.Ban(c.author, "from whispers") end },
  }
  UI.quickReplies = {}
  local bw = (w - 4 * 6) / 5
  for i, q in ipairs(quick) do
    local b = Button(p, q[1], bw, 22)
    b:SetPoint("TOPLEFT", x + (i - 1) * (bw + 6), -296)
    b:SetScript("OnClick", function()
      local c = UI.convoKey and PP.convos[UI.convoKey]
      if c then q[2](c, PP.FindTicket(c.author, c.guid)); UI.RefreshWhispers() end
    end)
    b.needsTicket = q[3]
    b.isInvite = (q[1] == "Invite")
    UI.quickReplies[i] = b
  end
  UI.convoEmpty = font(p, "GameFontHighlight")
  UI.convoEmpty:SetPoint("CENTER", 93, 20)
  UI.convoEmpty:SetJustifyH("CENTER")
end

function UI.RefreshWhispers()
  local list = PP.convoList
  if not UI.convoKey or not PP.convos[UI.convoKey] then UI.convoKey = list[1] and list[1].key end
  for i, b in ipairs(UI.convoRows) do
    local c = list[i]
    b.convo = c
    if c then
      local t = PP.FindTicket(c.author, c.guid)
      b.label:SetText(nameText(c.author, c.class) .. (t and col("info", "  " .. (t.dest and PP.CityTag(t.dest) or "?")) or ""))
      b.badge:SetText(c.unread > 0 and col("gold", c.unread) or col("muted", PP.Ago(c.last)))
      b.baseColor = (c.key == UI.convoKey) and { 0.20, 0.25, 0.42, 1 } or C.btn
      b:SetBackdropColor(unpack(b.baseColor))
      b:Show()
    else
      b:Hide()
    end
  end
  local c = UI.convoKey and PP.convos[UI.convoKey]
  UI.convoHist:Clear()
  if not c then
    UI.convoHead:SetText("")
    UI.convoEmpty:SetText(col("muted", "No whispers yet this session."))
    for _, b in ipairs(UI.quickReplies) do b:SetEnabled(false) end
    return
  end
  UI.convoEmpty:SetText("")
  c.unread = 0
  local t = PP.FindTicket(c.author, c.guid)
  UI.convoHead:SetText(nameText(c.author, c.class) .. (t and col("muted", "  customer, " ..
    (t.dest and PP.CityName(t.dest) or "no city yet") .. ((t.paid or 0) > 0 and (", paid " .. PP.MoneyPlain(t.paid)) or ""))
    or col("muted", "  not in your queue")))
  for _, l in ipairs(c.lines) do
    local who = l.mine and ("|cffff80ffTo " .. PP.Display(c.author) .. "|r") or ("|cffff80ff" .. PP.Display(c.author) .. "|r")
    UI.convoHist:AddMessage(col("muted", date("%H:%M", l.t)) .. " " .. who .. ": " ..
      (l.mine and ("|cffffc0ff" .. l.text .. "|r") or ("|cffff80ff" .. l.text .. "|r")) ..
      (l.auto and col("muted", " (auto)") or ""))
  end
  for _, b in ipairs(UI.quickReplies) do
    b:SetEnabled(not (b.needsTicket and not (t and t.dest)) and not (b.isInvite and t))
  end
end

-- ------------------------------------------------------------------ stats
local OUTCOME = {
  paid = { "paid", "good" }, unpaid = { "took it, unpaid", "bad" }, left = { "left", "muted" },
  cancelled = { "removed", "muted" }, wrongcity = { "other city", "muted" }, mage = { "mage 40+", "muted" },
  nopay = { "didn't pay", "bad" },
}
function UI.BuildStats(p)
  UI.tiles = {}
  local labels = { "Today", "Trips today", "All time", "Trips", "Avg tip", "Portals cast" }
  local tw = (W - 20 - 5 * 8) / 6
  for i, l in ipairs(labels) do
    local t = CreateFrame("Frame", nil, p, "BackdropTemplate")
    t:SetSize(tw, 54)
    t:SetPoint("TOPLEFT", (i - 1) * (tw + 8), 0)
    skin(t, C.panel)
    t.value = font(t, "GameFontNormalLarge")
    t.value:SetPoint("TOPLEFT", 10, -10)
    t.label = font(t, "GameFontHighlightSmall")
    t.label:SetPoint("BOTTOMLEFT", 10, 8)
    t.label:SetText(col("muted", l))
    UI.tiles[i] = t
  end
  local function box(x, y, w, h, title)
    local b = CreateFrame("Frame", nil, p, "BackdropTemplate")
    b:SetPoint("TOPLEFT", x, y)
    b:SetSize(w, h)
    skin(b, C.panel)
    local hd = Heading(b, title)
    hd:SetPoint("TOPLEFT", 10, -8)
    b.lines = {}
    for i = 1, 10 do
      local l = font(b, "GameFontHighlightSmall")
      l:SetPoint("TOPLEFT", 10, -26 - (i - 1) * 15)
      l:SetWidth(w - 20)
      l:SetWordWrap(false)
      b.lines[i] = l
    end
    return b
  end
  local bw = (W - 20 - 16) / 3
  UI.cityBox = box(0, -62, bw, 240, "By destination")
  UI.tipBox = box(bw + 8, -62, bw, 240, "Top tippers")
  UI.histBox = box((bw + 8) * 2, -62, bw, 240, "Recent customers")
  UI.cityBars = {}
  for i = 1, 6 do
    local bar = UI.cityBox:CreateTexture(nil, "ARTWORK")
    bar:SetHeight(4)
    bar:SetPoint("TOPLEFT", UI.cityBox.lines[i], "BOTTOMLEFT", 0, -1)
    bar:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.8)
    UI.cityBars[i] = bar
  end
  for i = 1, 6 do -- more room per city line for the bar
    UI.cityBox.lines[i]:ClearAllPoints()
    UI.cityBox.lines[i]:SetPoint("TOPLEFT", 10, -28 - (i - 1) * 32)
  end
  for i = 7, 10 do UI.cityBox.lines[i]:Hide() end

  local reset = Button(p, "Reset stats", 90, 20)
  reset:SetPoint("BOTTOMRIGHT", 0, 0)
  reset:SetScript("OnClick", function()
    StaticPopupDialogs.PORTALPRO_RESET = StaticPopupDialogs.PORTALPRO_RESET or {
      text = "Reset all PortalPro gold stats and history?", button1 = YES, button2 = NO,
      OnAccept = function()
        PP.db.stats = { copper = 0, trips = 0, casts = 0, days = {}, cities = {}, tippers = {} }
        wipe(PP.db.history)
        PP.Refresh()
      end,
      timeout = 0, whileDead = true, hideOnEscape = true,
    }
    StaticPopup_Show("PORTALPRO_RESET")
  end)
  UI.week = font(p, "GameFontHighlightSmall")
  UI.week:SetPoint("BOTTOMLEFT", 0, 4)
end

function UI.RefreshStats()
  local s = PP.db.stats
  local day = PP.Day()
  local avg = s.trips > 0 and math.floor(s.copper / s.trips) or 0
  local vals = { PP.Money(day.copper), day.trips, PP.Money(s.copper), s.trips, PP.Money(avg), s.casts or 0 }
  for i, t in ipairs(UI.tiles) do t.value:SetText(col("text", tostring(vals[i]))) end

  local maxN = 1
  for _, k in ipairs(P.ORDER) do maxN = math.max(maxN, s.cities[k] or 0) end
  local i = 0
  local bw = UI.cityBox:GetWidth() - 20
  for _, k in ipairs(P.ORDER) do
    if PP.CanPortal(k) or (s.cities[k] or 0) > 0 then
      i = i + 1
      if i <= 6 then
        local n = s.cities[k] or 0
        UI.cityBox.lines[i]:SetText(col("text", PP.CityName(k)) .. col("muted", "  " .. n .. " paid trips"))
        UI.cityBars[i]:SetWidth(math.max(2, bw * n / maxN))
        UI.cityBars[i]:Show()
      end
    end
  end
  for j = i + 1, 6 do UI.cityBox.lines[j]:SetText(""); UI.cityBars[j]:Hide() end
  if i == 0 then UI.cityBox.lines[1]:SetText(col("muted", "No portals learned yet.")) end

  local tippers = {}
  for name, v in pairs(s.tippers) do tippers[#tippers + 1] = { name = name, copper = v.copper, count = v.count } end
  table.sort(tippers, function(a, b) return a.copper > b.copper end)
  for j = 1, 10 do
    local tp = tippers[j]
    UI.tipBox.lines[j]:SetText(tp and (col("text", tp.name) .. "  " .. PP.Money(tp.copper) ..
      col("muted", tp.count > 1 and ("  x" .. tp.count) or "")) or (j == 1 and col("muted", "No tips yet.") or ""))
  end

  for j = 1, 10 do
    local h = PP.db.history[j]
    if h then
      local o = OUTCOME[h.outcome] or { h.outcome or "?", "muted" }
      UI.histBox.lines[j]:SetText(col("muted", PP.Ago(h.t)) .. " " .. nameText(h.name, h.class) ..
        col("info", " > " .. PP.CityTag(h.dest)) .. "  " ..
        ((h.paid or 0) > 0 and PP.Money(h.paid) or col(o[2], o[1])))
    else
      UI.histBox.lines[j]:SetText(j == 1 and col("muted", "No customers yet.") or "")
    end
  end

  local week, wtrips = 0, 0
  for d = 0, 6 do
    local key = date("%Y-%m-%d", time() - d * 86400)
    local v = s.days[key]
    if v then week, wtrips = week + v.copper, wtrips + v.trips end
  end
  UI.week:SetText(col("muted", "Last 7 days: ") .. PP.Money(week) .. col("muted", "  over " .. wtrips .. " trips"))
end

-- ------------------------------------------------------------------ setup
-- One "Setup" tab with a side menu; each page has room to breathe.
local NAVW = 118
local CW = W - 20 - NAVW - 12 -- content width of a setup page
local CH = H - 78 - 30         -- content height

local PLACEHOLDERS = {
  { "name", "Their first name." },
  { "city", "The city they're going to." },
  { "cities", "The cities you can portal to from here." },
  { "where", "Where you're standing, e.g. Orgrimmar (Valley of Strength)." },
  { "price", "Your price for them, or \"free\"." },
  { "paid", "What they've paid so far." },
  { "owed", "What they still owe." },
  { "keyword", "The invite keyword." },
  { "portals", "\"portal to Undercity\", or \"portals to Undercity or Thunder Bluff\"." },
  { "pricing", "Your price (\"1g each\" for several cities), or \"tips welcome\"." },
  { "ask", "How to ask, e.g. whisper \"inv\" for an invite." },
  { "line", "Their place in line (One at a time)." },
}

local function Layout(p, colX)
  local L = { y = {} }
  for i in ipairs(colX) do L.y[i] = 0 end
  local function sync(w) UI.syncs[#UI.syncs + 1] = w; return w end
  function L.place(c, w, h) w:SetPoint("TOPLEFT", colX[c], L.y[c]); L.y[c] = L.y[c] - (h or 20); return w end
  function L.head(c, text) L.place(c, Heading(p, text), 22) end
  function L.gap(c, n) L.y[c] = L.y[c] - (n or 10) end
  function L.check(c, ...) L.place(c, sync(Check(p, ...)), 20) end
  function L.widget(c, w, h) L.place(c, sync(w), h or 22) end
  function L.note(c, text, w, h)
    local n = font(p, "GameFontHighlightSmall")
    n:SetWidth(w or 240)
    n:SetText(col("muted", text))
    L.place(c, n, h or 30)
  end
  return L
end

-- a wrap-around row of placeholder buttons; onPick("{name}")
local function Chips(p, w, onPick)
  local holder = CreateFrame("Frame", nil, p)
  local x, y = 0, 0
  for _, ph in ipairs(PLACEHOLDERS) do
    local text = "{" .. ph[1] .. "}"
    local b = Button(holder, col("accent", text), 10, 18)
    local bw = math.max(40, (b.label:GetStringWidth() or 0) + 12)
    b:SetWidth(bw)
    if x > 0 and x + bw > w then x, y = 0, y - 22 end
    b:SetPoint("TOPLEFT", x, y)
    x = x + bw + 4
    b.tip = { text, ph[2], "Click to insert it." }
    b:SetScript("OnClick", function() onPick(text) end)
  end
  holder:SetSize(w, -y + 18)
  return holder
end

-- multi-line box for one whisper (whispers are one line, so newlines become spaces)
local function Editor(p, w, h, onChange)
  local box = MultiBox(p, w, h)
  local e = box.edit
  e:SetMaxLetters(255)
  box.count = font(p, "GameFontHighlightSmall")
  box.count:SetPoint("TOPRIGHT", box, "BOTTOMRIGHT", 0, -3)
  box.count:SetJustifyH("RIGHT")
  e:SetScript("OnTextChanged", function(self)
    local t = self:GetText() or ""
    if t:find("[\r\n]") then self:SetText((t:gsub("[\r\n]+", " "))) return end
    box.count:SetText(col("muted", #t .. "/255"))
    if onChange then onChange(t) end
  end)
  return box
end

local function previewTicket()
  local price = PP.db.price or 0
  return { author = "Thrall-Hellscream", dest = PP.OfferedPortals()[1] or "OG",
    paid = price > 0 and math.floor(price / 2) or 0 }
end

local SETUP_PAGES = { "General", "Invites", "Pricing", "Group", "Advert", "Messages", "Filters" }

function UI.BuildSetup(p)
  UI.syncs = {}
  UI.setupNav, UI.setupPages = {}, {}
  local nav = CreateFrame("Frame", nil, p, "BackdropTemplate")
  nav:SetPoint("TOPLEFT")
  nav:SetPoint("BOTTOMLEFT")
  nav:SetWidth(NAVW)
  skin(nav, C.panel)
  for i, name in ipairs(SETUP_PAGES) do
    local b = Button(nav, name, NAVW - 8, 24)
    b:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 28)
    b.name = name
    b:SetScript("OnClick", function() UI.SelectPage(i) end)
    UI.setupNav[i] = b
    local page = CreateFrame("Frame", nil, p)
    page:SetPoint("TOPLEFT", NAVW + 12, 0)
    page:SetPoint("BOTTOMRIGHT")
    page:Hide()
    UI.setupPages[i] = page
  end
  UI.BuildGeneral(UI.setupPages[1])
  UI.BuildInvites(UI.setupPages[2])
  UI.BuildPricing(UI.setupPages[3])
  UI.BuildGroup(UI.setupPages[4])
  UI.BuildAdvert(UI.setupPages[5])
  UI.BuildMessages(UI.setupPages[6])
  UI.BuildFilters(UI.setupPages[7])
  UI.SelectPage(PP.db.setupPage or 1)
end

function UI.SelectPage(i)
  if not UI.setupPages[i] then i = 1 end
  PP.db.setupPage = i
  for j, page in ipairs(UI.setupPages) do
    page:SetShown(j == i)
    local b = UI.setupNav[j]
    b.baseColor = (j == i) and { 0.20, 0.25, 0.42, 1 } or C.btn
    b:SetBackdropColor(unpack(b.baseColor))
    b.label:SetText(j == i and col("text", b.name) or col("muted", b.name))
  end
  UI.RefreshSetup()
end

function UI.RefreshSetup()
  if not UI.syncs then return end
  for _, w in ipairs(UI.syncs) do w.Sync() end
  local page = PP.db.setupPage or 1
  if page == 5 then UI.RefreshAdvert()
  elseif page == 6 then UI.RefreshMessages()
  elseif page == 7 then UI.RefreshFilters()
  end
end
UI.RefreshSettings = UI.RefreshSetup

local COL2 = math.floor(CW / 2) + 6

function UI.BuildGeneral(p)
  local L = Layout(p, { 0, COL2 })
  L.head(1, "Listen to")
  L.check(1, "Say", "scanSay")
  L.check(1, "Yell", "scanYell")
  L.check(1, "Whispers", "scanWhisper")
  L.check(1, "General (your zone)", "scanGeneral")
  L.check(1, "Trade", "scanTrade")
  L.check(1, "Other channels (LFG, world)", "scanOther")
  L.gap(1)
  L.head(1, "Feedback")
  L.check(1, "Sound on invite", "sound")
  L.check(1, "Flash taskbar on join", "flash")
  L.check(1, "Open window on join", "openOnJoin")
  L.check(1, "Hide auto whispers in chat", "hideAutoWhispers",
    "Keep PortalPro's automatic whispers out of your chat window. They still show in the Whispers tab.")

  L.head(2, "Safety")
  L.check(2, "Pause while I'm AFK", "pauseWhenAFK")
  L.check(2, "Pause in instances", "pauseInInstance")
  L.check(2, "Dry run (detect only)", "dryRun", "Log and show what it would do, but don't invite or whisper.")
  L.check(2, "Start ON at login", "startOn")
  L.check(2, "AFK guard", "afkGuard", "Turn off after several customers in a row leave without paying.")
  L.widget(2, NumberBox(p, "  Unpaid in a row", "afkLeaves", "How many unpaid leaves in a row turn PortalPro off.", 1, 20))
  L.gap(2)
  L.head(2, "Supplies")
  L.widget(2, NumberBox(p, "Warn below N runes", "minRunes", nil, 0, 200))

  local scaleLbl = font(p, "GameFontHighlightSmall")
  scaleLbl:SetPoint("BOTTOMLEFT", 0, 4)
  local minus = Button(p, "-", 20, 18)
  minus:SetPoint("LEFT", scaleLbl, "RIGHT", 8, 0)
  local plus = Button(p, "+", 20, 18)
  plus:SetPoint("LEFT", minus, "RIGHT", 4, 0)
  local function setScale(d)
    PP.db.scale = math.max(0.6, math.min(1.5, (PP.db.scale or 1) + d))
    UI.frame:SetScale(PP.db.scale)
    scaleLbl:SetText(col("muted", "Window size ") .. col("text", math.floor(PP.db.scale * 100 + 0.5) .. "%"))
  end
  minus:SetScript("OnClick", function() setScale(-0.05) end)
  plus:SetScript("OnClick", function() setScale(0.05) end)
  setScale(0)
  local mm = Check(p, "Minimap button", "showMinimap", nil, function(on) PP.db.minimap.hide = not on; UI.RefreshMinimap() end)
  mm:SetPoint("LEFT", plus, "RIGHT", 20, 0)
  mm.Sync = function() mm:SetChecked(not PP.db.minimap.hide) end
  UI.syncs[#UI.syncs + 1] = mm
end

function UI.BuildInvites(p)
  local L = Layout(p, { 0, COL2 })
  L.head(1, "Who to invite")
  L.check(1, "Only riders in my city", "onlyMyCity",
    "Skip requests that say they are in another city, like 'from UC to Org' while you stand in Org.")
  L.check(1, "Cancel if they're elsewhere", "autoCancelWrongCity",
    "If an invited customer says 'im in UC' and you're not there, whisper them and remove them.")
  L.check(1, "Ignore high-level mages", "ignoreMages",
    "Skip mages at or above the level below (they have their own portals). Their level is read from nameplate, target or mouseover; if unknown they are invited and flagged on join if too high.")
  L.widget(1, NumberBox(p, "  From level", "mageMinLevel", "Mages this level or higher are skipped.", 1, 60))
  L.check(1, "Whisper 'org pls' counts", "bareCityWhisper", "A short whisper naming a city counts as a request.")
  L.check(1, "/say 'uc?' counts", "bareCitySay", "A short /say naming a city counts (for people walking up to you).")
  L.check(1, "{cities} includes my city", "citiesIncludeHere",
    "Off: whispers and the advert leave out the city you're standing in.")
  L.gap(1)
  L.head(1, "Invite keyword")
  L.check(1, "Whispers need the keyword", "keywordRequired",
    "On: a whisper only gets an invite when it has the keyword (\"inv\", \"inv uc\"). Other port whispers get told the keyword. Trade, General and /say requests don't need it.")
  L.widget(1, TextBox(p, "  Keyword", "keyword", "The word people whisper you for an invite. The advert tells them what it is."))

  L.head(2, "When it's unclear")
  L.widget(2, Cycle(p, "Trade, no start city", "tradeUnknown",
    { { "invite", "Invite" }, { "ask", "Ask first" }, { "skip", "Skip" } },
    "Trade is shared by every capital, so 'wtb port org' there could come from any city. Invite: invite and say where you are. Ask first: whisper and wait for a yes. Skip: ignore.", 230), 24)
  L.widget(2, Cycle(p, "No city named", "noDestination",
    { { "invite", "Invite & ask" }, { "skip", "Skip" } },
    "'wtb port' without a city: invite and ask where to, or ignore. With only one city on offer they're sent there without asking.", 230), 24)
  L.gap(2)
  L.head(2, "Limits")
  L.widget(2, NumberBox(p, "Re-invite cooldown (s)", "cooldown", "Seconds before the same person is considered again.", 10, 3600))
  L.widget(2, NumberBox(p, "Max customers at once", "maxTickets", nil, 1, 39))
  L.widget(2, NumberBox(p, "Invite timeout (s)", "inviteTimeout", "Drop invites not accepted in this time.", 20, 600))
end

function UI.BuildPricing(p)
  local L = Layout(p, { 0, COL2 })
  L.head(1, "Price")
  L.widget(1, NumberBox(p, "Price in silver (0 = tips)", "price",
    "What a portal costs. 0 means tips only. 150 = 1g 50s.", 0, 99999, 100))
  L.check(1, "Pay before portal", "payFirst",
    "The portal button in the queue stays locked until they've paid in full. The quick-cast buttons always work.")
  L.check(1, "Ban if they skip paying", "banSkippers",
    "Anyone who takes the portal without trading anything goes on the ban list.")
  L.widget(1, NumberBox(p, "Remove if unpaid after (s)", "payTimeout",
    "Whisper a reminder halfway, then flag them for removal if they still haven't traded. 0 = never.", 0, 900))
  L.widget(1, Cycle(p, "Offer below price", "lowball",
    { { "ask", "I approve" }, { "skip", "Skip" }, { "accept", "Accept" } },
    "'wtb port uc 30s' when you charge more. I approve: it waits in the queue with an Approve button. Skip: ignore. Accept: invite at their price.", 230), 24)

  L.head(2, "How it works")
  L.note(2, "With a price set, the join whisper says the price and the queue shows what each customer owes.", 240, 40)
  L.note(2, "Use a row's ... menu to accept less from one customer, make it free, or remind them to pay.", 240, 40)
  L.note(2, "The payment whispers are under Messages > Payment. Empty one to stop sending it.", 240, 40)
end

function UI.BuildGroup(p)
  local L = Layout(p, { 0, COL2 })
  L.head(1, "Group")
  L.widget(1, Cycle(p, "One at a time", "oneAtATime",
    { { "off", "Off" }, { "line", "Line up" }, { "skip", "Skip" } },
    "For customers who don't like strangers hopping on their portal. While someone is being served (invited, or in the group and not through yet): Line up: new requests wait their turn, get a whisper with their place, and are invited automatically when you're free. Skip: new requests are ignored. Off: invite everyone.", 230), 24)
  L.widget(1, NumberBox(p, "  Drop from line after (s)", "waitTimeout",
    "Someone who has waited in line this long is dropped.", 60, 3600))
  L.gap(1, 4)
  L.check(1, "Convert to raid when full", "convertToRaid")
  L.check(1, "Star on me", "markStar",
    "Puts the star on you when a customer joins, and again whenever you click a portal or trade button.",
    function() UI.dirty = true end)
  L.check(1, "Flag for removal after", "kickAfterTravel",
    "Once a customer has gone through the portal, their row turns red so you can remove them with one click. (The game doesn't let addons remove group members by themselves.)")
  L.gap(1)
  L.head(1, "Whispers")
  L.check(1, "When they join", "whisperJoin")
  L.check(1, "When the portal is up", "whisperPortalUp")
  L.check(1, "After a trade", "whisperThanks")
  L.check(1, "/thank emote with thanks", "thankEmote", "Do the /thank emote at them when you send a thank-you.")
end

-- ------------------------------------------------------------------ advert page
function UI.BuildAdvert(p)
  local h = Heading(p, "Advert")
  h:SetPoint("TOPLEFT")
  local d = font(p, "GameFontHighlightSmall")
  d:SetPoint("TOPLEFT", 0, -18)
  d:SetText(col("muted", "Posted to Trade with the Advertise button in the queue, or /pp ad."))

  local box = Editor(p, CW, 54, function() UI.RefreshAdvertPreview() end)
  box:SetPoint("TOPLEFT", 0, -36)
  UI.adBox = box
  local e = box.edit
  local function save()
    PP.db.messages.ad = (e:GetText() or ""):gsub("%s+$", "")
    e:ClearFocus()
    UI.RefreshAdvert()
  end
  e:SetScript("OnEnterPressed", save)
  e:SetScript("OnEditFocusLost", save)

  local ph = font(p, "GameFontNormal")
  ph:SetPoint("TOPLEFT", 0, -110)
  ph:SetText(col("accent", "Trade will see"))
  local pv = CreateFrame("Frame", nil, p, "BackdropTemplate")
  pv:SetPoint("TOPLEFT", 0, -128)
  pv:SetSize(CW, 44)
  skin(pv, C.row)
  UI.adPreview = font(pv, "GameFontHighlightSmall")
  UI.adPreview:SetPoint("TOPLEFT", 8, -6)
  UI.adPreview:SetWidth(CW - 16)

  local smart = Button(p, "Use smart advert", 130, 22)
  smart:SetPoint("TOPLEFT", 0, -182)
  smart.tip = { "Use smart advert", "An advert that follows your setup: one city or several, tips or a price, and your invite keyword." }
  smart:SetScript("OnClick", function()
    PP.db.messages.ad = PP.DEFAULT_MESSAGES.ad
    e:ClearFocus()
    UI.RefreshAdvert()
  end)
  local post = Button(p, "Post to Trade now", 130, 22)
  post:SetPoint("LEFT", smart, "RIGHT", 8, 0)
  post:SetScript("OnClick", function() PP.Advertise(); UI.RefreshAdvert() end)
  UI.adState = font(p, "GameFontHighlightSmall")
  UI.adState:SetPoint("LEFT", post, "RIGHT", 10, 0)

  local chips = Chips(p, CW, function(text) e:Insert(text); e:SetFocus() end)
  chips:SetPoint("TOPLEFT", 0, -216)

  UI.adInfo = font(p, "GameFontHighlightSmall")
  UI.adInfo:SetPoint("BOTTOMLEFT", 0, 4)
  UI.adInfo:SetWidth(CW)
end

function UI.RefreshAdvertPreview()
  if not UI.adBox then return end
  UI.adPreview:SetText(col("text", PP.Format(UI.adBox.edit:GetText() or "")))
end

function UI.RefreshAdvert()
  if not UI.adBox then return end
  local e = UI.adBox.edit
  if not e:HasFocus() then e:SetText(PP.db.messages.ad or ""); e:SetCursorPosition(0) end
  UI.RefreshAdvertPreview()
  local smart = PP.db.messages.ad == PP.DEFAULT_MESSAGES.ad
  local last = PP.lastAd and ("posted " .. PP.Ago(PP.lastAd) .. " ago") or "not posted yet"
  UI.adState:SetText(col(smart and "good" or "muted", smart and "Smart advert" or "Custom advert") .. col("muted", ", " .. last))
  local price = PP.db.price or 0
  UI.adInfo:SetText(col("muted", "Price: ") .. col("text", price > 0 and PP.MoneyPlain(price) or "tips") ..
    col("muted", "  (Pricing)     Keyword: ") ..
    col("text", PP.KeywordOn() and ('"' .. PP.db.keyword .. '"') or "off") ..
    col("muted", "  (Invites)     Offering: ") .. col("text", PP.CityList(PP.OfferedPortals())))
end

-- ------------------------------------------------------------------ messages page
-- { key, short name, when it is sent }
local MSG_GROUPS = {
  { "Joining", {
    { "join", "Joins the group", "Sent when they join the group (no price set)." },
    { "joinPaid", "Joins, price set", "Sent when they join and you charge a price." },
    { "askDest", "Joined, no city", "They joined without saying where to. Not sent when you only offer one city." },
    { "askWhere", "Ask first (Trade)", "A Trade call that doesn't say where they are, with 'Trade, no start city' on Ask first. They reply yes to get invited." },
    { "needKeyword", "No keyword", "A port whisper without the invite keyword. Empty it to ignore those quietly." },
    { "waitTurn", "In line", "One at a time is on Line up and you're busy. {line} is their place in line." },
  } },
  { "Portal", {
    { "portalUp", "Portal is up", "Sent when you cast their portal." },
    { "cantDo", "City you can't do", "They want a city you have no portal for." },
    { "wrongCity", "In another city", "An invited customer turns out to be in another city and is removed." },
  } },
  { "Payment", {
    { "payReminder", "Reminder", "Halfway through 'Remove if unpaid after' if they haven't paid." },
    { "underpaid", "Paid too little", "They traded less than the price." },
    { "paidFull", "Paid in full", "They've paid, and the portal button unlocks." },
    { "noPay", "Removed, no pay", "They never paid and are flagged for removal." },
    { "deal", "Price changed", "You set a different price for them from the queue's ... menu." },
    { "declineOffer", "Offer declined", "You declined their lower offer." },
  } },
  { "After", {
    { "thanks", "Thanks (tip)", "After a trade with gold." },
    { "noTip", "No tip", "After a trade without gold." },
  } },
}

function UI.BuildMessages(p)
  local LISTW = 150
  local list = CreateFrame("Frame", nil, p, "BackdropTemplate")
  list:SetPoint("TOPLEFT")
  list:SetPoint("BOTTOMLEFT", 0, 24)
  list:SetWidth(LISTW)
  skin(list, C.panel)
  UI.msgItems = {}
  local y = -4
  for _, g in ipairs(MSG_GROUPS) do
    local gh = font(list, "GameFontHighlightSmall")
    gh:SetPoint("TOPLEFT", 6, y - 2)
    gh:SetText(col("accent", g[1]))
    y = y - 15
    for _, m in ipairs(g[2]) do
      local b = CreateFrame("Button", nil, list, "BackdropTemplate")
      b:SetSize(LISTW - 8, 15)
      b:SetPoint("TOPLEFT", 4, y)
      skin(b, C.panel, { 0, 0, 0, 0 })
      b.label = font(b, "GameFontHighlightSmall")
      b.label:SetPoint("LEFT", 10, 0)
      b.m = m
      b:SetScript("OnClick", function() UI.SelectMessage(m[1]) end)
      b:SetScript("OnEnter", function(self) self:SetBackdropColor(unpack(C.btnHi)) end)
      b:SetScript("OnLeave", function(self) self:SetBackdropColor(unpack(self.on and C.rowHi or C.panel)) end)
      UI.msgItems[#UI.msgItems + 1] = b
      y = y - 15
    end
  end
  local reset = Button(p, "Reset all", LISTW, 20)
  reset:SetPoint("BOTTOMLEFT")
  reset.tip = { "Reset all messages", "Put every whisper and the advert back to PortalPro's wording." }
  reset:SetScript("OnClick", function()
    StaticPopupDialogs.PORTALPRO_RESET_MESSAGES = StaticPopupDialogs.PORTALPRO_RESET_MESSAGES or {
      text = "Put every PortalPro whisper and the advert back to the default wording?", button1 = YES, button2 = NO,
      OnAccept = function()
        for k, v in pairs(PP.DEFAULT_MESSAGES) do PP.db.messages[k] = v end
        UI.RefreshMessages(true)
      end,
      timeout = 0, whileDead = true, hideOnEscape = true,
    }
    StaticPopup_Show("PORTALPRO_RESET_MESSAGES")
  end)

  local x, w = LISTW + 10, CW - LISTW - 10
  UI.msgTitle = font(p, "GameFontNormal")
  UI.msgTitle:SetPoint("TOPLEFT", x, 0)
  UI.msgDesc = font(p, "GameFontHighlightSmall")
  UI.msgDesc:SetPoint("TOPLEFT", x, -17)
  UI.msgDesc:SetWidth(w)
  UI.msgDesc:SetHeight(26)
  UI.msgDesc:SetJustifyV("TOP")

  local box = Editor(p, w, 66, function() UI.RefreshMessagePreview() end)
  box:SetPoint("TOPLEFT", x, -46)
  UI.msgBox = box
  local e = box.edit
  local function save()
    if UI.msgKey then PP.db.messages[UI.msgKey] = (e:GetText() or ""):gsub("%s+$", "") end
    e:ClearFocus()
    UI.RefreshMessages()
  end
  e:SetScript("OnEnterPressed", save)
  e:SetScript("OnEditFocusLost", save)

  local ph = font(p, "GameFontNormal")
  ph:SetPoint("TOPLEFT", x, -130)
  ph:SetText(col("accent", "They'll see"))
  local pv = CreateFrame("Frame", nil, p, "BackdropTemplate")
  pv:SetPoint("TOPLEFT", x, -148)
  pv:SetSize(w, 44)
  skin(pv, C.row)
  UI.msgPreview = font(pv, "GameFontHighlightSmall")
  UI.msgPreview:SetPoint("TOPLEFT", 8, -6)
  UI.msgPreview:SetWidth(w - 16)

  local chips = Chips(p, w, function(text) e:Insert(text); e:SetFocus() end)
  chips:SetPoint("TOPLEFT", x, -202)

  local def = Button(p, "Default", 70, 22)
  def:SetPoint("BOTTOMRIGHT")
  def.tip = { "Default", "Put this message back to PortalPro's wording." }
  def:SetScript("OnClick", function()
    if UI.msgKey then PP.db.messages[UI.msgKey] = PP.DEFAULT_MESSAGES[UI.msgKey] end
    e:ClearFocus(); UI.RefreshMessages(true)
  end)
  local off = Button(p, "Don't send", 80, 22)
  off:SetPoint("RIGHT", def, "LEFT", -6, 0)
  off.tip = { "Don't send", "Empty this message so it's never sent." }
  off:SetScript("OnClick", function()
    if UI.msgKey then PP.db.messages[UI.msgKey] = "" end
    e:ClearFocus(); UI.RefreshMessages(true)
  end)
  local hint = font(p, "GameFontHighlightSmall")
  hint:SetPoint("BOTTOMLEFT", x, 6)
  hint:SetText(col("muted", "Enter or click away to save."))

  UI.msgKey = UI.msgKey or "join"
end

local function messageInfo(key)
  for _, g in ipairs(MSG_GROUPS) do
    for _, m in ipairs(g[2]) do if m[1] == key then return m end end
  end
end

function UI.SelectMessage(key)
  local e = UI.msgBox.edit
  if e:HasFocus() and UI.msgKey then PP.db.messages[UI.msgKey] = e:GetText() or ""; e:ClearFocus() end
  UI.msgKey = key
  UI.RefreshMessages(true)
end

function UI.RefreshMessagePreview()
  if not UI.msgBox then return end
  local text = UI.msgBox.edit:GetText() or ""
  UI.msgPreview:SetText(text == "" and col("muted", "Not sent.") or col("text", PP.Format(text, previewTicket())))
end

function UI.RefreshMessages(force)
  if not UI.msgBox then return end
  local key = UI.msgKey or "join"
  local m = messageInfo(key) or { key, key, "" }
  UI.msgTitle:SetText(col("text", m[2]))
  UI.msgDesc:SetText(col("muted", m[3]))
  local e = UI.msgBox.edit
  if force or not e:HasFocus() then e:SetText(PP.db.messages[key] or ""); e:SetCursorPosition(0) end
  UI.RefreshMessagePreview()
  for _, b in ipairs(UI.msgItems) do
    b.on = (b.m[1] == key)
    b:SetBackdropColor(unpack(b.on and C.rowHi or C.panel))
    local empty = (PP.db.messages[b.m[1]] or "") == ""
    local name = empty and (b.m[2] .. " (off)") or b.m[2]
    b.label:SetText(col(b.on and "text" or (empty and "muted" or "text"), name))
  end
end

-- ------------------------------------------------------------------ filters
local function linesOf(text)
  local t = {}
  for line in (text or ""):gmatch("[^\r\n]+") do
    line = line:gsub("^%s+", ""):gsub("%s+$", "")
    if line ~= "" then t[#t + 1] = line:lower() end
  end
  return t
end

function UI.BuildFilters(p)
  local bw, bh = (CW - 10) / 2, 118
  local function boxAt(x, y, title, help)
    local h = Heading(p, title)
    h:SetPoint("TOPLEFT", x, y)
    local hl = font(p, "GameFontHighlightSmall")
    hl:SetPoint("TOPLEFT", x, y - 15)
    hl:SetWidth(bw)
    hl:SetWordWrap(false)
    hl:SetText(col("muted", help))
    local b = MultiBox(p, bw, bh)
    b:SetPoint("TOPLEFT", x, y - 30)
    return b.edit
  end
  UI.fTrig = boxAt(0, 0, "Always a request", "A phrase per line: 'need a ride to uc'")
  UI.fBlock = boxAt(bw + 10, 0, "Never invite if it says", "A word per line: 'free', 'summon'")
  UI.fAlias = boxAt(0, -156, "Extra city nicknames", "'UC: ucity, under'  (OG UC TB SW IF DN)")
  UI.fBan = boxAt(bw + 10, -156, "Banned players", "A name per line, then ' - reason'")

  local save = Button(p, "Save filters", 100, 22)
  save:SetPoint("BOTTOMRIGHT")
  save:SetScript("OnClick", function() UI.SaveFilters() end)
  local note = font(p, "GameFontHighlightSmall")
  note:SetPoint("BOTTOMLEFT", 0, 6)
  note:SetText(col("muted", "Test a message with ") .. col("accent", "/pp test wtb port uc to org"))
end

function UI.SaveFilters()
  PP.db.triggers = linesOf(UI.fTrig:GetText())
  PP.db.block = linesOf(UI.fBlock:GetText())
  local aliases = {}
  for _, line in ipairs(linesOf(UI.fAlias:GetText())) do
    local code, words = line:match("^(%a%a):%s*(.+)$")
    code = code and code:upper()
    if code and P.CITIES[code] then
      aliases[code] = aliases[code] or {}
      for w in words:gmatch("[^,]+") do
        w = w:gsub("^%s+", ""):gsub("%s+$", "")
        if w ~= "" then table.insert(aliases[code], w) end
      end
    end
  end
  PP.db.aliases = aliases
  P.SetExtraAliases(aliases)
  local banned = {}
  for line in (UI.fBan:GetText() or ""):gmatch("[^\r\n]+") do
    local name, reason = line:match("^%s*(.-)%s+%-%s+(.-)%s*$")
    name = name or line:match("^%s*(.-)%s*$")
    local k = PP.Key(name)
    if k and k ~= "" then
      local old = PP.db.banned[k]
      banned[k] = { name = name, reason = reason or (old and old.reason) or "", t = old and old.t or time() }
    end
  end
  PP.db.banned = banned
  PP.Print("Filters saved.")
  UI.RefreshFilters(true)
end

function UI.RefreshFilters(force)
  if not force and (UI.fTrig:HasFocus() or UI.fBlock:HasFocus() or UI.fAlias:HasFocus() or UI.fBan:HasFocus()) then return end
  UI.fTrig:SetText(table.concat(PP.db.triggers, "\n"))
  UI.fBlock:SetText(table.concat(PP.db.block, "\n"))
  local a = {}
  for _, k in ipairs(P.ORDER) do
    if PP.db.aliases[k] and #PP.db.aliases[k] > 0 then a[#a + 1] = k .. ": " .. table.concat(PP.db.aliases[k], ", ") end
  end
  UI.fAlias:SetText(table.concat(a, "\n"))
  local b = {}
  for _, v in pairs(PP.db.banned) do b[#b + 1] = v.name .. ((v.reason and v.reason ~= "") and (" - " .. v.reason) or "") end
  table.sort(b)
  UI.fBan:SetText(table.concat(b, "\n"))
end

-- ------------------------------------------------------------------ minimap button
function UI.BuildMinimap()
  local b = CreateFrame("Button", "PortalProMinimapButton", Minimap)
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  local icon = b:CreateTexture(nil, "BACKGROUND")
  icon:SetSize(20, 20)
  icon:SetPoint("TOPLEFT", 7, -5)
  icon:SetTexture(UnitFactionGroup("player") == "Alliance" and "Interface\\Icons\\Spell_Arcane_PortalStormwind"
    or "Interface\\Icons\\Spell_Arcane_PortalOrgrimmar")
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b.icon = icon
  local border = b:CreateTexture(nil, "OVERLAY")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  b.badge = font(b, "NumberFontNormal")
  b.badge:SetPoint("BOTTOMRIGHT", 2, 0)
  b.badge:SetJustifyH("RIGHT")
  local function place()
    local a = math.rad(PP.db.minimap.angle or 200)
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * 80, math.sin(a) * 80)
  end
  b:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local cx, cy = GetCursorPosition()
      local s = Minimap:GetEffectiveScale()
      PP.db.minimap.angle = math.deg(math.atan2(cy / s - my, cx / s - mx))
      place()
    end)
  end)
  b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  b:SetScript("OnClick", function(_, mouse)
    if mouse == "RightButton" then PP.SetEnabled(not PP.enabled) else UI.Toggle() end
  end)
  b:SetScript("OnEnter", function(self)
    tooltip(self, "PortalPro", {
      (PP.enabled and "|cff5fd38aON|r" or "|cffff6b6bOFF|r") .. (PP.Paused() and PP.enabled and (" - paused: " .. PP.Paused()) or ""),
      #PP.tickets .. " customers in the queue",
      "Today: " .. PP.Money(PP.Day().copper),
      " ", "Left click: window.  Right click: on / off.  Drag: move.",
    })
  end)
  b:SetScript("OnLeave", hideTip)
  UI.mini = b
  place()
  UI.RefreshMinimap()
end

function UI.RefreshMinimap()
  if not UI.mini then return end
  UI.mini:SetShown(not PP.db.minimap.hide)
  UI.mini.icon:SetDesaturated(not PP.enabled)
  UI.mini.badge:SetText(#PP.tickets > 0 and col("gold", #PP.tickets) or "")
end

-- ------------------------------------------------------------------ refresh
function PP.RefreshUI()
  if not UI.frame then return end
  UI.RefreshMinimap()
  if not UI.frame:IsShown() then
    if UI.rows then UI.dirty = true end
    return
  end
  local on = PP.enabled
  local paused = PP.Paused()
  UI.power.baseColor = on and C.on or C.off
  UI.power:SetBackdropColor(unpack(UI.power.baseColor))
  UI.power.label:SetText(on and "|cffffffffON|r" or "|cffffffffOFF|r")
  UI.dryText:SetText(PP.db.dryRun and col("warn", "DRY RUN") or "")
  local here = PP.CityHere()
  UI.sub:SetText(col("muted", here and ("In " .. PP.CityName(here)) or ("Outside the capitals - " .. (GetZoneText() or "?")))
    .. ((on and paused) and col("warn", "  -  paused: " .. paused) or ""))
  local day = PP.Day()
  local n, max = GetNumGroupMembers and GetNumGroupMembers() or 0, (IsInRaid and IsInRaid()) and 40 or 5
  UI.footer:SetText(col("muted", "Portals: ") .. col("text", PP.CityList(nil, ", ")) ..
    col("muted", "     Today: ") .. PP.Money(day.copper) .. col("muted", " / " .. day.trips .. " trips") ..
    col("muted", "     Group: ") .. col("text", n .. "/" .. max) ..
    col("muted", "     Queue: ") .. col("text", #PP.tickets))
  local tab = PP.db.tab
  if tab == 1 then UI.RefreshQueue()
  elseif tab == 2 then UI.RefreshWhispers()
  elseif tab == 3 then UI.RefreshActivity()
  elseif tab == 4 then UI.RefreshStats()
  elseif tab == 5 then UI.RefreshSetup()
  end
  -- unread whispers on the tab
  local unread = PP.Unread()
  local wt = UI.tabs[2]
  local label = unread > 0 and (wt.name .. " " .. col("gold", "(" .. unread .. ")")) or wt.name
  wt.label:SetText(tab == 2 and col("text", label) or col("muted", label))
  -- the queue's secure buttons must be configured even when another tab is open
  if tab ~= 1 and UI.dirty then UI.RefreshQueue() end
end

function PP.TickUI()
  if UI.frame and UI.frame:IsShown() then
    if PP.db.tab == 1 then UI.TickQueue() end
    if UI.dirty and not Combat() then UI.RefreshQueue() end
  end
end

function PP.OnOffer(t)
  if PP.db.openOnJoin and UI.frame and not UI.frame:IsShown() and not Combat() then
    UI.frame:Show()
    UI.Select(1)
  end
end

function PP.ShowingConvo(key)
  return UI.frame and UI.frame:IsShown() and PP.db.tab == 2 and UI.convoKey == key
end

function PP.OnJoin(t)
  if PP.db.openOnJoin and UI.frame and not UI.frame:IsShown() and not Combat() then
    UI.frame:Show()
    UI.Select(1)
  end
end

function PP.InitUI()
  UI.Build()
  UI.BuildMinimap()
end
