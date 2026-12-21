#!/usr/bin/env python3
"""AH Browser: turns Crafter's Journal's saved AH scans into the static site in site/.

    python tools/ahsnap.py              read new scans into site/data (same as "ingest")
    python tools/ahsnap.py serve        ingest, then preview the site at http://localhost:8788
    python tools/ahsnap.py publish      ingest and deploy to ah.clipp-y.com
    python tools/ahsnap.py auto         ingest; deploy only if there was a new scan or character data (auctionator-sync runs this)
    python tools/ahsnap.py deploy       ingest and deploy (after changing the site itself)
    python tools/ahsnap.py --wow "D:\\Games\\World of Warcraft\\_forever_" ...   another install

WoW writes addon data to disk only on /reload, logout or exit, so a scan shows up here after one
of those. site/data is the history (each new scan is appended to it; it isn't in git): keep that folder
and nothing is lost. Standard library only.
"""

import argparse
import functools
import glob
import http.server
import json
import os
import re
import subprocess
import sys
import time
import webbrowser

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SITE = os.path.join(ROOT, "site")
DATA = os.path.join(SITE, "data")
DEFAULT_WOW = r"C:\BNET\World of Warcraft\_forever_"
SHARDS = 64          # history files per realm (itemID % SHARDS)
MARKET_DEPTH = 0.15  # market price = the unit price this far into the stock (skips a few odd listings)
COMMUNITY_LEAD = 2 * 3600  # a community scan is added only when this much newer than our last one (each adds ~180 KB of history)
USUAL_DAYS = 14      # "usual" price = median market price over this many days before the scan
RECENT_SCANS = 3     # "recent" price = median market price over the last this-many scans, this one included (catches falling prices)


# ---------------------------------------------------------------- SavedVariables (Lua) reader

_TOKEN = re.compile(r"""
    \s+ | --[^\n]*
  | (?P<str>"(?:[^"\\]|\\.)*")
  | (?P<num>-?(?:0[xX][0-9a-fA-F]+|\d+\.?\d*(?:[eE][-+]?\d+)?|\.\d+))
  | (?P<name>[A-Za-z_][A-Za-z0-9_]*)
  | (?P<sym>[{}\[\]=,;])
""", re.X)
_ESC = re.compile(r'\\(\d{1,3}|.)', re.S)
_ESC_MAP = {"n": "\n", "r": "\r", "t": "\t", "\\": "\\", '"': '"', "'": "'", "\n": "\n"}


def _unescape(raw):
    if "\\" not in raw:
        return raw
    out = _ESC.sub(lambda m: chr(int(m.group(1))) if m.group(1).isdigit() else _ESC_MAP.get(m.group(1), m.group(1)), raw)
    try:  # decimal escapes are bytes of UTF-8 text
        return out.encode("latin-1").decode("utf-8")
    except (UnicodeEncodeError, UnicodeDecodeError):
        return out


def _tokens(text):
    pos, n = 0, len(text)
    while pos < n:
        m = _TOKEN.match(text, pos)
        if not m:
            raise ValueError("unexpected character %r at offset %d" % (text[pos], pos))
        pos = m.end()
        kind = m.lastgroup
        if kind == "str":
            yield "str", _unescape(m.group(kind)[1:-1])
        elif kind == "num":
            s = m.group(kind)
            if s.lower().lstrip("-").startswith("0x"):
                yield "num", int(s, 16)
            else:
                f = float(s)
                yield "num", int(f) if f.is_integer() else f
        elif kind:
            yield kind, m.group(kind)
    yield "end", None


