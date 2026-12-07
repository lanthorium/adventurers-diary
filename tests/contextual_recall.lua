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

T.Section("a verified older encounter outranks routine recent company")
local bossAt = first + 100
local visit = ns.Instances.New({
    instanceType = "party", instanceID = 33, name = "Shadowfang Keep",
    startedAt = first + 30, endedAt = first + 180,
    members = { { guid = friend, joined = first + 30 } },
    pulls = { { id = 1001, name = "Test Guardian", start = bossAt - 40, stop = bossAt, killed = true,
        memorableID = 9001 } },
})
Eq(assert(Person(friend)).at, second + 100, "a boss outcome and roster alone do not prove shared presence")
visit.members[1].sharedEncounters = { [9001] = true }
visit.pulls[1].confirmedAt = current + 30
Eq(assert(Person(friend)).at, second + 100, "an older result cannot outrank routine company before its later confirmation")
visit.pulls[1].confirmedAt = bossAt + 1
ns.History.RecordRevision(me, visit, "visits")
local revision = ns.HistoryRevisions.Current(me)
local remembered = assert(Person(friend))
Eq(remembered.at, bossAt, "a confirmed earlier deed takes precedence over routine recent contact")
Eq(remembered.reason, "together", "the link uses observed presence wording")
Eq(remembered.day, ns.DayStart(first), "the story points to the exact earlier dated outing")
Eq(ns.HistoryRevisions.Current(me), revision, "opening recall does not checkpoint history")
Check(not Recall.Same(remembered, Person(friend, bossAt)), "the fact is ineligible when the cue is earlier")
Check(ns.History.EraseRevision(me, ns.History.Ref(visit, "visits")), "erase the exact visit source")
Eq(assert(Person(friend)).at, second + 100, "an erased live source immediately restores the routine fallback")
Check(not Recall.Same(remembered, Person(friend)), "the earlier link cannot survive its erased source")
Check(ns.Instances.Remove(visit.id), "remove the erased visit from the synthetic diary")

T.Section("an exact trade can recall the older transfer when its follow-up is known")
local unrelatedCandidates = 0
ns.SharedStories.Register(function(item, guid)
    if item.recollectionOwner == me and guid == friend then unrelatedCandidates = unrelatedCandidates + 1 end
end)
local coat = "|cff1eff00|Hitem:80600|h[Tavern Coat]|h|r"
local copy, otherCopy = "Item-1-coat", "Item-1-othercoat"
local trade = ns.Interactions.Add(friend, "trade", { time = first + 65, session = false,
    context = { tradeId = 51, received = { { link = coat, count = 1, itemGUID = otherCopy } } } })
local plainTrade = assert(Person(friend, second))
Eq(plainTrade.at, trade.time, "before the later outing this was a plain trade link")
for _ = 1, 81 do ns.Interactions.Add(friend, "group_join", { time = second + 30 }) end
local wear = ns.Journey.Append(j, "upgrades", {
    t = current + 90, from = "trade", guid = friend, tradeId = 51, itemGUID = copy, link = coat,
}, { mapID = map })
Eq(assert(Person(friend, current + 120)).at, second + 100,
    "a known conflicting received copy cannot establish the exact same item")
trade.context.received[1].itemGUID = nil
Eq(assert(Person(friend, current + 120)).at, trade.time,
    "one uniquely linked legacy copy still strengthens the trade")
ns.Journey.Append(j, "upgrades", {
    t = current + 91, from = "trade", guid = friend, tradeId = 51, itemGUID = otherCopy, link = coat,
}, { mapID = map })
Eq(assert(Person(friend, current + 120)).at, second + 100,
    "two same-type wear copies cannot identify one receiving leg without a GUID")
trade.context.received[1].itemGUID = otherCopy
Eq(assert(Person(friend, current + 120)).at, trade.time,
    "the exact incoming identity can select the later valid copy")
