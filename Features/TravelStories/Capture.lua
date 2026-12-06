-- Read the same outdoor samples the diary put on its map. A passage ends
-- at an observed place, and the work between outings lives only in memory.
local _, ns = ...
local Journey, Travel = ns.Journey, ns.TravelStories
local RANGE = Travel.RANGE
local leg, fight, interrupted, returnTo

local function Break()
    leg, fight = nil, nil
end

local function Reset()
    Break()
    interrupted, returnTo = nil, nil
end

local function Mode()
    if IsFlying and ns.Plain(IsFlying()) ~= false then return "unreadable flight" end
    if IsSwimming then
        local swimming = ns.Plain(IsSwimming())
        if swimming == true then return "swimming" end
        if swimming ~= false then return end
    end
    local mounted = IsMounted and ns.Plain(IsMounted())
    if mounted == true then return "mounted" end
    if mounted == false then return "foot" end
end

local function WithPlace(sample)
    local place = not sample.city and sample.subZone
    if type(place) ~= "string" or place == "" then place = ns.MapName(sample.mapID) end
    return setmetatable({ place = place }, { __index = sample })
end

local function SameName(a, b)
    return a and b and a.mapID == b.mapID and a.place == b.place
end

local function NamedLandmark(sample)
    return not sample.city and sample.subZone == sample.place and sample.place ~= ns.MapName(sample.mapID)
end

local function Start(j, sample, mode, confirmed, prior)
    leg = { j = j, mode = mode, first = sample, prev = sample, at = sample.t,
        confirmed = confirmed, points = { sample }, distance = 0, stationary = sample.t, foes = {}, prior = prior,
        namedStart = NamedLandmark(sample) }
end

local function FirstArrival(j, sample)
    for _, rec in ipairs(Travel.List(j)) do
        if rec.origin and rec.arrival and rec.arrival.mapID == sample.mapID and rec.arrival.name == sample.place then return nil end
    end
    return true
end

-- A creature glimpsed while standing still is not a passage. Only the
-- readable nearby snapshots along the travelling leg contribute here.
local function Foes()
    local found = ns.ObservedHostiles(27)
    for _, foe in ipairs(found) do
        if not leg.foes[foe.guid] and leg.foesCount ~= 12 then
            leg.foes[foe.guid] = foe
            leg.foesCount = (leg.foesCount or 0) + 1
        end
    end
end

local function Summary(footLevel)
    local count, best, name, same = 0, nil, nil, true
    for _, foe in pairs(leg.foes) do
        if count == 0 then name = foe.name elseif name ~= foe.name then same = false end
        count = count + 1
        if foe.level then best = math.max(best or 0, foe.level) end
    end
    if count > 0 and (count >= 2 or best and footLevel and best > footLevel) then
        return { count = count, level = best, name = same and name or nil }
    end
end

local function KeepFight(combat, retreat)
    if not (combat and combat.onRoad and Journey.Kept() == leg.j) then return end
    local verified = retreat and true or nil
    Travel.Add(leg.j, nil, retreat or combat.at,
        { fought = true, fightOnly = true, leftCombat = verified, retreated = verified,
            combatStarted = combat.started, combatEnded = combat.ended, combatMapID = combat.endMapID,
            encounter = verified and ns.CombatStories.Reference(combat.encounter) or nil })
end

local function Arrive(j, at, landmark)
    -- Mode can be unavailable even when the sampled outdoor positions are
    -- readable. Those samples establish named local legs, without a mode
    -- or any of the more particular road stories.
    local landmarkOnly = leg.mode == "unknown" or at.t - leg.at > RANGE.expiry
    if landmarkOnly and not landmark then return end
    if leg.fought then
        local onset = leg.combat.at
        local reachedAfterFight = (onset.place and not SameName(onset, at)) or not SameName(leg.resumedAt, at)
        if not reachedAfterFight then
            KeepFight(leg.combat, leg.retreat)
            Travel.Add(j, nil, at, {})
            return
        end
    end
    local trace = not (landmarkOnly or leg.fought or leg.crossed) and Travel.Trace(leg.points)
    return Travel.Add(j, leg.first, at, { mode = leg.mode, landmark = landmark or nil,
        continues = landmark and leg.prior and leg.prior.diaryRecordID or nil,
        trace = trace or nil, continuous = not leg.fought, covered = not leg.fought,
        firstArrival = not landmarkOnly and FirstArrival(j, at) or nil, foes = not landmarkOnly and Summary(at.level) or nil,
        fought = leg.fought, leftCombat = leg.leftCombat, retreated = leg.retreat and true or nil,
        combatStarted = leg.combat and leg.combat.started, combatEnded = leg.combat and leg.combat.ended,
        combatMapID = leg.combat and leg.combat.endMapID,
        encounter = leg.combat and ns.CombatStories.Reference(leg.combat.encounter) or nil })
end

