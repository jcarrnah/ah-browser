-- GraphicsUI: the /gfx panel (also the AddOn Compartment button). Plain frames only, nothing of Blizzard's touched.
local _, ns = ...
local UI = {}
ns.GraphicsUI = UI
local G = ns.Graphics

local frame
local presetButtons, toggleChecks, apiButtons = {}, {}, {}
local scaleSlider, scaleText, presetText, info

local function Button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22)
  b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

local function Label(parent, text, size)
  local fs = parent:CreateFontString(nil, "OVERLAY", size == "big" and "GameFontNormalLarge" or "GameFontHighlight")
  fs:SetText(text or "")
  fs:SetJustifyH("LEFT")
  return fs
end

function UI.Refresh()
  if not (frame and frame:IsShown()) then return end
  local c = G.Char()
  presetText:SetText(string.format("This character: |cffffd100%s|r", G.Label(c.preset)))
  for key, b in pairs(presetButtons) do
    if key == (c.preset or "none") then b:LockHighlight() else b:UnlockHighlight() end
  end
  for key, cb in pairs(toggleChecks) do cb:SetChecked(G.IsOn(key)) end
  local rs = tonumber(G.Get("RenderScale")) or 1
  scaleSlider.updating = true
  scaleSlider:SetValue(rs)
  scaleSlider.updating = false
  scaleText:SetText(string.format("Render scale: %.2f", rs))
  local chosen = ns.db.gfx and ns.db.gfx.api
  for key, b in pairs(apiButtons) do
    if G.apis[key] == chosen then b:LockHighlight() else b:UnlockHighlight() end
  end
  info:SetText(string.format("Graphics API now: %s. A change applies after a game restart.", tostring(G.Get("gxApi"))))
end
G.OnChange = UI.Refresh

local function Build()
  frame = CreateFrame("Frame", "LetsGetRichGraphicsFrame", UIParent, "BackdropTemplate")
  frame:SetSize(480, 330)
  frame:SetPoint("CENTER")
  frame:SetFrameStrata("DIALOG")
  frame:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 24,
    insets = { left = 6, right = 6, top = 6, bottom = 6 } })
  frame:EnableMouse(true)
  frame:SetMovable(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
  frame:SetScript("OnShow", UI.Refresh)
  tinsert(UISpecialFrames, "LetsGetRichGraphicsFrame") -- Escape closes it
  local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -4, -4)

  local title = Label(frame, "Graphics", "big")
  title:SetPoint("TOPLEFT", 18, -16)
  presetText = Label(frame)
  presetText:SetPoint("TOPLEFT", 18, -44)

  local x = 18
  for _, key in ipairs(G.order) do
    local w = key == "bg" and 120 or 80
    local b = Button(frame, key == "none" and "None" or G.Label(key), w, function() G.SetPreset(key) end)
    b:SetPoint("TOPLEFT", x, -64)
    x = x + w + 4
    presetButtons[key] = b
  end
  local save = Button(frame, "Save current settings as Custom", 220, function() G.SaveCustom() end)
  save:SetPoint("TOPLEFT", 18, -92)

  local bugs = Label(frame, "White-out tests (on/off, saved for this character):")
  bugs:SetPoint("TOPLEFT", 18, -128)
  x = 14
  for _, key in ipairs(G.toggleOrder) do
    local cb = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", x, -144)
    cb:SetScript("OnClick", function(self) G.SetToggle(key, self:GetChecked() and true or false) end)
    local text = Label(frame, G.toggles[key].label)
    text:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    toggleChecks[key] = cb
    x = x + 130
  end

  scaleText = Label(frame)
  scaleText:SetPoint("TOPLEFT", 18, -184)
  scaleSlider = CreateFrame("Slider", nil, frame, "BackdropTemplate")
  scaleSlider:SetOrientation("HORIZONTAL")
  scaleSlider:SetSize(260, 16)
  scaleSlider:SetPoint("TOPLEFT", 18, -202)
  scaleSlider:SetBackdrop({ bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
    edgeFile = "Interface\\Buttons\\UI-SliderBar-Border", tile = true, tileSize = 8, edgeSize = 8,
    insets = { left = 3, right = 3, top = 6, bottom = 6 } })
  scaleSlider:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
  scaleSlider:SetMinMaxValues(0.5, 2.0)
  scaleSlider:SetValueStep(0.05)
  scaleSlider:SetObeyStepOnDrag(true)
  scaleSlider:SetScript("OnValueChanged", function(self, v)
    if self.updating then return end
    scaleText:SetText(string.format("Render scale: %.2f (release to apply)", v))
  end)
  scaleSlider:SetScript("OnMouseUp", function(self) G.SetRenderScale(self:GetValue()) end)

  local api = Label(frame, "Graphics API:")
  api:SetPoint("TOPLEFT", 18, -236)
  apiButtons.dx12 = Button(frame, "DX12", 60, function() G.SetApi("dx12") end)
  apiButtons.dx12:SetPoint("LEFT", api, "RIGHT", 8, 0)
  apiButtons.dx11 = Button(frame, "DX11", 60, function() G.SetApi("dx11") end)
  apiButtons.dx11:SetPoint("LEFT", apiButtons.dx12, "RIGHT", 4, 0)
  info = Label(frame)
  info:SetPoint("TOPLEFT", 18, -260)
  info:SetWidth(444)

  local reset = Button(frame, "Reset renderer (gxRestart)", 200, function() G.ResetRenderer() end)
  reset:SetPoint("BOTTOMLEFT", 18, 18)
  local log = Button(frame, "Reset log", 90, function() G.ResetSummary() end)
  log:SetPoint("LEFT", reset, "RIGHT", 4, 0)
  frame:Hide() -- new frames start shown: without this the first /gfx "toggled" it closed
end

function UI.Toggle()
  if not frame then Build() end
  if frame:IsShown() then frame:Hide() else frame:Show() end
end
