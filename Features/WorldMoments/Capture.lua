-- A unit token describes a rare or a corpse while it is readable. An
-- unrelated duel result needs two matching visible players at the result.
-- Both observations belong to the player's position, never to the subjects'.
local _, ns = ...
local WorldMoments = ns.WorldMoments
local RARE = { rare = true, rareelite = true, worldboss = true }
local SIGHTING_WINDOW, DUEL_WINDOW, CONTEXT_WINDOW = 300, 5, 12
local recentSubject, activeJourney
local rareUnits, activeRares = {}, {}

local function Reset()
    recentSubject, activeJourney, rareUnits, activeRares = nil, nil, {}, {}
end

function WorldMoments.Live(allowInstance)
    if ns.dbReadOnly or (not allowInstance and IsInInstance and ns.Plain((IsInInstance())) ~= false) then return end
    return ns.Journey.Kept()
end

function WorldMoments.Visible(unit)
    return UnitIsVisible and ns.Plain(UnitIsVisible(unit)) == true
end

function WorldMoments.Where()
    local where = ns.Where()
    local spot = ns.Journey.Spot(where, true)
    spot.zone, spot.subZone = where.zone, where.subZone
    return spot
end

local Live, Visible, Where = WorldMoments.Live, WorldMoments.Visible, WorldMoments.Where

local function Creature(unit)
    if not Visible(unit) then return end
    local guid = ns.Plain(UnitGUID(unit))
    if type(guid) ~= "string" or guid:sub(1, 9) ~= "Creature-" then return end
    local id, name = ns.NpcID(guid), ns.Plain((UnitName(unit)))
    if id and type(name) == "string" and name ~= (UNKNOWNOBJECT or "Unknown")
        and name ~= (UNKNOWN or "Unknown") and name:find("%S") then return id, name, guid end
end

local function ForgetRare(unit)
    local active = rareUnits[unit]
    if not active then return end
    rareUnits[unit] = nil
    active.units = active.units - 1
    if active.units == 0 then activeRares[active.guid] = nil end
end

local function TrackRare(unit, guid)
    local active = rareUnits[unit]
    if active and active.guid == guid then return active end
    ForgetRare(unit)
    active = activeRares[guid] or { guid = guid, units = 0 }
    active.units = active.units + 1
    activeRares[guid], rareUnits[unit] = active, active
    return active
end

local function RecentRare(j, guid, now)
    local recent = WorldMoments.Recent(j, now - SIGHTING_WINDOW, now + 1)
    for i = #recent, 1, -1 do
        if recent[i].spawnGUID == guid then return recent[i] end
    end
end

local function RememberRare(j, active, id, name, dead, deliberate, now, where)
    local record = active.record or RecentRare(j, active.guid, now)
    local wasDead = record and (record.kind == "rareFallen" or record.fallenAt ~= nil)
    -- A living sample after remains starts a new encounter, even
    -- if the client happens to report the same spawn identity.
    if not record or (wasDead and not dead) then
        if not where.mapID then return end
        local event = WorldMoments.EventCreatures[id]
        record = WorldMoments.Add(j, { kind = dead and "rareFallen" or "rare", npcID = id, name = name, t = now,
            spawnGUID = active.guid, direct = deliberate == true, directAtStart = deliberate == true,
            worldEvent = event and event.mapID == where.mapID and event.event or nil }, where)
    elseif dead and not wasDead then
        record.fallenAt, record.fallenWhere = now, where
        if deliberate then record.fallenDirectAt = now end
        ns.Journey.Revise(j, "worldMoments", record)
        ns.Sittings.Note(j, now)
    elseif dead and deliberate and record.kind == "rare" and not record.fallenDirectAt then
        record.fallenDirectAt, record.fallenDirectWhere = now, where
        ns.Journey.Revise(j, "worldMoments", record)
        ns.Sittings.Note(j, now)
    elseif deliberate and record.direct == false and (not dead or record.kind == "rareFallen") then
        record.direct, record.directAt, record.directAtStart = true, now, false
        ns.Journey.Revise(j, "worldMoments", record)
    end
    active.record = record
end

