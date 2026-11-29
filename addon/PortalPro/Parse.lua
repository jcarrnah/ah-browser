-- PortalPro: reads chat and works out whether someone wants a portal, where to and from where.
-- Pure Lua 5.1, no game API, so tests/parse_test.lua can run it outside the game.
local _, ns = ...
ns = ns or {}
local P = {}
ns.Parse = P

-- Capitals. Key = short id used everywhere in the addon.
-- keys are Lua patterns; %f frontiers make "org" match only as a whole word.
P.CITIES = {
  OG = { name = "Orgrimmar", tag = "Org", faction = "Horde", portal = 11417, map = 1454,
         keys = { "orgrimmar", "orgrimar", "orgri", "orgim", "%f[%w]orgs?%f[%W]", "%f[%w]og%f[%W]", "%f[%w]ogri%f[%W]" } },
  UC = { name = "Undercity", tag = "UC", faction = "Horde", portal = 11418, map = 1458,
         keys = { "undercity", "under city", "%f[%w]uc%f[%W]" } },
  TB = { name = "Thunder Bluff", tag = "TB", faction = "Horde", portal = 11420, map = 1456,
         keys = { "thunder ?bluff", "%f[%w]thunder%f[%W]", "%f[%w]tb%f[%W]" } },
  SW = { name = "Stormwind", tag = "SW", faction = "Alliance", portal = 10059, map = 1453,
         keys = { "stormwind", "storm wind", "%f[%w]sw%f[%W]", "%f[%w]storm%f[%W]" } },
  IF = { name = "Ironforge", tag = "IF", faction = "Alliance", portal = 11416, map = 1455,
         keys = { "ironforge", "iron forge", "to if%f[%W]", "port if%f[%W]", "portal if%f[%W]", "tp if%f[%W]",
                  "%f[%w]if[%s%?!%.]*$", "%f[%w]if%s*[-=]?>" } },
  DN = { name = "Darnassus", tag = "Darn", faction = "Alliance", portal = 11419, map = 1457,
         keys = { "darnass?uss?", "darnas", "darrna", "darnaas", "%f[%w]darna?%f[%W]" } },
}
P.ORDER = { "OG", "UC", "TB", "SW", "IF", "DN" }

local SERVICE = { "port", "ports", "portal", "portals", "prt", "portla", "protal", "pportal", "pport", "porta",
  "tp", "tele", "teleport", "taxi", "porting" }
-- "lf mage", "need a mage": a request only when a city is named too (or it is a whisper)
local MAGE = { "mage", "mages" }
local WANT = { "wtb", "wtf", "lf", "need", "needs", "needing", "any", "anyone", "anybody", "any1", "pls", "plz",
  "please", "can", "could", "who", "seeking", "looking", "buying", "want", "wanna", "someone", "somebody" }
-- without a city, only a clear request counts in public chat ("lf port", "wtb portal")
local STRONG = { "wtb", "lf", "need", "seeking", "looking for", "buying" }
local SELL = { "wts", "wtt", "selling", "sell", "sells", "lfw", "guild", "recruit", "recruiting", "offering",
  "free port", "free portals", "cheap port", "cheap portals", "[/]w me" }
-- group finding, dungeons, summons: "LFM SFK need tank, can port" is not a portal request
local GROUP = { "tank", "tanks", "healer", "healers", "heal", "heals", "dps", "lfg", "lfm", "%f[%w]lf%dm%f[%W]", "raid",
  "dungeon", "dungeons", "summon", "summons", "summ", "sumon", "boost", "boosting", "carry", "run", "runs", "trainer",
  "addon", "quest", "rfc", "wc", "dm", "sfk", "bfd", "stocks", "stockade", "gnomer", "rfk", "rfd", "sm", "scarlet",
  "ulda", "zf", "mara", "brd", "lbrs", "ubrs", "strat", "scholo", "ony", "mc", "zg", "aq", "bwl", "naxx" }
