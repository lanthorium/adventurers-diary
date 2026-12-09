-- Instance visits (INS-1), as prd.md's data model has them, and the one
-- visit open now (.claude/dungeon-visits-prd.md §4, §5, §18).
--
-- db.instances[visitId] = { id, me, instanceID, name, instanceType ("party"
-- or "raid"), difficulty, difficultyID, wing, startedAt, endedAt,
-- members = { { guid, first, surname, class, role, level, joined, left } },
-- with sharedEncounters keyed by confirmed pull ID and sharedEncounterAt for older readers,
-- and entryPartySince/entryPartySize when entry had an uninterrupted readable party, excluding self.
-- bossesKilled = { name, ... }, bossTotal, deaths, wipes, sessionIds,
-- spans = { { from, to, ghost, exitObserved } }, pulls = { { id, name, start, stop,
-- killed, outcome, signal, groupDown, groupRecovery, secret } }, deathLog = { { guid, time, killer, pull, fight } },
-- loot = { { guid, item, itemID, time } }, inferred = { [boss name] =
-- "loot" } (a kill only its loot told of), rolls = { { key, hkey, item,
-- itemID, time, need = { [guid] = roll, or true when only the choice was
-- said }, winner, winRoll, winNeed } } (group loot rolls, Need only),
-- pauses = { { from, to } } (the user's stretches out of combat inside,
-- between two fights, PAUSE.least seconds or longer; Combat), fighting
-- (true in a fight), calm (when the user's last fight ended) }.
--
-- Capture/Instances.lua tells this file what the client says (in, out, the
-- group, pulls, loot), and the deaths' capture tells it who died. The open
-- visit's id is meta.openVisit, so a /reload carries on with it. /sd
-- testdata writes visits through New, the timeline (TLN-4) reads them
-- through For, and Core/DungeonRun.lua places their moments on the map.

local addonName, ns = ...

local Instances = {}
ns.Instances = Instances
local deathVisit = setmetatable({}, { __mode = "kv" })

-- Out of the dungeon this long and the run is over (INS-7, INS-9): a ghost
-- run, a hearth to repair or a disconnect all come back sooner.
local GAP = 30 * 60
-- A visit with this much observed time inside is substantial even when
-- no other activity was captured.
local KEEP_SECONDS = 10 * 60
-- Caps, so one long night cannot grow a record without end.
local MAX_DEATHS, MAX_LOOT, MAX_PULLS, MAX_ROLLS = 60, 40, 60, 40
-- The user's pauses inside (Combat): a stretch out of combat between two
-- fights, kept when it lasted `least` seconds or more, at most `most` a
-- run. Only these: the clock (Core/DungeonRun.lua's Active) leaves out a
-- wait past two minutes, and a wipe's anchor starts again where the pause
-- after it ends; the fights themselves are not needed, and a run keeps a
-- few dozen pauses where it would keep hundreds of fights (3 Nov 2026).
local PAUSE = { least = 30, most = 200 }
Instances.PAUSE = PAUSE

Instances.GAP = GAP

-- Unit tooltips also ask about people who have never been in a visit. Build
-- the roster lookup once and refresh it only when membership can change.
local rosterIndex, indexedStore

local function VisitRosters(checkpoint)
    local store = ns.history.instances
    if rosterIndex and indexedStore == store then return rosterIndex end
    local index = {}
    for id, visit in pairs(store) do
        if checkpoint then checkpoint() end
        for _, member in ipairs(visit.members or {}) do
            if member.guid then ns.ListFor(index, member.guid)[id] = visit end
        end
    end
    rosterIndex, indexedStore = index, store
    return index
end

-- Stores a new visit under the next id and returns it. The caller's table is
-- kept, not copied: it is the record.
function Instances.New(visit)
    local meta = ns.db.meta
    local id = meta.nextVisitId or 1
    meta.nextVisitId = id + 1

    visit.id = id
    visit.me = visit.me or ns.ownGUID
    ns.history.instances[id] = visit
    rosterIndex = nil
    ns.TouchRelationshipEvidence()
    return visit
end

-- Every visit, in no particular order.
function Instances.All()
    local list = {}
    for _, visit in pairs(ns.history.instances) do list[#list + 1] = visit end
    return list
end

-- The visits a character was a member of, in no particular order.
function Instances.For(guid, checkpoint)
    guid = ns.SafeGUID(guid)
    local list = {}
    if not guid then return list end

    local store = ns.history.instances
    for id, visit in pairs(VisitRosters(checkpoint)[guid] or {}) do
        if checkpoint then checkpoint() end
        if store[id] == visit then list[#list + 1] = visit end
    end
    return list
end

-- The visit's own observation survives changes to the surrounding session.
-- Older visits can still prove an encounter through their linked session.
function Instances.SharedEncounter(visit, member, pull)
    if type(pull.start) ~= "number" or type(pull.stop) ~= "number"
        or not member.joined or member.joined > pull.start or (member.left and member.left < pull.stop) then return false end
    if pull.memorableID and member.sharedEncounters and member.sharedEncounters[pull.memorableID] then return true end
    local timestampMatch = member.sharedEncounterAt == pull.stop
    if not timestampMatch then
        for _, id in ipairs(visit.sessionIds or {}) do
            local session = ns.history.sessions[id]
            local p = session and session.me == visit.me and session.participants[member.guid]
            if p and p.lastSharedEncounterAt == pull.stop then
                timestampMatch = true
                break
            end
        end
    end
    if not timestampMatch then return false end

    -- Older evidence identifies a time. Two pulls can finish in that second.
    for _, other in ipairs(visit.pulls or {}) do
        if other ~= pull and other.stop == pull.stop then return false end
    end
    return true
end

-- A departing member and their replacement can appear on the same roster.
-- Exclude known handoffs. Older rosters can lack individual times, and a
-- member who rejoined has one interval spanning both appearances.
local function Together(a, b)
    return math.max(a.joined or 0, b.joined or 0) < math.min(a.left or math.huge, b.left or math.huge)
end

-- Keep a surname with the first name it belonged to if a player renamed.
local function FullRosterName(first, now, old)
    if first == now.first and now.surname and now.surname ~= "" then return ns.JoinName(first, now.surname) end
    if first == old.first and old.surname and old.surname ~= "" then return ns.JoinName(first, old.surname) end
    local known, surname = ns.Characters.Name(now.guid)
    return ns.JoinName(first, known == first and surname or nil)
end

-- Two names are enough to place the old run. Walk its saved roster in
-- order, so the same reference always introduces the same companions.
local function SharedPair(party, old)
    local shared, seen = {}, {}
    for _, member in ipairs(old.members or {}) do
        local now = party[member.guid]
        if now and not seen[member.guid] then
            seen[member.guid] = true
            local name = now.first or member.first or ns.Characters.Name(member.guid)
            if name and name ~= "" then
                for _, other in ipairs(shared) do
                    if Together(other.old, member) and Together(other.now, now) then
                        if other.name == name then
                            return { FullRosterName(other.name, other.now, other.old), FullRosterName(name, now, member) }
                        end
                        return { other.name, name }
                    end
                end
                shared[#shared + 1] = { old = member, now = now, name = name }
            end
        end
    end
end

function Instances.EarlierParty(visit)
    if not visit or not visit.startedAt or visit.instanceType == "raid" then return end
    local me = ns.SafeGUID(visit.me)
    if not me then return end
    local party, count = {}, 0
    for _, member in ipairs(visit.members or {}) do
        local guid = ns.SafeGUID(member.guid)
        if guid and guid ~= me and not party[guid] then
            party[guid], count = member, count + 1
        end
    end
    if count < 2 then return end
    local best, names
    for _, old in pairs(ns.history.instances) do
        if old.id ~= visit.id and old.me == me and old.instanceType ~= "raid" and old.startedAt
            and old.endedAt and old.startedAt < visit.startedAt and old.endedAt <= visit.startedAt
            and (not best or old.startedAt > best.startedAt or (old.startedAt == best.startedAt and old.id > best.id)) then
            local pair = SharedPair(party, old)
            if pair then best, names = old, pair end
        end
    end
    return best, names
end

-- One visit, by id. /sd testdata takes its made-up visits out this way.
function Instances.Remove(id)
    local visit = ns.history.instances[id]
    if not visit then return false end
    local ref = ns.History.Ref(visit, "visits")
    if ns.db.meta.openVisit == id then ns.db.meta.openVisit = nil end
    ns.history.instances[id] = nil
    rosterIndex = nil
    ns.TouchRelationshipEvidence()
    ns.History.WithdrawRevision(visit.me, ref)
    if ns.Memorable then ns.Memorable.Invalidate() end
    return true
end

--------------------------------------------------------------------------
-- The open visit
--------------------------------------------------------------------------

-- The visit open now, or nil. One of the user's other characters' visit is
-- not this one's.
function Instances.Current()
    local id = ns.db.meta.openVisit
    local visit = id and ns.history.instances[id]
    if not visit or visit.me ~= ns.ownGUID then return nil end
    return visit
end

local function Span(visit)
    local spans = visit.spans
    return spans and spans[#spans]
end

local function InterruptPull(visit, at)
    local pull = visit.pull and visit.pulls and visit.pulls[visit.pull]
    if pull and not pull.stop then
        pull.stop, pull.outcome, pull.interrupted = math.max(pull.start or at, at), "unknown", true
    end
    visit.pull = nil
end

-- Inside it now: the last span has no end.
function Instances.Inside()
    local visit = Instances.Current()
    local span = visit and Span(visit)
    return span ~= nil and span.to == nil, visit
end

local function Member(visit, guid)
    for _, m in ipairs(visit.members) do
        if m.guid == guid then return m end
    end
end

local function SecondsInside(visit, now)
    local n = 0
    for _, span in ipairs(visit.spans or {}) do
        n = n + math.max(0, (span.to or now) - span.from)
    end
    return n
end

-- A visit with more evidence than a doorway or roster observation. A
-- brief attempt can supply a passage even if its result was not recorded.
function Instances.Substantive(visit, now)
    return #(visit.pulls or {}) > 0 or #(visit.deathLog or {}) > 0
        or (visit.deaths or 0) > 0 or #(visit.loot or {}) > 0
        or SecondsInside(visit, now or ns.Now()) >= KEEP_SECONDS
end

-- Whether this is the first substantive visit for this character and dungeon,
-- and the most recent completed earlier visit that can establish a return.
function Instances.IsFirstDungeonRun(visit)
    if not (visit.instanceType == "party" and ns.JourneyID(visit.instanceID) and ns.SafeGUID(visit.me)
        and type(visit.startedAt) == "number" and ns.JourneyID(visit.id)
        and (Instances.Substantive(visit) or #(visit.bossesKilled or {}) > 0)) then return false end
    local seen, earlier
    for _, prior in pairs(ns.history.instances) do
        if prior.me == visit.me and prior.instanceID == visit.instanceID and prior.instanceType == "party" and ns.JourneyID(prior.id)
            and type(prior.startedAt) == "number" and (prior.startedAt < visit.startedAt
                or (prior.startedAt == visit.startedAt and prior.id < visit.id))
            and (Instances.Substantive(prior, visit.startedAt) or #(prior.bossesKilled or {}) > 0) then
            seen = true
            if type(prior.endedAt) == "number" and prior.startedAt < visit.startedAt and prior.startedAt <= prior.endedAt
                and prior.endedAt <= visit.startedAt and (not earlier or prior.startedAt > earlier.startedAt
                    or (prior.startedAt == earlier.startedAt and prior.id > earlier.id)) then earlier = prior end
        end
    end
    return not seen, earlier
end

-- Whether a run is worth keeping (INS-10). Membership still allows a
-- ledger entry, even when it cannot support a substantive outing passage.
local function Kept(visit, now)
    if #(visit.bossesKilled or {}) > 0 or Instances.Substantive(visit, now) then return true end
    if type(visit.inferred) == "table" and next(visit.inferred) then return true end
    if type(visit.route) == "table" and #visit.route > 0 then return true end
    for _, m in ipairs(visit.members or {}) do
        if m.guid ~= visit.me then return true end
    end
    return false
end
Instances.Kept = Kept

local function RecordKept(visit, now)
    if Kept(visit, now) then ns.History.RecordRevision(visit.me, visit, "visits") end
end

-- The run is over: it ends at the last time out, and a run not worth
-- keeping goes (the route keeps its dungeon segment either way).
function Instances.Close(now)
    local visit = Instances.Current()
    ns.db.meta.openVisit = nil
    if not visit then return nil end
    now = now or ns.Now()
    local span = Span(visit)
    if span and not span.to then span.to = now end
    visit.endedAt = span and span.to or now
    InterruptPull(visit, visit.endedAt)
    visit.calm, visit.fighting = nil, nil
    ns.TouchRelationshipEvidence()
    if not Kept(visit, now) then
        ns.history.instances[visit.id] = nil
        rosterIndex = nil
        ns.Debug("visit %d to %s: not kept (alone, no recorded activity, short)", visit.id, tostring(visit.name))
        return nil
    end
    ns.History.RecordRevision(visit.me, visit, "visits")
    return visit
end

-- In a party or raid instance (INS-6). The same one within GAP of leaving
-- it carries on (INS-7); another one, or a later return, is a new run.
-- `info` is { instanceID, name, instanceType, difficultyID, difficulty }.
function Instances.Enter(info, now)
    now = now or ns.Now()
    local visit = Instances.Current()
    local span = visit and Span(visit)
    if visit and visit.instanceID == info.instanceID
        and (not visit.instanceType or not info.instanceType or visit.instanceType == info.instanceType)
        and (not visit.difficultyID or not info.difficultyID or visit.difficultyID == info.difficultyID) then
        if span and not span.to then return visit end
        if span and now >= span.to and now - span.to <= GAP then
            span.ghostAtBoundary = nil
            visit.spans[#visit.spans + 1] = { from = now }
            RecordKept(visit, now)
            ns.TouchRelationshipEvidence()
            return visit
        end
    end
    if visit then Instances.Close(now) end

    visit = Instances.New({
        instanceID = info.instanceID, name = info.name, instanceType = info.instanceType,
        difficultyID = info.difficultyID, difficulty = info.difficulty,
        startedAt = now, members = {}, bossesKilled = {}, deaths = 0, wipes = 0,
        spans = { { from = now } }, pulls = {}, deathLog = {}, loot = {}, sessionIds = {},
        bossTotal = ns.Dungeons and ns.Dungeons.BossTotal(info.instanceID, info.difficultyID) or nil,
    })
    ns.db.meta.openVisit = visit.id
    local session = ns.Sessions.Current and ns.Sessions.Current()
    if session then visit.sessionIds[1] = session.id end
    ns.TouchRelationshipEvidence()
    return visit
end

-- Out of it (a loading screen, a hearth, released as a ghost). `ghost`: the
-- user left dead, so a corpse run follows (INS-32).
function Instances.Leave(now, ghost)
    local visit = Instances.Current()
    local span = visit and Span(visit)
    if not span then return end
    if span.to then
        if span.interrupted and span.ghostAtBoundary then
            span.ghostAtBoundary = nil
            span.ghost = ghost or nil
            RecordKept(visit, span.to)
            ns.TouchRelationshipEvidence()
        end
        return
    end
    span.to = now or ns.Now()
    span.exitObserved = true
    span.ghost = ghost or nil
    visit.endedAt = span.to
    InterruptPull(visit, span.to)
    -- A fight does not go on outside: the pause starts here (the time
    -- outside is no time inside, Core/DungeonRun.lua's Inside).
    if visit.fighting then
        visit.fighting, visit.calm = nil, span.to
    end
    RecordKept(visit, span.to)
    ns.TouchRelationshipEvidence()
end

-- A world boundary ends the observed interval. It does not prove the
-- player left the instance, died, or finished an open encounter.
local function LastObserved(visit, span)
    local last = span.from
    local function Include(at)
        if type(at) == "number" and at < math.huge and at > last then last = at end
    end
    Include(span.observedAt)
    for _, pull in ipairs(visit.pulls or {}) do
        Include(pull.start)
        Include(pull.stop)
    end
    for _, death in ipairs(visit.deathLog or {}) do Include(death.time) end
    for _, loot in ipairs(visit.loot or {}) do Include(loot.time) end
    return last
end

function Instances.Suspend(at, ghostAtBoundary)
    local visit = Instances.Current()
    local span = visit and Span(visit)
    if not span or span.to then return end
    span.to = math.max(span.from, at or LastObserved(visit, span))
    span.interrupted = true
    span.ghostAtBoundary = ghostAtBoundary or nil
    visit.endedAt = span.to
    InterruptPull(visit, span.to)
    visit.fighting, visit.calm = nil, nil
    RecordKept(visit, span.to)
    ns.TouchRelationshipEvidence()
end

function Instances.Observe(visit, now)
    local span = Span(visit)
    if span and not span.to and (not span.observedAt or now > span.observedAt) then
        span.observedAt = now
        if ns.History then ns.History.Invalidate() end
    end
end

-- The user went into a fight (`on`) or out of it, inside a run. Out of
-- one, the pause starts (visit.calm); into the next, it ends, and is kept
-- (visit.pauses) when it lasted PAUSE.least or more: the time between
-- fights, for Core/DungeonRun.lua's Active (a long wait is not progress
-- along the way). A pause before the run's first fight is not one (no
-- fight before it). Nothing outside a run.
function Instances.Combat(on, now)
    local inside, visit = Instances.Inside()
    if not inside then return end
    now = now or ns.Now()
    if on then
        if visit.fighting then return end
        local calm = visit.calm
        visit.fighting, visit.calm = true, nil
        if calm and now - calm >= PAUSE.least then
            visit.pauses = visit.pauses or {}
            if #visit.pauses < PAUSE.most then visit.pauses[#visit.pauses + 1] = { from = calm, to = now } end
        end
    elseif visit.fighting then
        visit.fighting, visit.calm = nil, now
    end
end

-- Out longer than GAP, or at login: a run left open ends.
function Instances.Expire(now)
    now = now or ns.Now()
    local visit = Instances.Current()
    if not visit then
        ns.db.meta.openVisit = nil
        return
    end
    local span = Span(visit)
    if span and span.to and now - span.to > GAP then Instances.Close(span.to) end
end

-- The game reset the instance: the next time in is a new run (INS-8).
function Instances.Reset(now)
    local inside = Instances.Inside()
    if not inside then Instances.Close(now) end
end

-- Who is in the group now, inside (INS-12): `group` is { [guid] = true }
-- for every readable member but the user. New ones join; the missing ones
-- leave, only when the scan was `complete` (a secret GUID is not a leave).
function Instances.Roster(group, complete, now, partySince, partySize)
    local inside, visit = Instances.Inside()
    if not inside then return end
    now = now or ns.Now()
    if visit.instanceType == "party" and now == visit.startedAt then
        if partySince and partySince < now and not visit.entryPartyUnreadable then
            visit.entryPartySince, visit.entryPartySize = partySince, partySize
        elseif not complete then
            visit.entryPartyUnreadable = true
            visit.entryPartySince, visit.entryPartySize = nil, nil
        end
    end
    for guid in pairs(group) do
        local m = Member(visit, guid)
        local first, surname = ns.Characters.Name(guid)
        local record = ns.Characters.Get(guid)
        if not m then
            m = { guid = guid, joined = now }
            visit.members[#visit.members + 1] = m
            rosterIndex = nil
        end
        m.left = nil
        m.first, m.surname = first or m.first, surname or m.surname
        if record then m.class, m.level = record.class or m.class, m.level or record.level end
    end
    if complete then
        for _, m in ipairs(visit.members) do
            if m.guid ~= visit.me and not group[m.guid] and not m.left then m.left = now end
        end
    end
    -- The user is a member too, as in the data model. Their own character
    -- has no record among the characters observed, so read the unit.
    local me = Member(visit, visit.me)
    if not me then
        me = { guid = visit.me, joined = visit.startedAt }
        table.insert(visit.members, 1, me)
        rosterIndex = nil
    end
    if not me.first then
        local first, surname = ns.Characters.Name(visit.me)
        if not first and UnitName then first = ns.Plain(UnitName("player")) end
        me.first, me.surname = first, surname
        if UnitClass then me.class = me.class or ns.Plain(select(2, UnitClass("player"))) end
        if UnitLevel then me.level = me.level or ns.Plain(UnitLevel("player")) end
    end
    ns.TouchRelationshipEvidence()
end

-- Whether a death or a loot line is one of this run's: the user, or a
-- member who had not left.
local function InRun(visit, guid)
    if guid == ns.ownGUID then return true end
    local m = Member(visit, guid)
    return m ~= nil and not m.left
end

--------------------------------------------------------------------------
-- Pulls and kills (INS-28, INS-29)
--------------------------------------------------------------------------

local function BossName(visit, id, name)
    if name then return name end
    local boss = id and ns.Dungeons and ns.Dungeons.Boss(visit.instanceID, id)
    return boss and boss.name
end

local function AddPull(visit, id, name, secret, now)
    if #visit.pulls >= MAX_PULLS then return nil end
    local pull = { id = id, name = BossName(visit, id, name), start = now or ns.Now(), secret = secret or nil }
    visit.pulls[#visit.pulls + 1] = pull
    return pull
end

-- A boss was pulled. `id` and `name` are nil when the client kept them
-- secret, and `secret` says so.
function Instances.Pull(id, name, secret, now, recoveredFrom, recoveredGroup, recoveredSize)
    local inside, visit = Instances.Inside()
    if not inside then return nil end
    local previousIndex = #visit.pulls
    local previous = visit.pulls[previousIndex]
    local pull = AddPull(visit, id, name, secret, now)
    if not pull then return nil end
    -- Capture matched two complete group observations. Keep the link to
    -- the exact wipe and the observed members of a small party.
    if recoveredFrom and recoveredFrom == previous and not (secret or previous.secret)
        and id and previous.id == id and previous.outcome == "failure" and previous.groupDown == true
        and type(previous.start) == "number" and type(previous.stop) == "number" and previous.stop < pull.start then
        pull.groupRecovery = { wipeIndex = previousIndex, wipeStart = previous.start, wipeEnd = previous.stop }
        if visit.instanceType == "party" and recoveredGroup and recoveredSize <= 5 then
            recoveredGroup[visit.me] = nil
            pull.groupRecovery.members, pull.groupRecovery.memberCount = recoveredGroup, recoveredSize - 1
        end
    end
    visit.pull = #visit.pulls
    ns.History.RecordRevision(visit.me, visit, "visits")
    ns.TouchRelationshipEvidence()
    return pull
end

-- A kill is kept under the client's name: the card prints it. The data may
-- name the same encounter otherwise (3495 is "Infurnus" in the client and
-- "Magmatus" in the data, seen 2026-10-16), so anything that looks a kill
-- up in the data goes by the pull's id (ns.Dungeons.Killed). `dataName` is
-- the data's name, for the wing.
local function Killed(visit, name, now, dataName)
    if not name then return end
    for _, n in ipairs(visit.bossesKilled) do
        if n == name then return end
    end
    visit.bossesKilled[#visit.bossesKilled + 1] = name
    if #visit.bossesKilled == 1 and ns.Dungeons then
        visit.wing = visit.wing or ns.Dungeons.WingOf(visit.instanceID, dataName or name)
        if visit.wing then
            visit.bossTotal = ns.Dungeons.BossTotal(visit.instanceID, visit.difficultyID, visit.wing)
        end
    end
end

local function ConfirmKill(visit, name, now, boss)
    local inferred = boss and boss.name or name
    if inferred and visit.inferred and visit.inferred[inferred] then
        visit.inferred[inferred] = nil
        if not next(visit.inferred) then visit.inferred = nil end
    end
    for i, recorded in ipairs(visit.bossesKilled) do
        if recorded == inferred then
            visit.bossesKilled[i] = name
            return
        end
    end
    if boss then
        for _, recorded in ipairs(ns.Dungeons.Killed(visit)) do
            if recorded == boss then return end
        end
    end
    Killed(visit, name, now, boss and boss.name)
end

-- Old stopped pulls without a kill did not distinguish an explicit
-- failure from a missing result. Keep the original record and read it
-- conservatively. An open pull has no outcome yet.
function Instances.PullOutcome(pull)
    return pull.outcome or (pull.killed and "success") or (pull.stop and "unknown") or nil
end

-- A later recorded defeat can refer back to an unresolved or failed attempt on the
-- same encounter. It does not change the earlier outcome or imply that
-- the player returned with the same party or an intention to retry.
function Instances.EarlierUnresolved(visit, from, to)
    if not (visit and from and to and ns.SafeGUID(visit.me) and visit.instanceID and visit.difficultyID and visit.startedAt) then return end
    local confirmed = {}
    for _, pull in ipairs(visit.pulls or {}) do
        local at = pull.confirmedAt
        if pull.id and at and at >= from and at < to and pull.startObserved and not pull.secret
            and (pull.confirmation == "ENCOUNTER_END" or pull.confirmation == "BOSS_KILL")
            and Instances.PullOutcome(pull) == "success" then
            confirmed[pull.id] = pull
        end
    end
    if not next(confirmed) then return end

    local best, result, attempt
    for _, old in pairs(ns.history.instances) do
        if old.me == visit.me and old.instanceID == visit.instanceID and old.difficultyID == visit.difficultyID
            and old.instanceType == visit.instanceType and old.startedAt and old.endedAt
            and old.startedAt < visit.startedAt and old.endedAt <= visit.startedAt
            and (not old.wing or not visit.wing or old.wing == visit.wing)
            and (not best or old.startedAt > best.startedAt or (old.startedAt == best.startedAt and old.id > best.id)) then
            local defeated = {}
            for _, boss in ipairs(ns.Dungeons.Killed(old)) do defeated[boss.id] = true end
            for _, pull in ipairs(old.pulls or {}) do
                local found = confirmed[pull.id]
                local at = pull.start
                local outcome = Instances.PullOutcome(pull)
                if found and not defeated[pull.id] and not pull.secret and not pull.killed
                    and type(at) == "number" and at >= old.startedAt and at <= old.endedAt
                    and (outcome == "unknown" or outcome == "failure") then
                    best, result, attempt = old, found, at
                    break
                end
            end
        end
    end
    return best, result, attempt
end

local function SameEncounter(pull, id, name)
    if id and pull.id then return id == pull.id end
    if name and pull.name then return name == pull.name end
end

-- Some clients send both events for the same result. Pair only close,
-- identifiable signals, and credit them to the earlier pull even if the
-- player has already begun another one.
local RESULT_PAIR_SECONDS = 5

function Instances.PullEnd(id, name, outcome, secret, signal, groupDown, now, observedStart, deferConfirmedRevision)
    local inside, visit = Instances.Inside()
    if not inside then return nil end
    now = now or ns.Now()
    name = BossName(visit, id, name)
    local open = visit.pull and visit.pulls[visit.pull]
    if open and open.stop then open = nil end
    local newAttempt = open and SameEncounter(open, id, name) ~= false
    local pull
    for i = #visit.pulls, 1, -1 do
        local candidate = visit.pulls[i]
        if candidate.stop and candidate.signal and SameEncounter(candidate, id, name)
            and now >= candidate.stop and now - candidate.stop <= RESULT_PAIR_SECONDS then
            local prior = Instances.PullOutcome(candidate)
            local different = candidate.signal ~= signal and candidate.signal ~= "both"
            if different and outcome == "success" and (prior == "failure" or (prior == "unknown" and newAttempt)) then
                -- The kill is readable, but its attempt is ambiguous. Keep
                -- the visit-level fact, with a name the map can resolve
                -- without looking for a matching killed pull.
                local boss = id and ns.Dungeons and ns.Dungeons.Boss(visit.instanceID, id)
                ConfirmKill(visit, boss and boss.name or name, now, boss)
                ns.History.RecordRevision(visit.me, visit, "visits")
                ns.TouchRelationshipEvidence()
                return nil, nil, visit, { id = id, name = name, time = now, afterPull = i }
            elseif different and ((prior == "success" and outcome ~= "failure")
                or (prior == "unknown" and not newAttempt and outcome == "success")) then
                pull = candidate
            elseif not newAttempt and (prior == outcome or prior == "success") then
                -- An end signal after a recorded kill cannot establish
                -- another attempt without a matching start.
                return candidate
            end
            break
        end
    end
    if not pull and newAttempt then pull = open end
    if not pull then
        -- An identifiable earlier attempt can finish while a different pull
        -- is open. Its result must not close the newer pull.
        for i = #visit.pulls, 1, -1 do
            local candidate = visit.pulls[i]
            if not candidate.stop and SameEncounter(candidate, id, name) then
                pull = candidate
                break
            end
            if candidate.stop and candidate.killed and SameEncounter(candidate, id, name) then
                -- Without a matching start, a later result for an already
                -- defeated boss cannot establish another attempt.
                return candidate
            end
        end
    end
    if not pull then
        pull = AddPull(visit, id, name, secret, now)
        if not pull then return nil end
    end
    local prior = Instances.PullOutcome(pull)
    local confirmed = outcome == "success" and not secret and not pull.secret
        and pull == observedStart and SameEncounter(pull, id, name) == true
        and prior ~= "success" and prior ~= "failure"
        and (signal == "encounter" or signal == "kill")
    if prior == "success" then outcome = "success" end
    pull.stop = pull.stop or now
    pull.outcome = outcome
    pull.signal = pull.signal and pull.signal ~= signal and "both" or signal
    pull.killed = outcome == "success" or nil
    pull.groupDown = outcome == "failure" and groupDown or nil
    pull.id, pull.name = pull.id or id, pull.name or name
    if secret then pull.secret = true end
    if pull == open then visit.pull = nil end
    if pull.killed then
        local boss = pull.id and ns.Dungeons and ns.Dungeons.Boss(visit.instanceID, pull.id)
        ConfirmKill(visit, pull.name, now, boss)
    end
    if confirmed then
        pull.startObserved = true
        pull.confirmation = signal == "kill" and "BOSS_KILL" or "ENCOUNTER_END"
        pull.confirmedAt = now
    end
    if not (confirmed and deferConfirmedRevision) then
        ns.History.RecordRevision(visit.me, visit, "visits")
    end
    ns.TouchRelationshipEvidence()
    return pull, confirmed, visit
end

--------------------------------------------------------------------------
-- Deaths (INS-30) and loot (INS-31)
--------------------------------------------------------------------------

-- Whether a boss fight is going on, when the pull events are missing
-- (feasibility report C4: not secret).
local function Fighting()
    local enc = C_InstanceEncounter
    if not (enc and enc.IsEncounterInProgress) then return nil end
    local ok, on = pcall(enc.IsEncounterInProgress)
    return ok and ns.Plain(on) == true or nil
end

-- Someone in the run died. Returns the record, for the killer to be set
-- later, or nil when it is not this run's.
function Instances.Death(guid, killer, now)
    guid = ns.SafeGUID(guid)
    local visit = Instances.Current()
    if not visit or not guid then return nil end
    local span = Span(visit)
    if not span or span.to then return nil end
    if not InRun(visit, guid) then return nil end
    visit.deaths = (visit.deaths or 0) + 1
    if #visit.deathLog >= MAX_DEATHS then return nil end
    local open = visit.pull and visit.pulls[visit.pull]
    local death = { guid = guid, time = now or ns.Now(), killer = killer,
        pull = open and not open.stop and visit.pull or nil,
        fight = (not (open and not open.stop) and Fighting()) or nil }
    visit.deathLog[#visit.deathLog + 1] = death
    deathVisit[death] = visit
    ns.History.RecordRevision(visit.me, visit, "visits")
    ns.TouchRelationshipEvidence()
    return death
end

function Instances.SetKiller(death, killer)
    if not death or not killer then return end
    death.killer = killer
    local visit = deathVisit[death]
    if visit and ns.history.instances[visit.id] == visit then ns.History.RecordRevision(visit.me, visit, "visits") end
    ns.TouchRelationshipEvidence()
end

-- Someone in the run got an item.
function Instances.Loot(guid, link, now)
    guid = ns.SafeGUID(guid)
    local inside, visit = Instances.Inside()
    if not inside or not guid or type(link) ~= "string" then return nil end
    if not InRun(visit, guid) then return nil end
    local itemID = tonumber(link:match("item:(%d+)"))
    local at = now or ns.Now()
    local entry, inferred
    if #visit.loot < MAX_LOOT then
        entry = { guid = guid, item = link, itemID = itemID, time = at }
        visit.loot[#visit.loot + 1] = entry
    end
    -- Loot off a boss's table proves the kill, also one the pull events
    -- missed (a loading screen, a /reload in the fight): MAP-16.
    local boss = ns.Dungeons and ns.Dungeons.LootBoss(visit.instanceID, itemID, true)
    if boss and not ns.Dungeons.IsTrash(boss) then
        local known
        for _, n in ipairs(visit.bossesKilled) do
            if n == boss.name then known = true end
        end
        for _, p in ipairs(visit.pulls) do
            if p.killed and p.id == boss.id then known = true end
        end
        if not known then
            Killed(visit, boss.name, at)
            visit.inferred = visit.inferred or {}
            visit.inferred[boss.name], inferred = "loot", true
        end
    end
    if entry or inferred then
        ns.History.RecordRevision(visit.me, visit, "visits")
        ns.TouchRelationshipEvidence()
    end
    return entry
end

--------------------------------------------------------------------------
-- Rolls (pass B, untested in the client: .claude/dungeon-visits-prd.md)
--------------------------------------------------------------------------

-- Two reports of one drop without a shared key (the chat's loot history
-- id, the history's own) are one drop when the same item comes this close.
local ROLL_MERGE = 120

-- The drop `key` of `link`: its record, made when new. The chat keys a
-- drop by its loot history id (a number), the loot history by its own
-- (a string, kept as `hkey`); a drop one told of is matched to the
-- other's by its item and time.
local function Drop(visit, key, link, itemID, now)
    visit.rolls = visit.rolls or {}
    local field = type(key) == "string" and "hkey" or "key"
    for _, drop in ipairs(visit.rolls) do
        if key ~= nil and drop[field] == key then return drop end
    end
    for _, drop in ipairs(visit.rolls) do
        if drop.itemID == itemID and math.abs((drop.time or 0) - now) <= ROLL_MERGE
            and (key == nil or drop[field] == nil) then
            drop[field] = drop[field] or key
            return drop
        end
    end
    if #visit.rolls >= MAX_ROLLS then return nil end
    local drop = { item = link, itemID = itemID, time = now, need = {} }
    drop[field] = key
    visit.rolls[#visit.rolls + 1] = drop
    return drop
end

-- What the client said about a roll on a drop in the run. `what` is
-- { guid, need (they chose Need), roll (their number, when said), won }:
-- a Need choice, a Need roll, a winner (with their roll and whether it
-- was Need, when said). Only the user's and the members' rolls are kept,
-- and only Need counts (the user's rule): a Greed winner is kept as the
-- winner, its roll not. Returns the drop's record.
function Instances.Roll(key, link, what, now)
    local inside, visit = Instances.Inside()
    if not inside or type(link) ~= "string" or type(what) ~= "table" then return nil end
    local guid = ns.SafeGUID(what.guid)
    if not guid or not InRun(visit, guid) then return nil end
    now = now or ns.Now()
    local itemID = tonumber(link:match("item:(%d+)"))
    local drop = Drop(visit, key, link, itemID, now)
    if not drop then return nil end
    if what.need then
        local roll = tonumber(what.roll)
        local had = drop.need[guid]
        drop.need[guid] = roll or (type(had) == "number" and had) or true
    end
    if what.won then
        drop.winner = guid
        drop.winNeed = what.need or nil
        if what.need and tonumber(what.roll) then drop.winRoll = tonumber(what.roll) end
    end
    RecordKept(visit, now)
    ns.TouchRelationshipEvidence()
    return drop
end

--------------------------------------------------------------------------
-- Forgetting
--------------------------------------------------------------------------

-- PRV-3: a visit's member list holds names, so a forgotten person leaves
-- it, with their deaths and their loot. The visit itself stays: it is the
-- user's history, and the other members'. nil forgets every visit.
function Instances.Forget(guid)
    rosterIndex = nil
    if guid == nil then
        wipe(ns.history.instances)
        ns.db.meta.openVisit = nil
        return
    end
    for _, visit in pairs(ns.history.instances) do
        for _, list in ipairs({ visit.members or {}, visit.deathLog or {}, visit.loot or {} }) do
            for i = #list, 1, -1 do
                if list[i].guid == guid then table.remove(list, i) end
            end
        end
        for _, pull in ipairs(visit.pulls or {}) do
            local recovery = pull.groupRecovery
            if recovery and recovery.members then recovery.members[guid] = nil end
        end
        for _, drop in ipairs(visit.rolls or {}) do
            if drop.need then drop.need[guid] = nil end
            if drop.winner == guid then drop.winner, drop.winRoll, drop.winNeed = nil, nil, nil end
        end
    end
end
ns.RegisterStore("instances", Instances.Forget)
