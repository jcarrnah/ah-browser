"""Reads QuestieDB's Forever database straight from the game folder: mobs (name, levels, spawn points), objects
(herb and ore nodes) and items (who drops them), plus Questie's drop rates (support/Forever/DropTables, Wowhead's
numbers for quest items, which covers most cloth, leather and elementals).

QuestieDB keeps its data in its .toc file as "## X-<Kind>-<id>-<field>: <base64 CBOR>" lines ("-S" = the row of
plain fields, "-IDS" = every id, zlib-compressed, split into "-1", "-2"... parts behind a "~N~" header).
Zone ids are the game's AreaTable ids (33 = Stranglethorn Vale), the same ids Wowhead's maps use; coordinates are
percent of the zone map. QuestieDB is GPL-3.0 (Interface/AddOns/QuestieDB/LICENSE.md)."""
import base64
import os
import re
import struct
import zlib

ADDON = r"C:\BNET\World of Warcraft\_forever_\Interface\AddOns\QuestieDB"
FIELDS = {
    "Npc": {"name": 1, "minLevel": 4, "maxLevel": 5, "rank": 6, "spawns": 7, "waypoints": 8, "zoneID": 9, "friendlyToFaction": 13},
    "Object": {"name": 1, "spawns": 4, "zoneID": 5},
    "Item": {"name": 1, "npcDrops": 2, "objectDrops": 3, "itemDrops": 4, "requiredLevel": 10, "class": 12, "subClass": 13},
}


def cbor(b):
    """Decode one CBOR value (the subset QuestieDB writes)."""
    def item(i):
        ib = b[i]
        major, info = ib >> 5, ib & 31
        i += 1
        if info < 24:
            val = info
        elif info == 24:
            val = b[i]; i += 1
        elif info == 25:
            if major == 7:
                return _half(b[i:i + 2]), i + 2
            val = struct.unpack(">H", b[i:i + 2])[0]; i += 2
        elif info == 26:
            if major == 7:
                return struct.unpack(">f", b[i:i + 4])[0], i + 4
            val = struct.unpack(">I", b[i:i + 4])[0]; i += 4
        elif info == 27:
            if major == 7:
                return struct.unpack(">d", b[i:i + 8])[0], i + 8
            val = struct.unpack(">Q", b[i:i + 8])[0]; i += 8
        else:
            raise ValueError("indefinite CBOR lengths not handled")
        if major == 0:
            return val, i
        if major == 1:
            return -1 - val, i
        if major == 2:
            return b[i:i + val], i + val
        if major == 3:
            return b[i:i + val].decode("utf-8", "replace"), i + val
        if major == 4:
            out = []
            for _ in range(val):
                v, i = item(i)
                out.append(v)
            return out, i
        if major == 5:
            out = {}
            for _ in range(val):
                k, i = item(i)
                v, i = item(i)
                out[k] = v
            return out, i
        if major == 6:
            return item(i)
        return {20: False, 21: True, 22: None}.get(val), i

    return item(0)[0]


def _half(h):
    x = struct.unpack(">H", h)[0]
    e, m = (x >> 10) & 31, x & 1023
    v = m * 2 ** -24 if e == 0 else (float("inf") if e == 31 else (1024 + m) * 2 ** (e - 25))
    return -v if x >> 15 else v


class DB:
    def __init__(self, addon=ADDON):
        toc = os.path.join(addon, "QuestieDB_Forever.toc")
        self.meta = {}
        with open(toc, encoding="utf-8") as f:
            for line in f:
                if line.startswith("## X-"):
                    k, _, v = line[3:].partition(": ")
                    self.meta[k] = v.rstrip("\n")
        self.drops = _drop_rates(os.path.join(addon, "support", "Forever", "DropTables", "classicItemDrops.lua"))

    def _stored(self, key):
        v = self.meta.get(key)
        m = v and re.fullmatch(r"~(\d+)~", v)
        return "".join(self.meta[f"{key}-{i}"] for i in range(1, int(m.group(1)) + 1)) if m else v

    def ids(self, kind):
        return cbor(zlib.decompress(base64.b64decode(self._stored(f"X-{kind}-IDS"))))

    def get(self, kind, id_, *names):
        """{field name: value} for one mob / object / item; None when it isn't in the database."""
        s = self._stored(f"X-{kind}-{id_}-S")
        if s is None:
            return None
        row = cbor(base64.b64decode(s))
        out = {}
        for n in names or FIELDS[kind]:
            fi = FIELDS[kind][n]
            if fi in row:
                v = row[fi]
                out[n] = v.decode("utf-8", "replace") if isinstance(v, bytes) else v
            else:
                t = self._stored(f"X-{kind}-{id_}-{fi}")
                if t is not None:
                    out[n] = cbor(base64.b64decode(t))
        # a zone table holding only zone 1 (Dun Morogh) is stored as a plain list
        for f in ("spawns", "waypoints"):
            if isinstance(out.get(f), list):
                out[f] = {i + 1: v for i, v in enumerate(out[f]) if v}
        return out


def _drop_rates(path):
    """{item id: {npc id: percent}} from Questie's Wowhead drop table (a Lua table inside a string)."""
    out, cur = {}, None
    if not os.path.exists(path):
        return out
    with open(path, encoding="utf-8") as f:
        for line in f:
            m = re.match(r"\s{4}\[(\d+)\] = \{", line)
            if m:
                cur = out.setdefault(int(m.group(1)), {})
                continue
            m = re.match(r"\s{8}\[(\d+)\] = ([\d.]+)", line)
            if m and cur is not None:
                cur[int(m.group(1))] = float(m.group(2))
    return out


if __name__ == "__main__":
    db = DB()
    print(db.get("Npc", 691, "name", "minLevel", "maxLevel", "zoneID"))
    print({z: len(c) for z, c in db.get("Npc", 691, "spawns")["spawns"].items()})
    print(db.get("Item", 7070, "name", "npcDrops", "objectDrops"))
    print(sorted(db.drops.get(7070, {}).items(), key=lambda kv: -kv[1])[:5])
    print(db.get("Item", 2772, "name", "objectDrops"))
    print(len(db.ids("Npc")), len(db.ids("Object")), len(db.ids("Item")))