-- someone OFFERING a port, usually in exchange for something:
-- "wtb kings at org AH will port you for free", "LF enchanter, I'll port you after"
local OFFER = {
  "%f[%w]port you%f[%W]", "%f[%w]portal you%f[%W]", "%f[%w]tp you%f[%W]", "%f[%w]port u%f[%W]", "%f[%w]tp u%f[%W]",
  "%f[%w]will port%f[%W]", "%f[%w]will portal%f[%W]", "%f[%w]will tp%f[%W]", "%f[%w]wil port%f[%W]",
  "%f[%w]i'?ll port%f[%W]", "%f[%w]i'?ll portal%f[%W]", "%f[%w]i'?ll tp%f[%W]", "%f[%w]i can port%f[%W]",
  "%f[%w]i can portal%f[%W]", "%f[%w]i port%f[%W]", "%f[%w]for free%f[%W]",
  "%f[%w]free port", "%f[%w]free tp%f[%W]", "%f[%w]in exchange%f[%W]", "%f[%w]in return%f[%W]",
  -- asking who wants one: "im in UC heading to org who ever needs a port"
  "%f[%w]who ?ever needs?%f[%W]", "%f[%w]who needs%f[%W]", "%f[%w]any ?one needs?%f[%W]",
  "%f[%w]any1 needs?%f[%W]", "%f[%w]any ?body needs?%f[%W]", "%f[%w]if any ?one needs?%f[%W]",
  "%f[%w]if any ?body needs?%f[%W]", "%f[%w]if you need%f[%W]", "%f[%w]if u need%f[%W]",
  "%f[%w]anyone want a port", "%f[%w]anyone wants a port", "%f[%w]who wants a port", "%f[%w]taking customers%f[%W]",
}
-- conjured food and water: "LF 60 mage water in UC" wants a drink, not a ride
local FOOD = { "water", "waters", "food", "foods", "conjured", "bread", "breads", "drink", "drinks", "refreshment",
  "refreshments", "table", "strudel", "strudels", "muffin", "muffins", "croissant", "croissants", "rolls", "mana food" }
-- names that contain a portal word but are places or things, not a ride
local NOISE = { "dark portal", "port of %a+", "portal trainer", "portal reagent", "rune of portals",
  "runes of portals", "%f[%w]port ratchet", "booty bay port" }

-- words that mark where the rider IS ("in TB", "from TB", "@TB") and where he GOES ("to UC")
local FROM_W = { from = true, ["in"] = true, at = true, im = true, ["i'm"] = true, inside = true, frm = true }
local TO_W = { to = true, ["2"] = true, too = true, into = true, ["for"] = true, towards = true }
local OR_SEP = { "^%s*or%s*$", "^%s*/%s*$", "^%s*,%s*$", "^%s*an?d?%s*/?%s*or%s*$" }

local function wordPattern(w)
  if w:find("[%%%[]") then return w end -- already a pattern
  return "%f[%w]" .. w:gsub("([%-%.%+%*%?%^%$%(%)])", "%%%1"):gsub("'", "%%'") .. "%f[%W]"
end

local function has(msg, list)
  for _, w in ipairs(list) do
    if msg:find(wordPattern(w)) then return w end
  end
end
P.Has = has

-- strip colour codes, links and textures, lower-case, squash whitespace
function P.Clean(raw)
  if type(raw) ~= "string" then return nil end
  local msg = raw:lower()
    :gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    :gsub("|h.-|h", ""):gsub("|h", ""):gsub("|t.-|t", "")
    :gsub("{.-}", " ")          -- raid icons {star}
    :gsub("[%s]+", " ")
  return msg
end

-- extra aliases from settings: { OG = {"orggy"}, ... } (plain words)
local extra = {}
function P.SetExtraAliases(t) extra = t or {} end

