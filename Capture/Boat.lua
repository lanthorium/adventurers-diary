-- Passenger ships are world objects. The client exposes your movement
-- and taxi state, but no boat boarding event. Confirm a ride only after
-- the player is carried away from one pier and slows at a linked pier.
local _, ns = ...
local Journey = ns.Journey
local Boat = {}
ns.BoatCapture = Boat

-- Ship berths in Forever, as map coordinates (Travelcraft's pier
-- reference from Leatrix Maps 1.60.25). Each list follows the stops of
-- one service. A two-stop service runs in both directions.
local ROUTES = {
    { { 1437, .047, .638 }, { 1445, .717, .567 } }, -- Menethil / Theramore
    { { 1413, .638, .388 }, { 1434, .257, .731 } }, -- Ratchet / Booty Bay
    { { 1439, .333, .398 }, { 1438, .548, .972 } }, -- Auberdine / Rut'theran
    { { 1444, .310, .395 }, { 1444, .431, .428 } }, -- Feathermoon / Forgotten Coast
    { { 1437, .045, .567 }, { 1424, .507, .704 }, { 1439, .323, .441 } }, -- Menethil loop
    { { 1453, .218, .569 }, { 1439, .305, .409 } }, -- Stormwind / Auberdine
    { { 1446, .686, .230 }, { 2548, .806, .546 } }, -- Steamwheedle / Powderfuse
}
local byMap, sizes = {}, {}
for _, route in ipairs(ROUTES) do
    for i, dock in ipairs(route) do
        dock.next = route[i % #route + 1]
        local mapID = dock[1]
        byMap[mapID] = byMap[mapID] or {}
        byMap[mapID][#byMap[mapID] + 1] = dock
    end
end

local PIER_RADIUS = 150
local MIN_RIDE, MAX_RIDE = 25, 8 * 60
local MAX_SPEED = 65
local state = {}

local function Held()
    if state.ride then return state.ride.samples end
    if state.pending then return { state.pending.sample } end
end

function Boat.Reset(j)
    local held = j and state.j == j and Held() or nil
    state = {}
    return held
end

local function Pier(sample)
    local docks = sample and byMap[sample.mapID]
    if not docks then return nil end
    local size = sizes[sample.mapID]
    if not size then
        local w, h = Journey.MapYards(sample.mapID)
        if w and h then
            size = { w, h }
            sizes[sample.mapID] = size
        end
    end
    local w, h = size and size[1] or 5000, size and size[2] or 3500
    local best, nearest = nil, PIER_RADIUS * PIER_RADIUS
    for _, dock in ipairs(docks) do
        local dx, dy = (sample.x - dock[2]) * w, (sample.y - dock[3]) * h
        local square = dx * dx + dy * dy
        if square < nearest then best, nearest = dock, square end
    end
    return best
end

local function Flag(fn, ...)
    if not fn then return nil end
    local ok, value = pcall(fn, ...)
    if ok then return ns.Plain(value) end
end

local function Speed(a, b)
    if not a or a.inst ~= b.inst then return nil end
    local dt = b.t - a.t
    if dt <= 0 or dt > Journey.T.roadSampleGap + 1 then return nil end
    local dx, dy = b.wx - a.wx, b.wy - a.wy
    return math.sqrt(dx * dx + dy * dy) / dt
end

local function Carried(speed)
    if not speed or speed < 4 or speed > MAX_SPEED then return false end
    if GetUnitSpeed then
        local ok, own = pcall(GetUnitSpeed, "player")
        own = ok and ns.Plain(own)
        if type(own) == "number" then return speed >= own + 3 end
    end
    return speed >= 9 and Flag(IsPlayerMoving) == false
end

local function Extend(ride, sample, previous, speed)
    if not previous or previous.mapID ~= sample.mapID or not speed or speed > MAX_SPEED then
        ride.path = { mapID = sample.mapID, points = {} }
    end
    local path = ride.path.points
    if path[#path - 1] ~= sample.x or path[#path] ~= sample.y then
        path[#path + 1], path[#path + 2] = sample.x, sample.y
    end
end

local function Continue(j, ride, sample, previous, speed, carried)
    if sample.t - ride.start.t > MAX_RIDE then state.ride = nil; return false, ride.samples end
    if carried then
        ride.lastMotion, ride.landing = sample.t, nil
        ns.Fire("SD_TRANSPORT_SAMPLE", j, "boat", ride.trip, sample)
    elseif Pier(sample) == ride.pier.next and sample.t - ride.start.t >= MIN_RIDE then
        if ride.landing and speed and previous.mapID == sample.mapID then
            local path2 = ride.path ~= ride.outbound and ride.path.points or {}
            Journey.RecordBoat(j, ride.start, ride.landing, ride.outbound.points, path2)
            state.ride = nil
            ns.Fire("SD_TRANSPORT_FINISHED", j, "boat", ride.trip, ride.landing)
            return false, { ride.landing }
        end
        ride.landing = sample
    else
        ride.landing = nil
        -- The first position after a loading gap cannot tell us whether
        -- the ship is still moving. Let the next reading establish speed.
        if speed and sample.t - ride.lastMotion > 35 then state.ride = nil; return false, ride.samples end
    end
    ride.samples[#ride.samples + 1] = sample
    Extend(ride, sample, previous, speed)
    return true
end

-- True means a reading belongs to a pending or confirmed crossing. A
-- returned list is replayed to ground capture before the current reading.
function Boat.Observe(j, sample, now)
    if state.j ~= j then Boat.Reset(); state.j = j end
    local previous, pending, ride = state.previous, state.pending, state.ride
    state.previous, state.pending = sample, nil
    if not sample then
        if ride then
            ride.landing = nil
            if now - ride.start.t <= MAX_RIDE then return true end
            state.ride = nil
        end
        return false, ride and ride.samples or (pending and { pending.sample })
    end
    local pier = not (pending or ride) and Pier(previous) or nil
    if not (pier or pending or ride) then return false end
    if Flag(IsSwimming) or Flag(IsFalling) or Flag(IsFlying) then
        state.ride = nil
        return false, ride and ride.samples or (pending and { pending.sample })
    end
    local speed = Speed(previous, sample)
    local carried = Carried(speed)
    if ride then return Continue(j, ride, sample, previous, speed, carried) end
    if pending then
        if not carried then return false, { pending.sample } end
        Journey.Settle(j)
        ride = { trip = {}, start = pending.start, pier = pending.pier, lastMotion = sample.t, samples = { pending.sample } }
        Extend(ride, pending.start, nil)
        ride.outbound = ride.path
        Extend(ride, pending.sample, pending.start, pending.speed)
        state.ride = ride
        return Continue(j, ride, sample, previous, speed, true)
    end
    if carried then
        state.pending = { start = previous, pier = pier, sample = sample, speed = speed }
        return true
    end
    return false
end
