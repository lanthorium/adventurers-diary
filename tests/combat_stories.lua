local T = ...
local ns = T.Boot()
local mock, F, Check, Eq, Section = T.mock, T.F, T.Check, T.Eq, T.Section
local Stories, Journey = ns.CombatStories, ns.Journey
local quest = 91005
local function Log(have)
    mock.quests = { { questID = quest, title = "A Basket for the Inn", objectives = {
        { type = "monster", text = "Gnolls: " .. have .. "/2", numFulfilled = have, numRequired = 2, finished = have == 2 },
    } } }
end

local function Begin()
    mock.now = mock.now + 100
    mock.inCombat, mock.dead, mock.ghost = false, false, false
    mock.SetUnit("player", F.SELF)
    ns.Fire("SD_DIARY_CHANGED")
    local route = Journey.Begin(ns.ownGUID, mock.now, 12, mock.mapID)
    Log(1)
    ns.Fire("SD_WORLD_SETTLED")
    mock.fire("QUEST_ACCEPTED", 1, quest)
    mock.RunTimers()
    return route, mock.now
end

local function Start()
    mock.inCombat = true
    mock.fire("PLAYER_REGEN_DISABLED")
end

local function End()
    mock.inCombat = false
    mock.fire("PLAYER_REGEN_ENABLED")
end

local function Die()
    mock.dead = true
    mock.fire("PLAYER_DEAD")
    End()
end

