-- Applied effects and client-reported loss of control are separate signals.
-- Join them only by the recipient and aura instance, which stay in memory.
local _, ns = ...
local Conditions = {}
ns.BadPulls.Conditions = Conditions

local MAX_PENDING, MAX_SAVED = 24, 6
local MOVEMENT = {
    STUN = true, STUN_MECHANIC = true, ROOT = true, SNARE = true, FEAR = true, FEAR_MECHANIC = true,
    CONFUSE = true, CHARM = true, POSSESS = true, INCAPACITATE = true, SLEEP = true, HORROR = true,
}

local function Read(fn, ...)
    if not fn then return end
    local ok, value = pcall(fn, ...)
    if ok then return ns.Plain(value) end
end

local function Word(value)
    value = ns.Plain(value)
    if type(value) == "string" and value ~= "" and value ~= UNKNOWNOBJECT then return value end
end

local function Player(unit)
    return unit == "player" or Read(UnitIsUnit, unit, "player") == true
end

local function Recipient(unit, guid, foe)
    if Player(unit) then return "me", "player" end
    if type(guid) ~= "string" then return end
    if foe then return "foe", guid, foe.name end
    if Read(UnitInParty, unit) == true then return "ally", guid end
end

local function Source(aura)
    local source = Word(aura.sourceUnit)
    if not source or Read(UnitExists, source) ~= true then return end
    if Player(source) then return "self" end
    if Read(UnitCanAttack, "player", source) == true then return "foe" end
    if Read(UnitCanAssist, "player", source) == true then return "ally" end
end

local function Remember(fight, condition, key, instance)
    local evidence = fight.conditionEvidence or {}
    fight.conditionEvidence = evidence
    local weakest = 1
    for i, seen in ipairs(evidence) do
        local previous = seen.condition
        if instance and key == seen.key and instance == seen.instance then
            previous.control = condition.control or previous.control
            previous.status = condition.status or previous.status
            previous.spell = condition.spell or previous.spell
            previous.source = condition.source or previous.source
            previous.rank = math.max(previous.rank, condition.rank)
            return
        end
        if previous.rank < evidence[weakest].condition.rank then weakest = i end
    end
    if #evidence >= MAX_PENDING then
        if condition.rank < evidence[weakest].condition.rank then return end
        table.remove(evidence, weakest)
    end
    evidence[#evidence + 1] = { condition = condition, key = key, instance = instance }
end

local function AuraInstance(aura)
    local instance = ns.Plain(aura.auraInstanceID)
    if type(instance) == "number" and instance > 0 then return instance end
end

local function SpellName(id)
    if type(id) == "number" and id > 0 then return Word(Read(C_Spell and C_Spell.GetSpellName, id)) end
end

function Conditions.Aura(fight, unit, guid, foe, aura, now)
    local target, key, name = Recipient(unit, guid, foe)
    if not target then return end
    local id = ns.Plain(aura.spellId)
    local spell = Word(aura.name) or SpellName(id)
    if not spell then return end
    local source = Source(aura)
    local rank
    if ns.Plain(aura.isHarmful) == true then
        rank = type(id) == "number" and Read(C_Spell and C_Spell.IsSpellCrowdControl, id) == true and 2 or 1
    elseif ns.Plain(aura.isHelpful) == true then
        local duration = ns.Plain(aura.duration)
        if type(id) == "number" and Read(C_UnitAuras and C_UnitAuras.AuraIsBigDefensive, id) == true then
            rank = 2
        elseif target == "me" and (source == "ally" or source == "self")
            and type(duration) == "number" and duration > 0 and duration <= 45 then
            rank = 1
        end
    end
    if rank then
        Remember(fight, { at = now, target = target, name = name, source = source, spell = spell, rank = rank },
            key, AuraInstance(aura))
    end
end

local function Control(unit, index)
    if not C_LossOfControl then return end
    if unit == "player" and C_LossOfControl.GetActiveLossOfControlData then
        return Read(C_LossOfControl.GetActiveLossOfControlData, index)
    end
    return Read(C_LossOfControl.GetActiveLossOfControlDataByUnit, unit, index)
end

function Conditions.AddControl(fight, unit, guid, foe, index, now)
    local target, key, name = Recipient(unit, guid, foe)
    if not target then return end
    local data = Control(target == "me" and "player" or unit, index)
    if type(data) ~= "table" then return end
    local control, status = Word(data.locType), Word(data.displayText)
    if not control then return end
    local id, instance = ns.Plain(data.spellID), AuraInstance(data)
    local aura = instance and Read(C_UnitAuras and C_UnitAuras.GetAuraDataByAuraInstanceID, unit, instance)
    local source = type(aura) == "table" and Source(aura) or nil
    local spell = type(aura) == "table" and Word(aura.name) or SpellName(id)
    Remember(fight, { at = now, target = target, name = name, source = source, spell = spell,
        control = control, status = status, rank = 3 }, key, instance)
end

function Conditions.RestrictsMovement()
    local count = C_LossOfControl and Read(C_LossOfControl.GetActiveLossOfControlDataCount)
    if type(count) ~= "number" then return false end
    for index = 1, math.min(count, 12) do
        local data = Control("player", index)
        if type(data) == "table" and MOVEMENT[Word(data.locType)] then return true end
    end
    return false
end

function Conditions.During(fight, from, to)
    local evidence, saved = {}, {}
    for i, seen in ipairs(fight.conditionEvidence or {}) do
        local condition = seen.condition
        if condition.at >= from and condition.at <= to then
            evidence[#evidence + 1] = { condition = condition, order = i }
        end
    end
    table.sort(evidence, function(a, b)
        if a.condition.rank ~= b.condition.rank then return a.condition.rank > b.condition.rank end
        return a.order < b.order
    end)
    local kept = {}
    for i = 1, math.min(MAX_SAVED, #evidence) do kept[evidence[i].order] = true end
    for i, seen in ipairs(fight.conditionEvidence or {}) do
        if kept[i] then saved[#saved + 1] = seen.condition end
    end
    return #saved > 0 and saved or nil
end
