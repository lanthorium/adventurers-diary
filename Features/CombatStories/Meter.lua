-- Only a newly updated, readable meter session can describe the fight we saw.
-- The catalogue is sampled while idle so an older or combined session cannot
-- be mistaken for a new pull. Meter totals have no individual action times.
local _, ns = ...
local Meter = {}
ns.CombatStories.Meter = Meter

local CLOCK_SLACK = 2
local TYPES = {
    damageDone = "DamageDone", damageTaken = "DamageTaken", healing = "HealingDone",
    absorbs = "Absorbs", interrupts = "Interrupts", dispels = "Dispels",
}
local baseline, observing, skipped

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

local function Catalog()
    local sessions = C_DamageMeter and Call(C_DamageMeter.GetAvailableCombatSessions)
    if not sessions then return end
    local ids = {}
    for _, session in ipairs(sessions) do
        session = Table(session)
        local id = session and Number(session.sessionID)
        if not id or ids[id] ~= nil then return end
        ids[id] = Number(session.durationSeconds) or false
    end
    return ids
end

local function Idle()
    return UnitAffectingCombat and ns.Plain(UnitAffectingCombat("player")) == false
end

local function Snapshot()
    if observing or not Idle() or (skipped and not skipped.id) then return end
    local ids = Catalog()
    if skipped then
        local duration = ids and ids[skipped.id]
        if not duration or (skipped.elapsed and duration > skipped.elapsed + CLOCK_SLACK) then return end
    end
    baseline, skipped = ids, nil
end

function Meter.Reset()
    observing, baseline, skipped = nil, nil, nil
    Snapshot()
end

function Meter.Start(fight)
    local before = not observing and not skipped and baseline
    local atStart = Catalog()
    observing, baseline = nil, nil
    if before and atStart then
        observing = { fight = fight, before = before, atStart = atStart }
    elseif atStart then
        -- Until the skipped pull reports a new session while idle, its late
        -- update could look like evidence for the next pull.
        skipped = { before = atStart, started = fight.started }
    end
end

local function Owner(session)
    local sources = session and Table(session.combatSources)
    if not sources then return end
    local owner
    for _, source in ipairs(sources) do
        source = Table(source)
        if not source then return end
        if ns.Plain(source.isLocalPlayer) == true then
            local guid, creature = ns.Plain(source.sourceGUID), ns.Plain(source.sourceCreatureID)
            if owner or (guid and guid ~= ns.ownGUID) or ns.IsSecret(source.sourceCreatureID)
                or (creature ~= nil and creature ~= 0) then return end
            owner = source
        end
    end
    return owner
end

local function InterruptSpell(api, id, kind, owner, total)
    local guid = ns.SafeGUID(owner.sourceGUID)
    if not guid or guid ~= ns.ownGUID then return end
    local source = Call(api.GetCombatSessionSourceFromID, id, kind, guid, ns.Plain(owner.sourceCreatureID))
    local spells = source and Table(source.combatSpells)
    local best, count
    for _, spell in ipairs(spells or {}) do
        spell = Table(spell)
        local spellID = spell and Number(spell.spellID)
        local amount = spell and Number(spell.totalAmount)
        -- The session can include a pet's interrupts in the player's row.
        if spellID and spellID > 0 and spellID <= 2147483647 and spellID % 1 == 0
            and amount and amount > 0 and amount <= total and amount % 1 == 0
            and ns.Plain(spell.creatureName) == ""
            and (not best or amount > count or (amount == count and spellID < best)) then
            best, count = spellID, amount
        end
    end
    return best
end

local function Totals(id, span)
    local api, types = C_DamageMeter, Enum and Enum.DamageMeterType
    if not (api and types) then return end
    local totals = {}
    for field, name in pairs(TYPES) do
        local kind = Number(types[name])
        local session = kind and Call(api.GetCombatSessionFromID, id, kind)
        local duration = session and Number(session.durationSeconds)
        local owner = session and (not duration or math.abs(duration - span) <= CLOCK_SLACK) and Owner(session)
        local amount = owner and Number(owner.totalAmount)
        if amount and amount > 0 then
            totals[field] = amount
            if field == "interrupts" then totals.interruptSpellID = InterruptSpell(api, id, kind, owner, amount) end
        end
    end
    if next(totals) then
        totals.meterSession = id
        return totals
    end
end

function Meter.Finish(fight, done)
    local state = observing
    if not state or state.fight ~= fight then Snapshot(); return end
    if state.finishing then return end
    state.finishing = true
    local span = math.max(0, fight.ended - fight.started)
    local attempts = 0
    local function Read()
        if observing ~= state then return end
        attempts = attempts + 1
        local id = state.id
        local ids = id and not state.ambiguous and Idle() and Catalog()
        local duration = ids and ids[id]
        local totals
        if duration and math.abs(duration - span) <= CLOCK_SLACK then totals = Totals(id, span) end
        if not totals and not state.ambiguous and attempts < 5 then ns.After(1, Read); return end
        observing = nil
        if not duration then skipped = { before = state.before } end
        if totals then done(totals) end
        Snapshot()
    end
    ns.After(1, Read)
end

ns.On("DAMAGE_METER_CURRENT_SESSION_UPDATED", Snapshot)
ns.On("PLAYER_REGEN_ENABLED", Snapshot)
ns.On("DAMAGE_METER_RESET", Meter.Reset)
ns.On("DAMAGE_METER_COMBAT_SESSION_UPDATED", function(_, _, id)
    id = Number(id)
    if not observing then
        if skipped and id and skipped.before[id] == nil then
            -- A closing update may arrive just before REGEN_ENABLED. An
            -- older session already longer than this pull cannot resync it.
            skipped.id = id
            skipped.elapsed = skipped.started and not Idle() and math.max(0, ns.Now() - skipped.started) or nil
        end
        Snapshot()
        return
    end
    if not id or observing.before[id] ~= nil then return end
    local duration = observing.atStart[id]
    if duration == false or (duration and duration > CLOCK_SLACK) or (observing.id and observing.id ~= id) then
        observing.ambiguous = true
    else
        observing.id = id
    end
end)