local function Observe(unit, deliberate, expectedGUID)
    local j = Live()
    if not j then return end
    if activeJourney ~= j then
        Reset()
        activeJourney = j
        if expectedGUID then return end
    end
    local id, name, guid = Creature(unit)
    if not id then
        if not expectedGUID then ForgetRare(unit) end
        return
    end
    if expectedGUID and guid ~= expectedGUID then ForgetRare(unit); return end
    local class = UnitClassification and ns.Plain(UnitClassification(unit))
    if expectedGUID and type(class) ~= "string" then return end
    local rare = type(class) == "string" and RARE[class]
    local event = deliberate and WorldMoments.EventCreatures[id]
    if not rare and not event then
        ForgetRare(unit)
        if not deliberate then return end
    end
    local where, now = Where(), ns.Now()
    if deliberate and not expectedGUID and where.mapID then
        recentSubject = { j = j, mapID = where.mapID, t = now, name = name }
    end
    if not (rare or event and where.mapID == event.mapID) then return end
    local active = TrackRare(unit, guid)
    local dead = UnitIsDeadOrGhost and ns.Plain(UnitIsDeadOrGhost(unit))
    if type(dead) ~= "boolean" then return end
    RememberRare(j, active, id, name, dead, deliberate, now, where)
end

ns.On("NAME_PLATE_UNIT_ADDED", function(_, unit)
    unit = ns.Plain(unit)
    if type(unit) == "string" and unit:match("^nameplate%d+$") then Observe(unit) end
end)
ns.On("NAME_PLATE_UNIT_REMOVED", function(_, unit)
    unit = ns.Plain(unit)
    if type(unit) == "string" then ForgetRare(unit) end
end)
ns.On("UNIT_FLAGS", function(_, unit)
    unit = ns.Plain(unit)
    local active = type(unit) == "string" and rareUnits[unit]
    if active then Observe(unit, unit == "target" or unit == "mouseover", active.guid) end
end)
ns.On("PLAYER_TARGET_CHANGED", function() Observe("target", true) end)
ns.On("PLAYER_FOCUS_CHANGED", function() Observe("focus") end)
ns.On("UPDATE_MOUSEOVER_UNIT", function() Observe("mouseover", true) end)

ns.On("SD_MARK_MOMENT_CONTEXT", function(_, j, record)
    if not record.mapID or Live() ~= j then return end
    local _, target = Creature("target")
    if target then record.subject = target; return end
    local subject = recentSubject
    if subject and subject.j == j and subject.mapID == record.mapID
        and record.at >= subject.t and record.at - subject.t <= CONTEXT_WINDOW then
        record.subject = subject.name
    end
end)

ns.On("PLAYER_LEAVING_WORLD", Reset)
ns.On("PLAYER_ENTERING_WORLD", Reset)
ns.On("SD_SETTING_CHANGED", function(_, key) if key == "keepRoute" then Reset() end end)
ns.On("SD_DIARY_CHANGED", function() recentSubject = nil end)

local function NameKey(first, surname)
    if first then return (first .. " " .. (surname or "")):lower() end
end

local function DuelParticipants(winner, loser)
    local names = { [winner] = {}, [loser] = {} }
    local function Read(unit)
        if not Visible(unit) or ns.Plain(UnitIsPlayer(unit)) ~= true then return end
        local guid = ns.PlayerGUIDFromUnit(unit)
        if not guid then return end
        local name = NameKey(ns.NameFromUnit(unit))
        local match = name and names[name]
        if not match then return end
        if match.guid and match.guid ~= guid then match.ambiguous = true end
        match.guid, match.unit = guid, unit
    end
    for _, unit in ipairs({ "target", "focus", "mouseover" }) do Read(unit) end
    for _, unit in ipairs(ns.Units.Plates) do Read(unit) end
    for _, unit in ipairs(ns.Units.Group()) do Read(unit) end
    local won, lost = names[winner], names[loser]
    if won.guid and lost.guid and won.guid ~= lost.guid and not won.ambiguous and not lost.ambiguous then
        return won, lost
    end
end

ns.On("SD_OTHER_DUEL_RESULT", function(_, winner, loser, fled)
    local j = Live()
    if not j then return end
    winner, loser = NameKey(ns.NormalizeName(winner)), NameKey(ns.NormalizeName(loser))
    if not winner or not loser or winner == loser then return end
    local won, lost = DuelParticipants(winner, loser)
    if not won then return end
    local where, now = Where(), ns.Now()
    if not where.mapID then return end
    local kind = fled and "duelFled" or "duel"
    for _, record in ipairs(WorldMoments.Recent(j, now - DUEL_WINDOW, now + 1)) do
        if record.kind == kind and record.winnerGUID == won.guid and record.loserGUID == lost.guid then return end
    end
    local first, surname = ns.NameFromUnit(won.unit)
    ns.Characters.Observe(won.guid, { first = first, surname = surname })
    first, surname = ns.NameFromUnit(lost.unit)
    ns.Characters.Observe(lost.guid, { first = first, surname = surname })
    WorldMoments.Add(j, { kind = kind, winnerGUID = won.guid, loserGUID = lost.guid, t = now }, where)
end)