-- Keep the event even if a later gap makes it impossible to attach to an
-- arrival. An observed position at combat onset is independent of the walk.
local function Interrupt(keepArrival)
    if leg then
        KeepFight(leg.combat, leg.retreat)
        KeepFight(fight)
        if keepArrival and leg.confirmed and leg.mode ~= "unknown" then
            interrupted = { j = leg.j, before = leg.first, t = leg.prev.t }
        end
    end
    if not keepArrival then interrupted = nil end
    Break()
end

local function ConfirmArrival(j, here, prev)
    if not interrupted then return end
    local before = interrupted.before
    if interrupted.j ~= j or here.inst ~= before.inst or here.t - interrupted.t > RANGE.expiry then
        interrupted = nil
    elseif SameName(here, prev) then
        if not SameName(here, before) then Travel.Add(j, nil, here, {}) end
        interrupted = nil
    end
end

local function NearbyOnReturn(j, here)
    if not returnTo then return end
    local r = returnTo
    if r.j ~= j or here.t - r.rec.t > RANGE.returnTime or here.inst ~= r.place.inst then
        returnTo = nil
        return
    end
    if here.mapID ~= r.place.mapID or Travel.Distance(here, r.place) > RANGE.samePlace then
        r.left, r.nearAt = true, nil
        return
    end
    if not r.left then return end
    if r.nearAt and here.t - r.nearAt <= RANGE.gap then
        r.rec.returned = here.t
        Journey.Touch()
        returnTo = nil
    else
        r.nearAt = here.t
    end
end

-- Match only a completed combat window bracketed by fresh outdoor readings.
-- The window is never painted as a road. Moving away from an observed
-- hostile survivor makes the narrower retreat claim possible.
local function Resume(here)
    if not fight then return nil end
    local ok = fight.onRoad and fight.ended and here.t >= fight.ended and here.t - fight.ended <= RANGE.gap
        and here.t - fight.started <= RANGE.expiry and here.inst == fight.where.inst
        and Travel.Distance(here, fight.where) <= (here.t - fight.where.t) * 12 + 20
    if not ok then return false end
    KeepFight(leg.combat, leg.retreat)
    leg.fought, leg.leftCombat, leg.combat, leg.resumedAt, leg.retreat = true, true, fight, here, nil
    -- Two fresh readings must confirm the arrival after combat.
    leg.candidate = nil
    if fight.foe and here.mapID == fight.at.mapID and here.inst == fight.at.inst
        and Travel.Distance(here, fight.at) >= RANGE.minimum
        and ns.Plain(UnitGUID("target")) == fight.foe and ns.Plain(UnitIsDeadOrGhost("target")) == false
        and ns.Plain(UnitCanAttack("player", "target")) == true then
        leg.retreat = here
    end
    fight = nil
    return true
end

