-- Writes site/dungeons.json from OneForAll's dungeon files (Interface/AddOns/OneForAll/Data/Dungeons/*.lua, GPL-3.0,
-- by Smoergi; sources in its DUNGEON_DATA_SOURCES.txt): each dungeon's level, location, quests (id, level, required
-- level, faction, where to pick up and turn in, rewards) and bosses with their loot. The AH Browser's character page
-- marks the quests you've done and the loot that's an upgrade.
--   luajit tools/dungeons.lua ["<OneForAll folder>"]      (from the repo folder)
local dir = arg[1] or [[C:\BNET\World of Warcraft\_forever_\Interface\AddOns\OneForAll]]
local out = "site/dungeons.json"

local FLT = { DUNGEON_REGISTRY = {} }
local p = io.popen('dir /b "' .. dir .. '\\Data\\Dungeons\\*.lua"')
local n = 0
for file in p:lines() do
  local f = assert(loadfile(dir .. "\\Data\\Dungeons\\" .. file))
  local ok, err = pcall(f, "OneForAll", FLT)
  if ok then n = n + 1 else io.stderr:write(file .. ": " .. tostring(err) .. "\n") end
end
p:close()
-- drop chances (percent; DUNGEON_DROP_CHANCE[dungeon][boss or "Trash"][item]), prerequisite chains per quest, keys
for _, extra in ipairs({ "DungeonDropChance.lua", "DungeonQuestChains.lua", "DungeonKeys.lua" }) do
  local f = loadfile(dir .. [[\Data\]] .. extra)
  local ok, err = pcall(f or error, "OneForAll", FLT)
  if not ok then io.stderr:write(extra .. ": " .. tostring(err) .. "\n") end
end
local CHANCE, CHAINS, KEYS = FLT.DUNGEON_DROP_CHANCE or {}, FLT.QUEST_PREREQ_CHAINS or {}, FLT.DUNGEON_KEYS or {}
-- loot rows with their drop chance as a 5th field (nil when unknown)
local function withChance(loot, chances)
  local out = {}
  for i, l in ipairs(loot or {}) do
    out[i] = { l[1], l[2], l[3], l[4], chances and chances[l[1]] or nil }
    if out[i][5] == nil then out[i][5] = false end
  end
  return out
end

-- small JSON writer: arrays when the keys are 1..n, objects otherwise; functions and userdata dropped
local function enc(v)
  local t = type(v)
  if t == "string" then
    return '"' .. v:gsub('[%c"\\]', function(c)
      local m = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
      return m[c] or string.format("\\u%04x", c:byte())
    end) .. '"'
  elseif t == "number" then
    return (v == math.floor(v) and string.format("%d", v)) or string.format("%.4g", v)
  elseif t == "boolean" then
    return tostring(v)
  elseif t == "table" then
    local len = #v
    local count = 0
    for _ in pairs(v) do count = count + 1 end
    local parts = {}
    if count == len then
      for i = 1, len do parts[i] = enc(v[i]) end
      return "[" .. table.concat(parts, ",") .. "]"
    end
    local keys = {}
    for k, x in pairs(v) do if type(x) ~= "function" then keys[#keys + 1] = k end end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, k in ipairs(keys) do parts[#parts + 1] = enc(tostring(k)) .. ":" .. enc(v[k]) end
    return "{" .. table.concat(parts, ",") .. "}"
  end
  return "null"
end

-- only what the site uses
local KEEP_Q = { "id", "name", "level", "requires", "faction", "pickup", "turnin", "objective", "rewardItems", "rewardChoice", "note", "class" }
local list = {}
for name, d in pairs(FLT.DUNGEON_REGISTRY) do
  local qs = {}
  for _, q in ipairs(d.quests or {}) do
    local o = {}
    for _, k in ipairs(KEEP_Q) do o[k] = q[k] end
    if CHAINS[q.id] then
      o.chain = {}
      for i, st in ipairs(CHAINS[q.id]) do o.chain[i] = { id = st.id, name = st.name, optional = st.optional } end
    end
    qs[#qs + 1] = o
  end
  local bosses = {}
  for _, b in ipairs(d.bosses or {}) do
    bosses[#bosses + 1] = { name = b.name, npcID = b.npcID, rare = b.rare, loot = withChance(b.loot, (CHANCE[name] or {})[b.name]) }
  end
  local keys = {}
  for _, k in ipairs(KEYS[name] or {}) do
    keys[#keys + 1] = { item = k.item, name = k.name, required = k.required, summary = k.summary }
  end
  list[#list + 1] = { name = name, level = d.level, location = d.location, quests = qs, bosses = bosses,
    trash = withChance(d.trashLoot, (CHANCE[name] or {})["Trash"]), keys = keys }
end
table.sort(list, function(a, b)
  local la, lb = tonumber((a.level or ""):match("%d+")) or 99, tonumber((b.level or ""):match("%d+")) or 99
  return la < lb or (la == lb and a.name < b.name)
end)

local fh = assert(io.open(out, "wb"))
fh:write('{"_about":"From OneForAll\'s dungeon data (GPL-3.0, Smoergi), by tools/dungeons.lua. Loot: [item id, name, kind, quality, drop % or false]; rewards: [item id, name, quality]; chain: prerequisite quests; keys: what opens it.",')
fh:write('"dungeons":' .. enc(list) .. "}\n")
fh:close()
print(n .. " dungeon files -> " .. #list .. " dungeons in " .. out)

-- site/enchants.json: OneForAll's BiS enchant per class / spec / slot (Data/BisLists.lua, from wowtbc.gg) and what each
-- enchant is (Data/Enchants.lua: text, name, profession, the item that applies it, where to get it)
local EF = {}
for _, file in ipairs({ "BisLists.lua", "Enchants.lua" }) do
  local f = loadfile(dir .. [[\Data\]] .. file)
  local ok, err = pcall(f or error, "OneForAll", EF)
  if not ok then io.stderr:write(file .. ": " .. tostring(err) .. "\n") end
end
local bisE, used = {}, {}
for class, specs in pairs(EF.BIS_ENCHANTS or {}) do
  bisE[class] = {}
  for spec, lists in pairs(specs) do
    bisE[class][spec] = {}
    for slot, e in pairs(lists.preraid or {}) do
      bisE[class][spec][slot] = e[1]
      used[e[1]] = e[2]
    end
  end
end
local info = {}
for id, spell in pairs(used) do info[tostring(id)] = { text = (EF.ENCHANTS or {})[id] and EF.ENCHANTS[id][1] or nil, spell = spell } end
-- the recipe the BiS list names (its spell) first: one enchant effect can come from recipes for several slots
for pass = 1, 2 do
  for _, o in ipairs(EF.ENCHANT_OPTIONS or {}) do
    local x = info[tostring(o.e)]
    if x and not x.name and (pass == 2 or o.s == x.spell) then x.name, x.prof, x.item, x.src, x.req = o.n, o.p, o.i, o.src, o.req end
  end
end
-- every enchant's text, so the site can say what you have on now
local texts = {}
for id, e in pairs(EF.ENCHANTS or {}) do texts[tostring(id)] = e[1] end
local fe = assert(io.open("site/enchants.json", "wb"))
fe:write('{"_about":"OneForAll BiS enchants (GPL-3.0, Smoergi; picks from wowtbc.gg) by tools/dungeons.lua: bis[class][spec][slot] = enchant id; info: name, text, profession, item that applies it; text: every enchant id.",')
fe:write('"bis":' .. enc(bisE) .. ',"info":' .. enc(info) .. ',"text":' .. enc(texts) .. "}\n")
fe:close()
print("BiS enchants -> site/enchants.json")
