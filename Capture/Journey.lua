-- Your Diary's capture (JRN-1, JRN-2, JRN-6 to JRN-9, JRN-17): where the
-- client's signals are read and handed to Core/Journey.lua, which never
-- touches a unit token.
--
-- One timer of its own, every few seconds, from PLAYER_ENTERING_WORLD until
-- the setting goes off: not ns.Every's shared beat, because it stops and
-- starts with the setting, and not every frame. Each tick, in this order:
--
--   the gap     a tick long after the last ends what was open (loading
--               screens, freezes, a logout or a /reload that took long)
--   AFK         a pause
--   the sitting the user is at the game: Core/Sittings.lua's heartbeat
--   instances   a party or raid instance is a dungeon segment; any other
--               (battlegrounds, arenas) a pause
--   corpse run  outside the open dungeon as a ghost: still in it
--   dead        dead or a ghost anywhere else: a pause. A ghost's walk to
--               the corpse is not the character's road, so nothing is
--               penned until they live again, and nothing joins the two
--   taxi        a flight, before anything else that moves: IsMounted is
--               true on a flight path too, so it is never asked
--   combat      no position is read; the fight's time goes where it began
--   the sample  the zone map and the yards, both readable, or a pause
--
-- Quests turned in and level-ups already have handlers (Capture/
-- Together.lua); those call in here rather than adding a second one.
-- Quests taken and turned in are passed on to the features, after the
-- route has counted them (SD_QUEST_ACCEPTED, SD_QUEST_TURNED_IN).
--
-- A few seconds after entering the world (SETTLE), when the client has
-- loaded what the character holds, this file fires SD_WORLD_SETTLED
-- (Core/Events.lua), for a feature's capture (Features/<Name>/Capture.lua)
-- that holds what the character has against its last reading to take its
-- first one then.

local addonName, ns = ...

local Journey = ns.Journey
local T = Journey.T

local Capture = {}
ns.JourneyCapture = Capture

local ticker
local roadInterrupted
-- After the spirit is released the position lags a moment behind (JRN-4):
-- nothing is sampled until then, so the jump to the graveyard is no road.
local ignoreUntil
local GHOST_LAG = 3
-- A known site can count before it becomes a full stop on the route.
local PLACE_DWELL = 2 * T.tick
local placeStop
local recallPlace
-- Seconds after entering the world before what the character holds (its
-- bags, its skills) is read: SD_WORLD_SETTLED.
local SETTLE = 3

function Capture.On()
    return ns.Setting("keepRoute") == true
end

local function Level()
    local level = ns.Plain(UnitLevel("player"))
    return type(level) == "number" and level or nil
end

local function SubZone()
    local sub = ns.Plain(GetSubZoneText and GetSubZoneText())
    if type(sub) ~= "string" or sub == "" then return nil end
    return sub
end

-- A sample with every number readable, or nil (JRN-2: a secret or missing
-- position is a pause, never a guess).
local function Sample(now)
    local mapID, x, y, fx, fy = ns.ZoneWhere()
    if not mapID then return nil end
    local wx, wy, inst = ns.WorldWhere()
    if not wx then return nil end
    local city, cityName = ns.City()
    return { t = now, wx = wx, wy = wy, inst = inst, mapID = mapID, x = x, y = y, fx = fx, fy = fy, level = Level(),
        city = city ~= nil, cityName = cityName, resting = ns.Plain(IsResting and IsResting()) == true, subZone = SubZone() }
end

-- The logged-in character's route, begun now if it was not yet (D10: from
-- now on, nothing before).
local function Mine(now)
    local j = Journey.Mine()
    if j then return j end
    return Journey.Begin(ns.ownGUID, now or ns.Now(), Level(), (ns.ZoneWhere()))
end

local function Flag(fn, ...)
    if not fn then return false end
    return ns.Plain(fn(...)) == true
end

-- What the timer has been doing since login, for /sd journey stats: how
-- many ticks, the last sample, why the last tick took none, the last error.
local status = { ticks = 0, errors = 0 }
Capture.status = status

local function Skip(reason)
    placeStop = nil
    recallPlace = nil
    status.skip = reason
    ns.Fire("SD_ROAD_PAUSE", reason)
end

