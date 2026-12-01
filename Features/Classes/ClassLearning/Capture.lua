-- The client must report a learning event for an ability that was absent
-- from a settled player spellbook. Its own successful cast is linked to a
-- new aura with underwater context, or to the expected teleport arrival.
local _, ns = ...
local Journey, Learning = ns.Journey, ns.ClassLearning
local CAST_WINDOW, DIVE_WINDOW = 4, 30
local MAX_SWIM_YARDS_PER_SECOND = 10 -- Aquatic Form is faster than ordinary swimming.
local TELEPORT_CAST_WINDOW, TELEPORT_DEPARTURE_WINDOW, TELEPORT_ARRIVAL_WINDOW = 16, 5, 90
local worldReady, baseline, pending

local function Read(fn, ...)
    if not fn then return end
    local ok, value = pcall(fn, ...)
    if ok then return ns.Plain(value) end
end

local function Live()
    return worldReady and not ns.dbReadOnly and Journey.Kept() or nil
end

function Learning.Known(spellID)
    local spellBook = C_SpellBook
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
    if not spellBook then return end
    local known = Read(spellBook.IsSpellKnown, spellID, bank)
    local listed = Read(spellBook.IsSpellInSpellBook, spellID, bank, false)
    -- Temporary or overriding spells must not establish either side of
    -- the permanent learn transition.
    if type(known) == "boolean" and known == listed then return known end
end

local function Reset()
    worldReady, baseline, pending = nil, nil, nil
end

local function Baseline()
    baseline, pending = nil, nil
    local j = Live()
    if not j then return end
    baseline = { journey = j, spells = {} }
    for spellID, rule in pairs(Learning.Abilities()) do
        baseline.spells[spellID] = { rule = rule, known = Learning.Known(spellID) }
    end
end

ns.On("PLAYER_LEAVING_WORLD", function()
    local now = ns.Now()
    local cast = pending
    if not cast or not cast.rule.destination or not cast.castAt or cast.departedAt or cast.journey ~= Live()
        or now < cast.castAt or now - cast.castAt > TELEPORT_DEPARTURE_WINDOW then
        return Reset()
    end
    worldReady, baseline, cast.departedAt = nil, nil, now
end)
ns.On("PLAYER_ENTERING_WORLD", function(_, initialLogin, reloaded)
    local cast = pending
    if not cast or not cast.departedAt or cast.entered or ns.Plain(initialLogin) ~= false
        or ns.Plain(reloaded) ~= false then return Reset() end
    cast.entered = true
end)
ns.On("PLAYER_LOGOUT", Reset)

local function ConfirmArrival(cast)
    local j, now = Live(), ns.Now()
    if not cast or not cast.entered or not j or cast.journey ~= j
        or now < cast.departedAt or now - cast.departedAt > TELEPORT_ARRIVAL_WINDOW then return end
    local where = ns.Where()
    local destination = where.zone
    local arrivalMapID = ns.ZoneOf(where.mapID) or where.mapID
    if arrivalMapID ~= cast.rule.destination or type(destination) ~= "string" or destination == "" then return end
    local lesson, use = Learning.Records(j, cast.lesson.spellID)
    if lesson ~= cast.lesson or use then return end
    Journey.Append(j, Learning.list, { kind = "teleport", t = now, castAt = cast.castAt,
        spellID = lesson.spellID, name = lesson.name, lessonID = lesson.diaryRecordID,
        originMapID = cast.mapID, destinationMapID = arrivalMapID, destination = destination }, where)
end

ns.On("SD_WORLD_SETTLED", function()
    worldReady = true
    ConfirmArrival(pending)
    Baseline()
end)
ns.On("SD_ROUTE_RESUMED", Baseline)
ns.On("SD_SETTING_CHANGED", function(_, key)
    if key == "keepRoute" then Baseline() end
end)

local function ConfirmLesson(ticket, spellID, state, tries)
    if Live() ~= ticket.journey or baseline ~= ticket or not state.learning then return end
    local name = Read(C_Spell and C_Spell.GetSpellName, spellID)
    if Learning.Known(spellID) == true and type(name) == "string" and name ~= "" then
        local j, learning = ticket.journey, state.learning
        if not Learning.Records(j, spellID) then
            Journey.Append(j, Learning.list, {
                kind = "learn", t = learning.t, spellID = spellID, name = name,
            }, learning.where)
        end
        state.known, state.learning = true, nil
    elseif tries < 2 then
        ns.After(0.5, function() ConfirmLesson(ticket, spellID, state, tries + 1) end)
    else
        state.learning = nil
    end
end

if not C_EventUtils or not C_EventUtils.IsEventValid or C_EventUtils.IsEventValid("LEARNED_SPELL_IN_SKILL_LINE") then
    ns.On("LEARNED_SPELL_IN_SKILL_LINE", function(_, spellID, _, guildPerk)
        spellID = ns.Plain(spellID)
        local state = baseline and baseline.spells[spellID]
        if not state or baseline.journey ~= Live() or state.known ~= false or state.learning
            or ns.Plain(guildPerk) ~= false then return end
        state.learning = { t = ns.Now(), where = ns.Where() }
        ConfirmLesson(baseline, spellID, state, 0)
    end)
