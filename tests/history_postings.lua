local T = ...
local mock, Check, Eq = T.mock, T.Check, T.Eq
local ns = T.Boot(true)
local owner = ns.ownGUID
local day = T.DAY
local today = math.floor(ns.Now() / day) * day
local route = assert(ns.Journey.Begin(owner, today - 370 * day, 12, 1412))
local where = { mapID = 1412, zone = "Mulgore", subZone = "Red Rocks" }

local function Quest(questID, at, cycle)
    local row = assert(ns.Journey.Append(route, "questEpisodes", {
        questID = questID, cycle = cycle, t = at, state = "accepted", title = "A local quest",
    }, where))
    return row, assert(ns.History.Ref(row))
end

local function Reopen()
    ns.SaveDB()
    local account, character = AdventurersDiaryDB, AdventurersDiaryCharDB
    mock.Reset()
    AdventurersDiaryDB, AdventurersDiaryCharDB = account, character
    ns = T.Load(true)
    mock.SetUnit("player", T.F.SELF)
    mock.fire("ADDON_LOADED", ns.addonName)
    Check(not ns.dbReadOnly, "saved history reopens")
end

local function Measure(options)
    local count, original = 0, ns.HistoryRevisions.IntervalAt
    ns.HistoryRevisions.IntervalAt = function(...)
        count = count + 1
        return original(...)
    end
    local result = ns.History.Query(owner, options)
    ns.HistoryRevisions.IntervalAt = original
    return result, count
end

T.Section("cold reads select exact candidates from persisted postings")
for i = 365, 1, -1 do
    Quest(1000 + i, today - i * day + 900, i)
end
local selectedAt = today - 65 * day + 600
local changed, selectedRef = Quest(900, selectedAt, 347)
Quest(900, today - 5 * day + 600, 348)
ns.Diary.Add("Player-9000-A1")
local longVisit = ns.Instances.New({ me = owner, instanceID = 777, startedAt = today - 365 * day, endedAt = today,
    spans = {{ from = today - 365 * day, to = today }},
    members = {{ guid = "Player-9000-A1", joined = today - 74 * day + 60 }},
})
local visitRef = assert(ns.History.Ref(longVisit, "visits"))
local firstPoint = assert(ns.History.Query(owner, { limit = 1 }).revision)
changed.t, changed.questID, changed.cycle = today - 10 * day + 600, 901, 567
local secondPoint = assert(ns.History.RecordRevision(owner, changed, "questEpisodes", { t = changed.t }))
Reopen()

local exact = { asKnownAt = firstPoint, domain = "questEpisodes", from = selectedAt, to = selectedAt + 1,
    subject = { kind = "quest", id = 900, cycle = 347 } }
local result, count = Measure(exact)
Eq(result.status, "complete", "the old fact can be read without using the live graph")
Eq(#result.rows, 1, "the selected subject and time find the old occurrence")
Eq(result.rows[1].ref, selectedRef, "the old fact keeps its identity")
Check(count <= 3, ("a cold exact read should visit only shortlisted refs, examined %d"):format(count))

local timed = { asKnownAt = firstPoint, from = selectedAt, to = selectedAt + 1 }
result, count = Measure(timed)
Eq(#result.rows, 2, "time-only read includes the old point and the overlapping visit")
Eq(result.rows[1].ref, visitRef, "a long interval is still found from an interior day")
Check(count <= 4, ("a cold date read should avoid unrelated days, examined %d"):format(count))

local broad = Measure({ asKnownAt = firstPoint, subject = { kind = "quest", id = 900 } })
Eq(#broad.rows, 2, "both quest cycles share the broad subject posting")
local new = Measure({ asKnownAt = secondPoint, subject = { kind = "quest", id = 901, cycle = 567 },
    from = today - 10 * day + 600, to = today - 10 * day + 601 })
Eq(#new.rows, 1, "a correction becomes a candidate under its new subject and date")
Eq(new.rows[1].ref, selectedRef, "retimed and reattributed fact keeps its identity")
exact.asKnownAt = secondPoint
Eq(#Measure(exact).rows, 0, "candidate postings are still checked against the selected knowledge version")

T.Section("member timing and role narrow a cold historical query")
local memberAt = today - 74 * day + 60
local person = { kind = "person", id = "Player-9000-A1" }
local membership = { asKnownAt = firstPoint, domain = "visits", from = memberAt, to = memberAt + 1,
    subject = person, role = "member_in_scope" }
result, count = Measure(membership)
Eq(#result.rows, 1, "selecting a member uses their observed join")
Eq(result.rows[1].at, memberAt, "the exact interval filter still projects member timing")
Check(count <= 2, "membership avoids the rest of the owner's historical facts")
membership.role = "direct_contributor"
result, count = Measure(membership)
Eq(#result.rows, 0, "unrecorded roles do not match a posting")
Eq(count, 0, "an unknown role can be rejected without reading a fact")

T.Section("a partial derived index is repaired from the saved version headers")
local subjectKey = assert(ns.History.SubjectKey({ kind = "quest", id = 901, cycle = 567 }))
local journal = ns.history.historyRevisions.owners[owner]
journal.postings.subjects[subjectKey] = nil
Reopen()
result, count = Measure({ asKnownAt = secondPoint, subject = { kind = "quest", id = 901, cycle = 567 } })
Eq(result.rows[1] and result.rows[1].ref, selectedRef, "a missing derived posting cannot hide retained history")
Check(count <= 2, "the repaired posting also preserves the narrow read")

T.Section("erasures evict candidates and survive a reopen")
Check(ns.History.EraseRevision(owner, selectedRef), "the known fact is erasable")
Reopen()
exact.asKnownAt = firstPoint
result, count = Measure(exact)
Eq(#result.rows, 0, "an old checkpoint cannot recover an erased fact")
Eq(count, 0, "the former exact subject no longer shortlists the erased fact")