local function RememberPlace(j, sample)
    if ns.dbReadOnly then placeStop = nil; return end
    local stop = placeStop
    if stop and stop.journey == j and stop.anchor.mapID == sample.mapID
        and stop.anchor.subZone == sample.subZone and stop.anchor.inst == sample.inst
        and sample.t >= stop.last and sample.t - stop.last <= T.roadSampleGap then
        local dx, dy = sample.wx - stop.anchor.wx, sample.wy - stop.anchor.wy
        if dx * dx + dy * dy <= T.step * T.step then
            stop.last = sample.t
            if stop.id and not stop.checked and sample.t - stop.anchor.t >= PLACE_DWELL then
                stop.checked = true
                ns.MemorablePlaces.Record(j, sample, stop.id, stop.anchor.t)
            end
            return
        end
    end
    local id = ns.MemorablePlaces.ID(sample.mapID, sample.subZone)
    placeStop = { journey = j, anchor = sample, last = sample.t, id = id }
end

-- Keep only the current uninterrupted zone observation. This makes an
-- opening of the diary independent of the order in which login and zone
-- changes deliver their first map samples.
local function RememberRecallPlace(j, sample)
    local prior = recallPlace and recallPlace.last
    if not (prior and recallPlace.journey == j and prior.mapID == sample.mapID and prior.inst == sample.inst
        and sample.t >= prior.t and sample.t - prior.t <= T.roadSampleGap) then
        recallPlace = { journey = j, since = sample.t }
    end
    recallPlace.last = sample
end

function Capture.RecallPlace()
    local place = recallPlace
    local last = place and place.last
    if not last or Journey.Kept() ~= place.journey or ns.dbReadOnly or last.t - place.since < PLACE_DWELL then return end
    local age = ns.Now() - last.t
    if age < 0 or age > T.roadSampleGap then return end
    local mapID, x, y = ns.ZoneWhere()
    local wx, wy, instance = ns.WorldWhere()
    if mapID ~= last.mapID or not wx or instance ~= last.inst then return end
    local result = { owner = ns.ownGUID, mapID = mapID, at = last.t, x = x, y = y }
    local stop = placeStop
    if stop and stop.last == last.t and stop.anchor.t >= place.since and last.t - stop.anchor.t >= PLACE_DWELL then
        local subZone = SubZone()
        if subZone == last.subZone then
            local dx, dy = wx - stop.anchor.wx, wy - stop.anchor.wy
            if dx * dx + dy * dy <= T.step * T.step then
                result.visit = stop
                if stop.checked then result.placeID, result.subZone = stop.id, subZone end
            end
        end
    end
    return result
end

local function KeepSample(j, s, replayed)
    -- Keep combat time on the stretch where it started. Cut the drawn
    -- road when the next position comes in, after the fight was counted.
    if roadInterrupted or (not status.skip and status.sample and s.t - status.sample.t > T.roadSampleGap) then
        Journey.InterruptRoad(j, s)
    end
    roadInterrupted = nil
    Journey.Raw(s)
    Journey.Feed(j, s)
    status.skip, status.sample = nil, s
    ns.Fire("SD_ROAD_SAMPLE", j, s, replayed)
end

local function Replay(j, samples)
    for _, s in ipairs(samples or {}) do KeepSample(j, s, true) end
end

