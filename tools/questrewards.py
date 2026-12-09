"""Writes site/quests.json from OneForAll's quest rewards (Interface/AddOns/OneForAll/Data/QuestRewards.lua, built by
OneForAll from QuestieDB Forever, GPL-3.0): every quest that rewards an item on one of OneForAll's BiS lists, with its
level, side, class mask, prerequisites and who gives it where. The Character page's "Quest upgrades" panel uses it.
Prerequisite quests are kept too, so the page can show how far along a chain you are.
    python tools/questrewards.py ["<OneForAll folder>"]      (from the repo folder)"""
import json
import os
import re
import sys

OFA = sys.argv[1] if len(sys.argv) > 1 else r"C:\BNET\World of Warcraft\_forever_\Interface\AddOns\OneForAll"
OUT = os.path.join(os.path.dirname(__file__), "..", "site", "quests.json")


def read(name):
    with open(os.path.join(OFA, "Data", name), encoding="utf-8") as f:
        return f.read()


def bis_items():
    """Every item id on any BiS list (the lists mark the top pick with a minus sign)."""
    return {abs(int(x)) for x in re.findall(r"-?\d{3,}", re.sub(r"--[^\n]*", "", read("BisLists.lua")))}


CLASSIC_ZONES = dict(enumerate((
    "Durotar", "Mulgore", "The Barrens", "Kalimdor", "Eastern Kingdoms", "Alterac Mountains", "Arathi Highlands",
    "Badlands", "Blasted Lands", "Tirisfal Glades", "Silverpine Forest", "Western Plaguelands", "Eastern Plaguelands",
    "Hillsbrad Foothills", "The Hinterlands", "Dun Morogh", "Searing Gorge", "Burning Steppes", "Elwynn Forest",
    "Deadwind Pass", "Duskwood", "Loch Modan", "Redridge Mountains", "Stranglethorn Vale", "Swamp of Sorrows",
    "Westfall", "Wetlands", "Teldrassil", "Darkshore", "Ashenvale", "Thousand Needles", "Stonetalon Mountains",
    "Desolace", "Feralas", "Dustwallow Marsh", "Tanaris", "Azshara", "Felwood", "Un'Goro Crater", "Moonglade",
    "Silithus", "Winterspring", "Stormwind City", "Orgrimmar", "Ironforge", "Thunder Bluff", "Darnassus", "Undercity",
), 1411))   # the game's uiMapIDs 1411..1458


def zone_names():
    """uiMapID -> zone name: Classic's, plus Forever's new zones from ZoneLevels.lua (each line's [id]s in order, named
    by its trailing comment)."""
    out = {}
    for line in read("ZoneLevels.lua").splitlines():
        ids = re.findall(r"\[(\d+)\]\s*=", line)
        m = re.search(r"--\s*(.+)$", line)
        if not ids or not m:
            continue
        names = [n.strip() for n in m.group(1).split(",")]
        if len(names) == len(ids):
            out.update({int(i): n for i, n in zip(ids, names)})
    return {**out, **CLASSIC_ZONES}


