-- Items: item details (name, quality, level, type, icon...) for the AH Browser site. The prices come from
-- Crafter's Journal's scans, yours and the community's (tools/ahsnap.py reads them); the site needs the names, which only the game knows
-- (WoW Forever has custom items). After login, this quietly looks up the items in the scans that the site
-- doesn't have yet (Known.lua, written by tools/ahsnap.py, lists the ones it has), a few a second and never in
-- combat, and saves them in LetsGetRichDB.items (written at /reload or logout). Each lookup of an item the
-- client hasn't cached makes the server answer with GET_ITEM_INFO_RECEIVED, which other addons react to:
-- 80 a second for thousands of items stuttered the game, so it's slow and asks for each item only once.
--   items["itemID"] = "name|quality|itemLevel|reqLevel|type|subtype|equipLoc|icon|vendorPrice|stack|classID|subclassID"
-- (the same format AHSnap used, so tools/ahsnap.py reads both)
local _, ns = ...
local I = {}
ns.Items = I

local PER_TICK, TICK, PASSES = 4, 1, 3
local GetInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local queue, pos, pass, added, started = {}, 1, 1, 0, false

local function Clean(v)
  return (tostring(v == nil and "" or v):gsub("|", "/"))
end

-- returns the saved string, or nil if the client doesn't have the item yet (asking also requests it)
function I.Describe(id)
  if not GetInfo then return nil end
  local ok, name, _, quality, ilvl, req, itype, isub, stack, equip, icon, sell, classID, subclassID = pcall(GetInfo, id)
  if not ok or not name then return nil end
  return table.concat({ Clean(name), Clean(quality), Clean(ilvl), Clean(req), Clean(itype), Clean(isub), Clean(equip),
    Clean(icon), Clean(sell), Clean(stack), Clean(classID), Clean(subclassID) }, "|")
end

local function KnownSet()
  local set = {}
  if type(LetsGetRichKnown) == "string" then
    for id in LetsGetRichKnown:gmatch("%d+") do set[id] = true end
  end
  LetsGetRichKnown = nil
  return set
end

-- item IDs in Crafter's Journal's scans that we have no details for, the site doesn't have, and the game
-- didn't answer for before
function I.Missing(items, skip)
  skip = skip or {}
  local failed = type(ns.db.itemsFailed) == "table" and ns.db.itemsFailed or {}
  local out = {}
  local function Add(id)
    id = tonumber(id)
    local k = id and tostring(id)
    if k and not items[k] and not skip[k] and not failed[k] then skip[k] = true; out[#out + 1] = id end
  end
  local scans = type(CraftersJournalDB) == "table" and type(CraftersJournalDB.scans) == "table" and CraftersJournalDB.scans or {}
  for _, scan in pairs(scans) do
    for id in pairs(type(scan) == "table" and type(scan.items) == "table" and scan.items or {}) do
      Add(id)
    end
  end
  -- other players' scans, from Crafter's Journal's Windows app: items = ";id:min:quantity:listings:median:average;..."
  local shared = type(CraftersJournalPrices) == "table" and CraftersJournalPrices.houses
  for _, house in pairs(type(shared) == "table" and shared or {}) do
    if type(house) == "table" and type(house.items) == "string" then
      for id in house.items:gmatch(";(%d+):") do Add(id) end
    end
  end
  table.sort(out)
  return out
end

local function Tick()
  if ns.db.itemsOff then I.done = true; return end
  if InCombatLockdown and InCombatLockdown() then return ns.After(5, Tick) end
  local items = ns.db.items
  local retry = {}
  local n = 0
  while pos <= #queue and n < PER_TICK do
    local id = queue[pos]
    if not items[tostring(id)] then
      local s = I.Describe(id)
      if s then items[tostring(id)] = s; added = added + 1 else retry[#retry + 1] = id end
    end
    pos, n = pos + 1, n + 1
  end
  I.retry = I.retry or {}
  for _, id in ipairs(retry) do I.retry[#I.retry + 1] = id end
  if pos <= #queue then return ns.After(TICK, Tick) end
  if #I.retry > 0 and pass < PASSES then -- the server has answered most of those by now
    queue, pos, pass, I.retry = I.retry, 1, pass + 1, {}
    return ns.After(5, Tick)
  end
  -- never answered: don't ask again in later sessions
  ns.db.itemsFailed = type(ns.db.itemsFailed) == "table" and ns.db.itemsFailed or {}
  for _, id in ipairs(I.retry or {}) do ns.db.itemsFailed[tostring(id)] = true end
  I.retry = {}
  I.done = true
end

function I.Start()
  if started then return end
  started = true
  if ns.db.itemsOff then I.done = true; return end
  ns.db.items = type(ns.db.items) == "table" and ns.db.items or {}
  queue, pos, pass = I.Missing(ns.db.items, KnownSet()), 1, 1
  if #queue > 0 then Tick() else I.done = true end
end

ns.On("PLAYER_ENTERING_WORLD", function()
  if not started then ns.After(15, I.Start) end
end)

function I.Status()
  local n = 0
  for _ in pairs(ns.db.items or {}) do n = n + 1 end
  ns.Print(string.format("%d items known for the site; %d added this session%s.", n, added,
    I.done and "" or (started and string.format(", looking up %d more", #queue - pos + 1) or ", starting soon")))
end
