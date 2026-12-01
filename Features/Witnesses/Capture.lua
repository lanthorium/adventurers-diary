-- Witnesses' capture. A target selection is not an attack, an intention,
-- or a rescue. A death witness requires a continuous, readable targeting
-- streak which existed before the death and is still present at it. Help
-- requires an attributed kill of an observed threat, or Meter.lua's
-- recipient-specific healing, absorption or dispel in one new encounter.
--
-- The target game hides health and the combat log. Nothing here derives
-- health from aggregate damage, promotes survival into a rescue, or awards
-- an unclaimed kill to whoever happened to have a creature targeted.
--
-- This file stays after Capture/ in the TOC. Nearby's reunion snapshot is
-- therefore taken before a witness first observes a character. The meter
-- helper is loaded directly before this file; the feature owns all these
-- listeners and writes no new core event or schema.

local addonName, ns = ...
local Witnesses = ns.Witnesses
local Meter = Witnesses.Meter
local WAIT = { scan = 1, gap = Witnesses.WATCHING.gap, death = 5, settle = 5 }
local POINTED = { "target", "focus", "mouseover" }
local POINT = { target = true, focus = true, mouseover = true }
local PLATE = {}
for _, unit in ipairs(ns.Units.Plates) do PLATE[unit] = true end
local removedPlates = {}
local fights, ambient, ticker = {}, nil, nil
local pendingSample
local KEEP = 3

local function Clock() return GetTime and GetTime() or ns.Now() end

local function Flag(fn, unit)
    if type(fn) ~= "function" then return nil end
    return ns.Plain(fn(unit))
end

local function Exists(unit)
    return ns.Plain(UnitExists(unit)) == true
end

local function InView(unit)
    return not UnitIsVisible or ns.Plain(UnitIsVisible(unit)) == true
end

local function Visible(unit)
    return Exists(unit) and InView(unit)
end

