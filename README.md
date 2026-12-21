# wow-lets-get-rich

- `addon/LetsGetRich/`: shares AH prices between your WoW accounts on every `/reload`, collects item names for the
  AH Browser site, and keeps graphics presets per character (`/gfx`). Replaces AHSnap (it no longer scans: Crafter's
  Journal and Auctionator do).
- `addon/RXPTweaks/`: makes RestedXP's targeting macro skip corpses; `/rxpt add <name>` adds your own targets
  (install with `install.ps1 -Name RXPTweaks`).
- PortalPro has its own repo now: `..\portalpro`.
- `tools/ahsnap.py` + `site/`: the AH Browser site, https://ah.clipp-y.com.

Install with `powershell -ExecutionPolicy Bypass -File install.ps1` (a link from the game's AddOns folder to
`addon\LetsGetRich`, so edits are live after `/reload`). Tests: `luajit tests/<name>_test.lua` from the addon's folder.

## LetsGetRich

**Shared AH prices.** `auctionator-sync` (its own repo, next to this one) merges Auctionator, Crafter's Journal and
OneForAll's AH data across the accounts' saved files whenever one saves. A running client can't see that merge:
`/reload` saves its in-memory copy over the merged file and loads it back. So the sync also writes
`addon/LetsGetRich/Shared.lua` (recent data only, not in git), which `/reload` reads fresh, and the addon merges it in
memory at load: Auctionator's prices (tooltips, and everything that asks Auctionator: Crafter's Journal, Disenchantry,
ForeverRoutes, OneForAll's calculators), Crafter's Journal's scans, history and investment prices, and OneForAll's
Cheap Upgrade scan. Scan on one account, `/reload` there, `/reload` the other: done. `/lgr` shows what the last load
took.

**Item names for the site.** After login it looks up, a few per second, every item in the latest Crafter's Journal
scan it hasn't seen, into `LetsGetRichDB.items`. `/lgr items` shows the count.

**Graphics** (`/gfx`, or the AddOns compartment button): a preset per character (Max Quality, Balanced, Background
Client, or Custom saved from your current settings) applied at login, so two clients sharing `Config.wtf` stop
overwriting each other. White-out tests: Glow (`bloomEnable`, a hidden Forever switch that KelaGraphics turned on, the
prime suspect), Sun shafts, SSAO. Render scale slider, DX12/DX11 (kept at login, applies after a restart), Reset
renderer (`gxRestart`, also a key binding under AddOns) with a log of where it happened (`/gfx resets`). `/gfx dump`
saves every CVar with its default to check names and ranges. KelaGraphics changes the same settings: keep it disabled.

**Characters for the site** (`Character.lua`): at login and every `/reload` or logout it saves each character's gear,
the gear in its bags (and in the bank, as of the last time the bank was open), quest log and finished quests, plus OneForAll's BiS lists for the class (through OneForAll's public API), for the site's
Character page. The site is behind Cloudflare Access, since this is personal.

## AH Browser site

