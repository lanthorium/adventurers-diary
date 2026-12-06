-- The road tells what arrived, what interrupted the way and whom the
-- client could actually place nearby.
local _, ns = ...
local Travel, L, Fmt = ns.TravelStories, ns.L, ns.Fmt
local Text, Format = ns.UI.JourneyText, ns.UI.Format

-- A landmark can keep its name on either side of a zone boundary.
local function SameNamedRoad(rec, crossing, localRoad)
    local origin = rec.origin.mapID
    local destination = rec.arrival and rec.arrival.mapID or rec.mapID
    local from = origin and (ns.ZoneOf(origin) or origin)
    local to = destination and (ns.ZoneOf(destination) or destination)
    local zone = from and to and from ~= to and Text.MapName(to)
    local name = Text.Written(rec.subZone)
    return zone and Fmt(crossing, Text.Written(zone), name) or Fmt(localRoad, name)
end

local function FatalDetails(rec)
    local zone = Text.MapName(rec.mapID)
    local name = rec.subZone ~= "" and rec.subZone or nil
    local where = name and name ~= zone and ns.ZoneIn(nil, Text.Written(name), "at")
        or zone and ns.ZoneIn(rec.mapID, Text.Written(zone))
    local line = where and Fmt(L["I died %s.##zone"], where) or L["I died."]
    if type(rec.returned) == "number" and rec.returned > rec.t then
        line = line .. " " .. L["I went back to the area later."]
    end
    return line
end

function Travel.Summary(rec)
    local from, to = rec.origin and rec.origin.name, rec.subZone
    if rec.died then
        return FatalDetails(rec)
    elseif rec.retreated then
        return rec.arrival and Fmt(L["You moved away from the fight and reached %s."], to)
            or L["You moved away from the fight."]
    elseif Travel.IsCombatContext(rec) then
        return to and Fmt(L["You entered combat near %s."], to) or L["You entered combat."]
    elseif not from then
        return Fmt(L["You reached %s."], to)
    elseif rec.leftCombat then
        return Fmt(L["You left combat and later reached %s."], to)
    elseif rec.covered and rec.foes then
        return Fmt(L["You reached %s without entering combat."], to)
    elseif from == to then
        return SameNamedRoad(rec, L["You crossed into %1$s at %2$s."], L["You moved around %s."])
    end
    return Fmt(L["You went from %1$s to %2$s."], from, to)
end

function Travel.CombatStory(rec, grew)
    if rec.retreated then
        if rec.arrival and rec.subZone then
            return Fmt(L["I backed away from the fight and reached %s."], Text.Written(rec.subZone))
        end
        return grew and L["I backed away from a fight that kept growing."] or L["I backed away from the fight."]
    end
end

local function JournalRoute(rec, earlier, nearby)
    local from = rec.origin and Text.Written(rec.origin.name)
    local to = rec.subZone and Text.Written(rec.subZone)
    if earlier and from and to and from ~= to then
        local words = rec.leftCombat and L["I took a different way from %1$s and reached %2$s after the fight."]
            or L["I took a different way from %1$s to %2$s this time."]
        return Fmt(words, from, to)
    end
    if not to then return end
    if not from then return Fmt(L["I reached %s."], to) end
    if rec.leftCombat then return Fmt(L["I reached %s after the fight."], to) end
    if rec.covered and rec.foes and not rec.fought then
        return nearby and Fmt(L["I reached %1$s without a fight, passing near %2$s along the way."], to, nearby)
            or Fmt(L["I reached %s without a fight."], to)
    end
    if from == to then
        return SameNamedRoad(rec, earlier and L["I took a different way into %1$s at %2$s."]
            or L["I crossed into %1$s at %2$s."], earlier and L["I took a different way around %s."] or L["I moved around %s."])
    end
    return Fmt(L["I went from %1$s to %2$s."], from, to)
end

