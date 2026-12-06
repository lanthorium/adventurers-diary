local T = ...
local ns = T.Boot()
local Check, Eq = T.Check, T.Eq
local owner, clock = ns.ownGUID, T.mock
local start = ns.DayStart(clock.now) - 22 * T.DAY + 12 * 3600
local later = start + 16 * T.DAY
local Diary = ns.UI.YourDiary
local function Read(fragment)
    for _, item in ipairs(ns.UI.JourneyPage().items) do
        if item.text and item.text:find(fragment, 1, true) then return item end
    end
end

T.Section("dated chapters when the personal route is empty")
local api = { apiVersion = 4 }
function api:ChapterOf(id)
    if id == 701 or id == 702 then return "The Lantern Trail", id - 700, self.lanternSteps or 2, nil, "lanterns" end
    if id >= 710 and id <= 712 then return "The Marsh Patrol", id - 709, 3, nil, "patrol" end
    if id == 704 then return "The Spare Lantern", 2, 2, nil, "spare-lantern" end
end
local prerequisites = { [702] = { 701 } }
local questie = {
    RequireContract = function(version) return version == 3 end,
    Quest = { Get = function(id, field)
        if field == "preQuestSingle" then return prerequisites[id] end
    end },
}
_G.LibQuestieDB = questie
_G.LibStub = { GetLibrary = function(_, name) if name == "Chronicle-1.0" then return api end end }
C_AddOns.IsAddOnLoaded = function(name) return name == "ForeverChronicle" end
_G.ChronicleDB = { version = 1, quests = {
    [179] = { id = 179, title = "A Wolf Hunt" },
    [3364] = { id = 3364, title = "A Hot Delivery" },
    [94375] = { id = 94375, title = "The Quartz" },
    [701] = { id = 701, title = "A Missing Lantern" },
    [702] = { id = 702, title = "The Lantern Returned" },
    [703] = { id = 703, title = "An Undated Errand" },
} }
_G.ChronicleCharDB = {
    done = { [179] = true, [3364] = true, [94375] = true, [701] = true, [702] = true, [703] = true },
    journal = {
        { id = 179, t = start },
        { id = 3364, t = start + 30 },
        { id = 94375, t = start + 60 },
        { id = 701, t = start + 120 },
        { id = 702, t = later },
        { id = 703 },
    },
    areaSeen = { ["area:The Hills:Fir Hollow"] = start + 150 },
}

ns.UI.ShowJournal(nil, "journey")
Check(Diary.OpenOutingAt(start + 60), "Chronicle alone makes a chapter reachable")
Check(Read("I turned in “A Missing Lantern”."), "a verifiable link gives an arbitrary quest a place in the account")
Check(not Read("five minutes") and not Read("rough quartz"),
    "quest IDs alone supply no unobserved objectives or named characters")
local showDetails = Read("Notes and details")
Check(showDetails, "the combined story offers source details")
showDetails.action()
local recorded = Read("A Missing Lantern at " .. ns.UI.Format.Clock(start + 120))
Check(recorded and recorded.expandedDetail, "the hand-in detail keeps its title and recorded time")
Check(not Read("ForeverChronicle"), "imported diary details leave the recording software out of the wording")
Read("Hide details").action()
Check(not Read("An Undated Errand"), "undated quests do not enter the chapter")
local page = ns.UI.JourneyPage()
local found = ns.JournalMemories.Find(page.recap, owner, "Fir Hollow", clock.now)
Eq(found[1] and found[1].at, start + 150, "recorded subzone is searchable at its real date")
local entry, index = Diary.OutingAt(start + 60)
local outing = entry.outings[index]
local oldRef = outing.ref
Check(ns.JournalMemories.SetOutingNote(owner, entry.day, outing.from, "That errand made the day.", oldRef),
    "the historical chapter accepts an authored memory")
ChronicleCharDB.areaSeen["area:The Hills:Creek Bend"] = start - 60
ns.Touch()
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(start + 60), "the historical outing is still reachable when earlier evidence appears")
local sameEntry, sameIndex = Diary.OutingByRef(oldRef)
Check(sameEntry and ns.JournalMemories.OutingAttachments(owner, sameEntry, sameIndex)[1].memory,
    "the earlier source reference brings its existing memory to the refreshed chapter")
