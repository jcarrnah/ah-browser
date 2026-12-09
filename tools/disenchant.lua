-- Writes site/disenchant.json from OneForAll's Data/Disenchant.lua (GPL-3.0, by Smoergi): what disenchanting gives,
-- by quality and item level, for the AH Browser's "Disenchant flips" (buy gear, disenchant it, sell the materials).
-- OneForAll's own note: the well-known Classic chances, an estimate (WoW Forever may differ).
--   luajit tools/disenchant.lua ["<OneForAll folder>"]      (from the repo folder)
-- JSON: { "<quality>": [[highest item level, armor parts, weapon parts or null], ...] }, parts = [[item, chance, min, max], ...]
local dir = arg[1] or [[C:\BNET\World of Warcraft\_forever_\Interface\AddOns\OneForAll]]
local FLT = {}
assert(loadfile(dir .. [[\Data\Disenchant.lua]]))("OneForAll", FLT)

local function parts(p)
  if not p then return "null" end
  local o = {}
  for _, x in ipairs(p) do o[#o + 1] = string.format("[%d,%s,%d,%d]", x[1], tostring(x[2]), x[3], x[4]) end
  return "[" .. table.concat(o, ",") .. "]"
end
local q = {}
for quality, tiers in pairs(FLT.DISENCHANT) do
  local t = {}
  for _, tier in ipairs(tiers) do t[#t + 1] = string.format("[%d,%s,%s]", tier[1], parts(tier.armor), parts(tier.weapon)) end
  q[#q + 1] = string.format('"%d":[%s]', quality, table.concat(t, ","))
end
table.sort(q)
local f = assert(io.open("site/disenchant.json", "w"))
f:write("{", table.concat(q, ","), "}\n")
f:close()
print("site/disenchant.json")
