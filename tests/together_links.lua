local T = ...
local Check, Eq, Section = T.Check, T.Eq, T.Section
local ns = T.Boot()
local guid = T.F.STRANGER.guid
local mock = T.mock
local now = mock.now
ns.Characters.Observe(guid, { first = "Mira", surname = "Reed" })
ns.Diary.Add(guid, { quiet = true })

local function Session(from, to)
    return ns.Sessions.New({ source = "group", startedAt = from, endedAt = to,
        participants = { [guid] = { since = from, last = to, seconds = to - from, zones = { "Westfall" } } } })
end

local function Visit(at, outcome, session, encounter, difficulty)
    return ns.Instances.New({ instanceID = 91, name = "Bramble Caverns", instanceType = "party",
        difficultyID = difficulty or 1, startedAt = at, endedAt = at + 120, members = { { guid = guid } },
        sessionIds = session and { session.id } or {},
        pulls = { { id = encounter or 700, name = "Alder", start = at + 21, stop = at + 65, outcome = outcome } } })
end

local function Find(source)
    for _, item in ipairs(ns.Timeline.For(guid)) do
        if item.session == source or item.visit == source or item.row == source then return item end
        for _, child in ipairs(item.all or {}) do
            if child.visit == source or child.row == source then return child end
        end
    end
end

Section("a confirmed failed attempt has its own page and can precede a later success")
local first = Visit(now - 3 * T.DAY, "failure")
local unknown = Visit(now - 2 * T.DAY, "unknown")
local win = Visit(now - T.DAY, "success")
local differentDifficulty = Visit(now - 200, "success", nil, 700, 2)
Check(ns.JourneyRecap.RunWorthy(first), "a named confirmed defeat can open a dungeon page")
Check(not ns.JourneyRecap.RunWorthy(unknown), "an unknown outcome is not treated as a defeat")
Eq(Find(win).previousAttempt.visit, first, "the later success follows the last known failed visit")
Check(ns.Timeline.SameAnchor(Find(first) and ns.Timeline.Anchor(Find(first)), Find(win).previousAttempt.anchor),
    "the earlier attempt links to its own stable visit")
Eq(Find(differentDifficulty).previousAttempt, nil, "a different difficulty did not pick up the failure")
Eq(Find(win).earlier.anchor.id, unknown.id, "the relationship link goes to the last earlier date")

Section("notes use the chosen source and preserve the writing date")
local groupStart = now - 3600
local group = Session(groupStart, groupStart + 3100)
local run = Visit(groupStart + 1200, "unknown", group)
local groupAnchor, runAnchor = ns.Timeline.Anchor(Find(group)), ns.Timeline.Anchor(Find(run))
local note = ns.Notes.Add(guid, "We stayed for another try.", { anchor = runAnchor })
Eq(note.time, run.startedAt, "occurrence belongs to the visit")
Eq(note.writtenAt, now, "writing time belongs to today")
Eq(note.zone, "Bramble Caverns", "the note inherits the event place")
Eq(note.mapID, nil, "the note does not borrow the player's current map")
Eq(Find(run).notes[1], note, "the note appears on the selected visit")
local groupNote = ns.Notes.Add(guid, "We first talked about the route.", { anchor = groupAnchor, time = run.startedAt })
Eq(Find(group).notes[1], groupNote, "an explicit link wins over an overlapping run")
ns.Notes.Edit(note.id, "We stayed for two more tries.")
Eq(Find(run).notes[1].text, "We stayed for two more tries.", "editing preserves the link")

ns.db.instances[run.id] = nil
local standalone
for _, item in ipairs(ns.Timeline.For(guid)) do
    if item.kind == "note" and item.note == note then standalone = item end
end
Check(standalone, "an unavailable linked source leaves the authored note readable")
Eq(#Find(group).notes, 1, "the missing source does not silently retarget the note")

Section("a completed trade can be linked without guessing its identity")
local traded = ns.Interactions.Add(guid, "trade", { session = false, time = now - 30, context = { tradeId = 456 } })
local trade = ns.Timeline.Anchor(Find(traded))
local itemNote = ns.Notes.Add(guid, "I used the bag on the next trip.", { anchor = trade })
Eq(trade.rowType, "trade", "the trade owns its stable source ID")
Eq(Find(traded).notes[1], itemNote, "notes can be attached to the exchange itself")

Section("a direct local exchange can open the ensuing story")
local nearbyStart = now + 300
mock.now = nearbyStart + 120
local remote = ns.Interactions.Add(guid, "trade", { session = false, time = nearbyStart - 180,
    where = { zone = "Elwynn Forest" }, context = { tradeId = 457 } })
local joined = Session(nearbyStart, nearbyStart + 110)
Eq(Find(joined).all[1], nil, "a trade in another zone does not become part of the group")
Check(Find(remote), "the separate trade can still be read")
local localTrade = ns.Interactions.Add(guid, "trade", { session = false, time = nearbyStart - 60,
    where = { zone = "Westfall" }, context = { tradeId = 458 } })
Eq(Find(joined).all[1].row, localTrade, "the nearby trade appears as part of the same reading episode")
for _, item in ipairs(ns.Timeline.For(guid)) do
    Check(item.row ~= localTrade, "the trade does not also appear as a separate episode")
end

Section("participant dates and old sessions are safe to read")
do
    local begin = ns.DayStart(mock.now) - 300
    local own = Session(begin, begin + 1200)
    own.participants[guid].since = begin + 900
    Eq(Find(own).time, begin + 900, "the other person's session starts on the day they joined")
    ns.db.journey[ns.ownGUID] = { segments = {
        { kind = "stop", from = begin, to = begin + 700, mapID = 1412, subZone = "Red Rocks" },
        { kind = "stop", from = begin + 900, to = begin + 1200, mapID = 1413, subZone = "The Crossroads" },
    } }
    local zones = ns.Timeline.Zones(own, nil, own.participants[guid])
    Eq(#zones.zones, 1, "the late arrival's route omits the earlier stop")
    Eq(zones.first, ns.MapName(1413), "only the recorded location after their arrival is shown")
    local legacyStart = now + 7200
    mock.now = legacyStart + 120
    local older = Session(legacyStart, legacyStart + 100)
    older.participants[guid].since = nil
    local handoff = ns.Interactions.Add(guid, "trade", { session = false, time = legacyStart - 30,
        where = { zone = "Westfall" }, context = { tradeId = 459 } })
    local join = ns.Interactions.Add(guid, "group_join", { session = false, time = legacyStart - 10 })
    Eq(Find(older).time, legacyStart, "a legacy entry keeps the only dated beginning available")
    Eq(Find(handoff).row, handoff, "the nearby exchange is separately readable")
    Eq(Find(join).row, join, "the earlier join cannot be assigned to the undated participant span")
end
