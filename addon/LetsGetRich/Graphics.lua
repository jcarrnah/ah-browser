-- Graphics: a preset per character, applied at login once you pick one (nothing is changed until then), so two clients sharing WTF\Config.wtf stop overwriting each
-- other's settings. Also the one-click tests for the "screen goes white" bug, the graphics API kept on DX12, and a
-- log of every renderer reset. /gfx
--
-- CVar names are this client's (WTF\Config.wtf, KelaGraphics' Forever list); /gfx dump saves every CVar with its
-- default to LetsGetRichDB.gfx.dump to check ranges. A CVar this client doesn't have is skipped.
-- The white-out: every logged renderer reset (Everlook, Felwood x2) had sunShafts on, from our own Max (2) and
-- Balanced (1) presets, with bloom off; HDR, RenderFormat and Fair lighting were ruled out. KelaGraphics found the
-- same: its profiles turned on Forever's hidden sun shafts (client default 0, not in the WoW menu) and that was its
-- "brighter until white". So every preset keeps sunShafts and bloomEnable at 0; the toggle is still there to test.
local _, ns = ...
local G = {}
ns.Graphics = G

-- Order matters: the menu's "graphics*" settings first, because setting one rewrites its detail CVars.
G.presets = {
  max = { label = "Max Quality", list = {
    { "graphicsViewDistance", 10 }, { "graphicsEnvironmentDetail", 10 }, { "graphicsGroundClutter", 10 },
    { "graphicsShadowQuality", 5 }, { "graphicsLiquidDetail", 3 }, { "graphicsPBRLiquidDetail", 2 },
    { "graphicsSSAO", 4 }, { "graphicsDepthEffects", 3 }, { "graphicsComputeEffects", 4 },
    { "graphicsParticleDensity", 5 }, { "graphicsSpellDensity", 2 }, { "graphicsProjectedTextures", 1 },
    { "graphicsTextureResolution", 2 }, { "textureFilteringMode", 5 },
    -- past the sliders
    { "farclip", 20000 }, { "horizonStart", 6000 }, { "horizonClip", 12000 }, { "terrainLodDist", 6000 },
    { "wmoLodDist", 800 }, { "doodadLodScale", 200 }, { "lodObjectCullSize", 10 }, { "lodObjectFadeScale", 150 },
    { "lodObjectMinSize", 0 }, { "entityShadowFadeScale", 50 },
    { "groundEffectDensity", 256 }, { "groundEffectDist", 500 }, { "groundEffectFade", 500 },
    { "shadowTextureSize", 2048 }, { "shadowNumCascades", 4 }, { "shadowBlendCascades", 1 }, { "shadowSoft", 1 },
    { "weatherDensity", 3 }, { "waterDetail", 3 }, { "refraction", 2 },
    -- native resolution: 1.5x at 4K is 2.25x the pixels and two clients can't keep up; the slider is per character
    { "RenderScale", 1 }, { "ResampleAlwaysSharpen", 1 },
    -- hidden Forever switches, off: sun shafts are the white-out (see the top)
    { "bloomEnable", 0 }, { "sunShafts", 0 },
  } },
  balanced = { label = "Balanced", list = {
    { "graphicsViewDistance", 8 }, { "graphicsEnvironmentDetail", 8 }, { "graphicsGroundClutter", 7 },
    { "graphicsShadowQuality", 4 }, { "graphicsLiquidDetail", 2 }, { "graphicsSSAO", 3 },
    { "graphicsDepthEffects", 2 }, { "graphicsComputeEffects", 3 }, { "graphicsParticleDensity", 4 },
    { "graphicsSpellDensity", 2 }, { "graphicsProjectedTextures", 1 }, { "graphicsTextureResolution", 2 },
    { "textureFilteringMode", 4 }, { "farclip", 10000 }, { "horizonStart", 3200 },
    { "groundEffectDensity", 128 }, { "groundEffectDist", 300 },
    { "RenderScale", 1 }, { "bloomEnable", 0 }, { "sunShafts", 0 },
  } },
  bg = { label = "Background Client", list = {
    { "graphicsViewDistance", 1 }, { "graphicsEnvironmentDetail", 1 }, { "graphicsGroundClutter", 1 },
    { "graphicsShadowQuality", 0 }, { "graphicsLiquidDetail", 0 }, { "graphicsSSAO", 0 },
    { "graphicsDepthEffects", 0 }, { "graphicsComputeEffects", 0 }, { "graphicsParticleDensity", 1 },
    { "graphicsSpellDensity", 0 }, { "graphicsProjectedTextures", 0 }, { "graphicsTextureResolution", 1 },
    { "farclip", 2000 }, { "groundEffectDensity", 16 }, { "groundEffectDist", 70 },
    { "RenderScale", 0.75 }, { "bloomEnable", 0 }, { "sunShafts", 0 },
    { "useMaxFPSBk", 1 }, { "maxFPSBk", 30 },
  } },
}
G.order = { "none", "max", "balanced", "bg", "custom" }