def parse_saved_variables(text):
    """{global name: value}. Lua tables become dicts, or lists when they are 1..n arrays."""
    toks = _tokens(text)
    cur = next(toks)

    def advance():
        nonlocal cur
        prev, cur = cur, next(toks)
        return prev

    def expect(sym):
        if cur != ("sym", sym):
            raise ValueError("expected %r, got %r" % (sym, cur[1]))
        advance()

    def value():
        kind, val = cur
        if kind in ("str", "num"):
            advance()
            return val
        if kind == "name" and val in ("true", "false", "nil"):
            advance()
            return None if val == "nil" else val == "true"
        if cur == ("sym", "{"):
            return table()
        raise ValueError("unexpected token %r" % (val,))

    def table():
        expect("{")
        out, auto = {}, 0
        while cur != ("sym", "}"):
            if cur == ("sym", "["):
                advance()
                key = value()
                expect("]")
                expect("=")
                out[key] = value()
            elif cur[0] == "name" and cur[1] not in ("true", "false", "nil"):
                key = advance()[1]
                expect("=")
                out[key] = value()
            else:
                auto += 1
                out[auto] = value()
            if cur in (("sym", ","), ("sym", ";")):
                advance()
        expect("}")
        n = len(out)
        if n and all(isinstance(k, int) for k in out) and min(out) == 1 and max(out) == n:
            return [out[i] for i in range(1, n + 1)]
        return [] if not n else out

    result = {}
    while cur[0] != "end":
        if cur[0] != "name":
            raise ValueError("expected a variable name, got %r" % (cur[1],))
        name = advance()[1]
        expect("=")
        result[name] = value()
    return result


# ---------------------------------------------------------------- files

def slug(realm_key):
    return re.sub(r"[^a-z0-9]+", "-", realm_key.lower()).strip("-")


def load(path, default):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except FileNotFoundError:
        return default


def save(path, obj):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(obj, f, ensure_ascii=False, separators=(",", ":"))
    os.replace(tmp, path)


def as_list(v):
    if isinstance(v, list):
        return v
    if isinstance(v, dict):
        return [v[k] for k in sorted(v)]
    return []


def num(s):
    try:
        return int(s)
    except (TypeError, ValueError):
        return None


ITEM_FIELDS = ["name", "quality", "ilvl", "req", "type", "subtype", "slot", "icon", "vendor", "stack", "classID", "subclassID"]


def parse_item(raw):
    parts = (raw or "").split("|")
    parts += [""] * (len(ITEM_FIELDS) - len(parts))
    out = dict(zip(ITEM_FIELDS, parts))
    for k in ("quality", "ilvl", "req", "icon", "vendor", "stack", "classID", "subclassID"):
        out[k] = num(out[k])
    return out


# ---------------------------------------------------------------- one scan -> per-item summaries

def parse_scan(scan):
    """{key: [[buyout, bid, stack, timeLeft, count], ...]} from the saved chunk strings."""
    items = {}
    for chunk in as_list(scan.get("d")):
        for entry in chunk.split(";"):
            if not entry:
                continue
            key, _, body = entry.partition(":")
            groups = []
            for g in body.split(","):
                f = [num(x) or 0 for x in g.split("/")]
                if len(f) == 5 and f[2] > 0 and f[4] > 0:
                    groups.append(f)
            if groups:
                items[key] = groups
    return items


def summarize(groups):
    """qty, auctions, cheapest unit buyout, market unit price, total buyout value."""
    qty = sum(g[2] * g[4] for g in groups)
    auctions = sum(g[4] for g in groups)
    priced = sorted((g[0] / g[2], g[2] * g[4]) for g in groups if g[0] > 0)
    value = sum(g[0] * g[4] for g in groups)
    if not priced:
        return qty, auctions, None, None, value
    units = sum(u for _, u in priced)
    target, acc, mkt = max(1, units * MARKET_DEPTH), 0, priced[0][0]
    for price, u in priced:
        acc += u
        if acc >= target:
            mkt = price
            break
    return qty, auctions, round(priced[0][0]), round(mkt), value


def sort_groups(groups):
    # cheapest per unit first; bid-only auctions last, by bid
    return sorted(groups, key=lambda g: (g[0] == 0, (g[0] or g[1]) / g[2], g[2]))


