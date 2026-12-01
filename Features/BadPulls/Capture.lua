-- A readable enemy targeting you or one of your own helpers is evidence
-- of an engagement. A newly visible nameplate alone is not a new pull.
-- The timed readings also tie a retreat to the same pursuer across strides.
local _, ns = ...
local Journey, Pulls = ns.Journey, ns.BadPulls
local Conditions = Pulls.Conditions
local POINTED = { "target", "focus", "pettarget" }
local CHECK_EVERY = 1
local TARGET_DELAY = 0.2
local CONTINUITY = 3
local WAVE_GAP = 2
local FEAR_WINDOW = 8
local LOW_HEALTH = 15
local MAX_CREATURES = 64
local LONG_RUN, LONG_DISTANCE = 18, 110
local HARD_RUN, HARD_DISTANCE = 8, 65
local MOVE_GAP, MAX_SPEED = 2, 30
local RECOVERY = 20 -- percentage points after a low reading during the run
local fight

-- Aura IDs for Fear, Howl of Terror, Psychic Scream, Scare Beast and
-- Intimidating Shout's secondary targets. Its primary target cowers.
local FEAR_AURAS = {
    [5782] = true, [6213] = true, [6215] = true,
    [5484] = true, [17928] = true,
    [8122] = true, [8124] = true, [10888] = true, [10890] = true,
    [1513] = true, [14326] = true, [14327] = true,
    [20511] = true,
}

local function Read(fn, ...)
    if not fn then return end
    local ok, result = pcall(fn, ...)
    if ok then return ns.Plain(result) end
end

local function Live()
    if ns.Duelling() or ns.InBattleground() then return end
    return Journey.Kept()
end

local function Totem(target)
    if Read(UnitIsOwnerOrControllerOfUnit, "player", target) ~= true then return end
    local name = Read(UnitName, target)
    if type(name) ~= "string" or name == "" or not GetTotemInfo then return end
    for slot = 1, MAX_TOTEMS or 4 do
        local ok, active, totem = pcall(GetTotemInfo, slot)
        if ok and ns.Plain(active) == true and ns.Plain(totem) == name then return true end
    end
end

local function Opponent(unit, inCombat)
    local target = unit .. "target"
    local enemyTarget = Read(UnitGUID, target)
    local role
    if (type(enemyTarget) == "string" and enemyTarget == ns.ownGUID) or Read(UnitIsUnit, target, "player") == true then
        role = "player"
    elseif Read(UnitIsUnit, target, "pet") == true then
        role = "pet"
    elseif Totem(target) then
        role = "totem"
    end
    if not role then return end
    if inCombat == true then return role end
    local threat = Read(UnitThreatSituation, role == "totem" and target or role, unit)
    if type(threat) == "number" and threat > 0 then return role end
end

local function CreatureName(unit)
    local name = Read(UnitName, unit)
    if type(name) == "string" and name ~= "" and name ~= UNKNOWNOBJECT then return name end
end

local function RecentFoe(f, guid, now)
    local seen = type(guid) == "string" and f.creatures[guid]
    if seen and not seen.dead and seen.engagedAt and now - seen.engagedAt <= CONTINUITY then return seen end
end

local function FearCue(f, seen, kind, now)
    local previous = f.cue
    if previous and previous.source == seen and previous.kind == kind and now - previous.at <= FEAR_WINDOW then return end
    f.cue = { source = seen, kind = kind, name = seen.name, at = now }
end

local function LateJoin(f, foe, earlier, cue, now)
    f.added = f.added + 1
    if not f.lastJoin or now - f.lastJoin >= WAVE_GAP then f.waves = f.waves + 1 end
    f.lastJoin = now
    local actor = foe.role ~= "player" and foe.role or nil
    if not f.actor and (actor or not f.name) then
        f.name, f.actor, f.opponent = foe.seen.name, actor, earlier
    end
    if cue then
        if not f.fear then f.fear, f.linkedCue = { kind = cue.kind, name = cue.name, added = 0 }, cue end
        if f.linkedCue == cue then f.fear.added = f.fear.added + 1 end
    end
end

local function PlayerPoint(now)
    if (IsInInstance and Read(IsInInstance) ~= false) or (UnitOnTaxi and Read(UnitOnTaxi, "player") ~= false)
        or (IsFlying and Read(IsFlying) ~= false)
        or ns.Feigning("player") then return end
    local x, y, world = ns.WorldWhere()
    if type(world) ~= "number" then return end
    return { wx = x, wy = y, world = world, at = now }
