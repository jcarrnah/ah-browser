-- luajit tests/items_test.lua   (run from the addon folder)
dofile("tests/stubs.lua")
local known = { [10] = true, [11] = true, [14] = true }
local asked = {}
GetItemInfo = function(id)
  asked[id] = (asked[id] or 0) + 1
  if known[id] then
    return "Item|" .. id, "link", 2, 30, 25, "Armor", "Cloth", 1, "INVTYPE_CHEST", 1234, 500, 4, 1
  end
end
CraftersJournalDB = { scans = { ["gm14-Horde"] = { time = 1, items = { [10] = {}, [11] = {}, [12] = {}, [13] = {} } } } }
CraftersJournalPrices = { v = 1, houses = { ["gm14-Horde"] = { time = 2, items = ";10:5:1:1:0:5;14:7:2:1:0:7;99:1:1:1:0:1" } } }
LetsGetRichKnown = "13,99"
local ns = Load()
Fire("ADDON_LOADED", "LetsGetRich")
LetsGetRichDB.items = { ["11"] = "already" }
Fire("PLAYER_ENTERING_WORLD")
local items = LetsGetRichDB.items
check("looked up", items["10"] == "Item/10|2|30|25|Armor|Cloth|INVTYPE_CHEST|1234|500|1|4|1")
check("known items not asked again", asked[11] == nil and items["11"] == "already")
check("unknown retried, then given up", asked[12] == 3 and items["12"] == nil)
check("items only in the community scan", items["14"] ~= nil and asked[99] == nil and asked[10] == 1)
check("done", ns.Items.done)
check("the site's items not asked", asked[13] == nil and LetsGetRichKnown == nil)
check("given-up items remembered", LetsGetRichDB.itemsFailed["12"] == true)
check("and not queued next session", #ns.Items.Missing(LetsGetRichDB.items, { ["13"] = true, ["99"] = true }) == 0)
finish("items_test")
