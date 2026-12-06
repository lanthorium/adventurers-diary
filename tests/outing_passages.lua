local T = ...
local mock, F = T.mock, T.F
local Section, Eq, Check = T.Section, T.Eq, T.Check
local ns = T.Boot()
local Days, J = ns.JourneyDays, ns.Journey
local Text = ns.UI.JourneyText
local me, ally = F.SELF.guid, F.FRIEND.guid
local home, other = 1412, 1413
local start = os.time({ year = 2026, month = 11, day = 10, hour = 9 })
mock.now = start + 18000

local function Stop(from, to, mapID, subZone)
    return { kind = "stop", from = start + from, to = start + to, mapID = mapID, subZone = subZone,
        seconds = to - from, x = 0.5, y = 0.5, r = 20, levelFrom = 10, levelTo = 10 }
end

local function Read(j, ctx)
    ctx = ctx or {}
    ctx.now, ctx.me = mock.now, me
    J.Touch()
    local index = Days.Build(j, ctx, { zones = {} })
    return Days.Prepare(index, index.entries[1], j, ctx).pieces, ctx, index
end

Section("openings and endings across quiet and busy outings")
do
    local function Replay(stops, quests, cut)
        local route = { segments = stops, questEpisodes = quests,
            sittings = ns.Sittings.Lines({ { from = stops[1].from, to = stops[#stops].to } }) }
        local pieces, ctx, index = Read(route)
        local piece = pieces[1]
        if cut then
            piece.chapterRanges = { { from = piece.from, to = cut }, { from = cut, to = piece.to } }
        end
        local phases = Days.Passages(piece, route, ctx, true)
        local plan = Text.PlanOuting(piece, route, phases, nil, mock.now, index)
        local lines, details = {}, {}
        for _, phase in ipairs(phases) do
            local story = Text.OutingStory(phase, mock.now, index, plan)
            for _, line in ipairs(story.lines) do lines[#lines + 1] = line end
            for _, line in ipairs(story.details) do details[#details + 1] = line end
        end
        return table.concat(lines, "\n"), table.concat(details, "\n")
    end

    Eq(Replay({ Stop(0, 120, home, "Red Rocks") }), "I stopped at Red Rocks.",
        "a short quiet visit needs one small observation")
    Eq(Replay({ Stop(140, 740, home, "Red Rocks") }), "I stayed a while at Red Rocks.",
        "a sustained quiet visit carries the entry")
    local split = start + 1180
    local stops = { Stop(760, 960, home, "Bloodhoof Village"), Stop(960, 1180, home, "Red Rocks"),
        Stop(1180, 1400, home, "Red Rocks") }
    local quests = {
        { t = start + 820, title = "Supplies for the Road", mapID = home, subZone = "Bloodhoof Village",
            questID = 90120, cycle = 1, state = "turnedIn", handInNpcName = "Watch Captain Eldra", handInNpcID = 99122 },
        { t = start + 1040, title = "A Lantern for the Ford", mapID = home, subZone = "Red Rocks",
            questID = 90121, cycle = 2, state = "turnedIn", handInNpcName = "Quartermaster Rell", handInNpcID = 99123 },
    }
    local main, details = Replay(stops, quests, split)
    local first = main:find("Supplies for the Road", 1, true)
    local last = main:find("A Lantern for the Ford", 1, true)
    Check(first and last and first < last and not main:find("I stopped", 1, true),
        "a busy visit ends on its last outcome, in order: " .. main)
    Check(details:find("a few minutes at Red Rocks", 1, true), "the remaining time can still be found in Details")
    stops[3].subZone = "Stonebull Lake"
    main = Replay(stops, quests, split)
    Check(main:find("\nI stopped at Stonebull Lake.", 1, true), "a later independent stop stays in order: " .. main)
    stops[3] = Stop(1181, 1400, home, "Red Rocks")
    main = Replay(stops, quests, stops[3].from)
    Check(main:find("\nI stopped at Red Rocks.", 1, true), "a gap does not prove a continuous stay: " .. main)
    local rest = Stop(1420, 2020, home, "Bloodhoof Village")
    rest.act = { resting = 600 }
    Eq(Replay({ rest }), "I rested at Bloodhoof Village.", "recorded rest carries its own quiet outing")
end

Section("a real turn wins over unrelated events on either side")
local road = {
    segments = { Stop(0, 470, home, "Red Rocks"), Stop(480, 900, other, "The Crossroads") },
    sittings = ns.Sittings.Lines({ { from = start, to = start + 900 } }),
    finales = { { t = start + 20, title = "Supplies for the Road", mapID = home } },
    deaths = { { t = start + 460, mapID = home } },
    upgrades = { { t = start + 720, name = "Copper Buckler", mapID = other } },
}
local passage = Read(road)[1].passage
Eq(passage.kind, "death_stop", "the middle of the outing supplies the story")
Eq(passage.deathMap, home, "the recorded death supplies its own location")
Eq(passage.stopName, "The Crossroads", "the later stop is named")
Eq(passage.mapID, home, "the passage leads to the map of the turning point")
road.deaths[1].custom = { hidden = true }
Eq(Read(road)[1].passage.kind, "quest", "a hidden death cannot lead a passage")

Section("two different outings stay separate")
road.sittings = ns.Sittings.Lines({ { from = start, to = start + 470 }, { from = start + 480, to = start + 900 } })
road.deaths[1].custom = nil
road.finales = nil
local pieces = Read(road)
Eq(pieces[1].passage.kind, "death", "a later outing cannot complete the sequence")
Eq(pieces[2].passage.kind, "gear", "the second outing has its own standout")

Section("a nearby observation on each side is required to name a companion across places")
local crossing = {
    segments = { Stop(0, 470, home, "Red Rocks"), Stop(480, 900, other, "The Crossroads") },
    sittings = ns.Sittings.Lines({ { from = start, to = start + 900 } }),
}
ns.Characters.Observe(ally, { first = "Bram", surname = "Redfen" })
local person = { since = start + 30, last = start + 800, seconds = 600 }
local ctx = { sessions = { { startedAt = start + 30, endedAt = start + 800, participants = { [ally] = person } } } }
Eq(Read(crossing, ctx)[1].passage.kind, "stop", "the group roster alone does not prove a crossing")
person.journeyBoundaries = { [start + 475] = { before = start + 460, after = start + 500 } }
Eq(Read(crossing, ctx)[1].passage.kind, "stop", "a participant known to be grouped across a boundary may still be far away")
person.near = { { person.since, person.last } }
Eq(Read(crossing, ctx)[1].passage.kind, "stop", "an interval with a potentially inferred start is insufficient")
person.near = { { start + 50, start + 200 }, { start + 570, start + 800 } }
Eq(Read(crossing, ctx)[1].passage.kind, "stop", "legacy session spans do not pin nearby company to either zone")
person.nearbyZones = { { mapID = other, first = start + 570, last = start + 800 } }
Eq(Read(crossing, ctx)[1].passage.kind, "stop", "a sighting in the destination does not place the companion at departure")
table.insert(person.nearbyZones, 1, { mapID = home, first = start + 50, last = start + 200 })
passage = Read(crossing, ctx)[1].passage
Eq(passage.kind, "crossing", "both recorded nearby observations support the shared passage")
Eq(passage.guid, ally, "the same companion was observed at both locations")
Eq(passage.mapID, other, "the destination map is chosen")
local crossingPieces, crossingContext = Read(crossing, ctx)
local crossingPhases = Days.Passages(crossingPieces[1], crossing, crossingContext)
Eq(#crossingPhases, 2, "the crossing has a departure phase and an arrival phase")
local crossingPlan = Text.PlanOuting(crossingPieces[1], crossing, crossingPhases)
local beforeCrossing = Text.OutingStory(crossingPhases[1], mock.now, {}, crossingPlan)
local afterCrossing = Text.OutingStory(crossingPhases[2], mock.now, {}, crossingPlan)
Check(not table.concat(beforeCrossing.lines, " "):find("Bram Redfen", 1, true),
    "the departure doesn't reintroduce the companion before telling the crossing")
Eq(afterCrossing.lines[1], "I was with Bram Redfen in Mulgore and later in The Barrens.",
    "the verified crossing survives the cut and is told on arrival")

Section("outdoor range checking preserves earlier and indoor observations")
do
    local route = { segments = { Stop(0, 470, home, "Red Rocks"),
        { kind = "dungeon", from = start + 480, to = start + 900, mapID = 279, instanceID = 389,
            name = "Ragefire Chasm", seconds = 420, levelFrom = 10, levelTo = 10 } } }
    local member = { since = start + 30, last = start + 800, near = { { start + 60, start + 800 } },
        nearbySince = start + 200, nearbyZones = {} }
    local context = { sessions = { { me = me, source = "group", startedAt = start + 30, endedAt = start + 800,
        participants = { [ally] = member } } }, me = me, now = mock.now }
    local function Company(first, last)
        return ns.JourneyRecap.GatherDay(route, start + first, start + last, context).company
    end
    Eq(#Company(0, 200), 1, "earlier observations survive the start of range checking")
    Eq(#Company(200, 470), 0, "an unconfirmed outdoor span contributes no physical company")
    Eq(#Company(480, 900), 1, "going indoors retains the instance observation in the same session")
end
ns.Characters.Forget(ally)
Eq(Read(crossing, ctx)[1].passage.kind, "stop", "an old observation cannot name a forgotten person")

Section("a marked or written memory needs no map")
road.deaths[1].custom = { hidden = true }
road.custom = { { kind = "find", what = "bag", t = start + 800, name = "Linen Bag" } }
passage = Read(road)[2].passage
Eq(passage.kind, "find", "the marked find leads ahead of the earlier upgrade")
Eq(passage.authored, true, "the UI can distinguish a marked find from an observation")
Eq(passage.mapID, nil, "an unlocated mark does not borrow a map")
passage = Read(road, { notes = { { time = start + 850, text = "The bag finally had a story." } } })[2].passage
Eq(passage.kind, "note", "a written memory can lead its outing")
Eq(passage.text, "The bag finally had a story.", "the writer's words are preserved")
Eq(passage.mapID, nil, "an unlocated note is rendered without a destination map")

Section("an outing with a retained feature card still has a passage without travel")
local milestone = { skillCaps = { { t = start + 20, mapID = home, name = "Alchemy", rank = 75 } } }
passage = Read(milestone)[1].passage
Eq(passage.kind, "detail", "a retained profession card keeps its existing prose")
Eq(passage.mapID, home, "the only recorded card supplies the map")

local camp = {
    campfires = { { t = start + 5, mapID = home } },
    marks = { { kind = "fight", t = start + 20, mapID = other, outcome = "won" } },
}
local piece = Read(camp)[1]
Eq(piece.passage.mapID, home, "the campfire supplies the passage map")
Eq(ns.UI.JourneyText.DayPassage(piece, mock.now, {}), "I visited Mulgore.",
    "a map-backed fallback does not narrate an unrelated fight on another map")
local unnamedDungeon = { passage = { kind = "visit", instanceType = "party" } }
Eq(ns.UI.JourneyText.DayPassage(unnamedDungeon, mock.now), "I entered a dungeon.",
    "an unnamed visit can use its recorded type")
unnamedDungeon.passage.instanceType = "raid"
Eq(ns.UI.JourneyText.DayPassage(unnamedDungeon, mock.now), "I entered a raid.",
    "a recorded raid is distinct from a dungeon")
unnamedDungeon.passage.instanceType = nil
Eq(ns.UI.JourneyText.DayPassage(unnamedDungeon, mock.now), "I entered a dungeon or raid.",
    "an older visit without a type keeps the distinction open")

Section("busy outings retain chronological, disjoint passages")
local busy = {
    segments = { Stop(0, 600, home, "Red Rocks"), Stop(600, 1200, other, "The Crossroads") },
    sittings = ns.Sittings.Lines({ { from = start, to = start + 1200 } }),
    finales = {
        { t = start + 20, mapID = home, title = "The First Road" },
        { t = start + 600, mapID = other, title = "The Second Road" },
    },
}
local outings, busyContext = Read(busy)
local passages = Days.Passages(outings[1], busy, busyContext)
Eq(#passages, 2, "the observed zone change starts a second passage")
Eq(passages[1].to, passages[2].from, "the passage ranges meet without doubling a moment")
Eq(#passages[1].finales, 1, "the boundary event is absent from the preceding passage")
Eq(#passages[2].finales, 1, "the boundary event appears in the new passage")
Eq(#passages[2].places, 1, "a road that only touches this passage does not draw in another zone")
local first = table.concat(Text.OutingLines(passages[1], mock.now, {}), " ")
local second = table.concat(Text.OutingLines(passages[2], mock.now, {}), " ")
Check(first:find("The First Road", 1, true) and not first:find("The Second Road", 1, true), "first passage prose")
Check(second:find("The Second Road", 1, true) and not second:find("The First Road", 1, true), "second passage prose")

local workshop = {
    segments = { Stop(0, 1200, home, "Bloodhoof Village") },
    sittings = busy.sittings,
    finales = { { t = start + 20, mapID = home, title = "The First Road" } },
    workmanship = { { t = start + 600, mapID = home, kind = "craft", name = "Linen Bandage", quantity = 2, first = true } },
}
local samePlace, workshopContext = Read(workshop)
local workPassages = Days.Passages(samePlace[1], workshop, workshopContext)
Eq(#workPassages, 2, "questing and crafting can form passages without a zone change")
Eq(#workPassages[1].workmanship, 0, "the craft is not repeated in the questing passage")
Check(table.concat((Text.OutingLines(workPassages[2], mock.now, {}))):find("Linen Bandage", 1, true),
    "the workshop passage uses the recorded craft")

local mixed = Read({
    segments = workshop.segments, sittings = workshop.sittings, finales = workshop.finales,
    workmanship = { { t = start + 25, mapID = home, kind = "craft", name = "Wool Bandage", quantity = 2 } },
})[1]
local workStory = Text.OutingStory(mixed, mock.now, {})
Eq(workStory.lines[1], "I turned in “The First Road”.", "an ordinary craft yields to the recorded turning point")
Check(not table.concat(workStory.details, " "):find("The First Road", 1, true),
    "the quest chosen for the lead is told once")
Check(table.concat(workStory.details, " "):find("Wool Bandage", 1, true), "the craft survives in the details")

local flight = { segments = {
    Stop(0, 600, home, "Red Rocks"),
    { kind = "flight", from = start + 600, to = start + 1200, mapID1 = home, mapID2 = other },
    Stop(1200, 1800, other, "The Crossroads"),
}, sittings = ns.Sittings.Lines({ { from = start, to = start + 1800 } }) }
local flightOuting, flightContext = Read(flight)
local flightPassages = Days.Passages(flightOuting[1], flight, flightContext)
Eq(#flightPassages, 3, "flight and landing can introduce passage boundaries")
Eq(#flightPassages[2].flights, 0, "a passage ending before arrival cannot name the destination")
Eq(#flightPassages[3].flights, 1, "the passage at the arrival boundary tells the flight once")

Section("a stop belongs to the passage where the visit began")

do
    local camp = "Red Rocks"
    local handIn = { t = start + 50, questID = 90123, cycle = 12, state = "turnedIn",
        title = "Supplies for the Road", mapID = home, subZone = camp,
        handInNpcName = "Quartermaster Rell", handInNpcID = 99123 }
    local detour = Stop(900, 1250, other, "The Crossroads")
    local first, last = Stop(0, 900, home, camp), Stop(1250, 1800, home, camp)
    local route = { segments = { first, detour, last }, questEpisodes = { handIn },
        sittings = ns.Sittings.Lines({ { from = start, to = start + 1800 } }) }
    local outings, context, index = Read(route)
    local outing = outings[1]
    local function Slice(from, to)
        return Days.ReadingSlice(outing, outing, route, context, start + from, start + to)
    end
    local phases = { Slice(0, 300), Slice(300, 600), Slice(600, 900), Slice(900, 1250), Slice(1250, 1800) }
    local plan = Text.PlanOuting(outing, route, phases, nil, mock.now, index)
    local function Passage(i)
        return Text.OutingStory(phases[i], mock.now, index, plan)
    end
    Eq(Passage(1).lines[1], "I handed in “Supplies for the Road” to Quartermaster Rell at Red Rocks.",
        "the hand-in itself establishes the place")
    Eq(#Passage(2).lines, 0, "the next passage can't narrate the same stop as a fresh event")
    Eq(#Passage(3).lines, 0, "the same rule applies across multiple boundaries")
    Check(table.concat(Passage(2).details, " "):find(camp, 1, true), "the record remains in Details")
    Eq(Passage(5).lines[1], "I stopped at Red Rocks.", "an observed return still introduces a new stop")

    local mixedSlice = Slice(300, 1800)
    local mixedStory = Text.OutingStory(mixedSlice, mock.now, index)
    Eq(mixedStory.lines[1], "I stopped at The Crossroads.",
        "an earlier stop cannot mask a new landmark in the same slice")

    route.segments = { first, last }
    J.Touch()
    local samePlace = Text.OutingStory(Slice(300, 1800), mock.now, index)
    Eq(#samePlace.lines, 0, "another stop sample at the same place does not establish a return after a gap")

    local continuation = { from = start + 300, to = start + 900, passageCards = {}, level = outing.level }
    local firstSlice = Days.ReadingSlice(continuation, continuation, route, context, start + 300, start + 600)
    local firstSeen = Text.OutingStory(firstSlice, mock.now, index)
    Eq(firstSeen.lines[1], "I stopped at Red Rocks.", "a new chapter can establish the place when it opens mid-stop")
end

Section("one flight arrival can orient a later rest and roster observation")

do
    local city, friend = 1453, F.FRIEND.guid
    mock.mapNames[city] = "Stormwind City"
    ns.Characters.Observe(friend, { first = "Bram", surname = "Redfen" })
    local function Phase(from, to)
        return { kind = "day", me = me, at = start + from, from = start + from, to = start + to,
            stops = {}, fights = {}, people = {}, company = {}, partyJoins = {} }
    end
    local first, landing, middle, late = Phase(0, 300), Phase(300, 600), Phase(600, 900), Phase(900, 1300)
    local stop = Stop(920, 1240, city)
    first.company = { { guid = friend } }
    landing.flights = { { kind = "flight", from = start + 100, to = landing.from, mapID1 = home, mapID2 = city } }
    late.restedLogins = { { t = late.from + 5 } }
    late.stops = { { seg = stop, seconds = stop.seconds } }
    local join = { guid = friend, t = late.from + 45, row = { context = { observed = false } } }
    late.partyJoins = { join }
    local scope = Phase(0, 1300)
    scope.partyJoins = { join }
    local phases = { first, landing, middle, late }
    local function ReadPhase()
        local plan = Text.PlanOuting(scope, nil, phases, nil, mock.now)
        return Text.OutingStory(landing, mock.now, nil, plan), Text.OutingStory(late, mock.now, nil, plan)
    end
    local arrived, resumed = ReadPhase()
    Eq(arrived.lines[1], "I flew to Stormwind City.", "the travel sentence establishes the destination")
    Eq(#resumed.lines, 0, "a later generic stop, unknown rest area and roster sample don't reintroduce the scene")
    local details = table.concat(resumed.details, " ")
    Check(details:find("I started again somewhere I could rest.", 1, true), "the rest observation remains in Details")
    Check(details:find("I was in a group with Bram Redfen.", 1, true), "the roster sample remains in Details")
    late.restedLogins[1].zone = "The Barrens"
    _, resumed = ReadPhase()
    Check(table.concat(resumed.lines, " "):find("I started again in The Barrens.", 1, true),
        "a recorded login elsewhere tells its own location")
    late.restedLogins[1].zone = nil
    join.row.context.observed = true
    _, resumed = ReadPhase()
    Check(table.concat(resumed.lines, " "):find("I grouped with Bram Redfen", 1, true),
        "a later observed change to the roster can still be told")
    middle.roads = { { seg = { from = middle.from, to = middle.to, mapID = other } } }
    _, resumed = ReadPhase()
    Check(table.concat(resumed.lines, " "):find("I stopped in Stormwind City.", 1, true),
        "a road recorded in another zone breaks the original arrival context")
end

Section("the crossed date links to one account")
local before = os.time({ year = 2026, month = 11, day = 10, hour = 23, min = 50 })
local midnight = os.time({ year = 2026, month = 11, day = 11, hour = 0 })
local after = midnight + 600
mock.now = after + 60
local overnight = { segments = { Stop(before - start, after - start, home, "Red Rocks") },
    sittings = ns.Sittings.Lines({ { from = before, to = after } }) }
local _, overnightContext, index = Read(overnight)
local canonical = index.entries[1]
local nextDay = index.dates[midnight]
Eq(#index.entries, 2, "even a date with only the continuation is in the index")
Eq(#nextDay.outings, 0, "the morning has no duplicate outing")
Eq(nextDay.continuations[1].day, canonical.day, "the later date points to the opening date")
Eq(nextDay.continuations[1].from, before, "the link identifies the same outing")
Eq(Days.OutingAt(index, after), canonical, "observations on either side belong to one account")
Eq(#Days.Prepare(index, nextDay, overnight, overnightContext).places, 0, "the link does not duplicate route places")

Section("recorded attempts are stories and doorway visits are not")
local visits = { visits = {
    { id = 20, name = "Deadmines", startedAt = start + 5, endedAt = start + 65,
        spans = { { from = start + 5, to = start + 65 } }, members = { { guid = ally } } },
    { id = 21, name = "Wailing Caverns", startedAt = start + 90, endedAt = start + 175,
        pulls = { { name = "Lady Anacondra", start = start + 100, stop = start + 130, outcome = "unknown" } } },
} }
local history = Read({}, visits)[1]
Eq(#history.attempts, 1, "a short group entry alone does not earn prose")
Eq(#history.runs, 0, "a boss attempt earns no dedicated run page")
local attempt = table.concat(Text.OutingLines(history, mock.now, {}), " ")
Check(attempt:find("I attempted Lady Anacondra.", 1, true), "the story names the recorded encounter")
Eq(attempt, "I visited Wailing Caverns. I attempted Lady Anacondra.", "an unknown result ends on the last supported action")
Check(not attempt:find("Deadmines", 1, true), "the doorway does not become a story")
visits.visits[2].spans = { { from = start + 90, to = start + 175 }, { from = start + 200 } }
local reentered = table.concat(Text.OutingLines(Read({}, visits)[1], mock.now, {}), " ")
Eq(reentered, attempt, "a live re-entry does not change the known action or invent its outcome")

Section("a quiet outing has room for company without repeating its counts")
ns.Characters.Observe(ally, { first = "Bram", surname = "Redfen" })
local questStop = Stop(0, 300, home, "Red Rocks")
questStop.act = { questsIn = 1, questsOut = 1 }
local quiet = Read({
    segments = { questStop }, sittings = ns.Sittings.Lines({ { from = start, to = start + 300 } }),
    upgrades = {
        { t = start + 150, name = "Copper Belt", level = 26, quality = 2, slot = 6, mapID = home },
        { t = start + 180, name = "Wool Cloak", level = 26, quality = 2, slot = 15, mapID = home },
    },
    gathering = {
        { t = start + 30, mapID = home, skill = "herbalism", outcome = "gathered", site = "first" },
        { t = start + 80, mapID = home, skill = "herbalism", outcome = "gathered", site = "second" },
        { t = start + 120, mapID = home, skill = "herbalism", outcome = "gathered", site = "third" },
    },
}, { sessions = { { me = me, startedAt = start, endedAt = start + 300, participants = {
    [ally] = { since = start, last = start + 300, seconds = 300, near = { { start + 10, start + 295 } } },
} } } })[1]
Eq(quiet.passage.kind, "gear", "the fixture includes labelled routine gear")
local story = Text.OutingStory(quiet, mock.now, {})
Eq(table.concat(story.lines, " "), "I worked on some quests at Red Rocks. I spent some time with Bram Redfen.",
    "the story reads as company and place")
local details = table.concat(story.details, " ")
Check(details:find("two new pieces of gear", 1, true) and details:find("herbs at three stops", 1, true),
    "both counts are available in the details")
Eq(story.keys[2], "company", "the company paragraph keeps its bookmark after the stop")
do
    local seen = Read({ segments = { questStop }, sittings = ns.Sittings.Lines({ { from = start, to = start + 300 } }) },
        { sessions = { { me = me, startedAt = start, endedAt = start + 300, participants = {
            [ally] = { since = start, last = start + 300, seconds = 300, near = { { start + 10, start + 10 } } },
        } } } })[1]
    Eq(seen.company[1].seconds, 0, "a proximity sample proves company without a span")
    local words = table.concat(Text.OutingStory(seen, mock.now, {}).lines, " ")
    Eq(words, "I worked on some quests at Red Rocks. I was with Bram Redfen.",
        "a single proximity sample does not become time spent together")
end

Section("a movement observation stays in Details when only a stop or activity is known")
local ford = "Stonebrook Ford"
local stay = Stop(45, 300, home, ford)
local walk = {
    segments = { stay },
    sittings = ns.Sittings.Lines({ { from = start, to = start + 300 } }),
    travels = { { t = start + 40, subZone = ford, mapID = home, arrival = { name = ford, mapID = home } } },
    marks = { { kind = "fight", t = start + 25, mapID = home, outcome = "won" } },
}
local function WalkStory()
    return Text.OutingStory(Read(walk)[1], mock.now, {})
end
local arrival = WalkStory()
Eq(table.concat(arrival.lines, " "), "I stopped at Stonebrook Ford.", "a recorded stop says what happened at the ford")
Check(table.concat(arrival.details, " "):find("I reached Stonebrook Ford.", 1, true), "the arrival remains available in Details")
walk.marks = nil
local walked = Read(walk)[1]
Eq(Text.PlanOuting(walked, walk).episodes[walked], nil, "an ordinary arrival does not become a story on a quiet outing")
walk.marks = { { kind = "fight", t = start + 25, mapID = home, outcome = "won" } }

stay.subZone = "Greywind Camp"
Eq(table.concat(WalkStory().lines, " "), "I stopped at Greywind Camp.",
    "a different place is still a separate stop")

stay.subZone, stay.mapID = ford, other
Eq(#WalkStory().lines, 1, "an equal name on another map does not attach the earlier arrival")

stay.mapID, stay.act = home, { questsIn = 1, questsOut = 1 }
Eq(table.concat(WalkStory().lines, " "), "I worked on some quests at Stonebrook Ford.",
    "activity adds to a named arrival even at the same place")

Section("an imported arrival makes a matching stop in the next passage redundant")
local arriving = {
    segments = { Stop(0, 195, other, "Greywind Camp"), Stop(470, 800, home, ford) },
    sittings = ns.Sittings.Lines({ { from = start, to = start + 800 } }),
}
local reached, reachedContext = Read(arriving)
local opening = reached[1]
opening.chronicle = { { id = "chronicle:ford", kind = "place", t = start + 200,
    subZone = ford, zone = Text.MapName(home), title = ford } }
local visitPhases = Days.Passages(opening, arriving, reachedContext)
Eq(#visitPhases, 2, "the stop starts a new reading passage")
local function VisitPlan(prefs)
    return Text.PlanOuting(opening, arriving, visitPhases, prefs, mock.now, {})
end
local function LaterStop(plan)
    return Text.OutingStory(visitPhases[2], mock.now, {}, plan)
end
local visitPlan = VisitPlan()
Eq(Text.OutingStory(visitPhases[1], mock.now, {}, visitPlan).lines[1], "I reached Stonebrook Ford.",
    "the dated arrival stays in the account")
Eq(#LaterStop(visitPlan).lines, 0, "the plain stop does not repeat the preceding arrival")
Check(table.concat(LaterStop(visitPlan).details, " "):find(ford, 1, true), "the stop is still available in Details")
Check(#LaterStop(VisitPlan({ hidden = { ["chronicle:ford"] = true } })).lines > 0,
    "a hidden discovery does not suppress an independently recorded stop")
arriving.segments[1].to = start + 225
Check(#LaterStop(VisitPlan()).lines > 0, "a stop elsewhere after the arrival establishes a separate return")
arriving.segments[1].to = start + 195
opening.chronicle[1].t = start + 60
Check(#LaterStop(VisitPlan()).lines > 0, "a later visit stays visible")
opening.chronicle[1].t, opening.chronicle[1].zone = start + 200, Text.MapName(other)
Check(#LaterStop(VisitPlan()).lines > 0, "a same-named place in another zone stays visible")

Section("a recorded campfire can lead while a routine death stays optional")
local rest = {
    segments = { Stop(0, 300, home, "Red Rocks") },
    sittings = quiet.sitting and ns.Sittings.Lines({ quiet.sitting }),
    campfires = { { t = start + 60, mapID = home, subZone = "Red Rocks", diaryRecordID = 71 } },
    deaths = { { t = start + 100, mapID = home, name = "Bristleback Hunter", diaryRecordID = 72 } },
}
local resting = Read(rest)[1]
local planned = Text.PlanOuting(resting, rest)
local outcome, fire
for _, option in ipairs(planned.options[resting]) do
    if option.kind == "death-event" then outcome = option end
    if option.kind == "campfire" then fire = option end
end
Eq(outcome.text, "I was killed by a Bristleback Hunter.", "the confirmed killer remains available by choice")
Eq(planned.episodes[resting], fire, "a named killing blow alone does not displace the campfire")
local without = Text.PlanOuting(resting, rest, nil, { hidden = { [outcome.id] = true } })
Eq(without.episodes[resting].id, fire.id, "hiding the death still leaves the campfire in the main reading")
local ruled = Text.OutingStory(resting, mock.now, {}, without)
Check(table.concat(ruled.lines, " "):find("rested by a campfire", 1, true), "the quiet rest carries the passage")
local hiddenFire = Text.PlanOuting(resting, rest, nil, { hidden = { [fire.id] = true } })
Eq(hiddenFire.episodes[resting], nil, "hiding the campfire does not promote a named killing blow")
local manual = Text.PlanOuting(resting, rest, nil, { selected = { passage = fire.id } })
Eq(manual.episodes[resting].id, fire.id, "an explicit choice can tell the quiet rest")

Section("the chapter carries a companion across three quest endings without assigning shared credit")
local quests = {
    { questID = 91001, cycle = 1, title = "The Surveyor", at = 60 },
    { questID = 91002, cycle = 2, title = "The Overgrown Stone", at = 120 },
    { questID = 91003, cycle = 3, title = "The Keeper’s Door", at = 180 },
}
local outing = Read({ segments = { Stop(0, 300, home, "Red Rocks") } })[1]
local chapter = { chapterEvidence = {} }
outing.questEpisodes, outing.partyTurnIns = {}, {}
for i, quest in ipairs(quests) do
    local at = start + quest.at
    local state = i == 1 and "acceptedShare" or "held"
    local first = { questID = quest.questID, cycle = i, title = quest.title, t = at - 15, state = "accepted" }
    local last = { questID = quest.questID, cycle = i, title = quest.title, t = at, state = "turnedIn", curated = i == 3 }
    outing.questEpisodes[#outing.questEpisodes + 1] = first
    outing.questEpisodes[#outing.questEpisodes + 1] = last
    outing.partyTurnIns[#outing.partyTurnIns + 1] = { t = at, questID = quest.questID,
        participants = { [ally] = "nearby" } }
    chapter.chapterEvidence[#chapter.chapterEvidence + 1] = { t = at - 10, questID = quest.questID,
        cycle = i, title = quest.title, kind = "partyQuest", state = state, guid = ally, nearby = true }
end
outing.finales = { { t = start + 180, questID = quests[3].questID, title = quests[3].title, chainLength = 14 } }
local questPlan = Text.PlanOuting(outing, chapter)
local questStory = Text.OutingStory(outing, mock.now, {}, questPlan)
Eq(#questStory.stories, 3, "each quest keeps its own story and controls")
Eq(#questStory.lineGroups[1], 3, "the three connected beats read as one paragraph")
local prose = questStory.lines[1]
local _, names = prose:gsub("Bram Redfen", "")
Eq(names, 1, "the ongoing companion is introduced once")
Check(prose:find("I shared “The Surveyor” with Bram Redfen, who took it on.", 1, true), "the paragraph credits the actual share")
Check(prose:find("We both had “The Overgrown Stone” in our quest logs. I turned those in.", 1, true),
    "the account preserves the other shared quest and both turn-ins")
Check(prose:find("With “The Keeper’s Door” turned in, I’d finished a chain of fourteen quests.", 1, true),
    "the finale says what the turn-in accomplished")
Check(not prose:find("nearby", 1, true), "the shared action and quest endings carry the paragraph")
Eq(questStory.stories[1].text,
    "I shared “The Surveyor” with Bram Redfen, who took it on. I turned it in.",
    "the standalone share mentions the turn-in once")
Eq(questStory.stories[3].text,
    "I turned in “The Keeper’s Door”, the last of fourteen quests.",
    "the standalone finale keeps the chain outcome")
Check(not prose:find("together", 1, true), "presence does not become shared objective credit")
outing.partyTurnIns[2].participants = {}
local disconnected = Text.PlanOuting(outing, chapter)
Eq(#disconnected.stories[outing], 2, "a quest merely held by the companion cannot join the main account")

Section("different quest IDs with the same title remain separate steps")
outing.partyTurnIns[2].participants[ally] = "nearby"
outing.questEpisodes[3].title, outing.questEpisodes[4].title = quests[1].title, quests[1].title
local function RepeatedTitle(preferences)
    local plan = Text.PlanOuting(outing, chapter, nil, preferences)
    local reading = Text.OutingStory(outing, mock.now, {}, plan)
    return table.concat(reading.lines, " "), reading.stories
end
local repeated, repeatedStories = RepeatedTitle()
Check(repeated:find("I turned in another quest titled “The Surveyor”.", 1, true),
    "distinct IDs explain the recurring title without assuming a quest chain")
local company = ", Bram Redfen was nearby for the hand-in of “The Surveyor”."
for i = 1, 2 do
    local clock = ns.UI.Format.Clock(start + quests[i].at)
    Check(table.concat(repeatedStories[i].sources or {}, " "):find(clock .. company, 1, true),
        "separate turn-ins of quests with the same title have distinct timestamped Details")
end
local chronicleQuest = ns.ChronicleBridge.Quest
ns.ChronicleBridge.Quest = function(_, id)
    if id == 91001 or id == 91002 then return { chapterID = "tests_surveyor", step = id - 91000 } end
end
Check(RepeatedTitle():find("I turned in the next part, too.", 1, true),
    "matching ordered chapter steps establish a continuation")
Check(not RepeatedTitle({ hidden = { ["quest:91001:1"] = true } }):find("the next part", 1, true),
    "a hidden earlier step cannot supply an antecedent")
ns.ChronicleBridge.Quest = chronicleQuest

Section("a confirmed finale leads a run of consecutive hand-ins with the same title")
local firstHandIn, nextHandIn, finalHandIn = outing.questEpisodes[2], outing.questEpisodes[4], outing.questEpisodes[6]
local firstID, nextID, finalID = firstHandIn.questID, nextHandIn.questID, finalHandIn.questID
for _, quest in ipairs({ firstHandIn, nextHandIn, finalHandIn }) do quest.title = "The Ridge Road" end
outing.finales[1].title = finalHandIn.title
ns.ChronicleBridge.Quest = function(_, id)
    local steps = { [firstID] = 12, [nextID] = 13 }
    return steps[id] and { chapterID = "tests_road", step = steps[id], total = 14 } or nil
end
local route = {}
for i = 1, 11 do route[i] = 92000 + i end
route[12], route[13], route[14] = firstID, nextID, finalID
local chain, savedChain = ns.QuestFinales.CHAINS, ns.QuestFinales.CHAINS[finalID]
chain[finalID] = { routes = { route } }
local savedEvidence = chapter.chapterEvidence
chapter.chapterEvidence = {}
local function ReadFinale(preferences)
    return Text.OutingStory(outing, mock.now, {}, Text.PlanOuting(outing, chapter, nil, preferences))
end
local finaleReading = ReadFinale()
Check(finaleReading.lines[1]:find("the last of fourteen quests", 1, true)
    or finaleReading.lines[1]:find("With “The Ridge Road” turned in, I’d finished a chain", 1, true) == 1,
    "the consequence leads the paragraph without retelling earlier stages")
Check(table.concat(finaleReading.details, " "):find("The Ridge Road", 1, true),
    "separate earlier hand-ins are still readable in Details")
Eq(finaleReading.lineEvidence[1].beat.at, finalHandIn.t, "the new paragraph is anchored at the finale it tells")
local earlierID = ("quest:%s:%s"):format(firstID, firstHandIn.cycle)
local chosen = ReadFinale({ selected = { ["fixture"] = earlierID } })
Check(chosen.lines[1]:find("the next part", 1, true), "an explicit earlier hand-in remains in the prose")
chapter.chapterEvidence = savedEvidence
ns.ChronicleBridge.Quest = chronicleQuest
chain[finalID] = savedChain

Section("major quest finales recall recorded milestones and keep routine hand-ins in Details")
do
    local began = start - 7 * ns.DAY
    local city = 1453
    mock.mapNames[city] = "Stormwind City"
    local function Quest(id, cycle, title, at, state, place, npc, npcID)
        return { questID = id, cycle = cycle, title = title, t = at, state = state,
            mapID = city, subZone = place, handInNpcName = npc, handInNpcID = npcID }
    end
    local function Fixture(first, middle, routine, ending, map)
        local initial = Quest(first[1], 1, first[2], began, "accepted")
        initial.mapID = nil
        local completed = Quest(middle[1], 2, middle[2], start - ns.DAY, "objectivesMet", middle[3])
        local earlier = Quest(middle[1], 2, middle[2], completed.t + 60, "turnedIn")
        local handIn = Quest(routine[1], 3, routine[2], start + 60, "turnedIn", routine[3], routine[4], routine[5])
        local other = Quest(387, 4, "Quell the Uprising", start + 90, "turnedIn", "The Stockade", "Warden Thelwater", 1719)
        local final = Quest(ending[1], 5, ending[2], start + 180, "turnedIn", ending[3], ending[4], ending[5])
        final.curated = true
        local records = { initial, completed, earlier, handIn, other, final }
        if map then
            for i = 2, #records do records[i].mapID = map end
        end
        local finale = { questID = final.questID, title = final.title, t = final.t, started = { t = began },
            chainLength = #ns.QuestFinales.CHAINS[final.questID].routes[1] }
        local journey = { questEpisodes = records, finales = { finale },
            segments = { Stop(0, 300, map or city, ending[3]) },
            sittings = ns.Sittings.Lines({ { from = start, to = start + 300 } }) }
        local function Reading(preferences, chronicle)
            local ctx = { now = mock.now, me = me }
            J.Touch()
            local index = Days.Build(journey, ctx, { zones = {} })
            local day, outingIndex = Days.OutingAt(index, final.t)
            local entry = Days.Prepare(index, day, journey, ctx).pieces[outingIndex]
            if chronicle then entry.chronicle, entry.chronicleHistory = { chronicle.dated[2] }, chronicle end
            return Text.OutingStory(entry, mock.now, index, Text.PlanOuting(entry, journey, nil, preferences))
        end
        return Reading, records, finale, journey
    end

    local stormwind, records, finale, stormwindJourney = Fixture({ 373, "The Unsent Letter" },
        { 434, "The Attack!", "Stormwind Keep" },
        { 395, "Brotherhood’s End", "Cathedral Square", "Baros Alexston", 1646 },
        { 396, "An Audience with the King", "Stormwind Keep", "Lady Katrana Prestor", 1749 })
    local reading = stormwind()
    local body, details = table.concat(reading.lines, " "), table.concat(reading.details, " ")
    Check(body:find("I began with “The Unsent Letter”.", 1, true), "the finale recalls the actual opening across dates: " .. body)
    Check(body:find("I finished the work for “The Attack!” in Stormwind Keep.", 1, true),
        "a separately observed objective completion makes the middle of the story: " .. body)
    Check(body:find("I handed in “An Audience with the King” to Lady Katrana Prestor in Stormwind Keep. It had been seven days since I began.", 1, true),
        "the ending identifies the recorded recipient and place: " .. body)
    Check(not body:find("Brotherhood’s End", 1, true) and details:find("Brotherhood’s End", 1, true),
        "a routine hand-in stays readable in Details even when it has a named recipient")
    Check(body:find("Quell the Uprising", 1, true), "a nearby quest outside the route keeps its own story")
    local id = "quest:395:3"
    Check(table.concat(stormwind({ selected = { fixture = id } }).lines, " "):find("Brotherhood’s End", 1, true),
        "an explicitly kept hand-in stays in the main reading")
    local hidden = stormwind({ hidden = { ["quest:434:2"] = true, [id] = true } })
    local hiddenBody = table.concat(hidden.lines, " ")
    Check(not hiddenBody:find("The Attack!", 1, true) and not hiddenBody:find("Brotherhood’s End", 1, true),
        "hand-ins taken out of the reading do not return through the finale")
    local hiddenFinale = table.concat(stormwind({ hidden = { ["quest:396:5"] = true } }).lines, " ")
    Check(not hiddenFinale:find("An Audience with the King", 1, true) and hiddenFinale:find("Brotherhood’s End", 1, true),
        "hiding the finale does not bring it back through the standalone marker or move other stories")

    local routine = records[4]
    local npc, npcID, spot = routine.handInNpcName, routine.handInNpcID, routine.subZone
    routine.handInNpcName, routine.handInNpcID, routine.subZone = nil, nil, nil
    local _, count = table.concat(stormwind().details, " "):gsub("Brotherhood’s End", "")
    Eq(count, 1, "an unselected routine hand-in appears exactly once in Details")
    routine.handInNpcName, routine.handInNpcID, routine.subZone = npc, npcID, spot

    local chronicle = { dated = {
        { id = "earlier", kind = "quest", questID = 395, t = began + ns.DAY, title = routine.title, state = "turnedIn" },
        { id = "final", kind = "quest", questID = 396, t = finale.t, title = finale.title, state = "turnedIn" },
    }, undated = {} }
    local savedBridge = ns.ChronicleBridge.Quest
    ns.ChronicleBridge.Quest = function(_, id)
        if id == 395 or id == 396 then return { chapterID = "stone", step = id - 385, total = 11 } end
    end
    local withChronicle = stormwind(nil, chronicle)
    ns.ChronicleBridge.Quest = savedBridge
    Check(table.concat(withChronicle.lines, " "):find("Lady Katrana Prestor", 1, true)
        and withChronicle.lineStories[#withChronicle.lines].sources[2]:find("Brotherhood’s End", 1, true),
        "a previous chapter callback stays available alongside the richer finale")

    local savedJourney, savedPopup = J.For(me), StaticPopup_Show
    ns.history.journey[me] = nil
    local retained = J.Begin(me, began, 10, city)
    for field, value in pairs(stormwindJourney) do retained[field] = value end
    for _, record in ipairs(records) do record.diaryRecordID = ns.NewJourneyID() end
    finale.diaryRecordID = ns.NewJourneyID()
    J.Touch()
    StaticPopup_Show = function(...)
        local dialog = savedPopup(...)
        dialog.EditBox = { SetText = function(self, words) self.text = words end,
            SetMultiLine = function() end, SetFocus = function() end, HighlightText = function() end }
        return dialog
    end
    ns.UI.ShowJournal(nil, "journey")
    local diary = ns.UI.YourDiary
    Check(diary.OpenOutingAt(records[6].t), "open the Stormwind finale in the journal")
    local page = ns.UI.JourneyPage()
    local function Copied()
        diary.OutingCopyItem(page, page.recap.entries[page.open]).action()
        return mock.popups[#mock.popups].EditBox.text
    end
    local copied = Copied()
    Check(copied:find("Lady Katrana Prestor", 1, true) and not copied:find("Brotherhood’s End", 1, true),
        "native Copy reads the finale while Details is closed: " .. copied)
    for _, row in ipairs(page.items) do
        if row.chapterKey == "outing-details" and page.outingDetails ~= row.detailScope then row.action(); break end
    end
    copied = Copied()
    Check(copied:find("Details", 1, true) and copied:find("Brotherhood’s End", 1, true),
        "native Copy includes the routine hand-in when Details is open: " .. copied)
    StaticPopup_Show, ns.history.journey[me] = savedPopup, savedJourney
    J.Touch()

    records[6].handInNpcID, records[6].handInNpcName, records[6].subZone, records[6].mapID = nil, nil, nil, nil
    records[1].custom, records[2].custom = { hidden = true }, { hidden = true }
    finale.started = nil
    Check(table.concat(stormwind().lines, " "):find("I turned in “An Audience with the King”, the last of twelve quests.", 1, true),
        "sparse evidence keeps the verified ending brief")

    local cape = 1434
    mock.mapNames[cape] = "Stranglethorn Vale"
    local tides = Fixture({ 616, "The Haunted Isle" },
        { 601, "Water Elementals", "The Vile Reef" },
        { 610, "“Pretty Boy” Duncan", "Booty Bay", "Baron Revilgaz", 2496 },
        { 611, "The Curse of the Tides", "Booty Bay", "Baron Revilgaz", 2496 }, cape)
    reading = tides()
    body, details = table.concat(reading.lines, " "), table.concat(reading.details, " ")
    Check(body:find("I began with “The Haunted Isle”.", 1, true)
        and body:find("I finished the work for “Water Elementals” at The Vile Reef.", 1, true)
        and body:find("to Baron Revilgaz at Booty Bay.", 1, true),
        "a different chain uses the same observed beginning, milestone and ending: " .. body)
    Check(not body:find("Duncan", 1, true) and details:find("Duncan", 1, true),
        "routine steps of another route also stay in Details")
end

Section("a recorded hand-in stop connects its own quest outcomes")
local stop = "Red Rocks"
local batched = {
    segments = { Stop(0, 400, home, stop) },
    sittings = ns.Sittings.Lines({ { from = start, to = start + 400 } }),
    questEpisodes = {
        { questID = 91031, cycle = 1, title = "A Basket of Apples", t = start + 20, mapID = home,
            subZone = "Palemane Rock", state = "objectivesMet" },
        { questID = 91032, cycle = 2, title = "Bread for the Road", t = start + 30, mapID = home,
            state = "objectivesMet" },
        { questID = 91032, cycle = 2, title = "Bread for the Road", t = start + 60, mapID = home,
            subZone = stop, state = "turnedIn" },
        { questID = 91031, cycle = 1, title = "A Basket of Apples", t = start + 62, mapID = home,
            subZone = stop, state = "turnedIn" },
    },
}
local function ReadBatch(preferences)
    local entry = Read(batched)[1]
    return Text.OutingStory(entry, mock.now, {}, Text.PlanOuting(entry, batched, nil, preferences))
end
local joined = ReadBatch()
local closing = "I turned in “Bread for the Road” and “A Basket of Apples” at Red Rocks."
Eq(joined.lines[1], "I finished the work for “A Basket of Apples” at Palemane Rock. "
    .. "I finished the work for “Bread for the Road”. " .. closing,
    "the paragraph keeps the two completions in order and ends with their shared hand-in stop")
Eq(#joined.lineGroups[1], 4, "all underlying actions keep separate story controls")
local apple, bread = batched.questEpisodes[1], batched.questEpisodes[2]
apple.subZone, bread.subZone = stop, stop
local sameStop = ReadBatch()
Eq(sameStop.lines[1], "At Red Rocks, my objectives for “A Basket of Apples” and “Bread for the Road” were complete. I turned both in.",
    "same-stop completions name both quests once, in the order they were finished")
Eq(#sameStop.lineGroups[1], 4, "the shorter passage still carries all four actions")
local proofs = sameStop.lineEvidence[1].claims
Eq(#proofs, 4, "each completion and each hand-in supports the passage")
Check(proofs[1].unit and proofs[1].unit == proofs[4].unit and proofs[1].words == sameStop.lines[1]
    and proofs[4].words == sameStop.lines[1], "the four claims are bound to the same passage")
apple.subZone, bread.subZone = "Palemane Rock", nil
local hidden = table.concat(ReadBatch({ hidden = { ["quest:91032:2"] = true } }).lines, " ")
Check(not hidden:find("Bread for the Road", 1, true) and hidden:find("A Basket of Apples", 1, true),
    "a hidden quest cannot return through a grouped hand-in")
batched.questEpisodes[4].subZone = "Bloodhoof Village"
Check(not table.concat(ReadBatch().lines, " "):find(closing, 1, true), "different landmarks prevent the closing from being grouped")
batched.questEpisodes[4].subZone, batched.questEpisodes[4].t = stop, start + 90
Check(not table.concat(ReadBatch().lines, " "):find(closing, 1, true), "a later visit at the same place stays separate")
batched.questEpisodes[4].t = start + 62
batched.questEpisodes[4].title = "Bread for the Road"
Check(not table.concat(ReadBatch().lines, " "):find("“Bread for the Road” and “Bread for the Road”", 1, true),
    "two quest IDs with the same label cannot look like one duplicated hand-in")
local broadCompletion, locatedHandIn = batched.questEpisodes[2], batched.questEpisodes[3]
broadCompletion.mapID = other
batched.questEpisodes = { broadCompletion, locatedHandIn }
Eq(ReadBatch().lines[1], "I finished the work for “Bread for the Road”. I turned it in at Red Rocks.",
    "the hand-in landmark does not imply the objectives were completed there")

Section("witnessed hand-ins share a location only when the records agree")
batched.questEpisodes = { locatedHandIn, {
    questID = 91031, cycle = 1, title = "A Basket of Apples", t = start + 62, mapID = home,
    subZone = stop, state = "turnedIn",
} }
local function WitnessedBatch()
    local entry = Read(batched)[1]
    entry.partyTurnIns = {}
    for _, record in ipairs(batched.questEpisodes) do
        entry.partyTurnIns[#entry.partyTurnIns + 1] = {
            t = record.t, questID = record.questID, participants = { [ally] = "nearby" },
        }
    end
    return table.concat(Text.OutingStory(entry, mock.now, {}, Text.PlanOuting(entry, batched)).lines, " ")
end
Check(WitnessedBatch():find("“Bread for the Road” and “A Basket of Apples” at Red Rocks.", 1, true),
    "a shared hand-in stop and the two outcomes read together")
batched.questEpisodes[2].subZone = "Bloodhoof Village"
local separateHandIns = WitnessedBatch()
Check(separateHandIns:find("“Bread for the Road” at Red Rocks.", 1, true)
    and separateHandIns:find("“A Basket of Apples” at Bloodhoof Village.", 1, true),
    "different stops keep their own hand-in and cannot share a location")

Section("transport and observed work read in order without inventing the purpose of the trip")
local flight = {
    kind = "flight", from = start, to = start + 125, mapID1 = other, mapID2 = home,
    x1 = 0.4, y1 = 0.4, x2 = 0.5, y2 = 0.5, levelFrom = 10, levelTo = 10,
}
local mixedRoute = {
    segments = { flight, Stop(125, 400, home, "Red Rocks") },
    sittings = ns.Sittings.Lines({ { from = start, to = start + 400 } }),
    questEpisodes = {
        { questID = 91009, cycle = 9, title = "Salt for the Road", t = start + 132, mapID = home, state = "objectivesMet" },
        { questID = 91009, cycle = 9, title = "Salt for the Road", t = start + 175, mapID = home, state = "turnedIn" },
    },
    gathering = { { t = start + 230, gatheredAt = start + 280, skill = "mining", mapID = home,
        subject = "Copper Vein", outcome = "gathered", recovery = { returned = true, sameVein = true, retreated = true },
        yield = { { name = "Copper Ore", count = 1 } } } },
}
local mixedOuting = Read(mixedRoute)[1]
local mixedPlan = Text.PlanOuting(mixedOuting, mixedRoute)
local mixedStory = Text.OutingStory(mixedOuting, mock.now, {}, mixedPlan)
Eq(mixedStory.lines[1], "I flew to Mulgore. I finished the work for “Salt for the Road” and turned it in.",
    "a documented arrival can orient a local quest without supplying a motive")
Check(mixedStory.lines[2]:find("Copper Ore", 1, true), "the separate mining outcome has its own paragraph")
local routeDetails = table.concat(mixedStory.details, " ")
Check(routeDetails:find("Red Rocks", 1, true) and not routeDetails:find("flew", 1, true),
    "route details retain the timed stop without repeating the flight")
Eq(mixedStory.lineStories[1].id, "quest:91009:9", "the route context does not take over the quest control")
local withoutQuest = Text.PlanOuting(mixedOuting, mixedRoute, nil, { hidden = { ["quest:91009:9"] = true } })
local revised = table.concat(Text.OutingStory(mixedOuting, mock.now, {}, withoutQuest).lines, " ")
Check(revised:find("I flew to Mulgore.", 1, true) and not revised:find("Salt for the Road", 1, true),
    "hiding a quest neither hides independently recorded travel nor retells the quest")
mixedOuting.gathering, mixedOuting.gatheringStory, mixedOuting.gatheringLink = {}, nil, nil
withoutQuest = Text.PlanOuting(mixedOuting, mixedRoute, nil, { hidden = { ["quest:91009:9"] = true } })
Eq(table.concat(Text.OutingStory(mixedOuting, mock.now, {}, withoutQuest).lines, " "), "I flew to Mulgore.",
    "the last hidden incident leaves its independently recorded flight")
flight.mapID2 = other
Eq(table.concat(Text.OutingStory(mixedOuting, mock.now, {}, withoutQuest).lines, " "), "I took a flight.",
    "a local flight can be told without a known distinct destination")

Section("a fallback walk cannot make the flight's arrival appear twice")
flight.mapID2 = home
local landing = {
    segments = { flight },
    sittings = ns.Sittings.Lines({ { from = start, to = start + 240 } }),
    travels = { { t = start + 150, from = flight.to, mapID = home, subZone = "Red Rocks", firstArrival = true,
        origin = { mapID = home, name = "Mulgore" }, arrival = { mapID = home, name = "Red Rocks" } } },
}
local leaf = Read(landing)[1]
local function ReadLanding()
    return table.concat(Text.OutingStory(leaf, mock.now, {}, Text.PlanOuting(leaf, landing)).lines, " ")
end
Eq(leaf.passage.kind, "place", "the recorded flight supplied the place fallback")
Eq(ReadLanding(), "I flew to Mulgore.",
    "a local walk without a recorded reason stays out of the main reading")
local landingStory = Text.OutingStory(leaf, mock.now, {}, Text.PlanOuting(leaf, landing))
Check(table.concat(landingStory.details, " "):find("I went from Mulgore to Red Rocks.", 1, true),
    "the local walk remains in Details")
leaf.passage = { kind = "place", t = flight.to, mapID = home, name = "Palemane Rock" }
Check(ReadLanding():find("I visited Palemane Rock.", 1, true), "a specific landmark remains a separate visit")
leaf.passage = { kind = "place", t = start + 200, mapID = home }
Eq(ReadLanding(), "I flew to Mulgore.", "a later zone observation is no second visit without evidence of leaving")

Section("a crossing without a stop stays in the road details")
mock.mapNames[1431], mock.mapNames[1436] = "Duskwood", "Westfall"
local passing = Stop(0, 120, 1436, "Westfall")
passing.kind = "road"
local throughWestfall = {
    segments = { passing },
    sittings = ns.Sittings.Lines({ { from = start, to = start + 120 } }),
    travels = { { t = start + 10, mapID = 1436, subZone = "Westfall",
        origin = { mapID = 1431, name = "Darkshire" }, arrival = { mapID = 1436, name = "Westfall" } } },
}
local eastRoad = Read(throughWestfall)[1]
Eq(Text.DayPassage(eastRoad, mock.now, {}), nil, "the day overview does not turn a waypoint into a visit")
local eastRoadStory = Text.OutingStory(eastRoad, mock.now, {})
Eq(#eastRoadStory.lines, 0, "the route alone supplies no main story")
Check(table.concat(eastRoadStory.details, " "):find("I went from Darkshire to Westfall.", 1, true),
    "the original geographic observation is still available in Details")

Section("successful gathering after a recorded return belongs in the story")
local returned = Read({
    segments = { Stop(0, 300, home, "Red Rocks") }, sittings = quiet.sitting and ns.Sittings.Lines({ quiet.sitting }),
    gathering = { { t = start + 40, gatheredAt = start + 90, skill = "mining", mapID = home,
        subject = "Copper Vein", outcome = "gathered", recovery = { returned = true, sameVein = true, retreated = true },
        yield = { { name = "Copper Ore", count = 1 } } } },
})[1]
local mine = Text.OutingStory(returned, mock.now, {})
Eq(mine.lines[1], "After the fight, I went back to the same vein and came away with Copper Ore.",
    "verified return and result are told together")
Check(not table.concat(mine.details, " "):find("Copper Ore", 1, true),
    "the same harvest is used once")

Section("a linked craft is told once at its recorded outcome")
local cloak = { t = start + 20, mapID = home, zone = "Mulgore", kind = "craft",
    name = "Linen Cloak", itemGUID = "Item-1-outing", quantity = 1, wear = { t = start + 900 } }
local wears = { t = cloak.wear.t, mapID = other, itemGUID = cloak.itemGUID,
    name = cloak.name, slot = 15, level = 26, quality = 2 }
local linked = { segments = busy.segments, sittings = busy.sittings,
    workmanship = { cloak }, upgrades = { wears } }
local whole, linkedContext = Read(linked)
local parts = Days.Passages(whole[1], linked, linkedContext)
local plan = Text.PlanOuting(whole[1], linked, parts)
local origin = Text.OutingStory(parts[1], mock.now, {}, plan)
local outcome = Text.OutingStory(parts[2], mock.now, {}, plan)
Check(not table.concat(origin.lines, " "):find("Linen Cloak", 1, true)
    and not table.concat(origin.details, " "):find("Linen Cloak", 1, true),
    "the origin is consumed by the later episode")
Eq(outcome.lines[1], "I equipped Linen Cloak, which I’d made in Mulgore.",
    "the outfit change remembers where it began")
Check(outcome.item == cloak and not table.concat(outcome.details, " "):find("piece of gear", 1, true),
    "the same upgrade is represented by the item's story")

Section("a located hand-in carries a routine questing passage with dated level milestones")
do
    local stay = Stop(0, 300, home, "Red Rocks")
    stay.act = { questsIn = 2, questsOut = 1 }
    local first = { t = start + 35, questID = 99001, cycle = 1, state = "turnedIn",
        title = "Letters for the Watch", mapID = home, subZone = stay.subZone }
    local other = { t = start + 85, questID = 99002, cycle = 2, state = "turnedIn",
        title = "The East Road", mapID = home, subZone = stay.subZone }
    local sitting = { from = start, to = start + 300, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
    local journey = { segments = { stay }, sittings = ns.Sittings.Lines({ sitting }),
        questEpisodes = { first, other }, levels = { [11] = { at = start + 65 }, [12] = { at = start + 200 } } }
    local function Reading(preferences)
        local entries, _, index = Read(journey)
        local phase = entries[1]
        local plan = Text.PlanOuting(phase, journey, nil, preferences, mock.now, index)
        return Text.OutingStory(phase, mock.now, index, plan), plan.options[phase]
    end
    local reading = Reading()
    Eq(reading.lines[1], "I turned in “Letters for the Watch” at Red Rocks.",
        "the confirmed hand-in replaces generic questing as the lead")
    Eq(reading.lines[2], "I reached level 11.", "the earlier recorded milestone has no borrowed location")
    Eq(reading.lines[3], "I reached level 12.", "the later milestone appears once and in order")
    Check(table.concat(reading.details, " "):find("The East Road", 1, true),
        "the other routine hand-in is still available in Details")
    local hidden = Reading({ hidden = { ["quest:99001:1"] = true } })
    Check(not table.concat(hidden.lines, " "):find("Letters for the Watch", 1, true)
        and not table.concat(hidden.lines, " "):find("The East Road", 1, true),
        "a hidden hand-in does not bring its replacement into the main story")
    journey.questEpisodes = {}
    local quiet, options = Reading()
    Eq(quiet.lines[1], "I worked on some quests at Red Rocks.",
        "a milestone on its own keeps the supported context")
    Eq(quiet.lines[2], "I reached level 11.", "the milestone still reads at its recorded time")
    local account
    for _, option in ipairs(options) do
        if option.fallback then account = option end
    end
    Check(account and account.text == quiet.lines[1], "the surrounding account keeps its separate story choice")
    local withoutAccount = Reading({ hidden = { [account.id] = true } })
    Eq(withoutAccount.lines[1], "I reached level 11.", "hiding the account leaves independently recorded milestones")
end

Section("independent unattributed deaths can recall the same recorded landmark")
do
    ns.WipeData()
    local journey = J.Begin(me, start, 10, home)
    journey.segments = { Stop(0, 1500, home, "Red Rocks") }
    journey.sittings = ns.Sittings.Lines({ { from = start, to = start + 1500 } })
    local function Fell(at, place)
        local where = { mapID = home, zone = "Mulgore", subZone = place }
        local fight = J.Append(journey, "combatEncounters",
            { t = at - 5, started = at - 5, ended = at, result = "died" }, where)
        return ns.Deaths.RecordOwn(at, where, "world", nil, nil, fight.diaryRecordID)
    end
    Fell(start + 30, "Red Rocks")
    local later = Fell(start + 1330, "Red Rocks")
    local function Reading()
        local entries, _, index = Read(journey, ns.JourneyRecap.Context(me, mock.now))
        return Text.OutingStory(entries[1], mock.now, index)
    end
    local reading = Reading()
    Eq(reading.lines[1], "I died at Red Rocks.", "the first death places the scene")
    Eq(reading.lines[2], "Later, I died again at Red Rocks.", "the second death remains its own paragraph")
    later.subZone = "Stonebrook Ford"
    Eq(Reading().lines[2], "I died at Stonebrook Ford.", "a different place keeps its own plain account")
end
