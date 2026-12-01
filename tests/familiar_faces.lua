local T = ...
local ns = T.Boot()
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local me, home, away = ns.ownGUID, 1412, 1411
local village = "Bloodhoof Village"
local base = ns.DayStart(mock.now) - 4 * ns.DAY + 9 * 3600
local trader, regular, stranger = F.STRANGER.guid, F.PUG.guid, F.GARRICK.guid

local function Observe(guid, name)
    ns.Characters.Observe(guid, { first = name })
end

local function Trade(guid, time, mapID, subZone)
    return ns.Interactions.Add(guid, "trade", { time = time, where = { mapID = mapID, subZone = subZone },
        context = { received = { { link = "Healing Potion", count = 3 } } } })
end

local function Seen(guid, time, mapID, subZone)
    ns.Sightings.Record(guid, { source = "target" }, { mapID = mapID, subZone = subZone }, time)
end

local function Stop(j, time, duration, mapID, subZone)
    j.segments[#j.segments + 1] = { kind = "stop", from = time, to = time + duration, mapID = mapID,
        subZone = subZone, x = 0.5, y = 0.5, r = 20 }
end

Section("three trips to the same town, with ordinary repeated encounters")
local journey = ns.Journey.Begin(me, base, 10, home)
Stop(journey, base, 900, home, village)
Stop(journey, base + 1000, 900, home, "Red Rocks")
Stop(journey, base + 2000, 900, home, village)
Stop(journey, base + 3000, 900, away)
Stop(journey, base + 4000, 900, home, village)
ns.Journey.Touch()
Observe(trader, "Bram")
local old = Trade(trader, base + 10, home)
Trade(trader, base + 20, home, village)
Seen(trader, base + 30, home, village)
local middle = Trade(trader, base + 2010, home)
local latest = Trade(trader, base + 4010, home, village)
Eq(latest.subZone, village, "the recorded trade lost its named place")
Check(old.subZone == nil and middle.subZone == nil, "fixture must cover the older row shape")
local faces = ns.FamiliarFaces.For(me, home, village)
Eq(#faces, 1, "one familiar face")
Eq(faces[1].guid, trader, "whose visits did we find?")
Eq(#faces[1].meetings, 3, "sightings and trades during one town stop counted more than once")
Eq(faces[1].meetings[1].row, latest, "latest trade lost")
Eq(faces[1].meetings[2].row, middle, "older trade did not inherit its place from the overlapping stop")
Eq(faces[1].meetings[3].time, base + 20, "a sighting hid the stronger trade from that visit")
Eq(#ns.FamiliarFaces.For(me, home)[1].meetings, 3, "zone view lost a documented return to the same town")
Eq(#ns.FamiliarFaces.For(me, home, "Red Rocks"), 0, "a known trade was reattributed to another stop")
Eq(ns.Diary.Get(trader), nil, "reading familiar faces inked a stranger")
Trade(trader, base + 1300, home, "Red Rocks")
Eq(#ns.FamiliarFaces.For(me, home)[1].meetings, 3, "meeting at the intervening stop hid the return to town")
local passerby = F.FRIEND.guid
Observe(passerby, "Numa")
Seen(passerby, base + 2010, home, village)
Seen(passerby, base + 4010, home, village)
Eq(#ns.Sightings.For(passerby), 1, "fixture must fold the sightings into one hour")
local sighted = ns.FamiliarFaces.For(me, home, village)[2]
Eq(sighted and sighted.guid, passerby, "folded sightings concealed a documented return")
Eq(sighted.meetings[1].time, base + 4010, "the time of the later sighting was lost")
ns.Characters.Forget(passerby)

Section("retained dates, overnight play and other characters")
Observe(regular, "Norwood")
Observe(stranger, "Garrick")
local evening = ns.DayStart(base + 2 * ns.DAY) - 2 * 3600
Stop(journey, evening, 5 * 3600, home, village)
ns.Journey.Touch()
Seen(regular, evening + 10, home, village)
Seen(regular, evening + 4 * 3600, home, village)
Trade(stranger, evening + 10, home, village)
local whisper = ns.Interactions.Add(stranger, "whisper_in",
    { time = evening + ns.DAY, where = { mapID = home, subZone = village } })
Eq(whisper.subZone, nil, "a remote whisper kept an unnecessary named location")
local alt = "Player-4707-ALT"
ns.ownGUID = alt
Trade(stranger, evening + ns.DAY + 30, home, village)
ns.ownGUID = me
Eq(#ns.FamiliarFaces.For(me, home), 1, "one continuous night, remote contact or an alt's trade looked like a return")
Seen(regular, evening + 2 * ns.DAY, home, village)
faces = ns.FamiliarFaces.For(me, home)
Eq(#faces, 2, "a later sighting on another retained date was ignored")
Eq(faces[2].guid, regular, "retained sightings must be readable")
Eq(#faces[2].meetings, 2, "the continuous overnight stop split into two visits")
Check(faces[2].meetings[1].sighting ~= nil and faces[2].meetings[1].row == nil, "a sighting was presented as an interaction")
ns.Characters.Forget(trader)
Eq(ns.FamiliarFaces.For(me, home)[1].guid, regular, "forgotten encounters stayed on the map")