-- A quiet crossing can orient the local action when the recorded road
-- leads directly to the stop where that action happened.
local function ActivityOpening(rec, entry, beat)
    local origin, arrival = rec.origin, rec.arrival
    if not (origin and origin.mapID and arrival and arrival.mapID and arrival.name)
        or beat.at < rec.t or beat.at - rec.t > 5 * 60 then return end
    local from = ns.ZoneOf(origin.mapID) or origin.mapID
    local to = ns.ZoneOf(arrival.mapID) or arrival.mapID
    local narrative = Text.Narrative
    local map = narrative.Location(beat)
    local name = from ~= to and Text.MapName(to)
    if not (name and map and (ns.ZoneOf(map) or map) == to) then return end
    for _, value in ipairs(beat.records or {}) do
        local record = narrative.Source(value)
        if type(record) == "table" and record.t == beat.at and record.mapID == map and record.subZone and record.subZone ~= ""
            and record.subZone ~= name and record.subZone ~= arrival.name then return end
    end
    for _, stop in ipairs(entry.stops or {}) do
        local seg = stop.seg
        if seg.mapID == arrival.mapID and (seg.subZone or name) == arrival.name
            and math.abs(seg.from - rec.t) <= ns.Journey.T.roadSampleGap and beat.at >= seg.from and beat.at <= seg.to then
            local line = Fmt(L["I reached %s."], Text.Written(name))
            local claim = narrative.Claim("route.reached", "road-to-recorded-activity", rec.t, line, {
                { record = rec, fields = { "t", "from", "mapID", "subZone" } },
            }, { map = to })
            return line, claim
        end
    end
end

local function NearbyFoes(foes)
    if foes.count == 1 and foes.name and foes.level then
        return Fmt(L["a level %1$d %2$s"], foes.level, Text.Written(foes.name))
    end
    local count = foes.count
    local said = Text.NUMBER[count] or (count <= 10 and Text.WORDS[count]) or tostring(count)
    return ns.Plural(count, L["%s hostile creature|%s hostile creatures##plural"], said)
end

function Travel.AlongTheWay(rec, firstPerson)
    local foes = rec.foes
    if not foes then return nil end
    if firstPerson then return Fmt(L["I passed near %s on the way."], NearbyFoes(foes)) end
    if foes.count == 1 and foes.name and foes.level then
        return Fmt(L["A level %1$d %2$s was nearby along the way."], foes.level, Text.Written(foes.name))
    end
    return ns.Plural(foes.count, L["%d hostile creature nearby along the way|%d hostile creatures nearby along the way##plural"])
end

function Travel.Label(rec)
    if rec.died or rec.fightOnly then return L["On the road"] end
    if not rec.origin then return Fmt(L["Arrival at %s"], rec.subZone) end
    return Fmt(L["The road to %s"], rec.subZone)
end

local function ChapterTitle(rec, earlier)
    if rec.origin and rec.arrival and rec.origin.name == rec.subZone then
        return SameNamedRoad(rec, L["Into %1$s at %2$s"], earlier and L["Another way around %s"] or L["Around %s"])
    end
    if earlier and rec.arrival then return Fmt(L["Another way to %s"], Text.Written(rec.subZone)) end
    return Travel.Label(rec)
end

function Travel.Tip(rec, now)
    if Travel.IsCombatContext(rec) then
        return L["Combat"], { Travel.Summary(rec), Format.DayLabel(rec.t, now) }
    end
    return Travel.Label(rec), { Travel.Summary(rec), Travel.AlongTheWay(rec) or Format.DayLabel(rec.t, now) }
end

