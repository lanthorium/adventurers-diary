-- Instance visits (INS-1): ids, who was in them, and forgetting (PRV-3).
-- How they show on the timeline is in timeline.lua.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()
local Instances = ns.Instances

local A, B = F.STRANGER.guid, F.GARRICK.guid

local function Member(guid, first)
    return { guid = guid, first = first }
end

--------------------------------------------------------------------------
Section("visits get ids from meta.nextVisitId")

Eq(ns.db.meta.nextVisitId, 1, "nextVisitId is not in the schema's defaults")

local wc = Instances.New({ name = "Wailing Caverns", startedAt = 100, endedAt = 200,
    members = { Member(A, "Bram"), Member(B, "Garrick") } })
local rfk = Instances.New({ name = "Razorfen Kraul", startedAt = 300, members = { Member(A, "Bram") } })
Eq(wc.id, 1, "first visit id")
Eq(rfk.id, 2, "second visit id")
Eq(ns.db.meta.nextVisitId, 3, "the counter did not move on")
Eq(ns.db.instances[1], wc, "a visit is not stored under its id")
Eq(wc.me, F.SELF.guid, "a visit does not record which of the user's characters was there")
Eq(#Instances.All(), 2, "All")

--------------------------------------------------------------------------
Section("For: the visits someone was in")

Eq(#Instances.For(A), 2, "visits with A")
local withB = Instances.For(B)
Eq(#withB, 1, "visits with B")
Eq(withB[1], wc, "B's visit")
Eq(#Instances.For(F.PUG.guid), 0, "visits with someone who was in none")
Eq(#Instances.For(mock.secret("Player-1-2")), 0, "a secret GUID matched")
Eq(#Instances.For(nil), 0, "nil matched")

--------------------------------------------------------------------------
Section("forgetting (PRV-3)")

-- Through the registry, as Characters.Forget walks it: the person leaves
-- the member list, the visit stays.
ns.Characters.Observe(B, { first = "Garrick", surname = "Fallow" })
ns.Characters.Forget(B)
Eq(#Instances.For(B), 0, "a forgotten person is still in a visit")
Eq(#wc.members, 1, "forgetting B took someone else too")
Eq(ns.db.instances[1], wc, "forgetting a member dropped the visit")

Eq(Instances.Remove(2), true, "Remove")
Eq(Instances.Remove(2), false, "Remove twice")
Eq(#Instances.All(), 1, "Remove left the visit")

Instances.New({ name = "Ragefire Chasm", startedAt = 400, members = {} })
Eq(ns.db.meta.nextVisitId, 4, "a removed id was given out again")
ns.ForgetEverywhere(nil)
Eq(next(ns.db.instances), nil, "forgetting everyone left visits")

Section("a late killer update keeps the closed visit's earlier evidence")
local at = mock.now
local visit = Instances.Enter({ instanceID = 43, name = "Wailing Caverns", instanceType = "party" }, at)
local death = assert(Instances.Death(ns.ownGUID, nil, at + 60))
Instances.Close(at + 120)
local ref, owner = ns.History.Ref(visit, "visits"), ns.ownGUID
local earlier = assert(ns.HistoryRevisions.Current(owner))
Check(not ns.History.ResolveAt(owner, ref, earlier).record.deathLog[1].killer, "earlier knowledge lacks the new attribution")
mock.now = at + 180
Instances.SetKiller(death, { name = "A Druid of the Fang", npcID = 3840 })
local later = assert(ns.HistoryRevisions.Current(owner))
Check(later ~= earlier, "the closed visit updates before any live history query")
Eq(ns.History.ResolveAt(owner, ref, later).record.deathLog[1].killer.npcID, 3840, "the exact visit has the new attribution")
Eq(ns.History.ResolveAt(owner, ref, earlier).record.deathLog[1].killer, nil, "the archived original remains detached")

Section("a retry can record that the same wiped party was alive")
local status
GetNumGroupMembers = function() return 3 end
IsInRaid = function() return false end
UnitIsVisible = function(unit) return UnitExists(unit) end
UnitIsDeadOrGhost = function(unit) return status[unit] end
local function Encounter(variant)
    local id, name = 3493, "Faldrim Anvilmar"
    local start = mock.now + 180
    mock.now = start
    local visit = Instances.Enter({ instanceID = 3065, name = "The Hall of Thanes", instanceType = "party" }, start)
    mock.SetUnit("party1", F.STRANGER)
    mock.SetUnit("party2", F.GARRICK)
    status = { player = false, party1 = false, party2 = false }
    mock.fire("ENCOUNTER_START", id, name, 1, 3)
    mock.now = start + 40
    status = { player = true, party1 = true, party2 = true }
    mock.fire("ENCOUNTER_END", id, name, 1, 3, 0)
    local failed = assert(visit.pulls[1])
    Check(failed.groupDown, "the failed pull establishes the wipe")

    mock.now = start + 80
    status = { player = false, party1 = false, party2 = false }
    mock.SetUnit("party1", F.GARRICK)
    mock.SetUnit("party2", variant == "replacement" and F.PUG or F.STRANGER)
    if variant == "unreadable" then status.party2 = mock.secret(false) end
    if variant == "still down" then status.party2 = true end
    mock.fire("ENCOUNTER_START", id, name, 1, 3)
    mock.now = start + 120
    mock.fire("ENCOUNTER_END", id, name, 1, 3, 1)
    local retry = assert(visit.pulls[2])
    Check(retry.startObserved, "the retry has a confirmed result")
    Instances.Close(mock.now)
    return visit, failed, retry
end

local run, failed, won = Encounter("same")
local proof = won.groupRecovery
Check(proof and run.pulls[proof.wipeIndex] == failed and proof.wipeStart == failed.start and proof.wipeEnd == failed.stop,
    "the reordered party was fully alive at the observed retry and the exact wipe is saved")
Check(proof and proof.members and proof.members[F.STRANGER.guid] and proof.members[F.GARRICK.guid]
    and not proof.members[owner], "the recovery identifies the observed companions, excluding the narrator")
local snapshot = ns.History.ResolveAt(owner, ns.History.Ref(run, "visits"), ns.HistoryRevisions.Current(owner))
Check(snapshot and snapshot.record.pulls[2].groupRecovery
    and snapshot.record.pulls[2].groupRecovery.wipeEnd == failed.stop,
    "the persisted visit revision carries the recovery proof")
for _, variant in ipairs({ "replacement", "unreadable", "still down" }) do
    local _, _, retry = Encounter(variant)
    Eq(retry.groupRecovery, nil, variant .. " cannot establish a full recovery of the original party")
end
Instances.Forget(F.STRANGER.guid)
Check(proof.members[F.STRANGER.guid] == nil and proof.members[F.GARRICK.guid] and proof.memberCount == 2,
    "forgetting erases the companion and leaves no apparent complete roster")