trade.context.received[1].itemGUID = copy
Eq(assert(Person(friend, current + 60)).at, second + 100,
    "later wear cannot independently strengthen a trade at an earlier cue")
local gift = assert(Person(friend, current + 120))
Eq(gift.at, trade.time, "verified trade can surface beyond the recent fallback candidate limit")
Eq(gift.reason, "traded", "the anchor points to the transfer instead of the later wear")
Eq(gift.key, plainTrade.key, "stronger proof preserves the old key for the same trade and outing")
Check(Recall.Hide(plainTrade), "hide the previously offered trade suggestion")
Eq(Person(friend, current + 120), nil, "stronger proof does not undo the existing Hide preference")
Check(Recall.Restore(), "restore earlier suggestions before testing source withdrawal")
local duplicate = ns.Interactions.Add(friend, "trade", { time = trade.time + 1, session = false,
    context = { tradeId = 51, received = { { link = coat, count = 1, itemGUID = copy } } } })
Eq(assert(Person(friend, current + 120)).at, second + 100,
    "duplicate matching transfer receipts cannot strengthen the recall link")
Check(ns.Interactions.Remove(friend, duplicate), "withdraw the competing receipt")
Eq(assert(Person(friend, current + 120)).at, trade.time, "the unique transfer becomes eligible again")
Eq(unrelatedCandidates, 0, "person recall does not run providers without a navigation fact")
Check(ns.History.EraseRevision(me, ns.History.Ref(wear)), "erase the supporting wear record")
Eq(assert(Person(friend, current + 120)).at, second + 100, "an erased support cannot promote a live trade")
Check(not Recall.Same(gift, Person(friend, current + 120)), "the same source can no longer identify the stronger recollection")

T.Section("multiple exact trades do not repeatedly read the older rows on hover")
local function AddCoat(id)
    local identity = "Item-1-coat" .. id
    ns.Interactions.Add(friend, "trade", { time = first + id, session = false,
        context = { tradeId = id, received = { { link = coat, count = 1, itemGUID = identity } } } })
    ns.Journey.Append(j, "upgrades", {
        t = current + 90 + id, from = "trade", guid = friend, tradeId = id, itemGUID = identity, link = coat,
    }, { mapID = map })
end
local function Hover()
    local reads, original = 0, ns.Interactions.For
    ns.Interactions.For = function(guid)
        if guid == friend then reads = reads + 1 end
        return original(guid)
    end
    local ok, lines = pcall(mock.UnitTooltip, friend)
    ns.Interactions.For = original
    return table.concat(assert(ok and lines, lines), " "), reads
end
AddCoat(60)
local one, oneReads = Hover()
for id = 61, 68 do AddCoat(id) end
local many, manyReads = Hover()
Check(one:find("I equipped Tavern Coat", 1, true) and many:find("I equipped Tavern Coat", 1, true),
    "both hovers retain an exact transfer recollection")
Check(manyReads <= oneReads + 1, "more verified trades should not multiply full history reads: "
    .. oneReads .. " then " .. manyReads)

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

