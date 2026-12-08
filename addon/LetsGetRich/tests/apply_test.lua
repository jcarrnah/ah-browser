-- luajit tests/apply_test.lua   (run from the addon folder)
dofile("tests/stubs.lua")

-- a client with most of the CVars (farclip missing: skipped without errors)
local ns = Load()
local G = ns.Graphics
for _, name in ipairs(G.Managed()) do CVars[name] = "0" end
CVars.farclip = nil
CVars.gxApi = "auto"
CVars.RenderScale = "1"

LetsGetRichDB, LetsGetRichCharDB = nil, nil
Fire("ADDON_LOADED", "LetsGetRich")
Fire("PLAYER_LOGIN")

check("no preset until chosen", G.Char().preset == nil)
check("nothing changed at login", CVars.graphicsViewDistance == "0" and CVars.gxApi == "auto")

-- version 1 saved max and D3D12 for everyone: forgotten once
LetsGetRichDB, LetsGetRichCharDB = { gfx = { api = "D3D12" } }, { gfx = { preset = "max" } }
Fire("ADDON_LOADED", "LetsGetRich")
Fire("PLAYER_LOGIN")
check("old default max dropped", G.Char().preset == nil and LetsGetRichDB.gfx.api == nil and CVars.graphicsViewDistance == "0")
LetsGetRichDB.gfx.api = "D3D12"

G.SetPreset("max")
check("max applied", CVars.graphicsViewDistance == "10" and CVars.RenderScale == "1")
check("unknown CVar skipped", CVars.farclip == nil)
local skippedFar = false
for _, n in ipairs(G.log.skipped) do if n == "farclip" then skippedFar = true end end
check("reported as skipped", skippedFar)
check("gxApi set to DX12", CVars.gxApi == "D3D12")
check("bloom off", CVars.bloomEnable == "0")

-- applying again changes nothing
SetCalls = {}
G.Apply()
check("only changed CVars are set", #SetCalls == 0)
CVars.graphicsSSAO = "1"
G.Apply()
check("one drifted CVar reset", #SetCalls == 1 and SetCalls[1] == "graphicsSSAO" and CVars.graphicsSSAO == "4")
CVars.RenderScale = "1.00000"
SetCalls = {}
G.Apply()
check("numeric compare", #SetCalls == 0)

-- per character: another character's saved preset
local mainChar = LetsGetRichCharDB
LetsGetRichCharDB = { gfx = { preset = "bg" } }
Fire("ADDON_LOADED", "LetsGetRich")
Fire("PLAYER_LOGIN")
check("bg preset for the alt", CVars.graphicsViewDistance == "1" and CVars.maxFPSBk == "30")
LetsGetRichCharDB = mainChar
Fire("ADDON_LOADED", "LetsGetRich")
Fire("PLAYER_LOGIN")
check("main back to max", CVars.graphicsViewDistance == "10")

-- toggles override the preset, per character
G.SetToggle("glow", true)
check("glow on", CVars.bloomEnable == "1" and G.IsOn("glow"))
G.SetToggle("sunshafts", false)
check("sun shafts off", CVars.sunShafts == "0" and not G.IsOn("sunshafts"))
G.SetPreset("balanced")
check("toggles survive a preset change", CVars.bloomEnable == "1" and CVars.sunShafts == "0")
check("balanced applied", CVars.graphicsViewDistance == "8")

-- render scale
G.SetRenderScale(1.83)
check("render scale in steps", CVars.RenderScale == "1.85")

-- combat: queued until it ends
combat = true
G.SetPreset("max")
check("nothing in combat", CVars.graphicsViewDistance == "8")
combat = false
Fire("PLAYER_REGEN_ENABLED")
check("applied after combat", CVars.graphicsViewDistance == "10")

-- custom
CVars.graphicsViewDistance = "6"
G.SaveCustom()
check("custom saved", G.Char().preset == "custom")
CVars.graphicsViewDistance = "9"
G.Apply()
check("custom applied", CVars.graphicsViewDistance == "6")
SlashCmdList.LETSGETRICHGFX("none")
CVars.graphicsViewDistance = "3"
G.Apply()
check("/gfx none leaves settings alone", G.Char().preset == nil and CVars.graphicsViewDistance == "3")

-- API choice
G.SetApi("dx11")
check("dx11", CVars.gxApi == "D3D11")

-- reset log capped at 50
for i = 1, 60 do G.ResetRenderer() end
check("reset log capped", #LetsGetRichDB.gfx.resets == 50)
check("reset logs zone and glow", LetsGetRichDB.gfx.resets[1].zone == "Orgrimmar" and LetsGetRichDB.gfx.resets[1].glow == "1")

-- slash command
SlashCmdList.LETSGETRICHGFX("bg")
check("/gfx bg", G.Char().preset == "bg")
SlashCmdList.LETSGETRICHGFX("glow off")
check("/gfx glow off", CVars.bloomEnable == "0")
check("/gfx status runs", pcall(SlashCmdList.LETSGETRICHGFX, "status"))
check("/gfx resets runs", pcall(SlashCmdList.LETSGETRICHGFX, "resets"))
check("/gfx dump (fallback list)", pcall(SlashCmdList.LETSGETRICHGFX, "dump") and LetsGetRichDB.gfx.dump.graphicsViewDistance ~= nil)

finish("apply_test")
