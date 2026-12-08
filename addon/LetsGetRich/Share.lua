-- Share: puts the other accounts' AH data into this client's addons, at every login and /reload.
--
-- auctionator-sync merges the accounts' SavedVariables files, but a running client never sees that: /reload makes
-- WoW save its in-memory copy over the merged file and then load that same copy back. So the sync also writes
-- Shared.lua (an addon file: /reload reads it fresh, the game never writes it) with the recent merged data, and
-- this merges it in memory with the same rules the sync uses:
--   Auctionator (tooltips; and everything reading Auctionator.API: Crafter's Journal, Disenchantry,
--     ForeverRoutes, OneForAll's crafting calculators): per item every day kept, highest h and a, lowest l, and
--     m (the current price) from whichever saw the item on the later day. On the same day, the account that
--     scanned last wins (Auctionator's own scan time stamps).
--   Crafter's Journal (per auction house): scans, tracked auctions, last failed scan - the newer one; hourly
--     history - every entry from both, newest 200; Investments daily prices - every day from both.
--   OneForAll's Cheap Upgrade scan (per auction house) - the newer one.
local _, ns = ...
local S = {}
ns.Share = S

local HISTORY_MAX = 200 -- Crafter's Journal's History.MAX
local BUDGET_MS = 3     -- Auctionator merging per frame: ~140k entries spread thin, not 35 frames of 4000
local CHECK_EVERY = 50  -- lines between clock checks
local report = {}       -- what the last load took, for /lgr

---------------------------------------------------------------- Auctionator

local function LastDay(e)
  local top = -1
  for d in pairs(type(e.h) == "table" and e.h or {}) do
    local n = tonumber(d)
    if n and n > top then top = n end
  end
  return top
end

-- "day,h,l,a;day,h,l,a" -> { h = {}, l = {}, a = {} } with string day keys, as Auctionator keeps them
function S.ParseDays(cells)
  local h, l, a = {}, {}, {}
  for day, hv, lv, av in cells:gmatch("(%d+),(%d*),(%d*),(%d*)") do
    if hv ~= "" then h[day] = tonumber(hv) end
    if lv ~= "" then l[day] = tonumber(lv) end
    if av ~= "" then a[day] = tonumber(av) end
  end
  return { h = h, l = l, a = a }
end

-- Merges a shared entry into db[key]. sharedWins: the shared data is from a later scan than this account's.
-- Returns true when anything changed.
function S.MergeAuctionator(db, key, m, days, sharedWins)
  local cur = db[key]
  if type(cur) ~= "table" then
    local l = {}
    for d, v in pairs(days.l) do
      if days.h[d] == nil or v < days.h[d] then l[d] = v end
    end
    db[key] = { m = m, h = days.h, l = l, a = days.a }
    return true
  end
  local changed = false
  local mine, theirs = LastDay(cur), LastDay(days)
  if (theirs > mine or (theirs == mine and sharedWins)) and cur.m ~= m then
    cur.m = m
    changed = true
  end
  cur.h = type(cur.h) == "table" and cur.h or {}
  cur.a = type(cur.a) == "table" and cur.a or {}
  cur.l = type(cur.l) == "table" and cur.l or {}
  for field, keep in pairs({ h = math.max, a = math.max }) do
    local t = cur[field]
    for d, v in pairs(days[field]) do
      local new = t[d] and keep(t[d], v) or v
      if new ~= t[d] then t[d] = new; changed = true end
    end
  end
  for d, v in pairs(days.l) do
    local new = cur.l[d] and math.min(cur.l[d], v) or v
    if new ~= cur.l[d] then cur.l[d] = new; changed = true end
  end
  for d, v in pairs(cur.l) do -- Auctionator only keeps l when it's below that day's h
    if cur.h[d] and v >= cur.h[d] then cur.l[d] = nil end
  end
  return changed
end

local function MyScanTime()
  local saved = type(AUCTIONATOR_SAVEDVARS) == "table" and AUCTIONATOR_SAVEDVARS or {}
  local best = 0
  for _, k in ipairs({ "TimeOfLastReplicateScan", "TimeOfLastBrowseScan", "TimeOfLastGetAllScan" }) do
    if type(saved[k]) == "number" and saved[k] > best then best = saved[k] end
  end
  return best
end

-- packed = "key\tm\tdays\n..." ; runs a few milliseconds per frame, then done(changed, total)
local Clock = debugprofilestop or function() return os.clock() * 1000 end
function S.ApplyAuctionator(db, packed, sharedWins, done)
  local pos, changed, total = 1, 0, 0
  local function Step()
    local n, stopAt = 0, Clock() + BUDGET_MS
    while pos <= #packed and (n == 0 or n % CHECK_EVERY ~= 0 or Clock() < stopAt) do
      local stop = packed:find("\n", pos, true) or (#packed + 1)
      local key, m, cells = packed:sub(pos, stop - 1):match("^([^\t]+)\t(%d+)\t(.*)$")
      if key then
        total = total + 1
        if S.MergeAuctionator(db, key, tonumber(m), S.ParseDays(cells), sharedWins) then changed = changed + 1 end
      end
      pos, n = stop + 1, n + 1
    end
    if pos <= #packed then ns.After(0, Step) else done(changed, total) end
  end
  Step()
end

local function AuctionatorReady()
  local A = Auctionator
  return type(A) == "table" and A.State and A.State.Loaded and A.State.CurrentRealm and A.Database
    and type(A.Database.db) == "table"
end

local function ShareAuctionator(shared, tries)
  if not (Auctionator and shared.auctionator) then return end
  if not AuctionatorReady() then -- Auctionator reads its database at PLAYER_LOGIN; we may run first
    if tries < 50 then ns.After(0.1, function() ShareAuctionator(shared, tries + 1) end) end
    return
  end
  local realm = Auctionator.State.CurrentRealm
  local packed = shared.auctionator[realm]
  if type(packed) ~= "string" then
    report.auctionator = "nothing shared for " .. tostring(realm)
    return
  end
  local wins = (shared.auctionatorScanned or 0) > MyScanTime()
  S.ApplyAuctionator(Auctionator.Database.db, packed, wins, function(changed, total)
    report.auctionator = string.format("%d of %d recent prices updated", changed, total)
  end)
end

---------------------------------------------------------------- Crafter's Journal

local function Time(t)
  return type(t) == "table" and type(t.time) == "number" and t.time or 0
end

function S.MergeHistory(mine, theirs)
  local seen, all = {}, {}
  for _, list in ipairs({ mine or {}, theirs or {} }) do
    for _, e in ipairs(list) do
      if type(e) == "table" and e.time and not seen[e.time] then
        seen[e.time] = true
        all[#all + 1] = e
      end
    end
  end
  table.sort(all, function(a, b) return a.time < b.time end)
  local out = {}
  for i = math.max(1, #all - HISTORY_MAX + 1), #all do out[#out + 1] = all[i] end
  return out, #all ~= #(mine or {})
end

-- "day:price;day:price": every day from both, the ones already here kept
function S.MergeDays(mine, theirs)
  local days, order = {}, {}
  for _, src in ipairs({ theirs or "", mine or "" }) do
    for d, p in src:gmatch("(%d+):(%d+)") do
      d = tonumber(d)
      if not days[d] then order[#order + 1] = d end
      days[d] = p
    end
  end
  table.sort(order)
  local parts = {}
  for _, d in ipairs(order) do parts[#parts + 1] = d .. ":" .. days[d] end
  return table.concat(parts, ";")
end

function S.ApplyCraftersJournal(db, shared)
  local n = 0
  local function Tbl(name)
    if type(db[name]) ~= "table" then db[name] = {} end
    return db[name]
  end
  for _, name in ipairs({ "scans", "track", "lastScanFail" }) do
    for key, theirs in pairs(shared["cj_" .. name] or {}) do
      local t = Tbl(name)
      if Time(theirs) > Time(t[key]) then t[key] = theirs; n = n + 1 end
    end
  end
  for key, theirs in pairs(shared.cj_history or {}) do
    local t = Tbl("history")
    local merged, changed = S.MergeHistory(t[key], theirs)
    if changed then t[key] = merged; n = n + 1 end
  end
  for key, items in pairs(shared.cj_investPrices or {}) do
    local t = Tbl("investPrices")
    t[key] = type(t[key]) == "table" and t[key] or {}
    for item, packed in pairs(items) do
      local merged = S.MergeDays(t[key][item], packed)
      if merged ~= t[key][item] then t[key][item] = merged; n = n + 1 end
    end
  end
  return n
end

---------------------------------------------------------------- OneForAll

function S.ApplyOneForAll(db, shared)
  local n = 0
  for key, theirs in pairs(shared.ofa_ahScan or {}) do
    db.ahScan = type(db.ahScan) == "table" and db.ahScan or {}
    local mine = db.ahScan[key]
    local t1 = type(mine) == "table" and tonumber(mine.t) or 0
    if (tonumber(theirs.t) or 0) > t1 then db.ahScan[key] = theirs; n = n + 1 end
  end
  return n
end

---------------------------------------------------------------- when

ns.On("LOADED", function()
  local shared = LetsGetRichShared
  if type(shared) ~= "table" then
    report.none = true
    return
  end
  report.made = shared.made
  -- Crafter's Journal and OneForAll load before us (OptionalDeps) and read their data when it's used
  if type(CraftersJournalDB) == "table" then
    report.cj = S.ApplyCraftersJournal(CraftersJournalDB, shared)
  end
  if type(OneForAllDB) == "table" then
    report.ofa = S.ApplyOneForAll(OneForAllDB, shared)
  end
end)

ns.On("PLAYER_LOGIN", function()
  local shared = LetsGetRichShared
  if type(shared) ~= "table" then return end
  ShareAuctionator(shared, 0)
  -- the parts other code may still want are in the addons now; let the big strings go
  ns.After(5, function() LetsGetRichShared = nil end)
end)

function S.Status()
  if report.none then
    ns.Print("No shared data loaded (Shared.lua is missing: is auctionator-sync running?).")
    return
  end
  ns.Print(string.format("Shared data from %s. Auctionator: %s. Crafter's Journal: %s tables updated. OneForAll: %s.",
    report.made and date("%b %d %H:%M", report.made) or "?", report.auctionator or "not loaded",
    tostring(report.cj or 0), (report.ofa or 0) > 0 and "newer scan taken" or "up to date"))
end
