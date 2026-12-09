-- A return becomes a record only after a live group join leads to shared
-- time in the field or a confirmed encounter. The ordinary greeting may
-- keep its join-time snapshot while that evidence is being gathered.
local _, ns = ...
local L, Fmt = ns.L, ns.Fmt
local Sessions = ns.Sessions
local SharedAdventures = {}
ns.SharedAdventures = SharedAdventures
local WINDOW = 14 * ns.DAY
local COOLDOWN = 30 * ns.DAY
local SHARED_SECONDS = 120
-- Together samples on a 30-second ticker. A delayed or missing sample
-- cannot prove continuity indefinitely.
local MAX_SAMPLE_GAP = 45
local watching = {}
local merchantOpen = false
local observedEncounter

local function RecordedSession(session, owner)
    return session.me == owner and session.source == "group" and not session.test and not session.sample
end
SharedAdventures.RecordedSession = RecordedSession

local function NearSeconds(p)
    local seconds = 0
    for _, span in ipairs(p.near or {}) do
        seconds = seconds + math.max(0, span[2] - span[1])
    end
    return math.min(p.seconds or 0, seconds)
end

local function AdventureEnd(p, near)
    local last = p.lastSharedEncounterAt
    if near >= SHARED_SECONDS then last = math.max(last or 0, p.last) end
    if p.reunion then last = math.max(last or 0, p.reunion.time) end
    for _, rare in ipairs(p.rares or {}) do
        if rare.confirmation ~= false and type(rare.time) == "number" then
            last = math.max(last or 0, rare.time)
        end
    end
    return last
end