Check(Diary.OpenOutingAt(later), "the later chapter is reachable by its date")
local conversation = Read("The Lantern Returned")
Check(conversation and conversation.text == "After “A Missing Lantern”, I turned in “The Lantern Returned”.",
    "the sole hand-in follows its uniquely dated prerequisite")
Check(Read("Read the earlier chapter"), "the original dated event remains reachable")
Read("Notes and details").action()
Check(Read("A Missing Lantern at"), "expanded Details keeps the dated earlier hand-in")
Read("Hide details").action()

T.Section("a verified prerequisite stays in Copy details when another undertaking leads")
local handIns = ChronicleCharDB.journal
local originalCount = #handIns
for _, step in ipairs({
    { 704, later + 120, "A Spare Lantern" },
    { 710, later - 2 * T.DAY, "Watch the Reed Beds" },
    { 711, later + 90, "Report to the Patrol" },
    { 731, later + 30, "The Beacon" },
    { 732, later + 60, "The Beacon" },
}) do
    local id, at, title = unpack(step)
    ChronicleDB.quests[id], ChronicleCharDB.done[id] = { id = id, title = title }, true
    handIns[#handIns + 1] = { id = id, t = at }
end
prerequisites[732] = { 731 }
prerequisites[704] = { 701 }
ns.Touch()
local CopyOuting = dofile("tests/fixtures/WetlandsCopy.lua").Copy
local main, details = CopyOuting(ns, later, false), CopyOuting(ns, later, true)
Check(main:find("I worked through part of “The Beacon”.", 1, true), "the longer undertaking leads the outing")
Check(not main:find("A Missing Lantern", 1, true) and not main:find("I’d also handed in", 1, true),
    "the earlier prerequisite does not add a sentence to the prose")
local _, references = details:gsub("A Missing Lantern at", "")
Eq(references, 1, "expanded Copy keeps one dated reference to the verified prerequisite")
Check(details:find("The Lantern Returned at", 1, true) and details:find("A Spare Lantern at", 1, true)
    and details:find("Report to the Patrol at", 1, true)
    and not details:find("Watch the Reed Beds at", 1, true),
    "current hand-ins keep their receipts and a merely adjacent index step does not become a prerequisite")
for i = #handIns, originalCount + 1, -1 do
    local id = handIns[i].id
    ChronicleDB.quests[id], ChronicleCharDB.done[id], handIns[i] = nil, nil, nil
end
prerequisites[732], prerequisites[704] = nil, nil
Read("Hide details").action()

local journey = ns.Journey.Mine() or ns.Journey.Begin(owner, later, 12, 1412)
ns.Journey.Append(journey, "questEpisodes",
    { t = later, questID = 702, title = "The Lantern Returned", state = "turnedIn", cycle = 42 },
    { mapID = 1412, x = 0.5, y = 0.5 })
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(later), "a local turn-in still opens the later chapter")
Check(Read("A Missing Lantern") and Read("The Lantern Returned") and Read("Read the earlier chapter"),
    "a turn-in recorded in both journals keeps the earlier chapter link")
for _, item in ipairs(ns.UI.JourneyPage().items) do
    Check(item.readBlock ~= "chapter-dates", "a reference to an earlier quest does not change the outing's date heading")
end

