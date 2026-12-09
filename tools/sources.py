"""Writes site/sources.json: where each BiS item comes from, when it isn't a dungeon drop or a quest reward (those are
in dungeons.json / quests.json). For the Character page's source labels and its "hide PvP / world drops" filters.
    python tools/sources.py ["<OneForAll folder>"]      (from the repo folder)

Kinds, first match wins:
  craft  OneForAll's recipes (Data/Professions/*.lua): profession, skill, reagents, the pattern and where it drops
  pvp    OneForAll's PvP sets (Armory.lua), battleground reputations (AV / WSG / AB vendors), PvP rank names
  rep    other reputation vendors (Armory.lua's ARMORY_REPUTATION): faction, standing, vendor
  reals  Pix Xizzix in Booty Bay, for Tarnished Undermine Reals (RealRewards.lua): price
  vendor / mob / chest   QuestieDB: who sells it, which mob drops it (rare / elite), which container
  world  a Bind on Equip item with none of the above (BoeItems.lua): a world drop
Faction gear has an Alliance and a Horde version (Theramore Pauldrons / Darkspear Pauldrons, Highlander's / Defiler's):
"side", "mirror" (the other side's item), "name" and "q" (quality) on both, so a Horde character's BiS list can show the Horde piece.
Reputation gear also gets "rep": {side: [faction, standing]} for the Character page's "Rep to farm".
OneForAll is GPL-3.0 (Smoergi); QuestieDB is GPL-3.0."""
import glob
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(__file__))
import questie  # noqa: E402

OFA = sys.argv[1] if len(sys.argv) > 1 else r"C:\BNET\World of Warcraft\_forever_\Interface\AddOns\OneForAll"
OUT = os.path.join(os.path.dirname(__file__), "..", "site", "sources.json")
PVP_FACTIONS = {509, 510, 729, 730, 889, 890}   # League of Arathor, Defilers, Frostwolf, Stormpike, Warsong, Silverwing
STANDING = {4: "Friendly", 5: "Honored", 6: "Revered", 7: "Exalted"}
# PvP rank titles in item names (Forever's new PvP gear has no other source in the data)
PVP_NAME = re.compile(r"^(Premier |Elite |Grand )?(Legionnaire|Knight-Lieutenant|Knight-Captain|Lieutenant Commander|"
                      r"Marshal|Field Marshal|Champion|Blood Guard|General|Warlord|High Warlord|Grand Marshal|"
                      r"Sergeant|Stone Guard|Gladiator|Centurion|Lieutenant)'s ")
# Alliance faction -> its Horde counterpart (same gear, other side's version)
MIRROR_FACTIONS = [(2799, 2798), (509, 510), (730, 729), (890, 889)]   # Theramore/Darkspear, AB, AV, WSG
FACTION_WORDS = {"highlander's", "defiler's", "stormpike", "frostwolf", "theramore", "darkspear", "raider",
                 "silverwing", "warsong", "of", "the", "arathor"}
META = os.path.join(os.path.dirname(__file__), "..", "site", "data", "items-meta.json")
RANK = {1: "elite", 2: "rare elite", 3: "boss", 4: "rare"}


def read(*parts):
    with open(os.path.join(OFA, "Data", *parts), encoding="utf-8") as f:
        return f.read()


def bis_items():
    return {abs(int(x)) for x in re.findall(r"-?\d{3,}", re.sub(r"--[^\n]*", "", read("BisLists.lua")))}


