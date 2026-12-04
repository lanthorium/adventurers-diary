local T = ...
local ns = T.Boot()
local Check, Eq, mock = T.Check, T.Eq, T.mock
local Diary, Days, Memories = ns.UI.YourDiary, ns.JourneyDays, ns.JournalMemories
local me, friend = ns.ownGUID, T.F.FRIEND.guid
local map, otherMap = 1437, 1436
local place, placeID = "Deepwater Tavern", "loc.11.deepwater-tavern"
local today = ns.DayStart(mock.now)
local first, second, current = today - 4 * T.DAY + 36000, today - 2 * T.DAY + 36000, today + 36000
mock.mapNames[map], mock.mapNames[otherMap] = "Wetlands", "Westfall"
local j = ns.Journey.Begin(me, first, 20, map)
local function Stop(at, duration, name)
    return { kind = "stop", from = at, to = at + duration, seconds = duration,
        mapID = map, subZone = name, x = 0.1, y = 0.56, r = 20,
        levelFrom = 20, levelTo = 20, diaryRecordID = ns.Journey.NewID(j) }
end
local function Sitting(stop)
    return { from = stop.from, to = stop.to, id = ns.Journey.NewID(j), entryID = ns.Journey.NewID(j) }
end
j.segments = { Stop(first, 240, place), Stop(second, 240, place), Stop(current, 240, place) }
j.sittings = ns.Sittings.Lines({ Sitting(j.segments[1]), Sitting(j.segments[2]), Sitting(j.segments[3]) })
mock.now = current + 240
ns.Journey.Append(j, "memorablePlaceVisits", { t = first + 30, subZone = "Previous localised label",
    placeID = placeID, observedSince = first }, { mapID = map })
ns.Journey.Touch()
ns.UI.ShowJournal(nil, "journey")
T.Section("place recall uses an earlier supported source")
Check(Diary.RecallIndex, "the current diary provides a recall index")
local Recall = ns.DiaryRecall
local function Place(id)
    return Recall.Place(Diary.RecallIndex(), { owner = me, mapID = map, subZone = place,
        placeID = id, at = current + 180, day = today })
end
Eq(assert(Place()).scope, "zone", "matching labels alone do not prove the same landmark")
Eq(assert(Place()).at, second, "choose the nearest useful earlier zone visit")
Eq(assert(Place(placeID)).scope, "landmark", "a recorded stable landmark survives localisation")
Eq(assert(Place(placeID)).at, first + 30, "exact match wins between unannotated visits")
Check(Memories.SetNextNote(me, second, map, "Take the road by the water."), "write a zone note")
local candidate = assert(Place(placeID))
Eq(candidate.reason, "nextNote", "prefer the player's next-time note")
Eq(candidate.scope, "zone", "the note was written for the zone")
Check(Recall.Hide(candidate), "hide the suggestion")
Eq(Place(placeID), nil, "hide suppresses the suggestion in this context")
ns.InitDB()
Eq(Place(placeID), nil, "the hidden suggestion persists through loading the diary")
Check(Recall.Restore(), "restore the suggestion")
Eq(assert(Place(placeID)).reason, "nextNote", "the source note remains after restoring")
Check(Memories.SetNextNote(me, second, map, ""), "remove the source note")
Check(not Recall.Same(candidate, Place(placeID)), "a stale link cannot follow a different source")
local quiet = Stop(second + 3600, 20, place)
j.segments[#j.segments + 1] = quiet
j.sittings = ns.Sittings.Lines({ Sitting(j.segments[1]), Sitting(j.segments[2]), Sitting(quiet), Sitting(j.segments[3]) })
ns.Journey.Touch()
Eq(assert(Place()).at, second, "a short boundary visit does not displace a settled visit")
Check(Memories.SetNextNote(me, current, map, "A note written today."), "write a note for the current day")
Eq(assert(Place()).reason, "visit", "a current-day note does not become earlier recall")
local detached = first - T.DAY
Check(Memories.SetNote(me, detached, map, "The road has washed away."), "retain a past note without its route")
Eq(assert(Place(placeID)).reason, "placeNote", "an explicitly scoped note survives loss of a route")
Eq(assert(Place(placeID)).day, ns.DayStart(detached), "the detached note still points to its own date")

T.Section("person and item matches require owned evidence")
ns.Characters.Observe(friend, { first = "Mira", surname = "Reed" })
ns.Diary.Add(friend, { quiet = true })
local function Person(guid, before)
    return Recall.Person(Diary.RecallIndex(), { owner = me, guid = guid, before = before or current })
end
Eq(Person(friend), nil, "a profile alone does not imply a shared outing")
ns.Interactions.Add(friend, "group_join", { time = second + 30 })
local grouped = assert(Person(friend))
Eq(grouped.reason, "grouped", "a group join does not establish co-presence")
ns.Interactions.Add(friend, "group_peer_quest", { time = second + 45 })
Eq(assert(Person(friend)).at, second + 30, "a companion's independent hand-in supplies no joint evidence")
ns.Sessions.New({ source = "group", startedAt = second + 100, endedAt = second + 120,
    participants = { [friend] = { since = second + 100, last = second + 120, seconds = 20,
        zones = {}, near = { { second + 100, second + 120 } } } } })
Eq(assert(Person(friend)).reason, "together", "direct presence evidence supports a together link")
Eq(Person(friend, second), nil, "the reunion itself is excluded")
Eq(Person(T.F.STRANGER.guid), nil, "a different identity has no match")
local function Item(guid, points)
    return Recall.Item(Diary.RecallIndex(), { owner = me, itemID = 12345, itemGUID = guid,
        at = current + 100, checkpoints = points })
end
local points = {
    { key = "older-copy", at = first + 35, reason = "found", itemID = 12345, itemGUID = "Item-1-example" },
    { key = "later-type", at = second + 45, reason = "worn", itemID = 12345, itemGUID = "Item-1-other" },
    { key = "different-item", at = second + 55, reason = "worn", itemID = 42 },
    { key = "same-outing", at = current + 30, reason = "worn", itemID = 12345, itemGUID = "Item-1-example" },
}
Eq(assert(Item(nil, points)).scope, "type", "an item type does not establish copy identity")
Eq(assert(Item("Item-1-example", points)).at, first + 35, "exact earlier acquisition outranks a different copy")
Check(Memories.SetItemNote(me, "Item-1-example", second, "My spare for long walks."), "keep a note")
Eq(assert(Item("Item-1-example", points)).reason, "itemNote", "prefer an authored note for the verified copy")
Eq(Item("Item-1-missing", {}), nil, "a routine item with no evidence remains quiet")
Eq(Recall.Person(Diary.RecallIndex(), { owner = friend, guid = friend, before = current }), nil,
    "the current diary cannot surface an alt's recalled history")
