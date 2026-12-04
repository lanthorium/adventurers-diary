local T = ...
local ns = T.Boot()
local Check, Eq, mock = T.Check, T.Eq, T.mock
local Diary, Journey, Instances = ns.UI.YourDiary, ns.Journey, ns.Instances
local first = ns.DayStart(mock.now) - 3 * T.DAY + 11 * 3600
mock.now = first
mock.mapNames[1412] = "Mulgore"
local j = Journey.Begin(ns.ownGUID, first - 60, 20, 1412)
local info = { instanceID = 389, name = "Ragefire Chasm", instanceType = "party" }
local empty = Instances.Enter(info, first)
Instances.Roster({ [T.F.FRIEND.guid] = true }, true, first + 3)
Instances.Leave(first + 35)
Instances.Expire(first + 2000)
local later = Instances.Enter(info, first + 2200)
Instances.Roster({ [T.F.FRIEND.guid] = true }, true, first + 2203)
Instances.Suspend(first + 2260)
Instances.Expire(first + 4200)
j.sittings = ns.Sittings.Lines({ { from = first - 20, to = first + 40, id = Journey.NewID(j), entryID = Journey.NewID(j) },
    { from = first + 2180, to = first + 2280, id = Journey.NewID(j), entryID = Journey.NewID(j) } })
mock.now = first + 4300
Journey.Touch()
ns.UI.ShowJournal(nil, "journey")
ns.UI.RefreshJourneyPage(false)

T.Section("an entry-only retained visit opens a normal run page")
Check(Diary.OpenOutingAt(first), "open the outing with the recorded visit")
Check(Diary.OpenRun(empty.id), "open the retained visit without a boss outcome")
local run = ns.UI.JourneyPage().run
Check(run.study and run.study[1] and run.study[1].kind == "entry", "the run includes its entry")
Eq(run.study[#run.study].kind, "exit", "the observed departure is recorded")
Check(Diary.OpenRun(later.id), "open the next visit separately")
Eq(run.study[1].at, later.startedAt, "the next study uses this run's own entry")
Eq(run.study[#run.study].kind, "boundary", "a client interruption supplies a boundary")

T.Section("Details keeps a dated source link")
local function RunDetails()
    for _, item in ipairs(ns.UI.JourneyPage().items) do
        if item.chapterKey == "specialist-details:run:" .. run.visit.id then return item end
    end
end
local details = RunDetails()
Check(details and details.action, "a sparse run has a normal Details action")
details.action()
local note
for _, item in ipairs(ns.UI.JourneyPage().items) do
    if item.readKey == "run-observation:" .. later.startedAt .. ":1" then note = item; break end
end
Check(note and note.text:find("I went inside.", 1, true), "Details includes the dated entry")
Check(note and note.detailEvidence and note.detailEvidence.claimsComplete,
    "Details resolves the entry to the originating run")

T.Section("recorded outcomes stay inside their own spans")
local firstAt = later.startedAt
later.pulls = {
    { id = 100, name = "Overlapping result", start = firstAt + 17, stop = firstAt + 70, outcome = "success" },
    { id = 101, name = "Second encounter", start = firstAt + 23, stop = firstAt + 27, outcome = "failure" },
    { id = 102, name = "First encounter", start = firstAt + 3, stop = firstAt + 12, outcome = "success" },
    { id = 102, name = "First encounter", start = firstAt + 3, stop = firstAt + 12, outcome = "success" },
    { id = 103, name = "Other run", start = empty.startedAt + 2, stop = empty.startedAt + 12, outcome = "success" },
}
local observations = ns.Illustrations.Dungeon(later, mock.now)
Eq(#observations, 5, "display three distinct observations with entry and boundary")
Eq(observations[2].source.name, "First encounter", "reordered outcomes read in order of observation")
Eq(observations[2].at, firstAt + 12, "victory is dated to the recorded outcome")
Eq(observations[3].outcome, nil, "the result across a run boundary carries no outcome claim")
Eq(observations[4].source.name, "Second encounter", "the other recorded outcome belongs to this run")
Eq(#ns.Illustrations.Dungeon(empty, mock.now), 2, "the first run never gains the later run's encounters")
local legacy = { startedAt = first, endedAt = first + 30 }
Eq(ns.Illustrations.Dungeon(legacy, mock.now)[2].kind, "boundary", "older data preserves a boundary without claiming departure")