-- one-click bug tests: CVar, value when on, value when off
G.toggles = {
  glow = { cvar = "bloomEnable", on = 1, off = 0, label = "Glow (bloom)" },
  sunshafts = { cvar = "sunShafts", on = 2, off = 0, label = "Sun shafts (white-out risk)" },
  ssao = { cvar = "graphicsSSAO", on = 3, off = 0, label = "SSAO" },
  -- HDROutput was on (peak 1000 nits): "brighter until white" fits HDR tone mapping too
  hdr = { cvar = "HDROutput", on = 1, off = 0, label = "HDR" },
}
G.toggleOrder = { "glow", "sunshafts", "ssao", "hdr" }

-- More settings, one at a time, each saved per character on top of the preset. Values step through the list;
-- names from this client's /gfx dump (its help text and defaults).
local OFF_ON = { "Off", "On" }
G.extras = {
  { cvar = "farclip", label = "Draw distance", values = { 1000, 2000, 3000, 4000, 5000, 7000, 10000, 14000, 20000 } },
  { cvar = "horizonStart", label = "Fog starts at", values = { 800, 1600, 2400, 3200, 4800, 6000, 8000 } },
  { cvar = "horizonClip", label = "Horizon distance", values = { 1600, 4000, 8000, 12000, 16000 } },
  { cvar = "terrainLodDist", label = "Terrain detail distance", values = { 400, 800, 1700, 2600, 4000, 6000 } },
  { cvar = "wmoLodDist", label = "Building detail distance", values = { 300, 500, 800, 1200 } },
  { cvar = "entityLodDist", label = "Character detail distance", values = { 4, 6, 8, 10, 12, 15 } },
  { cvar = "groundEffectDensity", label = "Grass density", values = { 16, 32, 64, 128, 192, 256 } },
  { cvar = "groundEffectDist", label = "Grass distance", values = { 70, 140, 210, 300, 400, 500 } },
  { cvar = "shadowTextureSize", label = "Shadow resolution", values = { 1024, 2048, 4096 } },
  { cvar = "shadowRt", label = "Ray-traced shadows", values = { 0, 1, 2, 3 }, names = { "Off", "Low", "Medium", "High" } },
  { cvar = "volumeFog", label = "Volumetric fog", values = { 0, 1 }, names = OFF_ON },
  { cvar = "volumeFogLevel", label = "Fog quality", values = { 0, 1, 2, 3, 4 } },
  { cvar = "maxLightDist", label = "Light distance", values = { 512, 1024, 1536, 2048, 4096 } },
  { cvar = "worldBaseMip", label = "World textures", values = { 0, 1, 2 }, names = { "Full", "Half", "Quarter" } },
  { cvar = "terrainMipLevel", label = "Terrain textures", values = { 0, 1 }, names = { "Full", "Half" } },
  { cvar = "componentTextureLevel", label = "Character textures", values = { 0, 1 }, names = { "Full", "Half" } },
  { cvar = "textureFilteringMode", label = "Texture filtering", values = { 0, 1, 2, 3, 4, 5 },
    names = { "Bilinear", "Trilinear", "2x", "4x", "8x", "16x" } },
  { cvar = "ResampleSharpness", label = "Sharpening", values = { -1, 1.5, 1, 0.5, 0.2, 0 },
    names = { "Off", "Faint", "Light", "Medium", "Strong", "Max" } },
  { cvar = "maxFPS", label = "FPS cap", values = { 60, 90, 120, 144, 165, 200, 240 }, also = { useMaxFPS = 1 } },
  { cvar = "maxFPSBk", label = "FPS cap in background", values = { 8, 15, 30, 60 }, also = { useMaxFPSBk = 1 } },
}

