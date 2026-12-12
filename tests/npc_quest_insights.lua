local T = ...
local mock, Eq, Check = T.mock, T.Eq, T.Check
local questID
_G.GetQuestID = function() return questID end
local originalTitle = C_QuestLog.GetTitleForQuestID
C_QuestLog.GetTitleForQuestID = function(id)
    if id == 91201 then return "The Long Ferry" end
    if id == 91202 then return "The Short Ferry" end
    if id == 91203 then return "A Weathered Map" end
    if id == 91204 then return "A River Crossing" end
    if originalTitle then return originalTitle(id) end
end

local ns = T.Boot()
local owner, now = ns.ownGUID, mock.now
local journey = ns.Journey.Begin(owner, now, 10, 1412)
ns.Fire("SD_WORLD_SETTLED")
local keeper = { name = { "Ferry Keeper" }, guid = "Creature-0-0-0-0-9120-00000001", isPlayer = false }
local namesake = { name = keeper.name, guid = "Creature-0-0-0-0-9121-00000001", isPlayer = false }
local History = ns.CreatureHistory
local function Insights(id)
    return History.NPCQuestInsights and History.NPCQuestInsights(owner, id) or { sections = {} }
end

T.Section("Only an acceptance confirmed at the quest giver creates a milestone")
questID = 91203
mock.SetUnit("questnpc", keeper)
mock.fire("QUEST_DETAIL")
mock.SetUnit("questnpc", namesake)
mock.fire("QUEST_ACCEPTED", questID)
Eq(#History.NPCMilestones(owner, 9120), 0, "an offer followed by a different NPC does not confirm the giver")
Eq(#History.NPCMilestones(owner, 9121), 0, "a namesake cannot borrow the offer")

questID = 91201
mock.SetUnit("questnpc", keeper)
mock.fire("QUEST_DETAIL")
mock.fire("QUEST_ACCEPTED", questID)
mock.fire("QUEST_ACCEPTED", questID)
local rows = History.NPCMilestones(owner, 9120)
Eq(#rows, 1, "the NPC has one confirmed acceptance")
Eq(rows[1].kind, "questAccepted", "an acceptance has its own identity")
Eq(rows[1].title, "The Long Ferry", "the recorded giver owns the matching quest")

T.Section("Quest records distinguish elapsed time and reward records")
mock.now = now + 2 * ns.DAY
mock.fire("QUEST_COMPLETE")
mock.fire("QUEST_TURNED_IN", questID, 300, 75)
Check(ns.Quests.RecordItemReward(journey, { questID = questID, link = "|cff0070dd|Hitem:91013:0|h[Amber Charm]|h|r" },
    mock.now, mock.now), "a confirmed arrival binds to the matching hand-in")
questID = 91202
mock.fire("QUEST_DETAIL")
mock.fire("QUEST_ACCEPTED", questID)
mock.now = mock.now + 200
mock.fire("QUEST_COMPLETE")
mock.fire("QUEST_TURNED_IN", questID, 180, 400)
local summary = Insights(9120)
Eq(summary.accepted, 2, "the giver gets two observed acceptances")
Eq(summary.turnedIn, 2, "the recipient gets two confirmed turn-ins")
Eq(summary.longest.title, "The Long Ferry", "the longest completed quest uses its matching acceptance")
Eq(summary.longest.elapsed, 2 * ns.DAY, "elapsed time runs from acceptance to hand-in")
Eq(summary.topCoin.title, "The Short Ferry", "the largest coin reward is a distinct quest record")
Eq(summary.topXP.title, "The Long Ferry", "the largest experience reward is scoped independently")
Eq(summary.topItem.name, "Amber Charm", "the confirmed rarest item reward belongs to this NPC, independently of copper and XP")
Check(#summary.sections == 1 and #summary.sections[1].rows > 2, "the Statistics page receives the complete quest records")
local lines = mock.UnitTooltip(keeper.guid)
Eq(#lines, 1, "the native tooltip chooses one NPC recollection")
Check(lines[1]:find("The Long Ferry", 1, true) ~= nil, "the unusually long adventure leads on hover")
local function Sample(label, words)
    if os.getenv("AD_NPC_SAMPLE") then print(label); print(words) end
end
Sample("A hand-in days later", lines[1])
questID = 91203
mock.fire("QUEST_DETAIL")
mock.fire("QUEST_ACCEPTED", questID)
mock.now = mock.now + 28 * ns.DAY
mock.fire("QUEST_COMPLETE")
mock.fire("QUEST_TURNED_IN", questID, 40, 50)
local later = mock.UnitTooltip(keeper.guid)
Sample("A hand-in weeks later", later[1])
local longest = Insights(9120)
Eq(longest.longest.elapsed, 28 * ns.DAY, "the exact delay remains available in Statistics")
Check(later[1]:find("A Weathered Map", 1, true) and later[1]:find("weeks") and not later[1]:find("%d"),
    "hover recalls the hand-in across weeks without measuring the delay in hours: " .. later[1])
Check(lines[1]:find("days") and not lines[1]:find("%d"), "a shorter gap is still a matter of days: " .. lines[1])

questID = 91204
mock.SetUnit("questnpc", namesake)
mock.fire("QUEST_DETAIL")
mock.fire("QUEST_ACCEPTED", questID)
mock.now = mock.now + ns.DAY
mock.fire("QUEST_COMPLETE")
mock.fire("QUEST_TURNED_IN", questID, 40, 50)
Check(ns.Quests.RecordItemReward(journey, { questID = questID, link = "|cff0070dd|Hitem:91014:0|h[River Ring]|h|r" },
    mock.now, mock.now), "the namesake awarded a ring")
local nextDay = mock.UnitTooltip(namesake.guid)
Sample("A reward after a day", nextDay[1])
Check(nextDay[1]:find("River Ring", 1, true), "a one-day delay cannot crowd out the confirmed reward")
