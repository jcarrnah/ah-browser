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

### One at a time

For customers who don't like strangers hopping on their portal: **Setup > Group > One at a time**. "Busy" means someone is invited, or is in the group and hasn't gone through yet.

- **Line up:** a new request while you're busy waits its turn. They get a whisper with their place ("you're #1 in line"), and are invited automatically once the current customer is through. The queue shows "In line #1"; its ... menu has "Invite now" to skip the line. People who wait longer than **Drop from line after** are dropped.
- **Skip:** new requests are ignored while you're busy, with no cooldown, so they're picked up if they ask again once you're free.
- **Off:** everyone is invited, up to the max customers at once.

### Invite keyword

A whisper only gets an invite when it has the keyword (default `inv`, set it under **Settings > Invite keyword**). `inv` on its own is enough, and `inv uc` names the city too. The match is on whole words, so "invite" doesn't count for `inv`.

A port whisper without the keyword gets a reply with the keyword and no invite. Ordinary chat whispers get no reply. Requests in Trade, General and /say don't need the keyword. Turn off **Whispers need the keyword** to go back to inviting on any port whisper.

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
- **Setup:** a side menu of pages:
  - **General:** what to listen to, feedback, safety (AFK guard, pause when AFK or in an instance, dry run), window size
  - **Invites:** who to invite, the invite keyword, unclear requests, limits
  - **Pricing:** price, pay first, unpaid timeout, lowball offers
  - **Group:** raid conversion, star, removal flag, automatic whispers
  - **Advert:** edit it, see exactly what Trade will see, switch back to the smart advert, post it
  - **Messages:** pick a whisper from the list (grouped Joining / Portal / Payment / After), edit it with a live preview, click a placeholder to insert it. "Don't send" empties it.
  - **Filters:** see below
- **Placeholders** for every whisper and the advert: `{name} {city} {cities} {where} {price} {paid} {owed}`. The advert also has placeholders that follow your setup:
  - `{portals}`: "portal to Orgrimmar" for one city, "portals to Orgrimmar or Thunder Bluff" for several
  - `{pricing}`: your price ("1g", or "1g each" for several cities), or "tips welcome" when the price is 0
  - `{ask}`: `whisper "inv" for an invite` for one city, `whisper "inv" and your city` for several (without the keyword: "whisper me for an invite" / "whisper me your city")
  - `{keyword}`: the invite keyword

  When you can only send people to one city, a request that doesn't name a city goes there, without a "where to?" whisper.
- **Filters** (Setup > Filters): always-trigger phrases, blocked words, extra city nicknames and banned players.

## Tests

The tests run outside the game with LuaJIT (Lua 5.1, the same as WoW). Run them from this folder:

    luajit tests/parse_test.lua   # chat detection
    luajit tests/sim_test.lua     # whole addon against a fake game API