local function Observe(_, j, sample)
    local here, mode = WithPlace(sample), Mode()
    if type(here.inst) ~= "number" or not here.place then return Interrupt(false) end
    if mode == "unreadable flight" then return Interrupt(true) end
    mode = mode or "unknown"
    NearbyOnReturn(j, here)
    if not leg or leg.j ~= j then
        if leg then Reset() end
        return Start(j, here, mode)
    end
    local prev = leg.prev
    if here.t <= prev.t then return end
    local distance, gap = Travel.Distance(prev, here), here.t - prev.t
    local localRoad = not leg.crossed and here.mapID == leg.first.mapID
    local expiry = localRoad and leg.namedStart and not leg.fought and RANGE.landmarkExpiry or RANGE.expiry
    if here.inst ~= prev.inst or here.t - leg.at > expiry then
        Interrupt(false)
        return Start(j, here, mode)
    end
    local resumed = Resume(here)
    if resumed == false or (not resumed and (gap > RANGE.gap or distance > Journey.T.teleport)) then
        Interrupt(true)
        return Start(j, here, mode)
    end
    if mode ~= leg.mode then
        local confirmed = not resumed and leg.confirmed and SameName(here, leg.first)
        Interrupt(not confirmed)
        return Start(j, here, mode, confirmed)
    end

    ConfirmArrival(j, here, prev)
    if not leg.confirmed then
        if not SameName(here, leg.first) then return Start(j, here, mode) end
        leg.confirmed = true
    end

    leg.prev = here
    if here.mapID ~= prev.mapID then leg.crossed = true end
    if not resumed then leg.distance = leg.distance + distance end
    local keepRoadDetail = mode ~= "unknown" and here.t - leg.at <= RANGE.expiry
    if keepRoadDetail then leg.points[#leg.points + 1] = here end
    if distance >= 5 and not resumed then
        leg.stationary = here.t
        if not leg.fought and keepRoadDetail then Foes() end
    end

    -- Two successive samples prove an arrival. A single boundary reading
    -- that bounces back to the first area does not count as another visit.
    local named = here.place ~= leg.first.place and NamedLandmark(here)
    local away = not SameName(here, leg.first)
        and (mode ~= "unknown" or not localRoad or not leg.namedStart or named)
    local back = not away and leg.away and leg.fought
    if (away or back) and leg.distance >= RANGE.minimum and here.t - leg.first.t >= Journey.T.tick * 3 then
        if SameName(here, leg.candidate) and here.t - leg.candidate.t <= RANGE.gap then
            -- Distinct labels alone can bounce along a border. Each leg
            -- must also end a meaningful distance from its actual start.
            local landmark = localRoad and not leg.fought and leg.namedStart and named
                and Travel.Distance(leg.first, here) >= RANGE.minimum
            local arrival = Arrive(j, here, landmark)
            return Start(j, here, mode, true, landmark and arrival or nil)
        end
        leg.candidate = here
    else
        leg.candidate = nil
    end
    leg.away = leg.away or away
    if SameName(here, leg.first) and not leg.fought and distance < 5 and here.t - leg.stationary >= RANGE.gap then
        local prior = leg.prior
        if prior and (here.t - prior.t > RANGE.landmarkExpiry
            or Travel.Distance(prior.arrival, here) > RANGE.samePlace) then prior = nil end
        return Start(j, here, mode, true, prior)
    end
end

local function FightStarted()
    if ns.Duelling() or ns.InBattleground() then return Reset() end
    if not leg then return end
    local now, prev = ns.Now(), leg.prev
    if leg.mode == "unknown" or now - leg.at > RANGE.expiry then return Interrupt(false) end
    if fight or now - prev.t > RANGE.gap then return Interrupt(true) end
    local at = { t = now, level = prev.level }
    local wx, wy, inst = ns.WorldWhere()
    local mapID, x, y = ns.ZoneWhere()
    if inst == prev.inst and wx and mapID and Travel.Distance(prev, { wx = wx, wy = wy }) <= Journey.T.teleport then
        at.mapID, at.x, at.y = mapID, x, y
        at.wx, at.wy, at.inst = wx, wy, inst
        at.subZone = ns.Plain(GetSubZoneText and GetSubZoneText())
        at = WithPlace(at)
    end
    fight = { started = now, where = prev, at = at, encounter = ns.CombatStories.Current(),
        onRoad = leg.confirmed and leg.distance >= Journey.T.step and now - leg.stationary <= RANGE.gap }
    if UnitDetailedThreatSituation and UnitGUID then
        local _, status = UnitDetailedThreatSituation("player", "target")
        status = ns.Plain(status)
        local guid = ns.Plain(UnitGUID("target"))
        if type(status) == "number" and status > 0 and ns.NpcID(guid) then fight.foe = guid end
    end
end

local function FightEnded()
    if fight and not ns.Duelling() and ns.Plain(UnitIsDeadOrGhost("player")) == false then
        fight.ended, fight.endMapID = ns.Now(), ns.ZoneWhere()
    end
end

local function Died(_, death)
    if leg and leg.mode ~= "unknown" and leg.confirmed and death.time - leg.at <= RANGE.expiry
        and death.time - leg.prev.t <= RANGE.expiry and leg.distance >= RANGE.minimum
        and (fight or death.time - leg.prev.t <= RANGE.gap) and not ns.InBattleground() then
        local mapID, x, y = ns.ZoneWhere()
        local wx, wy, inst = ns.WorldWhere()
        if mapID and x and y and wx and inst == leg.prev.inst then
            local place = ns.Plain(GetSubZoneText and GetSubZoneText())
            if type(place) ~= "string" or place == "" then place = ns.MapName(mapID) end
            local here = { t = death.time, mapID = mapID, x = x, y = y, wx = wx, wy = wy, inst = inst,
                place = place, level = leg.prev.level }
            if fight then KeepFight(leg.combat, leg.retreat) end
            local rec = Travel.Add(leg.j, leg.first, here, { died = true, fought = leg.fought or fight ~= nil,
                combatStarted = fight and fight.started, combatEnded = fight and death.time, combatMapID = fight and mapID,
                encounter = death.encounterID,
                mode = leg.mode, foes = Summary(leg.prev.level) })
            returnTo = { j = leg.j, rec = rec, place = here }
            interrupted = nil
            return Break()
        end
    end
    Interrupt(false)
end

ns.On("SD_ROAD_SAMPLE", Observe)
ns.On("SD_ROAD_PAUSE", function(_, reason)
    if reason == "in combat" and fight then return end
    if reason == "off" or reason == "test data" then
        Reset()
    else
        Interrupt(reason == "combat unreadable" or reason == "in combat" or reason == "no zone position"
            or reason == "no world position (UnitPosition)")
    end
end)
ns.On("PLAYER_REGEN_DISABLED", FightStarted)
ns.On("PLAYER_REGEN_ENABLED", FightEnded)
ns.On("SD_YOU_DIED", Died)
ns.On("SD_DUEL_FINISHED", Reset)
ns.On("PLAYER_LOGOUT", function() Interrupt(false) end)
ns.On("PLAYER_ENTERING_WORLD", function()
    Interrupt(false)
    returnTo = nil
end)
