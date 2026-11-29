-- luajit tests/parse_test.lua   (run from the addon folder)
local ns = {}
assert(loadfile("Parse.lua"))("PortalPro", ns)
local P = ns.Parse

local fails, total = 0, 0
local function check(label, got, want)
  total = total + 1
  if got ~= want then
    fails = fails + 1
    print(("FAIL  %-48s got %s, want %s"):format(label, tostring(got), tostring(want)))
  end
end

-- { message, opts, expected dest ("-" = not a request), expected from }
local cases = {
  -- plain requests
  { "wtb port to uc", {}, "UC", nil },
  { "WTB portal Org", {}, "OG", nil },
  { "LF mage port to Thunder Bluff", {}, "TB", nil },
  { "anyone have a port to undercity?", {}, "UC", nil },
  { "wtb port", {}, nil, nil },
  { "lf portal", {}, nil, nil },
  { "need tp orgrimmar pls", {}, "OG", nil },
  { "LF mage to UC", {}, "UC", nil },
  { "wtb protal uc", {}, "UC", nil },
  -- routes: where the rider is
  { "wtb port from uc to org", {}, "OG", "UC" },
  { "wtb port uc to org", {}, "OG", "UC" },
  { "WTB port UC > Org", {}, "OG", "UC" },
  { "wtb port uc->org", {}, "OG", "UC" },
  { "wtb port TB - UC", {}, "UC", "TB" },
  { "in TB need port to UC", {}, "UC", "TB" },
  { "need port to uc, im in org", {}, "UC", "OG" },
  { "wtb port to org i'm in uc", {}, "OG", "UC" },
  { "wtb port org @uc", {}, "OG", "UC" },
  { "lf port org from tb", {}, "OG", "TB" },
  -- either city
  { "wtb port uc or org", {}, nil, nil },
  -- not requests
  { "WTS portals to UC and Org, /w me", {}, "-", nil },
  { "selling ports UC org TB", {}, "-", nil },
  { "LFM SFK need tank, can port", {}, "-", nil },
  { "anyone know where the portal trainer is in org", {}, "-", nil },
  { "LF warlock summon to org", {}, "-", nil },
  { "the dark portal is open", {}, "-", nil },
  { "is UC better than org", {}, "-", nil },
  { "need mage for SM", {}, "-", nil },
  { "lf mage", {}, "-", nil },
  { "i love my portal to uc", {}, "-", nil },
  { "important report from org", {}, "-", nil },
  { "LF 60 mage water in UC, will tip", {}, "-", nil },
  { "wtb mage food and water", {}, "-", nil },
  { "lf mage in uc", {}, "-", nil },
  { "need port to uc and some water", {}, "UC", nil },
  { "lf mage to uc", {}, "UC", nil },
  { "wtb KINGS at org AH will port you for free", {}, "-", nil },
  { "LF enchanter for crusader, I'll port you to uc", {}, "-", nil },
  { "wtb arcane int, i can port u anywhere", {}, "-", nil },
  { "free ports to uc in 5 min", {}, "-", nil },
  { "who can port me to uc", {}, "UC", nil },
  { "can someone port me to org pls", {}, "OG", nil },
  { "wtb port to uc will tip", {}, "UC", nil },
  { "anyone porting to uc?", {}, "UC", nil },
  { "im in UC heading to org who ever needs a port", {}, "-", nil },
  { "in org, whoever needs a port to uc pst", {}, "-", nil },
  { "anyone need a port to org?", {}, "-", nil },
  { "if anyone needs a port to TB, in org now", {}, "-", nil },
  { "who wants a port to uc", {}, "-", nil },
  { "anyone have a port to uc? need one", {}, "UC", nil },
  { "need a port to org pls anyone?", {}, "OG", nil },
  -- whispers and bare cities
  { "org pls", { whisper = true, bareCity = true }, "OG", nil },
  { "uc?", { whisper = true, bareCity = true }, "UC", nil },
  { "can i get a port", { whisper = true }, nil, nil },
  { "org pls", {}, "-", nil },
  -- blocked words from settings
  { "wtb port to uc free", { block = { "free" } }, "-", nil },
  -- other faction cities still parse (dropped later because the portal is unknown)
  { "wtb port sw", {}, "SW", nil },
  { "wtb port to ironforge", {}, "IF", nil },
  { "wtb portal if", {}, "IF", nil },
}

for _, c in ipairs(cases) do
  local r, why = P.Request(c[1], c[2])
  if c[3] == "-" then
    check(c[1] .. " [not a request]", r and ("request->" .. tostring(r.dest)) or "nil", "nil")
  else
    check(c[1] .. " [is request]", r ~= nil, true)
    if r then
      check(c[1] .. " [dest]", r.dest, c[3])
      check(c[1] .. " [from]", r.from, c[4])
    else
      print("      reason: " .. tostring(why))
    end
  end
end

-- choices
local r = P.Request("wtb port uc or org")
check("choices count", r and r.choices and #r.choices, 2)
r = P.Request("wtb port uc/org/tb")
check("choices 3", r and r.choices and #r.choices, 3)

-- follow-up origin statements
check("origin: im in uc", P.StatedOrigin("im in uc"), "UC")
check("origin: i'm at tb atm", P.StatedOrigin("i'm at tb atm"), "TB")
check("origin: org pls (none)", P.StatedOrigin("org pls"), nil)

-- money offered in the message
check("offer 30s", P.Offer("wtb port uc 30s"), 3000)
check("offer 1g 50s", P.Offer("wtb port to org, 1g 50s"), 15000)
check("offer 1g50s", P.Offer("wtb port org 1g50s"), 15000)
check("offer 1.5g", P.Offer("1.5g for a port to uc"), 15000)
check("offer 50 silver", P.Offer("lf port uc paying 50 silver"), 5000)
check("no offer: level", P.Offer("LF 60 mage port to uc"), nil)
check("no offer: lf2m", P.Offer("lf2m port"), nil)
check("request carries offer", (P.Request("wtb port to uc 30s") or {}).offer, 3000)

-- extra aliases
P.SetExtraAliases({ OG = { "orggy" } })
r = P.Request("wtb port orggy")
check("extra alias", r and r.dest, "OG")

print(("%d/%d checks passed"):format(total - fails, total))
os.exit(fails == 0 and 0 or 1)