def recipes():
    out = {}
    for path in glob.glob(os.path.join(OFA, "Data", "Professions", "*.lua")):
        prof = os.path.splitext(os.path.basename(path))[0]
        if prof == "BossDrops":
            continue
        with open(path, encoding="utf-8") as f:
            for line in f:
                m = re.search(r"\bi=(\d+), n=\"((?:[^\"\\]|\\.)*)\"", line)
                if not m:
                    continue
                req = re.search(r"\breq=(\d+)", line)
                r = re.search(r"\br=\{(.*?)\}\}", line)
                rn = re.search(r'\brn="((?:[^"\\]|\\.)*)"', line)
                src = re.search(r'\bsrc=\{(\w+)=\{\{(\d+), "((?:[^"\\]|\\.)*)"(?:, "((?:[^"\\]|\\.)*)")?', line)
                x = {"k": "craft", "prof": prof, "skill": int(req.group(1)) if req else None,
                     "mats": [[int(a), int(b), c] for a, b, c in re.findall(r'\{(\d+),(\d+),"((?:[^"\\]|\\.)*)"\}', r.group(1) + "}")] if r else []}
                if rn:
                    x["pattern"] = rn.group(1)
                    if src:
                        how = {"d": "drops from", "v": "sold by", "q": "quest"}.get(src.group(1), src.group(1))
                        x["patternFrom"] = f"{how} {src.group(3)}" + (f" ({src.group(4)})" if src.group(4) and not src.group(4).startswith("Zone ") else "")
                out.setdefault(int(m.group(1)), x)
    return out


def armory():
    """pvp: {item: label}; rep: {item: {...}}; pvp vendor npc ids -> faction name"""
    text = read("Armory.lua")
    sets, reps = text.split("FLT.ARMORY_REPUTATION")
    pvp, rep, pvp_npc, fac_items, rep_of, names = {}, {}, {}, {}, {}, {}
    for line in sets.splitlines():
        if 'g="pvp"' in line:
            sub = re.search(r'sub="([^"]*)"', line)
            for iid in re.findall(r'\{(\d+),"', line.split(" i={", 1)[-1]):
                pvp[int(iid)] = f"PvP {sub.group(1) if sub else ''}".strip()
    for line in reps.splitlines():
        m = re.search(r'\{id=(\d+), n="([^"]*)"', line)
        if not m:
            continue
        fid, fname = int(m.group(1)), m.group(2)
        side = (re.search(r'side="([AH])"', line) or [None, ""])[1]
        vend = {int(a): (b, z) for a, b, z in re.findall(r'\{(\d+),"([^"]*)",\d+,[\d.]+,[\d.]+,"([^"]*)"\}', line)}
        vend.update({int(a): (b, "") for a, b in re.findall(r'\{(\d+),"([^"]*)"\}', line) if int(a) not in vend})
        if fid in PVP_FACTIONS:
            pvp_npc.update({n: (side, fname) for n in vend})
        for iid, name, slot, qual, icon, standing in re.findall(r'\{(\d+),"((?:[^"\\]|\\.)*)",("[^"]*"|nil),(\d),("[^"]*"|\d+),(\d),"gear"', line):
            st = STANDING.get(int(standing), "")
            fac_items.setdefault(fid, []).append((int(iid), name, slot, st, re.sub(r"[\d_]+\W*$", "", icon.strip('"'))))
            rep_of.setdefault(int(iid), {})[side or "any"] = [fname, st]
            names[int(iid)] = [name, int(qual)]
            if fid in PVP_FACTIONS:   # both sides' battleground factions sell it: a label per side
                lab = f"PvP: {fname} {st}".strip()
                prev = pvp.get(int(iid))
                pvp[int(iid)] = {**(prev if isinstance(prev, dict) else {}), side or "any": lab}
            else:
                v = next(iter(vend.values()), None)
                rep[int(iid)] = {"k": "rep", "faction": fname, "standing": st, **({"vendor": v[0], "zone": v[1]} if v else {})}
    return pvp, rep, pvp_npc, fac_items, rep_of, names


