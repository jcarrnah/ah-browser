-- luajit tests/dungeon_test.lua   (run from the addon folder)
dofile("tests/stubs.lua")
local ns = Load()
local G = ns.Graphics
for _, name in ipairs(G.Managed()) do CVars[name] = "0" end
CVars.gxApi = "auto"
CVars.RenderScale = "1"
CVars.graphicsViewDistance = "5"
CVars.farclip = "7000"
CVarDefaults = { farclip = "1000" }

LetsGetRichDB, LetsGetRichCharDB = nil, nil
Fire("ADDON_LOADED", "LetsGetRich")
Fire("PLAYER_LOGIN")
Fire("PLAYER_ENTERING_WORLD")

-- dungeon preset with no normal preset: switch in, then put back exactly what was there
G.SetDungeonPreset("bg")
check("still world settings outside", CVars.graphicsViewDistance == "5")
instance = "party"
Fire("PLAYER_ENTERING_WORLD")
check("bg in the dungeon", G.Mode() == "dungeon" and CVars.graphicsViewDistance == "1" and CVars.farclip == "2000")
check("announced", Chat[#Chat]:find("Dungeon graphics") ~= nil)
instance = nil
Fire("PLAYER_ENTERING_WORLD")
check("restored on the way out", CVars.graphicsViewDistance == "5" and CVars.farclip == "7000")
check("restore cleared", G.Char().restore == nil)

-- with a normal preset: back to it
G.SetPreset("balanced")
instance = "raid"
Fire("PLAYER_ENTERING_WORLD")
check("bg in the raid", CVars.graphicsViewDistance == "1")
instance = nil
Fire("PLAYER_ENTERING_WORLD")
check("balanced outside", CVars.graphicsViewDistance == "8")

-- battlegrounds and arenas don't count
instance = "pvp"
SetCalls = {}
Fire("PLAYER_ENTERING_WORLD")
check("pvp is world", G.Mode() == "world" and #SetCalls == 0)
instance = nil
Fire("PLAYER_ENTERING_WORLD")

-- dungeon preset off: nothing switches
G.SetDungeonPreset("off")
instance = "party"
SetCalls = {}
Fire("PLAYER_ENTERING_WORLD")
check("no switch when off", #SetCalls == 0 and CVars.graphicsViewDistance == "8")
instance = nil
Fire("PLAYER_ENTERING_WORLD")

-- more settings: step, override the preset, clear
G.StepExtra("farclip", 1)
check("farclip stepped up from balanced's 10000", CVars.farclip == "14000" and G.Char().extra.farclip == 14000)
G.SetPreset("max")
check("extra beats the preset", CVars.farclip == "14000")
G.SetExtra("farclip", nil)
check("cleared: preset value back", CVars.farclip == "20000")
G.SetPreset("none")
G.SetExtra("farclip", 5000)
G.SetExtra("farclip", nil)
check("cleared with no preset: game default", CVars.farclip == "1000")
CVars.maxFPS, CVars.useMaxFPS = "200", "0"
G.StepExtra("maxFPS", -1)
check("fps cap turns its switch on", CVars.maxFPS == "165" and CVars.useMaxFPS == "1")
CVars.ResampleSharpness = "0.2"
G.StepExtra("ResampleSharpness", 1)
check("sharpening steps along its list", CVars.ResampleSharpness == "0")
check("names shown", G.ExtraText(G.extras[18]) == "Max")
G.StepExtra("ResampleSharpness", 1)
check("end of the list stays", CVars.ResampleSharpness == "0")
CVars.farclip = "6000"
G.Char().extra.farclip = nil
G.StepExtra("farclip", -1)
check("between values: nearest below", CVars.farclip == "5000")
check("/gfx dungeon max", pcall(SlashCmdList.LETSGETRICHGFX, "dungeon max") and G.Char().dungeonPreset == "max")
check("hdr toggle", pcall(SlashCmdList.LETSGETRICHGFX, "hdr off") and CVars.HDROutput == "0")

finish("dungeon_test")