def main():
    src = read("QuestRewards.lua")
    items_txt = re.search(r"items = \[\[\n(.*?)\]\]", src, re.S).group(1)
    quests_txt = re.search(r"\n  quests = \{\n(.*?)\n  \},", src, re.S).group(1)
    later = {int(k): v for k, v in re.findall(r'\[(\d+)\] = "([^"]*)"', re.search(r"later = \{(.*?)\}", src, re.S).group(1))}
    raw = {int(k): v.replace('\\"', '"') for k, v in re.findall(r'\[(\d+)\] = "((?:[^"\\]|\\.)*)"', quests_txt)}
    zones = zone_names()
    want = bis_items()

    sys.path.insert(0, os.path.dirname(__file__))
    import questie   # QuestieDB, for what each quest asks you to bring
    questie.FIELDS["Quest"] = {"objectivesText": 8, "objectives": 10}
    qdb = questie.DB()

    # Forever copied some quests under new ids (84xxx: the Dungeon Set 2 chain) with the new items as rewards, and
    # OneForAll's reward list only has the Classic ones: use Forever's copy of a quest (same name, side and classes)
    copy = {}
    for qid, v in raw.items():
        f = v.split("|")
        copy.setdefault((f[0], f[3], f[4]), []).append(qid)
    def forever(qid):
        f = raw[qid].split("|")
        newer = [q for q in copy[(f[0], f[3], f[4])] if q > qid]
        return max(newer) if newer else qid

    items, by_name = {}, {}
    for line in items_txt.splitlines():
        iid, req, qids, name = line.split(",", 3)
        it = {"name": name, "req": int(req), "quests": [forever(int(q)) if int(q) in raw else int(q) for q in qids.split("/")]}
        by_name[name] = it
        if int(iid) in want:
            items[int(iid)] = it
    # Forever's new copies of items (Darkmantle Spaulders 226826 for Classic's 22008): the quest of the same name
    # and the ones Forever renamed (Darkmantle Grips): the quest of a piece that comes out of the same reward container
    box, left = {}, []
    for iid in want - set(items):
        r = qdb.get("Item", iid, "name", "itemDrops") or {}
        if r.get("name") in by_name:
            items[iid] = by_name[r["name"]]
        else:
            left.append((iid, r))
        for c in r.get("itemDrops") or []:
            if iid in items:
                box.setdefault(c, items[iid])
    for iid, r in left:
        hit = next((box[c] for c in r.get("itemDrops") or [] if c in box), None)
        if hit:
            items[iid] = {**hit, "name": r.get("name") or hit["name"]}

    # where a giver stands, for quests whose own row has no spot: the same giver's other quests
    spot = {}
    for v in raw.values():
        f = v.split("|")
        if len(f) > 10 and f[8]:
            spot.setdefault((f[7], f[3]), (f[8], f[9], f[10]))

    def pre(s):
        return [int(x) for x in s.split("/") if x]

    def quest(qid):
        f = raw[qid].split("|") + [""] * 11
        q = {"name": f[0], "level": int(f[1] or 0), "req": int(f[2] or 0), "side": f[3], "classes": int(f[4] or 0),
             "pre1": pre(f[5]), "preAll": pre(f[6])}
        givers = [(f[3], f[7], f[8], f[9], f[10])]
        if len(f) > 16 and f[11]:   # a quest of both sides, with a giver per faction
            givers.append((f[11], f[12], f[13], f[14], f[15]))
        givers = [(s, g, *spot.get((g, s), ("", "", ""))) if g and not m else (s, g, m, x, y) for s, g, m, x, y in givers]
        # what you hand in: the items it asks for (the Dungeon Set 1 pieces for a Set 2 upgrade) and its text
        r = qdb.get("Quest", qid) or {}
        obj = r.get("objectives") or {}
        obj = obj.get(3) if isinstance(obj, dict) else (obj[2] if len(obj) > 2 else None)   # [3] = item objectives
        need = [o[0] for o in obj or [] if isinstance(o, list) and o]
        if need:
            q["need"] = [[i, (qdb.get("Item", i, "name") or {}).get("name", f"item {i}")] for i in need]
        text = " ".join(t.decode("utf-8", "replace") if isinstance(t, bytes) else t for t in r.get("objectivesText") or [] if t)
        if text:
            q["text"] = re.sub(r"\s+", " ", text)
        q["givers"] = [{"side": s, "name": g, **({"zone": zones.get(int(m), ""), "map": int(m), "x": float(x), "y": float(y)} if m else {})}
                       for s, g, m, x, y in givers if g]
        if qid in later:
            q["raid"] = later[qid]
        return q

    # the reward quests and every prerequisite behind them
    quests, todo = {}, [q for it in items.values() for q in it["quests"]]
    while todo:
        qid = todo.pop()
        if qid in quests or qid not in raw:
            continue
        quests[qid] = quest(qid)
        todo += quests[qid]["pre1"] + quests[qid]["preAll"]

    with open(OUT, "w", encoding="utf-8") as f:
        json.dump({"items": items, "quests": quests}, f, separators=(",", ":"), ensure_ascii=False)
    print(f"{len(items)} BiS quest rewards, {len(quests)} quests (with prerequisites) -> {os.path.normpath(OUT)}")


if __name__ == "__main__":
    main()
