-- luajit tests/character_test.lua  (from the addon folder)
dofile("tests/stubs.lua")

UnitGUID = function() return "Player-6934-0434E445" end
UnitFullName = function() return "Wanko", "Doomhowl" end
UnitClass = function() return "Rogue", "ROGUE", 4 end
UnitRace = function() return "Undead", "Scourge" end
UnitFactionGroup = function() return "Horde" end
UnitLevel = function() return 58 end
GetRealZoneText = function() return "Eastern Plaguelands" end
GetMoney = function() return 1234567 end
GetInventoryItemLink = function(_, slot)
  if slot == 1 then return "|cff0070dd|Hitem:19984::::::::58|h[Ebon Mask]|h|r" end
  if slot == 5 then error("slot read failed") end   -- one broken slot must not lose the rest
end
local log = {
  { title = "Eastern Plaguelands", isHeader = true },
  { title = "Demon Dogs", questID = 5542, level = 56 },
  { title = "Blood Tinged Skies", questID = 5543, level = 57 },
}
C_QuestLog = {
  GetNumQuestLogEntries = function() return #log end,
  GetInfo = function(i) return log[i] end,
  IsComplete = function(id) return id == 5543 end,
  GetAllCompletedQuestIDs = function() return { 300, 12, 5000 } end,
}
OneForAll_API = {
  version = 1,
  GetBisSpecs = function(class) return class == "ROGUE" and { "Combat", "Assassination" } or nil end,
  GetBisList = function(_, spec) return spec == "Combat" and { head = { 22718, 19984 } } or {} end,
}

local ns = Load()
assert(loadfile("Character.lua"))("LetsGetRich", ns)
Fire("ADDON_LOADED", "LetsGetRich")
Fire("PLAYER_LOGOUT")

local c = LetsGetRichDB.chars and LetsGetRichDB.chars["Player-6934-0434E445"]
check("character saved", c ~= nil)
check("name and realm", c and c.name == "Wanko" and c.realm == "Doomhowl")
check("class, level, zone", c and c.class == "ROGUE" and c.level == 58 and c.zone == "Eastern Plaguelands")
check("gear: the slot that worked", c and c.gear[1] and c.gear[1]:find("item:19984"))
check("gear: the broken slot skipped", c and c.gear[5] == nil)
check("quest log without headers", c and #c.quests == 2 and c.quests[1].id == 5542)
check("finished quest marked", c and c.quests[2].done == true and c.quests[1].done == nil)
check("completed ids sorted", c and c.completed == "12,300,5000")
check("bis from OneForAll", LetsGetRichDB.bis and LetsGetRichDB.bis.ROGUE and LetsGetRichDB.bis.ROGUE.Combat.head[1] == 22718)

-- a real exit: by PLAYER_LOGOUT the gear and quest history read empty; what was saved before stays
local realGear, realLog, realDone = GetInventoryItemLink, C_QuestLog.GetNumQuestLogEntries, C_QuestLog.GetAllCompletedQuestIDs
GetInventoryItemLink = function() return nil end
C_QuestLog.GetNumQuestLogEntries = function() return 0 end
C_QuestLog.GetAllCompletedQuestIDs = function() return {} end
Fire("PLAYER_LOGOUT")
c = LetsGetRichDB.chars["Player-6934-0434E445"]
check("exit keeps the gear", c.gear[1] and c.gear[1]:find("item:19984"))
check("exit keeps finished quests", c.completed == "12,300,5000")
check("exit keeps the quest log", #c.quests == 2)
GetInventoryItemLink, C_QuestLog.GetNumQuestLogEntries, C_QuestLog.GetAllCompletedQuestIDs = realGear, realLog, realDone
-- while playing, an empty log is real (all quests turned in)
C_QuestLog.GetNumQuestLogEntries = function() return 0 end
Fire("QUEST_TURNED_IN")
check("empty log while playing is saved", #LetsGetRichDB.chars["Player-6934-0434E445"].quests == 0)
C_QuestLog.GetNumQuestLogEntries = realLog

-- without OneForAll: the character is still saved, and the BiS lists from before are kept
OneForAll_API = nil
Fire("PLAYER_LOGOUT")
check("saved without OneForAll", LetsGetRichDB.chars["Player-6934-0434E445"].level == 58)
check("old bis kept", LetsGetRichDB.bis.ROGUE.Combat ~= nil)

-- an older client without C_QuestLog
C_QuestLog = nil
GetNumQuestLogEntries = function() return 1 end
GetQuestLogTitle = function() return "Old Quest", 30, nil, false, nil, 1, nil, 777 end
GetQuestsCompleted = function() return { [5] = true, [3] = true } end
Fire("QUEST_ACCEPTED")   -- while playing
c = LetsGetRichDB.chars["Player-6934-0434E445"]
check("old quest log API", #c.quests == 1 and c.quests[1].id == 777 and c.quests[1].done == true)
check("old completed API", c.completed == "3,5")

finish("character")
