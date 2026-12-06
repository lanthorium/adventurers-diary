local T = ...
local ns = T.Boot()
local mock, Eq, Check, Section = T.mock, T.Eq, T.Check, T.Section
local Journey, Travel = ns.Journey, ns.TravelStories
local map = 1412
local j = Journey.Begin(ns.ownGUID, mock.now, 17, map)
local camp, ford = "Greywind Camp", "Stonebrook Ford"
mock.mapID, mock.zone = map, "Mulgore"

local mounted = false
_G.IsMounted = function() return mounted end
local tick = ns._test.JourneyTick
local function At(seconds, x, y, place)
    mock.now = mock.now + seconds
    mock.world, mock.position, mock.subZone = { x = x, y = y }, { x = x / 5000, y = y / 3333 }, place
    tick()
end

local function Last()
    local rows = Travel.List(j)
    return rows[#rows]
end

Section("same-named road endpoints describe the recorded destination")
local boundary = { t = mock.now, mapID = 1424, subZone = "Greywall",
    origin = { mapID = 1417, name = "Greywall" }, arrival = { mapID = 1424, name = "Greywall" } }
mock.mapNames[1417], mock.mapNames[1424] = "Arathi Highlands", "Hillsbrad Foothills"
local crossing = { kind = "day", at = mock.now, from = mock.now - 1, to = mock.now + 1, travels = { boundary },
    travelPriority = 56, people = {}, fights = {}, stops = {} }
local function BoundaryProse()
    return ns.UI.JourneyText.OutingStory(crossing, mock.now).lines[1]
end
local function BoundaryTitle()
    local plan = ns.UI.JourneyText.PlanOuting(crossing, j)
    return plan.episodes[crossing].title
end
Eq(BoundaryProse(), "I crossed into Hillsbrad Foothills at Greywall.",
    "a shared boundary name still describes a real zone crossing")
Eq(Travel.Summary(boundary), "You crossed into Hillsbrad Foothills at Greywall.",
    "the route tooltip uses the same geographic distinction")
Eq(BoundaryTitle(), "Into Hillsbrad Foothills at Greywall", "a chapter title names the recorded crossing")
boundary.origin.mapID = boundary.arrival.mapID
Eq(BoundaryProse(), "I moved around Greywall.", "a local movement doesn't invent a boundary crossing")
Eq(BoundaryTitle(), "Around Greywall", "a local road title stays within the recorded place")
crossing.travelEarlier = { t = boundary.t - 60 }
Eq(BoundaryTitle(), "Another way around Greywall", "a different local approach does not claim another destination")
boundary.origin.name, boundary.arrival.name, boundary.subZone = camp, ford, ford
boundary.leftCombat = true
Eq(BoundaryProse(), "I took a different way from Greywind Camp and reached Stonebrook Ford after the fight.",
    "the known alternative road and its verified post-fight arrival belong in one scene")

Section("arrivals and two observed approaches")
At(0, 1000, 1000, camp)
At(5, 1060, 1000, camp)
At(5, 1130, 1000, camp)
At(5, 1200, 1000, ford)
Eq(#Travel.List(j), 0, "a single boundary sample is not an arrival")
At(5, 1205, 1000, ford)
local first = Last()
Eq(first.origin.name, camp, "recorded the departure")
Eq(first.arrival.name, ford, "recorded the arrival")
Check(first.covered and not first.fought, "the recorded walk is continuous")
Check(first.trace ~= nil and #Travel.Points(first) >= 4, "the road shape was kept")
Eq(Travel.Weight(j, first), 1, "a first arrival is worth a line")
Check(not first.foes, "an ordinary walk never invents a creature")

ns.Fire("SD_ROAD_PAUSE", "AFK")
At(60, 1000, 1000, camp)
At(5, 1060, 1130, camp)
At(5, 1130, 1130, camp)
At(5, 1200, 1005, ford)
At(5, 1205, 1000, ford)
local second = Last()
Check(first ~= second and second.t > first.t, "a separate walk was kept")
Eq(Travel.Previous(j, second), first, "matching anchors and mode expose the earlier approach")
Check(Travel.Different(second, first), "the retrievable roads took distinct approaches")
Eq(Travel.Weight(j, second), 2, "another way to the same place is worth revisiting")
first.foes = { count = 1 }
local compared = ns.JourneyRecap.Gather(j, first.t, second.t + 1, {})
Eq(compared.travels[1], second, "a documented different approach outranks an ordinary arrival with a nearby foe")
local planned = ns.UI.JourneyText.PlanOuting(compared, j)
Check(planned.episodes[compared].text:find("I took a different way", 1, true), "the account says what made the approach distinct")
Eq(planned.episodes[compared].title, "Another way to Stonebrook Ford", "a verified changed approach gives the chapter its own title")
first.foes = nil

ns.Fire("SD_ROAD_PAUSE", "AFK")
At(60, 1000, 1000, camp)
At(5, 1060, 1130, camp)
At(5, 1130, 1130, camp)
At(5, 1200, 1005, ford)
At(5, 1205, 1000, ford)
local third = Last()
Eq(Travel.Previous(j, third), first, "an identical recent walk does not hide an earlier distinct approach")
first.covered = nil
Eq(Travel.Previous(j, third), nil, "an old drawing cannot prove that every sample was observed")
first.covered = true

Section("capture gaps, mode changes and large jumps")
local count = #Travel.List(j)
ns.Fire("SD_ROAD_PAUSE", "AFK")
At(60, 1000, 1000, camp)
At(5, 1060, 1000, camp)
local beforeGap = mock.now
At(10, 1250, 1000, ford)
Eq(#Travel.List(j), count, "one arrival sample is insufficient even after a gap")
At(5, 1270, 1000, ford)
local arrival = Last()
Eq(#Travel.List(j), count + 1, "a missed sample still leaves a separately verified arrival")
Check(arrival.arrival and not arrival.origin and not arrival.trace and not arrival.covered, "the arrival has no claimed road")
Eq(Travel.Summary(arrival), "You reached Stonebrook Ford.", "the arrival copy describes what was observed")
Eq(Travel.NoteAnchor(j, { mapID = map, x = 1155 / 5000, y = 1000 / 3333, from = beforeGap, to = mock.now + 1 }), nil,
    "the map cannot offer a note on a line across the missed sample")
At(60, 1000, 1000, camp)
At(5, 1060, 1000, camp)
mounted = true
At(5, 1140, 1000, camp)
At(5, 1220, 1000, ford)
At(5, 1260, 1000, ford)
At(5, 1265, 1000, ford)
At(5, 1266, 1000, ford)
local ride = Last()
Check(ride and ride.mode == "mounted", "a complete mounted leg may still have a story")
Eq(Travel.Previous(j, ride), nil, "a ride is no footpath comparison")
count = #Travel.List(j)
mounted = false
At(60, 1000, 1000, camp)
At(5, 1060, 1000, camp)
At(5, 1500, 1000, ford)
At(5, 1510, 1000, ford)
Eq(#Travel.List(j), count + 2, "each new arrival following a gap or jump can stand on its own")
Check(Last().arrival and not Last().origin and not Last().trace, "a leap across the map must not become a road")

Section("an unreadable combat flag interrupts coverage")
ns.Fire("SD_ROAD_PAUSE", "AFK")
At(60, 1000, 1000, camp)
At(5, 1060, 1000, camp)
local affecting = _G.UnitAffectingCombat
_G.UnitAffectingCombat = function() return mock.secret(false) end
At(5, 1130, 1000, camp)
_G.UnitAffectingCombat = affecting
At(5, 1200, 1000, ford)
At(5, 1205, 1000, ford)
Check(Last().arrival and not Last().origin and not Last().fought, "unreadable combat proves neither a quiet approach nor a fight")

Section("nearby creatures need distance and distinct identities")
local function NPC(num, name, level)
    return { guid = "Creature-0-1-0-0-481-" .. num, name = { name }, hostile = true, isPlayer = false, level = level }
end
mock.SetUnit("target", NPC(1, "Spinecrest Raider", 23))
mock.SetUnit("nameplate1", NPC(1, "Spinecrest Raider", 23))
mock.SetUnit("nameplate2", NPC(2, "Spinecrest Raider", 24))
mock.SetUnit("nameplate3", NPC(3, "Spinecrest Raider", 26))
mock.SetUnit("nameplate4", NPC(4, "Spinecrest Raider", 25))
_G.UnitReaction = function() return 3 end
local plainPosition = _G.UnitPosition
_G.UnitPosition = function(unit) if unit == "player" then return plainPosition() end end
_G.UnitDistanceSquared = function(unit)
    if unit == "nameplate3" then return mock.secret(2), true end
    if unit == "nameplate4" then return 22500, true end
    return 100, true
end
local seen = ns.ObservedHostiles(27)
Eq(#seen, 2, "a secret range, far unit or repeated target supplied another nearby creature")
Eq(seen[1].unit, "target", "the local snapshot exposes its transient unit token")
local checkedRange = _G.UnitDistanceSquared
_G.UnitDistanceSquared = function() return 0, false end
_G.UnitPosition = function(unit)
    if unit == "player" then return 300, 300, 0, 1 end
    if unit == "target" then return 302, 300, 0, 1 end
    if unit == "nameplate2" then return 300, 300, 60, 1 end
    if unit == "nameplate3" then return 300, 300, 0, 2 end
end
seen = ns.ObservedHostiles(27)
Eq(#seen, 1, "unchecked distance, another world or vertical separation cannot place a creature nearby")
Eq(seen[1].unit, "target", "matching readable world coordinates can establish distance")
_G.UnitDistanceSquared, _G.UnitPosition = checkedRange, plainPosition
_G.UnitPosition = function(unit) if unit == "player" then return plainPosition() end end
At(60, 1000, 1000, camp)
At(5, 1060, 1000, camp)
At(5, 1130, 1000, camp)
At(5, 1200, 1000, ford)
At(5, 1205, 1000, ford)
local danger = Last()
Eq(danger.foes.count, 2, "only the two verified nearby creatures belong to the walk")
Eq(danger.foes.level, 24, "unknown and out-of-range creatures have no level claim")
Eq(danger.foes.guid, nil, "transient unit identifiers must not become saved travel facts")
Check(Travel.Summary(danger):find("without entering combat", 1, true), "an uninterrupted observed crossing can say it was quiet")
local quietReading = ns.JourneyRecap.Gather(j, danger.from or danger.t, mock.now + 1, {})
quietReading.travels, quietReading.travelEarlier = { danger }, nil
local quietWords = table.concat(ns.UI.JourneyText.Lines(quietReading, mock.now, {}, true), " ")
Check(quietWords:find("I reached Stonebrook Ford without a fight, passing near two hostile creatures along the way.", 1, true),
    "the diary links the quiet arrival to the nearby creatures on the same road: " .. quietWords)
Eq(Travel.AlongTheWay(danger), "2 hostile creatures nearby along the way", "the road's details describe proximity")
Eq(Travel.AlongTheWay({ foes = { count = 6 } }, true), "I passed near six hostile creatures on the way.",
    "road prose spells out a nearby count within the diary's word range")

Section("a fight interrupted the walk")
At(60, 1000, 1000, camp)
At(5, 1070, 1000, camp)
At(5, 1140, 1000, camp)
_G.UnitDetailedThreatSituation = function() return true, 3 end
mock.inCombat = true
mock.fire("PLAYER_REGEN_DISABLED")
At(5, 1170, 1000, ford)
mock.now = mock.now + 10
mock.inCombat = false
mock.fire("PLAYER_REGEN_ENABLED")
At(5, 1257, 1000, ford)
At(5, 1258, 1000, ford)
local retreat = Last()
Check(retreat.fought and retreat.retreated and retreat.leftCombat, "fresh samples and the same surviving attacker confirm moving away")
Eq(retreat.trace, nil, "the fight's unobserved interval is not drawn")
Check(not Travel.Summary(retreat):find("without entering combat", 1, true), "never describe a fight as an uneventful arrival")
Eq(Travel.Weight(j, retreat), 4, "a verified retreat and arrival earn a story")

Section("already reaching the destination before combat cannot make it a post-fight arrival")
ns.Fire("SD_ROAD_PAUSE", "AFK")
At(60, 1000, 1000, camp)
At(5, 1070, 1000, camp)
At(5, 1140, 1000, camp)
At(5, 1260, 1000, ford)
local beforeFight = #Travel.List(j)
mock.inCombat = true
mock.fire("PLAYER_REGEN_DISABLED")
At(5, 1260, 1000, ford)
mock.inCombat = false
mock.fire("PLAYER_REGEN_ENABLED")
At(5, 1260, 1000, ford)
Eq(#Travel.List(j), beforeFight, "a pre-fight sample cannot confirm a post-fight arrival")
At(5, 1260, 1000, ford)
Check(Last().arrival and not Last().fought, "the verified arrival stands on its own")
Check(Travel.List(j)[#Travel.List(j) - 1].fightOnly, "the routine fight is kept as a separate observation")

Section("a verified retreat can be a story without an arrival")
ns.Fire("SD_ROAD_PAUSE", "AFK")
At(60, 1000, 1000, camp)
At(5, 1070, 1000, camp)
At(5, 1140, 1000, camp)
mock.inCombat = true
mock.fire("PLAYER_REGEN_DISABLED")
At(5, 1170, 1000, camp)
mock.now = mock.now + 10
mock.inCombat = false
mock.fire("PLAYER_REGEN_ENABLED")
At(5, 1260, 1000, camp)
local retreatAt = mock.now
At(5, 1290, 1000, camp)
local secondFightAt = mock.now
mock.inCombat = true
mock.fire("PLAYER_REGEN_DISABLED")
ns.Fire("SD_ROAD_PAUSE", "AFK")
mock.inCombat = false
mock.fire("PLAYER_REGEN_ENABLED")
local records = Travel.List(j)
local left, newer = records[#records - 1], records[#records]
Check(left.retreated and not left.arrival, "an observed retreat survives a lost destination")
Eq(left.t, retreatAt, "the retreat uses the sample that verified it")
Eq(Travel.Summary(left), "You moved away from the fight.", "the retreat claims only the observed outcome")
Check(newer.t == secondFightAt and Travel.IsCombatContext(newer), "a later interrupted fight stays separate context")
local retreatRecap = ns.JourneyRecap.Gather(j, left.t, left.t + 1, {})
Eq(retreatRecap.travels[1], left, "the retreat earns the travel highlight")

Section("an observed destination after a fight still earns its story")
At(60, 1000, 1000, camp)
At(5, 1070, 1000, camp)
At(5, 1140, 1000, camp)
_G.UnitDetailedThreatSituation = function() return true, 0 end
local arrivalStarted = mock.now
mock.inCombat = true
mock.fire("PLAYER_REGEN_DISABLED")
At(5, 1170, 1000, camp)
mock.now = mock.now + 10
mock.inCombat = false
mock.fire("PLAYER_REGEN_ENABLED")
local arrivalEnded = mock.now
At(5, 1260, 1000, ford)
At(5, 1260, 1000, ford)
local afterFight = Last()
Check(afterFight.arrival and afterFight.leftCombat and not afterFight.retreated,
    "two fresh observations confirmed the destination after combat without proving a retreat")
Eq(Travel.Summary(afterFight), "You left combat and later reached Stonebrook Ford.", "the map tooltip names the arrival")
Eq(Travel.Weight(j, afterFight), 4, "a verified post-fight arrival earns a story")
Check(afterFight.combatStarted == arrivalStarted and afterFight.combatEnded == arrivalEnded
    and afterFight.combatMapID == map, "travel lost the exact fight behind the later arrival")
local where = { mapID = map, x = 0.23, y = 0.30 }
local calls = ns.CloseCalls.List(j)
local arrivalCall = calls[#calls]
Check(arrivalCall.t == arrivalEnded and arrivalCall.seconds == arrivalEnded - arrivalStarted,
    "close call capture disagreed with the travel fight window")
Check(ns.Custom.Edit("close", arrivalCall, { description = "The road was clear after that." }, true),
    "the fight could not be marked with the player's own account")
local witness = ns.Witnesses
local helper, stranger = T.F.FRIEND.guid, "Player-1-4242"
ns.Characters.Observe(helper, { first = "Mara" })
ns.Characters.Observe(stranger, { first = "Unrelated" })
ns.Interactions.Add(helper, witness.AID, { time = arrivalEnded, where = where, context = {
    evidence = 1, method = "meter", action = "heal", started = arrivalStarted, ended = arrivalEnded,
} })
ns.Interactions.Add(stranger, witness.AID, { time = arrivalEnded, where = where, context = {
    evidence = 1, method = "meter", action = "absorb", started = arrivalStarted + 1, ended = arrivalEnded,
} })
ns.Interactions.Add(stranger, witness.SAVED, { time = arrivalEnded, where = where, context = {
    started = arrivalStarted, ended = arrivalEnded,
} })
local arrival = ns.JourneyRecap.Gather(j, arrivalStarted, mock.now + 1, {})
Check(arrival.travelCloseCall and not ns.CloseCalls.Lines(arrival), "the same marked fight was told twice")
local arrivalWords = table.concat(ns.UI.JourneyText.Lines(arrival, mock.now, {}, true), " ")
Check(arrivalWords:find("I reached Stonebrook Ford after the fight.", 1, true)
    and arrivalWords:find("The road was clear after that.", 1, true)
    and arrivalWords:find("Mara healed me.", 1, true) and not arrivalWords:find("saved you", 1, true)
    and not arrivalWords:find("Unrelated", 1, true), "the travel story lost the author's account or exact verified aid")
ns.Characters.Forget(helper)
arrival = ns.JourneyRecap.Gather(j, arrivalStarted, mock.now + 1, {})
Check(not arrival.travelAid, "the outcome retained aid after the helper was forgotten")


Section("a fight and an arrival survive an unread gap as separate observations")
ns.Fire("SD_ROAD_PAUSE", "AFK")
At(60, 1000, 1000, camp)
At(5, 1070, 1000, camp)
At(5, 1140, 1000, camp)
local onset = mock.now
mock.inCombat = true
mock.fire("PLAYER_REGEN_DISABLED")
At(5, 1170, 1000, camp)
mock.inCombat = false
mock.fire("PLAYER_REGEN_ENABLED")
At(15, 1260, 1000, ford)
local combat = Last()
Check(combat.fightOnly and combat.fought and not combat.arrival and not combat.retreated, "the observed fight is retained without an outcome or arrival claim")
Eq(combat.t, onset, "the fight belongs to its observed onset")
Eq(Travel.Summary(combat), "You entered combat near Greywind Camp.", "the onset supplies its own place")
At(5, 1265, 1000, ford)
Check(Last().arrival and not Last().origin and not Last().fought, "the arrival cannot borrow the earlier fight")
local outing = ns.JourneyRecap.Gather(j, onset - 1, mock.now + 1, {})
Eq(outing.travels[1], Last(), "the independently observed arrival outranks the combat start")
Eq(outing.travels[2], combat, "the outing keeps combat as context")
local routine = ns.JourneyRecap.Gather(j, onset, onset + 1, {})
local prose = ns.UI.JourneyText.Lines(routine, mock.now, {}, true)
Check(not table.concat(prose, " "):find("You entered combat", 1, true), "a routine fight never becomes travel prose on its own")
Check(not ns.JourneyRecap.VisitCards(j, function(rec) return rec == combat end), "a routine fight is not a story card")
local call = calls[#calls]
Check(call and combat.combatStarted == onset and combat.combatMapID == map, "the onset-only story lost its exact context")
local close = ns.JourneyRecap.Gather(j, onset, combat.combatEnded + 1, {})
local words = table.concat(ns.UI.JourneyText.Lines(close, mock.now, {}, true), " ")
Check(not words:find("close call", 1, true) and not words:find("You entered combat", 1, true),
    "meter-only context became an outcome story")
Check(ns.Custom.Edit("close", call, { name = "Spinecrest Raider" }, true), "the observed fight could not be marked")
close = ns.JourneyRecap.Gather(j, onset, combat.combatEnded + 1, {})
words = table.concat(ns.UI.JourneyText.Lines(close, mock.now, {}, true), " ")
Check(words:find("A close call with a Spinecrest Raider", 1, true) and not words:find("%d%%")
    and not words:find("You entered combat", 1, true), "the player's mark gets its own story without inferred health")

Section("a fight with an unreadable onset is retained without prose or a map pin")
ns.Fire("SD_ROAD_PAUSE", "AFK")
At(60, 1000, 1000, camp)
At(5, 1070, 1000, camp)
At(5, 1140, 1000, camp)
local unitPosition = _G.UnitPosition
_G.UnitPosition = function() return mock.secret(1000), mock.secret(1140), nil, 1 end
mock.inCombat = true
mock.fire("PLAYER_REGEN_DISABLED")
_G.UnitPosition = unitPosition
mock.inCombat = false
mock.fire("PLAYER_REGEN_ENABLED")
At(15, 1260, 1000, ford)
combat = Last()
Eq(Travel.Summary(combat), "You entered combat.", "an unreadable onset has no assumed location")
outing = ns.JourneyRecap.Gather(j, combat.t, mock.now + 1, {})
Eq(outing.travels[1], combat, "the unlocated fight is still kept for context")
Check(not table.concat(ns.UI.JourneyText.Lines(outing, mock.now, {}, true), " "):find("You entered combat", 1, true),
    "an unlocated combat start does not get a story")
for _, moment in ipairs(ns.JourneyRecap.Moments(j, outing, {})) do
    Check(moment.travel ~= combat, "the confirmed fight borrowed a map pin from the road")
end

Section("stationary fights still add up to one stop")
mock.afk = true
At(60, 950, 800, camp)
mock.afk = false
At(5, 950, 800, camp)
for _ = 1, 8 do
    At(5, 950, 800, camp)
    mock.inCombat = true
    mock.fire("PLAYER_REGEN_DISABLED")
    At(9, 950, 800, camp)
    mock.inCombat = false
    mock.fire("PLAYER_REGEN_ENABLED")
    At(5, 950, 800, camp)
end
local stop = j.open.c
Check(stop and stop.stop, "several short fights at the same place establish a single stop")
Eq(stop.act.combat, 72, "the short fights stay attributed to that stop")

Section("a death and a return to its observed place")
At(60, 1000, 1000, camp)
At(5, 1070, 1000, camp)
At(5, 1140, 1000, camp)
mock.fire("PLAYER_REGEN_DISABLED")
mock.subZone = "Hawthorn Ridge"
mock.dead = true
mock.fire("PLAYER_DEAD")
local loss = Last()
Check(loss.died and loss.mapID == map, "a death during observed travel is remembered at its verified map")
Eq(Travel.Summary(loss), "I died at Hawthorn Ridge.", "the map names where I died rather than where I set out")
At(5, 1140, 1000, camp)
mock.dead = false
At(5, 1140, 1000, camp)
At(5, 1141, 1000, camp)
Eq(loss.returned, nil, "coming to life in place is not evidence of returning")
At(5, 1020, 1000, camp)
At(5, 1130, 1000, camp)
At(5, 1140, 1000, camp)
Eq(loss.returned, mock.now, "returned here after being observed away while alive")

Section("a routine return after dying stays in Details and a route outcome gets the story")
local text = ns.UI.JourneyText
local fatalLine = "I died at Hawthorn Ridge. I went back to the area later."
local fatalOnly = ns.JourneyRecap.Gather(j, loss.t, loss.returned + 1, {})
local plan = text.PlanOuting(fatalOnly, j)
local reading = text.OutingStory(fatalOnly, mock.now, nil, plan)
Check(not table.concat(reading.lines, " "):find(fatalLine, 1, true), "the death and return do not lead a quiet outing")
Check(table.concat(reading.details, " "):find(fatalLine, 1, true), "the routine death and return stay readable")

local reached = Journey.Append(j, "travels", { t = loss.returned + 2, subZone = ford,
    retreated = true, leftCombat = true, arrival = { mapID = map, name = ford } }, { mapID = map })
local withArrival = ns.JourneyRecap.Gather(j, loss.t, reached.t + 1, {})
plan = text.PlanOuting(withArrival, j)
reading = text.OutingStory(withArrival, reached.t, nil, plan)
Check(table.concat(reading.lines, " "):find("I backed away from the fight and reached Stonebrook Ford.", 1, true),
    "the observed outcome has room to lead when a routine death also happened")
Check(table.concat(reading.details, " "):find(fatalLine, 1, true), "the other outcome does not erase the death detail")
local deathStory = "travel:" .. loss.diaryRecordID
plan = text.PlanOuting(withArrival, j, nil, { selected = { passage = deathStory } })
Eq(plan.episodes[withArrival].id, deathStory, "the earlier story ID still lets a player keep the death in the main story")

Section("a connected return in a known mode only supplies one passage")
ns.Fire("SD_ROAD_PAUSE", "AFK")
At(60, 1000, 1000, camp)
local start = mock.now
for i = 1, 16 do At(5, 1000 + i * 20, 1000, i < 15 and camp or ford) end
local outward = Last()
for _ = 1, 4 do At(5, 1320, 1000, ford) end
for i = 1, 16 do At(5, 1320 - i * 20, 1000, i < 15 and ford or camp) end
local home = Last()
Eq(home.continues, outward.diaryRecordID, "a brief observed stop at the turnaround keeps the two legs connected")
Eq(home.mode, "foot", "a verified mode stays in the travel evidence")
local route = ns.JourneyRecap.Gather(j, start, mock.now + 1, {})
route.kind = "day"
plan = text.PlanOuting(route, j)
reading = text.OutingStory(route, mock.now, nil, plan)
local namedReturn = "I went from Greywind Camp to Stonebrook Ford and back."
Check(table.concat(reading.lines, " "):find(namedReturn, 1, true), "one named return carries both connected legs")
Check(not table.concat(reading.details, " "):find(namedReturn, 1, true), "the return is not repeated in Details")

local oldRoute = { segments = {}, travels = {} }
for i, rec in ipairs({ outward, home }) do
    local old = {}
    for key, value in pairs(rec) do old[key] = value end
    old.landmark, old.continues = nil, nil
    oldRoute.travels[i] = old
end
route = ns.JourneyRecap.Gather(oldRoute, start, mock.now + 1, {})
route.kind = "day"
plan = text.PlanOuting(route, oldRoute)
reading = text.OutingStory(route, mock.now, nil, plan)
Check(not table.concat(reading.lines, " "):find("and back", 1, true),
    "legacy endpoints without captured continuity do not claim a return")

Section("a road note snaps to the recorded stretch")
local from = mock.now + 20
j.segments[#j.segments + 1] = { kind = "road", from = from, to = from + 120,
    mapID = map, pts = { 0.21, 0.20, 0.31, 0.20 } }
Journey.Touch()
local where = { mapID = map, x = 0.27, y = 0.21, from = from, to = from + 121 }
local note = ns.Custom.Insert("travelnote", { description = "Waited for the patrol to turn." }, where)
Check(note, "a player can leave a note near an observed road")
Eq(note.y, 0.20, "the note is placed on the observed road itself")
Eq(note.description, "Waited for the patrol to turn.", "the player's words remain their own")
local absent = { mapID = map, x = 0.5, y = 0.5, from = from, to = from + 121 }
Eq(ns.Custom.Insert("travelnote", { description = "Far away." }, absent), nil, "a note on a road cannot be made up")
