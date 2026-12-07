-- Items: item details (name, quality, level, type, icon...) for the AH Browser site. The prices come from
-- Crafter's Journal's scans (tools/ahsnap.py reads them); the site needs the names, which only the game knows
-- (WoW Forever has custom items). After login, this quietly looks up every item in the latest scan that it
-- hasn't seen yet, a few per tick, and saves them in LetsGetRichDB.items (written at /reload or logout).
--   items["itemID"] = "name|quality|itemLevel|reqLevel|type|subtype|equipLoc|icon|vendorPrice|stack|classID|subclassID"
-- (the same format AHSnap used, so tools/ahsnap.py reads both)
local _, ns = ...
local I = {}
ns.Items = I

local PER_TICK, TICK, PASSES = 40, 0.5, 3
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

-- item IDs in Crafter's Journal's scans that we have no details for
function I.Missing(items)
  local out = {}
  local scans = type(CraftersJournalDB) == "table" and type(CraftersJournalDB.scans) == "table" and CraftersJournalDB.scans or {}
  for _, scan in pairs(scans) do
    for id in pairs(type(scan) == "table" and type(scan.items) == "table" and scan.items or {}) do
      id = tonumber(id)
      if id and not items[tostring(id)] then out[#out + 1] = id end
    end
  end
  table.sort(out)
  return out
end

local function Tick()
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
  I.done = true
end

function I.Start()
  if started then return end
  started = true
  ns.db.items = type(ns.db.items) == "table" and ns.db.items or {}
  queue, pos, pass = I.Missing(ns.db.items), 1, 1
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
