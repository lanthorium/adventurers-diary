local T = ...
local mock, F, Section, Check, Eq = T.mock, T.F, T.Section, T.Check, T.Eq
local MAP, OTHER_MAP, HEARTHSTONE = 1412, 1413, 8690
local home, current = "Oldstone Inn", { 71 }
local nodes = {
    { nodeID = 71, name = "Stonebrook Ford", position = CreateVector2D(.2, .3), isUndiscovered = true },
    { nodeID = 72, name = "Farwatch", position = CreateVector2D(.7, .8), isUndiscovered = true },
    { nodeID = 73, name = "Brookbend", position = CreateVector2D(.202, .301), isUndiscovered = true },
    { nodeID = 74, name = "Glenn Crossing", position = CreateVector2D(.4, .4), isUndiscovered = false },
}
_G.Enum = { FlightPathState = { Current = 0 } }
_G.C_TaxiMap = {
    GetTaxiNodesForMap = function(map) return map == MAP and nodes or {} end,
    GetAllTaxiNodes = function(map)
        local result = {}
        if map == MAP then
            for _, id in ipairs(current) do result[#result + 1] = { nodeID = id, state = 0 } end
        end
        return result
    end,
}
_G.GetBindLocation = function() return home end

local ns = T.Boot()
local Journey, Text = ns.Journey, ns.UI.JourneyText
local start = ns.DayStart(mock.now) + 10 * 3600
mock.now = start
mock.SetUnit("player", F.Like(F.SELF, { level = 43 }))
local function Place(map, name, x, y)
    mock.mapID, mock.zone, mock.subZone = map, mock.mapNames[map], name
    mock.position = { x = x, y = y }
end
local function Time(n) mock.now = mock.now + (n or 1) end
local function Enter(login, reload)
    mock.fire("PLAYER_ENTERING_WORLD", login, reload)
    mock.RunTimers()
end
local function Rows() return Journey.List(Journey.Mine(), "travelMilestones") end
local function Count(kind)
    local count = 0
    for _, row in ipairs(Rows()) do if row.kind == kind then count = count + 1 end end
    return count
end

Section("a flight path requires a settled before-state and the local flight master")
Place(MAP, "Stonebrook Ford", .2, .3)
Enter(true, false)
mock.fire("TAXIMAP_OPENED", 0)
Eq(Count("flight"), 0, "opening a flight map without learning a node is quiet")
nodes[2].isUndiscovered = false
mock.fire("TAXI_NODE_STATUS_CHANGED")
Eq(Count("flight"), 0, "a distant status change is not the local flight path")
nodes[1].isUndiscovered = false
mock.fire("TAXI_NODE_STATUS_CHANGED")
Eq(Count("flight"), 1, "the previously unknown nearby current path is recorded")
Eq(Rows()[1].nodeID, 71, "the route keeps the stable node id")
Check(Rows()[1].diaryRecordID, "the path has a durable diary identity")
mock.fire("TAXIMAP_CLOSED")
mock.fire("TAXIMAP_OPENED", 0)
mock.fire("TAXI_NODE_STATUS_CHANGED")
Eq(Count("flight"), 1, "repeated events do not duplicate the unlock")

Section("reload, ambiguity and restricted state do not invent a discovery")
mock.fire("PLAYER_LEAVING_WORLD")
Enter(false, true)
current = { 73, 71 }
nodes[3].isUndiscovered = false
mock.fire("TAXI_NODE_STATUS_CHANGED")
mock.fire("TAXIMAP_OPENED", 0)
Eq(Count("flight"), 1, "two current nodes cannot confirm a discovery")
current = { 74 }
Place(MAP, "Glenn Crossing", .4, .4)
mock.fire("TAXIMAP_CLOSED")
mock.fire("PLAYER_LEAVING_WORLD")
nodes[4].isUndiscovered = mock.secret(true)
Enter(false, true)
nodes[4].isUndiscovered = false
mock.fire("TAXIMAP_OPENED", 0)
Eq(Count("flight"), 1, "a restricted prior status is not a known undiscovered node")

Section("a real change on Hearthstone bind supplies the new home")
Time()
Place(MAP, "Pinehall Inn", .26, .33)
mock.fire("HEARTHSTONE_BOUND")
Eq(Count("bind"), 0, "an unchanged Hearthstone label is quiet")
home = "Pinehall Inn"
mock.RunTimers()
mock.fire("HEARTHSTONE_BOUND")
Eq(Count("bind"), 1, "a settled change is recorded only once")
local bind = Rows()[2]
Eq(bind and bind.name, "Pinehall Inn", "the bind uses the client's home name")
Check(bind and bind.diaryRecordID, "the bind has a durable diary identity")

Section("failed, redirected, already-home or interrupted trips supply no return")
Time(20)
Place(OTHER_MAP, "Redbank", .6, .7)
mock.fire("UNIT_SPELLCAST_FAILED", "player", "failed", HEARTHSTONE)
Place(MAP, "Pinehall Inn", .26, .33)
mock.fire("ZONE_CHANGED_NEW_AREA")
mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "already-home", HEARTHSTONE)
mock.RunTimers()
Eq(Count("return"), 0, "failed casts and casts at the recorded home do not establish travel")
Place(OTHER_MAP, "Redbank", .6, .7)
mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "wrong-place", HEARTHSTONE)
Place(MAP, "Moorwatch", .8, .7)
mock.fire("ZONE_CHANGED_NEW_AREA")
mock.RunTimers()
Eq(Count("return"), 0, "a successful cast without a matching arrival is not a return")
mock.fire("PLAYER_LEAVING_WORLD")
Place(MAP, "Pinehall Inn", .26, .33)
Enter(false, true)
Eq(Count("return"), 0, "a reload cannot close the earlier Hearthstone cast")

Section("the first confirmed return survives world travel and uses the saved bind")
Time(20)
Place(OTHER_MAP, "Redbank", .6, .7)
mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "hearth-success", HEARTHSTONE)
mock.fire("PLAYER_LEAVING_WORLD")
Place(MAP, "Pinehall Inn", .261, .329)
Enter(false, false)
Eq(Count("return"), 1, "the exact Hearthstone spell and arrival confirm a return")
Eq(Rows()[3].bindID, bind.diaryRecordID, "the return keeps its binding occurrence")
Check(Rows()[3].diaryRecordID, "the return has a durable diary identity")
Place(OTHER_MAP, "Redbank", .6, .7)
mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "repeat-hearth", HEARTHSTONE)
Place(MAP, "Pinehall Inn", .26, .33)
mock.fire("ZONE_CHANGED_NEW_AREA")
mock.RunTimers()
Eq(Count("return"), 1, "routine returns to the same binding do not fill the diary")

local j = Journey.Mine()
local outing = ns.JourneyRecap.Gather(j, start, mock.now + 1, ns.JourneyRecap.Context(ns.ownGUID), nil, true)
local story = Text.OutingStory(outing, mock.now, {}, Text.PlanOuting(outing, j))
local words = table.concat(story.lines, " ")
Check(words:find("Stonebrook Ford was now on my flight map.", 1, true),
    "the flight discovery names the new stop without claiming a trip: " .. words)
Check(words:find("I bound my Hearthstone to Pinehall Inn.", 1, true), "the travel diary names the new binding")
Check(words:find("I used my Hearthstone to return to Pinehall Inn.", 1, true), "the travel diary names the confirmed return")