end

local function ClearCast() pending = nil end
ns.On("SD_ROAD_PAUSE", function()
    if pending and not pending.rule.destination then ClearCast() end
end)
ns.On("PLAYER_REGEN_DISABLED", ClearCast)
ns.On("PLAYER_DEAD", ClearCast)

ns.On("UNIT_SPELLCAST_SENT", function(_, unit, _, cast, spellID)
    if not baseline or ns.Plain(unit) ~= "player" then return end
    spellID = ns.Plain(spellID)
    local state = baseline.spells[spellID]
    -- Another own cast invalidates a proposed teleport arrival. Auras are
    -- matched independently and unrelated casts during a dive can coexist.
    if not state and not (pending and pending.rule.destination) then return end
    pending = nil
    if not state then return end
    local j, castID = Live(), ns.Plain(cast)
    if j ~= baseline.journey or type(castID) ~= "string" or castID == ""
        or (state.rule.use == "dive" and Read(IsSubmerged) ~= false) then return end
    local lesson, use = Learning.Records(j, spellID)
    if not lesson or use or Learning.Known(lesson.spellID) ~= true then return end
    local where = ns.Where()
    local mapID = state.rule.destination and ns.ZoneOf(where.mapID) or where.mapID
    if not mapID or mapID == state.rule.destination then return end
    pending = { journey = j, lesson = lesson, rule = state.rule,
        cast = castID, sentAt = ns.Now(), mapID = mapID }
end)

local function SameCast(unit, cast)
    return pending and pending.journey == Live() and ns.Plain(unit) == "player"
        and ns.Plain(cast) == pending.cast
end

local function Cancel(_, unit, cast)
    if SameCast(unit, cast) then ClearCast() end
end
ns.On("UNIT_SPELLCAST_FAILED", Cancel)
ns.On("UNIT_SPELLCAST_INTERRUPTED", Cancel)

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, cast, spellID)
    if not SameCast(unit, cast) or pending.castAt or ns.Plain(spellID) ~= pending.lesson.spellID then return end
    local now = ns.Now()
    local window = pending.rule.destination and TELEPORT_CAST_WINDOW or CAST_WINDOW
    if now < pending.sentAt or now - pending.sentAt > window
        or (pending.rule.use == "dive" and Read(IsSubmerged) ~= false) then
        return ClearCast()
    end
    pending.castAt = now
end)

local function OwnAura(aura, spellID)
    aura = ns.Plain(aura)
    if type(aura) ~= "table" or ns.Plain(aura.spellId) ~= spellID or ns.Plain(aura.isHelpful) ~= true then return end
    local source, instance = ns.Plain(aura.sourceUnit), ns.Plain(aura.auraInstanceID)
    if type(source) == "string" and Read(UnitGUID, source) == ns.ownGUID
        and type(instance) == "number" and instance > 0 then return instance end
end

local function Swam(cast, sample)
    local earlier = cast.lastSwim
    cast.lastSwim = sample
    if not earlier or earlier.inst ~= sample.inst then return false end
    local elapsed = sample.t - earlier.t
    if elapsed <= 0 or elapsed > Journey.T.roadSampleGap then return false end
    local dx, dy = sample.wx - earlier.wx, sample.wy - earlier.wy
    local distance = dx * dx + dy * dy
    return distance >= 1 and distance <= (MAX_SWIM_YARDS_PER_SECOND * elapsed) ^ 2
end

ns.On("UNIT_AURA", function(_, unit, update)
    if not pending or pending.rule.destination or pending.journey ~= Live() or ns.Plain(unit) ~= "player" then return end
    local now = ns.Now()
    if now < pending.sentAt or now - pending.sentAt > CAST_WINDOW then return end
    update = ns.Plain(update)
    local additions = type(update) == "table" and ns.Plain(update.addedAuras)
    if type(additions) ~= "table" then return end
    for _, aura in ipairs(additions) do
        local instance = OwnAura(aura, pending.lesson.spellID)
        if instance then pending.aura = instance; return end
    end
end)

ns.On("SD_ROAD_SAMPLE", function(_, j, sample, replayed)
    if not pending or pending.rule.destination or pending.journey ~= j or Live() ~= j or replayed then return end
    if sample.mapID ~= pending.mapID or sample.t < pending.sentAt or sample.t - pending.sentAt > DIVE_WINDOW then
        return ClearCast()
    end
    local submerged = Read(IsSubmerged)
    if submerged == nil then return ClearCast() end
    if not submerged then pending.lastSwim = nil end
    if not (submerged and pending.castAt and sample.t > pending.castAt and pending.aura) then return end
    local cast = pending
    local aura = Read(C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID, cast.lesson.spellID)
    if OwnAura(aura, cast.lesson.spellID) ~= cast.aura then return ClearCast() end
    if cast.rule.use == "swim-in-form" and not Swam(cast, sample) then return end
    ClearCast()
    Journey.Append(j, Learning.list, { kind = cast.rule.use, t = sample.t, castAt = cast.castAt,
        spellID = cast.lesson.spellID, name = cast.lesson.name, lessonID = cast.lesson.diaryRecordID }, sample)
end)
