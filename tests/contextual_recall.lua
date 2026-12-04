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

T.Section("a settled return reopens the dated outing with unfinished quest work")
local function ReturnCase(control)
    ns.UI.CloseJournal()
    ns.WipeData()
    local id, title = 91514, "Mending the Ferry"
    local previous = current + 3 * T.DAY
    local returned = previous + T.DAY
    mock.mapID, mock.zone, mock.subZone = map, "Wetlands", "Ferry Landing"
    mock.position, mock.world = { x = 0.3, y = 0.4 }, { x = 1500, y = 2000 }
    C_QuestLog.IsFailed = function() return false end
    local function Log(have, label)
        mock.quests = { { questID = id, title = title, objectives = {
            { type = "item", text = label or "Dry Rope", numFulfilled = have, numRequired = 6, finished = have == 6 },
        } } }
    end
    local function Tick(at, x)
        mock.now = at
        mock.world.x = x or 1500
        ns._test.JourneyTick()
    end
    local function Update()
        mock.fire("QUEST_LOG_UPDATE")
        mock.RunTimers()
    end
    mock.now = previous
    if control == "travel" then mock.mapID = otherMap end
    Log(0)
    mock.fire("PLAYER_ENTERING_WORLD", true, false)
    for t = 0, 180, 5 do
        if control == "travel" and t == 15 then mock.mapID = map; mock.fire("ZONE_CHANGED_NEW_AREA") end
        Tick(previous + t)
        if t == 10 then mock.RunTimers() end
        if t == 30 then Log(2); Update() end
    end
    local old = ns.Journey.Mine().questObjectiveObservations[1]
    Eq(old.changes[1].to, 2, "the native quest log retained the earlier increase")
    mock.fire("PLAYER_LEAVING_WORLD")
    ns.SaveDB()
    ns.InitDB()
    mock.now = returned
    Log(4)
    mock.fire("PLAYER_ENTERING_WORLD", false, true)
    ns.Fire("SD_WORLD_SETTLED")
    Check(ns.Journey.Mine().openQuests[id].id ~= old.cycle, "a reload establishes a separate active cycle")
    for t = 0, 20, 5 do Tick(returned + t, 3000 + t * 10) end
    ns.UI.ShowJournal(nil, "journey")
    local function OpenReturn()
        ns.UI.RefreshJourneyPage(false)
        Check(Diary.OpenOutingAt(mock.now), "open the current dated outing")
    end
    local function Row(key)
        for _, row in ipairs(Diary.page.items) do
            if row.chapterKey == key then return row end
        end
    end
    local function Cue()
        local row = Row("recall-place")
        return row and row.text:find(title, 1, true) and row
    end
    OpenReturn()
    Check(not Cue(), "passing through the zone does not suggest unfinished work")
    for t = 25, 160, 5 do Tick(returned + t) end
    OpenReturn()
    if control == "travel" then
        Check(not Cue(), "readings on opposite sides of a zone change cannot credit this visit")
        return
    end
    local cue = Cue()
    Check(cue, "the real recall row names the active quest on the settled return")
    if control then
        if control == "hand-in" then
            mock.mapID = otherMap
            mock.fire("QUEST_TURNED_IN", id, 100, 0)
            mock.mapID = map
        elseif control == "removal" then
            mock.fire("QUEST_REMOVED", id)
        elseif control == "failure" then
            C_QuestLog.IsFailed = function() return true end
            Update()
            C_QuestLog.IsFailed = function() return false end
        elseif control == "absence" then
            mock.quests = {}
            Update()
            Log(4)
        end
        Check(not cue.action(), "the old link rejects a " .. control .. " before navigation")
        OpenReturn()
        Check(not Cue(), "the old work stays quiet after a " .. control)
        return
    end
    if cue then
        Check(cue.text:find("2/6", 1, true) and cue.text:find("4/6", 1, true), "the row dates its two different readings")
        local function ClickRow(key)
            for i, row in ipairs(Diary.page.items) do
                if row.chapterKey == key then
                    Diary.page.entries:Reveal(i)
                    Diary.page.entries:RowOf(i):Click()
                    return true
                end
            end
        end
        Check(ClickRow("recall-place"), "follow the visible quest link")
        Eq(Diary.page.recap.entries[Diary.page.open].day, ns.DayStart(previous), "the earlier dated page opens")
        local prior
        for _, row in ipairs(Diary.page.items) do
            if row.text and row.text:find(title, 1, true) and row.text:find("Dry Rope", 1, true) then prior = row.text end
        end
        Check(prior and prior:find("2/6", 1, true) and not prior:find("4/6", 1, true),
            "arrival shows the historical quest reading without backdating the return count")
        Check(ClickRow("related-back"), "return with the page's Back link")
        Check(Cue(), "Back restores the return outing")
        Check(ClickRow("recall-place-hide"), "click the visible Hide action")
        Check(not Cue(), "Hide removes this reminder")
        Check(Recall.Restore(), "restore the hidden reminder")
    end
    Check(Memories.SetNextNote(me, previous, map, "Bring the spare line."), "write a note for the return")
    OpenReturn()
    Check(Row("recall-place") and Row("recall-place").text:find("your note", 1, true), "the authored note wins")
    Memories.SetNextNote(me, previous, map, "")
    Log(4, "Paint")
    OpenReturn()
    Check(not Cue(), "a different current descriptor cannot revive the reminder")
    Log(4)
    mock.quests[1].objectives[2] = mock.quests[1].objectives[1]
    OpenReturn()
    Check(not Cue(), "duplicate live descriptors cannot identify the remembered objective")
    Log(4)
    mock.quests[1].title = "Renamed Errand"
    OpenReturn()
    Check(not Row("recall-place").text:find("Renamed Errand", 1, true), "a new title cannot be put on the earlier page")
    Log(4)
    local getInfo = C_QuestLog.GetInfo
    C_QuestLog.GetInfo = function() return mock.secret("restricted") end
    OpenReturn()
    Check(not Cue(), "an unreadable live log cannot supply the reminder")
    C_QuestLog.GetInfo = getInfo
    Log(6)
    OpenReturn()
    Check(not Cue(), "a finished objective has no unfinished reminder")
    mock.quests = {}
    OpenReturn()
    Check(not Cue(), "an absent quest suppresses the reminder even before a log update")
    Log(4)
    mock.fire("QUEST_ACCEPTED", id)
    OpenReturn()
    Check(not Cue(), "a known restart disqualifies the earlier work")
end
ReturnCase()
for _, control in ipairs({ "travel", "hand-in", "removal", "failure", "absence" }) do ReturnCase(control) end
