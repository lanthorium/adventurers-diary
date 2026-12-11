local T = ...
local Check, Eq, mock = T.Check, T.Eq, T.mock
local rewardHooks = {}
local selectionHooks, selectedQuest = {}, nil
C_QuestLog.GetSelectedQuest = function() return selectedQuest end
C_QuestLog.SetSelectedQuest = function(id)
    selectedQuest = id
    for _, hook in ipairs(selectionHooks) do hook(id) end
end
C_QuestLog.IsOnQuest = function(id)
    for _, entry in ipairs(mock.quests) do if entry.questID == id then return true end end
    return false
end
_G.GetQuestReward = function(choice)
    for _, hook in ipairs(rewardHooks) do hook(choice) end
end
_G.hooksecurefunc = function(name, hook, after)
    if name == "GetQuestReward" then rewardHooks[#rewardHooks + 1] = hook end
    if name == C_QuestLog and hook == "SetSelectedQuest" then selectionHooks[#selectionHooks + 1] = after end
end
local ns = T.Boot()
local me, mapID = ns.ownGUID, 1412
local start = os.time({ year = 2026, month = 11, day = 8, hour = 12 })
local finish = start + T.DAY
mock.now, mock.mapID = start, mapID
local journey = ns.Journey.Begin(me, start, 10, mapID)
local title = { [90001] = "The Old Errand", [90002] = "Crossing Supplies", [90003] = "A Lost Cart",
    [90004] = "The Lantern", [90005] = "A Hidden Key", [90006] = "The Other Cart" }
local log = setmetatable({}, { __index = C_QuestLog })
_G.C_QuestLog = log
log.GetTitleForQuestID = function(id) return title[id] end
local function Objective(have, need, name)
    return { type = "item", text = ("%s: %s/%s"):format(name or "Dry Rope", have, need),
        numFulfilled = have, numRequired = need, finished = have == need }
end
local function Quest(id, objective)
    mock.quests = { { questID = id, title = title[id], objectives = objective and { objective } } }
end
local function Recent(id, state)
    local records = {}
    for _, rec in ipairs(journey.questEpisodes or {}) do
        if rec.questID == id and (not state or rec.state == state) then records[#records + 1] = rec end
    end
    return records[#records], #records
end
local function Update()
    mock.fire("QUEST_LOG_UPDATE")
    mock.RunTimers()
end
local Text = ns.UI.JourneyText
local function Outing(from, to)
    local e = ns.JourneyRecap.Gather(journey, from, to, { me = me, sessions = {}, notes = {}, visits = {} }, nil, true)
    e.kind = "day"
    return e
end

T.Section("verified acceptance, objectives and a later turn-in")
Quest(90001, Objective(1, 4))
ns.Fire("SD_WORLD_SETTLED")
Eq(Recent(90001), nil, "baseline presence is not an acceptance")
mock.quests = {}
mock.fire("QUEST_TURNED_IN", 90001, 500, 0)
local baseline = Recent(90001)
Eq(baseline.state, "turnedIn", "a baseline quest can have a confirmed ending")
Eq(baseline.acceptedAt, nil, "no fabricated baseline opening")
Eq(baseline.xpReward, 500, "the native turn-in retains its directly reported XP")
Eq(baseline.moneyReward, 0, "zero copper remains an observed reward")
Eq(baseline.gameBuild, tonumber((select(2, GetBuildInfo()))), "a native hand-in keeps its exact game build")

local ordinary = Outing(start, start + 1)
ordinary.questEpisodes = { { t = start, questID = baseline.questID, cycle = baseline.cycle,
    title = baseline.title, state = "accepted" }, baseline }
local ordinaryPlan = Text.PlanOuting(ordinary, journey)
Eq(ordinaryPlan.episodes[ordinary], nil, "a routine acceptance and turn-in do not tell themselves")
local ordinaryChoice = ordinaryPlan.options[ordinary][1]
Check(ordinaryChoice and ordinaryChoice.automatic == false, "a confirmed routine turn-in remains a deliberate choice")
local chosen = Text.PlanOuting(ordinary, journey, nil, { selected = { ["test-passage"] = ordinaryChoice.id } })
Eq(chosen.episodes[ordinary].id, ordinaryChoice.id, "the reader can still choose the routine turn-in")

mock.now = start + 60
local acceptedAt = mock.now
Quest(90002, Objective(0, 4))
mock.fire("QUEST_ACCEPTED", 3, 90002)
mock.fire("QUEST_ACCEPTED", 90002)
local accepted, starts = Recent(90002, "accepted")
Eq(starts, 1, "duplicate acceptance is kept once")
Eq(accepted.t, acceptedAt, "the native event supplies the beginning")
Eq(accepted.objectives[1].have, 0, "the readable objective was retained at acceptance")
mock.now = start + 300
Quest(90002, Objective(1, 4))
Update()
local partial, count = Recent(90002, "progress")
Eq(count, 1, "a compatible readable change supports progress")
Eq(partial.objective.from, 0, "objective baseline is observed")
Eq(partial.objective.to, 1, "progress retains the observed number")
local partialOuting = Outing(acceptedAt, mock.now + 1)
local partialPlan = Text.PlanOuting(partialOuting, journey)
Eq(partialPlan.episodes[partialOuting], nil, "routine progress does not lead before a result is known")
Eq(#partialPlan.options[partialOuting], 0, "routine progress does not fill the chooser")
local priorChoice = ("quest:%s:%s"):format(partial.questID, partial.cycle)
local recalled = Text.PlanOuting(partialOuting, journey, nil, { selected = { ["test-passage"] = priorChoice } })
Eq(recalled.episodes[partialOuting].id, priorChoice, "a reader's existing deliberate choice is kept")
Check(table.concat(Text.OutingStory(partialOuting, mock.now, nil, partialPlan).details, " ")
    :find("Crossing Supplies", 1, true), "routine progress stays readable")

mock.now = finish + 60
Quest(90002, Objective(4, 4))
Update()
local met = Recent(90002, "objectivesMet")
Eq(met.cycle, accepted.cycle, "compatible objective resolution retains the cycle")
Eq(Recent(90002, "turnedIn"), nil, "completed objectives do not prove turn-in")
mock.fire("QUEST_REMOVED", 90002)
mock.now = finish + 61
mock.quests = {}
mock.fire("QUEST_TURNED_IN", 90002, 500, 0)
mock.fire("QUEST_TURNED_IN", 90002, 500, 0)
mock.now = finish + 63
mock.RunTimers()
local completed, completions = Recent(90002, "turnedIn")
Eq(completions, 1, "duplicate turn-in is kept once")
Eq(completed.cycle, accepted.cycle, "the removed notification is reconciled before closure")
Eq(completed.acceptedAt, acceptedAt, "the confirmed ending references the observed opening")
Eq(Recent(90002, "unknown"), nil, "turn-in cancels pending unknown removal")
local earlierPlan = Text.PlanOuting(partialOuting, journey)
Eq(earlierPlan.episodes[partialOuting].relatedAt, met.t,
    "an earlier progress reading links to the first later milestone of the same attempt")

T.Section("search, read, and return to the later chapter")
journey.sittings = ns.Sittings.Lines({ { from = start, to = start + 1200 }, { from = finish, to = finish + 1200 } })
mock.now = finish + 1500
ns.Journey.Touch()
local Days = ns.JourneyDays
local ctx = ns.JourneyRecap.Context(me, mock.now)
local index = Days.Build(journey, ctx, { zones = {} })
local results = ns.JournalMemories.Find(index, me, "crossing supplies")
Eq(#results, 2, "both outings can be found by quest title")
Eq(results[2].at, acceptedAt, "the earlier outing's clue leads to the exact acceptance")
local diary = ns.UI.YourDiary
ns.UI.ShowJournal()
ns.UI.RefreshJourneyPage()
local page = ns.UI.JourneyPage()
if not page.daily then diary.ToggleOrder() end
Check(diary.OpenOutingAt(completed.t), "open the completion outing")
local function ClickRow(field, key)
    for i, item in ipairs(page.items) do
        if item[field] == key then page.entries:Reveal(i); break end
    end
    for _, row in ipairs(page.entries.rows) do
        if row:IsShown() and row.item and row.item[field] == key then row:Click(); return true end
    end
    return false
end
local earlierLink
for _, item in ipairs(page.items) do
    if item.outingLink and item.outingLink:match("^earlier%-episode:%d+:" .. acceptedAt .. "$") then
        earlierLink = item.outingLink
    end
end
Check(earlierLink and ClickRow("outingLink", earlierLink), "the turn-in links to its earlier acceptance")
Eq(page.recap.entries[page.open].day, ns.DayStart(start), "follow the link to the earlier date")
Check(ClickRow("chapterKey", "related-back"), "return through the reader's Back action")
Eq(page.recap.entries[page.open].day, ns.DayStart(finish), "Back restores the completion date")
for i, event in ipairs(journey.questEpisodes) do
    if event == accepted then table.remove(journey.questEpisodes, i); break end
end
ns.Journey.Touch()
Check(ClickRow("outingLink", earlierLink), "try the stale link before its row is redrawn")
Eq(page.recap.entries[page.open].day, ns.DayStart(finish), "pruning the acceptance prevents a stale jump")
Check(not ClickRow("outingLink", earlierLink), "the unavailable link disappears after the attempt")

T.Section("removal, repeatables and unreadable evidence")
mock.now = finish + 1800
Quest(90003, Objective(0, 2))
mock.fire("QUEST_ACCEPTED", 90003)
local abandoned = Recent(90003, "accepted")
mock.now = mock.now + 60
mock.fire("QUEST_REMOVED", 90003)
local removedAt = mock.now
mock.quests = {}
mock.now = mock.now + 3
mock.RunTimers()
local unknown = Recent(90003, "unknown")
Eq(unknown.t, removedAt, "the uncertain outcome stays on the occurrence date")
Eq(unknown.cycle, abandoned.cycle, "unexplained removal belongs to the observed cycle")
Eq(Recent(90003, "turnedIn"), nil, "removal alone cannot establish completion")
Quest(90003, Objective(0, 2))
mock.fire("QUEST_ACCEPTED", 90003)
local repeated = Recent(90003, "accepted")
Check(repeated.cycle ~= abandoned.cycle, "reacquisition of the same quest produces a distinct cycle")
mock.now = mock.now + 5
mock.fire("QUEST_TURNED_IN", 90003, 0, 0)
Eq(Recent(90003, "turnedIn").cycle, repeated.cycle, "the ending links to the reacquired quest")

Quest(90004, Objective(0, 2))
mock.fire("QUEST_ACCEPTED", 90004)
mock.now = mock.now + 10
mock.fire("QUEST_REMOVED", 90004)
mock.fire("QUEST_ACCEPTED", 90004)
mock.fire("QUEST_TURNED_IN", 90004)
Eq(Recent(90004, "turnedIn").acceptedAt, nil, "overlapping removal and reacquisition avoid a false link")

Quest(90005, Objective(0, 4))
mock.fire("QUEST_ACCEPTED", 90005)
local restricted = Objective(2, 4)
restricted.numFulfilled = mock.secret(2)
Quest(90005, restricted)
Update()
Quest(90005, Objective(4, 4, "Oak Plank"))
Update()
Eq(Recent(90005, "progress"), nil, "a changed or unreadable objective cannot contribute progress")
Eq(Recent(90005, "objectivesMet"), nil, "an unreadable baseline cannot prove which objectives advanced")

Quest(90006, Objective(0, 2))
mock.fire("QUEST_ACCEPTED", 90006)
ns.SetSetting("keepRoute", false)
mock.fire("QUEST_REMOVED", 90006)
ns.SetSetting("keepRoute", true)
mock.fire("QUEST_TURNED_IN", 90006)
Eq(Recent(90006, "turnedIn").acceptedAt, nil, "a capture gap breaks attribution to an earlier cycle")

T.Section("quest-log updates during loading")
Quest(90005, Objective(0, 4))
mock.now = mock.now + 60
mock.fire("QUEST_ACCEPTED", 90005)
Quest(90005, Objective(1, 4))
mock.fire("QUEST_LOG_UPDATE")
mock.fire("PLAYER_LEAVING_WORLD")
mock.mapID = 1413
mock.RunTimers()
Eq(Recent(90005, "progress"), nil, "loading cancels the pending scan from the old map")
mock.fire("PLAYER_ENTERING_WORLD")
Quest(90005, Objective(2, 4))
Update()
Eq(Recent(90005, "progress"), nil, "the settled world first reads a new baseline")
mock.now = mock.now + 60
Quest(90005, Objective(3, 4))
Update()
local moved = Recent(90005, "progress")
Check(moved, "updates resume once the world settles")
Eq(moved.objective.from, 2, "the new observation compares with the settled count")
Eq(moved.objective.to, 3, "no progress across the loading gap is attributed here")

T.Section("pending removal through reload")
Quest(90004, Objective(0, 2))
mock.now = mock.now + 60
mock.fire("QUEST_ACCEPTED", 90004)
mock.now = mock.now + 90
mock.fire("QUEST_REMOVED", 90004)
mock.timers = {}
mock.quests = {}
ns.InitDB()
mock.now = mock.now + 3
ns.Fire("SD_WORLD_SETTLED")
Eq(Recent(90004, "unknown").t, mock.now - 3, "settled reload closes the persisted pending observation")
Eq(Recent(90004, "unknown").cycle, Recent(90004, "accepted").cycle, "reload keeps the same quest cycle")

T.Section("optional reads failing during direct capture")
log.GetTitleForQuestID = function() error("restricted quest title") end
log.GetQuestObjectives = function() error("restricted objectives") end
mock.now = mock.now + 60
Quest(90006, Objective(0, 2))
mock.fire("QUEST_ACCEPTED", 90006)
local degraded = Recent(90006, "accepted")
Eq(degraded.title, title[90006], "a readable log title is enough when the individual API fails")
Eq(degraded.objectives, nil, "there are no objective facts when the API fails")
mock.quests = {}
mock.fire("QUEST_TURNED_IN", 90006)
Eq(Recent(90006, "turnedIn").cycle, degraded.cycle, "the direct turn-in survives unavailable optional metadata")
log.IsQuestFlaggedCompleted = function() error("restricted completion flag") end
mock.fire("QUEST_TURNED_IN", 46)
local finale = ns.QuestFinales.List(journey)[1]
Eq(finale.title, "Bounty on Murlocs", "the curated turn-in can fall back to its catalogue")
Eq(finale.chainLength, nil, "an unavailable completion read cannot establish the full chain")
Check(Recent(46, "turnedIn").curated, "the existing curated story owns the confirmed ending")

T.Section("all comparable objective transitions survive beyond the first writing beat")
log.GetQuestObjectives, log.GetTitleForQuestID = nil, function(id) return title[id] end
title[90007] = "Two Supplies"
local function Supplies(rope, plank)
    mock.quests = { { questID = 90007, title = title[90007],
        objectives = { Objective(rope, 3), Objective(plank, 3, "Oak Plank") } } }
end
local function LastObservation()
    local all = ns.Journey.List(journey, "questObjectiveObservations")
    return all[#all], #all
end
mock.now = mock.now + 60
local observedFrom = mock.now
Supplies(0, 0)
mock.fire("QUEST_ACCEPTED", 90007)
mock.now = mock.now + 5
Supplies(1, 2)
Update()
local change, recorded = LastObservation()
Eq(change.from, observedFrom, "the interval begins at the earlier readable snapshot")
Eq(change.t, mock.now, "the later observation ends the interval")
Eq(#change.changes, 2, "both changed objectives are retained")
Eq(change.changes[1].from, 0, "the first objective has its earlier count")
Eq(change.changes[2].to, 2, "the second objective has its later count")
mock.now = mock.now + 5
Supplies(2, 1)
Update()
change = LastObservation()
Eq(change.changes[1].to, 2, "later partial progress is retained")
Eq(change.changes[2].to, 1, "a readable objective regression is retained")
Eq(select(2, Recent(90007, "progress")), 1, "the writer still receives one first-progress beat")
mock.now = mock.now + 5
Supplies(3, 1)
Update()
local lastGoal = "I still needed two Oak Planks for “Two Supplies”."
local nearEndAt = mock.now
local nearEnd = Outing(nearEndAt, nearEndAt + 1)
local ending = table.concat(Text.OutingStory(nearEnd, mock.now).lines, " ")
Check(ending:find(lastGoal, 1, true), "the outing names the one verified remaining objective")
Eq(select(2, Recent(90007, "progress")), 1, "the near-end reading does not duplicate the first-progress beat")
mock.now = mock.now + 5
Supplies(3, 3)
Update()
Eq(Recent(90007, "objectivesMet").cycle, Recent(90007, "accepted").cycle,
    "the original continuous acceptance supports the compatibility completion beat")
local finished = Text.OutingStory(Outing(nearEndAt, mock.now + 1), mock.now)
Check(not table.concat(finished.lines, " "):find(lastGoal, 1, true), "a same-outing resolution leads the story")
local pastGoal = "Earlier, I still needed two Oak Planks for “Two Supplies”."
Check(table.concat(finished.details, " "):find(pastGoal, 1, true),
    "Details anchors the resolved objective before the completion already told above: " .. table.concat(finished.details, " "))
local earlier = Text.OutingStory(nearEnd, mock.now)
Check(table.concat(earlier.lines, " "):find(lastGoal, 1, true)
    and not table.concat(earlier.lines, " "):find(pastGoal, 1, true),
    "an earlier reading still ends on the open objective even after later completion")
local bounded = Outing(nearEndAt, mock.now + 1)
bounded.knowledgeAt = nearEndAt
local boundedReading = Text.OutingStory(bounded, mock.now)
Check(table.concat(boundedReading.lines, " "):find(lastGoal, 1, true)
    and not table.concat(boundedReading.details, " "):find(pastGoal, 1, true),
    "a resolution still in the gathered span cannot frame a reminder before it was known")
local anotherAttempt = Outing(nearEndAt, mock.now + 1)
local completion = anotherAttempt.questEpisodes[1]
anotherAttempt.questEpisodes = { setmetatable({ cycle = ns.NewJourneyID() }, { __index = completion }) }
local different = Text.OutingStory(anotherAttempt, mock.now)
Check(table.concat(different.lines, " "):find(lastGoal, 1, true)
    and not table.concat(different.details, " "):find(pastGoal, 1, true),
    "completion of a different quest attempt cannot resolve this objective")
mock.now = mock.now + 5
Supplies(3, 2)
mock.quests[1].objectives[1] = mock.secret({})
Update()
change = LastObservation()
Eq(#change.changes, 1, "an unavailable objective does not discard a readable independent change")
Eq(change.changes[1].index, 2, "the unavailable objective supplies no delta")
Check(change.changes[1].wasDone and not change.changes[1].done, "the second objective is no longer complete")
local partialCoverage = Outing(mock.now, mock.now + 1)
local words = table.concat(Text.OutingStory(partialCoverage, mock.now).lines, " ")
Check(not words:find(lastGoal, 1, true), "missing coverage does not establish the only remaining objective")
Update()
Eq(select(2, LastObservation()), recorded + 4, "an unchanged sample creates no duplicate detail")

T.Section("readiness requires compatible whole-quest snapshots")
Eq(change.outcome, nil, "one readable regression alongside an unreadable objective proves no quest outcome")
do
    local function Observe(rope, plank, rename)
        mock.now = mock.now + 5
        Supplies(rope, plank)
        if rename then mock.quests[1].objectives[1] = Objective(rope, 3, "New Rope") end
        Update()
    end
    Observe(3, 3)
    Observe(3, 2, true)
    Eq(LastObservation().outcome, nil, "renamed objectives invalidate even a comparable sibling's regression")
    Observe(2, 1, true)
    Eq(LastObservation().outcome, nil, "progress between two incomplete states has no readiness transition")

    ns.Quests.Rebaseline(journey)
    local _, before = LastObservation()
    Observe(3, 3)
    Eq(select(2, LastObservation()), before, "the first readable post-gap snapshot establishes only a baseline")
    local later = mock.now + T.DAY
    mock.now = later
    Observe(3, 1)
    local observed = LastObservation()
    Eq(observed.outcome, "reopened", "the subsequent comparable change has its own date")
    ns.Journey.Touch()
    ns.UI.RefreshJourneyPage()
    Check(diary.OpenOutingAt(observed.t), "the lone readiness change on a later Date opens")
    Eq(page.recap.entries[page.open].day, ns.DayStart(observed.t), "Date selects the day of the observation")
    local day = Outing(later, mock.now + 1)
    Check(table.concat(Text.OutingStory(day, mock.now).lines, " "):find("no longer ready", 1, true),
        "the later Date reads the reversal on its own")
    Observe(3, 3)
    local quiet = { startedAt = observed.t, startLevel = 60,
        questObjectiveObservations = { observed, (LastObservation()) } }
    local weekContext = { now = mock.now + 1, level = 60, maxLevel = 60, sessions = {}, notes = {}, visits = {} }
    local week = ns.JourneyRecap.Build(quiet, weekContext).entries[1]
    Check(week and week.kind == "week", "quest observations alone keep a quiet week readable")
    local prose = table.concat(Text.Lines(week, weekContext.now, nil, true), " ")
    local loss, recovery = prose:find("no longer ready", 1, true), prose:find("ready once more", 1, true)
    Check(loss and recovery and loss < recovery, "weekly prose follows the loss with the recovery")

    Observe(2, 1)
    Observe(3, 1)
    local lastOpen = mock.now
    Check(LastObservation().lastObjective == "Oak Plank", "reopened work can leave one known objective")
    Observe(3, 3)
    local regained = Text.OutingStory(Outing(lastOpen, mock.now + 1), mock.now)
    Check(table.concat(regained.details, " "):find(pastGoal, 1, true),
        "readiness regained in the same attempt anchors the intermediate detail too")
end

T.Section("reloading starts a fresh unknown cycle for previously active work")
title[90008] = "The Same Posted Errand"
mock.now = mock.now + 60
Quest(90008, Objective(0, 2))
mock.fire("QUEST_ACCEPTED", 90008)
local beforeReload = Recent(90008, "accepted")
mock.fire("PLAYER_ENTERING_WORLD", false, true)
mock.now = mock.now + 5
mock.RunTimers()
mock.now = mock.now + 15
Quest(90008, Objective(1, 2))
Update()
local afterReload = Recent(90008, "progress")
Check(afterReload.cycle ~= beforeReload.cycle and afterReload.acceptedAt == nil,
    "a readable return cannot promote a previous acceptance to a proven lifecycle")
mock.fire("QUEST_TURNED_IN", 90008, mock.secret(900), 75)
local afterTurnIn = Recent(90008, "turnedIn")
Eq(afterTurnIn.cycle, afterReload.cycle, "the later direct ending binds within the new observed cycle")
Eq(afterTurnIn.xpReward, nil, "a restricted reward supplies no value")
Eq(afterTurnIn.moneyReward, 75, "its independent readable field survives")

T.Section("early quest evidence can be queried beyond the old rolling limit")
local earliestEvidence = ns.Journey.List(journey, "questObjectiveObservations")[1]
local acceptedBeforeChurn = Recent(90007, "accepted")
local writer = ns.Quests
for n = 1, 400 do
    mock.now = mock.now + 5
    local id = 100000 + n
    local before = { { kind = "item", key = "Oak Plank", have = 0, need = 2, done = false } }
    local after = { { kind = "item", key = "Oak Plank", have = 1, need = 2, done = false } }
    writer.Accept(journey, id, mock.now - 1, nil, before)
    writer.Observe(journey, id, mock.now, nil, after)
end
Eq(writer.FindStart(journey, acceptedBeforeChurn.questID, acceptedBeforeChurn.cycle, acceptedBeforeChurn.t),
    acceptedBeforeChurn, "the oldest retained acceptance keeps its identity past the old limit")
local oldWindow = ns.Journey.Range(journey, "questObjectiveObservations", earliestEvidence.t, earliestEvidence.t + 1)
Eq(oldWindow[1], earliestEvidence, "an indexed early query still returns the same evidence")

T.Section("a confirmed quest hand-in can name the reward dialog's NPC")
local dialogID
_G.GetQuestID = function() return dialogID end
local keeper = { name = { "Keeper Finch" }, guid = "Creature-0-0-0-0-115-00000001", isPlayer = false }
local guard = { name = { "Gatekeeper Ash" }, guid = "Creature-0-0-0-0-116-00000001", isPlayer = false }
local function Reward(id, npc)
    dialogID = id
    mock.SetUnit("questnpc", npc)
    mock.fire("QUEST_COMPLETE")
end
local function HandIn(id)
    mock.fire("QUEST_TURNED_IN", id, 50, 0)
    return Recent(id, "turnedIn")
end
local namedAt = mock.now + 20
mock.now = namedAt
mock.subZone = "Red Rocks"
title[91001], title[91002], title[91003] = "A Spare Lantern", "The Red Ledger", "Lost Satchel"
Reward(91001, keeper)
Eq(Recent(91001, "turnedIn"), nil, "showing the reward page still leaves the hand-in open")
mock.SetUnit("target", guard)
local named = HandIn(91001)
Eq(named.handInNpcID, 115, "the quest dialog supplies the NPC identity, independent of the target")
Eq(named.handInNpcName, "Keeper Finch", "the verified name is saved on the outcome")

mock.now = namedAt + 3
Reward(91002, keeper)
GetQuestReward(1)
mock.fire("QUEST_FINISHED")
mock.SetUnit("questnpc", nil)
dialogID = nil
Eq(HandIn(91002).handInNpcName, "Keeper Finch", "a submitted reward can confirm after its dialog closes")
mock.now = namedAt + 6
Reward(91003, guard)
Eq(HandIn(91003).handInNpcName, "Gatekeeper Ash", "a new exact dialog supplies its own recipient")

local reading = Outing(namedAt, mock.now + 1)
local tale = Text.OutingStory(reading, mock.now, nil, Text.PlanOuting(reading, journey))
local story = table.concat(tale.lines, " ")
Check(story:find("I handed in “A Spare Lantern” and “The Red Ledger” to Keeper Finch", 1, true),
    "two nearby hand-ins to one NPC stay together: " .. story)
Check(story:find("I handed in “Lost Satchel” to Gatekeeper Ash", 1, true),
    "hand-ins to different recipients stay separate: " .. story)

local companion = "Player-0-CAFEBABE"
ns.Characters.Observe(companion, { first = "Mira", surname = "Reed" })
reading.chapterEvidence = { { kind = "partyQuestHandIn", guid = companion, questID = named.questID,
    cycle = named.cycle, t = named.t, peerAt = named.t, nearby = true, joint = true, mapID = named.mapID } }
local options = Text.PlanOuting(reading, journey).options[reading]
local sharedHandIn
for _, candidate in ipairs(options) do
    if candidate.quest and candidate.quest.id == named.questID then sharedHandIn = candidate end
end
Check(sharedHandIn and sharedHandIn.text == "Mira Reed and I handed in “A Spare Lantern”.",
    "a peer's report establishes a joint hand-in without supplying the partner's NPC")
Check(sharedHandIn.sources[1]:find("Keeper Finch", 1, true), "the confirmed own recipient stays available in Details")
Eq(sharedHandIn.sourceClaims[1][1].arguments.npc, 115, "the separate detail is bound to the local NPC evidence")

T.Section("unrelated, canceled and stale interactions never name a quest recipient")
for id = 91004, 91015 do title[id] = "Another Errand " .. id end
Reward(91004, keeper)
mock.fire("QUEST_FINISHED")
Eq(HandIn(91004).handInNpcName, nil, "a canceled reward window supplies no name")
Reward(91005, keeper)
mock.fire("QUEST_DETAIL")
Eq(HandIn(91005).handInNpcName, nil, "opening another quest clears the previous reward dialog")
Reward(91006, keeper)
mock.SetUnit("questnpc", guard)
Eq(HandIn(91006).handInNpcName, nil, "a changed dialog unit invalidates the earlier observation")
Reward(91007, nil)
mock.SetUnit("npc", keeper)
Eq(HandIn(91007).handInNpcName, nil, "a generic interaction does not substitute for a missing quest NPC")
Reward(91008, { name = keeper.name, guid = mock.secret(keeper.guid), isPlayer = false })
Eq(HandIn(91008).handInNpcName, nil, "a restricted quest NPC cannot be attributed")
Reward(91009, keeper)
Eq(HandIn(91010).handInNpcName, nil, "a different quest cannot consume the observed NPC")
Eq(HandIn(91009).handInNpcName, nil, "the unrelated hand-in clears the former observation")
Reward(91011, keeper)
mock.now = mock.now + 121
Eq(HandIn(91011).handInNpcName, nil, "an old reward observation expires")
Reward(91012, keeper)
mock.fire("PLAYER_LEAVING_WORLD")
mock.fire("PLAYER_ENTERING_WORLD", false, true)
Eq(HandIn(91012).handInNpcName, nil, "a world boundary discards the old dialogue")
Reward(91013, keeper)
mock.fire("QUEST_ACCEPTED", 91013)
Eq(HandIn(91013).handInNpcName, nil, "a new cycle cannot inherit a previous dialogue")
Reward(91014, keeper)
GetQuestReward(1)
mock.SetUnit("questnpc", guard)
Eq(HandIn(91014).handInNpcName, nil, "a submission cannot override contradictory current NPC evidence")
Reward(91015, { name = { "Unknown" }, guid = keeper.guid, isPlayer = false })
Eq(HandIn(91015).handInNpcName, nil, "an unresolved placeholder is not printed as a name")

T.Section("offered and logged quest wording survives the hand-in")
local offered, logged = 92001, 92002
title[offered], title[logged] = "The Watch Supplies", "An Old Road"
dialogID = offered
_G.GetTitleText = function() return title[dialogID] end
_G.GetQuestText = function() return "The watch is low on rope.\n\nAsk the quartermaster on your return." end
_G.GetObjectiveText = function() return "Collect rope for the watch." end
mock.fire("QUEST_DETAIL")
local brief = ns.Journey.QuestBrief(journey, offered)
Check(brief and brief.description, "quest dialogue saves its readable description")
Eq(brief.description, GetQuestText(), "the paragraphs stay intact")
Eq(brief.summary, GetObjectiveText(), "the game objective summary is retained")
log.GetQuestObjectives = getmetatable(log).__index.GetQuestObjectives
Quest(offered, Objective(1, 4))
ns.Fire("SD_WORLD_SETTLED")
mock.fire("QUEST_ACCEPTED", offered)
local record = Recent(offered, "accepted")
Check(record, "the pictured History is backed by a normal acceptance")
mock.quests = {}
Check(HandIn(offered), "complete the quest through the normal hand-in event")
local reading = ns.UI.YourDiary.SubjectHistory.Reading(me, { kind = "quest", id = offered, cycle = record.cycle })
Check(reading and reading.questBrief, "the description and objectives are available after the quest leaves the log")
Eq(reading.questBrief.objectives[1].text, "Dry Rope", "objectives retain their wording without transient progress")
Eq(reading.questBrief.objectives[1].required, 4, "objectives retain the required quantity")

Quest(logged, Objective(0, 1, "Oil Lamp"))
Update()
_G.GetQuestLogQuestText = function() return "The oil lamp has gone missing.", mock.secret("Hidden objective summary") end
Eq(selectedQuest, nil, "recording active objectives does not select a log entry")
C_QuestLog.SetSelectedQuest(logged)
brief = ns.Journey.QuestBrief(journey, logged)
Eq(brief.description, "The oil lamp has gone missing.", "reading a selected active quest fills in its description")
Eq(brief.summary, nil, "restricted text remains unavailable")
Eq(brief.objectives[1].text, "Oil Lamp", "log-only quests keep the objectives collected by ID")
C_QuestLog.SetSelectedQuest(logged + 1)
Eq(ns.Journey.QuestBrief(journey, logged + 1), nil, "selection cannot attach the same text to a quest absent from the log")
ns.SaveDB()
local saved = ns.diaryShared and AdventurersDiaryDB.shared or AdventurersDiaryCharDB.data
local savedJourney = ns.HistoryStore.Home(saved, "journey").journey[me]
Eq(ns.Journey.QuestBrief(savedJourney, offered).description, GetQuestText(), "the normal save keeps the captured description")
Eq(ns.Journey.QuestBrief(savedJourney, offered).objectives[1].required, 4, "the normal save keeps the captured requirements")

T.Section("an outdoor death followed by confirmed recovery and continued quest work")
do
    local root = ((arg[0] or ""):match("^(.*)[/\\]") or "tests") .. "/.."
    local Trace = dofile(root .. "/Dev/Replay/Trace.lua")
    local Replay = dofile(root .. "/Dev/Replay/Replay.lua")
    local fixture = assert(io.open(root .. "/Dev/Replay/Examples/QuestReturn.sdr", "rb"))
    local input = fixture:read("*a"):gsub("\r\n", "\n")
    fixture:close()
    -- Move the return into the same sitting and let the reading settle.
    input = input:gsub("([ESQ]|)(%d+)", function(prefix, millis)
        local at = tonumber(millis)
        if at >= 79245000 and at <= 79310000 then return prefix .. (at - 79100000) end
    end):gsub("END|86400000", "END|4100000")
    local copied, claim = "After I was back on my feet, I finished the objectives for “Surveying the Ridge”.",
        "quest.finished-after-recovery"
    local function Play(trace) return Replay.Run(Trace.Parse(trace), root, root, mock) end
    local recovered = Play(input)
    local reading = Replay.Markdown(recovered)
    local died, finished = reading:find("I died", 1, true), reading:find(copied, 1, true)
    Check(died and finished and died < finished, "Copy tells the death before the confirmed recovery and same-quest work: " .. reading)
    local bound, observed = nil, {}
    for _, outing in ipairs(recovered.outings) do
        for _, block in ipairs(outing.evidence) do
            for _, fact in ipairs(block.claims) do
                if fact.predicate == claim and fact.bound then bound = true end
                observed[#observed + 1] = fact.predicate .. "=" .. tostring(fact.bound)
            end
        end
    end
    Check(bound, "the recovery sentence binds to retained evidence: " .. table.concat(observed, ", "))

    for _, variant in ipairs({
        { "E|100000|PLAYER_UNGHOST[^\n]+\n", "an unobserved recovery" },
        { "E|160000|QUEST_LOG_UPDATE[^\n]+\n", "no post-recovery baseline before the objective advances" },
        { "S|70000|1413|", "a death without a readable world map", "S|70000|~|" },
    }) do
        local changed, count = input:gsub(variant[1], variant[3] or "")
        Eq(count, 1, "the variant changes its exact observation")
        local result = Play(changed)
        local separate = Replay.Markdown(result)
        Check(not separate:find(copied, 1, true), variant[2] .. " cannot establish the continued work")
        Check(#result.deaths == 1 and separate:find("turned", 1, true),
            "the death record and confirmed quest turn-in remain independent")
    end
end

T.Section("fresh same-second attempt on the route")
do
    local diary = T.Boot()
    local route = diary.Journey.Begin(diary.ownGUID, mock.now, 10, mapID)
    mock.fire("QUEST_TURNED_IN", 90100, 500, 0)
    mock.fire("QUEST_ACCEPTED", 90100)
    mock.fire("QUEST_TURNED_IN", 90100, 500, 0)
    Eq(route.open.loose.questsOut, 2, "both attempts count even with the same ID, rewards and time")
end

T.Section("quiet and busy quest endings through dated Copy")
do
    local root = ((arg[0] or ""):match("^(.*)[/\\]") or "tests") .. "/.."
    local Copy = dofile(root .. "/tests/fixtures/WetlandsCopy.lua").Copy
    mock.Reset()
    local diary = T.Boot()
    local first = diary.DayStart(mock.now) + 10 * 3600
    local route = diary.Journey.Begin(diary.ownGUID, first, 10, mapID)
    local sittings = {}
    local function Outing(at, place)
        route.segments[#route.segments + 1] = {
            kind = "stop", from = at, to = at + 240, seconds = 240, mapID = mapID,
            subZone = place, x = 0.5, y = 0.5, r = 20, levelFrom = 10, levelTo = 10,
        }
        sittings[#sittings + 1] = { from = at, to = at + 240 }
    end
    local function Record(at, id, label, state, place, objective)
        diary.Journey.Append(route, "questEpisodes", {
            t = at, questID = id, cycle = id, title = label, state = state, subZone = place, objective = objective,
        }, { mapID = mapID, subZone = place, x = 0.5, y = 0.5 })
    end
    local quiet, busy, localHandIn, separated = first, first + 16 * T.DAY, first + 32 * T.DAY, first + 48 * T.DAY
    Outing(quiet, "Red Rocks")
    Record(quiet + 30, 92201, "Oil for the Lantern", "objectivesMet", "Red Rocks")
    Outing(busy, "Bloodhoof Village")
    Record(busy + 30, 92202, "The Miller’s Bag", "objectivesMet")
    Record(busy + 70, 92202, "The Miller’s Bag", "turnedIn")
    Record(busy + 110, 92203, "Rope for the Crossing", "objectivesMet")
    Outing(localHandIn, "Bloodhoof Village")
    Record(localHandIn + 30, 92205, "Tools for the Smith", "objectivesMet", "Bloodhoof Village")
    Record(localHandIn + 70, 92205, "Tools for the Smith", "turnedIn", "Bloodhoof Village")
    Outing(separated, "Camp Narache")
    Record(separated + 30, 92204, "News from the Ridge", "objectivesMet", "Red Rocks")
    Record(separated + 70, 92204, "News from the Ridge", "turnedIn", "Camp Narache")
    local hunt, finishHunt, unknownHunt = first + 64 * T.DAY, first + 64 * T.DAY + 300, first + 80 * T.DAY
    local function HuntCredit(at, id, index, label, place)
        diary.Journey.Append(route, "questObjectiveObservations", {
            questID = id, cycle = id, t = at, from = at - 8,
            changes = { { index = index, kind = "monster", key = label, from = 2, to = 3, need = 3,
                wasDone = false, done = true } },
        }, { mapID = mapID, subZone = place })
    end
    Outing(hunt, "Red Rocks")
    HuntCredit(hunt + 30, 92206, 1, "Flatland Cougar slain", "Red Rocks")
    Outing(finishHunt, "Camp Narache")
    HuntCredit(finishHunt + 40, 92206, 2, "Battleboar slain", "Camp Narache")
    Record(finishHunt + 40, 92206, "Tracks in the Grass", "objectivesMet", "Camp Narache")
    Outing(unknownHunt, "Red Rocks")
    HuntCredit(unknownHunt + 40, 92207, 1, "Unrecognisable objective", "Red Rocks")
    Record(unknownHunt + 40, 92207, "A Look at the Ridge", "objectivesMet", "Red Rocks")
    local progress, nextStop, crossed = first + 96 * T.DAY, first + 96 * T.DAY + 300, first + 112 * T.DAY
    local function PartialHunt(at, before, id, index, label, place, combat)
        diary.Journey.Append(route, "questObjectiveObservations", {
            questID = id, cycle = id, t = at, from = before,
            changes = { { index = index, kind = "monster", key = label, from = 0, to = 1, need = 3,
                wasDone = false, done = false, combat = combat } },
        }, { mapID = mapID, subZone = place })
    end
    Outing(progress, "Red Rocks")
    Record(progress + 30, 92208, "Keeping the Paths Clear", "progress", "Red Rocks", { index = 1, from = 0, to = 1, need = 3 })
    PartialHunt(progress + 30, progress - 5, 92208, 1, "Plainstrider slain", "Red Rocks")
    PartialHunt(progress + 45, progress + 30, 92208, 2, "Battleboar slain", "Red Rocks")
    PartialHunt(progress + 60, progress + 45, 92208, 3, "Flatland Cougar slain", "Red Rocks")
    PartialHunt(progress + 80, progress + 60, 92208, 4, "Swoop slain", "Red Rocks", { own = 0, party = 1 })
    Outing(nextStop, "Camp Narache")
    PartialHunt(nextStop + 30, nextStop + 15, 92208, 5, "Prairie Wolf slain", "Camp Narache")
    Outing(crossed, "Red Rocks")
    Record(crossed + 30, 92209, "A Trail in the Grass", "progress", "Red Rocks", { index = 1, from = 0, to = 1, need = 3 })
    PartialHunt(crossed + 30, crossed - 5, 92209, 1, "Ridge scouts slain", "Red Rocks")
    local collection = first + 128 * T.DAY
    local function ItemCredit(at, before, id, cycle, label, from, to, index)
        diary.Journey.Append(route, "questObjectiveObservations", {
            questID = id, cycle = cycle, t = at, from = before,
            changes = { { index = index or 1, kind = "item", key = label, from = from, to = to, need = 8,
                wasDone = false, done = to == 8 } },
        }, { mapID = mapID, subZone = "Red Rocks" })
    end
    Outing(collection, "Red Rocks")
    Record(collection + 35, 92210, "Supplies for the Crossing", "progress", "Red Rocks",
        { index = 1, from = 0, to = 1, need = 8 })
    ItemCredit(collection + 35, collection - 5, 92210, 92210, "Gnoll Paw", 0, 1)
    ItemCredit(collection + 55, collection + 35, 92210, 92210, "Gnoll Paw", 1, 2)
    ItemCredit(collection + 75, collection + 55, 92210, 92210, "Gnoll Paw", 2, 3)
    ItemCredit(collection + 85, collection + 75, 92210, 92010, "Borrowed Satchel", 0, 1)
    ItemCredit(collection + 95, collection + 85, 92210, 92210, "Gnoll Paw", 3, 0)
    ItemCredit(collection + 105, collection + 95, 92210, 92210, "Copper Nail", 0, 1, 2)
    local unnamed, crossing, subgoal = first + 144 * T.DAY, first + 160 * T.DAY, first + 176 * T.DAY
    Outing(unnamed, "Red Rocks")
    Record(unnamed + 30, 92211, "Tools for the Ferry", "progress", "Red Rocks", { index = 1, from = 0, to = 1, need = 8 })
    ItemCredit(unnamed + 30, unnamed + 15, 92211, 92211, "", 0, 1)
    Outing(crossing, "Red Rocks")
    Record(crossing + 30, 92212, "Kit for the Ferry", "progress", "Red Rocks", { index = 1, from = 0, to = 1, need = 8 })
    ItemCredit(crossing + 30, crossing - 5, 92212, 92212, "Copper Nail", 0, 1)
    Outing(subgoal, "Red Rocks")
    Record(subgoal + 30, 92213, "Mending the Ferry", "progress", "Red Rocks", { index = 1, from = 7, to = 8, need = 8 })
    ItemCredit(subgoal + 30, subgoal + 15, 92213, 92213, "Copper Nail", 7, 8)
    local ore = first + 192 * T.DAY
    Outing(ore, "Red Rocks")
    Record(ore + 30, 92214, "Ore for the Ferry", "progress", "Red Rocks", { index = 1, from = 0, to = 1, need = 8 })
    ItemCredit(ore + 30, ore + 15, 92214, 92214, "Copper Ore", 0, 1)
    Record(ore + 75, 92214, "Ore for the Ferry", "unknown", "Red Rocks")
    route.sittings = diary.Sittings.Lines(sittings)
    mock.now = ore + 245
    diary.Journey.Touch()

    local function ReadingContains(reading, words, why)
        Check(reading:find(words, 1, true), why .. ": " .. reading)
    end
    local ready = Copy(diary, quiet, false)
    ReadingContains(ready, "At Red Rocks, I was ready to turn in “Oil for the Lantern”.",
        "with objectives met and no hand-in, Copy ends on readiness at the recorded place")
    Check(not ready:find("I turned", 1, true), "readiness does not claim delivery")
    local delivered = Copy(diary, busy, false)
    local doneAt = delivered:find("I finished the work for “The Miller’s Bag” and turned it in.", 1, true)
    local openAt = delivered:find("I was ready to turn in “Rope for the Crossing”.", 1, true)
    Check(doneAt and openAt and doneAt < openAt,
        "the earlier completed quest and later open quest keep different endings in order: " .. delivered)
    ReadingContains(Copy(diary, localHandIn, false),
        "At Bloodhoof Village, I finished the work for “Tools for the Smith” and turned it in.",
        "the shared landmark can lead when both actions happened there")
    local contrast = Copy(diary, separated, false)
    ReadingContains(contrast, "I finished the work for “News from the Ridge” at Red Rocks. I turned it in at Camp Narache.",
        "different recorded places keep the work and delivery distinct")
    local huntReading = Copy(diary, finishHunt, false)
    ReadingContains(huntReading, "At Camp Narache, I finished hunting Battleboars for “Tracks in the Grass”.",
        "the last recorded deed can carry the completion before a hand-in")
    Check(not huntReading:find("Flatland Cougar", 1, true), "earlier credit at another stop is not moved to the finish")
    ReadingContains(Copy(diary, unknownHunt, false), "At Red Rocks, I was ready to turn in “A Look at the Ridge”.",
        "a label the client’s kill template cannot identify leaves the recorded outcome")
    local progressReading = Copy(diary, progress, false)
    ReadingContains(progressReading, "At Red Rocks, I hunted Battleboars and Flatland Cougars for “Keeping the Paths Clear”.",
        "unfinished hunting carries the observed activity at the stop")
    Check(not progressReading:find("Plainstrider", 1, true) and not progressReading:find("Prairie Wolf", 1, true)
        and not progressReading:find("Swoop", 1, true),
        "the personal hunt keeps out credit crossing the arrival, at the next stop, or attributed solely to the party")
    local unplaced = Copy(diary, crossed, false)
    ReadingContains(unplaced, "I hunted Ridge scouts for “A Trail in the Grass”.", "exact quest progress can name the target without a place")
    Check(not unplaced:find("At Red Rocks, I hunted", 1, true), "a reading across the arrival cannot establish where the hunt happened")
    local collected = Copy(diary, collection, false)
    ReadingContains(collected, "At Red Rocks, I had some of the Gnoll Paws I needed for “Supplies for the Crossing”.",
        "repeated partial item credit names the objective once after comparable reads within the stop")
    Check(not collected:find("Borrowed Satchel", 1, true) and not collected:find("last", 1, true),
        "another attempt and an unfinished objective cannot supply a last item")
    Eq(select(2, collected:gsub("Gnoll Paws", "")), 1, "routine increments do not repeat collection prose")
    Check(not collected:find("Copper Nails", 1, true), "the earlier paws and later nails were never held together")
    ReadingContains(Copy(diary, unnamed, false), "I made progress on “Tools for the Ferry” at Red Rocks.",
        "an unnamed objective leaves generic progress")
    local crossedItem = Copy(diary, crossing, false)
    ReadingContains(crossedItem, "I had some of the Copper Nails I needed for “Kit for the Ferry”.",
        "a count change spanning arrival can name the collection without placing it")
    Check(not crossedItem:find("At Red Rocks, I had", 1, true), "reading across arrival supplies no collection place")
    local completedSubgoal = Copy(diary, subgoal, false)
    ReadingContains(completedSubgoal, "I made progress on “Mending the Ferry” at Red Rocks.",
        "one finished objective does not establish a partial collection or completed quest")
    Check(not completedSubgoal:find("last", 1, true) and not completedSubgoal:find("ready", 1, true),
        "a partially finished quest cannot claim readiness or the last quest item")
    ReadingContains(Copy(diary, ore, false), "At Red Rocks, I had some of the Copper Ore I needed for “Ore for the Ferry”.",
        "a single unit of a mass-noun item remains a partial collection when the quest leaves the log")
end
