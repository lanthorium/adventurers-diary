local _, ns = ...
local BadPulls, Text = ns.BadPulls, ns.UI.JourneyText
local L, Fmt = ns.L, ns.Fmt

local JOINED = {
    plain = L["Another creature joined the fight.|%s more creatures joined the fight.##plural"],
    soon = L["Soon afterwards, another creature joined the fight.|Soon afterwards, %s more creatures joined the fight.##plural"],
    total = L["In all, another creature joined the fight.|In all, %s more creatures joined the fight.##plural"],
}

local function JoinedCount(added, context)
    return ns.Plural(added, JOINED[context or "plain"], Text.RunSaid(added))
end

local FEAR = {
    fled = { name = L["%s tried to flee."], unnamed = L["A creature tried to flee."] },
    feared = { name = L["%s fell under a fear spell."], unnamed = L["A creature fell under a fear spell."] },
}

local function FearOpening(fear)
    local words = type(fear) == "table" and FEAR[fear.kind]
    if not words or type(fear.added) ~= "number" or fear.added < 1 then return end
    local name = type(fear.name) == "string" and Text.KillerName(fear)
    local sign = name and Text.Capital(Fmt(words.name, Text.Written(name))) or words.unnamed
    return sign .. " " .. JoinedCount(fear.added, "soon")
end

local function Against(foes)
    if not foes or foes < 2 then return end
    return ns.Plural(foes,
        L["I faced at least %s creature at once.|I faced at least %s creatures at once.##plural"],
        Text.RunSaid(foes))
end

local WITH_OPPONENT = {
    pet = L["I was fighting %1$s when %2$s went for my pet."],
    totem = L["I was fighting %1$s when %2$s went for my totem."],
    joined = L["I was fighting %1$s when %2$s joined in."],
}

local function Opening(rec)
    if (rec.added or 0) == 0 then return Against(rec.foes) end
    local name = Text.KillerName(rec)
    name = name and Text.Written(name)
    local opponent = rec.opponent and Text.KillerName({ name = rec.opponent })
    if opponent then
        local extra = rec.name == rec.opponent and L["another##creature"] or name or L["another creature"]
        return Fmt(WITH_OPPONENT[rec.actor] or WITH_OPPONENT.joined, Text.Written(opponent), extra)
    end
    -- These creatures were seen going for the companion. That identifies
    -- whom they attacked and leaves what drew them into the fight open.
    if rec.actor == "pet" then
        return name and Text.Capital(Fmt(L["%s went for my pet while I was still fighting."], name))
            or L["Another creature went for my pet while I was still fighting."]
    elseif rec.actor == "totem" then
        return name and Text.Capital(Fmt(L["%s went for my totem while I was still fighting."], name))
            or L["Another creature went for my totem while I was still fighting."]
    elseif name then
        return Text.Capital(Fmt(L["%s joined the fight."], name))
    end
    return JoinedCount(rec.added)
end

-- The death recap may finish later. Match its summary only by the same
-- recorded place and second, without turning a guessed killer into a fact.
local function Death(rec, entry)
    local matched
    for _, death in ipairs(entry.observedDeaths or {}) do
        local same = rec.encounter and rec.encounter == death.encounterID
            or not rec.encounter and death.t == rec.t and death.mapID == rec.mapID
        if same and not (death.probable or death.environment or death.custom) then
            if matched then return end
            matched = death
        end
    end
    return matched
end

local function CloseCall(rec, entry)
    if type(rec.started) ~= "number" then return end
    local matched
    for _, call in ipairs(entry.closeCalls or {}) do
        if call.t == rec.t and call.mapID == rec.mapID and (call.seconds or -1) == rec.t - rec.started
            and not call.inserted and not ns.CloseCalls.ContextOnly(call) and (not rec.confirmed or call.confirmed) then
            if matched and not ns.CloseCalls.SameRecord(matched, call) then return end
            matched = call
        end
    end
    return matched
end

local CONTROL_WORDS = {
    STUN = L["I was stunned."], STUN_MECHANIC = L["I was stunned."],
    ROOT = L["I was held in place."], SNARE = L["I was slowed."],
    SILENCE = L["I was silenced."], DISARM = L["I was disarmed."],
}

