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
    if not rec or rec.custom or rec.inserted or rec.customOf then return end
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