end

local function Distance(a, b)
    return math.sqrt((a.wx - b.wx)^2 + (a.wy - b.wy)^2)
end

-- A long fight can contain a short run. Count movement only between
-- consecutive readings that both show the same creature going for me.
local function SamplePursuit(f, active, now, pct)
    local prev, here = f.point, PlayerPoint(now)
    if prev and prev.at == now then return end
    f.point = here
    local continuing = {}
    for _, foe in ipairs(active) do
        local seen = foe.seen
        if here and foe.role == "player" and not seen.killed then
            if prev and seen.pursuitAt == prev.at then continuing[#continuing + 1] = seen end
            seen.pursuitAt = now
        end
    end
    if not prev then return end
    local elapsed = now - prev.at
    local distance = here and prev.world == here.world and Distance(prev, here)
    if not distance or elapsed <= 0 or elapsed > MOVE_GAP or distance > MAX_SPEED * elapsed then
        for _, seen in pairs(f.creatures) do seen.run = nil end
        return
    end

    -- A slowed stride still counts. The net distance requirement rules
    -- out a stationary fight with small position changes.
    local moving = distance >= elapsed
    local health = f.lowAt and f.lowAt >= prev.at and f.lowPct
    local restricted
    for _, seen in ipairs(continuing) do
        local run = seen.run
        if run then
            if not moving and restricted == nil then restricted = Conditions.RestrictsMovement() end
            local last = run.lastControl or run.lastMove
            if run.aimedAt ~= prev.at or now - last > MOVE_GAP then
                run, seen.run = nil, nil
            elseif restricted then
                run.lastControl, run.interrupted = now, true
            end
        end
        if moving then
            run = run or { origin = prev, seconds = 0, foes = 0 }
            run.lastMove, run.lastControl = now, nil
            run.seconds, run.distance = run.seconds + elapsed, Distance(run.origin, here)
            run.foes = math.max(run.foes, #continuing)
            if health then run.pct = math.min(run.pct or LOW_HEALTH, health) end
            if pct and run.pct and pct - run.pct >= RECOVERY then run.recovered = true end
            seen.run = run
        end
        if run then run.aimedAt = now end
    end
end

local function Defeated(f)
    local function ReadDeath(unit)
        local guid = Read(UnitGUID, unit)
        local seen = type(guid) == "string" and f.creatures[guid]
        if seen and Read(UnitIsDeadOrGhost, unit) == true then seen.dead = true end
    end
    ns.Units.Each(POINTED, ReadDeath)
    ns.Units.Each(ns.Units.Plates, ReadDeath)
end

local function Pursuit(f, at, here)
    local point = f.point
    if not (here and point and here.world == point.world and at - point.at <= MOVE_GAP
        and Distance(here, point) <= MAX_SPEED * math.max(1, at - point.at)) then return end
    local best, bestGUID, checkedDeaths
    for guid, seen in pairs(f.creatures) do
        local run = seen.run
        if run and not seen.killed and at - (run.lastControl or run.lastMove) <= MOVE_GAP
            and (run.seconds >= LONG_RUN and run.distance >= LONG_DISTANCE
                or (run.foes >= 3 or run.pct) and run.seconds >= HARD_RUN and run.distance >= HARD_DISTANCE) then
            if not checkedDeaths then
                Defeated(f)
                checkedDeaths = true
            end
            if not seen.dead and (not best or run.seconds > best.seconds or run.seconds == best.seconds and guid < bestGUID) then
                best, bestGUID = run, guid
            end
        end
    end
    if best then
        return { name = f.creatures[bestGUID].name, seconds = best.seconds, foes = best.foes,
            pct = best.pct, recovered = best.recovered, interrupted = best.interrupted,
            conditions = Conditions.During(f, best.origin.at, at) }
    end
end

local function Qualifies(f)
    -- Three creatures on you or your helpers can be noteworthy even with
    -- an unreadable opening. Two suffice when an extra is seen joining.
    return f.foes >= 3 or f.added > 0
end

local function Health(f)
    local now, max = Read(UnitHealth, "player"), Read(UnitHealthMax, "player")
    if type(now) ~= "number" or type(max) ~= "number" or max <= 0 or now <= 0 then return end
    local pct = 100 * now / max
    if pct <= LOW_HEALTH then
        pct = math.max(1, math.floor(pct + 0.5))
        if Qualifies(f) then f.pct = math.min(f.pct or LOW_HEALTH, pct) end
        f.lowAt, f.lowPct = ns.Now(), pct
    end
    return pct
end

local function Sample(f, timed)
    local now = ns.Now()
    local active, visited, idle = {}, {}, {}
    local function Creature(unit)
        if Read(UnitExists, unit) ~= true then return end
        local guid = Read(UnitGUID, unit)
        if type(guid) ~= "string" or guid:sub(1, 9) ~= "Creature-" or visited[guid] then return end
        local seen = f.creatures[guid]
        local dead = Read(UnitIsDeadOrGhost, unit)
        if dead == true and seen then seen.dead = true end
        if dead ~= false or Read(UnitCanAttack, "player", unit) ~= true then return end
        if not seen then
            if f.count >= MAX_CREATURES then return end
            seen = {}
            f.creatures[guid], f.count = seen, f.count + 1
        end
        seen.dead = nil
        local inCombat = Read(UnitAffectingCombat, unit)
        local role = Opponent(unit, inCombat)
        if role then
            visited[guid], idle[seen] = true, nil
            active[#active + 1] = { seen = seen, role = role, unit = unit }
        elseif inCombat == false and not seen.fought then
            idle[seen] = true
        end
    end
    ns.Units.Each(POINTED, Creature)
    ns.Units.Each(ns.Units.Plates, Creature)
    f.foes = math.max(f.foes, #active)

    local continuing, earlier = false, nil
    for _, foe in ipairs(active) do
        local seen = foe.seen
        seen.name = seen.name or CreatureName(foe.unit)
        local at = seen.engagedAt
        if at and now - at <= CONTINUITY then
            continuing, earlier = true, earlier or seen.name
        end
    end
    local cue = f.cue
    if cue and now - cue.at > FEAR_WINDOW then cue = nil end
    local ongoing = continuing or (cue and not cue.source.dead)
    for _, foe in ipairs(active) do
        local seen = foe.seen
        if ongoing and not seen.fought and seen.idleAt and now - seen.idleAt <= CONTINUITY then
            LateJoin(f, foe, earlier, cue, now)
        end
        seen.fought, seen.engagedAt = true, now
    end
    for seen in pairs(idle) do seen.idleAt = now end
    local pct = Health(f)
    if timed then SamplePursuit(f, active, now, pct) end
end

local function Record(f, outcome, at, where)
    if not (f.pursuit or Qualifies(f)) then return end
    Pulls.Record(f.j, {
        t = at, started = f.started, foes = f.foes, added = f.added,
        waves = f.waves >= 2 and f.waves or nil, fear = f.fear,
        name = f.name, actor = f.actor, opponent = f.opponent, outcome = outcome,
        pct = outcome == "survived" and f.pct or nil,
        pursuit = f.pursuit,
        conditions = not f.pursuit and Conditions.During(f, f.started, at) or nil,
        encounter = (outcome ~= "observed" or Pulls.Noteworthy(f)) and ns.CombatStories.Reference(f.encounter) or nil,
    }, where)
end

local function Reset() fight = nil end

local function FinishAlive(f)
    if not f.alive or Live() ~= f.j or ns.Feigning("player") or Read(UnitIsDeadOrGhost, "player") ~= false then return end
    f.pursuit = Pursuit(f, f.ended, f.finishPoint)
    Record(f, f.pursuit and "escaped" or f.pct and "survived" or "observed", f.ended, f.where)
    return true
end

local function Tick(f)
    if fight ~= f then return end
    if Live() ~= f.j then Reset(); return end
    if f.ended then return end
    Sample(f, true)
    if C_Timer and C_Timer.After then ns.After(CHECK_EVERY, function() Tick(f) end) end
end

-- Catch a change between samples without scanning for every plate event.
ns.On("UNIT_TARGET", function(_, unit)
    local f = fight
    if not f or f.queued or f.ended then return end
    unit = ns.Plain(unit)
    if type(unit) ~= "string" or not (unit == "target" or unit == "focus" or unit == "pettarget"
        or unit:match("^nameplate%d+$")) then return end
    f.queued = true
    ns.After(TARGET_DELAY, function()
        f.queued = nil
        if fight == f and not f.ended and Live() == f.j then
            Sample(f)
        end
    end)
end)

ns.On("PLAYER_REGEN_DISABLED", function()
    local j = Live()
    if not j then Reset(); return end
    if fight then
        if not fight.ended then return end
        FinishAlive(fight)
    end
    fight = { j = j, started = ns.Now(), creatures = {}, count = 0, foes = 0, added = 0, waves = 0,
        encounter = ns.CombatStories.Current() }
    Tick(fight)
end)

-- The text and GUID can be restricted. Accept only the known system
-- sentence from a creature already observed fighting this player.
ns.On("CHAT_MSG_MONSTER_EMOTE", function(_, text, ...)
    local f = fight
    if not f or f.ended then return end
    text = ns.Plain(text)
    if type(text) ~= "string" or Live() ~= f.j then return end
    local now = ns.Now()
    local seen = RecentFoe(f, ns.Plain((select(11, ...))), now) -- chat argument 12 is the GUID
    if not seen then return end
    local ending = " attempts to run away in fear"
    local words = text:gsub("[!.]$", "")
    if words == "%s" .. ending or (seen.name and words == seen.name .. ending) then
        FearCue(f, seen, "fled", now)
    end
end)

-- An applied aura identifies its recipient. A cast success has no such
-- proof and can occur even when the creature resists the spell.
ns.On("UNIT_AURA", function(_, unit, update)
    local f = fight
    if not f or f.ended then return end
    unit, update = ns.Plain(unit), ns.Plain(update)
    if type(unit) ~= "string" or type(update) ~= "table" or Live() ~= f.j then return end
    local added = ns.Plain(update.addedAuras)
    if type(added) ~= "table" then return end
    local now = ns.Now()
    local guid = Read(UnitGUID, unit)
    local seen = RecentFoe(f, guid, now)
    local feared
    for _, aura in ipairs(added) do
        aura = ns.Plain(aura)
        if type(aura) == "table" then
            local spell = ns.Plain(aura.spellId)
            if seen and not feared and type(spell) == "number" and FEAR_AURAS[spell] then
                FearCue(f, seen, "feared", now)
                feared = true
            end
            Conditions.Aura(f, unit, guid, seen, aura, now)
        end
    end
end)

ns.On("LOSS_OF_CONTROL_ADDED", function(_, unit, index)
    local f = fight
    if not f or f.ended or Live() ~= f.j then return end
    unit, index = ns.Plain(unit), ns.Plain(index)
    if type(unit) ~= "string" or type(index) ~= "number" then return end
    local now, guid = ns.Now(), Read(UnitGUID, unit)
    Conditions.AddControl(f, unit, guid, RecentFoe(f, guid, now), index, now)
end)

ns.On("UNIT_HEALTH", function(_, unit)
    local f = fight
    if f and not f.ended and ns.Plain(unit) == "player" and Live() == f.j then Health(f) end
end)

ns.On("PARTY_KILL", function(_, _, victim)
    victim = ns.Plain(victim)
    local seen = fight and type(victim) == "string" and fight.creatures[victim]
    if seen then seen.killed = true end
end)

ns.On("SD_YOU_DIED", function(_, death)
    local f = fight
    Reset()
    if f and Live() == f.j and death.time >= f.started then
        f.pursuit = Pursuit(f, death.time, PlayerPoint(death.time))
        Record(f, "died", death.time, death.where)
    end
end)

ns.On("PLAYER_REGEN_ENABLED", function()
    local f = fight
    if not f or f.ended then return end
    if Live() ~= f.j or ns.Feigning("player") then Reset(); return end
    f.ended = ns.Now()
    local dead = Read(UnitIsDeadOrGhost, "player")
    if dead == false then
        f.finishPoint = f.point and PlayerPoint(f.ended)
        f.alive, f.where = true, Journey.Spot()
        Health(f)
        ns.After(0, function()
            if fight == f and FinishAlive(f) then Reset() end
        end)
    end
    -- The death event can arrive after combat ends, even if the death
    -- flag is unreadable. A loading screen or a new fight discards this window.
    ns.After(2, function() if fight == f then Reset() end end)
end)

ns.On("PLAYER_LEAVING_WORLD", Reset)
ns.On("PLAYER_ENTERING_WORLD", Reset)
ns.On("PLAYER_LOGOUT", Reset)
ns.On("SD_DUEL_STARTED", Reset)
ns.On("SD_DUEL_FINISHED", Reset)
ns.On("SD_SETTING_CHANGED", function(_, key, enabled)
    if key == "keepRoute" and not enabled then Reset() end
end)
