"""Builds site/grind.json and site/maps/<zone>.jpg for the AH Browser's farm maps, from QuestieDB (tools/questie.py):
for every material in site/farming.json, the mobs that drop it (with drop rates where Questie has them) as circled
spawn clusters per zone, and herb / ore nodes as dots. The site prices them with the latest scan.

    python tools/grind.py

Map pictures are Wowhead's Classic zone maps (772 x 515, coordinates in percent like Questie's); Forever's own zones
have none there yet, so they get the mob list without a map."""
import json
import math
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import questie  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SITE = os.path.join(ROOT, "site")
MAPS = os.path.join(SITE, "maps")
MAP_URL = "https://wow.zamimg.com/images/wow/classic/maps/enus/zoom/{}.jpg"

MIN_RATE = 2.0        # % : mobs that drop a material less often than this aren't worth circling
LINK = 4.0            # map percent: spawns closer than this belong to one spot
MAX_RADIUS = 6.0      # map percent: wider groups are split into smaller spots
MIN_SPOT = 3          # spawns a spot needs to be worth a circle
MOBS_PER_ZONE = 14    # the best mobs kept per zone (the site ranks them by value per kill)
SKIP_RANKS = {2, 3, 4}  # rare elite, boss, rare: one spawn, not a grind


def zone_names():
    """{area id: name} from QuestieDB's area -> map table (its comments name the zones)."""
    out = {}
    path = os.path.join(questie.ADDON, "support", "Forever", "Zones", "areaIdToUiMapId.lua")
    with open(path, encoding="utf-8") as f:
        for line in f:
            m = re.match(r"\s*\[(\d+)\] = \d+, -- (.+?)\s*$", line)
            if m and "->" not in m.group(2):
                out[int(m.group(1))] = m.group(2)
    return out