def median(xs):
    xs = sorted(xs)
    n = len(xs)
    if not n:
        return None
    return xs[n // 2] if n % 2 else (xs[n // 2 - 1] + xs[n // 2]) / 2


# ---------------------------------------------------------------- ingest
#
# Scans come from Crafter's Journal (CraftersJournalDB.scans, one per auction house, the latest of each account:
# per item min/avg/median unit price, quantity, auctions, and for some items a price ladder). auctionator-sync's
# watcher runs "auto" after every merge, so each new scan is picked up before the next one replaces it.
# Other players' scans come from its Windows app, which writes the latest one of our auction house to the
# CraftersJournalData addon (see community_scans).
# Old AHSnap scans (AHSnapDB, full listings) are still read, so their history stays.
# Item names and details come from the LetsGetRich addon (LetsGetRichDB.items) and AHSnap's old ones.

LEGACY_REALMS = {"CAMWOWUS1Realm2PvP-Horde": "gm14-Horde", "-Horde": "gm14-Horde"}  # AHSnap realm keys -> Crafter's Journal's AH key


def realm_key(key):
    return LEGACY_REALMS.get(key, key)


def realm_label(key):
    m = re.match(r"gm\d+-(\w+)$", key)
    if m:
        return "%s auction house" % m.group(1)
    parts = key.rsplit("-", 1)
    return "%s (%s)" % (parts[0], parts[1]) if len(parts) == 2 else key


def find_saved(wow, name="AHSnap.lua"):
    return sorted(glob.glob(os.path.join(wow, "WTF", "Account", "*", "SavedVariables", name)))


def read_var(path, var):
    with open(path, encoding="utf-8", errors="replace") as f:
        return parse_saved_variables(f.read()).get(var) or {}


def cj_record(scan):
    """A Crafter's Journal scan -> (t, auctions, {key: (qty, auctions, lo, mkt, value, listings)})."""
    items = {}
    for item_id, it in (scan.get("items") or {}).items():
        if not isinstance(it, dict) or not it.get("quantity"):
            continue
        lo = num(it.get("minUnit"))
        ladder = as_list(it.get("ladder"))
        steps = [[num(ladder[i]), num(ladder[i + 1])] for i in range(0, len(ladder) - 1, 2)
                 if num(ladder[i]) and num(ladder[i + 1])]
        if steps:  # the price MARKET_DEPTH into the stock, as for AHSnap's full listings
            target, acc, mkt = max(1, sum(q for _, q in steps) * MARKET_DEPTH), 0, steps[0][0]
            for price, q in steps:
                acc += q
                if acc >= target:
                    mkt = price
                    break
        else:
            mkt = num(it.get("median")) or lo
        qty, n = num(it.get("quantity")) or 0, num(it.get("listings")) or 0
        items[str(item_id)] = (qty, n, lo, mkt, (num(it.get("avgUnit")) or 0) * qty, steps)
    return scan["time"], num(scan.get("total")) or sum(v[1] for v in items.values()), items


def community_file(wow):
    return os.path.join(wow, "Interface", "AddOns", "CraftersJournalData", "Data.lua")


def community_scans(wow):
    """{realm key: scan} from the Crafter's Journal app's data file: the latest scan any player uploaded, in the
    shape cj_record reads. The prices are packed strings (the format is described in Crafter's Journal's
    CommunityPrices.lua): items ";id:min:quantity:listings:median:average", ladder ";id=price,quantity,price,..."."""
    try:
        with open(community_file(wow), encoding="utf-8", errors="replace") as f:
            text = f.read()
    except OSError:  # the app isn't installed
        return {}
    start = re.search(r"^CraftersJournalPrices\s*=", text, re.M)
    data = parse_saved_variables(text[start.start():]).get("CraftersJournalPrices") if start else None
    if not isinstance(data, dict) or data.get("v") != 1 or not isinstance(data.get("houses"), dict):
        return {}
    out = {}
    for key, house in data["houses"].items():
        if not isinstance(house, dict) or not num(house.get("time")) or not re.match(r"gm\d+-\w+$", str(key)):
            continue
        items = {}
        for row in re.findall(r"(\d+):(\d+):(\d+):(\d+):(\d+):(\d+)", str(house.get("items") or "")):
            item, lo, qty, n, med, avg = map(int, row)
            if lo and qty:
                items[item] = {"minUnit": lo, "quantity": qty, "listings": n, "median": med, "avgUnit": avg}
        for item, steps in re.findall(r"(\d+)=([\d,]+)", str(house.get("ladder") or "")):
            steps = [int(x) for x in steps.split(",") if x]
            if int(item) in items and len(steps) % 2 == 0 and all(steps):
                items[int(item)]["ladder"] = steps
        if items:
            out[key] = {"time": num(house["time"]), "total": house.get("total"), "items": items}
    return out


def add_community(scans, community, now=None):
    """Adds the community scans worth keeping to scans ({realm key: {t: record}}): not from the future (a wrong
    clock would block every later scan), COMMUNITY_LEAD newer than our last one (this also drops our own scan
    coming back), and not a partial one (the missing stock would look sold)."""
    for key, sc in community.items():
        t, done = sc["time"], load(os.path.join(DATA, slug(key), "scans.json"), [])
        if t not in {s[0] for s in done}:  # one we already have stays readable, to rebuild latest.json
            last = max([s[0] for s in done] + list(scans.get(key, {})), default=0)
            if t > (now or time.time()) + 600 or t - last < COMMUNITY_LEAD:
                continue
            if done and len(sc["items"]) < done[-1][2] / 2:
                print("  %s: community scan skipped, only %d items" % (key, len(sc["items"])))
                continue
        scans.setdefault(key, {}).setdefault(t, lambda sc=sc: cj_record(sc))


def ahsnap_record(scan):
    items = {}
    for key, groups in parse_scan(scan).items():
        qty, n, lo, mkt, value = summarize(groups)
        items[key] = (qty, n, lo, mkt, value, sort_groups(groups))
    return scan["t"], scan.get("n") or sum(v[1] for v in items.values()), items


def collect(wow):
    """({realm key: {t: record}}, item meta) from every account's saved data."""
    scans, meta = {}, {}
    for path in find_saved(wow, "AHSnap.lua"):
        db = read_var(path, "AHSnapDB")
        meta.update({str(k): v for k, v in (db.get("items") or {}).items()})
        for key, lst in (db.get("scans") or {}).items():
            for sc in as_list(lst):
                if isinstance(sc, dict) and sc.get("t"):
                    scans.setdefault(realm_key(key), {})[sc["t"]] = lambda sc=sc: ahsnap_record(sc)
    for path in find_saved(wow, "CraftersJournal.lua"):
        db = read_var(path, "CraftersJournalDB")
        for key, sc in (db.get("scans") or {}).items():
            if isinstance(sc, dict) and sc.get("time") and isinstance(sc.get("items"), dict):
                scans.setdefault(key, {})[sc["time"]] = lambda sc=sc: cj_record(sc)
    for path in find_saved(wow, "LetsGetRich.lua"):
        meta.update({str(k): v for k, v in (read_var(path, "LetsGetRichDB").get("items") or {}).items()})
    return scans, meta


LINK = re.compile(r"\|Hitem:(\d+):?([^|]*)\|h\[([^\]]*)\]")
QUALITY_COLORS = {"9d9d9d": 0, "ffffff": 1, "1eff00": 2, "0070dd": 3, "a335ee": 4, "ff8000": 5}


def parse_link(link):
    """An item link -> [item id, name, quality, enchant id or 0]. Quality from "|cnIQ3:" (newer clients) or the
    colour ("|cff0070dd")."""
    link = link or ""
    m = LINK.search(link)
    if not m:
        m2 = re.search(r"item:(\d+)", link)
        return [int(m2.group(1)), "", 1, 0] if m2 else None
    q = re.search(r"\|cnIQ(\d):", link)
    c = re.search(r"\|c(?:ff)?([0-9a-fA-F]{6})", link)
    quality = int(q.group(1)) if q else QUALITY_COLORS.get(c.group(1).lower(), 1) if c else 1
    rest = m.group(2).split(":")
    enchant = int(rest[0]) if rest and rest[0].isdigit() else 0
    return [int(m.group(1)), m.group(3), quality, enchant]


def bis_names(bis):
    """{item id: [name, quality, required level]} for the items on the BiS lists: the site's item details first,
    then QuestieDB (tools/questie.py, in the game folder) for items nobody has listed, and for every required level."""
    ids = {abs(int(i)) for specs in bis.values() for slots in (specs or {}).values()
           for lst in (slots or {}).values() for i in as_list(lst) if str(i).lstrip("-").isdigit()}
    meta = load(os.path.join(DATA, "items-meta.json"), {})
    out = {}
    for i in ids:
        v = meta.get(str(i))
        if isinstance(v, str) and v.split("|", 1)[0]:
            f = v.split("|")
            out[str(i)] = [f[0], int(f[1]) if len(f) > 1 and f[1].isdigit() else 1,
                           int(f[3]) if len(f) > 3 and f[3].isdigit() else None]
    try:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import questie
        db = questie.DB()
        for i in ids:
            r = db.get("Item", i, "name", "requiredLevel") if "requiredLevel" in questie.FIELDS["Item"] else None
            if not r:
                continue
            o = out.setdefault(str(i), [r.get("name") or "", None, None])
            if o[2] is None and r.get("requiredLevel"):
                o[2] = r["requiredLevel"]
    except Exception as e:   # no QuestieDB: names from the site only, no levels
        print("QuestieDB not read for item names:", e)
    return {k: v for k, v in out.items() if v[0]}


def links(v):
    """[parse_link(...)] for a saved list of item links (a Lua list may come back as a dict)"""
    return [p for p in (parse_link(x) for x in as_list(v) if isinstance(x, str)) if p]


def write_characters(wow):
    """site/data/characters.json from LetsGetRich's saved characters on every account (gear, bags, bank, quests, finished quests)
    and the BiS lists it read from OneForAll. Only on the user's own site, which is behind Cloudflare Access.
    True when it changed."""
    chars, bis = {}, {}
    # every saved copy, the game's .bak backups too: a full exit with the first addon version saved empty gear and
    # quest history, so each character takes its newest copy, with empty fields filled from the newest copy that has them
    records = {}
    for path in find_saved(wow, "LetsGetRich.lua") + find_saved(wow, "LetsGetRich.lua.bak"):
        db = read_var(path, "LetsGetRichDB")
        for cls, specs in (db.get("bis") or {}).items():
            if specs and cls not in bis:      # the live file comes before its backup
                bis[cls] = specs
        for guid, c in (db.get("chars") or {}).items():
            if isinstance(c, dict):
                records.setdefault(guid, []).append(c)
    path = os.path.join(DATA, "characters.json")
    before = {c["guid"]: c for c in (load(path, None) or {}).get("chars", [])}
    for guid, copies in records.items():
        copies.sort(key=lambda c: -(c.get("t") or 0))
        c = dict(copies[0])
        for field in ("gear", "completed", "quests", "bank"):
            if not c.get(field):
                c[field] = next((o[field] for o in copies if o.get(field)), c.get(field))
        gear = c.get("gear") or {}
        items = gear.items() if isinstance(gear, dict) else enumerate(gear, 1)
        done = c.get("completed") or ""
        # Forever names are "First Surname": the game hands the surname back as the realm
        full = " ".join(x for x in (c.get("name"), c.get("realm")) if x)
        chars[guid] = {
            "guid": guid, "name": full, "realm": c.get("realm"), "class": c.get("class"),
            "race": c.get("race"), "faction": c.get("faction"), "level": c.get("level"), "zone": c.get("zone"),
            "money": c.get("money"), "t": c.get("t"),
            "gear": {str(k): parse_link(v) for k, v in items if isinstance(v, str) and parse_link(v)},
            # gear in the bags and the bank (as of its last visit): owned, so not an upgrade to get
            "bags": links(c.get("bags")), "bank": links(c.get("bank")),
            "quests": [q for q in as_list(c.get("quests")) if isinstance(q, dict)],
            "completed": [int(x) for x in str(done).split(",") if x.strip().isdigit()],
        }
        # still empty in every copy (the backups roll over): keep what the site had
        for field in ("gear", "completed"):
            if not chars[guid][field] and before.get(guid, {}).get(field):
                chars[guid][field] = before[guid][field]
    out = {"chars": sorted(chars.values(), key=lambda c: -(c.get("level") or 0)), "bis": bis,
           "names": bis_names(bis)}
    if load(path, None) == out:
        return False
    save(path, out)
    return True


def migrate_legacy(realms_index):
    for old, new in LEGACY_REALMS.items():
        src, dst = os.path.join(DATA, slug(old)), os.path.join(DATA, slug(new))
        if os.path.isdir(src) and not os.path.isdir(dst):
            os.replace(src, dst)
            latest = load(os.path.join(dst, "latest.json"), None)
            if latest:
                latest["realm"] = new
                save(os.path.join(dst, "latest.json"), latest)
        realms_index.pop(old, None)


def write_known(known):
    """addon/LetsGetRich/Known.lua: the item IDs the site already has, so the addon doesn't ask the game again
    (every lookup it makes sets off work in the other addons: it stuttered on an account that knew few)."""
    path = os.path.join(ROOT, "addon", "LetsGetRich", "Known.lua")
    ids = ",".join(sorted(known, key=lambda k: int(k) if k.isdigit() else 0))
    text = ("-- Written by tools/ahsnap.py: item IDs the AH Browser site already has. Don't edit.\n"
            'LetsGetRichKnown = "%s"\n' % ids)
    try:
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
    except OSError as e:
        print("Couldn't write %s: %s" % (path, e))


def ingest(wow, quiet=False):
    scans, meta_raw = collect(wow)
    add_community(scans, community_scans(wow))
    if not scans:
        print("No scans found under %s\\WTF yet. Scan with Crafter's Journal, then /reload." % wow)
        return 0
    # the item details: what the game told us, kept in site/data so they outlive the saved files
    meta_path = os.path.join(DATA, "items-meta.json")
    known = load(meta_path, {})
    for k, v in meta_raw.items():
        if isinstance(v, str) and v.split("|", 1)[0]:
            known[k] = v
    save(meta_path, known)
    write_known(known)
    meta = {k: parse_item(v) for k, v in known.items()}

    realms_index = {r["key"]: r for r in load(os.path.join(DATA, "realms.json"), [])}
    migrate_legacy(realms_index)
    added = 0
    for key, by_time in scans.items():
        added += ingest_realm(key, by_time, meta, realms_index)
    save(os.path.join(DATA, "realms.json"), sorted(realms_index.values(), key=lambda r: r["label"]))
    if not quiet or added:
        print("%d new scan(s) added." % added if added else "No new scans.")
    if write_characters(wow):
        print("Characters updated.")
        added = added or 1      # "auto" deploys for new character data too
    return added


def ingest_realm(key, by_time, meta, realms_index):
    d = os.path.join(DATA, slug(key))
    scans_path = os.path.join(d, "scans.json")
    done = load(scans_path, [])
    have = {s[0] for s in done}
    new = sorted(t for t in by_time if t not in have)
    shards = {}

    def shard(item):
        i = (num(item.split(".")[0]) or 0) % SHARDS
        if i not in shards:
            shards[i] = load(os.path.join(d, "history", "%02d.json" % i), {})
        return shards[i]

    if not new:
        if key in realms_index:
            realms_index[key]["label"] = realm_label(key)
        # latest.json from before a new field: rebuild it from the same scan
        current = load(os.path.join(d, "latest.json"), {})
        if current and (LATEST_FIELDS != current.get("fields") or "dayT" not in current) and current.get("t") in by_time:
            write_latest(d, key, by_time[current["t"]](), meta, shard)
            print("  %s: latest.json rebuilt with the new fields" % key)
        return 0

    latest = None
    for t in new:
        t, auctions, items = by_time[t]()
        value = 0
        for item, (qty, n, lo, mkt, v, _) in items.items():
            value += v
            h = shard(item).setdefault(item, [])
            h.append([t, lo, mkt, qty])
            h.sort()
        done.append([t, auctions, len(items), value])
        latest = (t, auctions, items)
        print("  %s  %s: %d items" % (key, time.strftime("%Y-%m-%d %H:%M", time.localtime(t)), len(items)))

    done.sort()
    for i, h in shards.items():
        save(os.path.join(d, "history", "%02d.json" % i), h)
    save(scans_path, done)

    current = load(os.path.join(d, "latest.json"), {})
    if latest[0] >= current.get("t", 0):
        write_latest(d, key, latest, meta, shard)

    realms_index[key] = {
        "key": key, "slug": slug(key), "label": realm_label(key),
        "t": done[-1][0], "scans": len(done), "auctions": done[-1][1], "items": done[-1][2],
    }
    return len(new)


LATEST_FIELDS = ["key", "name", "quality", "ilvl", "req", "type", "subtype", "slot", "icon", "vendor",
                 "qty", "auctions", "min", "market", "usual", "listings", "day", "week", "qday", "seen", "sold", "sell", "recent"]


def sales(hist, since, t):
    """Guess what sold from the scans: (units, price). Between two scans, a drop in the quantity listed counts as
    that many sales at the earlier scan's lowest price (the cheapest go first). Expired auctions look the same, so
    it's a rough guess, but an item whose stock never drops (a 400g listing sitting for weeks) shows 0 sold.
    price: the median of those lowest prices, weighted by units; None when nothing dropped."""
    seen = [h for h in hist if since <= h[0] <= t]
    units, prices = 0, []
    for a, b in zip(seen, seen[1:]):
        drop = (a[3] or 0) - (b[3] or 0)
        if drop > 0 and a[1]:
            units += drop
            prices += [a[1]] * min(drop, 50)
    return units, (round(median(prices)) if prices else None)


def write_latest(d, key, latest, meta, shard):
    """day / week: the market price at one reference scan, the latest at least 20 h / 6.5 days back (dayT /
    weekT say when: scans can be days apart, so the site names the date instead of saying "24 h");
    qday: the quantity then; seen: how many scans have the item (how much to trust "usual");
    sold / sell: units that look sold over the usual window and the price they went at (see sales());
    recent: the median market price over the last RECENT_SCANS scans, this one included (within a week), so a price
    that has been falling for days, or crashed this scan, doesn't look like a bargain against the two-week numbers"""
    t, auctions, items = latest
    since = t - USUAL_DAYS * 86400
    scan_times = [s[0] for s in load(os.path.join(d, "scans.json"), [])]
    day_t = max((s for s in scan_times if s <= t - 20 * 3600), default=None)
    week_t = max((s for s in scan_times if s <= t - int(6.5 * 86400)), default=None)
    rows = []
    for item, (qty, n, lo, mkt, _, listings) in items.items():
        hist = shard(item).get(item, [])
        past = [h[2] for h in hist if since <= h[0] < t and h[2]]
        usual = round(median(past)) if len(past) >= 2 else None
        sold, sell = sales(hist, since, t)
        near = [h[2] for h in hist if t - 7 * 86400 <= h[0] <= t and h[2]][-RECENT_SCANS:]
        recent = round(median(near)) if near else None
        at = {h[0]: h for h in hist}
        dayp, weekp = at.get(day_t), at.get(week_t)
        m = meta.get(item) or meta.get(item.split(".")[0]) or parse_item("")
        rows.append([item, m["name"] or ("Item " + item), m["quality"], m["ilvl"], m["req"], m["type"], m["subtype"],
                     m["slot"], m["icon"], m["vendor"], qty, n, lo, mkt, usual, listings,
                     dayp[2] if dayp else None, weekp[2] if weekp else None, dayp[3] if dayp else None, len(hist), sold, sell, recent])
    rows.sort(key=lambda r: r[1].lower())
    save(os.path.join(d, "latest.json"), {
        "realm": key, "t": t, "auctions": auctions, "shards": SHARDS, "usualDays": USUAL_DAYS,
        "dayT": day_t, "weekT": week_t,
        "fields": LATEST_FIELDS,
        "items": rows,
    })


# ---------------------------------------------------------------- serve and publish

class Handler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()


def serve(port):
    url = "http://localhost:%d" % port
    httpd = http.server.ThreadingHTTPServer(("127.0.0.1", port), functools.partial(Handler, directory=SITE))
    print("AH Browser at %s  (Ctrl+C to stop)" % url)
    webbrowser.open(url)
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass


def deploy():
    print("Deploying to Cloudflare...")
    no_window = 0x08000000 if os.name == "nt" else 0  # run from the sync watcher: no console flashing over the game
    r = subprocess.run("npx --yes wrangler@4.81.0 deploy", cwd=ROOT, shell=True, capture_output=True, text=True,
                       encoding="utf-8", errors="replace", creationflags=no_window)
    if r.returncode:
        sys.exit("wrangler deploy failed:\n" + r.stdout[-2000:] + r.stderr[-2000:])
    print("Live at https://ah.clipp-y.com")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("command", nargs="?", default="ingest", choices=["ingest", "serve", "publish", "auto", "deploy"])
    ap.add_argument("--wow", default=os.environ.get("AHSNAP_WOW", DEFAULT_WOW), help="the _forever_ folder")
    ap.add_argument("--port", type=int, default=8788)
    a = ap.parse_args()
    added = ingest(a.wow, quiet=a.command == "auto")
    if a.command == "serve":
        serve(a.port)
    elif a.command in ("publish", "deploy") or (a.command == "auto" and added):
        deploy()


if __name__ == "__main__":
    main()