-- Use recorded durations and two dates for establishment. Grouping across
-- the map for a long time alone gives no evidence of an adventure.
function SharedAdventures.CompanionHistory(owner, guid, before, except)
    local proof, firstDate, last, lastReturn = {}, nil, nil, nil
    for _, session in ipairs(Sessions.For(guid)) do
        local p = session.participants[guid]
        if session ~= except and RecordedSession(session, owner) and p.last < before then
            local near = NearSeconds(p)
            local adventure = AdventureEnd(p, near)
            if adventure and adventure < before then last = math.max(last or 0, adventure) end
            if p.reunion then lastReturn = math.max(lastReturn or 0, p.reunion.time) end
            if #proof < 2 and near >= 300 then
                local day = ns.DayStart(p.since or session.startedAt)
                if day ~= firstDate then
                    firstDate = day
                    proof[#proof + 1] = session.id
                end
            end
        end
    end
    return #proof == 2 and proof or nil, last, lastReturn
end

-- The saved roster can contain someone the client could not read on its
-- last scan. For a shared encounter, use present and visible group tokens.
function SharedAdventures.VisibleGroup()
    local visible = {}
    if not (IsInGroup and IsInRaid and UnitIsVisible and UnitExists and UnitGUID)
        or ns.Plain(IsInGroup()) ~= true or type(ns.Plain(IsInRaid())) ~= "boolean" then return visible end
    ns.Units.Each(ns.Units.Group(), function(unit)
        if ns.Plain(UnitExists(unit)) == true and ns.Plain(UnitIsVisible(unit)) == true then
            local guid = ns.SafeGUID(UnitGUID(unit))
            if guid and guid ~= ns.ownGUID then visible[guid] = true end
        end
    end)
    return visible
end

function SharedAdventures.SavedParticipant(owner, ref)
    if not ns.Diary.IsDiary(ref.personGUID) then return nil end
    local session = ns.history.sessions[ref.sessionID]
    if session and RecordedSession(session, owner) then
        return session.participants[ref.personGUID], session
    end
end

function SharedAdventures.HasCompanionEvidence(owner, guid, record, before)
    local proof = record.companionSessions
    if not proof or #proof ~= 2 or proof[1] == proof[2] then return false end
    for _, id in ipairs(proof) do
        local session = ns.history.sessions[id]
        local p = session and session.participants[guid]
        if not p or not RecordedSession(session, owner) or p.last >= before or NearSeconds(p) < 300 then return false end
    end
    return true
end

function ns.DiaryRecall.ConfirmedReunion(owner, session, guid, reunion)
    return RecordedSession(session, owner) and SharedAdventures.HasCompanionEvidence(owner, guid, reunion, reunion.joinedAt)
end

local function Saved(owner, ref)
    local p = SharedAdventures.SavedParticipant(owner, ref)
    local record = p and p.reunion
    if record and SharedAdventures.HasCompanionEvidence(owner, ref.personGUID, record, record.joinedAt) then return record end
end

ns.Memorable.Register("reunion", {
    resolve = function(owner, ref)
        local record = Saved(owner, ref)
        local name = ns.Characters.FullName(ref.personGUID)
        if not record or not name then return nil end
        local format = ns.UI.Format
        local journey = ns.Journey.For(owner)
        local details = record.encounter
            and Fmt(L["You were together for the encounter with %s."], record.encounter.name)
            or Fmt(L["You spent %s together."], format.Duration(record.seconds))
        return {
            title = Fmt(L["Together again with %s"], name),
            context = Fmt(L["You last adventured together on %s."], format.ShortDate(record.priorAt, true)),
            details = details,
            level = journey and ns.JourneyRecap.LevelAt(journey, record.time),
            personGUID = ref.personGUID, sessionID = ref.sessionID, record = record, recordedAt = record.time,
        }
    end,
    qualify = function(owner, ref)
        local record = Saved(owner, ref)
        if not record or record.joinedAt - record.priorAt < WINDOW
            or not (record.encounter or record.seconds >= SHARED_SECONDS) then return nil end
        return {
            key = ref.personGUID .. ":" .. ref.sessionID, family = "relationship", ttl = 120,
            interval = COOLDOWN, intervalKey = ref.personGUID, retainFor = COOLDOWN,
            people = { ref.personGUID },
        }
    end,
})

local function InTheField()
    if merchantOpen or not UnitIsVisible or ns.InBattleground() or ns.City()
        or (IsResting and ns.Plain(IsResting()) == true) then return false end
    local where = ns.Where()
    return where.zone ~= nil and not ns.CapitalMap(where.mapID, where.subZone, where.zone)
end

ns.On("SD_GROUP_JOIN_OBSERVED", function(_, guid, observation, request)
    if not observation.near or not InTheField() then return end
    local session = Sessions.Current()
    if session and session.participants[guid] then return end
    local now = ns.Now()
    local proof, priorAt, lastReturn = SharedAdventures.CompanionHistory(ns.ownGUID, guid, now)
    if not proof or not priorAt or now - priorAt < WINDOW
        or (lastReturn and now - lastReturn < COOLDOWN) then return end
    request.hold, request.defer = true, ns.Setting("memorableEntries")
    request.joinedAt, request.priorAt, request.lastSeen = now, priorAt, now
    request.companionSessions = proof
    watching[guid] = request
end)

local function Stop(guid, ordinary)
    local request = watching[guid]
    if not request then return end
    watching[guid] = nil
    if ordinary and request.release then request.release() end
end

local function Save(guid, request, session, now, encounter, cause)
    local p = session and session.participants[guid]
    if not p or session.id ~= request.sessionID or not RecordedSession(session, ns.ownGUID)
        or not ns.Diary.IsDiary(guid) or p.done or p.noCredit then
        Stop(guid, true)
        return
    end

    watching[guid] = nil
    if p.reunion then return end
    p.reunion = {
        time = now, joinedAt = request.joinedAt, priorAt = request.priorAt,
        seconds = now - request.joinedAt,
        encounter = encounter and { name = encounter.name, confirmation = encounter.confirmation },
        companionSessions = request.companionSessions,
    }
    ns.TouchRelationshipEvidence()
    -- A setting change may already have released the quiet greeting.
    if request.ordinary then return end
    ns.Memorable.Commit("reunion", {
        ownerGUID = session.me, ref = { sessionID = session.id, personGUID = guid },
        record = p.reunion, occurredAt = now, causeKey = cause, live = true,
    })
end

local function Watched()
    local people = {}
    for guid in pairs(watching) do people[#people + 1] = guid end
    table.sort(people)
    return people
end

ns.On("SD_TOGETHER_PULSE", function(_, session)
    if not next(watching) then return end
    local now, present = ns.Now(), SharedAdventures.VisibleGroup()
    local field = InTheField()
    for _, guid in ipairs(Watched()) do
        local request = watching[guid]
        if not field or not present[guid] or not ns.Diary.IsDiary(guid)
            or not session or session.id ~= request.sessionID
            or now < request.lastSeen or now - request.lastSeen > MAX_SAMPLE_GAP then
            Stop(guid, true)
        elseif now - request.joinedAt >= SHARED_SECONDS then
            Save(guid, request, session, now)
        else
            request.lastSeen = now
        end
    end
end)

local function Confirmed(session, present, encounter, cause)
    if not session or not encounter.name then return end
    local now = ns.Now()
    for _, guid in ipairs(Watched()) do
        local request = watching[guid]
        if present[guid] and encounter.start >= request.joinedAt and now >= request.lastSeen
            and now - request.lastSeen <= MAX_SAMPLE_GAP then
            Save(guid, request, session, now, encounter, cause)
        end
    end
end

ns.On("ENCOUNTER_START", function(_, id, name)
    local session = Sessions.Current()
    local inside, visit = ns.Instances.Inside()
    observedEncounter = inside and {
        id = ns.Plain(id), name = ns.Plain(name), time = ns.Now(), visit = visit, session = session,
        present = SharedAdventures.VisibleGroup(),
    } or nil
end)

ns.On("SD_CONFIRMED_ENCOUNTER", function(_, visit, pull, cause)
    local observed = observedEncounter
    observedEncounter = nil
    if not observed or observed.visit ~= visit or observed.time ~= pull.start or not pull.startObserved then return end
    if observed.id and pull.id then
        if observed.id ~= pull.id then return end
    elseif not observed.name or observed.name ~= pull.name then
        return
    end
    local present = SharedAdventures.VisibleGroup()
    local together, recorded = {}, false
    local session = Sessions.Current()
    if session ~= observed.session or not (session and RecordedSession(session, visit.me)) then session = nil end
    for _, member in ipairs(visit.members) do
        if present[member.guid] and observed.present[member.guid]
            and member.joined and member.joined <= pull.start and not member.left then
            member.sharedEncounters = member.sharedEncounters or {}
            member.sharedEncounters[pull.memorableID] = true
            member.sharedEncounterAt = math.max(member.sharedEncounterAt or 0, pull.stop)
            recorded = true
            local p = session and session.participants[member.guid]
            if p and not p.done and not p.noCredit then
                together[member.guid] = true
                p.lastSharedEncounterAt = math.max(p.lastSharedEncounterAt or 0, pull.stop)
            end
        end
    end
    if recorded then ns.TouchRelationshipEvidence() end
    Confirmed(session, together, pull, cause)
end)

ns.On("SD_SHARED_RARE_CONFIRMED", function(_, session, present, record, cause)
    Confirmed(session, present, { name = record.name, start = record.time, confirmation = record.confirmation }, cause)
end)

local function RestoreGreetings()
    for _, guid in ipairs(Watched()) do Stop(guid, true) end
end

ns.On("SD_GROUP_LEFT", function(_, guid)
    if observedEncounter then observedEncounter.present[guid] = nil end
    Stop(guid, true)
end)
ns.On("PLAYER_LEAVING_WORLD", function()
    merchantOpen, observedEncounter = false, nil
    RestoreGreetings()
end)
ns.On("MERCHANT_SHOW", function()
    merchantOpen = true
    RestoreGreetings()
end)
ns.On("MERCHANT_CLOSED", function() merchantOpen = false end)
ns.On("PLAYER_LOGOUT", function()
    observedEncounter = nil
    wipe(watching)
end)

ns.On("SD_SETTING_CHANGED", function(_, key, enabled)
    if key ~= "memorableEntries" or enabled then return end
    for _, guid in ipairs(Watched()) do
        local request = watching[guid]
        if request.release then request.release() end
        request.release, request.defer, request.ordinary = nil, false, true
    end
end)

ns.RegisterStore("reunion observations", function(guid)
    if guid then
        Stop(guid, false)
        if observedEncounter then observedEncounter.present[guid] = nil end
    else
        observedEncounter = nil
        wipe(watching)
    end
end)
