-- luajit tests/share_test.lua   (run from the addon folder)
dofile("tests/stubs.lua")

-- this client's saved data, as loaded before our addon
AUCTIONATOR_SAVEDVARS = { TimeOfLastReplicateScan = 1000 }
local adb = {
  ["100"] = { m = 50, h = { ["2530"] = 60, ["2531"] = 50 }, l = {}, a = { ["2531"] = 3 } },   -- seen today by us too
  ["200"] = { m = 70, h = { ["2532"] = 70 }, l = {}, a = { ["2532"] = 1 } },                   -- we saw it later
}
Auctionator = { State = { Loaded = true, CurrentRealm = "PvP Horde" }, Database = { db = adb } }
CraftersJournalDB = {
  scans = { ["gm14-Horde"] = { time = 100, items = { [1] = {} } } },
  history = { ["gm14-Horde"] = { { time = 1 }, { time = 2 } } },
  investPrices = { ["gm14-Horde"] = { [5] = "20790:10;20791:11" } },
}
OneForAllDB = { ahScan = { ["?-Horde"] = { t = 5 } } }
LetsGetRichShared = {
  made = 2000, auctionatorScanned = 2000,
  auctionator = { ["PvP Horde"] = table.concat({
    "100\t40\t2531,55,40,9",          -- same day, the other account scanned later: its price wins
    "200\t90\t2531,90,,2",            -- an older day: ours stays the current price, the day is added
    "gr:300:5\t15\t2532,20,15,4",     -- new to us
  }, "\n") },
  cj_scans = { ["gm14-Horde"] = { time = 200, items = { [1] = {}, [2] = {} } } },
  cj_track = {}, cj_lastScanFail = { ["gm14-Horde"] = { time = 50 } },
  cj_history = { ["gm14-Horde"] = { { time = 2 }, { time = 3 } } },
  cj_investPrices = { ["gm14-Horde"] = { [5] = "20791:99;20792:12", [6] = "20792:7" } },
  ofa_ahScan = { ["?-Horde"] = { t = 9, fixed = {} } },
}

local ns = Load()
Fire("ADDON_LOADED", "LetsGetRich")
Fire("PLAYER_LOGIN")

-- Auctionator
check("same day, later scan wins", adb["100"].m == 40)
check("highest h kept", adb["100"].h["2531"] == 55 and adb["100"].h["2530"] == 60)
check("lowest l below h kept", adb["100"].l["2531"] == 40)
check("highest a", adb["100"].a["2531"] == 9)
check("we saw it on a later day: ours stays", adb["200"].m == 70)
check("their older day added", adb["200"].h["2531"] == 90 and adb["200"].h["2532"] == 70)
check("new item added", adb["gr:300:5"] and adb["gr:300:5"].m == 15 and adb["gr:300:5"].l["2532"] == 15)

-- tie when we scanned last: ours stays
local db2 = { x = { m = 5, h = { ["10"] = 5 }, l = {}, a = {} } }
ns.Share.MergeAuctionator(db2, "x", 9, ns.Share.ParseDays("10,9,,1"), false)
check("same day, we scanned later: ours stays", db2.x.m == 5 and db2.x.h["10"] == 9)
-- l equal to h is dropped
local db3 = {}
ns.Share.MergeAuctionator(db3, "y", 9, ns.Share.ParseDays("10,9,9,1"), true)
check("l not kept when it equals h", db3.y.l["10"] == nil)

-- Crafter's Journal
local cj = CraftersJournalDB
check("newer scan taken", cj.scans["gm14-Horde"].time == 200)
check("newer failed scan taken", cj.lastScanFail["gm14-Horde"].time == 50)
local h = cj.history["gm14-Horde"]
check("history union, sorted", #h == 3 and h[1].time == 1 and h[3].time == 3)
check("invest days merged, ours kept", cj.investPrices["gm14-Horde"][5] == "20790:10;20791:11;20792:12")
check("invest item added", cj.investPrices["gm14-Horde"][6] == "20792:7")

-- history cap
local mine, theirs = {}, {}
for i = 1, 200 do mine[i] = { time = i } end
for i = 1, 10 do theirs[i] = { time = 200 + i } end
local merged = ns.Share.MergeHistory(mine, theirs)
check("history capped at 200, newest kept", #merged == 200 and merged[200].time == 210 and merged[1].time == 11)

-- OneForAll
check("newer OneForAll scan", OneForAllDB.ahScan["?-Horde"].t == 9)

-- the generated file is gone after login (memory)
check("shared data released", LetsGetRichShared == nil)

-- Auctionator not ready yet at PLAYER_LOGIN: retried
Auctionator = { State = {}, Database = nil }
local adb4 = {}
LetsGetRichShared = { auctionatorScanned = 1, auctionator = { R = "7\t3\t5,3,,1" } }
local later = {}
C_Timer.After = function(_, fn) later[#later + 1] = fn end
Fire("PLAYER_LOGIN")
check("waits for Auctionator", adb4["7"] == nil and #later > 0)
Auctionator.State = { Loaded = true, CurrentRealm = "R" }
Auctionator.Database = { db = adb4 }
later[1]()
check("then shares", adb4["7"] and adb4["7"].m == 3)

-- no Shared.lua at all
LetsGetRichShared = nil
check("works without Shared.lua", pcall(Fire, "ADDON_LOADED", "LetsGetRich"))

finish("share_test")
