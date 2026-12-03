-- Grouping capture and the together sessions it opens.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local Whisper, Rows = T.Whisper, T.Rows
local ns = T.Boot()
local Latest, Tick = ns._test.LatestInteraction, ns._test.TogetherTick

local STRANGER, PUG, SELF = F.STRANGER, F.PUG, F.SELF
local GUID = STRANGER.guid

--------------------------------------------------------------------------
Section("grouping capture (INT-1)")

mock.now = 1790000000
mock.timers = {}  -- the login's; only the settle delay below should run

-- Until the roster has settled after login, a scan would read the whole group
-- as gone, so roster updates are ignored.
mock.fire("PLAYER_ENTERING_WORLD", true, false)
mock.groupSize = 2
mock.SetUnit("party1", STRANGER)
mock.fire("GROUP_ROSTER_UPDATE")
Eq(ns.Interactions.Count(GUID), 0, "the roster was scanned before it settled")

mock.RunTimers()
Eq(Rows(GUID, "group_join"), 1, "joining a group was not recorded")
Check(not (Latest(GUID).context or {}).observed, "the first readable roster does not date an observed join")
Check(ns.Roster.Has(GUID), "the group member is not in the roster")
Eq(Latest(GUID).theirLevel, 1, "their level on the join row")
Eq(ns.Sessions.Current(), nil, "a session opened with nobody from the diary (SES-1)")

mock.fire("GROUP_ROSTER_UPDATE")
Eq(Rows(GUID, "group_join"), 1, "a roster update with no change logged a join")

-- SES-3: a reload rebuilds the unit tokens from nothing. The persisted roster
-- keeps the group from being logged as joining all over again.
mock.fire("PLAYER_ENTERING_WORLD", false, true)
mock.RunTimers()
Eq(Rows(GUID, "group_join"), 1, "a reload logged the group joining again")

-- A member whose GUID reads as secret has not left.
mock.SetUnit("party1", F.Like(STRANGER, { guid = mock.secret(GUID) }))
mock.fire("GROUP_ROSTER_UPDATE")
Check(ns.Roster.Has(GUID), "an unreadable member was taken for gone")
Eq(Rows(GUID, "group_leave"), 0, "an unreadable member was logged as leaving")

mock.SetUnit("party1", nil)
mock.groupSize = 0
mock.fire("GROUP_ROSTER_UPDATE")
Eq(Rows(GUID, "group_leave"), 1, "leaving the group was not recorded")
Check(not ns.Roster.Has(GUID), "a departed member is still in the roster")
Check((Latest(GUID, "group_leave").context or {}).observed, "a live group departure lacks its readable baseline")

-- A roster older than the session gap says nothing about the group now: it is
-- dropped without inventing leave rows at the wrong time.
ns.db.meta.roster.members[GUID] = true
ns.db.meta.roster.time = mock.now - 2 * 3600
mock.fire("PLAYER_ENTERING_WORLD", true, false)
mock.RunTimers()
Eq(Rows(GUID, "group_leave"), 1, "a stale roster produced leave rows")
Check(not ns.Roster.Has(GUID), "a stale roster survived the login")