def _split(group, most=MAX_RADIUS):
    """A spread-out group (spawns chained across a valley) -> parts no wider than `most`: k-means, k growing."""
    def spread(pts):
        cx, cy = sum(p[0] for p in pts) / len(pts), sum(p[1] for p in pts) / len(pts)
        return max(math.dist((cx, cy), p) for p in pts)
    if spread(group) <= most:
        return [group]
    for k in range(2, len(group) + 1):
        cs = [group[i * len(group) // k] for i in range(k)]
        for _ in range(20):
            parts = [[] for _ in cs]
            for p in group:
                parts[min(range(k), key=lambda i: math.dist(p, cs[i]))].append(p)
            parts = [q for q in parts if q]
            cs = [(sum(p[0] for p in q) / len(q), sum(p[1] for p in q) / len(q)) for q in parts]
            k = len(cs)
        if all(spread(q) <= most for q in parts):
            return parts
    return [[p] for p in group]


def clusters(points, min_spot=MIN_SPOT):
    """Spawn points -> spots [x, y, radius, spawns], single-linkage within LINK."""
    pts = [(p[0], p[1]) for p in points if p and p[0] >= 0 and p[1] >= 0]
    seen, out = [False] * len(pts), []
    for i in range(len(pts)):
        if seen[i]:
            continue
        seen[i] = True
        group, stack = [], [i]
        while stack:
            j = stack.pop()
            group.append(pts[j])
            for k in range(len(pts)):
                if not seen[k] and math.dist(pts[j], pts[k]) <= LINK:
                    seen[k] = True
                    stack.append(k)
        for part in _split(group):
            if len(part) >= min_spot:
                cx = sum(p[0] for p in part) / len(part)
                cy = sum(p[1] for p in part) / len(part)
                r = max(math.dist((cx, cy), p) for p in part) + 1.5
                out.append([round(cx, 1), round(cy, 1), round(r, 1), len(part)])
    return sorted(out, key=lambda c: -c[3])


def main():
    db = questie.DB()
    farm = json.load(open(os.path.join(SITE, "farming.json"), encoding="utf-8"))
    names = zone_names()

    # material name -> item id, from Questie's item names
    wanted = {n: i["how"] for n, i in farm["items"].items() if i["how"] != "disenchant"}
    ids = {}
    for iid in db.ids("Item"):
        r = db.get("Item", iid, "name")
        if r and r.get("name") in wanted and r["name"] not in ids:
            ids[r["name"]] = iid
    missing = sorted(set(wanted) - set(ids))
    if missing:
        print("not in QuestieDB:", ", ".join(missing))

    mobs, zones, items = {}, {}, {}
    skin_names = {m for i in farm["items"].values() for m in i.get("mobs", [])}
    by_name = {}
    if skin_names:
        for nid in db.ids("Npc"):
            r = db.get("Npc", nid, "name")
            if r and r.get("name") in skin_names:
                by_name.setdefault(r["name"], []).append(nid)
    for name, iid in sorted(ids.items()):
        how = wanted[name]
        items[iid] = {"n": name, "how": how}
        rec = db.get("Item", iid, "npcDrops", "objectDrops")
        if how in ("herb", "ore"):
            for oid in rec.get("objectDrops") or []:
                o = db.get("Object", oid, "spawns") or {}
                for z, pts in (o.get("spawns") or {}).items():
                    node = zones.setdefault(z, {"mobs": {}, "nodes": {}})["nodes"].setdefault(iid, [])
                    node += [[round(p[0], 1), round(p[1], 1)] for p in pts if p and p[0] >= 0]
            continue
        rates = db.drops.get(iid, {})
        skin = [nid for m in farm["items"][name].get("mobs", []) for nid in by_name.get(m, [])]
        # the item's own drop list, plus every mob in the rate table (cloth droppers are only there)
        for nid in sorted(set(rec.get("npcDrops") or []) | set(rates) | set(skin)):
            rate = rates.get(nid)
            if nid not in skin and rates and (rate is None or rate < MIN_RATE):
                continue
            n = db.get("Npc", nid, "name", "minLevel", "maxLevel", "rank", "spawns", "waypoints")
            if not n or n.get("rank") in SKIP_RANKS or not n.get("spawns"):
                continue
            for z, pts in n["spawns"].items():
                spots = clusters(pts, 1 if nid in skin else MIN_SPOT)   # roaming beasts spawn alone
                if not spots:
                    continue
                mobs[nid] = {"n": n["name"], "l": [n.get("minLevel"), n.get("maxLevel")], **({"e": 1} if n.get("rank") == 1 else {})}
                m = zones.setdefault(z, {"mobs": {}, "nodes": {}})["mobs"].setdefault(nid, {"i": {}, "c": spots})
                m["i"][iid] = round(rate, 1) if rate is not None else None
                paths = (n.get("waypoints") or {}).get(z) if nid in skin else None
                if paths:     # roaming beasts: their patrol paths, drawn as dashed lines
                    m["w"] = [[[round(p[0], 1), round(p[1], 1)] for p in path if p] for path in paths if path]

    # keep the zones with a name; per zone the mobs with the most to drop, and only the mobs still used
    out_zones = {}
    for z, d in zones.items():
        if z not in names:
            continue
        ranked = sorted(d["mobs"].items(), key=lambda kv: -(sum(r or 5 for r in kv[1]["i"].values())
                                                            * min(30, sum(c[3] for c in kv[1]["c"]))))
        d["mobs"] = dict(ranked[:MOBS_PER_ZONE])
        if d["mobs"] or d["nodes"]:
            out_zones[z] = {"n": names[z], **d}
    used = {nid for d in out_zones.values() for nid in d["mobs"]}
    mobs = {k: v for k, v in mobs.items() if k in used}

    # map pictures, kept between runs
    os.makedirs(MAPS, exist_ok=True)
    for z, d in out_zones.items():
        path = os.path.join(MAPS, f"{z}.jpg")
        if not os.path.exists(path):
            r = subprocess.run(["curl", "-s", "-o", path, "-w", "%{http_code}", MAP_URL.format(z)], capture_output=True, text=True)
            if r.stdout != "200":
                os.remove(path)
        d["map"] = os.path.exists(path)

    out = {"_about": "Built by tools/grind.py from QuestieDB Forever (GPL-3.0): mobs that drop each material (i: {item id: drop %"
                     " or null when unknown}, c: spots [x, y, radius, spawns] in map percent, w: patrol paths) and herb / ore nodes per zone.",
           "items": items, "mobs": mobs, "zones": out_zones}
    with open(os.path.join(SITE, "grind.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(out, f, separators=(",", ":"), ensure_ascii=False)
    size = os.path.getsize(os.path.join(SITE, "grind.json"))
    print(f"{len(items)} materials, {len(mobs)} mobs, {len(out_zones)} zones "
          f"({sum(d['map'] for d in out_zones.values())} with a map), grind.json {size // 1024} KB")


if __name__ == "__main__":
    main()