-- Every capital named in the message: { {k=, s=, e=}, ... } ordered by position.
function P.Mentions(msg)
  local found = {}
  for _, k in ipairs(P.ORDER) do
    local best, bestE
    local function try(p)
      local s, e = msg:find(p)
      if s and (not best or s < best) then best, bestE = s, e end
    end
    for _, p in ipairs(P.CITIES[k].keys) do try(p) end
    for _, w in ipairs(extra[k] or {}) do try(wordPattern(w:lower())) end
    if best then found[#found + 1] = { k = k, s = best, e = bestE } end
  end
  table.sort(found, function(a, b) return a.s < b.s end)
  return found
end

local function lastWord(text)
  return text:match("([%w']+)[%s%p]*$")
end

-- Where the rider goes and where he is.
-- Returns dest, from, fromExplicit, choices (list of keys when "uc or org")
function P.Route(msg)
  local m = P.Mentions(msg)
  if #m == 0 then return nil end
  local dest, from, fromExplicit
  for i, c in ipairs(m) do
    local before = msg:sub(1, c.s - 1)
    local w = lastWord(before)
    if before:match("@%s*$") or (w and FROM_W[w]) then
      if not from then from, fromExplicit = c.k, true end
    elseif before:match("[-=]>%s*$") or before:match(">>?%s*$") or (w and TO_W[w]) then
      dest = dest or c.k
    end
  end
  -- "uc or org", "uc/org": either one is fine for the rider
  if not dest and #m >= 2 then
    local choices = {}
    for i = 1, #m - 1 do
      local between = msg:sub(m[i].e + 1, m[i + 1].s - 1)
      local isOr = false
      for _, p in ipairs(OR_SEP) do if between:match(p) then isOr = true end end
      if isOr then
        choices[#choices + 1] = m[i].k
        if i == #m - 1 then choices[#choices + 1] = m[i + 1].k end
      end
    end
    if #choices >= 2 then
      local cleaned = {}
      for _, k in ipairs(choices) do if k ~= from then cleaned[#cleaned + 1] = k end end
      return nil, from, fromExplicit, cleaned
    end
  end
  if not dest and not from then
    dest = m[#m].k
    if #m >= 2 then from = m[1].k end              -- "uc org", "uc - org": first is where he is
  elseif not dest then
    for _, c in ipairs(m) do if c.k ~= from then dest = c.k; break end end
  elseif not from and #m >= 2 then
    for _, c in ipairs(m) do if c.k ~= dest then from = c.k; break end end
  end
  if dest == from then from, fromExplicit = nil, nil end
  return dest, from, fromExplicit
end

-- opts: { whisper = bool, bareCity = bool (allow "org pls" with no portal word),
--         block = {words}, triggers = {phrases that always count} }
-- Returns nil, reason   when it is not a request
-- or { dest = key|nil, from = key|nil, fromExplicit = bool, choices = {keys}|nil, why = string }
function P.Request(raw, opts)
  opts = opts or {}
  local msg = P.Clean(raw)
  if not msg or msg == "" then return nil, "empty" end
  for _, n in ipairs(NOISE) do msg = msg:gsub(n, " ") end
  local b = opts.block and has(msg, opts.block)
  if b then return nil, "blocked word '" .. b .. "'" end
  local s = has(msg, SELL)
  if s then return nil, "selling/advert ('" .. s .. "')" end
  local g = has(msg, GROUP)
  if g then return nil, "group/dungeon talk ('" .. g .. "')" end
  for _, p in ipairs(OFFER) do
    local s1, e1 = msg:find(p)
    if s1 then return nil, "offering a port ('" .. msg:sub(s1, e1) .. "')" end
  end

  local trig = opts.triggers and has(msg, opts.triggers)
  local service = has(msg, SERVICE)
  local mage = has(msg, MAGE)
  local want = has(msg, WANT) or msg:find("%?")
  local m = P.Mentions(msg)
  local words = select(2, msg:gsub("%S+", ""))

  if not trig and not service then
    local fd = has(msg, FOOD)
    if fd then return nil, "food/water request ('" .. fd .. "')" end
  end

  if not trig then
    if not service and not mage then
      -- "org pls" / "uc?" whispered to us, after an advert or face to face
      if not (opts.bareCity and #m > 0 and words <= 4) then return nil, "no portal word" end
    elseif not service and mage and #m == 0 and not opts.whisper then
      return nil, "asks for a mage but names no city"
    end
    if not opts.whisper and not want and not (opts.bareCity and #m > 0) then
      return nil, "no asking word (wtb/lf/need/?)"
    end
    if #m == 0 and not opts.whisper and not has(msg, STRONG) then
      return nil, "no city and no clear wtb/lf"
    end
  end

  local dest, from, fromExplicit, choices = P.Route(msg)
  -- "lf mage in uc" only says where they are; without "port" it is not a ride
  if not trig and not service and mage and not dest and not choices and not opts.whisper then
    return nil, "asks for a mage but names no destination"
  end
  local why = trig and ("trigger '" .. trig .. "'") or (service and ("'" .. service .. "'") or (mage and "'mage'") or "city reply")
  return { dest = dest, from = from, fromExplicit = fromExplicit, choices = choices, why = why, offer = P.Offer(raw) }
end

-- Money named in a message: "30s", "1g 50s", "1g50s", "1.5g", "50 silver" -> copper, or nil.
-- Only numbers followed by a money unit count, so "lf 60 mage" or "lf2m" are not money.
local MONEY_UNIT = { g = 10000, gold = 10000, gld = 10000, s = 100, silver = 100, sil = 100, slv = 100,
  c = 1, copper = 1, cop = 1 }
function P.Offer(raw)
  local msg = P.Clean(raw)
  if not msg then return nil end
  local total, found, lastE = 0, false, nil
  for s, num, unit, e in msg:gmatch("()(%d+%.?%d*)%s?(%a+)()") do
    local mult = MONEY_UNIT[unit]
    if mult then
      if found and not msg:sub(lastE, s - 1):match("^[%s,]*$") then break end -- a second, separate amount
      total, found, lastE = total + tonumber(num) * mult, true, e
    elseif found then
      break
    end
  end
  return found and math.floor(total + 0.5) or nil
end

-- Only the city, for answers like "stormwind pls" after we asked which city.
-- Returns the destination (and origin if the reply says "im in X").
function P.Reply(raw)
  local msg = P.Clean(raw)
  if not msg then return nil end
  local dest, from, fromExplicit, choices = P.Route(msg)
  return dest, from, fromExplicit, choices
end

-- "I'm in UC", "at TB": an explicit statement of where the rider is, used to
-- catch customers in another city after they were invited.
function P.StatedOrigin(raw)
  local msg = P.Clean(raw)
  if not msg then return nil end
  local _, from, explicit = P.Route(msg)
  if explicit then return from end
end

return P