def mirrors(fac_items, db):
    """{item: the other side's version} for the paired Alliance / Horde factions: same slot, standing and item kind,
    the closest name (faction words left out), and among same-named rank versions the same position"""
    try:
        with open(META, encoding="utf-8") as f:
            meta = json.load(f)
    except OSError:
        meta = {}
    # the item's kind: QuestieDB's class / subclass (dagger, mace, leather...), else the AH's subtype or the icon's stem
    def kind(x):
        r = db.get("Item", x[0], "class", "subClass") or {}
        if r.get("subClass") is not None:
            return (r.get("class"), r["subClass"])
        return (meta.get(str(x[0]), "").split("|") + [""] * 6)[5] or x[4]
    words = lambda n: {w for w in n.lower().split() if w not in FACTION_WORDS}
    out = {}
    for a, h in MIRROR_FACTIONS:
        A, H = fac_items.get(a, []), fac_items.get(h, [])
        shared = {x[0] for x in A} & {x[0] for x in H}
        groups = lambda L: {n: [x for x in L if x[1] == n and x[0] not in shared] for n in dict.fromkeys(x[1] for x in L)}
        ga, gh = groups(A), groups(H)
        taken = set()
        for n, la in ga.items():
            if not la:
                continue
            slot, st = la[0][2], la[0][3]
            cands = [(m, lh) for m, lh in gh.items() if lh and m not in taken and lh[0][2] == slot and lh[0][3] == st]
            same = [c for c in cands if kind(c[1][0]) and kind(c[1][0]) == kind(la[0])]
            cands = same or cands
            if not cands:
                continue
            m, lh = max(cands, key=lambda c: len(words(n) & words(c[0])))
            taken.add(m)
            for x, y in zip(la, lh):
                out[x[0]], out[y[0]] = y[0], x[0]
    return out


def main():
    want = bis_items()
    rec = recipes()
    pvp, rep, pvp_npc, fac_items, rep_of, names = armory()
    side_of = {i: x for i, d in rep_of.items() for x in d if x != "any" and len(d) == 1}
    reals = {int(a): int(p) for a, p in re.findall(r'\{(\d+),"(?:[^"\\]|\\.)*","gear",\d,(\d+)\}', read("RealRewards.lua"))}
    boe_nums = [int(x) for x in re.findall(r"\d+", read("BoeItems.lua").split("BOE_ITEMS = {")[1].split("}")[0])]
    boe = set(boe_nums[0::2])
    questie.FIELDS["Item"].update({"vendors": 14})
    db = questie.DB()
    mirror = mirrors(fac_items, db)

    def npc(i):
        r = db.get("Npc", i, "name", "rank", "zoneID") or {}
        return r

    def classify(iid):
        if iid in rec:
            return rec[iid]
        elif iid in pvp:
            return {"k": "pvp", "how": pvp[iid]}
        elif iid in rep:
            return rep[iid]
        elif iid in reals:
            return {"k": "reals", "price": reals[iid]}
        else:
            r = db.get("Item", iid, "name", "npcDrops", "objectDrops", "vendors") or {}
            if any(v in pvp_npc for v in r.get("vendors") or []):
                return {"k": "pvp", "how": {pvp_npc[v][0] or "any": "PvP: " + pvp_npc[v][1] for v in r["vendors"] if v in pvp_npc}}
            elif PVP_NAME.match(r.get("name") or ""):
                return {"k": "pvp", "how": "PvP rank gear"}
            elif r.get("vendors"):
                n = npc(r["vendors"][0])
                return {"k": "vendor", "npc": n.get("name") or f"npc {r['vendors'][0]}"}
            elif r.get("npcDrops"):
                mobs = [(m, npc(m)) for m in r["npcDrops"][:3]]
                m, n = mobs[0]
                return {"k": "mob", "npc": n.get("name") or f"npc {m}", "id": m, "rank": RANK.get(n.get("rank") or 0, ""),
                        **({"boe": True} if iid in boe else {})}
            elif r.get("objectDrops"):
                return {"k": "chest", **({"boe": True} if iid in boe else {})}
            elif iid in boe:
                return {"k": "world"}
        return None

    out = {}
    for iid in sorted(want | {mirror[i] for i in want if i in mirror}):
        x = classify(iid)
        if x is None:
            continue
        if iid in mirror:
            x.update(side=side_of.get(iid, ""), mirror=mirror[iid], name=names[iid][0], q=names[iid][1])
        if iid in rep_of:
            x["rep"] = rep_of[iid]
        out[iid] = x
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(out, f, separators=(",", ":"), ensure_ascii=False)
    from collections import Counter
    print(dict(Counter(v["k"] for v in out.values())), "->", os.path.normpath(OUT))


if __name__ == "__main__":
    main()
