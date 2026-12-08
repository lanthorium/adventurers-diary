local T = ...
local mock, Eq, Check = T.mock, T.Eq, T.Check

local purchases, services, questID = {}, {}, nil
_G.BuyTrainerService = function(index)
    for _, after in ipairs(purchases) do after(index) end
end
_G.hooksecurefunc = function(name, after)
    if name == "BuyTrainerService" then purchases[#purchases + 1] = after end
end
_G.GetTrainerServiceInfo = function(index)
    local service = services[index]
    if service then return service.name, service.kind, nil, nil, service.rank end
end
_G.C_TooltipInfo = { GetTrainerService = function(index)
    local service = services[index]
    if service then return { id = service.id } end
end }
_G.GetQuestID = function() return questID end
local originalTitle = C_QuestLog.GetTitleForQuestID
C_QuestLog.GetTitleForQuestID = function(id)
    if id == 91041 then return "The Warden's Ledger" end
    if id == 91042 then return "The Unclaimed Crate" end
    if originalTitle then return originalTitle(id) end
end

local ns = T.Boot()
local owner, now = ns.ownGUID, mock.now
local j = ns.Journey.Begin(owner, now, 10, 1412)
ns.Fire("SD_WORLD_SETTLED")

local function NPC(id, name, spawn)
    return { name = { name }, guid = ("Creature-0-0-0-0-%d-%08x"):format(id, spawn or 1), isPlayer = false }
end

local instructor = NPC(9021, "Warden Lark")
local namesake = NPC(9022, "Warden Lark")
local trainer = NPC(9023, "Sage Cedar")

local function Milestones(id, who)
    Check(type(ns.CreatureHistory.NPCMilestones) == "function", "the Creatures page can read NPC milestones")
    local rows, complete = ns.CreatureHistory.NPCMilestones(who or owner, id)
    Check(complete, "the mock book has readable retained evidence")
    return rows
end

T.Section("Only a verified quest hand-in is owned by its recipient")
questID = 91041
mock.SetUnit("questnpc", instructor)
mock.SetUnit("target", namesake)
mock.fire("QUEST_COMPLETE")
Eq(#Milestones(9021), 0, "the reward window alone spends no quest")
mock.fire("QUEST_TURNED_IN", questID, 300, 75)
mock.fire("QUEST_TURNED_IN", questID, 300, 75)
local rows = Milestones(9021)
Eq(#rows, 1, "the exact recipient keeps one confirmed outcome despite repeated delivery")
Eq(rows[1].kind, "questTurnIn", "the record identifies the deed")
Eq(rows[1].title, "The Warden's Ledger", "the record identifies the quest")
Eq(rows[1].npcName, "Warden Lark", "the record can name an NPC-only profile")
Eq(rows[1].npcID, 9021, "the record refers to the recipient's stable NPC ID")
Eq(#Milestones(9022), 0, "a different NPC with the same name cannot borrow the hand-in")
Eq(#Milestones(9021, "Player-1-0000DDDD"), 0, "other characters cannot inherit the hand-in")

questID = 91042
mock.SetUnit("questnpc", nil)
mock.fire("QUEST_TURNED_IN", questID, 100, 0)
Eq(#Milestones(nil), 1, "a turn-in without a proven recipient creates no NPC milestone")

T.Section("Training requires a confirmed lesson from the active trainer")
mock.now = now + 30
mock.SetUnit("npc", trainer)
mock.fire("TRAINER_SHOW")
services[1] = { id = 1001, name = "Alder Bolt", rank = "Rank 2", kind = "available" }
services[2] = { id = 1002, name = "Juniper Oil", kind = "available" }
services[3] = { id = 1003, name = "Old Craft", kind = "used" }
mock.fire("LEARNED_SPELL_IN_SKILL_LINE", 1001, 1, false)
Eq(#Milestones(9023), 0, "merely opening a trainer and learning elsewhere cannot attribute a lesson")
BuyTrainerService(1)
mock.fire("LEARNED_SPELL_IN_SKILL_LINE", 1004, 1, false)
mock.fire("LEARNED_SPELL_IN_SKILL_LINE", 1001, 1, true)
Eq(#Milestones(9023), 0, "a request, a different spell, and a guild perk cannot establish the lesson")
mock.fire("LEARNED_SPELL_IN_SKILL_LINE", 1001, 1, false)
mock.fire("LEARNED_SPELL_IN_SKILL_LINE", 1001, 1, false)
mock.fire("NEW_RECIPE_LEARNED", 1001)
rows = Milestones(9023)
Eq(#rows, 1, "the exact learn confirmation counts the lesson once")
Eq(rows[1].kind, "training", "the capture supplies a training milestone")
Eq(rows[1].title, "Alder Bolt (Rank 2)", "separate ranks keep their visible identity")
Eq(rows[1].npcName, "Sage Cedar", "the confirming purchase uses the trainer token")

BuyTrainerService(3)
mock.fire("LEARNED_SPELL_IN_SKILL_LINE", 1003, 1, false)
Eq(#Milestones(9023), 1, "a stale request for a known service is not new training")

mock.now = now + 31
BuyTrainerService(2)
mock.fire("TRAINER_CLOSED")
mock.SetUnit("npc", nil)
mock.now = now + 32
mock.fire("NEW_RECIPE_LEARNED", 1002)
rows = Milestones(9023)
Eq(#rows, 2, "an already requested recipe can confirm just after the panel closes")
Eq(rows[1].title, "Juniper Oil", "the latest confirmation keeps its own name")
Eq(rows[1].t, mock.now, "the record uses the confirmation time")
local memory = mock.UnitTooltip(trainer.guid)
Eq(#memory, 1, "the trainer tooltip gives a single milestone")
Check(memory[1] and memory[1]:find("Juniper Oil", 1, true),
    "hover recalls the confirmed recipe from the exact trainer")
memory = mock.UnitTooltip(instructor.guid)
Eq(#memory, 1, "the recipient tooltip gives a single milestone")
Check(memory[1] and memory[1]:find("The Warden's Ledger", 1, true),
    "hover recalls the confirmed hand-in from the exact recipient")

services[4] = { id = 1005, name = "Lost Lesson", kind = "available" }
mock.SetUnit("npc", trainer)
mock.fire("TRAINER_SHOW")
BuyTrainerService(4)
mock.SetUnit("npc", namesake)
mock.fire("TRAINER_SHOW")
mock.fire("LEARNED_SPELL_IN_SKILL_LINE", 1005, 1, false)
Eq(#Milestones(9023), 2, "changing to another NPC invalidates the first trainer's proposal")
Eq(#Milestones(9022), 0, "another NPC cannot inherit a pending lesson")

T.Section("Retained milestones still read after their live rows are absent")
Check(j.npcTraining and #j.npcTraining == 2, "the confirmed trainer results use the diary's owner-scoped route")
local savedRef = ns.History.Ref(j.npcTraining[2], "npcTraining")
local questRef = ns.History.Ref(j.questEpisodes[1], "questEpisodes")
j.npcTraining = nil
j.questEpisodes = nil
ns.Journey.Touch()
Eq(#Milestones(nil), 3, "the directory can find retained-only NPC records and exclude the unknown recipient")
Eq(Milestones(9023)[1].title, "Juniper Oil", "retained training keeps its own title")
Check(ns.History.EraseRevision(owner, savedRef), "training has an erasable source reference")
Eq(#Milestones(9023), 1, "an erased training result does not return through retained history")
Check(ns.History.EraseRevision(owner, questRef), "the hand-in has an erasable source reference")
Eq(#Milestones(9021), 0, "an erased hand-in does not return through retained history")