local function Current()
    local f = fights[#fights]
    return f and not f.ended and not f.death and not f.cancelled and f or nil
end

local function NewFight(ambientOnly)
    local first, surname = ns.NameFromUnit("player")
    return { started = ns.Now(), clock = Clock(), foes = {}, liveFoes = {}, plates = {}, people = {}, streak = {},
        maximum = Flag(UnitHealthMax, "player"),
        aids = {}, killed = {}, fallen = {}, forgotten = {}, names = {}, ambient = ambientOnly,
        ownerName = ns.JoinName(first, surname), encounter = not ambientOnly and ns.CombatStories.Current() or nil }
end

local function Ambient()
    if not ambient then ambient = NewFight(true) end
    return ambient
end

local function Trace(message, ...)
    if not ns.DebugOn() then return end
    if select("#", ...) > 0 then message = message:format(...) end
    ns.Debug("witnesses: %s", message)
    local log = ns.db.witnessTrace
    if type(log) ~= "table" then log = {}; ns.db.witnessTrace = log end
    log[#log + 1] = date("%H:%M:%S", ns.Now()) .. " " .. message
    while #log > 600 do table.remove(log, 1) end
end

local function Each(group, fn)
    for _, unit in ipairs(POINTED) do fn(unit) end
    for _, unit in ipairs(ns.Units.Plates) do
        if not removedPlates[unit] then fn(unit) end
    end
    for _, unit in ipairs(group) do fn(unit) end
end

-- An exact creature GUID, observed in combat with the player targeted.
-- Clicking a hostile creature, or seeing one idle nearby, is not enough.
local function Creature(f, unit, guid)
    local npcID = ns.NpcID(guid)
    if not npcID or ns.Plain(UnitCanAttack("player", unit)) ~= true
        or Flag(UnitAffectingCombat, unit) ~= true or Flag(UnitIsDeadOrGhost, unit) ~= false then return end
    local target = ns.SafeGUID(UnitGUID(unit .. "target"))
    local patient = f.people[target]
    if not target or (target ~= ns.ownGUID and (not patient or patient.hostile)) then return end
    local name = ns.Plain((UnitName(unit)))
    local rank = UnitClassification and ns.Plain(UnitClassification(unit))
    f.foes[guid] = { npcID = npcID, name = type(name) == "string" and name or nil,
        rank = type(rank) == "string" and rank ~= "normal" and rank or nil, last = Clock(), target = target }
    if target == ns.ownGUID then f.liveFoes[guid] = true end
end

local function Person(f, unit, seen, visible, guid, target)
    -- Even an offscreen unit's readable identity can disambiguate meter names.
    if guid == nil then guid = UnitGUID(unit) end
    guid = ns.SafeGUID(guid)
    if not guid or guid == ns.ownGUID then return end
    -- Identity ambiguity is useful even when this person is not an
    -- eligible helper: an AFK, dead or distant namesake may have been a
    -- meter spell's recipient earlier in this same encounter.
    local first, surname = ns.NameFromUnit(unit)
    local name = ns.JoinName(first, surname)
    if name and name ~= "" then
        local previous = f.names[name]
        if previous == nil then f.names[name] = guid
        elseif previous ~= guid then f.names[name] = false end
        if f.ownerName == name then f.ambiguousOwner = true end
    end
    if visible == nil then visible = InView(unit) end
    if not visible or f.forgotten[guid] then return end
    if seen then seen[guid] = true end
    local streak = f.streak[guid]
    local fighting, dead, afk = Flag(UnitAffectingCombat, unit), Flag(UnitIsDeadOrGhost, unit), Flag(UnitIsAFK, unit)
    -- Unknown is not false. In particular a restricted AFK/combat value
    -- must not create the appearance of an idle, deliberate spectator.
    local hostile = ns.Plain(UnitCanAttack("player", unit))
    -- An attackable player can supply metered aid, but a glance alone
    -- does not make them a witness.
    if (hostile ~= false and (hostile ~= true or not f.encounter)) or dead ~= false or afk ~= false
        or (fighting ~= true and fighting ~= false) then
        if streak then streak.broken = true end
        if f.people[guid] then f.people[guid].uncertain = true end
        return
    end
    local now = Clock()
    if target == nil then target = ns.Plain(UnitGUID(unit .. "target")) end
    if f.ambient and target ~= ns.ownGUID then
        if streak then streak.broken = true end
        return
    end
    local person = f.people[guid]
    if not person then
        local record = ns.Characters.ObserveUnit(unit)
        if not record then return end
        person = { record = record }
        f.people[guid] = person
    end
    person.last, person.unit, person.hostile = now, unit, hostile
    person.maximum = Flag(UnitHealthMax, unit) or person.maximum
    person.grouped = ns.Roster.Has(guid) == true
    local session = ns.Sessions.Current()
    person.session = session and session.participants[guid] and session.id or nil
    local looking = not hostile and fighting == false and not ns.Roster.Has(guid)
        and (target == ns.ownGUID or f.liveFoes[target] == true)
    if not looking then
        if streak then streak.broken = true end
        return
    end
    if not streak or streak.broken or now - streak.last > WAIT.gap or now < streak.last then
        streak = { from = now, last = now, samples = 1, target = target }
        f.streak[guid] = streak
    elseif now > streak.last then
        streak.last, streak.samples, streak.target = now, streak.samples + 1, target
    end
end

local function RememberPlate(f, unit, guid, target)
    if PLATE[unit] and guid then f.plates[unit] = { guid = guid, target = target } end
end

local function ReadAll(f, skipped)
    pendingSample = nil
    -- First find threats so a person's position in the token list cannot
    -- decide whether their target is recognised as part of this fight.
    f.liveFoes = {}
    wipe(f.plates)
    local group, seen = ns.Units.Group(), {}
    if f.ambient then
        Each(group, function(unit)
            if unit == skipped or not Exists(unit) then return end
            local guid = ns.Plain(UnitGUID(unit)) or false
            RememberPlate(f, unit, guid)
            Person(f, unit, seen, nil, guid)
        end)
    else
        -- Nil visibility means the token did not exist. False means it
        -- existed offscreen and may still supply a readable identity.
        local visibility, guids = {}, {}
        Each(group, function(unit)
            if unit == skipped then return end
            local guid, targetGUID
            if Exists(unit) then
                local visible = InView(unit)
                guid = ns.Plain(UnitGUID(unit)) or false
                visibility[unit], guids[unit] = visible, guid
                if visible then Creature(f, unit, guid) end
            end
            local target = unit .. "target"
            if Visible(target) then
                targetGUID = ns.Plain(UnitGUID(target))
                Creature(f, target, targetGUID)
            end
            RememberPlate(f, unit, guid, targetGUID)
        end)
        Each(group, function(unit)
            local visible = visibility[unit]
            if visible ~= nil then Person(f, unit, seen, visible, guids[unit]) end
        end)
    end
    for guid, streak in pairs(f.streak) do
        if not seen[guid] then streak.broken = true end
    end
end

local function StillKnown(f, guid)
    local person = f.people[guid]
    return person and ns.Characters.Get(guid) == person.record
end

local PRIORITY = { "heal", "absorb", "dispel", "kill" }
local COUNTERS = { heal = "healed", absorb = "absorbed", dispel = "dispelled", kill = "kills" }

local function Aid(f, guid)
    if not f.aids[guid] then f.aids[guid] = {} end
    return f.aids[guid]
end

local function Write(f, guid, kind, context)
    if f.cancelled or not StillKnown(f, guid) then return end
    context.evidence, context.started, context.ended = 1, f.started, f.death or f.ended
    local person = f.people[guid]
    context.grouped = person.grouped or nil
    if kind ~= Witnesses.WATCHED then context.encounter = ns.CombatStories.Reference(f.encounter) end
    ns.Interactions.Add(guid, kind, { time = f.death or f.ended, where = f.where, context = context,
        session = person.session or false })
    Trace("%s: %s (%s)", kind, ns.Characters.FullName(guid) or guid, context.method)
end

local function Finalize(f)
    if f.finalized or f.cancelled then return end
    f.finalized = true
    for guid, aid in pairs(f.aids) do
        local context = {}
        for _, action in ipairs(PRIORITY) do
            local amount = aid[action]
            if amount and amount > 0 then
                context[COUNTERS[action]] = amount
                local substantial = ns.CombatStories.SubstantialAid(action, amount, f.maximum)
                if not context.action or (substantial and not context.substantial) then
                    context.action, context.amount, context.substantial = action, amount, substantial or nil
                end
            end
        end
        if context.action then
            context.method = context.action == "kill" and "party_kill" or "meter"
            context.meterSession = aid.meterSession
            -- One attributed creature only. A single card must not name
            -- whichever of several foes happened to be targeted last.
            if context.action == "kill" and aid.foe and not aid.many then
                context.npcID, context.name, context.rank = aid.foe.npcID, aid.foe.name, aid.foe.rank
                context.actionAt = aid.killAt
            end
            Write(f, guid, f.death and Witnesses.HELPED or Witnesses.AID, context)
        end
    end
    for guid, watched in pairs(f.witnesses or {}) do
        if not f.aids[guid] then
            Write(f, guid, Witnesses.WATCHED, { method = "target_streak", action = "witness",
                watched = watched, subZone = f.where and f.where.subZone })
        end
    end
end

local function Finish(f)
    if f.finishing or f.cancelled then return end
    f.finishing = true
    f.ended = f.ended or f.death or ns.Now()
    f.where = f.where or ns.Where()
    if f.ambient then Finalize(f); return end
    f.maximum = Flag(UnitHealthMax, "player") or f.maximum
    Meter.Finish(f, function(values, sessionID, others)
        if f.cancelled or f.finalized then return end
        for guid, valuesForPerson in pairs(values or {}) do
            if StillKnown(f, guid) then
                local aid = Aid(f, guid)
                for action, amount in pairs(valuesForPerson) do aid[action] = amount end
                aid.meterSession = sessionID
            end
        end
        if others then
            local proven = {}
            for _, fact in ipairs(others) do
                if StillKnown(f, fact.recipient) and (not fact.actor or StillKnown(f, fact.actor)) then
                    fact.grouped = f.people[fact.recipient].grouped or nil
                    fact.recipientFell = f.fallen[fact.recipient]
                    fact.substantial = not fact.actor and ns.CombatStories.SubstantialAid(fact.action, fact.amount,
                        f.people[fact.recipient].maximum) or nil
                    fact.amount = nil
                    proven[#proven + 1] = fact
                end
            end
            ns.CombatStories.Aid(f.encounter, proven)
        end
        f.meterDone = true
        if f.death or f.settled then Finalize(f) end
    end)
    -- PLAYER_REGEN_ENABLED can precede PLAYER_DEAD. Give that ordering
    -- its existing leeway before deciding whether the encounter survived.
    ns.After(WAIT.settle, function()
        f.settled = true
        if f.meterDone then Finalize(f) end
    end)
end

local function Scan()
    if ns.InBattleground() or Flag(UnitIsDeadOrGhost, "player") ~= false then return end
    local f = Current() or Ambient()
    ReadAll(f)
    if f.ambient then
        local any = false
        for _, streak in pairs(f.streak) do if not streak.broken then any = true; break end end
        if not any and ticker then ticker.Cancel(); ticker = nil; ambient = nil end
    end
end

local function Tick()
    if not ticker then ticker = ns.Every(WAIT.scan, Scan) end
end

local function CanObserve()
    return not ns.InBattleground() and Flag(UnitIsDeadOrGhost, "player") == false
end

local function KeepWatching(f)
    for _, streak in pairs(f.streak) do if not streak.broken then Tick(); return end end
    if f.ambient then ambient = nil end
end

local function Observe()
    pendingSample = nil
    if not CanObserve() then return end
    local f = Current() or Ambient()
    ReadAll(f)
    KeepWatching(f)
end

local function QueueSample()
    if pendingSample then return end
    local sample = {}
    pendingSample = sample
    ns.After(0, function()
        if pendingSample == sample then Observe() end
    end)
end

local function ThreatThrough(f, plate)
    return plate and (f.liveFoes[plate.guid] or f.liveFoes[plate.target])
end

local function ObservesThrough(f, plate)
    if not plate then return false end
    local streak = f.streak[plate.guid]
    return (streak and not streak.broken) or ThreatThrough(f, plate)
end

local function ObservePlate(event, unit)
    unit = ns.Plain(unit)
    if not PLATE[unit] then return end
    local removed = event == "NAME_PLATE_UNIT_REMOVED"
    -- The removal event can precede the token becoming unreadable. Keep
    -- excluding that slot until the client's next arrival for it.
    if removed then
        removedPlates[unit] = true
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        removedPlates[unit] = nil
    elseif removedPlates[unit] then
        return
    end
    if not CanObserve() then return end
    local f = Current() or Ambient()
    local previous = f.plates[unit]
    if event == "UNIT_TARGET" and ThreatThrough(f, previous) then
        ReadAll(f)
        KeepWatching(f)
        return
    end
    local guid = not removed and Exists(unit) and ns.Plain(UnitGUID(unit))
    if not guid then
        f.plates[unit] = nil
        -- A disappearance can end a streak immediately. A different token
        -- for the same GUID may still corroborate it.
        if ObservesThrough(f, previous) then
            ReadAll(f, unit)
            KeepWatching(f)
        else
            QueueSample()
        end
        return
    end

    local visible = InView(unit)
    local targetUnit = unit .. "target"
    local target = visible and ns.Plain(UnitGUID(targetUnit)) or false
    -- Losing an observed threat or seeing someone study a creature needs
    -- the complete two-pass read. Ordinary arrivals touch just their own
    -- plate so a crowd does not rescan the whole scene for each arrival.
    if (previous and previous.guid ~= guid and ObservesThrough(f, previous))
        or (not f.ambient and ((ThreatThrough(f, previous) and previous.target ~= target)
            or (ns.NpcID(target) and ns.SafeGUID(guid) and Flag(UnitAffectingCombat, unit) == false
                and ns.Plain(UnitCanAttack("player", unit)) == false))) then
        ReadAll(f)
        KeepWatching(f)
        return
    end

    RememberPlate(f, unit, guid, target)
    if not f.ambient then
        if visible then Creature(f, unit, guid) end
        if ns.NpcID(target) and Visible(targetUnit) then Creature(f, targetUnit, target) end
    end
    Person(f, unit, nil, visible, guid, target)
    local streak = f.streak[guid]
    if streak and not streak.broken then Tick() end
    QueueSample()
end

local function Died()
    if ns.InBattleground() or ns.Feigning("player") or (ns.Duelling and ns.Duelling()) then return end
    pendingSample = nil
    local now, at = ns.Now(), Clock()
    local f = fights[#fights]
    if not f or f.finalized or f.cancelled
        or (f.ended and (not f.endedDead or now - f.ended > WAIT.death)) then f = ambient end
    if not f or f.death then return end
    -- Capture the pre-death streak first. ReadAll at the death may
    -- corroborate it, but can never turn a first look into a witness.
    local before = {}
    for guid, streak in pairs(f.streak) do
        if not streak.broken and streak.samples >= 2 and streak.from < at and at - streak.last <= WAIT.gap then
            before[guid] = { from = streak.from, last = streak.last }
        end
    end
    ReadAll(f)
    f.witnesses = {}
    for guid, previous in pairs(before) do
        local streak = f.streak[guid]
        if streak and not streak.broken and streak.from == previous.from and streak.last == at then
            f.witnesses[guid] = math.floor((at - previous.from) * 10 + 0.5) / 10
        end
    end
    f.death, f.where = now, ns.Where()
    if ticker then ticker.Cancel(); ticker = nil end
    ambient = nil
    Finish(f)
end

ns.On("PLAYER_REGEN_DISABLED", function()
    if Current() or ns.InBattleground() or Flag(UnitIsDeadOrGhost, "player") ~= false
        or (ns.Duelling and ns.Duelling()) then return end
    local previous = fights[#fights]
    if previous and previous.finishing and not previous.finalized then
        Meter.Cancel(previous)
        Finalize(previous)
    end
    local f = NewFight()
    fights[#fights + 1] = f
    while #fights > KEEP do table.remove(fights, 1) end
    ambient = nil
    Meter.Start(f)
    ReadAll(f)
    Tick()
end)

ns.On("PLAYER_REGEN_ENABLED", function()
    local f = Current()
    if f then
        ReadAll(f)
        f.ended, f.where = ns.Now(), ns.Where()
        f.endedDead = Flag(UnitIsDeadOrGhost, "player") == true
        if ns.Duelling and ns.Duelling() then f.cancelled = true; Meter.Cancel(f) end
        Finish(f)
    elseif not fights[#fights] then Meter.Snapshot() end
    if ticker then ticker.Cancel(); ticker = nil end
    Observe()
end)

ns.On("PARTY_KILL", function(_, attacker, victim)
    local f = Current()
    attacker, victim = ns.SafeGUID(attacker), ns.Plain(victim)
    if not f or not attacker or type(victim) ~= "string" or f.killed[victim] then return end
    local foe, person = f.foes[victim], f.people[attacker]
    if not foe or foe.target == attacker then return end
    if attacker ~= ns.ownGUID and (not person or Clock() - person.last > WAIT.gap or not StillKnown(f, attacker)) then return end
    -- A known actor must still be this friendly, living player, rather
    -- than a recycled nameplate or a character observed before a duel.
    local function Actor(unit)
        if removedPlates[unit] then return end
        if Visible(unit) and ns.SafeGUID(UnitGUID(unit)) == attacker
            and ns.Plain(UnitCanAttack("player", unit)) == false
            and Flag(UnitIsDeadOrGhost, unit) == false and Flag(UnitIsAFK, unit) == false then return unit end
    end
    local unit = Actor(person and person.unit or "player")
    if not unit and person and pendingSample then
        -- A plate can disappear before the queued sample reconciles its
        -- aliases. An immediate kill can still name an already-known actor
        -- through a different, currently readable unit token.
        unit = ns.Units.Each(POINTED, Actor) or ns.Units.Each(ns.Units.Plates, Actor)
            or ns.Units.Each(ns.Units.Group(), Actor)
        if unit then Person(f, unit, nil, true, attacker) end
    end
    if not unit then return end
    f.killed[victim] = true
    if foe.target ~= ns.ownGUID then
        if Clock() - foe.last <= WAIT.gap and StillKnown(f, foe.target) then
            ns.CombatStories.Aid(f.encounter, { { actor = attacker ~= ns.ownGUID and attacker or nil,
                recipient = foe.target, action = "kill", name = foe.name, npcID = foe.npcID, rank = foe.rank,
                grouped = f.people[foe.target].grouped or nil, at = ns.Now() } })
        end
        return
    end
    local aid = Aid(f, attacker)
    aid.kill = (aid.kill or 0) + 1
    if aid.victim and aid.victim ~= victim then aid.many = true end
    aid.victim, aid.foe, aid.killAt = victim, foe, ns.Now()
end)

ns.On("PLAYER_DEAD", Died)
ns.On("UNIT_DIED", function(_, guid)
    local f = Current()
    guid = ns.SafeGUID(guid)
    local person = f and guid and f.people[guid]
    if person and Clock() - person.last <= WAIT.gap and StillKnown(f, guid)
        and not ns.Feigning(guid) then f.fallen[guid] = true end
end)
ns.On("SD_DUEL_FINISHED", function()
    local f = fights[#fights]
    if f and not f.finalized then f.cancelled = true; Meter.Cancel(f) end
    ambient, pendingSample = nil, nil
end)
ns.On("PLAYER_TARGET_CHANGED", Observe)
ns.On("PLAYER_FOCUS_CHANGED", Observe)
ns.On("UPDATE_MOUSEOVER_UNIT", Observe)
ns.On("NAME_PLATE_UNIT_ADDED", ObservePlate)
ns.On("NAME_PLATE_UNIT_REMOVED", ObservePlate)
ns.On("GROUP_ROSTER_UPDATE", Observe)
ns.On("UNIT_TARGET", function(_, unit)
    unit = ns.Plain(unit)
    if PLATE[unit] then
        ObservePlate("UNIT_TARGET", unit)
    elseif type(unit) == "string" and (POINT[unit] or unit:match("^party%d+$") or unit:match("^raid%d+$")) then
        Observe()
    end
end)

local function Reset(event)
    if event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_LEAVING_WORLD" then wipe(removedPlates) end
    for _, f in ipairs(fights) do f.cancelled = true; Meter.Cancel(f) end
    fights, ambient, pendingSample = {}, nil, nil
    if ticker then ticker.Cancel(); ticker = nil end
    Meter.Reset()
    Meter.Snapshot()
end

ns.On("PLAYER_ENTERING_WORLD", Reset)
ns.On("PLAYER_LEAVING_WORLD", Reset)
ns.On("SD_DIARY_CHANGED", Reset)
ns.On("PLAYER_ALIVE", function()
    for _, f in ipairs(fights) do if f.death then Meter.Cancel(f); Finalize(f) end end
    Meter.Snapshot()
end)
ns.On("PLAYER_UNGHOST", function()
    for _, f in ipairs(fights) do if f.death then Meter.Cancel(f); Finalize(f) end end
    Meter.Snapshot()
end)

-- Deferred meter work is a store too: forgetting a person removes the
-- pending evidence immediately, even when the caller does not fire a UI
-- refresh. It cannot later put their row or character back in the diary.
ns.RegisterStore("witnesses", function(guid)
    local function Forget(f)
        if not f then return end
        if guid == nil then
            f.cancelled = true
            Meter.Cancel(f)
        else
            f.forgotten[guid] = true
            f.people[guid], f.streak[guid], f.aids[guid] = nil, nil, nil
            f.fallen[guid] = nil
            if f.witnesses then f.witnesses[guid] = nil end
        end
    end
    for _, f in ipairs(fights) do Forget(f) end
    Forget(ambient)
    if guid == nil then
        fights, ambient, pendingSample = {}, nil, nil
        if ticker then ticker.Cancel(); ticker = nil end
        Meter.Reset()
    end
end)

function ns._test.Witnesses() return fights[#fights] or ambient end
ns._test.WitnessesScan = Scan