local function Tick()
    status.ticks = status.ticks + 1
    if not Capture.On() or not ns.ownGUID then return Skip("off") end
    local now = ns.Now()
    local j = Mine(now)
    -- /sd testdata's made-up route is looked at, never added to.
    if j.test then ns.BoatCapture.Reset(); return Skip("test data") end
    Journey.Tick(j, now)

    if Flag(UnitIsAFK, "player") then
        Replay(j, ns.BoatCapture.Reset(j))
        Journey.Settle(j)
        return Skip("AFK")
    end
    -- At the game: dead, in a battleground or in combat still counts
    -- (Core/Sittings.lua), so the sitting is noted before any of them.
    ns.Sittings.Note(j, now)

    local inside, kind = IsInInstance()
    if ns.Plain(inside) == true then
        Replay(j, ns.BoatCapture.Reset(j))
        kind = ns.Plain(kind)
        if kind == "party" or kind == "raid" then
            local name, _, _, _, _, _, _, id = GetInstanceInfo()
            Journey.InDungeon(j, { instanceID = ns.Plain(id), name = ns.Plain(name), instanceType = kind }, now)
            return Skip("in a dungeon")
        end
        Journey.Stop(j)
        return Skip("in an instance (" .. tostring(kind) .. ")")
    end
    local dead = Flag(UnitIsDeadOrGhost, "player")
    if dead then Replay(j, ns.BoatCapture.Reset(j)) end
    if Journey.Outside(j, dead) then return Skip("corpse run") end
    if dead then
        Journey.Settle(j)
        return Skip("dead or a ghost")
    end

    local onTaxi = UnitOnTaxi and ns.Plain(UnitOnTaxi("player"))
    if onTaxi == true then
        Replay(j, ns.BoatCapture.Reset(j))
        local trip = Journey.TakeOff(j, now)
        ns.Fire("SD_TRANSPORT_SAMPLE", j, "flight", trip)
        return Skip("on a taxi")
    end
    if onTaxi == nil and Journey.OnTaxi(j) then return Skip("taxi unreadable") end
    local locked = InCombatLockdown and ns.Plain(InCombatLockdown())
    local fighting = UnitAffectingCombat and ns.Plain(UnitAffectingCombat("player"))
    if locked == true or fighting == true then
        roadInterrupted = true
        return Skip("in combat")
    end
    if locked ~= false or fighting ~= false then
        roadInterrupted = true
        return Skip("combat unreadable")
    end
    if ignoreUntil and now < ignoreUntil then return Skip("spirit just released") end

    local s = Sample(now)
    if Journey.OnTaxi(j) then Journey.Land(j, s, now) end
    local onBoat, replay = ns.BoatCapture.Observe(j, s, now)
    if replay then Replay(j, replay) end
    if onBoat then return Skip("on a boat") end
    if not s then
        Journey.Settle(j)
        local zone = ns.ZoneWhere()
        return Skip(zone and "no world position (UnitPosition)" or "no zone position")
    end
    KeepSample(j, s)
    RememberPlace(j, s)
    RememberRecallPlace(j, s)
end
ns._test.JourneyTick = Tick

local function Start()
    if not Capture.On() or not ns.ownGUID then return end
    local j = Mine()
    if ticker or not (C_Timer and C_Timer.NewTicker) then return j end
    -- Protected: an error must not end the timer for the rest of the
    -- session (a ticker whose callback errors may never run again). It
    -- goes to the error frame, once, and is kept for /sd journey stats.
    ticker = C_Timer.NewTicker(T.tick, function()
        local ok, err = pcall(Tick)
        if ok then return end
        status.errors, status.lastError, status.errorAt = status.errors + 1, tostring(err), ns.Now()
        if status.errors == 1 and geterrorhandler then geterrorhandler()(err) end
    end)
    return j
end

local function Halt()
    placeStop = nil
    recallPlace = nil
    if ticker then
        ticker:Cancel()
        ticker = nil
    end
    local j = Journey.Mine()
    Replay(j, ns.BoatCapture.Reset(j))
    Journey.Stop(j)
    roadInterrupted = nil
end

-- The setting (JRN-17). Off writes what was open and stops the timer; the
-- route kept so far stays.
function Capture.SetEnabled(on)
    ns.SetSetting("keepRoute", on == true)
    if on then
        Start()
        ns.Fire("SD_ROUTE_RESUMED")
    else
        Halt()
        ns.Fire("SD_ROAD_PAUSE", "off")
    end
    Journey.Touch()
end

function Capture.Running()
    return ticker ~= nil
end

--------------------------------------------------------------------------
-- What happens on the way (JRN-6, JRN-7)
--------------------------------------------------------------------------

-- Capture/Together.lua's QUEST_TURNED_IN handler calls this: counted on
-- the road, then passed on to the features (SD_QUEST_TURNED_IN, Core/
-- Events.lua) with the quest's id and event rewards, whether or not the route is kept: a
-- feature asks that itself (ns.Journey.Kept).
function Capture.QuestTurnedIn(questID, xpReward, moneyReward, now)
    Journey.Act(Journey.Kept(), "questsOut", 1)
    questID = ns.Plain(questID)
    if type(questID) == "number" then ns.Fire("SD_QUEST_TURNED_IN", questID, xpReward, moneyReward, now) end
