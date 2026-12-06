-- World PvP capture (Kind.lua): kills by the user or their group, and the
-- user killed by a player.
--
-- Kills: PARTY_KILL gives plain attacker and victim GUIDs, even under
-- combat lockdown (prd.md, Session 1). It fires for kills by the user and
-- by their group, so a kill by a group member counts too: the number is
-- "kills", and the timeline says who landed the blow.
--
-- Open world only. A battleground or arena kill is not a meeting with
-- anyone, and forty of them a match would bury the buffer; their GUIDs come
-- back secret there anyway, which SafeGUID drops (ns.InBattleground). The
-- user's deaths there never reach this file: Deaths' capture tells none
-- inside one, as its recap names players by plain GUIDs once combat is over
-- and each death became a lost fight here (8 Nov).
--
-- Rares' capture (once Capture/Together.lua's, now Features/Rares/
-- Capture.lua, listed after this file) and Capture/Combat.lua (the hunts',
-- now Features/Hunts/Capture.lua, listed at its line) listen to PARTY_KILL
-- too. This file loads before them, so its handler runs first; Rares' takes
-- only creatures and this only players, and Combat's ran after it before
-- as well, so nothing changes.
--
-- Deaths' capture sends SD_DEATH_RECAP after checking the fatal hit. A
-- player targeted at the moment of death does not establish a PvP fight.

local addonName, ns = ...

local WorldPvP = ns.WorldPvP
local Journey = ns.Journey
local active
local pending = {}
local CONTACT_LIMIT = 40

-- Unit tokens that may still point at the victim, to read what the GUID
-- alone cannot (level, faction). The plates last.
local UNITS = { "target", "focus", "mouseover" }

local function Observe(guid)
    local function On(unit)
        if UnitExists(unit) and ns.Plain(UnitGUID(unit)) == guid then return unit end
    end
    local unit = ns.Units.Each(UNITS, On) or ns.Units.Each(ns.Units.Plates, On)
    if unit then
        ns.Characters.ObserveUnit(unit)
    else
        ns.Characters.ObserveGUID(guid)
    end
end

ns.On("PARTY_KILL", function(_, attacker, victim)
    attacker, victim = ns.SafeGUID(attacker), ns.SafeGUID(victim)
    if not attacker or not victim or victim == ns.ownGUID then return end

    local mine = attacker == ns.ownGUID
    if not mine and not ns.Roster.Has(attacker) then return end
    -- One of your own group, mind-controlled or otherwise: not a fight.
    if ns.Roster.Has(victim) then return end

    if ns.InBattleground() then return end

    local stories = mine and ns.CombatStories
    local encounter = stories and stories.Current()
    Observe(victim)
    WorldPvP.Kill(victim, not mine and attacker or nil, encounter and stories.Reference(encounter))
    if active then active.defeated[victim] = true end
    ns.Debug("pvp: %s killed %s", mine and "you" or attacker, victim)
end)

ns.On("SD_DEATH_RECAP", function(_, death, killer)
    WorldPvP.Died(killer, death.time, death.where, death.record and death.record.encounterID)
end)

local function Outdoors()
    return not ns.dbReadOnly and not ns.Duelling() and not ns.InBattleground()
        and (not IsInInstance or ns.Plain((IsInInstance())) == false)
end

local function Opponent(guid)
    return guid and guid ~= ns.ownGUID and not ns.Roster.Has(guid) and not ns.Duelling(guid, true)
end

local function Remember(fight, unit)
    local guid = ns.PlayerGUIDFromUnit(unit)
    if not guid then return end
    local name = ns.JoinName(ns.NameFromUnit(unit))
    if not name or name == "" then return end
    local prior = fight.names[name]
    if prior == nil then
        if fight.nameCount >= CONTACT_LIMIT then
            fight.namesCapped = true
            return
        end
        fight.nameCount = fight.nameCount + 1
        fight.names[name] = name ~= fight.ownerName and guid or false
    elseif prior ~= guid then
        fight.names[name] = false
    end
    if Opponent(guid) and not fight.forgotten[guid] then
        fight.candidates[guid] = true
    end
end