local function Read(route, from)
    local entry = ns.JourneyRecap.Gather(route, from, mock.now + 1, ns.JourneyRecap.Context(ns.ownGUID), nil, true)
    local stories = {}
    Stories.Episodes(entry, route, function(story) stories[#stories + 1] = story end)
    return stories, entry
end

Section("quest completion and death in one identified fight")
local route, from = Begin()
Start()
mock.now = mock.now + 4
Log(2)
mock.fire("QUEST_LOG_UPDATE")
mock.RunTimers()
mock.now = mock.now + 1
Die()
mock.now = mock.now + 3
mock.fire("QUEST_TURNED_IN", quest, 0, 0)
local stories, entry = Read(route, from)
Eq(#stories, 1, "quest completion and death have one account")
Check(stories[1].text:find("I finished the objectives", 1, true), "the quest transition is the payoff")
Check(stories[1].text:find("I died", 1, true), "the death is a separate consequence")
local encounter = Stories.List(route)[1]
Eq(entry.deathDetails[1].encounterID, encounter.diaryRecordID, "death and quest share the captured identity")
Eq(stories[1].questProgress.id, quest, "a later story can refer to the exact quest already named")
for _, record in ipairs(stories[1].records) do
    Check(record.state ~= "turnedIn", "the fight does not claim a hand-in it did not describe")
end
Eq(#stories[1].sources, 0, "a later quest outcome does not disappear into fight sources")

Section("a sentence cannot move the death past an independent action")
local fightStory = stories[1]
fightStory.order = 1
local intervening = { at = from + 4.5, order = 2, text = "Numa Pompilius handed me a potion." }
local paragraphs = ns.UI.JourneyText.Narrative.Compose({ fightStory, intervening })
Eq(#paragraphs, 3, "an independent action separates the quest progress and death")
Eq(paragraphs[2].text, intervening.text, "the independent action keeps its place")
Eq(paragraphs[3].text, "I died in the fight.", "the death follows it in a separate beat")

local actions = fightStory.events
table.insert(actions, 1, { at = from + 2, encounter = actions[1].encounter, fightContext = true,
    text = "Numa Pompilius shielded me." })
paragraphs = ns.UI.JourneyText.Narrative.Compose({ fightStory })
Eq(paragraphs[1].text,
    "Numa Pompilius shielded me. I finished the objectives for “A Basket for the Inn” during the fight. I died in the fight.",
    "once the fight has been introduced, the following actions stay in that fight")

Section("routine combat summaries preserve attribution and explicit choices")
local function Routine(at, line, manual)
    local encounter = { id = at, mapID = 1437, subZone = "Saltspray Glen", started = at, ended = at + 1 }
    return { text = line, at = at, order = at, id = "example:" .. at, priority = 55, manuallyChosen = manual,
        events = { { text = line, at = at, encounter = encounter, routineKill = true } } }
end
local a = Routine(from + 1, "Numa Pompilius brought down a Dark Iron Tunneler.")
local b = Routine(from + 2, "Norwood Sparks brought down a Dark Iron Dwarf.")
local kept = Routine(from + 3, "Numa Pompilius brought down a Dark Iron Saboteur.", true)
local condensed, details = ns.UI.JourneyText.Narrative.Compose({ a, b, kept }, ns.ownGUID)
Eq(#condensed, 1, "the chosen deed represents the fighting at this place")
Eq(condensed[1].text, kept.text, "a kept story still appears with its original wording")
Eq(table.concat(details, " "), a.text .. " " .. b.text, "the compacted lines remain available verbatim")

condensed, details = ns.UI.JourneyText.Narrative.Compose({ a, b }, ns.ownGUID)
Eq(condensed[1].text, a.text, "a quiet passage keeps a specific credited act")
Eq(#condensed, 1, "a second routine kill at the same place stays in Details")
Eq(details[1], b.text, "the other actor and creature remain readable")
b.events[1].encounter.mapID = 1412
condensed = ns.UI.JourneyText.Narrative.Compose({ a, b }, ns.ownGUID)
Eq(#condensed, 2, "fighting on another map has its own subject")
b.events[1].encounter.mapID = 1437

local noted = Routine(from + 4, "Numa Pompilius brought down a Dark Iron Dwarf.")
local anchor = { ref = noted.id, at = noted.at, mapID = 1437 }
Check(ns.JournalMemories.SetEncounterNote(ns.ownGUID, anchor, "I remember this fight."), "attach an encounter note")
condensed = ns.UI.JourneyText.Narrative.Compose({ a, b, noted }, ns.ownGUID)
Eq(#condensed, 1, "the noted fight carries the paragraph")
Eq(condensed[1].group[1], noted, "the noted fight keeps a separate paragraph and destination")
ns.JournalMemories.SetEncounterNote(ns.ownGUID, anchor, "")

Section("a fatal encounter keeps the earlier opponent and the observed complication")
ns.BadPulls.Record(route, { t = encounter.ended, started = encounter.started, encounter = encounter.diaryRecordID,
    foes = 2, added = 1, name = "Field Gnoll", opponent = "Field Wolf", actor = "totem", outcome = "died" }, ns.Where())
stories, entry = Read(route, from)
Eq(stories[1].text, "I finished the objectives for “A Basket for the Inn” during the fight. I died in the fight.",
    "the story leads with what the adventurer achieved and lost")
Check(table.concat(stories[1].sources, " "):find("a Field Gnoll went for my totem", 1, true),
    "the same fight keeps its original opponent and complication in Details")
local text = ns.UI.JourneyText
local plan = text.PlanOuting(entry, route)
local reading = text.OutingStory(entry, mock.now, {}, plan)
Check(reading.lines[1]:find("I died in the fight. I turned it in.", 1, true),
    "the later observed hand-in closes the quest after the fight")
Check(reading.lines[1]:find("I took on “A Basket for the Inn”. I finished the quest’s objectives", 1, true),
    "the observed quest acceptance sets up the fight")
Eq(#reading.lineGroups[1], 2, "the encounter and hand-in retain separate story controls after composition")
entry.finales = { { t = from + 1, title = "A Separate Errand", questID = 91006 } }
local separate = text.OutingStory(entry, mock.now, {}, text.PlanOuting(entry, route))
Eq(#separate.lineGroups[2], 1, "an earlier acceptance cannot be moved past a different recorded outcome")

Section("the road return does not interrupt a fight with a quest payoff")
Journey.Append(route, "travels", { t = encounter.ended, encounter = encounter.diaryRecordID, died = true,
    returned = mock.now, subZone = "Hawthorn Ridge" }, ns.Where())
stories, entry = Read(route, from)
reading = text.OutingStory(entry, mock.now, {}, text.PlanOuting(entry, route))
Check(table.concat(reading.lines, " "):find("I died in the fight. I turned it in.", 1, true),
    "the quest's outcome still follows the fight")
Check(not table.concat(reading.lines, " "):find("back to", 1, true), "the return does not interrupt the main story")
Check(table.concat(reading.details, " "):find("I went back to the area later.", 1, true),
    "the related road observation remains in Details")

Section("an existing party is part of the fight and the quest scene")
local function FightAndTurnIn(companionKills, otherWitness, heal)
    T.BlankDiary()
    mock.ClearUnits()
    local companion, guest = F.FRIEND, F.PUG
    mock.SetUnit("party1", companion)
    ns.Characters.ObserveUnit("party1")
    ns.Diary.Add(companion.guid, { quiet = true })
    ns._test.SettleGroup()
    mock.groupSize = 2
    local route, from = Begin()
    local foe = { guid = "Creature-0-1-1-1-70025-000100", name = { "Field Gnoll" }, isPlayer = false, hostile = true }
    mock.SetUnit("target", foe)
    mock.SetUnit("targettarget", companionKills and F.SELF or companion)
    Start()
    mock.now = from + 4
    mock.fire("PLAYER_TARGET_CHANGED")
    mock.fire("PARTY_KILL", companionKills and companion.guid or ns.ownGUID, foe.guid)
    Log(2)
    mock.fire("QUEST_LOG_UPDATE")
    mock.RunTimers()
    mock.now = from + 6
    End()
    mock.RunTimers()
    if otherWitness then
        mock.SetUnit("party2", guest)
        ns.Characters.ObserveUnit("party2")
        ns.Diary.Add(guest.guid, { quiet = true })
        mock.groupSize = 3
        mock.fire("GROUP_ROSTER_UPDATE")
    end
    if heal then
        local fights = Stories.List(route)
        Stories.AddAid(fights[#fights], { { at = from + 3, action = "heal", recipient = guest.guid, substantial = true } })
    end
    mock.now = from + 10
    mock.fire("QUEST_TURNED_IN", quest, 0, 0)
    local turnIn = mock.now
    mock.now = turnIn + 4
    route.sittings = ns.Sittings.Lines({ { from = from, to = mock.now } })
    ns.UI.ShowJournal(nil, "journey")
    Check(ns.UI.YourDiary.OpenOutingAt(turnIn), "the outing with the hand-in opens in the diary")
    local main, expand
    for _, row in ipairs(ns.UI.JourneyPage().items) do
        if row.readBlock and row.readBlock:match("^story") and row.text:find("A Basket for the Inn", 1, true) then
            main = row.text
        end
        if row.chapterKey == "outing-details" then expand = row.action end
    end
    Check(expand, "the witnessed hand-in offers Details")
    expand()
    local details = {}
    for _, row in ipairs(ns.UI.JourneyPage().items) do
        if row.expandedDetail then details[#details + 1] = row.text end
    end
    return main, table.concat(details, " ")
end

local partyReading = FightAndTurnIn(false, false)
Eq(partyReading, "I brought down a Field Gnoll with Numa Pompilius in the party. "
    .. "I finished the objectives for “A Basket for the Inn” during the fight. I turned it in.",
    "the named party member stays part of the fight without being reintroduced at the hand-in")
partyReading = FightAndTurnIn(true, true)
Eq(partyReading, "Numa Pompilius brought down a Field Gnoll. "
    .. "I finished the objectives for “A Basket for the Inn” during the fight. I turned it in.",
    "the party member's kill is credited and the adventurer hands in the quest")
local partyDetails
partyReading, partyDetails = FightAndTurnIn(false, true, true)
local witnesses = partyDetails:match("([^%.]+) were nearby for the hand%-in of “A Basket for the Inn”%.")
Check(witnesses and witnesses:find("Numa Pompilius", 1, true) and witnesses:find("Norwood Sparks", 1, true)
    and not partyReading:find("Field Gnoll", 1, true),
    "the omitted kill leaves both hand-in companions available in Details: " .. partyDetails)
mock.ClearUnits()
mock.groupSize = 0

Section("a queued quest change cannot be moved across a combat boundary")
T.BlankDiary()
route, from = Begin()
Start()
mock.now = mock.now + 4
Log(2)
mock.fire("QUEST_LOG_UPDATE")
End()
Start() -- a distinct encounter, even in the same epoch second
mock.RunTimers()
End()
stories, entry = Read(route, from)
Eq(#stories, 0, "debounced update cannot establish when the objective completed")
Eq(entry.questEpisodes[#entry.questEpisodes].state, "objectivesMet", "the independent quest fact is kept")

Section("a verified lingering effect after the same creature died")
T.BlankDiary()
route, from = Begin()
Start()
local victim = "Creature-0-1-1-1-70025-000101"
mock.now = mock.now + 3
mock.fire("PARTY_KILL", ns.ownGUID, victim)
End()
mock.now = mock.now + 2
local announced
local function CaptureDeath(_, death) announced = death end
ns.On("SD_YOU_DIED", CaptureDeath)
Die()
ns.Off("SD_YOU_DIED", CaptureDeath)
local killer = { source = "recap", sourceGUID = victim, name = "Field Ghoul", npcID = 70025,
    periodic = true, spell = "Lingering Rot", fatalAt = mock.now }
ns.Deaths.Confirm(announced.record, killer)
ns.Fire("SD_DEATH_RECAP", announced, killer)
stories = Read(route, from)
Eq(#stories, 1)
Eq(stories[1].text, "I died after a Field Ghoul fell.")
Eq(stories[1].sources[1], "A Field Ghoul killed me with Lingering Rot.", "the death spell stays in Details")
route.sittings = ns.Sittings.Lines({ { from = from, to = mock.now + 1 } })
mock.now = mock.now + 2
Journey.Touch()
local copiedDeath = dofile("tests/fixtures/WetlandsCopy.lua").Copy(ns, announced.record.t, true)
local _, fatalSpells = copiedDeath:gsub("Lingering Rot", "")
Eq(fatalSpells, 1, "the fight and its death share the fatal spell in expanded Copy: " .. copiedDeath)

Section("the same named player was observed before a return and bandage")
T.BlankDiary()
route, from = Begin()
mock.SetUnit("target", F.FRIEND)
ns.Characters.ObserveUnit("target")
local position = UnitPosition
local x = 0
_G.UnitPosition = function(unit)
    if unit == "player" then return 0, x, 0, 1 end
    if unit == "target" then return 0, 0, 0, 1 end
end
local function Road(at, xx)
    mock.now, x = at, xx
    ns.Fire("SD_ROAD_SAMPLE", route, { t = at, wx = x, wy = 0, inst = 1, mapID = mock.mapID })
end
Road(from, 0)
Road(from + 5, 42)
Road(from + 10, 0)
local bandage = { patient = F.FRIEND.guid, kind = "apply", t = mock.now, itemID = 1251 }
Stories.Bandage(bandage)
ns.Workmanship.Add(route, bandage, ns.Where())
stories = Read(route, from)
Eq(#stories, 1, "the observed return makes an out-of-combat bandage memorable")
local friendName = ns.Characters.FullName(F.FRIEND.guid)
local bandageWords = stories[1].text
Eq(bandageWords, "I went back and put a bandage on " .. friendName .. ".",
    "the verified return and bandage read as one deed")
Road(from + 15, 42)
Road(from + 20, 0)
Start()
mock.now = mock.now + 1
Stories.Aid(Stories.Current(), { { action = "heal", recipient = F.FRIEND.guid, at = mock.now } })
mock.now = mock.now + 1
End()
stories = Read(route, from + 15)
local healWords = stories[1] and stories[1].text
Eq(healWords, "I went back and healed " .. friendName .. ".", "the observed return and heal read as one deed")
_G.UnitPosition = position

Section("the dated reader puts a harvest and two witnessed hand-ins in order")
local function OutingCase(mode, laterDeed)
    T.BlankDiary()
    ns.db.journey = {}
    mock.ClearUnits()
    mock.SetUnit("player", F.SELF)
    mock.inCombat, mock.dead, mock.ghost, mock.groupSize = false, false, false, 0
    local start = mock.now + 100
    mock.now = start
    ns.Fire("SD_DIARY_CHANGED")
    local route = Journey.Begin(ns.ownGUID, start, 12, mock.mapID)
    local place = ns.Where()
    local witness, traveler = F.FRIEND, F.PUG
    mock.SetUnit("target", witness)
    mock.SetUnit("focus", traveler)
    ns.Characters.ObserveUnit("target")
    ns.Characters.ObserveUnit("focus")
    local join = ns.Interactions.Add(traveler.guid, "group_join", { time = start + 3, where = place })
    local first = Journey.Append(route, "combatEncounters", { t = start + 5, started = start + 5,
        ended = start + 12, result = "left" }, place)
    local later
    if mode == "later" then
        later = Journey.Append(route, "combatEncounters", { t = start + 14, started = start + 14,
            ended = start + 18, result = "left" }, place)
    end
    local harvest = mode == "later" and start + 17 or start + 9
    local source = later or first
    local encounter = { started = source.started, t = source.ended, mapID = place.mapID, duringCombat = true, retreat = true }
    if mode == "old" then encounter.t = nil end
    local herb = Journey.Append(route, "gathering", { t = harvest - 1, gatheredAt = harvest, skill = "herbalism",
        outcome = "gathered", subject = "Riverleaf", encounter = encounter,
        harvestFight = mode ~= "old" and source.diaryRecordID or nil }, place)
    Journey.Append(route, "questEpisodes", { t = start + 7, questID = 99001, cycle = 1,
        state = "objectivesMet", title = "The Broken Ferry", encounter = first.diaryRecordID }, place)
    Journey.Append(route, "questEpisodes", { t = start + 22, questID = 99001, cycle = 1,
        state = "turnedIn", title = "The Broken Ferry" }, place)
    Journey.Append(route, "questEpisodes", { t = start + 27, questID = 99002, cycle = 2,
        state = "turnedIn", title = "Across the Reed Beds" }, place)
    ns.Sessions.New({ source = "group", startedAt = start + 18, endedAt = start + 29, participants = {
        [witness.guid] = { since = start + 18, last = start + 29, seconds = 11 },
    }, questTurnIns = {
        { t = start + 22, questID = 99001, participants = { [witness.guid] = "nearby" } },
        { t = start + 27, questID = 99002, participants = { [witness.guid] = "nearby" } },
    } })
    if laterDeed then
        ns.Interactions.Add(traveler.guid, ns.Witnesses.AID, { time = start + 12, where = place,
            context = { encounter = first.diaryRecordID, started = first.started, ended = first.ended,
                evidence = 1, method = "meter", meterSession = 1, action = "heal", healed = 75, substantial = true } })
    end
    route.sittings = ns.Sittings.Lines({ { from = start, to = start + 30 } })
    mock.now = start + 32
    ns.UI.ShowJournal(nil, "journey")
    Check(ns.UI.YourDiary.OpenOutingAt(start + 22), "the mixed outing opens")
    local function ReadMain()
        local lines, details, expand = {}, {}, nil
        local page = ns.UI.JourneyPage()
        for _, row in ipairs(page.items) do
            if row.readBlock and row.readBlock:match("^story") then lines[#lines + 1] = row.text end
            if row.readKey and row.readKey:match("^detail:") then details[#details + 1] = row.text end
            if row.chapterKey == "outing-details" and page.outingDetails ~= row.detailScope then expand = row.action end
        end
        return table.concat(lines, " "), table.concat(details, " "), expand
    end
    local main, _, expand = ReadMain()
    Check(expand, "the reader exposes the other evidence")
    expand()
    local _, details = ReadMain()
    return main, details, route, start, join, herb
end

local main, details, route, start, join, herb = OutingCase("same")
local gatheringAt = main:find("I picked Riverleaf.", 1, true)
local goalsAt = main:find("During a fight, I finished the objectives for “The Broken Ferry”.", 1, true)
local handInAt = main:find("I turned it in.", 1, true)
Check(goalsAt and gatheringAt and handInAt and goalsAt < gatheringAt and gatheringAt < handInAt,
    "an exactly linked harvest sits inside the fight before the hand-in: " .. main)
Check(main:find("I turned in “Across the Reed Beds”.", 1, true)
    and not main:find("nearby", 1, true), "the second hand-in reads directly")
Check(details:find("Numa Pompilius was nearby for the hand-in of “The Broken Ferry”.", 1, true)
    and details:find("Numa Pompilius was nearby for the hand-in of “Across the Reed Beds”.", 1, true),
    "repeated proximity stays tied to each hand-in in Details")
Check(not main:find("moved away", 1, true) and not main:find("Norwood Sparks", 1, true),
    "routine movement and a standalone join leave the main story")
Check(details:find("moved away", 1, true) and details:find("grouped with Norwood Sparks", 1, true),
    "the same observations stay available in Details")
local scope = ns.JourneyRecap.Gather(route, start, mock.now + 1, ns.JourneyRecap.Context(ns.ownGUID), nil, true)
scope.partyJoins = { { guid = F.PUG.guid, t = join.time, row = join } }
local choices = { selected = { setup = "party-join:" .. join.time .. ":" .. F.PUG.guid,
    movement = "gathering-context:" .. herb.diaryRecordID } }
local chosen = text.OutingStory(scope, mock.now, {}, text.PlanOuting(scope, route, nil, choices))
local manual = table.concat(chosen.lines, " ")
Check(manual:find("grouped with Norwood Sparks", 1, true) and manual:find("moved away", 1, true),
    "both details can be put in the story with the existing controls")

main = OutingCase("later")
Check(main:find("I picked Riverleaf during another fight.", 1, true),
    "a harvest in a distinct later encounter introduces that fight")
main = OutingCase("old")
Check(main:find("I picked Riverleaf.", 1, true) and not main:find("another fight", 1, true),
    "an older harvest with uncertain timing gets its result without an encounter claim")
main, details = OutingCase("same", true)
Check(main:find("Norwood healed me", 1, true) and not main:find("grouped with Norwood Sparks", 1, true),
    "the companion enters the story through the observed heal")
Check(details:find("grouped with Norwood Sparks", 1, true), "the independent party join remains readable")

Section("a quest's exact objective and hand-in link across outings")
T.BlankDiary()
ns.db.journey = {}
local day = ns.DayStart(mock.now)
local laterDay = day + T.DAY
local start = day + 25
local where = ns.Where()
local route = Journey.Begin(ns.ownGUID, start, 12, where.mapID)
local fight = Journey.Append(route, "combatEncounters", { t = start, started = start, ended = start + 25,
    result = "left" }, where)
local objective = Journey.Append(route, "questEpisodes", { t = start + 17, questID = 99500, cycle = 7,
    title = "The Canal Gate", state = "objectivesMet", encounter = fight.diaryRecordID }, where)
Journey.Append(route, "questEpisodes", { t = start + 100, questID = 99500, cycle = 8,
    title = "The Canal Gate", state = "objectivesMet" }, where)
local delivery = Journey.Append(route, "questEpisodes", { t = laterDay + 90, questID = 99500, cycle = 7,
    title = "The Canal Gate", state = "turnedIn" }, where)
route.sittings = ns.Sittings.Lines({ { from = start, to = start + 120 }, { from = laterDay + 60, to = laterDay + 130 } })
mock.now = laterDay + 200
ns.Fire("SD_DIARY_CHANGED")
local function Link(first, label, target)
    Check(ns.UI.YourDiary.OpenOutingAt(first), "the source outing opens")
    local action
    for _, row in ipairs(ns.UI.JourneyPage().items) do
        if row.outingLink and row.text == label then action = row.action end
    end
    Check(action and action(), "the link opens the related outing")
    local page = ns.UI.JourneyPage()
    local entry = page.recap.entries[page.open]
    local outing = entry and entry.outings[page.piece]
    Check(outing and outing.from <= target and target < outing.to, "navigation opens the recorded quest's outing")
end
Link(objective.t, "Read how the quest ended", delivery.t)
Link(delivery.t, "Read where you finished the objectives", objective.t)

Section("an encounter's events stay in the passage where they happened")
local _, _, route, from = OutingCase("same")
local function ReadScope(a, b)
    return ns.JourneyRecap.Gather(route, a, b, ns.JourneyRecap.Context(ns.ownGUID), nil, true)
end
local early, late = ReadScope(from, from + 10), ReadScope(from + 10, from + 31)
local scope = ReadScope(from, from + 31)
local plan = text.PlanOuting(scope, route, { early, late })
local earlierWords = table.concat(text.OutingStory(early, mock.now, {}, plan).lines, " ")
local laterWords = table.concat(text.OutingStory(late, mock.now, {}, plan).lines, " ")
Check(earlierWords:find("I picked Riverleaf.", 1, true) and earlierWords:find("I finished the objectives", 1, true),
    "the two actions share their earlier passage even though the fight ends in the next passage")
Check(not laterWords:find("I finished the objectives", 1, true) and laterWords:find("turned in", 1, true),
    "the later passage owns the hand-in")

route.combatEncounters = {}
plan = text.PlanOuting(scope, route)
local words = table.concat(text.OutingStory(scope, mock.now, {}, plan).lines, " ")
Check(words:find("I finished the work for “The Broken Ferry”", 1, true)
    and not words:find("during a fight", 1, true),
    "a pruned fight leaves the recorded quest progress at its own time")

Section("a growing pull explains a real retreat and keeps its mechanics in Details")
do
    T.BlankDiary()
    ns.db.journey = {}
    mock.ClearUnits()
    mock.SetUnit("player", F.SELF)
    mock.SetUnit("target", F.FRIEND)
    ns.Characters.ObserveUnit("target")
    ns.Fire("SD_DIARY_CHANGED")
    local start = mock.now + 100
    mock.now = start + 50
    local where = ns.Where()
    local route = Journey.Begin(ns.ownGUID, start, 12, where.mapID)
    local fight = Journey.Append(route, "combatEncounters", {
        t = start + 4, started = start + 4, ended = start + 31, result = "left",
    }, where)
    local retreat = Journey.Append(route, "travels", { t = start + 31, encounter = fight.diaryRecordID,
        fightOnly = true, retreated = true, fought = true }, where)
    local plain = { from = start, to = mock.now + 1, travels = { retreat },
        travelCloseCall = { t = start + 31, name = "Field Gnoll", pct = 8, description = "I’d run out of bandages." } }
    local authored = {}
    Stories.Episodes(plain, route, function(story) authored[#authored + 1] = story end)
    Eq(authored[1].text, "I’d run out of bandages. I backed away from the fight.",
        "the linked note leads an observed retreat even without a pull record")
    Check(table.concat(authored[1].sources, " "):find("8%%"), "the travel-linked health is still available")
    ns.BadPulls.Record(route, { t = start + 31, started = fight.started, encounter = fight.diaryRecordID,
        foes = 4, added = 3, waves = 2, outcome = "observed",
        fear = { name = "Field Gnoll", kind = "fled", added = 3 },
    }, where)
    local stories = Read(route, start)
    Eq(stories[1].text, "I backed away from a fight that kept growing.",
        "the observed retreat leads, with growth as context")
    Check(table.concat(stories[1].sources, " "):find("three more creatures joined", 1, true),
        "the count and fear evidence still belong to the fight")

    local spellAPI = C_Spell
    _G.C_Spell = { GetSpellName = function(id) if id == 17 then return "Word of Protection" end end }
    Stories.AddAid(fight, { { at = start + 22, action = "absorb", recipient = F.FRIEND.guid,
        substantial = true, spellID = 17 } })
    route.sittings = ns.Sittings.Lines({ { from = start, to = mock.now } })
    ns.UI.ShowJournal(nil, "journey")
    Check(ns.UI.YourDiary.OpenOutingAt(start + 31), "the dated combat story opens")
    local expand
    local page = ns.UI.JourneyPage()
    for _, row in ipairs(page.items) do
        if row.chapterKey == "outing-details" and page.outingDetails ~= row.detailScope then expand = row.action end
        if row.readBlock and row.readBlock:match("^story") then
            Check(not row.text:find("Word of Protection", 1, true), "the main prose describes the help before naming the spell")
        end
    end
    Check(expand, "the diary offers Details")
    expand()
    local details = {}
    for _, row in ipairs(ns.UI.JourneyPage().items) do
        if row.readKey and row.readKey:match("^detail:") then details[#details + 1] = row.text end
    end
    details = table.concat(details, " ")
    Check(details:find("I used Word of Protection on Numa Pompilius.", 1, true), "expanded Details names the verified spell")
    Check(details:find("three more creatures joined", 1, true), "expanded Details keeps the waves")
    _G.C_Spell = spellAPI

    local standalone = { from = start + 35, to = mock.now, travelPriority = 70, travels = {
        { t = start + 40, retreated = true, fightOnly = true, foes = { count = 3 } },
    } }
    local road = text.PlanOuting(standalone, route).episodes[standalone]
    Eq(road.text, "I backed away from the fight.", "the unlinked retreat still leads in first person")
    Eq(road.sources[1], "I passed near three hostile creatures on the way.", "routine proximity belongs in Details")
end

Section("raw combat observations stay in their encounters in Details and Copy")
do
    T.BlankDiary()
    ns.db.journey = {}
    ns.Characters.Observe(F.FRIEND.guid, { first = "Mira", surname = "Reed" })
    ns.Characters.Observe(F.STRANGER.guid, { first = "Alder", surname = "Moss" })
    ns.Characters.Observe(F.PUG.guid, { first = "Bram", surname = "Ash" })
    local start = mock.now + 100
    mock.now = start + 100
    local where = { mapID = 1436, zone = "Westfall", subZone = "Sentinel Hill", x = 0.54, y = 0.51 }
    local route = Journey.Begin(ns.ownGUID, start, 12, where.mapID)
    route.sittings = ns.Sittings.Lines({ { from = start, to = start + 90 } })
    ns.Campfire.Add(route, start + 75, where)
    local function Fight(from, to)
        return Journey.Append(route, "combatEncounters", { t = start + from, started = start + from,
            ended = start + to, result = "left" }, where)
    end
    local later, earlier = Fight(45, 60), Fight(10, 35)
    local function Kill(at, actor, recipient, name)
        return { at = start + at, action = "kill", actor = actor, recipient = recipient, name = name, grouped = true }
    end
    Stories.AddAid(earlier, {
        Kill(25, F.STRANGER.guid, F.FRIEND.guid, "Field Gnoll"),
        Kill(15, nil, F.FRIEND.guid, "Field Scout"),
        Kill(20, F.PUG.guid, F.STRANGER.guid, "Field Wolf"),
        Kill(18, F.STRANGER.guid, F.FRIEND.guid, "Field Gnoll"),
    })
    Stories.AddAid(later, {
        Kill(50, F.PUG.guid, F.FRIEND.guid, "River Gnoll"),
        Kill(50, F.FRIEND.guid, F.PUG.guid, "River Wolf"),
    })
    ns.UI.ShowJournal(nil, "journey")
    Check(ns.UI.YourDiary.OpenOutingAt(start), "the outing with both fights opens")
    local page = ns.UI.JourneyPage()
    local expand
    for _, row in ipairs(page.items) do
        if row.chapterKey == "outing-details" and page.outingDetails ~= row.detailScope then expand = row.action end
    end
    Check(expand, "raw observations still offer Details")
    expand()

    local plain = ns.UI.YourDiary.PlainOutingText
    local groups = {}
    for _, row in ipairs(page.items) do
        local words = row.expandedDetail and row.text and plain(row.text)
        if words and (words:find("Field Scout", 1, true) or words:find("River Gnoll", 1, true)) then
            groups[#groups + 1] = words
        end
    end
    local repeated = "Alder Moss killed a Field Gnoll that had gone for Mira Reed."
    local first = table.concat({
        "I brought down a Field Scout with Mira Reed in the party.",
        repeated,
        "Bram Ash killed a Field Wolf that had gone for Alder Moss.",
        repeated,
    }, "\n")
    local second = "Bram Ash killed a River Gnoll that had gone for Mira Reed.\n"
        .. "Mira Reed killed a River Wolf that had gone for Bram Ash."
    Eq(#groups, 2, "the reader gives each encounter its own block")
    Eq(groups[1], first, "the first block keeps chronological actions and repeated observations")
    Eq(groups[2], second, "the second block preserves recorded order for equal times")

    local popupShow = StaticPopup_Show
    StaticPopup_Show = function(...)
        local dialog = popupShow(...)
        dialog.EditBox = CreateFrame("EditBox")
        return dialog
    end
    local copy = assert(ns.UI.YourDiary.OutingCopyItem(page, page.recap.entries[page.open]))
    copy.action()
    StaticPopup_Show = popupShow
    local expanded = mock.popups[#mock.popups].EditBox:GetText()
    Check(expanded:find(first .. "\n\n" .. second, 1, true), "native Copy preserves both encounter blocks verbatim")
    ns.UI.YourDiary.ClearOutingCopy()
end


Section("the Level Log skips anonymous fight rows and keeps their notes")
do
    T.BlankDiary()
    ns.db.journey = {}
    local Diary = ns.UI.YourDiary
    local start = ns.DayStart(mock.now) + T.DAY + 10 * 3600
    mock.now = start + 650
    local where = { mapID = 1436, zone = "Westfall", x = 0.54, y = 0.51 }
    mock.mapNames[where.mapID] = where.zone
    local j = Journey.Begin(ns.ownGUID, start, 12, where.mapID)
    j.sittings = ns.Sittings.Lines({ { from = start, to = start + 600 } })
    j.segments = { { kind = "stop", from = start, to = start + 600, seconds = 600,
        mapID = where.mapID, x = where.x, y = where.y, subZone = "Sentinel Hill", levelFrom = 12, levelTo = 12 } }

    local function Fight(at)
        return Journey.Append(j, "combatEncounters", {
            t = start + at, started = start + at, ended = start + at + 2, result = "left",
        }, where)
    end
    local first, second, noted = Fight(5), Fight(15), Fight(25)
    local anonymous = ns.CloseCalls.RecordFight(j, { t = start + 30, seconds = 3 }, where)
    local named = ns.CloseCalls.RecordFight(j, { t = start + 40, seconds = 3, name = "Field Gnoll" }, where)
    local secondNamed = ns.CloseCalls.RecordFight(j, { t = start + 53, seconds = 3, name = "Field Scout" }, where)
    local elsewhere = ns.CloseCalls.RecordFight(j, { t = start + 65, seconds = 3,
        name = "Field Gnoll", subZone = "Moonbrook" }, where)
    local later = ns.CloseCalls.RecordFight(j, { t = start + 430, seconds = 3, name = "Field Gnoll" }, where)
    local notedRef, namedRef = "fight:" .. noted.diaryRecordID, "close:" .. named.diaryRecordID
    local titles = { "Beyond the Creek", "A Basket of Apples", "A Sealed Parcel" }
    for i, title in ipairs(titles) do
        Journey.Append(j, "questEpisodes", { t = start + 90 + 10 * i, title = title, questID = 96000 + i,
            cycle = 1, state = "turnedIn", subZone = "Sentinel Hill" }, where)
    end
    local note = "I stopped at the bridge."
    Check(ns.JournalMemories.SetEncounterNote(ns.ownGUID, { ref = notedRef, at = noted.t, mapID = where.mapID }, note),
        "an existing anonymous encounter has a saved note")
    ns.UI.ShowJournal(nil, "journey")
    ns.UI.RefreshJourneyPage(false)
    Check(Diary.OpenOutingAt(start + 20), "open the dated outing")
    local page = ns.UI.JourneyPage()
    local function Find(field, value)
        for _, row in ipairs(page.items) do
            if row[field] == value then return row end
        end
    end
    local function Expand()
        local row = Find("chapterKey", "outing-details")
        Check(row and row.action, "the reader offers Details")
        row.action()
    end
    local firstRef = "fight:" .. first.diaryRecordID
    Expand()
    Check(Find("chapterKey", "encounter-note-action:" .. firstRef), "Date keeps individual access to raw encounters")
    page.order:Click()
    Check(not page.daily, "the Level Log is open")
    Check(Find("text", "I handed in several quests."), "routine hand-ins read as one summary on the Level Log")
    for _, row in ipairs(page.items) do
        Check(not row.text or not row.text:find(titles[1], 1, true), "individual hand-ins stay behind Details")
    end
    Expand()
    for _, title in ipairs(titles) do
        local times = 0
        for _, row in ipairs(page.items) do
            if row.expandedDetail and row.text and row.text:find(title, 1, true) then times = times + 1 end
        end
        Eq(times, 1, "Details preserves a single hand-in for " .. title)
    end
    for _, ref in ipairs({ firstRef, "fight:" .. second.diaryRecordID, "close:" .. anonymous.diaryRecordID }) do
        Check(not Find("readKey", "encounter-detail:" .. ref)
            and not Find("chapterKey", "encounter-note-action:" .. ref), "the empty fight and its prompt are omitted")
    end
    local otherRef = "close:" .. secondNamed.diaryRecordID
    local laterRef = "close:" .. later.diaryRecordID
    local function FightGroup()
        for _, row in ipairs(page.items) do
            if row.fightGroup and row.fightGroup[namedRef] then return row end
        end
    end
    local group = FightGroup()

    Check(group and group.action and group.text:find("Fights with Field Gnoll and Field Scout", 1, true),
        "nearby routine fights read as one entry")
    Check(group.fightGroup[otherRef], "the same recorded stop supports both fights")
    Check(not group.fightGroup["close:" .. elsewhere.diaryRecordID], "another place on the same map stays separate")
    Check(not group.fightGroup[laterRef], "a gap keeps a later fight separate")
    Check(not Find("chapterKey", "encounter-note-action:" .. namedRef), "the group hides individual prompts")
    Check(Find("readKey", "encounter-detail:" .. laterRef), "the later named fight remains visible")
    group.action()
    Check(Find("readKey", "encounter-detail:" .. namedRef) and Find("readKey", "encounter-detail:" .. otherRef),
        "opening the group shows the exact records")
    FightGroup().action()
    Check(Diary.RevealReadingEncounter({ ref = otherRef, at = secondNamed.t }),
        "following an encounter reference can reopen its group")
    Check(Find("chapterKey", "encounter-note-action:" .. otherRef), "the reopened group has the right note action")
    local written = Find("readKey", "encounter-note:" .. notedRef)
    Check(written and written.text:find(note, 1, true), "an anonymous encounter keeps its saved words")
    Check(Find("chapterKey", "encounter-note-action:" .. notedRef).action, "the saved note remains editable")

    local Pad = ns.UI.Pad
    mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
    mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
    Pad.Opened(ns.UI.JournalFrame())
    Check(Pad.Scope("yourdiary").focus:Focus("encounter-note-action:" .. namedRef, "left"),
        "the controller can reach the named encounter's note")
    mock.pad.ui = false
    mock.fire("GAME_PAD_ACTIVE_CHANGED", false)
    Check(ns.JournalMemories.SetEncounterNote(ns.ownGUID,
        { ref = "fixture:between-hand-ins", at = start + 105, mapID = where.mapID }, "I paused at the bridge."),
        "write a note between hand-ins")
    ns.UI.RefreshJourneyPage(false)
    Check(not Find("text", "I handed in several quests."), "an authored note breaks the cluster of hand-ins")
end

Section("successful casts are counted once and stay in their own fights")
do
    T.BlankDiary()
    ns.db.journey = {}
    local start = ns.DayStart(mock.now) + T.DAY + 36000
    mock.now, mock.mapID = start, 1436
    mock.dead, mock.ghost, mock.inCombat = false, false, false
    mock.groupSize, mock.inRaid = 2, false
    mock.SetUnit("party1", F.FRIEND)
    mock.SetUnit("party4", nil)
    mock.SetUnit("target", F.STRANGER)
    ns.Fire("SD_DIARY_CHANGED")
    local j = Journey.Begin(ns.ownGUID, start, 12, mock.mapID)
    j.sittings = ns.Sittings.Lines({ { from = start, to = start + 90 } })
    local spells, spellAPI = { [101] = "Frostbolt", [102] = "Fire Blast", [201] = "Smite" }, C_Spell
    _G.C_Spell = {
        GetSpellName = function(id) return spells[id] end,
        IsAutoAttackSpell = function(id) return id == 6603 end,
    }
    local function Cast(unit, id, spell)
        mock.fire("UNIT_SPELLCAST_SUCCEEDED", unit, id, spell)
    end
    Cast("player", "before", 102)
    mock.now = start + 10
    mock.inCombat = true
    Cast("player", "first", 101)
    Start()
    Cast("party1", "friend", 201)
    Cast("player", "second", 101)
    Cast("player", "second", 101)
    mock.fire("UNIT_SPELLCAST_INTERRUPTED", "player", "interrupted", 102)
    Cast("player", "third", 102)
    Cast("player", "fourth", 101)
    Cast("party1", "friend-again", 201)
    Cast("target", "stranger", 201)
    Cast("party4", "missing-member", 201)
    Cast("player", mock.secret("hidden"), 102)
    Cast("player", "hidden-spell", mock.secret(102))
    Cast("player", "invalid-spell", 0)
    Cast("player", "attack", 6603)
    mock.now = start + 20
    End()
    Cast("player", "after", 102)
    mock.now = start + 30
    Start()
    Cast("player", "next-fight", 102)
    mock.now = start + 40
    End()
    mock.now = start + 95

    local fights = Stories.List(j)
    Eq(#fights, 2, "casts alone earn a record for each completed fight")
    local first, second = fights[1].spellUses, fights[2].spellUses
    Eq(first.player.counts[101], 3, "unique successful Frostbolt casts")
    Eq(first.player.counts[102], 1, "only the successful in-combat Fire Blast")
    Check(not first.player.counts[6603], "automatic attacks do not count as skill casts")
    Eq(table.concat(first.player.opening, ","), "101,101,102", "the first three casts preserve order and repeats")
    Eq(first[F.FRIEND.guid].counts[201], 2, "the party member has separate counts")
    Check(not first[F.STRANGER.guid], "a target token does not establish a companion")
    Eq(second.player.counts[102], 1, "a new fight starts its own count")
    Eq(second.player.opening[1], 102, "a new fight starts its own opener")

    ns.UI.ShowJournal(nil, "journey")
    ns.UI.RefreshJourneyPage(false)
    local Diary = ns.UI.YourDiary
    Check(Diary.OpenOutingAt(start), "find the outing with the recorded fights")
    local page = ns.UI.JourneyPage()
    local expand
    local function CastDetails()
        local blocks = {}
        for _, row in ipairs(page.items) do
            if row.chapterKey == "outing-details" then expand = row.action end
            if row.text and row.text:find("Frostbolt", 1, true) then blocks[#blocks + 1] = row end
        end
        return blocks
    end
    Eq(#CastDetails(), 0, "routine casts stay out of the diary account")
    Check(expand, "Details is available for cast evidence")
    expand()
    local blocks = CastDetails()
    Eq(#blocks, 1, "the first fight has one cast block")
    local words = Diary.PlainOutingText(blocks[1].text)
    Check(blocks[1].expandedDetail and words:find("Frostbolt, Frostbolt and Fire Blast", 1, true),
        "Details shows the opening sequence")
    Check(words:find("Frostbolt ×3", 1, true) and words:find("Fire Blast ×1", 1, true)
        and words:find("Smite ×2", 1, true), "Details shows counts and keeps the companion with their casts")
    local popupShow = StaticPopup_Show
    StaticPopup_Show = function(...)
        local dialog = popupShow(...)
        dialog.EditBox = CreateFrame("EditBox")
        return dialog
    end
    assert(Diary.OutingCopyItem(page, page.recap.entries[page.open])).action()
    StaticPopup_Show = popupShow
    local copied = mock.popups[#mock.popups].EditBox:GetText()
    Check(copied:find(words, 1, true), "expanded Copy includes the same encounter breakdown")
    Diary.ClearOutingCopy()
    mock.now = mock.now + 10
    Start()
    Cast("player", "kept", 102)
    Cast("party1", "pending", 201)
    ns.Characters.Forget(F.FRIEND.guid)
    Check(not first[F.FRIEND.guid] and first.player, "forgetting a companion keeps the owner's casts")
    Cast("party1", "forgotten-during-fight", 201)
    End()
    local last = Stories.List(j)[3].spellUses
    Check(not last[F.FRIEND.guid] and last.player, "a forgotten cast cannot return when the fight closes")

    Section("combat details from separate visits to the same dungeon")
    local Instances = ns.Instances
    local oldMeter, oldTypes = C_DamageMeter, Enum.DamageMeterType
    local meterVisit, damage = 0, {}
    Enum.DamageMeterType = { DamageDone = 0 }
    _G.C_DamageMeter = {
        GetAvailableCombatSessions = function()
            local sessions = {}
            for id in pairs(damage) do sessions[#sessions + 1] = { sessionID = id, durationSeconds = 5 } end
            return sessions
        end,
        GetCombatSessionFromID = function(id)
            return { durationSeconds = 5, combatSources = {
                { isLocalPlayer = true, sourceGUID = ns.ownGUID, totalAmount = damage[id] },
            } }
        end,
    }
    local function Visit(spell, amount)
        mock.now = mock.now + 2400
        mock.inInstance = true
        local visit = Instances.Enter({ instanceID = mock.instanceID, name = mock.instanceName, instanceType = "party" }, mock.now)
        Instances.Roster({ [F.PUG.guid] = true }, true, mock.now)
        mock.fire("DAMAGE_METER_CURRENT_SESSION_UPDATED")
        mock.now = mock.now + 5
        Start()
        if spell then Cast("player", "in-dungeon", spell) end
        mock.now = mock.now + 5
        End()
        meterVisit = meterVisit + 1
        damage[meterVisit] = amount
        mock.fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", Enum.DamageMeterType.DamageDone, meterVisit)
        mock.RunTimers()
        mock.now = mock.now + 5
        Instances.Leave(mock.now)
        mock.inInstance = false
        Instances.Expire(mock.now + 2000)
        return visit
    end
    local visit, later = Visit(102, 173), Visit(nil, 293)
    _G.C_DamageMeter, Enum.DamageMeterType = oldMeter, oldTypes
    ns.UI.RefreshJourneyPage(false)
    Check(Diary.OpenOutingAt(visit.startedAt), "open the outing with the first visit")
    Check(Diary.OpenRun(visit.id), "open the recorded run where Fire Blast was cast")
    local function ShowRunDetails(id)
        for _, row in ipairs(page.items) do
            if row.chapterKey == "specialist-details:run:" .. id then row.action(); return true end
        end
    end
    Check(ShowRunDetails(visit.id), "open the first run's details")
    local function RunCombat()
        local cast, totals
        for _, row in ipairs(page.items) do
            if row.readKey and row.readKey:match("^combat%-casts:") then cast = row.text end
            if row.readKey and row.readKey:match("^combat%-totals:") then totals = row.text end
        end
        return cast, totals
    end
    local cast, totals = RunCombat()
    Check(cast and cast:find("Fire Blast ×1", 1, true), "the first visit keeps the spell")
    Check(totals and totals:find("Damage dealt — 173", 1, true)
        and not totals:find("293", 1, true), "the first visit keeps its own damage")
    Check(Diary.OpenOutingAt(later.startedAt) and Diary.OpenRun(later.id), "reopen the same dungeon's later visit")
    Check(ShowRunDetails(later.id), "open the later run's details")
    cast, totals = RunCombat()
    Check(not cast and totals and totals:find("Damage dealt — 293", 1, true),
        "the second visit keeps its own damage even without recorded casts")

    Section("fighting in a battleground keeps casts with the match")
    mock.now = mock.now + 2400
    mock.inInstance, mock.instanceType, mock.instanceID = true, "pvp", 489
    local match = ns.Matches.Enter({ map = 489, mapName = "Warsong Gulch", faction = "Alliance", level = 12 }, mock.now)
    mock.now = mock.now + 5
    Start()
    Cast("player", "in-match", 101)
    mock.now = mock.now + 5
    Die()
    mock.RunTimers()
    local matchFight = Stories.List(j)[6]
    Eq(matchFight.matchID, match.id, "the fight remembers its match")
    Eq(matchFight.result, "died", "a fight with casts alone still closes on death")
    mock.now = mock.now + 5
    ns.Matches.Close(match, "left", mock.now)
    mock.inInstance = false
    ns.UI.RefreshJourneyPage(false)
    Check(Diary.OpenOutingAt(match.startedAt), "open the outing with the match")
    Diary.OpenMatch(match.id)
    Eq(page.mode == "match" and page.matchId, match.id, "open the match from its date")
    local expandMatch
    for _, row in ipairs(page.items) do
        if row.chapterKey == "outing-details" then expandMatch = row.action end
    end
    Check(expandMatch, "the match has a Details action")
    expandMatch()
    local matchCasts = ns.UI.JourneyText.CombatDetails({ matchFight })[1]
    local find
    for _, row in ipairs(page.items) do
        if row.readKey and row.readKey:sub(-#matchCasts.key) == matchCasts.key then find = row end
    end
    Check(find and find.text:find("Frostbolt ×1", 1, true), "match Details renders the cast in that match")
    _G.C_Spell = spellAPI
end

Section("attributed combat totals reach native Copy")
do
    local readings, fights = dofile("tests/fixtures/CombatMeterCopy.lua").Run(mock, ".", ".",
        { "quest", "second", "quiet", "restricted", "pet", "stale", "oversized", "overlap", "reset", "nextFight", "close",
            "recover" }, true)
    Check(readings[1].expanded and readings[1].expanded:find("Damage dealt — 386", 1, true),
        "the matching session's player damage is in expanded Copy")
    for i, name in ipairs({ "Shield Bash", "Pummel" }) do
        local reading = readings[i]
        Check(reading.main:find("I stopped a spell with " .. name, 1, true), "the quest fight names its confirmed interrupt")
        Check(not reading.main:find("Damage dealt", 1, true), "totals stay in Details")
        Check(reading.expanded:find("Healing done — 132", 1, true)
            and reading.expanded:find("Damage taken — 81", 1, true)
            and reading.expanded:find("Absorbs — 45", 1, true)
            and reading.expanded:find("Interrupts — 1", 1, true)
            and reading.expanded:find("Dispels — 2", 1, true), "each readable category survives in Details")
        Check(not reading.expanded:find("99999", 1, true), "a party member's totals stay separate")
    end
    Check(readings[3].expanded:find("Damage dealt — 388", 1, true)
        and not readings[3].main:find("I stopped a spell", 1, true), "routine combat is available in Details")
    Check(readings[4].expanded:find("Damage taken — 81", 1, true)
        and not readings[4].expanded:find("Damage dealt", 1, true)
        and not readings[4].expanded:find("Healing done", 1, true), "protected and ambiguous categories are omitted independently")
    Check(not readings[5].main:find("I stopped a spell", 1, true), "the pet's interrupt is not the diarist's action")
    Check(readings[1].sealed:find("I stopped a spell with Shield Bash.", 1, true), "the interrupt survives settlement")
    Check(not readings[1].repaired:find("I stopped a spell", 1, true)
        and readings[1].repaired:find("I turned it in at Saltspray Glen.", 1, true)
        and readings[1].repairedDetails:find("Damage taken — 81", 1, true),
        "factual repair drops an unsupported interrupt and keeps the separate outcome and combat totals")
    local totals = {}
    for _, fight in ipairs(fights) do
        if fight.combatTotals then totals[fight.combatTotals.meterSession] = true end
    end
    for i = 6, 10 do
        Check(not totals[readings[i].sessionID], "do not claim a " .. readings[i].scenario .. " session")
    end
    Check(not totals[readings[10].nextSessionID], "a late update for a skipped pull never attaches to the next fight")
    Check(readings[11].expanded and readings[11].expanded:find("Healing done — 132", 1, true)
        and readings[11].expanded:find("Healing done — 252", 1, true),
        "consecutive resolvable pulls keep their distinct totals")
    Check(readings[12].expanded:find("Healing done — 381", 1, true)
        and not readings[12].expanded:find("Healing done — 254", 1, true),
        "a closing update before leaving combat recovers the baseline for the next pull")
end
