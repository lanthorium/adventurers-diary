local T = ...
local ns = T.Boot()
local J, R, Recap = ns.Journey, ns.UI.YourDiary.RouteMap, ns.JourneyRecap
local Eq, Check = T.Eq, T.Check
local owner, map = ns.ownGUID, 1412

local function Road(a, b)
    return { kind = "road", from = a, to = b, mapID = map,
        pts = J.PackPoints({ .1, .2, .4, .5 }), levelFrom = 10, levelTo = 10 }
end
local firstRoad, nextRoad = Road(100, 105), Road(120, 124)
local flight = { kind = "flight", from = 125, to = 139, mapID1 = map, x1 = .45, y1 = .5,
    mapID2 = 1413, x2 = .1, y2 = .3 }
local j = { segments = { firstRoad, nextRoad, flight } }
local note = { time = 106, about = { ["Player-1234-00000001"] = true }, text = "At the fork." }
local note2 = { time = 106, about = note.about, text = "A second thought." }
local scope = { from = 100, to = 140, outingRef = "o:5", notes = { note, note2 } }
local ctx = { me = owner, sessions = {} }
local function Review()
    local moments = Recap.Moments(j, scope, ctx, "review")
    local visits = R.Build(j, scope, moments, owner)
    return R.ReviewSteps(visits, 1), visits
end
local steps, visits = Review()
Eq(#steps, 6, "two road stretches, two separate notes and two flight ends")
Eq(steps[1].road, firstRoad, "the first step owns one drawn road")
Eq(steps[2].t, 106, "a gap retains an unmapped note in time order")
Eq(steps[2].x, nil, "a nearby road cannot locate an undated position")
Eq(steps[2].visitIndex, nil, "the unknown position selects no map visit")
Eq(steps[2].source, note, "first old note addresses its own evidence")
Eq(steps[3].source, note2, "second old note addresses its own evidence")
Check(steps[2].key ~= steps[3].key, "same-second legacy events remain independently selectable")
local refreshed = Review()
Eq(refreshed[3].key, steps[3].key, "a recap rebuild keeps the selected old note")
Eq(steps[4].road, nextRoad, "the next road is independently drawn")
Check(steps[4].gap, "the later unobserved interval is explicit")
Eq(steps[5].kind, "flight-depart", "taxi departure has its own time and map")
Eq(steps[6].kind, "flight-arrive", "taxi arrival has its own time and map")
Eq(steps[6].visitIndex, 2, "arrival changes to the observed second chart")
Eq(steps[6].source, flight, "either end retains the same observed trip")
Eq(#R.FlightLinks(visits, 1, 2, function(_, x, y) return x, y end), 1, "the identified flight remains a separate edge")

local only = { from = 106, to = 107, notes = { note } }
local unknown = R.Build(nil, only, Recap.Moments(nil, only, ctx, "review"), owner)
Eq(#unknown, 0, "an unplaced event creates no geographic visit")
local one = R.ReviewSteps(unknown, 1)
Eq(#one, 1, "an outing with one unplaced observation is still reviewable")
Eq(one[1].owner, owner, "the step carries the selected diary owner")

local incomplete = { kind = "flight", from = 130, to = 149, mapID1 = map, x1 = .45, y1 = .5 }
local sparse = { segments = { incomplete } }
local sparseVisits = R.Build(sparse, { from = 129, to = 151 }, {}, owner)
local sparseSteps = R.ReviewSteps(sparseVisits, 1)
Eq(#sparseSteps, 2, "a known arrival time survives a missing landing position")
Eq(sparseSteps[2].visitIndex, nil, "the missing landing has no map claim")
Eq(#R.FlightLinks(sparseVisits, 1, 1, function(_, x, y) return x, y end), 0, "a one-ended taxi draws no guessed link")

local p1 = { from = 100, to = 107 }
local p2 = { from = 120, to = 125 }
local continuing = { from = 100, to = 125, chapterRanges = { p1, p2 },
    notes = { note, note2, { time = 109, about = note.about, text = "From a different outing." } } }
local scoped = R.ReviewSteps(R.ScopeVisits(j, continuing, ctx), 1)
Eq(#scoped, 4, "a chapter skips observations in the gap between its date ranges")
local many = { from = 100, to = 101, notes = {} }
for i = 1, 300 do many.notes[i] = { time = 100, about = note.about, text = "Note " .. i } end
local busy = R.ReviewSteps(R.ScopeVisits(nil, many, ctx), 1)
Eq(#busy, 300, "a busy outing retains each distinct observation")
Eq(busy[300].source, many.notes[300], "the final same-second note remains available")

local onward = Road(120, 124)
onward.pts = J.PackPoints({ .4, .5, .7, .8 })
local wait = { kind = "stop", from = 105, to = 120, mapID = map, x = .4, y = .5 }
local covered = R.ReviewSteps(R.Build({ segments = { firstRoad, wait, onward } },
    { from = 100, to = 130 }, {}, owner), 1)
Check(not covered[3].gap, "an observed stay connects the roads at the same place without a missing interval")
Check(not steps[6].gap, "a known taxi crossing is labelled as travel")
local landed = Road(139, 143)
landed.mapID, landed.pts = 1413, J.PackPoints({ .1, .3, .2, .4 })
local trip = R.ReviewSteps(R.Build({ segments = { flight, landed } }, { from = 124, to = 145 }, {}, owner), 1)
Eq(trip[2].kind, "flight-arrive", "a landing precedes the road it starts in that same second")
Check(not trip[3].gap, "the connected road after a landing adds no extra gap")
local inside = R.ReviewSteps(R.Build({ segments = { wait } }, { from = 108, to = 112 }, {}, owner), 1)
Eq(inside[1].t, 108, "a stop covering the whole scope retains the overlap")
Eq(inside[1].to, 112, "the ongoing stop is shown as an interval")
local door = { kind = "dungeon", from = 201, to = 248, mapID = 1413 }
local indoors = R.ReviewSteps(R.Build({ segments = { door } }, { from = 200, to = 250 }, {}, owner), 1)
Eq(#indoors, 1, "an older dungeon visit without a doorway keeps its place in chronology")
Eq(indoors[1].x, nil, "the dungeon visit has no invented doorway")
local landingOnly = { kind = "flight", to = 139, mapID2 = 1413, x2 = .1, y2 = .3 }
local arrivals = R.ReviewSteps(R.Build({ segments = { landingOnly, landed } }, { from = 124, to = 145 }, {}, owner), 1)
Eq(#arrivals, 1, "the route reader filters a malformed flight with no departure time")
Eq(arrivals[1].road, landed, "the independently recorded road still starts at the landing time")
