local T = ...
local mock, F = T.mock, T.F
local Eq, Check = T.Eq, T.Check
local ns = T.Boot()
local Journey, Recap = ns.Journey, ns.JourneyRecap
local origin, destination, coast = 1437, 1445, 1444
mock.mapNames[origin], mock.mapNames[destination], mock.mapNames[coast] = "Wetlands", "Dustwallow Marsh", "Feralas"
mock.SetUnit("player", F.Like(F.SELF, { level = 26 }))

local ownSpeed, swimming = 0, false
_G.GetUnitSpeed = function() return ownSpeed end
_G.IsSwimming = function() return swimming end
_G.IsPlayerMoving = function() return false end

local function At(mapID, x, y, wx, inst, after)
    mock.now = mock.now + (after or 5)
    mock.mapID = mapID or 9999
    mock.position = mapID and { x = x, y = y } or nil
    mock.world = mapID and { x = wx, y = 0, inst = inst } or nil
    ns._test.JourneyTick()
end

local function Restart()
    ns.db.journey[ns.ownGUID] = nil
    ns.BoatCapture.Reset()
end

local function Boats()
    local result = {}
    for _, seg in ipairs(Journey.All(Journey.Mine())) do
        if seg.kind == "boat" then result[#result + 1] = seg end
    end
    return result
end

T.Section("a crossing survives a loading gap and shows the landing pier")
At(origin, .047, .638, 0, 1)
local departed = mock.now
At(origin, .035, .638, 60, 1)
At(origin, .022, .638, 125, 1)
At()
At(destination, .80, .567, 2400, 2, 45)
At(destination, .78, .567, 2300, 2)
At(destination, .76, .567, 2200, 2)
At(destination, .74, .567, 2100, 2)
At(destination, .719, .567, 1995, 2)
At(destination, .717, .567, 1985, 2)
local landed = mock.now
Eq(#Boats(), 0, "a first quiet reading has not confirmed the arrival")
At(destination, .717, .567, 1985, 2)
At(destination, .717, .567, 1985, 2)
local j = Journey.Mine()
local boats = Boats()
Eq(#boats, 1, "the crossing is saved once")
local boat = boats[1]
Eq(boat.from, departed, "the trip starts on the last dock reading")
Eq(boat.to, landed, "the trip ends at the first quiet arrival reading")
Eq(boat.x2, .717, "the landing coordinates describe the dock")
Eq(boat.mapID2, destination, "the recorded destination")
Eq((Journey.PointIn(boat, departed + 20)), nil, "a mid-crossing moment isn't pinned to a dock")
local packed = ns.JourneySegments.Pack(boat)
local unpacked = ns.JourneySegments.Unpack(packed)
Eq(unpacked.pts1, boat.pts1, "the departure path survives storage")
Eq(unpacked.pts2, boat.pts2, "the arrival path survives storage")
local outbound = Journey.Points({ pts = unpacked.pts1 })
local inbound = Journey.Points({ pts = unpacked.pts2 })
Eq(outbound[#outbound - 1], .022, "the recorded path ends on its side of the loading gap")
Eq(inbound[1], .80, "the arrival path starts with evidence on the other side")
Eq(inbound[#inbound - 1], .717, "the arrival path runs to the pier")
Eq(#Recap.Sheet(j, origin, {}).boats, 1, "the departure sheet sees the trip")
Eq(#Recap.Sheet(j, destination, {}).boats, 1, "the arrival sheet sees the trip")
for _, road in ipairs(Recap.Sheet(j, destination, {}).roads) do
    Check(road.from >= landed, "the offshore route is not duplicated as walking")
end
local e = Recap.Gather(j, landed, mock.now + 1, {}, false, true)
Eq(#e.boats, 1, "the story belongs to the stretch that holds the arrival")
Eq(#Recap.Gather(j, departed, landed, {}, false, true).boats, 0, "the departing stretch doesn't tell the future arrival")
local arrival
for _, moment in ipairs(Recap.Moments(j, e, {}, true)) do
    if moment.kind == "arrive" then arrival = moment end
end
Check(arrival and arrival.seg == boat and arrival.mapID == destination and arrival.x == .717,
    "the first-visit picture is anchored at disembarkation")

T.Section("the ferry across one map keeps a contiguous route")
Restart()
At(coast, .310, .395, 0, 1)
for i = 1, 6 do At(coast, .310 + .020 * i, .395 + .005 * i, 100 * i, 1) end
At(coast, .431, .428, 605, 1)
At(coast, .431, .428, 605, 1)
boats = Boats()
Eq(#boats, 1, "a same-zone ferry still counts")
Eq(boats[1].mapID1, coast, "the ferry leaves inside the zone")
Eq(boats[1].mapID2, coast, "the ferry arrives inside the zone")
Eq(boats[1].pts2, nil, "the ferry has a single contiguous path")
Eq(#Journey.Points({ pts = boats[1].pts1 }), 16, "the ferry keeps the measured bends")

T.Section("a teleport, normal movement, or swimming doesn't make a boat trip")
Restart()
At(origin, .047, .638, 0, 1)
At(destination, .717, .567, 1985, 2, 45)
At(destination, .717, .567, 1985, 2)
Eq(#Boats(), 0, "a direct jump between known piers is not a crossing")

Restart()
ownSpeed = 20
At(coast, .310, .395, 0, 1)
for i = 1, 6 do At(coast, .310 + .020 * i, .395 + .005 * i, 100 * i, 1) end
At(coast, .431, .428, 605, 1)
At(coast, .431, .428, 605, 1)
Eq(#Boats(), 0, "fast self-propelled travel is not a crossing")

Restart()
ownSpeed, swimming = 0, true
At(coast, .310, .395, 0, 1)
for i = 1, 6 do At(coast, .310 + .020 * i, .395 + .005 * i, 100 * i, 1) end
At(coast, .431, .428, 605, 1)
At(coast, .431, .428, 605, 1)
Eq(#Boats(), 0, "swimming is not a crossing")

T.Section("a rejected trip keeps the original route readings")
Restart()
swimming = false
At(coast, .310, .395, 0, 1)
At(coast, .319, .395, 45, 1)
At(coast, .328, .395, 90, 1)
for _ = 1, 8 do At(coast, .328, .395, 90, 1) end
Eq(#Boats(), 0, "movement that never reached a linked pier isn't a boat")
local sheet = Recap.Sheet(Journey.Mine(), coast, {})
local road = sheet.roads[1]
Check(road and Journey.Points(road)[1] == .319,
    "the unconfirmed movement was replayed to ground capture")