end

-- Capture/Together.lua's PLAYER_LEVEL_UP handler calls this. Where the
-- level was reached: on the zone map outdoors, nowhere in an instance (the
-- recap finds the dungeon by time).
function Capture.LevelUp(level)
    local j = Journey.Kept()
    level = ns.Plain(level)
    if not j or type(level) ~= "number" then return end
    local mapID, x, y = ns.ZoneWhere()
    local now = ns.Now()
    Journey.Level(j, level, now, { mapID = mapID, x = x, y = y, subZone = mapID and SubZone() or nil })
    return now
end

-- Counted on the road, then passed on to the features (SD_QUEST_ACCEPTED,
-- Core/Events.lua) with the quest's id, the last argument (older clients
-- give the log index first), whether or not the route is kept.
ns.On("QUEST_ACCEPTED", function(_, ...)
    Journey.Act(Journey.Kept(), "questsIn", 1)
    local n = select("#", ...)
    local questID = n > 0 and ns.Plain((select(n, ...))) or nil
    if type(questID) == "number" then ns.Fire("SD_QUEST_ACCEPTED", questID) end
end)

-- A battleground's deaths and fighting are not the road's
-- (ns.InBattleground): the route is stopped inside one, and they went to
-- the stop the queue was taken at (a match's deaths on the Orgrimmar plate,
-- 8 Nov).
ns.On("PLAYER_DEAD", function()
    if ns.InBattleground() or ns.Feigning("player") then return end
    Journey.Act(Journey.Kept(), "deaths", 1)
end)

-- The spirit released: what was open ends where the body lies, and the
-- lagging position is not read.
ns.On("PLAYER_ALIVE", function()
    local j = Journey.Kept()
    if not j or not Flag(UnitIsGhost, "player") then return end
    Journey.Settle(j)
    ignoreUntil = ns.Now() + GHOST_LAG
end)

ns.On("PLAYER_REGEN_DISABLED", function()
    local j = Journey.Kept()
    if j and not ns.InBattleground() then
        roadInterrupted = true
        Journey.FightStart(j, ns.Now())
    end
end)

-- A duel's fight is no fighting on the route (SD_DUEL_FINISHED,
-- Core/Events.lua's header): one that ends while a duel is on (a flight:
-- combat can end long before the "fled" line), or is still open when the
-- result comes (a knockout). A duel with mobs joining in goes with it, as
-- it does for the close-call judge.
ns.On("PLAYER_REGEN_ENABLED", function()
    local j = Journey.Kept()
    if not j then return end
    if ns.Duelling() then Journey.FightDrop(j) else Journey.FightEnd(j, ns.Now()) end
end)

ns.On("SD_DUEL_FINISHED", function()
    local j = Journey.Kept()
    if j then Journey.FightDrop(j) end
end)

ns.On("PLAYER_LOGIN", function()
    Journey.Prune()
    ns.JourneySegments.CompactHistory(ns.history.journey)
end)

-- The features' first reading of what the character holds
-- (SD_WORLD_SETTLED), SETTLE seconds after entering the world.
local worldGeneration = 0
ns.On("ZONE_CHANGED_NEW_AREA", function() recallPlace, placeStop = nil, nil end)
ns.On("PLAYER_LEAVING_WORLD", function()
    placeStop = nil
    recallPlace = nil
    worldGeneration = worldGeneration + 1
end)
ns.On("PLAYER_ENTERING_WORLD", function(_, isLogin, isReload)
    placeStop = nil
    recallPlace = nil
    local j = Start()
    if j and not j.test and isLogin == true and not isReload and Flag(IsResting) then
        local at, where = ns.Now(), ns.Where()
        ns.Sittings.Note(j, at)
        Journey.Append(j, "restedLogins", { t = at, zone = where.zone, subZone = SubZone() }, where)
    end
    worldGeneration = worldGeneration + 1
    local generation = worldGeneration
    ns.After(SETTLE, function()
        if generation == worldGeneration then ns.Fire("SD_WORLD_SETTLED") end
    end)
end)