T.Section("two dated steps with the same title give the hand-in a history")
ChronicleDB.quests[701].title = "The Lantern Returned"
ChronicleCharDB.journal[4].t = later - 8 * T.DAY
local history = ns.ChronicleBridge.History(owner)
local latest = history.dated[#history.dated]
local witness = T.F.FRIEND.guid
ns.Characters.Observe(witness, { first = "Bram", surname = "Redfen" })
local turnIn = { t = later, questID = 702, participants = { [witness] = "nearby" } }
local scope = ns.JourneyRecap.Gather(journey, later - 20, later + 10, ns.JourneyRecap.Context(owner), nil, true)
scope.kind, scope.chronicleHistory, scope.chronicle, scope.partyTurnIns = "day", history, { latest }, { turnIn }
table.insert(scope.questEpisodes, 1, { t = later - 10, questID = 702, state = "objectivesMet",
    title = "The Lantern Returned", cycle = 42 })
local words = ns.UI.JourneyText
local function QuestPassage()
    local plan = words.PlanOuting(scope, journey)
    local reading = words.OutingStory(scope, later + 10, {}, plan)
    return table.concat(reading.lines, " "), table.concat(reading.stories[#reading.stories].sources or {}, " ")
end
local passage, handInDetails = QuestPassage()
Check(passage:find("I turned it in. I’d handed in the previous part eight days earlier.", 1, true),
    "the dated earlier step survives composition")
Check(handInDetails:find("Bram Redfen was nearby for the hand-in of “The Lantern Returned”.", 1, true),
    "the nearby companion stays in the hand-in details")
local _, mentions = passage:gsub("The Lantern Returned", "")
Eq(mentions, 1, "the two steps share their title once")
turnIn.t = turnIn.t - 1
local _, otherDetails = QuestPassage()
Check(not otherDetails:find("Bram", 1, true), "a different turn-in time cannot supply a witness")

T.Section("consecutive turn-ins share their recorded stop even when one has an earlier chapter")
local lanternHandIn = scope.questEpisodes[2]
local originalSubZone = lanternHandIn.subZone
api.lanternSteps = 3
lanternHandIn.subZone = "Red Rocks"
turnIn.t = later
scope.questEpisodes[3] = { t = later + 6, questID = 705, state = "turnedIn",
    title = "Roadside Supplies", cycle = 43, mapID = lanternHandIn.mapID, subZone = lanternHandIn.subZone }
scope.partyTurnIns[2] = { t = later + 6, questID = 705, participants = { [witness] = "nearby" } }
ns.ChapterEvidence.Append(journey, { t = later - 1, questID = 702, cycle = 42, kind = "partyQuest",
    state = "held", title = "The Lantern Returned", nearby = true, guid = witness },
    { mapID = lanternHandIn.mapID, subZone = lanternHandIn.subZone })
local batch, batchDetails = QuestPassage()
Check(batch:find("I turned in “The Lantern Returned” and “Roadside Supplies” at Red Rocks.", 1, true),
    "one sentence gives both outcomes and their shared landmark in order: " .. batch)
Check(batch:find("I’d handed in the previous part of “The Lantern Returned” eight days earlier.", 1, true),
    "the lookback identifies which quest it belongs to")
Check(batchDetails:find("Bram Redfen was nearby for the hand-in of “Roadside Supplies”.", 1, true),
    "grouping keeps the per-quest Details")
scope.partyTurnIns = { scope.partyTurnIns[2] }
local distinct = QuestPassage()
Check(distinct:find("Bram Redfen had the same quest.", 1, true)
    and not distinct:find("“The Lantern Returned” and “Roadside Supplies”", 1, true),
    "a companion fact told in the main story keeps its own hand-in")
lanternHandIn.subZone = originalSubZone
api.lanternSteps = nil

T.Section("two clocks can record the same hand-in a second apart")
local function SharedTurnIn(at, questID, otherAt)
    local account = ns.JourneyRecap.Gather(journey, later - 15, later + 15, ns.JourneyRecap.Context(owner), nil, true)
    account.kind, account.chronicleHistory = "day", nil
    account.chronicle = { { t = at, questID = questID, kind = "quest",
        state = "turnedIn", id = "quest:chronicle-fixture", title = "The Lantern Returned" } }
    if otherAt then
        account.chronicle[2] = { t = otherAt, questID = questID, kind = "quest",
            state = "turnedIn", id = "quest:chronicle-other", title = "The Lantern Returned" }
    end
    account.partyTurnIns = { { t = later, questID = 702, participants = { [witness] = "nearby" } } }
    local plan = words.PlanOuting(account, journey)
    return table.concat(words.OutingStory(account, later + 15, {}, plan).lines, " "), plan.options[account]
end
for _, offset in ipairs({ -3, -1, 0, 1, 3 }) do
    local reading, options = SharedTurnIn(later + offset, 702)
    local _, count = reading:gsub("turned in", "")
    Eq(count, 1, "both clocks describe a single turn-in at offset " .. offset)
    Check(not reading:find("Bram Redfen", 1, true), "the witness stays out of the main reading")
    local handIn
    for _, option in ipairs(options) do if option.id == "quest:702:42" then handIn = option; break end end
    Check(handIn and table.concat(handIn.sources or {}, " "):find("Bram Redfen was nearby", 1, true),
        "the native observation supplies the witness in Details")
end
for _, example in ipairs({ { later + 4, 702 }, { later + 1, 703 }, { later + 1, 702, later } }) do
    local _, options = SharedTurnIn(unpack(example))
    local imported
    for _, option in ipairs(options) do if option.id == "quest:chronicle-fixture" then imported = option; break end end
    Check(imported, "a distinct step or cycle remains independently readable")
end

T.Section("an earlier hand-in can be a prerequisite or a related quest")
local patrol = later + 5 * T.DAY
for index, title in ipairs({ "The Marsh Patrol", "The Missing Scouts", "The Marsh Patrol" }) do
    local id = 709 + index
    ChronicleDB.quests[id] = { id = id, title = title }
    ChronicleCharDB.done[id] = true
    ChronicleCharDB.journal[#ChronicleCharDB.journal + 1] = { id = id, t = patrol + (index - 3) * 4 * T.DAY }
end
ns.Journey.Append(journey, "questEpisodes", { t = patrol, questID = 712, title = "The Marsh Patrol",
    state = "turnedIn", cycle = 43, handInNpcID = 717, handInNpcName = "Captain Alder",
    mapID = 1412, subZone = "Red Rocks" },
    { mapID = 1412, x = 0.5, y = 0.5 })
local function ReadPatrol()
    ns.Touch()
    ns.UI.RefreshJourneyPage(false)
    Check(Diary.OpenOutingAt(patrol), "the final patrol hand-in opens")
end
local related = "I’d also handed in “The Missing Scouts” four days earlier."
local direct = "I’d handed in the previous part eight days earlier."
_G.LibQuestieDB = nil
ReadPatrol()
local patrolLines = {}
for _, item in ipairs(ns.UI.JourneyPage().items) do
    if item.text then patrolLines[#patrolLines + 1] = item.text end
end
Check(Read(related), "an adjacent parallel quest remains an earlier hand-in without QuestieDB: "
    .. table.concat(patrolLines, " / "))
Check(Read("I handed in “The Marsh Patrol” to Captain Alder at Red Rocks. " .. related),
    "the callback follows the named hand-in")
local earlierLink = Read("Read the earlier chapter")
Check(earlierLink and earlierLink.action, "the related hand-in still has a diary link")
earlierLink.action()
Check(Read("I turned in “The Missing Scouts”."), "the link opens the related hand-in")
_G.LibQuestieDB = questie
prerequisites[712] = { 710 }
ReadPatrol()
Check(Read(direct) and not Read(related), "the recorded prerequisite takes precedence over the adjacent quest")
local copyPage = ns.UI.JourneyPage()
local copy = assert(Diary.OutingCopyItem(copyPage, copyPage.recap.entries[copyPage.open]))
local showPopup = StaticPopup_Show
StaticPopup_Show = function(...)
    local popup = showPopup(...)
    popup.EditBox = CreateFrame("EditBox")
    return popup
end
copy.action()
StaticPopup_Show = showPopup
Check(clock.popups[#clock.popups].EditBox:GetText():find(direct, 1, true),
    "the confirmed previous part also appears in Copy")
prerequisites[712] = { 710, 711 }
ReadPatrol()
Check(Read(related), "alternative prerequisites leave the neutral chapter callback in place")
prerequisites[712] = { 713 }
ReadPatrol()
Check(Read(related), "an unrecorded prerequisite leaves the neutral chapter callback in place")
ChronicleDB.quests[711].title = "The Marsh Patrol"
ReadPatrol()
Check(Read("I’d handed in another quest by that name four days earlier."),
    "sharing a title without a confirmed prerequisite keeps the earlier hand-in in the story")

ns.SetSetting("useChronicle", false)
Check(not Diary.OutingAt(start + 60), "turning off historical reading removes the sourced chapter")
ns.SetSetting("useChronicle", true)
Check(Diary.OpenOutingAt(start + 60), "turning it back on recovers the chapter")

T.Section("a character's archived Chronicle dates read alongside its current history")
local early = start - 4 * T.DAY
local longBook = ("An Old Letter "):rep(17) .. "OK"
ns.db.chronicleArchive = { [owner] = {
    version = 1,
    journal = {
        { id = 701, t = early, title = "An Earlier Lantern", zone = "The Hills" },
        { id = 179, t = start, title = "A duplicate turn-in" },
        { id = 799, title = "No Date" },
        { id = 703, t = early - 60, title = "An Undated Errand" },
        { id = 704, t = early - 40, title = "The Threshold" },
    },
    areaSeen = { ["area:The Hills:Fir Hollow"] = early - 55, ["area:The Hills:Creek Bend"] = start - 60 },
    library = { ["A weathered book"] = early - 30, [longBook] = early - 25 },
    tales = { ["The Hills:2"] = early - 15 },
    levelEstimates = {
        { from = early - 120, to = early - 40, low = 1, high = 3 },
        { from = early - 40, to = early + 120, low = 3, high = 5 },
        { from = start, to = later + 10, low = 5, high = 12 },
    },
} }
ns.Touch()
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(early), "older Chronicle evidence opens in the normal Date reader")
Check(Read("Level 1–5"), "Date reading labels the full range of overlapping estimates")
local estimatedPage = ns.UI.JourneyPage()
local beforeToggle = estimatedPage.recap.entries[estimatedPage.open]
local beforeRef = ns.JourneyDays.OutingRef(beforeToggle.outings[estimatedPage.piece])
Diary.ToggleOrder()
local estimatedEntry = estimatedPage.recap.entries[estimatedPage.open]
Check(not estimatedPage.daily and estimatedEntry.day == beforeToggle.day,
    "switching to Level keeps the early date open in the Level reader")
local firstStage, secondStage = estimatedPage.recap.entries[1], estimatedPage.recap.entries[2]
Eq(firstStage.estimateHigh, 3, "the opening day's first estimate becomes a separate stage")
Eq(secondStage.estimateLow, 3, "the next stage reuses the saved level range")
Eq(estimatedEntry, secondStage, "opening a later hand-in selects the stage containing it")
Diary.OpenLevel(1)
local firstDetails = Read("Notes and details") or Read("Show details")
if firstDetails then firstDetails.action() end
Check(not Read("The Threshold") and not Read("An Earlier Lantern"), "the first stage excludes turn-ins at or after its boundary")
Check(Diary.TurnChapter(1) and estimatedPage.recap.entries[estimatedPage.open] == secondStage,
    "turning forward opens the next same-day stage")
local secondDetails = Read("Notes and details") or Read("Show details")
if secondDetails then secondDetails.action() end
Check(Read("The Threshold"), "the transition hand-in belongs to the stage that starts at its timestamp")
Eq(ns.JourneyDays.OutingRef(estimatedEntry.outings[estimatedPage.piece]), beforeRef,
    "the early chapter is the same reading in both orders")
local estimatedRubric = estimatedPage.items[estimatedPage.rubrics[estimatedPage.open]]
Check(estimatedRubric.title:lower():find("level ", 1, true) and estimatedRubric.aside,
    "the Level rubric labels the estimate and distinguishes its date")
Check(Read("An Earlier Lantern") or Read("The Hills"), "Level view renders the archived chapter's reading")
Check(Diary.OpenOutingAt(early) and not estimatedPage.daily, "opening an archived reading from Level stays in Level order")
ns.Touch()
ns.UI.RefreshJourneyPage(false)
Check(not estimatedPage.daily and estimatedPage.recap.entries[estimatedPage.open].stageAt == secondStage.stageAt,
    "an update keeps the same estimated date in Level order")
local firstRecorded = 1
while estimatedPage.recap.entries[firstRecorded].kind == "day" do firstRecorded = firstRecorded + 1 end
Check(firstRecorded > 1, "archived dates precede recorded entries")
local lastEstimate = estimatedPage.recap.entries[firstRecorded - 1]
Diary.OpenChapter(firstRecorded - 1, #lastEstimate.outings)
Check(Diary.TurnChapter(1) and estimatedPage.recap.entries[estimatedPage.open].kind == "level",
    "turning forward from the last estimate opens the first recorded level")
Diary.OpenLevel(estimatedEntry.index)
Diary.ToggleOrder()
Check(estimatedPage.daily and estimatedPage.recap.entries[estimatedPage.open].day == beforeToggle.day,
    "the early reading can switch back to Date view")
Diary.ToggleOrder()
Eq(estimatedPage.recap.entries[estimatedPage.open].stageAt, secondStage.stageAt, "returning from Date keeps the same stage")
ns.SetSetting("useChronicle", false)
Check(not estimatedPage.daily and not estimatedPage.recap.estimatedDates, "disabling Chronicle removes estimates from Level")
ns.SetSetting("useChronicle", true)
Check(estimatedPage.recap.estimatedDates ~= nil, "turning Chronicle on restores Level estimates")
Check(Diary.OpenOutingAt(later) and not Read("Level ≤"), "recorded routes do not show reconstructed levels")
Check(Diary.OpenOutingAt(early), "the pre-route reading remains available")
local archiveHistory = ns.ChronicleBridge.History(owner)
local earliestByTitle, counts = {}, {}
for _, fact in ipairs(archiveHistory.dated) do
    counts[fact.title] = (counts[fact.title] or 0) + 1
    earliestByTitle[fact.title] = earliestByTitle[fact.title] or fact
end
Eq(counts["Fir Hollow"], 2, "the older visit and the current visit keep their own dates")
Eq(earliestByTitle["Fir Hollow"].t, early - 55, "the archived visit keeps its timestamp")
Eq(counts["Creek Bend"], 1, "an identical archived visit is shown once")
Check(earliestByTitle["A Wolf Hunt"] and not earliestByTitle["A duplicate turn-in"],
    "an identical archived quest hand-in keeps the current record")
Check(earliestByTitle["An Earlier Lantern"] and earliestByTitle["An Undated Errand"] and not earliestByTitle["No Date"],
    "the archive supplies its own quest titles and requires a date")
for _, fact in ipairs(archiveHistory.undated) do
    Check(fact.kind ~= "quest" or fact.questID ~= 703, "a quest with a recovered date loses its undated fallback")
end
Check(earliestByTitle["A weathered book"] and earliestByTitle["The Hills"], "the older books and tales keep their dates")
local longRef = earliestByTitle[longBook].id
Eq(ns.JournalMemories.OutingRowRef(early - 25, longRef), longRef, "a long archived title still has a durable reference")
local matches = ns.JournalMemories.Find(ns.UI.JourneyPage().recap, owner, "An Undated Errand", clock.now)
Eq(matches[1] and matches[1].at, early - 60, "the archived quest is searchable at its recorded time")
Check(not ns.ChronicleBridge.History(T.F.FRIEND.guid), "another character cannot see the archive")
local isLoaded = C_AddOns.IsAddOnLoaded
C_AddOns.IsAddOnLoaded = function() return false end
Check(ns.ChronicleBridge.Available() and ns.ChronicleBridge.HasHistory(owner), "archived dates work without the live source")
ns.SetSetting("useChronicle", false)
Check(not Diary.OutingAt(early), "the Chronicle setting also controls archived history")
ns.SetSetting("useChronicle", true)
Check(Diary.OpenOutingAt(early), "archived dates return when re-enabled")
C_AddOns.IsAddOnLoaded = isLoaded

T.Section("calculated individual levels can split a later archived day")
ns.db.chronicleArchive[owner].levelEstimates = {
    { from = early - 120, to = early + 120, low = 1, high = 1 },
    { from = start - 300, to = start + 40, low = 4, high = 4 },
    { from = start + 40, to = start + 4 * T.DAY, low = 5, high = 5 },
}
ns.Touch()
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(start + 60), "later archived hand-in opens in Date")
Diary.ToggleOrder()
local individual = estimatedPage.recap.entries[estimatedPage.open]
Check(not estimatedPage.daily and individual.stageAt == start + 40 and individual.estimateLow == 5
    and individual.estimateHigh == 5, "Level opens the calculated stage for the later hand-in")
local previous = estimatedPage.recap.entries[estimatedPage.open - 1]
Check(previous.day == individual.day and previous.estimateLow == 4 and previous.estimateHigh == 4,
    "the preceding calculated level has its own stage on the same later date")
local label = estimatedPage.items[estimatedPage.rubrics[estimatedPage.open]].title
Check(label:lower():find("level ~5", 1, true), "the single-level rubric still says estimated")

T.Section("a full Level ledger leaves space for the chapter turns")
for level = 13, 36 do
    ns.Journey.Level(journey, level, later + (level - 12) * 60, { mapID = 1412 })
end
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(start + 60), "the estimated chapter remains reachable after more recorded levels")
if estimatedPage.daily then Diary.ToggleOrder() end
Check(not estimatedPage.daily and estimatedPage.turnRule:IsShown(), "the Level ledger has a visible chapter footer")
local ledger = estimatedPage.entries
local function TopInset(frame)
    local args = frame.recorded.points[1].args
    return -(args[4] or args[2])
end
ledger:Reveal(#estimatedPage.items)
Check(ledger.bar:IsShown() and not ledger.smooth, "the fixture fills a row-scrolled ledger")
local ruleTop = TopInset(estimatedPage.turnRule)
Check(TopInset(ledger) + ledger:GetHeight() < ruleTop, "the ledger viewport clears the footer rule")
local lastRow = ledger:RowOf(#estimatedPage.items)
Check(lastRow and TopInset(ledger) + TopInset(lastRow) + lastRow:GetHeight() < ruleTop,
    "the final level stays fully visible above the footer when scrolled into view")

ns.WipeData()
Check(not Diary.OutingAt(start + 60), "a full diary reset does not bring in erased history again")
Check(not ns.db.chronicleArchive and not Diary.OutingAt(early), "a full diary reset also removes the archive")

T.Section("a passive opening and a decisive match action")
local text = ns.UI.JourneyText
local glimpse = { from = start, to = start + 100, kind = "day", chronicle = {
    { id = "book:1", t = start + 20, kind = "book", title = "A Farmer’s Ledger" },
} }
local account = text.PlanOuting(glimpse)
Eq(account.episodes[glimpse], nil, "opening a book does not become the headline")
Eq(account.options[glimpse][1].id, "book:1", "the dated source can still be deliberately read")

local matches = ns.Matches
local match = matches.New({ map = 489, startedAt = start + 20, t0 = 0, faction = 0, state = "complete" })
local opponent = matches.Ref(match, "Faron Whiteford")
matches.Flag(match, start + 21, "p", 0, opponent)
matches.Flag(match, start + 25, "r", 0, "0")
matches.Flag(match, start + 26, "p", 1, "0")
matches.Flag(match, start + 30, "c", 1, "0")
matches.Complete(match, 0, 20, start + 40)
local game = { from = start, to = start + 100, kind = "day", battlegrounds = {
    { matches = { match } },
} }
account = text.PlanOuting(game)
Eq(account.episodes[game].text,
    "I brought our flag back, then carried theirs home. My side won the match.",
    "a return and capture from a real match container are written in order")

T.Section("a dungeon wipe and retry make one outing story")
local run = { from = start, to = start + 100, kind = "day", runs = { {
    id = 61, me = owner, startedAt = start, endedAt = start + 60,
    pulls = {
        { id = 801, name = "The Gatekeeper", start = start + 15, stop = start + 30, outcome = "failure", groupDown = true },
        { id = 801, name = "The Gatekeeper", start = start + 35, stop = start + 45, outcome = "success" },
    },
} } }
account = text.PlanOuting(run)
Eq(#account.stories[run], 1, "the two attempts produce one story")
Eq(account.episodes[run].text, "My whole group was dead when the fight with The Gatekeeper ended. The encounter ended in victory on a later attempt.",
    "the episode preserves both the group's wipe and the verified victory")

T.Section("archived hand-ins can continue the search for Westfall’s poison")
local function WestfallFact(id, at, title)
    return { kind = "quest", state = "turnedIn", questID = id, t = at, title = title, zone = "Westfall",
        id = "chronicle:quest:" .. id .. ":" .. at }
end
local wells = WestfallFact(92742, start, "Testing the Wells")
local mines = WestfallFact(92745, start + 60, "The State of the Mines")
local moonbrook = WestfallFact(92747, start + T.DAY, "Moonbrook Espionage")
local parallel = WestfallFact(92746, moonbrook.t - 30, "The State of the Mines")
local function ReadWestfall(current, dated, me, forEdition)
    local entry = { from = current.t - 15, to = current.t + 15, kind = "day", me = me or owner,
        chronicle = { current }, chronicleHistory = { dated = dated, undated = {} }, forEdition = forEdition }
    local plan = text.PlanOuting(entry)
    return plan.episodes[entry], plan.options[entry]
end
local testing = ReadWestfall(wells, { wells })
Eq(testing.text, "I brought Alba Fairmoon water samples from the wells at the Jansen Stead and the Molsen Farm.",
    "the recorded samples lead the first scene without looking forward")
local investigation = ReadWestfall(mines, { wells, mines })
Eq(investigation.text, "The well samples had turned up toxic metals. I reported back on the Defias mines Alba Fairmoon had sent me to investigate.",
    "the mines advance the investigation that began at the wells")
local follow = ReadWestfall(moonbrook, { wells, mines, parallel, moonbrook })
Eq(follow.text, "The search for what had poisoned Westfall’s wells took me on to Moonbrook. I reported back on signs of mining there.",
    "the next entry advances the verified thread without retelling the mines")
Eq(follow.evidence[1], mines, "the callback binds the dated mine hand-in rather than the nearest title")
Eq(follow.relatedAt, mines.t, "the earlier hand-in stays reachable")
local fallback = "In Westfall, I turned in “Moonbrook Espionage”."
Eq(ReadWestfall(moonbrook, { wells, parallel, moonbrook }).text, fallback,
    "matching titles cannot establish an absent link")
Eq(ReadWestfall(moonbrook, { wells, moonbrook, WestfallFact(92745, moonbrook.t + 1, mines.title) }).text, fallback,
    "a later hand-in cannot explain what was known at Moonbrook")
Eq(ReadWestfall(moonbrook, { wells, WestfallFact(92745, moonbrook.t, mines.title), moonbrook }).text, fallback,
    "an equal timestamp cannot establish which step came first")
Eq(ReadWestfall(moonbrook, { wells, mines, WestfallFact(92745, mines.t + 1, mines.title), moonbrook }).text, fallback,
    "ambiguous prior records cannot select a continuation")
Eq(ReadWestfall(moonbrook, { wells, mines, moonbrook }, witness).text, "I turned in “Moonbrook Espionage”.",
    "the pilot cannot attribute another owner’s imported records")
Eq(ReadWestfall(moonbrook, { wells, mines, moonbrook }, owner, true).text, "I turned in “Moonbrook Espionage”.",
    "the imported passage stays in live readings while its proof cannot be sealed")

local questContext = ns.ChronicleBridge.Quest
local chapterSteps = { [92742] = 1, [92745] = 2, [92747] = 3 }
ns.ChronicleBridge.Quest = function(_, id)
    return { chapterID = "Westfall", chapterTitle = "Westfall", step = chapterSteps[id] }
end
local continued, choices = ReadWestfall(moonbrook, { wells, mines, moonbrook })
ns.ChronicleBridge.Quest = questContext
Eq(continued.id, "chain:" .. moonbrook.id, "an existing chain choice or note retains the same story ID")
local generic
for _, choice in ipairs(choices) do if choice.id == moonbrook.id then generic = choice end end
Check(generic and generic.text == fallback, "the generic hand-in remains an available story choice")