local function ConditionWords(fact)
    local spell = fact.spell and Text.Written(fact.spell)
    local caster = fact.source == "ally" and L["An ally"] or fact.source == "foe" and L["A foe"]
    if fact.target == "me" then
        if not spell then
            return CONTROL_WORDS[fact.control]
                or fact.status and Fmt(L["I was under a disabling effect (%s)."], Text.Written(fact.status))
        end
        if fact.source == "self" then return Fmt(L["I used %s on myself."], spell) end
        return caster and Fmt(L["%1$s used %2$s on me."], caster, spell) or Fmt(L["I was affected by %s."], spell)
    end
    local recipient = fact.target == "ally" and L["an ally"]
        or (fact.name and Text.Written(Text.KillerName(fact))) or L["a creature"]
    if not spell then
        return fact.status and Text.Capital(Fmt(L["%1$s was under a disabling effect (%2$s)."],
            recipient, Text.Written(fact.status)))
    end
    if fact.source == "self" then return Fmt(L["I used %1$s on %2$s."], spell, recipient) end
    return caster and Fmt(L["%1$s used %2$s on %3$s."], caster, spell, recipient)
        or Text.Capital(Fmt(L["%1$s was affected by %2$s."], recipient, spell))
end

local function ConditionLines(rec)
    local conditions = rec.pursuit and rec.pursuit.conditions or rec.conditions
    local lines, detail, best = {}, {}, {}
    if rec.pursuit then
        for _, fact in ipairs(conditions or {}) do
            if fact.target ~= "ally" and fact.rank >= 2 and (not best[fact.target] or fact.rank > best[fact.target].rank) then
                best[fact.target] = fact
            end
        end
    end
    for _, fact in ipairs(conditions or {}) do
        local line = ConditionWords(fact)
        if line then
            local into = fact == best[fact.target] and lines or detail
            into[#into + 1] = line
        end
    end
    return lines, detail
end

local function PursuitWords(pursuit, conditions, escaped)
    local name = Text.KillerName(pursuit)
    local seconds = pursuit.seconds
    local duration
    if seconds >= 60 then
        local minutes = math.floor(seconds / 60 + 0.5)
        duration = ns.Plural(minutes, L["about a minute|about %s minutes##plural"], Text.RunSaid(minutes))
    else
        duration = ns.Plural(seconds, L["%s second|%s seconds##plural"], Text.RunSaid(seconds))
    end
    local line
    if name then
        local words = pursuit.interrupted and L["I was on the move for %1$s with %2$s after me."]
            or L["I kept moving for %1$s with %2$s after me."]
        line = Fmt(words, duration, Text.Written(name))
    else
        local words = pursuit.interrupted and L["I was on the move for %s with a creature after me."]
            or L["I kept moving for %s with a creature after me."]
        line = Fmt(words, duration)
    end
    if pursuit.foes >= 3 then
        line = line .. " " .. ns.Plural(pursuit.foes,
            L["At one point, %s creature was after me.|At one point, %s creatures were after me.##plural"],
            Text.RunSaid(pursuit.foes))
    elseif pursuit.pct then
        line = line .. " " .. L["My health was low on the way."]
    end
    if #conditions > 0 then line = line .. " " .. table.concat(conditions, " ") end
    if pursuit.recovered then line = line .. " " .. L["I recovered some health while I was still moving."] end
    if escaped then line = line .. " " .. L["I got clear."] end
    return line
end

local function Outcome(rec, entry, exactDeath, conditions)
    if rec.outcome == "died" then
        local death = exactDeath or Death(rec, entry)
        local line, detail = ns.CombatStories.DeathWords(death)
        return line, death, detail and { detail } or {}
    elseif rec.outcome == "escaped" and rec.pursuit then
        local line, call, details = PursuitWords(rec.pursuit, conditions, true), CloseCall(rec, entry), {}
        if call then
            local note, sources = ns.CloseCalls.JournalStory(call)
            details = sources
            if call.description and Text.Written(call.description) ~= "" then line = note .. " " .. line end
        end
        return line, call, details
    elseif rec.outcome == "survived" then
        local call = CloseCall(rec, entry)
        if call and (rec.confirmed or call.description or call.confirmed) then
            local line, details = ns.CloseCalls.JournalStory(call)
            return line, call, details
        end
        if rec.pct then
            return L["I made it through the fight."], call, { Fmt(L["My health fell to %s."], Text.Health(rec)) }
        end
        if rec.confirmed then return L["I marked this fight as a close call."], call end
    end
end

function BadPulls.Parts(rec, entry, exactDeath)
    local fear = FearOpening(rec.fear)
    local waves = type(rec.waves) == "number" and rec.waves >= 2
    local progression = fear or waves
    local opening = fear or (waves and L["More creatures joined the fight in waves."]) or Opening(rec)
    local conditions, details = ConditionLines(rec)
    local outcome, related, sources = Outcome(rec, entry or {}, exactDeath, conditions)
    if not (opening or outcome) then return end
    sources = sources or {}
    local pursuit = rec.pursuit
    local chase = pursuit and rec.outcome == "died" and PursuitWords(pursuit, conditions)
    local callPct = rec.outcome == "escaped" and related and ns.CloseCalls.HealthPct(related)
    if pursuit and pursuit.pct and callPct ~= pursuit.pct then
        sources[#sources + 1] = Fmt(L["I was down to %s while I was still moving."], Text.Health(pursuit))
    end
    if opening and (fear or not waves) then sources[#sources + 1] = opening end
    for _, detail in ipairs(details) do sources[#sources + 1] = detail end
    if (rec.added or 0) > 0 then
        local named = rec.actor or rec.name or rec.opponent
        if progression then
            if named then sources[#sources + 1] = Opening(rec) end
            if waves then
                sources[#sources + 1] = ns.Plural(rec.waves,
                    L["Creatures joined the fight in %s wave.|Creatures joined the fight in %s waves.##plural"],
                    Text.RunSaid(rec.waves))
            end
            if not fear or rec.added ~= rec.fear.added then sources[#sources + 1] = JoinedCount(rec.added, "total") end
        elseif rec.added > 1 and named then
            sources[#sources + 1] = JoinedCount(rec.added)
        end
        local against = Against(rec.foes)
        if against then sources[#sources + 1] = against end
    end
    return { opening = opening, outcome = outcome, related = related, sources = sources, chase = chase }
end

function BadPulls.Sentence(rec, entry)
    local parts = BadPulls.Parts(rec, entry)
    if parts then return parts.chase and (parts.chase .. " " .. parts.outcome) or parts.outcome or parts.opening end
end

local function Episodes(entry, _, add)
    for _, rec in ipairs(entry.badPulls or {}) do
        local parts = BadPulls.Parts(rec, entry)
        if parts and type(rec.t) == "number" then
            local title = rec.outcome == "escaped" and L["Getting clear"] or parts.outcome and L["A fight"]
                or ((rec.added or 0) > 0 and L["More creatures joined the fight"] or L["Several creatures at once"])
            if not parts.outcome and parts.sources[1] == parts.opening then table.remove(parts.sources, 1) end
            local words = parts.chase and (parts.chase .. " " .. parts.outcome) or parts.outcome or parts.opening
            add(Text.Story({ at = rec.t, priority = 80, text = words, title = title,
                records = { rec, parts.related }, sources = parts.sources, automatic = parts.outcome ~= nil,
                followsStory = rec.encounter and ("fight:" .. rec.encounter) }))
        end
    end
end

-- A reader can still choose a wave-only account. Otherwise its observations
-- appear in the passage's Details or as sources for a chosen outcome.
Text.RegisterLines("bad-pull", { at = 69.5, outing = false, lines = function(entry)
    local lines = {}
    for _, rec in ipairs(entry.badPulls or {}) do
        local parts = BadPulls.Parts(rec, entry)
        if parts then
            if parts.chase then lines[#lines + 1] = parts.chase end
            if parts.outcome then lines[#lines + 1] = parts.outcome end
            for _, detail in ipairs(parts.sources) do lines[#lines + 1] = detail end
        end
    end
    return #lines > 0 and table.concat(lines, " ") or nil
end, episodes = Episodes })
