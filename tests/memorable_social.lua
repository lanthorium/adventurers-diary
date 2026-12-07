-- Social Fresh Ink from real roster and kill events. The expected rules
-- below come from the player scenarios, not from the source predicates.
local T = ...
local ns = T.Boot()
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local companion, guid = F.STRANGER, F.STRANGER.guid
local player, day = ns.ownGUID, T.DAY
local notices, start = {}, 1810000000

ns.On("SD_MEMORY_COMMITTED", function(_, notice)
    notices[#notices + 1] = notice
end)

local function Past(daysAgo, seconds, me, sample)
    local since = mock.now - daysAgo * day
    return ns.Sessions.New({
        me = me or player, source = "group", startedAt = since, endedAt = since + seconds,
        sample = sample,
        participants = {
            [guid] = { since = since, last = since + seconds, seconds = seconds,
                near = { { since, since + seconds } }, zones = { "Mulgore" } },
        },
    })
end

local function InGroup(on)
    mock.groupSize = on and 2 or 0
    mock.SetUnit("party1", on and companion or nil)
    mock.fire("GROUP_ROSTER_UPDATE")
end

local function Reset(loadGrouped)
    mock.fire("PLAYER_LEAVING_WORLD")
    T.BlankDiary()
    wipe(ns.UI.Toast.queue)
    ns.UI.Toast.Dismiss()
    ns.SetSetting("toasts", true)
    ns.SetSetting("memorableEntries", true)
    ns.db.meta.greeted = {}
    ns.db.meta.openVisit = nil
    wipe(ns.db.instances)
    wipe(ns.db.memorable)
    notices, start = {}, start + 60 * day
    mock.now = start
    mock.resting = false
    mock.inInstance = false
    mock.SetUnit("target", nil)
    ns.Characters.Observe(guid, { first = "Bram", surname = "Redfen" })
    ns.Diary.Add(guid, { source = "test" })
    mock.timers = {}
    mock.groupSize = loadGrouped and 2 or 0
    mock.SetUnit("party1", loadGrouped and companion or nil)
    mock.fire("PLAYER_ENTERING_WORLD", true, false)
    mock.RunTimers()
end

local function Established()
    Past(26, 400)
    Past(20, 300)
end

local function Pulse(seconds)
    mock.now = start + seconds
    ns._test.TogetherTick()
end

local function Participant()
    local session = ns.Sessions.Current()
    return session and session.participants[guid], session
end

Section("returns are finalized after two minutes and open their saved session")
Reset()
Established()
InGroup(true)
Eq(#notices, 0, "a group join alone produced a special notice")
Eq(ns.UI.ReunionShowing(), nil, "the ordinary greeting appeared before the return was decided")
for _, seconds in ipairs({ 30, 60, 90, 119 }) do Pulse(seconds) end
Eq(#notices, 0, "a return qualified under two minutes")
Pulse(120)
Eq(#notices, 1, "a substantial return produced one notice")
local notice = notices[1]
local p, session = Participant()
Check(p.reunion and p.reunion.seconds == 120, "the return evidence was saved")
Eq(notice.source, "reunion", "return uses its own source")
Eq(notice.ref.sessionID, session.id, "return references its actual session")
Eq(notice.ref.personGUID, guid, "return references its actual participant")
local view = ns.Memorable.Resolve(notice)
Check(view.title:find("Bram", 1, true), "return names the recorded companion")
Eq(ns.UI.ReunionShowing(), nil, "the same return also showed an ordinary greeting")
Pulse(150)
Eq(#notices, 1, "another group pulse duplicated a return")

-- A real 14-day gap can recur within the 30-day pair cooldown.
InGroup(false)
ns.Sessions.Close(session)
mock.now = start + 16 * day
InGroup(true)
for _, seconds in ipairs({ 30, 60, 90, 120 }) do
    mock.now = start + 16 * day + seconds
    ns._test.TogetherTick()
end
Eq(#notices, 1, "a return repeated before the pair cooldown")

ns.Diary.Remove(guid, "purge")
Eq(ns.Memorable.Resolve(notice), nil, "forgotten companion left a resolvable return")

Section("short groupings restore the original quiet greeting")
Reset()
Established()
InGroup(true)
Pulse(30)
InGroup(false)
local quiet = ns.UI.ReunionShowing()
Check(quiet and quiet.guid == guid, "ordinary greeting disappeared after a brief join")
Eq(ns.db.meta.greeted[guid], start, "ordinary greeting lost its original join cooldown")
Eq(#notices, 0, "a brief group join became a reunion")

Section("prior duration, dates, ownership, and recent activity all matter")
Reset()
local sameDate = (mock.now - ns.DayStart(mock.now - 20 * day)) / day
Past(sameDate - 3 / 24, 500)
Past(sameDate - 8 / 24, 500)
Past(21, 299)
Past(26, 400, "Player-4620-00BA0001")
Past(28, 500, player, true)
InGroup(true)
Check(ns.UI.ReunionShowing(), "same-date or imported sessions deferred the ordinary greeting")
for _, seconds in ipairs({ 30, 60, 90, 120 }) do Pulse(seconds) end
Eq(#notices, 0, "unestablished companion qualified")

Reset()
Established()
Past(5, 121)
InGroup(true)
Check(ns.UI.ReunionShowing(), "a recent shared adventure deferred the ordinary greeting")
for _, seconds in ipairs({ 30, 60, 90, 120 }) do Pulse(seconds) end
Eq(#notices, 0, "a recent shared adventure was ignored")

Section("rest trips, baseline joins, inactive observers and disabled notices")
Reset()
Established()
mock.resting = true
InGroup(true)
Check(ns.UI.ReunionShowing(), "rest-area grouping interrupted the ordinary greeting")
for _, seconds in ipairs({ 30, 60, 90, 120 }) do Pulse(seconds) end
Eq(#notices, 0, "rest-area grouping produced a special notice")

Reset()
Established()
InGroup(true)
Pulse(30)
mock.fire("MERCHANT_SHOW")
mock.fire("MERCHANT_CLOSED")
for _, seconds in ipairs({ 60, 90, 120 }) do Pulse(seconds) end
Eq(#notices, 0, "a vendor visit produced a shared adventure notice")
Check(ns.UI.ReunionShowing(), "a vendor visit withheld the ordinary greeting")

Reset(true)
Established()
for _, seconds in ipairs({ 30, 60, 90, 120 }) do Pulse(seconds) end
Eq(#notices, 0, "the login roster became a fresh return")

Reset()
Established()
InGroup(true)
Pulse(30)
Pulse(130)
Eq(#notices, 0, "a missing presence observation was treated as continuous")
Check(ns.UI.ReunionShowing(), "loss of observation withheld the ordinary greeting")

Reset()
Established()
InGroup(true)
ns.SetSetting("memorableEntries", false)
Check(ns.UI.ReunionShowing(), "opting out did not restore the quiet greeting")
ns.SetSetting("memorableEntries", true)
for _, seconds in ipairs({ 30, 60, 90, 120 }) do Pulse(seconds) end
Check(Participant().reunion, "turning off the notice also stopped diary capture")
Eq(#notices, 0, "enabling the setting replayed the return after the quiet greeting")

local function Rare(npcID, serial, name, classification)
    local mob = ("Creature-0-4620-1-6-%d-%010X"):format(npcID, serial)
    mock.SetUnit("target", { guid = mob, name = { name }, isPlayer = false,
        classification = classification or "rare" })
    return mob
end

Section("rare alerts require a credited, named kill with a present established companion")
Reset()
Established()
ns.SetSetting("toasts", false)
-- This companion was seen recently. The rare cannot be a return too.
Past(2, 180)
InGroup(true)
local mob = Rare(9421, 1, "Dappled Prowler")
mock.fire("PLAYER_TARGET_CHANGED")
mock.fire("PARTY_KILL", "Player-4620-99999999", mob)
Eq(#notices, 0, "targeting or an uncredited rare became a notice")
mock.SetUnit("party1", F.Like(companion, { visible = false }))
mock.fire("PARTY_KILL", player, mob)
Eq(#notices, 0, "group membership alone counted as presence at the kill")
Eq(Participant().rares[1].role, "grouped", "membership is saved separately from presence")
mock.SetUnit("party1", companion)
mob = Rare(9421, 2, "Dappled Prowler")
mock.fire("PARTY_KILL", player, mob)
Eq(#notices, 1, "the first supported rare hunt was lost")
notice, p = notices[1], Participant()
Eq(notice.source, "rare-hunt", "rare uses its own source")
local record = p.rares[#p.rares]
Eq(record.confirmation, "PARTY_KILL", "confirmation was not saved with the rare")
Eq(record.role, "nearby", "a visible companion is an observer rather than the credited actor")
Eq(record.actorGUID, player, "the row retains the directly credited actor")
Eq(record.memorableID, notice.ref.recordID, "the notice did not identify the exact rare row")
Eq(ns.Memorable.Resolve(notice).context, "Dappled Prowler", "link lost the recorded rare name")
table.remove(p.rares, 1)
Eq(ns.Memorable.Resolve(notice).context, "Dappled Prowler", "link used a shifting array position")
mock.fire("PARTY_KILL", player, mob)
mock.fire("PARTY_KILL", player, Rare(9421, 3, "Dappled Prowler"))
mock.fire("PARTY_KILL", player, Rare(9422, 4, nil))
mock.fire("PARTY_KILL", player, Rare(9423, 5, "Cinder Colossus", "worldboss"))
Eq(#notices, 1, "repeat, anonymous, or world-boss records became rare alerts")
ns.Diary.Remove(guid, "purge")
Eq(ns.Memorable.Resolve(notice), nil, "forgotten companion left a resolvable rare alert")

Section("only the reported rare killer is credited with the blow")
Reset()
InGroup(true)
local other = F.PUG
ns.Characters.Observe(other.guid, { first = "Mira", surname = "Vale" })
ns.Diary.Add(other.guid, { quiet = true })
mock.groupSize = 3
mock.SetUnit("party2", F.Like(other, { visible = false }))
mock.fire("GROUP_ROSTER_UPDATE")
mock.fire("PARTY_KILL", other.guid, Rare(9424, 10, "Dappled Lynx"))
local observer, rareSession = Participant()
Eq(observer.rares[1].role, "nearby", "the observer does not inherit the killing blow")
Eq(observer.rares[1].actorGUID, other.guid, "the exact actor comes from the party-kill event")
Eq(rareSession.participants[other.guid].rares[1].role, "actor", "actual killing blow needs no proximity assumption")
ns.Sessions.Forget(other.guid)
Eq(observer.rares[1].actorGUID, nil, "forgotten actor is removed from other people's records")

Section("an explicit shared kill can finalize a return before two minutes")
Reset()
Established()
InGroup(true)
Pulse(15)
mob = Rare(9521, 9, "Fogwood Stalker")
mock.fire("PARTY_KILL", player, mob)
-- The core can see both post-save candidates under the same proven cause.
Eq(#notices, 2, "the reunion and rare did not report their common occurrence")
Eq(notices[1].source, "reunion", "the real encounter did not finalize the early return")
Eq(notices[1].causeKey, notices[2].causeKey, "one party kill did not share its actual cause")
Eq(Participant().reunion.encounter.name, "Fogwood Stalker", "return did not save the encounter name")
Eq(Participant().reunion.encounter.confirmation, "PARTY_KILL", "return did not save the encounter proof")
Eq(ns.UI.ReunionShowing(), nil, "the shared encounter also released the ordinary greeting")

Section("an instance encounter requires the companion at both observations")
Reset()
Established()
mock.inInstance, mock.instanceName, mock.instanceID = true, "The Hall of Thanes", 3065
mock.fire("ZONE_CHANGED_NEW_AREA")
InGroup(true)
Pulse(10)
mock.SetUnit("party1", F.Like(companion, { visible = false }))
mock.fire("ENCOUNTER_START", 3493, "Faldrim Anvilmar", 1, 5)
mock.SetUnit("party1", companion)
Pulse(20)
mock.fire("ENCOUNTER_END", 3493, "Faldrim Anvilmar", 1, 5, 1)
Eq(#notices, 0, "the companion was credited at a missed encounter start")
mock.fire("ENCOUNTER_START", 3493, "Faldrim Anvilmar", 1, 5)
Pulse(30)
mock.fire("ENCOUNTER_END", 3493, "Faldrim Anvilmar", 1, 5, 1)
Eq(#notices, 1, "the observed encounter did not finalize a shared return")
Eq(Participant().reunion.encounter.confirmation, "ENCOUNTER_END", "explicit instance confirmation was lost")
mock.fire("BOSS_KILL", 3493, "Faldrim Anvilmar")
Eq(#notices, 1, "duplicate instance result resurfaced the saved return")

local _, sharedVisit = ns.Instances.Inside()
local member
for _, participant in ipairs(sharedVisit.members) do
    if participant.guid == guid then member = participant end
end
local earlierPull = sharedVisit.pulls[#sharedVisit.pulls]
Check(ns.Instances.SharedEncounter(sharedVisit, member, earlierPull), "the first victory is a shared memory")
Pulse(40)
mock.fire("ENCOUNTER_START", 3494, "Second Test Boss", 1, 5)
Pulse(50)
mock.fire("ENCOUNTER_END", 3494, "Second Test Boss", 1, 5, 1)
local laterPull = sharedVisit.pulls[#sharedVisit.pulls]
Check(ns.Instances.SharedEncounter(sharedVisit, member, laterPull), "the second victory is also a shared memory")
Check(ns.Instances.SharedEncounter(sharedVisit, member, earlierPull), "the second victory preserves the first fight's evidence")
local visitRef = ns.History.Ref(sharedVisit, "visits")
local checkpoint = ns.History.ResolveAt(player, visitRef, ns.HistoryRevisions.Current(player))
local savedMember
for _, observed in pairs(checkpoint.record.members) do
    if observed.guid == guid then savedMember = observed end
end
Check(savedMember and savedMember.sharedEncounters[earlierPull.memorableID]
    and savedMember.sharedEncounters[laterPull.memorableID],
    "the visit revision preserves the evidence for both boss outcomes")
local legacyMember = { guid = guid, joined = member.joined, sharedEncounterAt = earlierPull.stop }
Check(ns.Instances.SharedEncounter(sharedVisit, legacyMember, earlierPull), "a legacy timestamp still supports its exact fight")
local sameSecond = { id = 3495, name = "Unconfirmed Test Boss", start = laterPull.start, stop = laterPull.stop, killed = true }
sharedVisit.pulls[#sharedVisit.pulls + 1] = sameSecond
Check(not ns.Instances.SharedEncounter(sharedVisit, member, sameSecond),
    "a timestamp cannot transfer another pull's participation to an unrelated boss")
Check(ns.Instances.SharedEncounter(sharedVisit, member, laterPull),
    "exact evidence still supports its own boss in an ambiguous second")
legacyMember.sharedEncounterAt = laterPull.stop
Check(not ns.Instances.SharedEncounter(sharedVisit, legacyMember, laterPull),
    "old saves cannot attribute a boss from an ambiguous timestamp")

Section("a short recent dungeon encounter breaks the return's 14-day gap")
Reset()
Established()
local recent = start - 9 * day
mock.now = recent
mock.inInstance, mock.instanceName, mock.instanceID = true, "The Hall of Thanes", 3065
mock.fire("ZONE_CHANGED_NEW_AREA")
InGroup(true)
local recentParticipant, recentSession = Participant()
mock.now = recent + 10
mock.fire("ENCOUNTER_START", 3493, "Faldrim Anvilmar", 1, 5)
mock.now = recent + 25
mock.fire("ENCOUNTER_END", 3493, "Faldrim Anvilmar", 1, 5, 1)
Eq(recentParticipant.reunion, nil, "the earlier outing was itself a substantial return")
Eq(recentParticipant.lastSharedEncounterAt, recent + 25, "the short outing lost its shared encounter evidence")
InGroup(false)
ns.Sessions.Close(recentSession)
mock.inInstance = false
mock.fire("ZONE_CHANGED_NEW_AREA")
ns.UI.Toast.Dismiss()

mock.now = start
InGroup(true)
Check(ns.UI.ReunionShowing(), "a recent shared encounter deferred the ordinary greeting")
for _, seconds in ipairs({ 30, 60, 90, 120 }) do Pulse(seconds) end
Eq(#notices, 0, "a recent shared encounter within 14 days was ignored")
