-- Late evidence for an encounter the diary saw begin and end. DamageTaken
-- lists the recipient in the session and the attacker in each spell detail
-- (Blizzard_DamageMeter, DamageMeterSpellEntryMixin:GetNameText). DamageDone
-- lists the caster in the session and target in each spell detail. In each
-- case query only the local player's row. The other player's details have
-- a name rather than a GUID, so require a unique match in this encounter.
-- Totals have no individual hit times and say nothing about who acted first.
local _, ns = ...
local Meter = {}
ns.WorldPvP.Meter = Meter

local WAIT, ATTEMPTS, CLOCK_SLACK = 1, 5, 2
local baseline, current

local function Table(value)
    value = ns.Plain(value)
    return type(value) == "table" and value or nil
end

local function Number(value)
    value = ns.Plain(value)
    return type(value) == "number" and value >= 0 and value < math.huge and value or nil
end

local function Call(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, value = pcall(fn, ...)
    if ok then return Table(value) end
end

local function Kind(name)
    return Number(Enum and Enum.DamageMeterType and Enum.DamageMeterType[name])
end

local function Catalog()
    local api = C_DamageMeter
    local sessions = api and Call(api.GetAvailableCombatSessions)
    if not sessions then return end
    local ids = {}
    for _, entry in ipairs(sessions) do
        entry = Table(entry)
        local id = entry and Number(entry.sessionID)
        if not id or ids[id] ~= nil then return end
        ids[id] = Number(entry.durationSeconds) or false
    end
    return ids
end

local function Idle()
    return ns.Plain(UnitAffectingCombat("player")) == false
end

local function Alive()
    return ns.Plain(UnitIsDeadOrGhost("player")) == false
end

function Meter.Snapshot()
    if not current and Idle() then baseline = Catalog() end
end

function Meter.Start(fight)
    local atStart = Catalog()
    if baseline and atStart and (Kind("DamageTaken") or Kind("DamageDone")) then
        current = { fight = fight, before = baseline, atStart = atStart, updated = {} }
    else
        current = nil
    end
    baseline = nil
    return current ~= nil
end

function Meter.Cancel(fight)
    if current and current.fight == fight then current = nil end
end

local function Session(state)
    local ids = Catalog()
    if not ids then return end
    local chosen
    for id in pairs(state.updated) do
        if state.before[id] == nil then
            -- A second candidate is still ambiguity after either session
            -- falls out of the catalogue.
            if chosen then return false end
            chosen = id
        end
    end
    if not chosen or ids[chosen] == nil then return end
    local earlier, duration = state.atStart[chosen], ids[chosen]
    if earlier == false or (earlier and earlier > CLOCK_SLACK) then return false end
    local fight = state.fight
    if duration == false or duration > math.max(0, fight.ended - fight.started) + CLOCK_SLACK then return false end
    return chosen
end

local function Damage(fight, id, kind, duration)
    local api = C_DamageMeter
    if not api or not ns.ownGUID then return end
    local session = Call(api.GetCombatSessionFromID, id, kind)
    local sources = session and Table(session.combatSources)
    if not sources then return end
    local seconds = Number(session.durationSeconds)
    if seconds and seconds > duration + CLOCK_SLACK then return false end
    local owner
    for _, source in ipairs(sources) do
        source = Table(source)
        if not source then return end
        if ns.Plain(source.isLocalPlayer) == true then
            local creature = ns.Plain(source.sourceCreatureID)
            if owner or ns.SafeGUID(source.sourceGUID) ~= ns.ownGUID or ns.IsSecret(source.sourceCreatureID)
                or (creature ~= nil and creature ~= 0) then return false end
            owner = source
        end
    end
    if not owner then return end
    local data = Call(api.GetCombatSessionSourceFromID, id, kind, ns.ownGUID, ns.Plain(owner.sourceCreatureID))
    local spells = data and Table(data.combatSpells)
    if not spells then return end

    local contacts = {}
    for _, spell in ipairs(spells) do
        spell = Table(spell)
        if not spell then return end
        local spellID = Number(spell.spellID)
        local details = Table(spell.combatSpellDetails)
        if details and spellID and spellID > 0 and spellID == math.floor(spellID)
            and ns.Plain(spell.creatureName) == "" then
            -- The stock window has a single spell detail. Some meter
            -- results carry a list of unit details for the same spell.
            if ns.Plain(details.unitName) ~= nil or ns.Plain(details.amount) ~= nil then details = { details } end
            for _, detail in ipairs(details) do
                detail = Table(detail)
                if not detail then return end
                local name, amount = ns.Plain(detail.unitName), Number(detail.amount)
                local guid = type(name) == "string" and name ~= "" and ns.SafeGUID(fight.names[name])
                if guid and guid ~= ns.ownGUID and amount and amount > 0
                    and ns.Plain(detail.isPet) == false and ns.Plain(detail.isMob) == false then
                    local contact = contacts[guid]
                    if contact == nil then
                        contact = { amount = 0, spells = {} }
                        contacts[guid] = contact
                    end
                    if contact and contact.spells[spellID] then
                        -- Conflicting rows for the same pair/spell have
                        -- no distinguishable occurrences to add together.
                        contacts[guid] = false
                    elseif contact then
                        contact.amount = contact.amount + amount
                        contact.spells[spellID] = amount
                    end
                end
            end
        end
    end
    for guid, contact in pairs(contacts) do
        if contact == false then contacts[guid] = nil end
    end
    return contacts
end

local function Contacts(fight, id, kinds)
    local duration = math.max(0, fight.ended - fight.started)
    local incoming, outgoing
    if kinds.taken then incoming = Damage(fight, id, kinds.taken, duration) end
    if kinds.dealt then outgoing = Damage(fight, id, kinds.dealt, duration) end
    local pending = (kinds.taken and incoming == nil) or (kinds.dealt and outgoing == nil)
    if not incoming and not outgoing then return nil, pending end

    local contacts = incoming or {}
    for guid, damage in pairs(outgoing or {}) do
        local contact = contacts[guid] or {}
        contact.dealt = damage.amount
        contacts[guid] = contact
    end
    return contacts, pending
end

function Meter.Finish(fight, done)
    local state = current
    if not state or state.fight ~= fight then done(nil); Meter.Snapshot(); return end
    if state.finishing then return end
    state.finishing = true
    local attempts = 0
    local waitedForOtherKind = false

    local function Complete(values, sessionID)
        Meter.Cancel(fight)
        done(values, sessionID)
        Meter.Snapshot()
    end

    if not fight.names or not next(fight.names) then Complete(nil); return end
    local function Read()
        if current ~= state or not Alive() then Complete(nil); return end
        attempts = attempts + 1
        local id, contacts, pending, waitForOtherKind
        if Idle() then id = Session(state) end
        if type(id) == "number" then
            local kinds = state.updated[id]
            contacts, pending = Contacts(fight, id, kinds)
            -- The two native updates can arrive on separate ticks. Give
            -- an unannounced kind one additional read before settling.
            if contacts and not waitedForOtherKind then
                waitForOtherKind = (not kinds.taken and Kind("DamageTaken") ~= nil)
                    or (not kinds.dealt and Kind("DamageDone") ~= nil)
                waitedForOtherKind = waitForOtherKind
            end
        end
        if id == false then Complete(nil)
        elseif attempts < ATTEMPTS and (pending or waitForOtherKind or not id) then ns.After(WAIT, Read)
        elseif contacts then Complete(contacts, id)
        else Complete(nil) end
    end
    ns.After(WAIT, Read)
end

local function Reset()
    current, baseline = nil, nil
    Meter.Snapshot()
end

ns.On("PLAYER_ENTERING_WORLD", Reset)
ns.On("PLAYER_REGEN_ENABLED", function() Meter.Snapshot() end)
ns.On("DAMAGE_METER_RESET", Reset)
ns.On("DAMAGE_METER_CURRENT_SESSION_UPDATED", function() Meter.Snapshot() end)
ns.On("DAMAGE_METER_COMBAT_SESSION_UPDATED", function(_, kind, id)
    id, kind = Number(id), Number(kind)
    if current and id and kind then
        local direction = kind == Kind("DamageTaken") and "taken" or kind == Kind("DamageDone") and "dealt"
        if direction then
            local updated = current.updated[id] or {}
            updated[direction] = kind
            current.updated[id] = updated
        end
    elseif not current then
        Meter.Snapshot()
    end
end)
