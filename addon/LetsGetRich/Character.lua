-- Character: what the AH Browser's character page needs, saved at login and at every /reload or logout (the game
-- writes LetsGetRichDB then; tools/ahsnap.py reads it into the site's characters.json):
--   chars[GUID] = { name, realm, class, race, faction, level, zone, money, t,
--                   gear = { [slot id] = item link }, bags = { links }, bank = { links } (gear only; the bank as of
--                   its last visit), quests = { { id, title, level, done } }, completed = "id,id,..." }
--   bis[CLASS] = { [spec] = { [slot] = { item IDs, BiS first } } }   from OneForAll's public API (OneForAll_API)
-- Only this account's own characters, only for the user's own site (behind Cloudflare Access).
local _, ns = ...
local C = {}
ns.Character = C

-- fn(...) with every result, or nil when fn is missing or fails
local function pass(ok, ...) if ok then return ... end end
local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  return pass(pcall(fn, ...))
end

function C.Gear()
  local gear = {}
  for slot = 1, 19 do
    local link = call(GetInventoryItemLink, "player", slot)
    if link then gear[slot] = link end
  end
  return gear
end

-- gear you carry but don't wear, as item links: what's in these containers that can be equipped
local SKIP_EQUIP = { [""] = true, INVTYPE_NON_EQUIP = true, INVTYPE_NON_EQUIP_IGNORE = true, INVTYPE_BAG = true,
  INVTYPE_QUIVER = true, INVTYPE_AMMO = true }
local function Carried(bags)
  local CC = C_Container
  local num = CC and CC.GetContainerNumSlots or GetContainerNumSlots
  local link = CC and CC.GetContainerItemLink or GetContainerItemLink
  local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  local out = {}
  for _, bag in ipairs(bags) do
    for slot = 1, call(num, bag) or 0 do
      local l = call(link, bag, slot)
      if type(l) == "string" then
        local equip = select(4, call(instant, l))
        if equip == nil and type(instant) == "function" then equip = "" end   -- no info: not gear we can rank
        if type(instant) ~= "function" or not SKIP_EQUIP[equip] then out[#out + 1] = l end
      end
    end
  end
  return out
end

-- the backpack and the four bags
function C.Bags()
  local bags = {}
  for b = 0, NUM_BAG_SLOTS or 4 do bags[#bags + 1] = b end
  return Carried(bags)
end

-- the bank and its bags: readable only while the bank is open
function C.Bank()
  local first = (NUM_BAG_SLOTS or 4) + 1
  local bags = { BANK_CONTAINER or -1 }
  for b = first, first + (NUM_BANKBAGSLOTS or 7) - 1 do bags[#bags + 1] = b end
  return Carried(bags)
end
local bankOpen = false

-- the quest log: { { id, title, level, done } }, headers left out
function C.QuestLog()
  local out = {}
  local Q = C_QuestLog
  local n = Q and call(Q.GetNumQuestLogEntries) or call(GetNumQuestLogEntries) or 0
  for i = 1, n do
    if Q and Q.GetInfo then
      local info = call(Q.GetInfo, i)
      if type(info) == "table" and not info.isHeader and info.questID then
        out[#out + 1] = { id = info.questID, title = info.title, level = info.level,
          done = (call(Q.IsComplete, info.questID) and true) or nil }
      end
    else
      local title, level, _, isHeader, _, isComplete, _, id = call(GetQuestLogTitle, i)
      if title and not isHeader and id then
        out[#out + 1] = { id = id, title = title, level = level, done = (isComplete == 1 or isComplete == true) or nil }
      end
    end
  end
  return out
end

-- every quest this character has turned in, as "id,id,..." (thousands of them: one string keeps the file small)
function C.Completed()
  local ids = {}
  local all = C_QuestLog and call(C_QuestLog.GetAllCompletedQuestIDs)
  if type(all) == "table" then
    for _, id in ipairs(all) do ids[#ids + 1] = id end
  else
    local t = call(GetQuestsCompleted)
    if type(t) == "table" then for id in pairs(t) do ids[#ids + 1] = id end end
  end
  table.sort(ids)
  return table.concat(ids, ",")
end

-- OneForAll's BiS lists for one class, through its public API: { [spec] = { [slot] = { ids } } }
function C.Bis(class)
  local api = OneForAll_API
  if not (type(api) == "table" and (api.version or 0) >= 1 and api.GetBisSpecs and api.GetBisList) then return nil end
  local specs = call(api.GetBisSpecs, class)
  if type(specs) ~= "table" then return nil end
  local out = {}
  for _, spec in ipairs(specs) do
    local list = call(api.GetBisList, class, spec)
    if type(list) == "table" then out[spec] = list end
  end
  return next(out) and out or nil
end

-- atLogout: by PLAYER_LOGOUT on a real exit the game has already unloaded the equipment and the quest history (every
-- slot reads empty), so then nothing that reads empty replaces what was saved while playing
function C.Save(atLogout)
  local guid = call(UnitGUID, "player")
  if not guid then return end
  local name, realm = call(UnitFullName, "player")
  local _, class = call(UnitClass, "player")
  local _, race = call(UnitRace, "player")
  ns.db.chars = type(ns.db.chars) == "table" and ns.db.chars or {}
  local old = type(ns.db.chars[guid]) == "table" and ns.db.chars[guid] or {}
  local new = {
    name = name or call(UnitName, "player"), realm = realm or call(GetRealmName), class = class, race = race,
    faction = call(UnitFactionGroup, "player"), level = call(UnitLevel, "player"),
    zone = call(GetRealZoneText) or call(GetZoneText), money = call(GetMoney), t = call(time),
    gear = C.Gear(), quests = C.QuestLog(), completed = C.Completed(),
    bags = C.Bags(), bank = bankOpen and C.Bank() or old.bank,
  }
  if next(new.gear) == nil and old.gear then new.gear = old.gear end
  if atLogout and next(new.bags) == nil and old.bags then new.bags = old.bags end
  if new.completed == "" and old.completed then new.completed = old.completed end
  if atLogout and old.quests then new.quests = old.quests end
  if atLogout and not new.zone then new.zone = old.zone end
  if atLogout and (new.money or 0) == 0 and old.money then new.money = old.money end
  ns.db.chars[guid] = new
  if class then
    ns.db.bis = type(ns.db.bis) == "table" and ns.db.bis or {}
    ns.db.bis[class] = C.Bis(class) or ns.db.bis[class]
  end
end

-- while playing: at login (the quest log fills a moment later), after gear or quest changes (a few seconds later,
-- once per burst), and once more when the game is about to write the saved data
local pending = false
local function Soon()
  if pending then return end
  pending = true
  ns.After(3, function() pending = false; pcall(C.Save) end)
end
ns.On("PLAYER_LOGIN", function() ns.After(10, function() pcall(C.Save) end) end)
for _, e in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_REMOVED", "PLAYER_LEVEL_UP",
  "ZONE_CHANGED_NEW_AREA", "BAG_UPDATE_DELAYED", "PLAYERBANKSLOTS_CHANGED" }) do ns.On(e, Soon) end
-- the bank: saved while it's open, and once more as it closes (after that it can't be read; the saved copy stays)
ns.On("BANKFRAME_OPENED", function() bankOpen = true; Soon() end)
ns.On("BANKFRAME_CLOSED", function() pcall(C.Save); bankOpen = false end)
ns.On("PLAYER_LOGOUT", function() pcall(C.Save, true) end)