local function RoadStory(e)
    local rec = e.travels and e.travels[1]
    if not rec or rec.died or Travel.IsCombatContext(rec) or not (rec.retreated or rec.subZone) then return end
    local nearby = rec.foes and rec.origin and rec.arrival and rec.covered and not e.travelEarlier
        and not (rec.fought or rec.leftCombat or rec.retreated) and NearbyFoes(rec.foes)
    local outline, sources = { { write = function()
        local words = Travel.CombatStory(rec) or JournalRoute(rec, e.travelEarlier, nearby)
        if nearby then
            local claim = Text.Narrative.Claim("route.quiet-approach", "recorded-arrival-and-proximity", rec.t, words, {
                { record = rec, fields = { "from", "t", "origin", "arrival", "subZone", "covered", "fought",
                    "leftCombat", "retreated", "foes" } },
            })
            return words, { claim }
        end
        return words
    end } }, {}
    if e.travelCloseCall then
        local note
        note, sources = ns.CloseCalls.JournalStory(e.travelCloseCall)
        if note then
            local description = e.travelCloseCall.description
            table.insert(outline, description and Text.Written(description) ~= "" and 1 or #outline + 1, { text = note })
        end
    end
    if e.travelAid then
        outline[#outline + 1] = { write = function() return ns.Witnesses.JournalAid(e.travelAid) end }
    end
    if rec.retreated then
        sources[#sources + 1] = Travel.AlongTheWay(rec, true)
    elseif not nearby then
        outline[#outline + 1] = { write = function() return Travel.AlongTheWay(rec, true) end }
    end
    return outline, sources
end

local function Lines(e)
    local outline, sources = RoadStory(e)
    if not outline then return end
    local lines = Text.Narrative.Write({ outline })
    return lines[1], sources
end

local function FromStartingStop(e, stop)
    for _, road in ipairs(e.roadArrivals or {}) do
        local from, to = road.origin, road.arrival
        if road.firstArrival and not (road.custom or road.inserted or road.fought or road.leftCombat)
            and from.name and from.name ~= "" and to.name and to.name ~= "" and to.name ~= from.name
            and from.mapID == stop.mapID and from.name == stop.subZone and to.name == road.subZone
            and road.from and road.from >= math.max(e.from, stop.from) and road.from <= stop.to + ns.Journey.T.roadSampleGap
            and road.t > road.from and road.t >= stop.to then
            local words = Fmt(L["I went from %1$s to %2$s."], Text.Written(from.name), Text.Written(to.name))
            local claim = Text.Narrative.Claim("route.travelled", "recorded-road-endpoints", road.t, words, {
                { record = road, fields = { "t", "origin.name", "arrival.name" } },
            })
            return words, road, claim
        end
    end
end

local ROAD_CONTEXT = Travel.RANGE.context

local function LandmarkRoad(entry, add)
    local road, back = entry.landmarkRoad, entry.landmarkReturn
    if entry.kind ~= "day" or not road then return end
    local template = back and L["I went %1$s %2$s and back.##zone"] or L["I went %1$s %2$s.##zone"]
    local english = template == "I went %1$s %2$s and back." or template == "I went %1$s %2$s."
    local words = Fmt(template, ns.ZoneIn(nil, Text.Written(road.origin.name), "from", english),
        ns.ZoneIn(nil, Text.Written(road.arrival.name), "to", english))
    local ending = back or road
    local sources = {
        { record = road, fields = { "from", "t", "origin", "arrival", "landmark", "continuous" } },
        back and { record = back, fields = { "from", "t", "origin", "arrival", "landmark", "continuous", "continues" } } or nil,
    }
    add(Text.Story({ id = ("landmark-road:%d:%d"):format(ending.t, ending.mapID), text = words, at = ending.t,
        mapID = ending.mapID, title = L["On the road"], priority = back and 51 or 42, interlude = true,
        records = { road, back }, claims = { Text.Narrative.Claim("route.travelled",
            back and "recorded-landmark-return" or "recorded-landmark-road", ending.t, words, sources) } }))
    return true
end

local function RoadZone(seg)
    return seg and seg.kind == "road" and seg.mapID and (ns.ZoneOf(seg.mapID) or seg.mapID)
end

local function Adjoining(first, second)
    return first.to <= second.from and second.from - first.to <= ns.Journey.T.roadSampleGap
end

local function FightBetween(entry, from, to)
    for _, mark in ipairs(entry.fights or {}) do
        if from <= mark.t and mark.t < to then return true end
    end
end

-- Some retained roads have zone observations without named arrivals. Only
-- join a detour across two adjoining boundaries, with its return observed.
local function RecordedDetour(entry, journey)
    local first, away
    for _, segment in ipairs(ns.Journey.All(journey)) do
        if segment.from >= entry.to then break end
        local homeZone, awayZone, current = RoadZone(first), RoadZone(away), RoadZone(segment)
        if current and current == homeZone and awayZone and awayZone ~= current and first.from >= entry.from
            and away.to - away.from >= 60 and segment.from - first.from >= ROAD_CONTEXT
            and Adjoining(first, away) and Adjoining(away, segment)
            and not FightBetween(entry, away.from, segment.from) then
            local home, other = Text.MapName(current), Text.MapName(awayZone)
            if home and other then return first, away, segment, home, other end
        end
        first, away = away, segment
    end
end

local function RecordedRoadReading(entry, journey, add)
    if not journey or entry.kind ~= "day" or #(entry.travels or {}) > 0 then return end
    local arrivals = entry.roadArrivals or {}
    if #arrivals > 0 then
        if not entry.landmarkReturn then return end
        for _, road in ipairs(arrivals) do
            if road.origin.mapID ~= road.arrival.mapID then return end
        end
        return LandmarkRoad(entry, add)
    end
    local first, away, back, home, other = RecordedDetour(entry, journey)
    if back then
        local template = L["I took the road %1$s %2$s and back.##zone"]
        local english = template == "I took the road %1$s %2$s and back."
        local words = Fmt(template, ns.ZoneIn(RoadZone(first), Text.Written(home), "from", english),
            ns.ZoneIn(RoadZone(away), Text.Written(other), "into", english))
        local records, sources = { first, away, back }, {}
        for i, record in ipairs(records) do sources[i] = { record = record, fields = { "kind", "mapID", "from", "to" } } end
        add(Text.Story({ id = ("zone-detour:%d:%d"):format(back.from, back.mapID), text = words, at = back.from,
            title = L["On the road"], priority = 51, interlude = true,
            evidence = records, claims = { Text.Narrative.Claim("route.travelled", "recorded-zone-detour", back.from, words,
                sources, { fromMap = first.mapID, toMap = away.mapID }) } }))
    elseif entry.landmarkReturn then
        LandmarkRoad(entry, add)
    elseif #(entry.stops or {}) == 0 and #(entry.partyJoins or {}) == 0 and #(entry.company or {}) == 0 then
        if LandmarkRoad(entry, add) then return end
        local road = entry.longestRoad and entry.longestRoad.seg
        local zone = RoadZone(road)
        local name = zone and Text.MapName(zone)
        if name and road.from >= entry.from and math.min(road.to, entry.to) - road.from >= ROAD_CONTEXT then
            local template = L["I took the road %s.##through zone"]
            local words = Fmt(template, ns.ZoneIn(zone, Text.Written(name), "through", template == "I took the road %s."))
            add(Text.Story({ id = ("recorded-road:%d:%d"):format(road.from, road.mapID), text = words, at = road.from,
                title = L["On the road"], priority = 42, evidence = { road },
                claims = { Text.Narrative.Claim("route.travelled", "recorded-road-zone", road.from, words,
                    { { record = road, fields = { "kind", "mapID", "from", "to" } } }, { map = zone }) } }))
        end
    end
end

Text.RegisterLines("travel", { at = 80, lines = Lines, activityOpening = ActivityOpening, fromStartingStop = FromStartingStop,
    origin = function(e) return e.travels and e.travels[1] end,
    episodes = function(e, journey, add)
    local fights = journey and ns.CombatStories.List(journey) or e.combatEncounters
    for _, rec in ipairs(e.travels or {}) do
        if rec.died and not (rec.custom or rec.inserted or rec.customOf) then
            local fight = e.kind == "day" and rec.t == rec.combatEnded
                and ns.CombatStories.MatchFatalSpan(fights, rec.combatStarted, rec.combatEnded, rec.combatMapID)
            local returnWords = type(rec.returned) == "number" and rec.returned > rec.t
                and L["I went back to the area later."] or nil
            add({ outline = { { write = function() return FatalDetails(rec) end } }, at = rec.t,
                title = Travel.Label(rec), records = { rec },
                priority = 28, automatic = false, detail = true, detailCoveredBy = fight, detailRemainder = returnWords })
        end
    end
    local rec = e.travels and e.travels[1]
    if not rec then return RecordedRoadReading(e, journey, add) end
    if e.landmarkReturn and not e.travelPriority and (rec == e.landmarkRoad or rec == e.landmarkReturn) then
        return LandmarkRoad(e, add)
    end
    if rec.custom or rec.inserted or rec.customOf then return end
    local outline, sources = RoadStory(e)
    if not outline then return end
    local records = { rec }
    if e.travelCloseCall then records[#records + 1] = e.travelCloseCall end
    if e.travelAid then records[#records + 1] = e.travelAid.row end
    local priority = e.travelPriority or Travel.StoryPriority(journey, rec, e.travelCloseCall)
    local arrival = rec.arrival and { mapID = rec.arrival.mapID, name = rec.arrival.name, t = rec.t }
    add({ outline = outline, at = rec.t, title = ChapterTitle(rec, e.travelEarlier), records = records,
        priority = priority or 28, automatic = priority ~= nil, arrival = arrival, sources = sources,
        followsStory = rec.encounter and ("fight:" .. rec.encounter) })
end })