Section("the player's credited outdoor rare kill reaches their own outing")
local ownRare = "Creature-0-4620-1-6-3068-0000275F12"
local otherRare = "Creature-0-4620-1-6-3068-0000275F13"
local rare = { guid = ownRare, name = { "Mazzranache" }, classification = "rare" }
local j = ns.Journey.Kept()
Check(j and not ns.Sessions.Current(), "the player has a route without a shared session")
mock.SetUnit("target", rare)
mock.fire("PARTY_KILL", GUID, ownRare)
mock.fire("PARTY_KILL", SELF.guid, otherRare)
mock.fire("PARTY_KILL", SELF.guid, mock.secret(ownRare))
Eq(#ns.Journey.List(j, "ownRares"), 0, "unknown credit, a recycled token and a restricted victim are insufficient")
local formerSubZone = mock.subZone
mock.subZone = "Red Rocks"
mock.fire("PARTY_KILL", SELF.guid, ownRare)
mock.fire("PARTY_KILL", SELF.guid, ownRare)
mock.subZone = formerSubZone
local ownRares = ns.Journey.List(j, "ownRares")
Eq(#ownRares, 1, "a duplicate event does not create another kill")
Eq(ownRares[1].name, "Mazzranache", "the matched corpse gives the named rare")
local context = ns.JourneyRecap.Context(SELF.guid, mock.now + 1)
local entry = ns.JourneyRecap.Gather(j, mock.now, mock.now + 1, context)
local placeGrammar = ns.Locale.grammar.SUBZONES
ns.Locale.grammar.SUBZONES = { ["Red Rocks"] = { at = "an den Roten Felsen" } }
Check(table.concat(ns.UI.JourneyText.Lines(entry, mock.now), " "):find("I landed the killing blow on Mazzranache at Red Rocks.", 1, true),
    "an English journal fallback keeps the exact kill and its place in English")
ns.Locale.grammar.SUBZONES = placeGrammar
entry.ownRares[2] = { name = "Ashglow", t = mock.now }
Check(table.concat(ns.UI.JourneyText.Lines(entry, mock.now), " "):find("I landed killing blows on Mazzranache and Ashglow.", 1, true),
    "a summary gives distinct rare kills their own blows")
mock.SetUnit("target", nil)

--------------------------------------------------------------------------
Section("together sessions (SES-1 to SES-5)")

T.BlankDiary()
local t0 = mock.now
ns.Diary.Add(GUID, { source = "test" })

-- A whisper can come from anywhere: it never opens a session.
Whisper("CHAT_MSG_WHISPER", "up for Wailing Caverns?", "Bram Redfen", 700, GUID)
Eq(ns.Sessions.Current(), nil, "a whisper opened a session")
Eq(Latest(GUID).session, nil, "a whisper outside a session was stamped")

-- SES-2 step 1: grouping with a diary entry opens one.
mock.groupSize = 3
mock.SetUnit("party1", STRANGER)
mock.SetUnit("party2", PUG)
mock.fire("GROUP_ROSTER_UPDATE")

local s = ns.Sessions.Current()
Check(s, "grouping with a diary entry did not open a session")
Eq(s.source, "group", "session source")
Eq(s.startedAt, t0, "session start")
Eq(s.me, SELF.guid, "which of the user's characters was there (DAT-1)")
Eq(s.zones[1], "Mulgore", "the first zone")
Eq(s.myLevelStart, 70, "own level at the start")
Eq(s.others, 1, "the other group member was not counted")
Eq(s.participants[PUG.guid], nil, "somebody outside the diary became a participant")

local p = s.participants[GUID]
Check(p, "the diary entry is not a participant")
Eq(p.levelStart, 1, "their level at the start")
mock.SetUnit("target", rare)
mock.fire("PARTY_KILL", SELF.guid, ownRare)
Eq(p.rares and #p.rares or 0, 0, "a duplicate receipt after grouping does not become a shared kill")
mock.SetUnit("target", nil)
Eq(Latest(GUID, "group_join").session, s.id, "the join row was not stamped")
Eq(#ns.Sessions.Highlights(s), 0, "the session's own join row shown as a highlight")

-- Grouped time is credited on the tick.
mock.now = t0 + 600
Tick()
Eq(p.seconds, 600, "grouped time not credited")

-- SES-5: what happens during the session lives inside it.
ns.Interactions.Add(GUID, "trade", { context = {} })
local highlights = ns.Sessions.Highlights(s)
Eq(#highlights, 1, "the trade is not a highlight of the session")
Eq(highlights[1].type, "trade", "wrong highlight")
Eq(Latest(PUG.guid, "group_join").session, nil,
    "a row with somebody outside the diary was stamped")

-- SES-4: quests, zones, deaths, levels.
mock.fire("QUEST_TURNED_IN", 783, 0, 0)
Eq(p.quests and p.quests[1], 783, "quest turned in together not counted")

mock.zone = "Thunder Bluff"
mock.fire("ZONE_CHANGED_NEW_AREA")
Eq(s.zones[2], "Thunder Bluff", "zone change not recorded")
mock.fire("ZONE_CHANGED_NEW_AREA")
Eq(#s.zones, 2, "the same zone recorded twice in a row")
mock.zone = "Mulgore"
-- Walking to and fro across a border is not another place (21 Oct, in the
-- client: Stormwind City, Deeprun Tram, Stormwind City, ... up to forty).
mock.fire("ZONE_CHANGED_NEW_AREA")
mock.zone = "Thunder Bluff"
mock.fire("ZONE_CHANGED_NEW_AREA")
Eq(table.concat(s.zones, ","), "Mulgore,Thunder Bluff", "a zone come back to was written down again")
mock.zone = "Mulgore"

mock.fire("PLAYER_DEAD")
Eq(s.deaths[SELF.guid], 1, "own death not counted")
mock.fire("UNIT_DIED", GUID)
Eq(s.deaths[GUID], 1, "the participant's death not counted")
mock.fire("UNIT_DIED", PUG.guid)
Eq(s.deaths[PUG.guid], nil, "a non-participant's death counted")
mock.fire("UNIT_DIED", mock.secret(GUID))
Eq(s.deaths[GUID], 1, "a secret GUID's death counted")

mock.SetUnit("party1", F.Like(STRANGER, { level = 5 }))
mock.fire("UNIT_LEVEL", "party1")
Eq(p.levelEnd, 5, "their level at the end did not follow a level-up")

mock.fire("PLAYER_LEVEL_UP", 71)
Eq(s.myLevelEnd, 71, "own level at the end did not follow a level-up")

-- Rares and world bosses: PARTY_KILL plus a unit token still on the corpse.
local RARE = "Creature-0-4620-1-6-3068-00002C5F0C"
mock.SetUnit("target", {
    guid = RARE, name = { "Mazzranache" }, isPlayer = false, classification = "rare",
})
mock.fire("PARTY_KILL", SELF.guid, RARE)
Eq(p.rares and #p.rares, 1, "rare killed together not counted")
Eq(p.rares[1].name, "Mazzranache", "rare's name")
Eq(p.rares[1].npcID, 3068, "rare's npc id")

mock.SetUnit("target", {
    guid = "Creature-0-4620-1-6-2955-00002C5F0D", name = { "Plainstrider" },
    isPlayer = false,
})
mock.fire("PARTY_KILL", SELF.guid, "Creature-0-4620-1-6-2955-00002C5F0D")
Eq(#p.rares, 1, "an ordinary mob counted as a rare")

mock.SetUnit("target", {
    guid = RARE, name = { "Mazzranache" }, isPlayer = false, classification = "rare",
})
mock.fire("PARTY_KILL", "Player-4620-00EEEEEE", RARE)
Eq(#p.rares, 1, "a stranger's kill counted as ours")
mock.SetUnit("target", nil)

-- SES-3: a reload in the middle of a session changes nothing.
mock.now = t0 + 900
mock.fire("PLAYER_LOGOUT")
Eq(p.seconds, 900, "time up to the logout not credited")

mock.now = t0 + 930
mock.fire("PLAYER_LOGIN")
Eq(ns.Sessions.Current(), s, "a reload closed the session")
mock.fire("PLAYER_ENTERING_WORLD", false, true)
mock.RunTimers()
Eq(Rows(GUID, "group_join"), 1, "a reload logged a second join")

local count = 0
for _ in pairs(ns.db.sessions) do count = count + 1 end
Eq(count, 1, "a reload opened a second session")

mock.now = t0 + 960
Tick()
Eq(p.seconds, 930, "the time offline during the reload was credited")

-- SES-2 step 2 and 3: out of the group, seen nearby keeps it going; the gap
-- running out closes it, at the last moment together.
mock.groupSize = 0
mock.SetUnit("party1", nil)
mock.SetUnit("party2", nil)
mock.fire("GROUP_ROSTER_UPDATE")
Eq(Rows(GUID, "group_leave"), 1, "leaving the group mid-session not recorded")

mock.now = t0 + 960 + 600
Tick()
Check(ns.Sessions.Current(), "the session closed before the gap ran out")

mock.now = t0 + 960 + 900
mock.SetUnit("mouseover", STRANGER)
Tick()
Eq(p.last, t0 + 1860, "being seen nearby did not count as together")
mock.SetUnit("mouseover", nil)

mock.now = t0 + 1860 + 1300
Tick()
Eq(ns.Sessions.Current(), nil, "the session outlived the gap")
Eq(s.endedAt, t0 + 1860, "the session should end at the last moment together")
Eq(ns.Sessions.Duration(s), 1860, "duration")
Eq(ns.db.meta.openSession, nil, "the open-session pointer outlived the session")
Eq(p.done, nil, "a closed session kept its working flags")

-- An interaction that needs both players in one place opens a session too.
ns.Interactions.Add(GUID, "trade", {})
local s2 = ns.Sessions.Current()
Check(s2 and s2 ~= s, "a trade with a diary entry did not open a new session")
Eq(s2.source, "nearby", "a session opened by a trade is a nearby session")

-- A real logout closes it at the next login, at the last moment together.
mock.fire("PLAYER_LOGOUT")
mock.now = mock.now + 3600
mock.fire("PLAYER_LOGIN")
Eq(ns.Sessions.Current(), nil, "a session survived a long logout")
Eq(s2.endedAt, s2.startedAt, "a session closed at logout got the wrong end time")

-- Backfilled rows describe the past and open nothing now.
ns.Interactions.Add(GUID, "trade", { time = mock.now - 60 })
Eq(ns.Sessions.Current(), nil, "a backfilled row opened a session")

Eq(#ns.Sessions.For(GUID), 2, "sessions for the diary entry")
Eq(ns.Sessions.For(GUID)[1], s2, "sessions should be newest first")

SlashCmdList.ADVENTURERSDIARY("sessions")
SlashCmdList.ADVENTURERSDIARY("sessions Bram Redfen")

-- DIA-7's "delete everything" takes their sessions with them.
ns.Diary.Remove(GUID, "purge")
Eq(next(ns.db.sessions), nil, "purging the only participant left their sessions behind")

--------------------------------------------------------------------------
Section("Sessions.New, All, DeathCount and AroundAll")

T.BlankDiary()
local FRIEND = F.GARRICK.guid
ns.Characters.Observe(FRIEND, { first = "Garrick", surname = "Fallow" })
ns.Diary.Add(FRIEND, { source = "test" })
Eq(#ns.Sessions.For(FRIEND), 0, "setup: sessions with a new entry")  -- builds the index

-- Open: the next id, the pointer, the user's level now.
local nextId = ns.db.meta.nextSessionId
local open = ns.Sessions.New({ source = "nearby", id = 999 })
Eq(open.id, nextId, "New did not take the next id")
Eq(ns.db.sessions[nextId], open, "New did not store the session")
Eq(ns.db.meta.nextSessionId, nextId + 1, "the counter did not move on")
Eq(ns.Sessions.Current(), open, "a session without endedAt is not the open one")
Eq(open.myLevelStart, 70, "an open session does not start at the user's level")
Eq(open.me, F.SELF.guid, "which of the user's characters")
ns.Sessions.Close(open, open.startedAt)

-- Written after the fact (/sd testdata): closed, no level, and its
-- participants indexed at once.
local past = ns.Sessions.New({
    source = "group", test = true, startedAt = mock.now - 7200, endedAt = mock.now - 3600,
    participants = { [FRIEND] = { since = mock.now - 7200, last = mock.now - 3600, seconds = 3600 } },
    deaths = { [FRIEND] = 2, [F.SELF.guid] = 1 },
})
Eq(ns.Sessions.Current(), nil, "a closed session became the open one")
Eq(past.myLevelStart, nil, "a past session got today's level")
Eq(past.test, true, "the test mark was not kept")
Eq(past.others, 0, "the skeleton's defaults")
Eq(ns.Sessions.For(FRIEND)[1], past, "a written session is missing from the index")

local all = ns.Sessions.All()
Eq(#all, 2, "All")
Eq(all[1], open, "All is not newest first")

Eq(ns.Sessions.DeathCount(past), 3, "DeathCount")
Eq(ns.Sessions.DeathCount(open), 0, "DeathCount without deaths")

-- SES-9: two pulses are a glimpse; AroundFor leaves it out, AroundAll not.
ns.Sessions.Around(FRIEND, mock.now, "Mulgore")
ns.Sessions.Around(FRIEND, mock.now + 60, "Mulgore")
Eq(#ns.Sessions.AroundFor(FRIEND), 0, "a glimpse counted")
local stretches = ns.Sessions.AroundAll(FRIEND)
Eq(#stretches, 1, "AroundAll lost the glimpse")
Eq(stretches[1].count, 2, "the glimpse's pulses")
stretches[1] = nil
Eq(#ns.Sessions.AroundAll(FRIEND), 1, "AroundAll handed out the stored list")
Eq(#ns.Sessions.AroundAll(F.PUG.guid), 0, "AroundAll for someone never around")

--------------------------------------------------------------------------
Section("Core/Roster.lua without unit tokens, Sessions.MyLevel")

-- The diff alone, as Capture hands it over: who is readable, and whether
-- that is everyone.
T.BlankDiary()
local R1, R2 = "Player-4620-00RRRR01", "Player-4620-00RRRR02"
ns.Characters.Observe(R1, { first = "Roster", surname = "One", level = 30 })
ns.Characters.Observe(R2, { first = "Roster", surname = "Two" })
ns.Diary.Add(R1, { source = "test" })

local toasts = {}
local function Toast(_, guid, reason) toasts[#toasts + 1] = guid .. ":" .. reason end
ns.On("SD_REUNION", Toast)

local joined = ns.Roster.Update({ [R1] = { guild = true }, [R2] = {} }, true, true)
Eq(#joined, 2, "joins")
Check(ns.Roster.Has(R1) and ns.Roster.Has(R2), "joins not persisted")
Eq(table.concat(toasts, ","), R1 .. ":group", "SD_REUNION for the diary entry only")
Eq(Latest(R1).type, "group_join", "join row")
Eq(Latest(R1).theirLevel, 30, "join row level")
Eq(Latest(R1).context.raid, true, "raid on the join row")
Eq(Latest(R1).context.guild, true, "guild on the join row")
Check(Latest(R1).session and ns.Sessions.Current() and Latest(R1).session == ns.Sessions.Current().id,
    "the join row is not stamped with the session it opened")
Eq(ns.Roster.Members(), ns.db.meta.roster.members, "Members is the persisted set")
Eq(ns.db.meta.roster.time, mock.now, "Update did not touch the roster")

-- Incomplete: R2 unreadable, not gone. Complete: gone.
toasts = {}
ns.Roster.Update({ [R1] = {} }, false)
Check(ns.Roster.Has(R2), "an incomplete scan dropped a member")
Eq(Rows(R2, "group_leave"), 0, "an incomplete scan wrote a leave row")
ns.Roster.Update({ [R1] = {} }, true)
Check(not ns.Roster.Has(R2), "a complete scan kept a departed member")
Eq(Rows(R2, "group_leave"), 1, "no leave row")
Eq(#toasts, 0, "a member already in the roster was toasted again")
ns.Off("SD_REUNION", Toast)

-- A stale roster (another character) is dropped on ForgetStale.
ns.db.meta.roster.me = "Player-0000-OTHER"
ns.Roster.ForgetStale()
Check(not ns.Roster.Has(R1), "a roster of another character survived")
Eq(ns.db.meta.roster.me, ns.ownGUID, "ForgetStale did not claim the roster")

-- The user's level at the session's end, outside Together.
Check(ns.Sessions.MyLevel(72), "MyLevel with a session open")
Eq(ns.Sessions.Current().myLevelEnd, 72, "MyLevel")
Check(not ns.Sessions.MyLevel("72"), "MyLevel took a non-number")
Eq(ns.Sessions.Current().myLevelEnd, 72, "a non-number level was stored")
ns.Sessions.Close(ns.Sessions.Current())
Check(not ns.Sessions.MyLevel(73), "MyLevel without a session")

--------------------------------------------------------------------------
Section("a raid's roster burst is one scan")

do
    local realUpdate, scans = ns.Roster.Update, 0
    ns.Roster.Update = function(...) scans = scans + 1 return realUpdate(...) end
    mock.RunTimers()
    scans = 0
    mock.inRaid = true
    for _ = 1, 5 do mock.fire("GROUP_ROSTER_UPDATE") end
    Eq(scans, 0, "a raid scanned before its burst was over")
    mock.RunTimers()
    Eq(scans, 1, "a raid's burst was not one scan")
    mock.fire("GROUP_ROSTER_UPDATE")
    mock.RunTimers()
    Eq(scans, 2, "the next burst was not scanned")
    mock.inRaid = false
    scans = 0
    mock.fire("GROUP_ROSTER_UPDATE")
    Eq(scans, 1, "a party's update waited")
    ns.Roster.Update = realUpdate
end

--------------------------------------------------------------------------
Section("what's left of someone removed, once their record has gone")

do
    local GONE, KEPT = "Player-1-0000DEAD", GUID
    if not ns.Diary.IsDiary(KEPT) then ns.Diary.Add(KEPT, { source = "test" }) end
    ns.Characters.Get(KEPT).lastSeen = mock.now

    local shared = ns.Sessions.New({ startedAt = mock.now, source = "test" })
    shared.participants[GONE] = { last = mock.now }
    shared.participants[KEPT] = { last = mock.now }
    shared.deaths[GONE] = 1
    shared.deathLog = { { guid = GONE, time = mock.now }, { guid = KEPT, time = mock.now,
        killer = { guid = GONE, name = "Bramble" } } }
    local alone = ns.Sessions.New({ startedAt = mock.now, source = "test" })
    alone.participants[GONE] = { last = mock.now }
    ns.db.around[GONE] = { { start = mock.now, count = 3 } }
    ns.db.around[KEPT] = { { start = mock.now, count = 3 } }

    ns.Characters.Prune()
    Eq(shared.participants[GONE], nil, "a gone participant stayed")
    Check(shared.participants[KEPT], "a diary entry lost their session")
    Eq(shared.deaths[GONE], nil, "a gone participant's death count stayed")
    Eq(#shared.deathLog, 1, "their death stayed in the log")
    Eq(shared.deathLog[1].killer.name, "Bramble", "a death they caused lost its killer")
    Eq(ns.db.sessions[alone.id], nil, "a session left with nobody stayed")
    Eq(ns.db.around[GONE], nil, "their stretches stayed")
    Check(ns.db.around[KEPT], "a diary entry lost their stretches")
end

--------------------------------------------------------------------------
Section("near: a member grouped from across the map shares no place")

-- Grouped is together wherever each of them is (SES-1), but the session
-- only writes down the user's zone while somebody is drawn by the client
-- (6 Nov 2026, .claude/bugs.md: "Travelled from X to Y together" and the
-- toast's "last ... in Thunder Bluff" for a friend who was somewhere else).
do
    ns.Sessions.Forget(nil)
    ns.Roster.Update({}, true)
    mock.ClearUnits()
    mock.SetUnit("player", SELF)
    if not ns.Diary.IsDiary(GUID) then ns.Diary.Add(GUID, { source = "test" }) end
    ns._test.SettleGroup()
    local t1 = mock.now
    mock.zone = "Thunder Bluff"

    -- Invited from across the map: a session, but no place.
    mock.groupSize = 2
    mock.SetUnit("party1", F.Like(STRANGER, { visible = false }))
    mock.fire("GROUP_ROSTER_UPDATE")
    local s = ns.Sessions.Current()
    Check(s, "grouping from afar did not open a session")
    local p = s.participants[GUID]
    Eq(#s.zones, 0, "the user's zone was written down with nobody near")
    Eq(#p.near, 0, "a member across the map counted as near")

    -- The user moves about alone: the time counts, the places do not.
    mock.now = t1 + 600
    Tick()
    mock.zone = "Mulgore"
    mock.fire("ZONE_CHANGED_NEW_AREA")
    Eq(#s.zones, 0, "a zone reached alone was written down")
    Eq(p.seconds, 600, "grouped time across the map was not credited")
    Eq(ns.People.Stats(GUID).lastZone, nil, "where the user was alone became where they last met")

    -- They meet: the zone is the session's, and a stretch begins.
    mock.now = t1 + 900
    mock.SetUnit("party1", STRANGER)
    Tick()
    Eq(table.concat(s.zones, ","), "Mulgore", "the zone they met in was not written down")
    Eq(#p.near, 1, "meeting did not begin a stretch")
    Eq(p.near[1][1], t1 + 900, "the stretch's start")
    Eq(ns.People.Stats(GUID).lastZone, "Mulgore", "where they last met")

    -- The next pulse extends the stretch; a zone reached together counts.
    mock.now = t1 + 930
    Tick()
    Eq(p.near[1][2], t1 + 930, "the stretch did not follow the next pulse")
    mock.zone = "The Barrens"
    mock.fire("ZONE_CHANGED_NEW_AREA")
    Eq(table.concat(s.zones, ","), "Mulgore,The Barrens", "a zone reached together was not written down")

    -- Apart for longer than the near gap: a zone reached meanwhile is not
    -- the session's, and meeting again begins a second stretch.
    mock.SetUnit("party1", F.Like(STRANGER, { visible = false }))
    mock.now = t1 + 930 + 6 * 60
    Tick()
    mock.zone = "Durotar"
    mock.fire("ZONE_CHANGED_NEW_AREA")
    Eq(#s.zones, 2, "a zone reached apart was written down")
    mock.SetUnit("party1", STRANGER)
    mock.now = t1 + 930 + 7 * 60
    Tick()
    Eq(#p.near, 2, "meeting again after the gap did not begin a second stretch")
    Eq(p.near[2][1], t1 + 930 + 7 * 60, "the second stretch's start")
    Eq(ns.Sessions.NearStretches(s, p), p.near, "a participant's stretches")
    Eq(#ns.Sessions.NearStretches(s), 2, "the session's stretches")

    -- A participant from before `near` was kept reads as near throughout.
    local OLD = "Player-4620-0000AA01"
    s.participants[OLD] = { since = t1, last = t1, seconds = 0 }
    Eq(ns.Sessions.NearStretches(s, s.participants[OLD]), nil, "an old participant's stretches")
    s.participants[OLD] = nil

    mock.groupSize = 0
    mock.SetUnit("party1", nil)
    mock.fire("GROUP_ROSTER_UPDATE")
    mock.zone = "Mulgore"
end

-- Two diary entries in one group, one beside the user and one across the
-- map: each has their own zones, so "where you last met" is theirs alone.
do
    ns.Sessions.Forget(nil)
    ns.Characters.Observe(PUG.guid, { first = "Tullus", surname = "Pike" })
    ns.Diary.Add(PUG.guid, { source = "test" })
    local t2 = mock.now + 3600
    mock.now = t2
    mock.zone = "Mulgore"
    mock.groupSize = 3
    mock.SetUnit("party1", STRANGER)
    mock.SetUnit("party2", F.Like(PUG, { visible = false }))
    mock.fire("GROUP_ROSTER_UPDATE")
    local s = ns.Sessions.Current()
    Check(s, "setup: no session")
    local a, b = s.participants[GUID], s.participants[PUG.guid]
    Check(a and b, "setup: both entries are not participants")
    Eq(table.concat(a.zones, ","), "Mulgore", "the near entry's zones")
    Eq(#b.zones, 0, "the far entry was given the near one's zone")
    Eq(table.concat(s.zones, ","), "Mulgore", "the session's zones")
    Eq(ns.People.Stats(GUID).lastZone, "Mulgore", "where the near entry was last met")
    Eq(ns.People.Stats(PUG.guid).lastZone, nil, "the far entry was last met where the near one was")

    -- The far one arrives in the next zone: that one is theirs, not the one before.
    mock.now = t2 + 60
    mock.zone = "The Barrens"
    mock.SetUnit("party2", PUG)
    Tick()
    Eq(table.concat(a.zones, ","), "Mulgore,The Barrens", "the near entry's zones after the move")
    Eq(table.concat(b.zones, ","), "The Barrens", "the late entry's zones")
    Eq(ns.People.Stats(PUG.guid).lastZone, "The Barrens", "where the late entry was last met")
    Eq(ns.People.Stats(PUG.guid).firstZone, "The Barrens", "where the late entry was first met")
    Eq(#ns.Sessions.NearStretches(s), 1, "everyone's stretches overlapping were not merged")

    -- A participant from before `near` was kept gets their first observed
    -- stretch at the sample, without assuming anything about the older time.
    b.near, b.zones = nil, nil
    Eq(ns.Sessions.NearStretches(s, b), nil, "an old participant's stretches")
    mock.now = t2 + 90
    Tick()
    Eq(b.near and #b.near, 1, "an old participant did not get a stretch")
    Eq(b.near[1][1], t2 + 90, "an old participant inherited unobserved time")
    Eq(b.near[1][2], t2 + 90, "an old participant's stretch does not reach the pulse")
    Eq(table.concat(b.zones, ","), "The Barrens", "an old participant inherited the group's earlier zones")

    -- Being in the dungeon party does not place someone inside.
    mock.now = t2 + 120
    mock.SetUnit("party2", F.Like(PUG, { visible = false }))
    ns.Instances.Enter({ instanceID = 43, name = "Wailing Caverns", instanceType = "party" }, mock.now)
    mock.zone = "Wailing Caverns"
    Tick()
    Eq(b.near[1][2], t2 + 90, "an unseen grouped member inside an instance was counted as near")
    Eq(b.zones[#b.zones], "The Barrens", "the instance was falsely added to a far member's places")
    ns.Instances.Leave(mock.now)
    mock.zone = "The Barrens"
    mock.now = t2 + 120 + 6 * 60
    Tick()
    Eq(b.near[1][2], t2 + 90, "a far member outside the instance was still near")

    mock.groupSize = 0
    mock.SetUnit("party1", nil)
    mock.SetUnit("party2", nil)
    mock.fire("GROUP_ROSTER_UPDATE")
    ns.Diary.Remove(PUG.guid)
    mock.zone = "Mulgore"
end

Section("own milestones preserve exact nearby evidence separately from membership")
do
    T.BlankDiary()
    mock.ClearUnits()
    mock.SetUnit("player", SELF)
    mock.groupSize = 3
    ns._test.SettleGroup()
    for _, f in ipairs({ STRANGER, PUG }) do
        ns.Characters.Observe(f.guid, { first = "Dara", surname = "Vale" })
        ns.Diary.Add(f.guid, { quiet = true })
    end
    mock.SetUnit("party1", STRANGER)
    mock.SetUnit("party2", F.Like(PUG, { visible = false }))
    mock.fire("GROUP_ROSTER_UPDATE")
    local s = ns.Sessions.Current()
    local prior = C_QuestLog.GetTitleForQuestID
    C_QuestLog.GetTitleForQuestID = function(id) if id == 794 then return "A Day on the Road" end end
    local at = mock.now
    mock.fire("QUEST_TURNED_IN", 794)
    mock.now = mock.now + 8
    mock.fire("QUEST_TURNED_IN", 794)
    mock.fire("QUEST_TURNED_IN", mock.secret(795))
    C_QuestLog.GetTitleForQuestID = prior
    local nearby = ns.Sessions.QuestTurnIns(s, GUID)
    local remote = ns.Sessions.QuestTurnIns(s, PUG.guid)
    Eq(#nearby, 2, "each repeatable turn-in has one observed record")
    Eq(nearby[1], remote[1], "the same own turn-in is stored once")
    Eq(nearby[1].title, "A Day on the Road", "the title was read at capture")
    Eq(nearby[1].t, at, "the turn-in time was preserved")
    Eq(nearby[2].t, at + 8, "the second turn-in retains its own time")
    Eq(nearby[1].participants[GUID], "nearby", "visible member's role")
    Eq(nearby[1].participants[PUG.guid], "grouped", "remote member's role")
    Eq(#ns.Sessions.QuestTurnIns({}, GUID), 0, "old untimed counts do not become witnessed records")
    mock.fire("PLAYER_LEVEL_UP", 19)
    local levels = ns.Sessions.LevelMilestones(s, GUID)
    Eq(levels[1].level, 19, "the player level was observed")
    Eq(levels[1].t, mock.now, "the level has the event's time")
    Eq(#ns.Sessions.LevelMilestones(s, PUG.guid), 0, "the remote member did not witness the level")

    ns.Sessions.Forget(GUID)
    Eq(nearby[1].participants[GUID], nil, "the forgotten person is no longer associated with the turn-in")
    Eq(nearby[1].participants[PUG.guid], "grouped", "the other participant retains their own observation")
    Eq(#s.levelUps, 0, "no relationship evidence remains for that level")
    mock.groupSize = 0
    mock.ClearUnits()
    mock.SetUnit("player", SELF)
    mock.fire("GROUP_ROSTER_UPDATE")
end

--------------------------------------------------------------------------
Section("group identities that resolve after the roster event")

do
    local function Pulse()
        for _, ticker in ipairs(mock.tickers) do
            if ticker.interval == 30 then
                ticker.fn()
                return
            end
        end
        error("the shared 30-second ticker is missing")
    end

    for _, raid in ipairs({ false, true }) do
        T.BlankDiary()
        mock.ClearUnits()
        mock.SetUnit("player", SELF)
        mock.inRaid, mock.groupSize = raid, 2
        ns._test.SettleGroup()

        local guid = raid and "Player-4620-00EEEE06" or "Player-4620-00EEEE05"
        local member = F.Player{ guid = guid, "Rowan", "Reed", level = 20 }
        local unit = raid and "raid2" or "party1"
        if raid then mock.SetUnit("raid1", SELF) end
        ns.Characters.Observe(guid, { first = "Rowan", surname = "Reed" })
        ns.Diary.Add(guid, { source = "test" })
        mock.SetUnit(unit, F.Like(member, { guid = mock.secret(guid) }))
        mock.fire("GROUP_ROSTER_UPDATE")
        mock.RunTimers()
        mock.now = mock.now + 30
        Pulse()
        Eq(Rows(guid, "group_join"), 0, "an unreadable group member was recorded")

        -- No new roster event arrives when the identity becomes readable.
        mock.SetUnit(unit, member)
        mock.now = mock.now + 30
        Pulse()
        Eq(Rows(guid, "group_join"), 1, "a late group identity was never recorded")
        Check(ns.Roster.Has(guid), "the late member is missing from the roster")
        local session = ns.Sessions.Current()
        Check(session and session.participants[guid], "the late diary member opened no session")
        Eq(Latest(guid, "group_join").session, session.id, "the recovered join has no session")
        Eq((Latest(guid, "group_join").context or {}).raid, raid or nil, "the recovered join's group kind")

        mock.now = mock.now + 30
        Pulse()
        Eq(Rows(guid, "group_join"), 1, "the recovery scan duplicated a join")
        mock.SetUnit(unit, F.Like(member, { guid = mock.secret(guid) }))
        mock.now = mock.now + 30
        Pulse()
        Eq(Rows(guid, "group_leave"), 0, "a temporarily unreadable member was logged as leaving")
        Check(ns.Roster.Has(guid), "a temporarily unreadable member was removed")

        mock.SetUnit(unit, nil)
        mock.groupSize = 0
        mock.now = mock.now + 30
        Pulse()
        Eq(Rows(guid, "group_leave"), 1, "a missed departure event left the member grouped")
        Check(not ns.Roster.Has(guid), "the departed member remains in the roster")
        mock.now = mock.now + 30
        Pulse()
        Eq(Rows(guid, "group_leave"), 1, "the recovery scan duplicated a departure")
        mock.inRaid = false
    end

    T.BlankDiary()
    mock.ClearUnits()
    mock.SetUnit("player", SELF)
    mock.groupSize = 2
    local guid = "Player-4620-00EEEE07"
    mock.SetUnit("party1", F.Player{ guid = guid, UNKNOWNOBJECT })
    mock.fire("GROUP_ROSTER_UPDATE")
    Eq(Rows(guid, "group_join"), 1, "a readable GUID with an unresolved name was skipped")
    Eq(ns.Characters.FullName(guid), nil, "the placeholder name was stored")

    mock.SetUnit("party1", F.Player{ guid = guid, "Willow", "Brook", level = 20 })
    mock.now = mock.now + 30
    Pulse()
    Eq(ns.Characters.FullName(guid), "Willow Brook", "the group name never recovered")
    Eq(Rows(guid, "group_join"), 1, "resolving the name duplicated the join")
    mock.SetUnit("party1", nil)
    mock.groupSize = 0
    mock.now = mock.now + 30
    Pulse()
end

Section("adding someone during the same group preserves one meeting")
do
    T.BlankDiary()
    local ally, newcomer = PUG.guid, GUID
    ns.Characters.Observe(ally, { first = "Rowan", surname = "Reed" })
    ns.Characters.Observe(newcomer, { first = "Willow", surname = "Brook", level = 20 })
    ns.Diary.Add(ally, { source = "test", quiet = true })
    local party = { [ally] = { near = true } }
    local start = mock.now
    ns.Roster.Update(party, true)
    local session = ns.Sessions.Current()

    mock.now = start + 7 * 60
    party[newcomer] = { near = true }
    ns.Roster.Update(party, true, nil, true)
    local join = Latest(newcomer, "group_join")
    Eq(join.context.observed, true, "an observed live join has exact timing evidence even before the person is in the diary")
    Eq(join.session, nil, "the first join is buffered before adding the newcomer")

    mock.now = start + 12 * 60
    ns.Diary.Add(newcomer, { source = "test", quiet = true })
    ns.Roster.Update(party, true)
    mock.now = start + 13 * 60
    local visit = ns.Instances.Enter({ instanceID = 999, name = "Bramble Caverns", instanceType = "party" })
    ns.Roster.Update(party, true)
    mock.now = mock.now + 180
    ns.Roster.Update(party, true)

    local stats = ns.People.Stats(newcomer)
    Eq(stats.timesMet, 1, "the buffered join and the ongoing group are one meeting")
    Eq(stats.firstMet, join.time, "the earlier recorded join still supplies the first meeting")
    Eq(stats.lastMet, mock.now, "the session still supplies the last meeting")
    Eq(stats.seconds, session.participants[newcomer].seconds, "the join did not inflate time together")
    Eq(ns.People.Index()[newcomer].timesMet, 1, "the full index agrees with the individual profile")
    local heading, strokes = ns.UI.PersonText.Tally(stats)
    Eq(heading, "Met once", "the profile shows one meeting")
    Eq(strokes, 1, "the tally draws one stroke")

    local run, looseJoin
    for _, item in ipairs(ns.Timeline.For(newcomer)) do
        looseJoin = looseJoin or item.row == join
        if item.session == session then Eq(item.time, join.time, "their timeline starts at their own join") end
        for _, child in ipairs(item.all or {}) do
            if child.visit == visit then run = child.visit end
        end
    end
    Eq(run, visit, "the dungeon remains part of the same session")
    Check(not looseJoin, "the same group is not repeated as a standalone meeting")
    Eq(join.session, nil, "reading the profile did not rewrite the buffered record")

    ns.Instances.Leave(mock.now)
    ns.Instances.Close(mock.now)
    ns.Roster.Update({}, true)
    ns.Sessions.Close(session)
    mock.now = mock.now + 60
    ns.Roster.Update(party, true)
    Eq(ns.People.Stats(newcomer).timesMet, 2, "a new group session still counts separately")
end

Section("buffered joins stay separate when the party history does")
do
    T.BlankDiary()
    local start = mock.now
    local function Join(at, owner)
        mock.now = at
        local row = ns.Interactions.Add(GUID, "group_join", { session = false })
        row.me = owner or ns.ownGUID
        return row
    end
    local function GroupSession(at)
        ns.Sessions.New({ source = "group", startedAt = at, endedAt = at + 120,
            participants = { [GUID] = { since = at, last = at + 120, seconds = 120 } } })
    end
    ns.Characters.Observe(GUID, { first = "Willow", surname = "Brook" })
    ns.Diary.Add(GUID, { source = "test", quiet = true })
    local departed = Join(start)
    mock.now = start + 30
    ns.Interactions.Add(GUID, "group_leave", { session = false })
    GroupSession(start + 60)
    local other = Join(start + 90, "Player-4620-0D1A0001")
    GroupSession(start + 120)
    local stale = Join(start + 3600)
    GroupSession(stale.time + ns.Sessions.Gap() + 1)
    local long = Join(start + 7200)
    GroupSession(long.time + ns.Sessions.Gap() + 1)
    mock.now = long.time + ns.Sessions.Gap() + 180
    ns.Interactions.Add(GUID, "group_leave", { session = false })

    Eq(ns.People.Stats(GUID).timesMet, 7, "four sessions plus three distinct buffered joins")
    local loose = {}
    for _, item in ipairs(ns.Timeline.For(GUID)) do
        if item.row then loose[item.row] = true end
    end
    Check(loose[departed], "a known departure was bridged")
    Check(loose[other], "a different character's join was merged")
    Check(loose[stale], "an old join with missing departure evidence was assumed continuous")
    Check(not loose[long], "a recorded long group episode did not absorb its own join")
end

Section("a late add in the live party counts once before they leave")
do
    T.BlankDiary()
    ns.Characters.Observe(GUID, { first = "Willow", surname = "Brook" })
    local party = { [GUID] = { near = true } }
    ns.Roster.Update(party, true)
    mock.now = mock.now + ns.Sessions.Gap() + 60
    ns.Roster.Update(party, true)
    ns.Diary.Add(GUID, { source = "test", quiet = true })
    ns.Roster.Update(party, true)
    Eq(ns.People.Stats(GUID).timesMet, 1, "the live roster confirms the join even after a long delay")
    mock.now = mock.now + 60
    ns.Roster.Update({}, true)
    Eq(ns.People.Stats(GUID).timesMet, 1, "the recorded departure confirms the same meeting afterward")
end

Section("a roster departure breaks nearby time even if the group reforms")
do
    T.BlankDiary()
    ns.Characters.Observe(GUID, { first = "Fern", surname = "Walker" })
    ns.Diary.Add(GUID, { source = "test", quiet = true })
    local start = mock.now
    local party = { [GUID] = { near = true } }
    ns.Roster.Update(party, true)
    local session = ns.Sessions.Current()
    mock.now = start + 30
    ns.Sessions.Roster({ [GUID] = true }, function() return true end)
    mock.now = start + 60
    ns.Roster.Update({}, true)
    mock.now = start + 120
    ns.Roster.Update(party, true)
    Eq(ns.Sessions.Current(), session, "the retained session can span the break")
    local participant = session.participants[GUID]
    Eq(#participant.near, 2, "the departure starts a second nearby stretch")
    Eq(participant.seconds, 30, "credited time skips the interval without an observation")
    local recap, route = ns.JourneyRecap, { segments = {} }
    local function Gap()
        return recap.Gather(route, start + 70, start + 110, recap.Context(ns.ownGUID))
    end
    Eq(#Gap().people, 0, "the diary leaves the gap without company")
    participant.near = { { start, start + 120 } }
    Eq(#Gap().people, 0, "a legacy bridge across the same recorded departure is not treated as presence")
end
