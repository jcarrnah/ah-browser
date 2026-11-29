# PortalPro

A portal-selling desk for WoW Forever (interface 16001). It replaces ThicPortals, TaxiRide and PortalSeller, so turn those off.

`/pp` opens the window. `/pp on`, `/pp off`, `/pp ad` and `/pp test <message>` also work.

## Who gets invited

A request is skipped when:

- it names a city you have no portal for
- it names the city you're standing in
- it says the rider is somewhere else ("from UC to Org", "UC > Org", "in TB need UC", "org @uc", "im in uc")
- it's an advert (WTS, selling), group or dungeon talk (LFM, tank, SFK...), a summon, or comes from a mage
- the player is banned, or the message has one of your blocked words

"uc or org" picks a city you can do that isn't the one you're in.

Trade is shared by every capital, so a Trade call that doesn't say where the rider is could come from anywhere. **Settings > Trade, no start city** decides what happens:

- **Invite:** invite them; the join whisper says where you are
- **Ask first:** whisper them and invite on "yes"
- **Skip:** ignore it

If an invited customer later says "im in UC" while you're in Org, they get a polite whisper and are removed from the group.

Every request shows up in **Activity** with the reason it was or wasn't invited, plus an "Invite anyway" button.

## Charging a price

Set **Settings > Numbers > Price in silver** (0 means tips only). With a price set:

- the join whisper says the price
- the queue shows "Owes 2g", or "Paid 1g, owes 1g"
- **Pay before portal:** the portal button stays locked (greyed out) until they've paid in full. The quick-cast buttons at the top always work, as a manual override.
- **Remove if unpaid after (s):** they get a reminder halfway, then are removed with a whisper. 0 turns this off.
- **Ban if they skip paying:** anyone who takes a portal without trading anything goes on the ban list
- a short payment gets an "X to go" whisper, and full payment gets "opening your portal now"

## Window

- **Queue:** one row per customer, with:
  - a one-click portal button (it also puts a star on you)
  - a target-and-trade button
  - a city picker, whisper, remove and ban
  - along the top: a quick-cast button for each portal you know, your rune count and an Advertise button
- **Activity:** every decision and its reason.
- **Stats:** gold today, last 7 days and all time; trips, average tip, by destination, top tippers and recent customers.
- **Settings:** what to listen to, who to invite, group flow, safety (AFK guard, pause when AFK or in an instance, dry run) and number limits.
- **Messages:** every whisper and the advert, with `{name} {city} {cities} {where}`.
- **Filters:** always-trigger phrases, blocked words, extra city nicknames and banned players.

## Tests

The tests run outside the game with LuaJIT (Lua 5.1, the same as WoW). Run them from this folder:

    luajit tests/parse_test.lua   # chat detection
    luajit tests/sim_test.lua     # whole addon against a fake game API
