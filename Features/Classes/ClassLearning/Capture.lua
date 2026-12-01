-- The client must report a learning event for an ability that was absent
-- from a settled player spellbook. A successful own cast, a new self-cast
-- aura and an outdoor route sample underwater establish the later use.
local _, ns = ...
local Journey, Learning = ns.Journey, ns.ClassLearning
local CAST_WINDOW, DIVE_WINDOW = 4, 30
local worldReady, baseline, pending, learning

local function Read(fn, ...)
    if not fn then return end
    local ok, value = pcall(fn, ...)
    if ok then return ns.Plain(value) end
end

function Learning.TrackedSpell()
    local _, class = UnitClass("player")
    return Learning.divingSpell[ns.Plain(class)]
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
    worldReady, baseline, pending, learning = nil, nil, nil, nil
end

local function Baseline()
    baseline, pending, learning = nil, nil, nil
    local j, spellID = Live(), Learning.TrackedSpell()
    if j and spellID then
        baseline = { journey = j, spellID = spellID, known = Learning.Known(spellID) }
    end
end

ns.On("PLAYER_ENTERING_WORLD", Reset)
ns.On("PLAYER_LEAVING_WORLD", Reset)
ns.On("PLAYER_LOGOUT", Reset)
ns.On("SD_WORLD_SETTLED", function()
    worldReady = true
    Baseline()
end)
ns.On("SD_ROUTE_RESUMED", Baseline)
ns.On("SD_SETTING_CHANGED", function(_, key)
    if key == "keepRoute" then Baseline() end
end)

local function ConfirmLesson(ticket, tries)
    if Live() ~= ticket.journey or baseline ~= ticket or not learning then return end
    local name = Read(C_Spell and C_Spell.GetSpellName, ticket.spellID)
    if Learning.Known(ticket.spellID) == true and type(name) == "string" and name ~= "" then
        local j = ticket.journey
        if not Learning.Records(j, ticket.spellID) then
            Journey.Append(j, Learning.list, {
                kind = "learn", t = learning.t, spellID = ticket.spellID, name = name,
            }, learning.where)
        end
        ticket.known, learning = true, nil
    elseif tries < 2 then
        ns.After(0.5, function() ConfirmLesson(ticket, tries + 1) end)
    else
        learning = nil
    end
end

if not C_EventUtils or not C_EventUtils.IsEventValid or C_EventUtils.IsEventValid("LEARNED_SPELL_IN_SKILL_LINE") then
    ns.On("LEARNED_SPELL_IN_SKILL_LINE", function(_, spellID, _, guildPerk)
        if not baseline or baseline.journey ~= Live() or baseline.known ~= false or learning
            or ns.Plain(spellID) ~= baseline.spellID or ns.Plain(guildPerk) ~= false then return end
        learning = { t = ns.Now(), where = ns.Where() }
        ConfirmLesson(baseline, 0)
    end)
end

local function ClearCast() pending = nil end
ns.On("SD_ROAD_PAUSE", ClearCast)
ns.On("PLAYER_REGEN_DISABLED", ClearCast)
ns.On("PLAYER_DEAD", ClearCast)

ns.On("UNIT_SPELLCAST_SENT", function(_, unit, _, cast, spellID)
    if not baseline or ns.Plain(unit) ~= "player" or ns.Plain(spellID) ~= baseline.spellID then return end
    pending = nil
    local j, castID = Live(), ns.Plain(cast)
    if j ~= baseline.journey or type(castID) ~= "string" or castID == ""
        or Read(IsSubmerged) ~= false then return end
    local lesson, use = Learning.Records(j, baseline.spellID)
    if not lesson or use or Learning.Known(lesson.spellID) ~= true then return end
    local where = ns.Where()
    if not where.mapID then return end
    pending = { journey = j, lesson = lesson, cast = castID, sentAt = ns.Now(), mapID = where.mapID }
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
    if now < pending.sentAt or now - pending.sentAt > CAST_WINDOW or Read(IsSubmerged) ~= false then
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

ns.On("UNIT_AURA", function(_, unit, update)
    if not pending or pending.journey ~= Live() or ns.Plain(unit) ~= "player" then return end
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
    if not pending or pending.journey ~= j or Live() ~= j or replayed then return end
    if sample.mapID ~= pending.mapID or sample.t < pending.sentAt or sample.t - pending.sentAt > DIVE_WINDOW then
        return ClearCast()
    end
    local submerged = Read(IsSubmerged)
    if submerged == nil then return ClearCast() end
    if not (submerged and pending.castAt and sample.t > pending.castAt and pending.aura) then return end
    local cast = pending
    ClearCast()
    local aura = Read(C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID, cast.lesson.spellID)
    if OwnAura(aura, cast.lesson.spellID) == cast.aura then
        Journey.Append(j, Learning.list, { kind = "dive", t = sample.t, castAt = cast.castAt,
            spellID = cast.lesson.spellID, name = cast.lesson.name, lessonID = cast.lesson.diaryRecordID }, sample)
    end
end)
