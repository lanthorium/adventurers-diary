-- The session already owns what was killed together. A memorable rare
-- adds a stable reference to that row once the credited, named kill and
-- a visible, established companion have all been recorded.
local _, ns = ...
local L, Fmt = ns.L, ns.Fmt
local Rares, SharedAdventures, Sessions = ns.Rares, ns.SharedAdventures, ns.Sessions

local function KnownCreature(record)
    return type(record.name) == "string" and record.name:find("%S")
        and type(record.npcID) == "number" and record.npcID > 0
end

local function NamedRare(record)
    return (record.kind == "rare" or record.kind == "rareelite") and KnownCreature(record)
end

function ns.DiaryRecall.ReadReunionDeed(owner, returned, guid, reunion, checkpoint)
    if not (SharedAdventures.RecordedSession(returned, owner)
        and SharedAdventures.HasCompanionEvidence(owner, guid, reunion, reunion.joinedAt)) then return end
    local name, source
    for _, session in ipairs(Sessions.For(guid)) do
        if checkpoint then checkpoint() end
        if SharedAdventures.RecordedSession(session, owner) and session.startedAt <= reunion.priorAt then
            for _, record in ipairs(session.participants[guid].rares or {}) do
                if record.time == reunion.priorAt and record.confirmation == "PARTY_KILL" and NamedRare(record)
                    and (record.actorGUID == guid and record.role == "actor"
                        or record.actorGUID == owner and record.role == "nearby") then
                    if source then return end
                    name, source = record.name, session
                end
            end
        end
    end
    return name, source
end

local function Saved(owner, ref)
    local p = SharedAdventures.SavedParticipant(owner, ref)
    for _, record in ipairs(p and p.rares or {}) do
        if record.memorableID == ref.recordID and record.confirmation == "PARTY_KILL"
            and SharedAdventures.HasCompanionEvidence(owner, ref.personGUID, record, record.time) then return record end
    end
end

ns.Memorable.Register("rare-hunt", {
    resolve = function(owner, ref)
        local record = Saved(owner, ref)
        local name = ns.Characters.FullName(ref.personGUID)
        if not record or not name then return nil end
        local journey = ns.Journey.For(owner)
        return {
            title = Fmt(L["A rare kill with %s"], name),
            context = record.name,
            details = Fmt(L["Recorded on %s."], ns.UI.Format.ShortDate(record.time, true)),
            level = journey and ns.JourneyRecap.LevelAt(journey, record.time),
            personGUID = ref.personGUID, sessionID = ref.sessionID, record = record, recordedAt = record.time,
        }
    end,
    qualify = function(owner, ref)
        local record = Saved(owner, ref)
        if not record or not NamedRare(record) then return nil end
        return { key = tostring(record.npcID), family = "discovery", ttl = 90, interval = 3600,
            people = { ref.personGUID } }
    end,
})

-- Session history matters even if the notification control is new. The
-- normal capture already wrote the companion's credited rare kills.
local function PreviouslyHunted(owner, npcID, current, written)
    for _, session in pairs(ns.history.sessions) do
        if SharedAdventures.RecordedSession(session, owner) then
            for guid, p in pairs(session.participants) do
                for _, record in ipairs(p.rares or {}) do
                    if record.confirmation ~= false and (session ~= current or written[guid] ~= record) and record.npcID == npcID
                        and NamedRare(record)
                        and (record.memorableID or SharedAdventures.CompanionHistory(owner, guid, record.time, session)) then
                        return true
                    end
                end
            end
        end
    end
    return false
end

function Rares.MemorableSaved(session, written, attacker, victim)
    local owner = ns.ownGUID
    if not written or not next(written) then return end
    -- New records can distinguish a missing observation from legacy rows.
    for _, record in pairs(written) do record.confirmation = false end
    if not SharedAdventures.RecordedSession(session, owner) or ns.InBattleground() then return end

    local visible = SharedAdventures.VisibleGroup()
    if attacker ~= owner and not visible[attacker] then return end

    local present, eligible, proof, first = {}, {}, {}, nil
    for guid, record in pairs(written) do
        if visible[guid] and KnownCreature(record) then
            record.confirmation = "PARTY_KILL"
            present[guid], first = true, record
            proof[guid] = NamedRare(record) and SharedAdventures.CompanionHistory(owner, guid, record.time, session)
            if proof[guid] then
                eligible[#eligible + 1] = guid
            end
        end
    end
    if not first then return end

    local cause = "party-kill:" .. victim
    ns.Fire("SD_SHARED_RARE_CONFIRMED", session, present, first, cause)
    if #eligible == 0 or PreviouslyHunted(owner, first.npcID, session, written) then return end
    table.sort(eligible)

    local guid = eligible[1]
    local record = written[guid]
    local counters = ns.db.meta.memorableRareIDs
    if not counters then
        counters = {}
        ns.db.meta.memorableRareIDs = counters
    end
    record.memorableID = counters[owner] or 1
    record.companionSessions = proof[guid]
    counters[owner] = record.memorableID + 1
    ns.Touch()
    ns.Memorable.Commit("rare-hunt", {
        ownerGUID = owner, ref = { sessionID = session.id, personGUID = guid, recordID = record.memorableID },
        record = record, occurredAt = record.time, causeKey = cause, live = true,
    })
end

ns.RegisterStore("rare hunt IDs", function(guid)
    local counters = ns.db.meta.memorableRareIDs
    if not counters then return end
    if guid == nil then wipe(counters) else counters[guid] = nil end
end)