T.Section("a confirmed return recalls an exact earlier deed in the diary and Copy")
local function ConfirmedReturn(duplicateWords)
    ns.UI.CloseJournal()
    ns.WipeData()
    local returned = ns.DayStart(mock.now) + T.DAY + 36000
    local first, hunt, quiet = returned - 26 * T.DAY, returned - 20 * T.DAY, returned - T.DAY
    mock.now = returned + 601
    ns.Characters.Observe(friend, { first = "Mira", surname = "Reed" })
    ns.Diary.Add(friend, { quiet = true })
    local journey = ns.Journey.Begin(me, first, 20, map)
    local ranges = {}
    for _, at in ipairs({ first, hunt, quiet, returned }) do
        local stop = Stop(at, 600, "Ferry Landing")
        journey.segments[#journey.segments + 1] = stop
        ranges[#ranges + 1] = { from = at, to = at + 600, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
    end
    journey.sittings = ns.Sittings.Lines(ranges)

    local function Group(at, guid)
        local p = { since = at + 10, last = at + 310, seconds = 300, near = { { at + 10, at + 310 } } }
        local session = ns.Sessions.New({ source = "group", startedAt = p.since, endedAt = p.last,
            participants = { [guid] = p } })
        return session, p
    end
    local established = Group(first, friend)
    local before, p = Group(hunt, friend)
    local returnedSession, rejoined = Group(returned, friend)
    local rare = { name = "Ashfang", npcID = 97801, kind = "rare", time = p.last, actorGUID = friend,
        role = "actor", confirmation = "PARTY_KILL" }
    p.rares = { rare }
    local reunion = { time = rejoined.since + 120, joinedAt = rejoined.since, priorAt = rare.time,
        seconds = 120, companionSessions = { established.id, before.id } }
    rejoined.reunion = reunion

    local Copy = dofile("tests/fixtures/WetlandsCopy.lua").Copy
    local returnedToParty = "I grouped with Mira Reed again."
    local callback = returnedToParty .. " Mira had brought down Ashfang on an earlier outing."
    local function Read(at, expanded)
        ns.Touch()
        ns.Journey.Touch()
        local copied, page = Copy(ns, at, expanded == true)
        local lines = {}
        for _, row in ipairs(page.items) do
            if row.text and row.readBlock and not row.action then lines[#lines + 1] = row.text end
        end
        return copied, table.concat(lines, "\n"), page
    end
    local opening = Read(hunt)
    Check(opening:find("Mira Reed brought down Ashfang.", 1, true), "the earlier outing credits the recorded killer")
    Check(not Read(quiet):find("Ashfang", 1, true), "the intervening outing leaves the earlier hunt alone")
    local copied, reading = Read(returned)
    Check(reading:find(callback, 1, true), "the dated reading recalls the deed at the reunion: " .. reading)
    Check(copied:find(callback, 1, true), "the native Copy includes that same reminder: " .. copied)
    Eq(select(2, copied:gsub("Mira Reed", "")), 1, "the reminder replaces the ordinary company sentence")
    Eq(Read(hunt), opening, "the later reunion leaves the earlier outing's reading alone")
    local expanded = Read(returned, true)
    local _, mentions = expanded:gsub("Ashfang", "")
    Eq(mentions, 1, "expanded Copy recalls the earlier creature once")

    rare.actorGUID, rare.role = me, "nearby"
    Check(Read(returned):find(returnedToParty .. " Mira had been there when I brought down Ashfang.", 1, true),
        "the reminder credits my own recorded deed when the companion was nearby")
    rare.time = reunion.priorAt - 30
    Check(not Read(returned):find("Ashfang", 1, true), "a named kill at another time is not the remembered deed")
    rare.time = reunion.priorAt
    rare.confirmation = nil
    Check(not Read(returned):find("Ashfang", 1, true), "a legacy rare on the same party row does not establish a shared encounter")
    rare.confirmation = "PARTY_KILL"
    rejoined.reunion = nil
    Check(not Read(returned):find("Ashfang", 1, true), "reappearing in the same group alone does not recall a deed")
    rejoined.reunion = reunion
    p.rares = {}
    local _, stranger = Group(hunt, T.F.STRANGER.guid)
    stranger.rares = { rare }
    local control = Read(returned)
    Check(control:find(returnedToParty, 1, true), "the confirmed return still reads with the recorded companion: " .. control)
    Check(not control:find("Ashfang", 1, true), "another participant's same named kill cannot supply the reminder")

    rare.actorGUID, rare.role = friend, "actor"
    p.rares, stranger.rares = { rare }, nil
    journey.segments[#journey.segments] = nil
    for i = 0, 9 do
        local at = returned + i * 240
        local stop = Stop(at, 240, "Landing " .. i)
        stop.act = i % 2 == 0 and { resting = 220 } or { combat = 220 }
        journey.segments[#journey.segments + 1] = stop
    end
    ranges[#ranges].to = returned + 2400
    journey.sittings = ns.Sittings.Lines(ranges)
    mock.now = returned + 2401
    ns.Rares.Add(journey, "Thornback", 97802, "rare", returned + 540, { mapID = map, subZone = "Landing 2" })
    ns.Rares.Add(journey, "Saltclaw", 97803, "rare", returned + 1260, { mapID = map, subZone = "Landing 5" })
    local busy = Read(returned)
    Check(busy:find(callback, 1, true), "a confirmed reminder earns room in the busy main reading: " .. busy)

    local book, history = ns.PublishedBook, ns.History
    local reunionKey = "I grouped with %s again."
    local deedKey = "%1$s had brought down %2$s on an earlier outing."
    local originalReunion, originalDeed = ns.L[reunionKey], ns.L[deedKey]
    local writtenSentence, note, chapter, day, key
    if duplicateWords then
        T.Section("coincident localized sentences keep their own exact byte ranges through settlement and repair")
        local template = '“Écho”\194\160|cffe3be72|Hitem:5187|h[%s]|h|r ||.'
        ns.L[reunionKey], ns.L[deedKey] = template, template:gsub("%%s", "%%2$s")
        rare.name = "Mira Reed"
        history.RecordRevision(me, before, "sessions")
        writtenSentence = ns.Fmt(template, rare.name)
        callback = writtenSentence .. " " .. writtenSentence
        local plain = '“Écho”\194\160[Mira Reed] |.'
        local _, _, page = Read(returned)
        chapter = Diary.OpenPieceOf(page.recap.entries[page.open])
        day, key = ns.DayStart(chapter.from), Days.OutingRef(chapter)
        note = "I pencilled a star | à côté."
        Check(Memories.SetOutingNote(me, day, chapter.from, note, key), "attach the author's note to the return")
        local duplicate, rendered = Read(returned)
        Check(rendered:find(callback, 1, true), "both identical marked-up sentences appear in the reader")
        Check(duplicate:find(plain .. " " .. plain, 1, true) and duplicate:find(note, 1, true),
            "Copy removes client markup and preserves the UTF-8 words and literal bars")

        local narrative = ns.UI.JourneyText.Narrative
        local ref = history.Ref(returnedSession, "sessions")
        local claim = narrative.Claim("party.reunited", "recorded-party-reunion", reunion.time, writtenSentence,
            { { ref = ref, fields = { "source" } } }, { companion = friend })
        local lines, proof = narrative.Write({ { { text = writtenSentence }, { text = writtenSentence, claims = { claim } } } },
            nil, true)
        local support = book.Dependencies(me, { ref })
        local exact, complete = book.Claims(me, lines[1], proof[1], support)
        Check(exact and not complete, "a claim on the second sentence leaves the identical unclaimed first sentence uncovered")
        Eq(exact[1].first, #writtenSentence + 2, "the emitter binds the second occurrence by byte offset")
        Eq(exact[1].last, #callback, "the span includes the last byte of the sentence")
        Check(not book.Claims(me, " " .. lines[1], proof[1], support),
            "a stale emitted layout cannot bind to an occurrence in different bytes")
        local legacy = book.Claims(me, writtenSentence, { claim }, support, nil, nil, nil, true)
        Check(legacy and legacy[1].first == 1 and legacy[1].last == #writtenSentence,
            "a unique legacy description still binds across the same marked-up bytes")
        Check(not book.Claims(me, lines[1], { claim }, support, nil, nil, nil, true),
            "strict legacy lookup rejects an ambiguous occurrence of those bytes")
    end

    mock.now = returned + 2400 + ns.Sittings.GAP + 121
    Diary.BookText.Settle(mock.now)
    local written
    for _, edition in pairs(ns.PublishedBook.Editions(me) or {}) do
        for _, part in ipairs(edition.parts) do
            for _, block in ipairs(part.blocks) do
                if block.text:find(callback, 1, true) then written = block end
            end
        end
    end
    Check(written and written.support[ns.History.Ref(before, "sessions")]
        and written.support[ns.History.Ref(returnedSession, "sessions")] and written.people[friend],
        "the settled account ties the reminder to both sessions and the companion")
    Check(written.claimsComplete and #written.claims == 2,
        "the reunion and lookback each have their own evidence: " .. tostring(written.claimsComplete))
    if duplicateWords then
        local reunionClaim, deedClaim = unpack(written.claims)
        Eq(written.text, callback, "settlement stores the raw localized bytes")
        Eq(reunionClaim.first, 1, "the reunion starts at the first literal byte")
        Eq(reunionClaim.last, #writtenSentence, "the first sentence includes its punctuation and markup")
        Eq(deedClaim.first, #writtenSentence + 2, "the recalled deed starts after the separating space")
        Eq(deedClaim.last, #written.text, "the second sentence reaches the last literal byte")
        Eq(reunionClaim.sources[1].ref, history.Ref(returnedSession, "sessions"), "the first sentence cites the reunion")
        Eq(deedClaim.sources[3].ref, history.Ref(before, "sessions"), "the second sentence cites the earlier encounter")
        for _, claim in ipairs(written.claims) do
            for _, source in ipairs(claim.sources) do
                local recorded = history.ResolveAt(me, source.ref, claim.knowledge)
                Check(recorded and recorded.knownFrom == source.version, "the span cites the exact retained source version")
            end
        end
        Check(Read(returned, true):find(Diary.PlainOutingText(callback), 1, true),
            "expanded Copy reads the same two settled sentences")
        -- A fresh rendering would change both sentences. Factual repair may
        -- only replace the one whose evidence changed.
        ns.L[reunionKey] = "Neue Fassung: %s."
        rare.name = "Cendre"
        ns.History.RecordRevision(me, before, "sessions")
        local repairedWords = writtenSentence .. " " .. ns.Fmt(ns.L[deedKey], "Mira", rare.name)
        local repaired, rendered = Read(returned)
        Check(rendered:find(repairedWords, 1, true), "reading keeps the first literal sentence and corrects the second")
        local correctedBlock
        for _, part in ipairs(book.Get(me, key).parts) do
            for _, block in ipairs(part.blocks) do
                if block.key == written.key and block.at == written.at then correctedBlock = block; break end
            end
        end
        Check(correctedBlock and correctedBlock.claimsComplete and correctedBlock.text == repairedWords,
            "factual repair stores the corrected literal at the original anchor")
        Eq(correctedBlock.claims[1].sources[1].version, reunionClaim.sources[1].version,
            "repair retains the unchanged reunion's original certificate")
        Check(correctedBlock.claims[2].sources[3].version ~= deedClaim.sources[3].version,
            "the corrected deed cites the updated source version")
        Check(repaired:find(Diary.PlainOutingText(repairedWords), 1, true) and repaired:find(note, 1, true)
            and not repaired:find("Neue Fassung", 1, true), "main Copy preserves the original phrasing and author's note")
        local expanded = Read(returned, true)
        Check(expanded:find(Diary.PlainOutingText(repairedWords), 1, true) and expanded:find(note, 1, true),
            "expanded Copy reads the same factual correction and unchanged note")
        Eq(Memories.GetOuting(me, day, chapter.from, key).note, note, "repair leaves the authored note verbatim")
        ns.L[reunionKey], ns.L[deedKey] = originalReunion, originalDeed
        return
    end
    Check(Read(returned):find(callback, 1, true), "Copy retains the reminder after settlement")

    p.rares = {}
    ns.History.RecordRevision(me, before, "sessions")
    local corrected = Read(returned)
    Check(corrected:find(returnedToParty, 1, true) and not corrected:find("Ashfang", 1, true),
        "correcting the earlier record removes the reminder and keeps the reunion: " .. corrected)
end
ConfirmedReturn()
ConfirmedReturn(true)