local function Contact(fight, guid, time, where)
    local record = fight.contacts[guid]
    if not record then
        if #fight.order >= CONTACT_LIMIT then return end
        record = { guid = guid, t = time, where = where }
        fight.contacts[guid] = record
        fight.order[#fight.order + 1] = record
    end
    return record
end

local function Begin(journey)
    local fight = { journey = journey, owner = ns.ownGUID, started = ns.Now(), contacts = {},
        order = {}, names = {}, nameCount = 0, candidates = {}, defeated = {},
        forgotten = {}, ownerName = ns.JoinName(ns.NameFromUnit("player")) }
    active = fight
    return fight
end

local function Store(fight, alive, where, received, nativeSession)
    if fight.cancelled or ns.dbReadOnly or fight.owner ~= ns.ownGUID or Journey.Kept() ~= fight.journey then return end
    local found = {}
    for guid in pairs(received or {}) do
        if fight.candidates[guid] and Opponent(guid) then found[#found + 1] = guid end
    end
    table.sort(found)
    for _, guid in ipairs(found) do
        local amount = ns.Plain(received[guid].amount)
        local dealt = ns.Plain(received[guid].dealt)
        amount = type(amount) == "number" and amount > 0 and amount < math.huge and amount or nil
        dealt = type(dealt) == "number" and dealt > 0 and dealt < math.huge and dealt or nil
        if amount or dealt then
            local record = Contact(fight, guid, fight.ended, where)
            if record then
                record.damageTaken, record.damageDealt = amount, dealt
                record.meterSession = nativeSession
            end
        end
    end
    for _, record in ipairs(fight.order) do
        if not fight.forgotten[record.guid] then
            local place = record.where
            record.where = nil
            record.zone, record.subZone = place.zone, place.subZone
            record.survived = alive and fight.entered and not fight.defeated[record.guid] or nil
            record.combatStartedAt, record.combatEndedAt = fight.started, fight.ended
            Observe(record.guid)
            Journey.Append(fight.journey, WorldPvP.contacts, record, place)
        end
    end
end

local function Finish(fight, readMeter, alive)
    active = nil
    fight.ended = ns.Now()
    local where = ns.Where()
    local meter = WorldPvP.Meter
    if readMeter and fight.meterStarted and not fight.namesCapped then
        pending[fight] = true
        meter.Finish(fight, function(received, nativeSession)
            pending[fight] = nil
            Store(fight, alive, where, received, nativeSession)
        end)
    else
        if fight.meterStarted then meter.Cancel(fight) end
        Store(fight, alive, where)
    end
end

-- A timed action and an aggregate receipt can describe the same opponent.
-- Retain the action's own time and never imply chronology from the summary.
function WorldPvP.ObserveContact(guid, action)
    guid = ns.SafeGUID(guid)
    local journey = Journey.Kept()
    if not (journey and Opponent(guid) and Outdoors() and action.action == "interrupt") then return end
    local incoming = action.direction == "incoming"
    if not incoming and action.direction ~= "outgoing" then return end
    local fight = active
    if not fight or fight.journey ~= journey then
        fight = Begin(journey)
        ns.After(1, function()
            if active == fight and not fight.entered then Finish(fight, false) end
        end)
    end
    if fight.forgotten[guid] then return end
    local record = Contact(fight, guid, action.time, ns.Where())
    if not record then return end
    local field = incoming and "incomingInterrupt" or "outgoingInterrupt"
    if not record[field] then
        record[field] = { at = action.time, spellID = action.spellID }
        if incoming and WorldPvP.ActionHealth then record.healthAtPct = WorldPvP.ActionHealth() end
        if incoming and WorldPvP.ActionPvE then record.npcID, record.npcName = WorldPvP.ActionPvE() end
    end
    return true
end

ns.On("PLAYER_REGEN_DISABLED", function()
    local journey = Journey.Kept()
    if not journey or not Outdoors() then return end
    local fight = active and active.journey == journey and active or Begin(journey)
    fight.entered = true
    if not WorldPvP.Meter or fight.meterStarted then return end
    fight.meterStarted = WorldPvP.Meter.Start(fight)
    if not fight.meterStarted then return end
    ns.Units.Each(UNITS, function(unit) Remember(fight, unit) end)
    ns.Units.Each(ns.Units.Plates, function(unit) Remember(fight, unit) end)
end)

local function ObserveToken(_, unit)
    unit = ns.Plain(unit)
    if active and active.meterStarted and type(unit) == "string" then Remember(active, unit) end
end
ns.On("NAME_PLATE_UNIT_ADDED", ObserveToken)
ns.On("PLAYER_TARGET_CHANGED", function() ObserveToken(nil, "target") end)
ns.On("PLAYER_FOCUS_CHANGED", function() ObserveToken(nil, "focus") end)
ns.On("UPDATE_MOUSEOVER_UNIT", function() ObserveToken(nil, "mouseover") end)

ns.On("PLAYER_REGEN_ENABLED", function()
    if active then
        local outdoors = Outdoors()
        Finish(active, outdoors, outdoors and ns.Plain(UnitIsDeadOrGhost("player")) == false)
    end
end)

local function End()
    if active then Finish(active, false) end
end
ns.On("PLAYER_DEAD", End)
ns.On("PLAYER_LEAVING_WORLD", End)
ns.On("ZONE_CHANGED_NEW_AREA", End)
ns.On("SD_DUEL_STARTED", End)

ns.RegisterStore("world-pvp-capture", function(guid)
    local function Forget(fight)
        if not fight then return end
        if guid then
            fight.forgotten[guid] = true
            fight.candidates[guid] = nil
        else
            fight.cancelled = true
            if fight.meterStarted then WorldPvP.Meter.Cancel(fight) end
        end
    end
    Forget(active)
    for fight in pairs(pending) do Forget(fight) end
    if not guid then active, pending = nil, {} end
end)
