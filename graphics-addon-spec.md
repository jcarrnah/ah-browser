# GraphicsPro: spec for a WoW Forever graphics addon

Build a new addon at `addon/GraphicsPro/`, following the conventions of the other addons in this repo
(`## Interface: 16001`, `## Author: jcarr`, `local addonName, ns = ...`, luajit tests in `tests/` that stub the
WoW API, installed with `install.ps1 -Name GraphicsPro`). The game is at `C:\BNET\World of Warcraft\_forever_`.

## Why

1. **Make the game look as good as possible.** The PC is a Ryzen 7 9800X3D + RTX 5090 on 4K 240 Hz HDR monitors, so
   performance is not the limit. KelaGraphics was tried and made little visible difference, because it mostly sets
   what the sliders already set. This addon should go beyond the sliders (render scale, view distance past the max,
   ground clutter, and so on) and be clickable.
2. **Two clients at once, one install.** Both clients share `WTF\Config.wtf`, so graphics settings overwrite each
   other. Fix: store a preset **per character** and apply it at login, so it no longer matters what the shared
   config says.
3. **The "light leak" bug.** On DX12 with HDR and Fullscreen (Windowed), the world sometimes gets brighter and brighter
   until it is pure white (UI, nameplates and minimap still draw). `/console gxRestart` fixes it for a while. Turning
   Windows HDR off mid-glitch does not. Prime suspect is Glow (`ffxGlow`, the bloom effect), then Sunshafts and SSAO.
   The addon should make it quick to test those and quick to recover.
4. **Graphics API keeps resetting to auto-detect.** The user wants DX12 (or DX11 if that turns out to fix the bug).
   The addon should re-apply the chosen `gxApi` at login, so the reset never sticks.

## Step 1: find the real CVar names first

WoW Forever is Classic-based but customized, so don't trust CVar names from memory or from retail. Build a
`/gfx dump` command first that saves every CVar to `GraphicsProDB.dump`
(use `C_CVar.GetCVarInfo` / `GetCVarInfo`, or iterate `ConsoleGetAllCommands()` if it exists) with its current value,
default and description. The user then runs it, `/reload`s, and you read
`WTF\Account\<ACCOUNT>\SavedVariables\GraphicsPro.lua` to confirm names and ranges before writing the presets.
At runtime, check that a CVar exists before setting it, and skip unknown ones without errors.

CVars expected to matter (verify each one):

| Area | Likely CVars |
|---|---|
| Sharpness | `renderScale` (try 1.5 to 2.0 at 4K), `ResampleQuality`, `ResampleSharpness` |
| Anti-aliasing | `MSAAQuality`, `ffxAntiAliasingMode` |
| Distance | `graphicsViewDistance`, `farclip` (push past the slider max), `horizonStart` |
| World detail | `graphicsEnvironmentDetail`, `graphicsGroundClutter`, `groundEffectDensity`, `groundEffectDist` |
| Lighting/effects | `graphicsShadowQuality`, `graphicsSSAO`, `graphicsSunshafts`, `graphicsDepthEffects`, `graphicsLiquidDetail`, `graphicsParticleDensity`, `graphicsSpellDensity`, `graphicsProjectedTextures`, `graphicsTextureResolution` |
| Bug suspects | `ffxGlow`, `graphicsSunshafts`, `graphicsSSAO` |
| API / frame rate | `gxApi`, `maxFPS`, `maxFPSBk`, `LowLatencyMode` |
| Image | `Gamma`, `Contrast`, `Brightness` (only if they exist; leave HDR to Windows) |

## Features

**Panel** (`/gfx` and a minimap or AddOn Compartment button; an Interface Options entry is a bonus):
- Preset buttons: **Max Quality**, **Balanced**, **Background Client** (low settings, `maxFPSBk` 30, for an
  alt sitting in the second window), and **Custom** (whatever the user tweaks).
- Bug-test toggles, one click each: Glow, Sunshafts, SSAO. Show the current state of each.
- Render scale slider with the live value.
- Graphics API dropdown (DX12 / DX11). Note that it applies after a restart.
- **Reset renderer** button that runs `ConsoleExec("gxRestart")`.
- Shows which preset this character uses, and a **Save current settings as Custom** button.

**Per-character profiles:** `## SavedVariablesPerCharacter: GraphicsProCharDB` stores the preset name and any custom
values. `## SavedVariables: GraphicsProDB` holds shared preset definitions and the dump.
On `PLAYER_LOGIN` (and again after `PLAYER_ENTERING_WORLD` the first time, in case the client overwrites anything),
apply the character's preset. Apply only CVars that differ from the current value, to avoid needless resets.
If a change happens in combat, queue it until `PLAYER_REGEN_ENABLED`.

**Keybind:** `Bindings.xml` with a "Reset renderer (gxRestart)" binding so the white-out is one keypress away.

**Slash commands:** `/gfx` (panel), `/gfx max|balanced|bg|custom`, `/gfx glow on|off`, `/gfx reset` (gxRestart),
`/gfx dump`, `/gfx status` (prints preset, API and the bug-suspect toggles).

**Bug log (small, useful):** whenever Reset renderer is used, log the time, zone, subzone and the current
Glow, Sunshafts and SSAO state to `GraphicsProDB.resets` (keep the last 50). That shows whether the bug follows a
setting or a place. Add a `/gfx resets` command that prints a summary.

## Things to verify in game, don't assume

- Whether `ConsoleExec("gxRestart")` works from an addon on this client (fall back to telling the user to type
  `/console gxRestart` if it's blocked).
- Whether any graphics CVar is protected in combat on this client.
- Whether `gxApi` set by `SetCVar` survives the client's auto-detect on the next launch.
- Valid ranges (`renderScale`, `farclip`) from the dump, not guesses.

## Tests

`tests/apply_test.lua` in the RXPTweaks style: stub `GetCVar`/`SetCVar`/`C_CVar`, `CreateFrame`,
`InCombatLockdown`, `UnitName`, `GetRealmName`, and check that:
- the right preset applies per character,
- only changed CVars are set,
- unknown CVars are skipped,
- changes in combat are queued and applied after combat,
- the reset log is capped at 50.

## Working order

1. Skeleton + `/gfx dump`. User runs it, you read the dump.
2. Presets and per-character apply, with tests.
3. Panel, bug toggles, Reset renderer button and keybind.
4. Reset log.
