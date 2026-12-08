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
    qs[#qs + 1] = o
  end
  local bosses = {}
  for _, b in ipairs(d.bosses or {}) do
    bosses[#bosses + 1] = { name = b.name, npcID = b.npcID, rare = b.rare, loot = b.loot }
  end
  list[#list + 1] = { name = name, level = d.level, location = d.location, quests = qs, bosses = bosses, trash = d.trashLoot }
end
table.sort(list, function(a, b)
  local la, lb = tonumber((a.level or ""):match("%d+")) or 99, tonumber((b.level or ""):match("%d+")) or 99
  return la < lb or (la == lb and a.name < b.name)
end)

local fh = assert(io.open(out, "wb"))
fh:write('{"_about":"From OneForAll\'s dungeon data (GPL-3.0, Smoergi), by tools/dungeons.lua. Loot and rewards: [item id, name, kind, quality].",')
fh:write('"dungeons":' .. enc(list) .. "}\n")
fh:close()
print(n .. " dungeon files -> " .. #list .. " dungeons in " .. out)