1. Scan with Crafter's Journal (or Auctionator) as usual, then `/reload` or log out.
2. auctionator-sync's watcher merges, then runs `python tools\ahsnap.py auto`: it adds the new scan to `site/data`
   and deploys to Cloudflare. Nothing to click. (`publish.cmd` does it by hand; `preview.cmd` serves it locally at
   http://localhost:8788.)

Without scanning: Crafter's Journal's Windows app keeps the latest scan any player uploaded of your auction house in
the `CraftersJournalData` addon folder. The watcher sees that file change and adds the scan to the site too, when it's
at least 2 hours newer than the last one there and not a partial scan. Your own scans are always added.

The watcher is set up with:

    python ..\auctionator-sync\auctionator_sync.py --install --after "python \"<this repo>\tools\ahsnap.py\" auto"

What the site shows: every item in the latest scan with search, category, slot, rarity and level filters. **Lowest**:
the cheapest unit price. **Market**: the price 15% into the stock (from Crafter's Journal's price ladder where it has
one, else its median, else the lowest). **vs usual**: market against its median over the last 14 days. An item's page
has the price ladder and a history chart. While the Darkmoon Faire is up (first Friday of the month through the
Sunday after next; add `&dmf=1` to the address to see it any time), Home ranks the ticket turn-ins
(`site/darkmoon.json`, WoW Forever's ticket counts) by tickets per silver, buying one turn-in at the lowest buyouts. Icons and tooltips come from Wowhead's Classic database; items Wowhead doesn't
know still show.

**Farm maps**: each zone's "Map ›" shows where to farm: the mobs that drop its materials circled where they spawn in
groups (numbered, ranked by value per kill = drop chance × market price), roaming skinning mobs' patrol paths, and herb
and ore nodes as dots. `python tools\grind.py` builds `site/grind.json` and `site/maps/` from QuestieDB's Forever
database in the game folder (`tools/questie.py` reads it); rerun it after Questie updates or after changing
`farming.json`, then deploy. Map pictures are Wowhead's Classic zone maps; Forever's new zones have none yet.

**Character page**: each character's gear against OneForAll's pre-raid BiS list for a spec (guessed from your gear,
changeable), the upgrades ranked above it with where they come from (AH price, dungeon boss, quest reward), and the
dungeons around your level with their quests marked done / in your log / can take, and the upgrades that drop there.
Each slot also shows its enchant against OneForAll's BiS enchant. **Farm plan** ranks the dungeons you can run by the
chance a clear drops an upgrade (OneForAll's drop chances; 10% assumed where it has none), weighted by how far each
item moves you up the list; a dungeon's plan page lists its upgrades by boss with drop chances, its quests with how far
along each prerequisite chain you are (Wowhead Forever links), and the keys it needs.
The page has four tabs: **Overview** (biggest upgrades: the largest jumps up a slot's list, what you can wear and
get most easily first, after any piece in your bags or bank that beats what you wear ("equip it"); the top of the
farm plan; enchants still to do), **Gear** (every slot; a better piece you carry is shown, and what you carry is never listed as an upgrade to get), **Dungeons** (opened
when a quest of it is in your log) and **Quest log**.
`luajit tools\dungeons.lua` rebuilds `site/dungeons.json` and `site/enchants.json` from OneForAll's data files after
OneForAll updates. `python tools\questrewards.py` rebuilds `site/quests.json` (every quest that rewards an item on a BiS
list, with its prerequisites and who gives it where) for the Overview's **Quest upgrades**: the quest rewards that beat
what you wear, best BiS rank first, tagged when it's a dungeon or raid quest, with the first step of the chain still to do.
Dungeon Set 1 → 2 (T0 → T0.5) quests are tagged too, with the set pieces they take (✓ worn or carried); the Gear tab marks a worn
set piece with the quest that upgrades it. Forever gave those Set 2 pieces new item ids and copied the quests (84xxx):
the tool maps them by name, or by the reward container they come out of (QuestieDB) where Forever renamed the piece.
`python tools\sources.py` rebuilds `site/sources.json`: where every other BiS item comes from (crafted, with its reagents
and pattern; PvP; reputation; Undermine Reals; vendor; mob; container; world drop). Upgrades carry that label, crafted
ones the materials at today's AH prices, and the Character page can hide PvP, world drops, and anything you could only
buy above a gold cap (crafted items: their materials). The filters are remembered in the browser.
Faction gear comes in an Alliance and a Horde version (Theramore Pauldrons / Darkspear Pauldrons, Highlander's /
Defiler's, Stormpike / Frostwolf): sources.json pairs them (same slot, standing and item kind), so a character's lists
show their own side's piece. **Rep to farm** (Overview) groups the reputation gear on your lists that beats what you
wear by faction, with the standing each piece needs; battleground reputations are tagged and count as PvP.

**Flips** (Home) use what an item has actually been selling at, not its asking price: `sold` / `sell` in latest.json
guess sales from the stock dropping between scans (cheapest listings first; expired auctions look the same, so it's
rough). An item needs about 3 sales in the 14-day window to count, so a listing that sits unsold for weeks at 400g
never makes a cheaper one look like a flip. The resale price is also capped at `recent` (the median of the last 3 scans),
so prices that have been falling for days don't show up as bargains.
Flips are planned for low risk (`planFlip` in app.js): buy the n cheapest units and relist them as the cheapest
listing left, at the resale price or a copper under the next listing, so nothing is listed below yours. Sales per day
are the stock drops × 0.5 (expiries look like sales) over the window, and the n units must sell within 3 days. A flip
also needs 20%+ of the gold put in and 10s+ per unit, a price that isn't falling (last 3 scans under 85% of the usual
or of a day ago) and stock that isn't flooding (1.5x a day ago). Items without a price breakdown in the scan qualify
only when a single unit is listed.

**Disenchant flips** (Home): gear listed below what its disenchant materials sell for (market price after the 5% cut),
with the Enchanting skill it takes (the Classic rule by item level) and how many are listed under that value.
`luajit tools\disenchant.lua` rebuilds `site/disenchant.json` from OneForAll's disenchant table (Classic chances, an
estimate: Forever may differ). Values count the low end of each "1-2" roll: three ilvl 61 epics gave 1 Nexus
Crystal each on Forever.

`site/data` is the history (each scan is appended; it isn't in git, so keep the folder). It includes the old AHSnap
scans. Item details are kept in `site/data/items-meta.json`.

**Hosting**: the `ah-browser` Cloudflare Worker serves `site/` at https://ah.clipp-y.com (`wrangler.jsonc`).
`python tools\ahsnap.py deploy` after changing the site itself. Wrangler must be logged in (`npx wrangler login`).