-- instance kinds that count as "dungeon" for the automatic switch
G.instanceKinds = { party = true, raid = true, scenario = true }

G.apis = { dx12 = "D3D12", dx11 = "D3D11" }
local RESETS_KEPT = 50

---------------------------------------------------------------- CVars

local function Get(name)
  if C_CVar and C_CVar.GetCVar then
    local ok, v = pcall(C_CVar.GetCVar, name)
    if ok then return v end
  end
  if GetCVar then
    local ok, v = pcall(GetCVar, name)
    if ok then return v end
  end
  return nil
end
G.Get = Get

local function Set(name, value)
  local f = (C_CVar and C_CVar.SetCVar) or SetCVar
  return f and pcall(f, name, tostring(value))
end

local function Same(a, b)
  if a == nil or b == nil then return false end
  if tostring(a) == tostring(b) then return true end
  local x, y = tonumber(a), tonumber(b)
  return x ~= nil and y ~= nil and math.abs(x - y) < 0.0001
end
G.Same = Same

-- every CVar any preset or toggle touches, for "Save as Custom" and the dump fallback
function G.Managed()
  local names, seen = {}, {}
  local function add(n) if not seen[n] then seen[n] = true; names[#names + 1] = n end end
  for _, key in ipairs({ "max", "balanced", "bg" }) do
    for _, e in ipairs(G.presets[key].list) do add(e[1]) end
  end
  for _, key in ipairs(G.toggleOrder) do add(G.toggles[key].cvar) end
  for _, e in ipairs(G.extras) do add(e.cvar) end
  return names
end

---------------------------------------------------------------- saved settings

local function Store()
  ns.db.gfx = type(ns.db.gfx) == "table" and ns.db.gfx or {}
  local g = ns.db.gfx
  g.resets = type(g.resets) == "table" and g.resets or {}
  if not g.v then g.api, g.v = nil, 2 end -- version 1 saved D3D12 without being asked
  return g
end

local function Char()
  ns.char.gfx = type(ns.char.gfx) == "table" and ns.char.gfx or {}
  local c = ns.char.gfx
  c.toggles = type(c.toggles) == "table" and c.toggles or {}
  c.extra = type(c.extra) == "table" and c.extra or {}
  if not c.v then -- version 1 gave every character Max Quality without being asked
    if c.preset == "max" then c.preset = nil end
    c.v = 2
  end
  return c
end
G.Char = Char

-- "dungeon" inside a dungeon, raid or scenario, else "world"
function G.Mode()
  if not IsInInstance then return "world" end
  local inside, kind = IsInInstance()
  return (inside and G.instanceKinds[kind]) and "dungeon" or "world"
end

-- the preset in force: the dungeon one (if set) inside instances, else the normal one
function G.ActivePreset(mode)
  local c = Char()
  if (mode or G.Mode()) == "dungeon" and c.dungeonPreset then return c.dungeonPreset end
  return c.preset
end

-- what this character should have, in order: preset, then its render scale, more settings and bug toggles
function G.Target(mode)
  local c = Char()
  local list = {}
  local preset = G.ActivePreset(mode)
  if preset == "custom" then
    for _, e in ipairs(type(c.custom) == "table" and c.custom or {}) do list[#list + 1] = { e[1], e[2] } end
  elseif G.presets[preset or ""] then
    for _, e in ipairs(G.presets[preset].list) do list[#list + 1] = { e[1], e[2] } end
  end -- no preset: the game's own settings
  if c.renderScale then list[#list + 1] = { "RenderScale", c.renderScale } end
  for _, e in ipairs(G.extras) do
    local v = c.extra[e.cvar]
    if v ~= nil then
      list[#list + 1] = { e.cvar, v }
      for name, value in pairs(e.also or {}) do list[#list + 1] = { name, value } end
    end
  end
  for _, key in ipairs(G.toggleOrder) do
    local t, state = G.toggles[key], c.toggles[key]
    if state ~= nil then list[#list + 1] = { t.cvar, state and t.on or t.off } end
  end
  return list
end

---------------------------------------------------------------- applying

local pending = false
G.log = {} -- names set by the last apply (tests, /gfx status)

-- sets only what differs, skips CVars this client doesn't have; in combat, waits for it to end
function G.Apply()
  if InCombatLockdown and InCombatLockdown() then
    pending = true
    ns.frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    return nil
  end
  pending = false
  local c = Char()
  local mode = G.Mode()
  local changed, skipped = {}, {}
  -- a later entry for the same CVar wins (toggles over the preset)
  local final, order = {}, {}
  local function add(name, value)
    if final[name] == nil then order[#order + 1] = name end
    final[name] = value
  end
  -- back out of a dungeon: first put back what the dungeon preset replaced (matters when the normal preset is
  -- None, which sets nothing), then the normal settings on top
  local leaving = mode == "world" and type(c.restore) == "table"
  if leaving then
    for name, value in pairs(c.restore) do add(name, value) end
  end
  local target = G.Target(mode)
  for _, e in ipairs(target) do add(e[1], e[2]) end
  -- into a dungeon with its own preset: remember what it replaces, once
  if mode == "dungeon" and c.dungeonPreset and type(c.restore) ~= "table" then
    c.restore = {}
    for _, name in ipairs(order) do
      local cur = Get(name)
      if cur ~= nil then c.restore[name] = cur end
    end
  end
  for _, name in ipairs(order) do
    local cur = Get(name)
    if cur == nil then
      skipped[#skipped + 1] = name
    elseif not Same(cur, final[name]) then
      if Set(name, final[name]) then changed[#changed + 1] = name end
    end
  end
  local api = Store().api
  local cur = Get("gxApi")
  if api and cur ~= nil and tostring(cur):lower() ~= api:lower() then
    if Set("gxApi", api) then changed[#changed + 1] = "gxApi" end
  end
  if leaving then c.restore = nil end
  G.log = { changed = changed, skipped = skipped, mode = mode }
  return changed, skipped
end

-- the preset used inside dungeons, raids and scenarios; nil: the same as everywhere else
function G.SetDungeonPreset(key)
  if key == "off" or key == "none" then key = nil end
  if key and key ~= "custom" and not G.presets[key] then return false end
  local c = Char()
  if key == "custom" and type(c.custom) ~= "table" then
    ns.Print("No Custom settings saved yet: tweak the game's options, then Save current as Custom.")
    return false
  end
  c.dungeonPreset = key
  G.Apply()
  ns.Print(key and ("In dungeons and raids: " .. G.Label(key) .. ".") or "Dungeons and raids use the same settings as everywhere else.")
  if G.OnChange then G.OnChange() end
  return true
end

-- one of the more settings: value, or nil to stop managing it (the preset's or the game's default comes back)
function G.SetExtra(cvar, value)
  local e
  for _, x in ipairs(G.extras) do if x.cvar == cvar then e = x end end
  if not e then return false end
  local c = Char()
  c.extra[cvar] = value
  if value == nil then
    local preset = G.ActivePreset()
    local back
    for _, p in ipairs(G.presets[preset or ""] and G.presets[preset].list or {}) do
      if p[1] == cvar then back = p[2] end
    end
    if back == nil then
      local f = (C_CVar and C_CVar.GetCVarDefault) or GetCVarDefault
      local ok, d = pcall(f or error, cvar)
      if ok then back = d end
    end
    if back ~= nil then Set(cvar, back) end
  end
  G.Apply()
  if G.OnChange then G.OnChange() end
  return true
end

-- the next entry right (dir 1) or left (-1) in the setting's list from the current value. A value between
-- entries goes to the nearest entry that way (the lists run in order, sharpening from off to strongest).
function G.StepExtra(cvar, dir)
  local e
  for _, x in ipairs(G.extras) do if x.cvar == cvar then e = x end end
  if not e then return end
  local cur = tonumber(Get(cvar))
  if cur == nil then return ns.Print(e.label .. " isn't on this client.") end
  local vals, i = e.values, nil
  for k, v in ipairs(vals) do if math.abs(v - cur) < 0.0001 then i = k end end
  local up = vals[#vals] >= vals[1] -- the list's numbers rise left to right
  if i then
    i = i + dir
  elseif dir > 0 then
    for k = 1, #vals do if (up and vals[k] > cur) or (not up and vals[k] < cur) then i = k; break end end
  else
    for k = #vals, 1, -1 do if (up and vals[k] < cur) or (not up and vals[k] > cur) then i = k; break end end
  end
  if i and vals[i] ~= nil then G.SetExtra(cvar, vals[i]) end
end

-- what the setting shows now: the list's name for it, or the number
function G.ExtraText(e)
  local v = Get(e.cvar)
  if v == nil then return "n/a" end
  local n = tonumber(v)
  for i, x in ipairs(e.values) do
    if n and math.abs(x - n) < 0.0001 then return e.names and e.names[i] or tostring(x) end
  end
  return tostring(v)
end

ns.On("PLAYER_REGEN_ENABLED", function()
  if pending then
    ns.frame:UnregisterEvent("PLAYER_REGEN_ENABLED")
    G.Apply()
  end
end)

function G.SetPreset(key)
  if key == "none" then
    Char().preset, Char().renderScale = nil, nil
    ns.Print("No preset: the game's own settings stay as they are.")
    if G.OnChange then G.OnChange() end
    return true
  end
  if key ~= "custom" and not G.presets[key] then return false end
  local c = Char()
  if key == "custom" and type(c.custom) ~= "table" then
    ns.Print("No Custom settings saved yet: tweak the game's options, then Save current as Custom.")
    return false
  end
  c.preset = key
  c.renderScale = nil -- the preset's own render scale
  local changed = G.Apply()
  ns.Print(string.format("Preset: %s%s.", G.Label(key), changed and string.format(" (%d settings changed)", #changed) or " (after combat)"))
  if G.OnChange then G.OnChange() end
  return true
end

function G.SaveCustom()
  local c = Char()
  c.custom = {}
  for _, name in ipairs(G.Managed()) do
    local v = Get(name)
    if v ~= nil then c.custom[#c.custom + 1] = { name, v } end
  end
  c.preset, c.renderScale = "custom", nil
  ns.Print(string.format("Saved %d current settings as Custom for this character.", #c.custom))
  if G.OnChange then G.OnChange() end
end

function G.SetToggle(key, on)
  local t = G.toggles[key]
  if not t then return end
  Char().toggles[key] = on and true or false
  G.Apply()
  if G.OnChange then G.OnChange() end
end

function G.IsOn(key)
  local v = tonumber(Get(G.toggles[key].cvar))
  return v ~= nil and v > 0
end

function G.SetRenderScale(v)
  v = math.floor(v * 20 + 0.5) / 20 -- steps of 0.05
  Char().renderScale = v
  G.Apply()
  if G.OnChange then G.OnChange() end
end

function G.SetApi(key)
  local api = G.apis[key]
  if not api then return end
  Store().api = api
  G.Apply()
  ns.Print(api .. " chosen: it takes effect the next time the game starts.")
  if G.OnChange then G.OnChange() end
end

function G.Label(key)
  if key == nil or key == "none" then return "None (game settings)" end
  return key == "custom" and "Custom" or (G.presets[key] and G.presets[key].label) or tostring(key)
end

---------------------------------------------------------------- renderer reset and its log

function G.ResetRenderer()
  local g = Store()
  local entry = {
    t = time(), zone = GetZoneText and GetZoneText() or "?", sub = GetSubZoneText and GetSubZoneText() or "",
    glow = Get("bloomEnable"), sunshafts = Get("sunShafts"), ssao = Get("graphicsSSAO"), preset = Char().preset,
    -- the first logged white-out (Winterspring) had glow off: HDR and fog are next in line
    hdr = Get("HDROutput"), hdrPeak = Get("HDRPeakBrightness"), fog = Get("volumeFog"), fogLevel = Get("volumeFogLevel"),
    ffxGlow = Get("ffxGlow"), light = Get("graphicsLightMode"), format = Get("RenderFormat"), gi = Get("giQuality"),
  }
  table.insert(g.resets, entry)
  while #g.resets > RESETS_KEPT do table.remove(g.resets, 1) end
  local ok = ConsoleExec and pcall(ConsoleExec, "gxRestart")
  if not ok then ns.Print("The game didn't let the addon restart the renderer: type /console gxRestart") end
  return ok
end
LetsGetRich_ResetRenderer = function() G.ResetRenderer() end
BINDING_HEADER_LETSGETRICH = "LetsGetRich"
BINDING_NAME_LETSGETRICH_GXRESTART = "Reset renderer (gxRestart)"

function G.ResetSummary()
  local list = Store().resets
  if #list == 0 then return ns.Print("No renderer resets logged yet.") end
  local places, glowOn, hdrOn = {}, 0, 0
  for _, r in ipairs(list) do
    local where = r.zone .. (r.sub ~= "" and (": " .. r.sub) or "")
    places[where] = (places[where] or 0) + 1
    if tonumber(r.glow) and tonumber(r.glow) > 0 then glowOn = glowOn + 1 end
    if tonumber(r.hdr) and tonumber(r.hdr) > 0 then hdrOn = hdrOn + 1 end
  end
  ns.Print(string.format("%d resets logged. Glow was on for %d of them, HDR for %d.", #list, glowOn, hdrOn))
  for where, n in pairs(places) do ns.Print(string.format("  %dx %s", n, where)) end
  for i = math.max(1, #list - 4), #list do
    local r = list[i]
    ns.Print(string.format("  %s  %s  glow %s, HDR %s, sun shafts %s, SSAO %s, fog %s", date("%b %d %H:%M", r.t),
      r.zone, tostring(r.glow), tostring(r.hdr or "?"), tostring(r.sunshafts), tostring(r.ssao), tostring(r.fogLevel or "?")))
  end
end

---------------------------------------------------------------- dump

-- every CVar the client lists: value | default | help, in LetsGetRichDB.gfx.dump (written at /reload)
function G.Dump()
  local dump, n = {}, 0
  local function add(name, help)
    local value, default = Get(name), nil
    if value == nil then return end
    if C_CVar and C_CVar.GetCVarDefault then
      local ok, d = pcall(C_CVar.GetCVarDefault, name); if ok then default = d end
    elseif GetCVarDefault then
      local ok, d = pcall(GetCVarDefault, name); if ok then default = d end
    end
    dump[name] = string.format("%s|%s|%s", tostring(value), tostring(default), (tostring(help or ""):gsub("|", "/")))
    n = n + 1
  end
  local all = (C_Console and C_Console.GetAllCommands and C_Console.GetAllCommands())
    or (ConsoleGetAllCommands and ConsoleGetAllCommands())
  local cvarType = Enum and Enum.ConsoleCommandType and Enum.ConsoleCommandType.Cvar or 0
  if type(all) == "table" and #all > 0 then
    for _, c in ipairs(all) do
      if c.commandType == cvarType and c.command then add(c.command, c.help) end
    end
  else
    for _, name in ipairs(G.Managed()) do add(name) end
    for _, name in ipairs({ "gxApi", "maxFPS", "LowLatencyMode", "ResampleQuality", "ResampleSharpness", "MSAAQuality",
      "ffxAntiAliasingMode", "bloomUserMult", "volumeFogInterior", "Gamma", "Brightness", "Contrast" }) do add(name) end
  end
  Store().dump = dump
  Store().dumpTime = time()
  ns.Print(string.format("Saved %d CVars. /reload so the game writes them to disk.", n))
end

---------------------------------------------------------------- login

local applied = false
local lastMode
ns.On("PLAYER_LOGIN", function()
  Store()
  lastMode = G.Mode()
  G.Apply()
  local IsLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
  if IsLoaded and IsLoaded("KelaGraphics") then
    ns.Print("KelaGraphics is enabled too and changes the same settings (it's what turned on bloomEnable). "
      .. "Disable it in the AddOns list so the presets stick.")
  end
end)
-- every loading screen: entering or leaving a dungeon switches the preset (no polling: this event only)
ns.On("PLAYER_ENTERING_WORLD", function()
  local mode = G.Mode()
  if not applied then
    applied = true
    lastMode = mode
    ns.After(2, G.Apply) -- in case the client rewrote anything while loading
    return
  end
  if mode == lastMode then return end
  lastMode = mode
  if not Char().dungeonPreset then return end
  ns.After(1, function()
    G.Apply()
    ns.Print(mode == "dungeon" and ("Dungeon graphics: " .. G.Label(Char().dungeonPreset) .. ".")
      or ("Graphics back to " .. G.Label(Char().preset) .. "."))
  end)
end)

function G.Status()
  local c = Char()
  local parts = {}
  for _, key in ipairs(G.toggleOrder) do
    parts[#parts + 1] = G.toggles[key].label .. " " .. (G.IsOn(key) and "on" or "off")
  end
  ns.Print(string.format("Preset %s, render scale %s. API %s (chosen %s). %s.", G.Label(c.preset),
    tostring(Get("RenderScale")), tostring(Get("gxApi")), Store().api or "not set", table.concat(parts, ", ")))
  if G.log.skipped and #G.log.skipped > 0 then
    ns.Print("Not on this client (skipped): " .. table.concat(G.log.skipped, ", "))
  end
end

SLASH_LETSGETRICHGFX1 = "/gfx"
SlashCmdList.LETSGETRICHGFX = function(msg)
  msg = (msg or ""):lower():match("^%s*(.-)%s*$")
  local cmd, arg = msg:match("^(%S*)%s*(.-)$")
  if cmd == "" then
    ns.GraphicsUI.Toggle()
  elseif G.presets[cmd] or cmd == "custom" or cmd == "none" then
    G.SetPreset(cmd)
  elseif G.toggles[cmd] and (arg == "on" or arg == "off") then
    G.SetToggle(cmd, arg == "on")
    ns.Print(G.toggles[cmd].label .. " " .. arg .. ".")
  elseif cmd == "reset" then
    G.ResetRenderer()
  elseif cmd == "resets" then
    G.ResetSummary()
  elseif cmd == "dump" then
    G.Dump()
  elseif cmd == "status" then
    G.Status()
  elseif cmd == "save" then
    G.SaveCustom()
  elseif cmd == "dungeon" and (arg == "off" or G.presets[arg] or arg == "custom") then
    G.SetDungeonPreset(arg)
  elseif cmd == "more" then
    ns.GraphicsUI.ToggleMore()
  elseif cmd == "api" and G.apis[arg] then
    G.SetApi(arg)
  elseif cmd == "scale" and tonumber(arg) then
    G.SetRenderScale(tonumber(arg))
    ns.Print("Render scale " .. tostring(Get("RenderScale")) .. ".")
  else
    ns.Print("/gfx (panel)  more (more settings)  max|balanced|bg|custom|none  dungeon max|balanced|bg|custom|off  "
      .. "glow|sunshafts|ssao|hdr on|off  scale 1.5  api dx12|dx11  save  reset  resets  dump  status")
  end
end
