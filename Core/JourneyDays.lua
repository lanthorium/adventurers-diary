-- Dates organize the retained journey. Chapters follow its pursuits,
-- and keep the dated stretches that can lead back to the evidence.
local _, ns = ...
local Journey, Recap = ns.Journey, ns.JourneyRecap
local Days = {}
ns.JourneyDays = Days
local LocalTime = time or os.time
local EMPTY_ROUTE = {}

local function Ref(kind, id)
    if ns.JourneyID(id) then return ("%s:%.0f"):format(kind, id) end
end

local function CanSaveRefs(j, ctx)
    return ns.NewJourneyID and not ns.dbReadOnly and not j.test and ctx.me and Journey.For(ctx.me) == j
end

local function Midnight(clock, days)
    return LocalTime({ year = clock.year, month = clock.month, day = clock.day + (days or 0), hour = 0 })
end

local function DateAt(at)
    local clock = date("*t", at)
    if not clock then return nil end
    if clock.hour < Recap.DAY_TURNS then
        -- Take yesterday's date from noon so a change of clocks does not
        -- move a morning outing two days back or leave it on today's page.
        clock.hour, clock.min, clock.sec, clock.isdst = 12, 0, 0, nil
        local noon = LocalTime(clock)
        clock = noon and date("*t", noon - ns.DAY) or clock
    end
    return Midnight(clock)
end

local function SittingAt(sittings, at)
    local first, last = 1, #sittings
    while first <= last do
        local middle = math.floor((first + last) / 2)
        local sitting = sittings[middle]
        if at < sitting.from then
            last = middle - 1
        elseif at > sitting.to then
            first = middle + 1
        else
            return sitting
        end
    end
    -- Observations between two sittings share only that gap. Keeping one
    -- extra outing for the whole day could overlap the recorded sittings.
    return nil, last
end

function Days.HasCards(j)
    return Recap.VisitCards(j, function(rec, spec, _, at, context)
        return type(at) == "number" and (not context or spec.readingAnchor and spec.readingAnchor(rec))
    end, true)
end

local function CardPassage(record, spec, authored)
    local card = spec and spec.passage and spec.passage(record, authored)
    if card then card.t, card.mapID, card.authored, card.record = record.t, record.mapID, authored, record end
    return card
end

local function First(a, b)
    if not a then return b end
    if b.t ~= a.t then return b.t < a.t and b or a end
    if b.kind ~= a.kind then return b.kind < a.kind and b or a end
    if (b.name or "") ~= (a.name or "") then return (b.name or "") < (a.name or "") and b or a end
    if (b.mapID or 0) < (a.mapID or 0) then return b end
    return a
end

local function Remember(place, at, fact)
    place.at = math.min(place.at or at, at)
    if not fact then return end
    local previous = place.fact
    if fact.kind == "level" then
        if not previous or previous.kind ~= "level" or fact.level > previous.level then place.fact = fact end
    elseif not previous or previous.kind ~= "level" then
        place.fact = First(previous, fact)
    end
end

local function Place(outing, at, zone, subZone, fact, settled)
    if not zone then return end
    local place = outing.observed[zone]
    if not place then
        place = {}
        outing.observed[zone] = place
    end
    Remember(place, at, fact)
    if settled then place.settledAt = math.min(place.settledAt or at, at) end
    if subZone and subZone ~= "" and subZone ~= ns.MapName(zone) then
        place.subZones = place.subZones or {}
        local named = place.subZones[subZone] or {}
        place.subZones[subZone] = named
        Remember(named, at, fact)
    end
end

local function Alias(outing, id, at)
    if not ns.JourneyID(id) then return end
    outing.aliases = outing.aliases or {}
    outing.aliases[id] = at
    if not outing.aliasID or id < outing.aliasID then outing.aliasID = id end
end

local function Reach(outing, at, fact, reached)
    if reached and at >= (outing.reachedAt or 0) then
        outing.reached, outing.level, outing.reachedAt = reached, fact.level, at
    end
end

local function AppendChronicle(outing, fact)
    outing.chronicle = outing.chronicle or {}
    outing.chronicle[#outing.chronicle + 1] = fact
end

-- Work confirms a new chapter. The route can place its opening earlier,
-- provided it records an arrival from a known zone. The preceding work
-- can have finished before passing through the place that led here.
local function ChapterArrival(base, start, previous, first)
    local priorFocus, toZone = previous.first.zone, first.zone
    if first.kind ~= "quest" or not (priorFocus and toZone) or priorFocus == toZone then return end
    local route = base.route or {}
    for i = #route, 2, -1 do
        local place = route[i]
        if place.at <= first.at then
            local prior = route[i - 1]
            if place.at <= start or place.zone ~= toZone or not prior.zone then return end
            for _, signal in pairs(previous.evidence) do
                if signal.base == base and signal.at >= place.at then return end
            end
            return { at = place.at, workAt = first.at, to = route[i + 1] and route[i + 1].at or base.to,
                from = math.max(start, prior.at), fromZone = prior.zone, toZone = toZone }
        end
    end
end

local function OutdoorAt(base, from, to)
    local first, at
    for _, event in ipairs(base.events) do
        if event.outdoor and event.at < to and event.to > from then
            local observed = math.max(event.at, from)
            if not at or observed < at then first, at = event, observed end
        end
    end
    return first, at
end

local function InstanceExit(visit)
    local last = visit.spans and visit.spans[#visit.spans]
    if last then return last.to end
    return visit.endedAt
end

-- A route can put outdoor play on either side of a dungeon even when it
-- contains no quest or other pursuit signal of its own.
local function BoundDungeons(base, starts)
    local bounded = {}
    for i, start in ipairs(starts) do
        local pursuit, nextStart = start.period and start.period.first, starts[i + 1]
        local dungeon = pursuit and pursuit.kind == "instance" and pursuit.decisive and pursuit
        local run = dungeon and dungeon.base == base and dungeon
        local limit = nextStart and nextStart.at or base.to
        if run and start.at < run.at then
            local outdoor = OutdoorAt(base, start.at, run.at)
            if outdoor then
                bounded[#bounded + 1] = { at = start.at, outdoor = outdoor }
                start.at = run.at
            end
        elseif dungeon and not run then
            local outdoor = OutdoorAt(base, start.at, limit)
            if outdoor then start.period, start.outdoor = nil, outdoor end
        end
        bounded[#bounded + 1] = start
        if run and run.ends and run.ends > start.at and run.ends < limit then
            local outdoor, at = OutdoorAt(base, run.ends, limit)
            if outdoor then
                local nextPursuit = nextStart and nextStart.period and nextStart.period.first
                if nextPursuit and nextPursuit.zone == outdoor.zone and not nextStart.arrival then
                    nextStart.at = at
                else
                    bounded[#bounded + 1] = { at = at, outdoor = outdoor }
                end
            end
        end
    end
    return bounded
end

-- Partition the recorded stretches at confirmed transitions. Inferred
-- chapters share one record across dates, with a local slice for each day.
local function GroupChapters(bases, periods, readRef, allocate, checkpoint)
    local ranges, periodIndex = {}, 1
    for _, base in ipairs(bases) do
        while periods[periodIndex] and periods[periodIndex].tail.base.order < base.order do
            periodIndex = periodIndex + 1
        end
        local period = periods[periodIndex]
        if period and period.first.base.order > base.order then period = nil end
        local starts = { { at = base.from, period = period } }
        if period and period.first.kind == "world-event" and period.first.base == base and period.first.at > base.from then
            starts[1].period = nil
            starts[2] = { at = period.first.at, period = period }
        end
        while period and periods[periodIndex + 1] and periods[periodIndex + 1].first.base == base do
            local previous = period
            periodIndex = periodIndex + 1
            period = periods[periodIndex]
            local arrival = ChapterArrival(base, starts[#starts].at, previous, period.first)
            local start = { at = arrival and arrival.at or period.first.at, period = period, arrival = arrival }
            if start.at == starts[#starts].at then starts[#starts] = start
            else starts[#starts + 1] = start end
        end
        local entry = base.entry
        starts = BoundDungeons(base, starts)
        for i, start in ipairs(starts) do
            local period = start.period
            local from, to = start.at, starts[i + 1] and starts[i + 1].at or base.to
            local outing = period and period.outing
            if not outing then
                local ref = i == 1 and base.ref or nil
                if not ref and period then ref = allocate(period.first.source) or period.first.chronicleRef end
                local outdoor = start.outdoor
                if not ref and outdoor then ref = allocate(outdoor.source) end
                outing = { from = from, to = to, sitting = base.sitting, ref = ref, observed = {},
                    focusZone = period and period.first.zone or outdoor and outdoor.zone,
                    focusName = period and period.first.name,
                    focusKind = period and period.first.kind,
                    focusTopic = period and period.first.topic,
                    focusPlace = period and period.first.place,
                    focusGathering = period and period.first.gathering,
                    focusSource = period and period.first.source or outdoor and outdoor.source,
                    chapterArrival = start.arrival, ranges = {} }
                if period then period.outing = outing end
            end
            local slice = entry.chapterDates[outing]
            if not slice then
                slice = { from = from, to = to, observed = {}, ranges = {} }
                if period and period.gatheringDates then slice.gatheringFocus = period.gatheringDates[entry] end
                entry.chapterDates[outing] = slice
                entry.outings[#entry.outings + 1] = outing
                outing.multiDate = outing.day ~= nil
                outing.day = outing.day or entry.day
            end
            outing.to, slice.to = math.max(outing.to, to), math.max(slice.to, to)
            local range = { from = from, to = to, entry = entry, outing = outing, sitting = base.sitting,
                ref = base.ref, legacyFrom = base.from }
            outing.ranges[#outing.ranges + 1] = range
            slice.ranges[#slice.ranges + 1] = range
            ranges[#ranges + 1] = range
            if i == 1 and base.ref then
                Alias(outing, tonumber(base.ref:match("^e:(%d+)$")), from)
            end
            for _, event in ipairs(base.events) do
                if checkpoint then checkpoint() end
                if event.at < to and event.to > from then
                    local at = math.max(event.at, from)
                    local fact = event.at >= from and event.fact or nil
                    local settled = fact or event.chronicle or (event.stop and math.min(to, event.to) - at >= 120)
                    Place(outing, at, event.zone, event.subZone, fact, settled)
                    Place(slice, at, event.zone, event.subZone, fact, settled)
                    if event.at >= from then
                        local work, gathering = event.pursuit, slice.gatheringFocus
                        if gathering and work and work.linkedLocalHandIn and work.topic
                            and (work.zone == gathering.zone
                                or not work.zone and work.area == ns.MapName(gathering.zone))
                            and (not slice.questHeading or at < slice.questHeading.at) then
                            slice.questHeading = work
                        end
                        Reach(outing, at, fact, event.reached)
                        Reach(slice, at, fact, event.reached)
                        if event.source then Alias(outing, readRef(event.source), at) end
                        if event.readingAnchor then Alias(outing, event.readingAnchor, at) end
                        if event.chronicle then AppendChronicle(outing, event.chronicle) end
                    end
                end
            end
        end
        base.events, base.route = nil, nil
    end
    return ranges
end

-- The kill itself belongs to the credited actor, not the nearby witness
-- copies. The session kept the user's position, not where someone else died.
local function EachCompanionMoment(session, visit)
    local participants = session.participants or {}
    for _, death in ipairs(session.deathLog or {}) do
        if death.guid ~= session.me and participants[death.guid] then visit("death", death.guid, death) end
    end
    for guid, participant in pairs(participants) do
        for _, rare in ipairs(participant.rares or {}) do
            if rare.actorGUID == guid and type(rare.name) == "string" and rare.name ~= "" then visit("rare", guid, rare) end
        end
    end
end

-- Dates and place evidence are cheap to build for the whole book. The
-- prose, plates and outings are gathered only for a day someone opens.
function Days.Build(j, ctx, recap)
    j = j or EMPTY_ROUTE
    local checkpoint = ctx.checkpoint
    local entries, byDate, bySitting, bases, signals, starts = {}, {}, {}, {}, {}, {}
    local facts = {}
    local prefixes = { route = "r", level = "r", mark = "r", card = "r", visit = "v", match = "m",
        note = "n", session = "s", ["own-death"] = "d" }
    local sittings = ns.Sittings.List(j)
    local sittingDates, zones = {}, {}
    local loose = type(j.looseEntryRefs) == "table" and j.looseEntryRefs or {}
    local saveRefs = CanSaveRefs(j, ctx)
    local function ReadRef(source)
        -- Foreground reading can initialize the shared table during a slice.
        if checkpoint and type(j.looseEntryRefs) == "table" then loose = j.looseEntryRefs end
        return loose[source]
    end
    local function Allocate(source)
        if not source then return end
        local ref = Ref("e", ReadRef(source))
        if ref or not saveRefs then return ref end
        local id = ns.NewJourneyID()
        if id then
            j.looseEntryRefs, loose[source] = loose, id
            return Ref("e", id)
        end
    end
    local function DateEntry(day)
        local entry = byDate[day]
        if not entry then
            entry = { kind = "day", day = day, known = true, outings = {}, chapterDates = {}, observed = {},
                owner = ctx.me, book = ns.db, wipeGeneration = ns.wipeGeneration }
            entries[#entries + 1], byDate[day] = entry, entry
        end
        return entry
    end
    local function Observe(at, mapID, last, subZone, fact, reached, source, chronicle, pursuit, factRef)
        if checkpoint then checkpoint() end
        if type(at) ~= "number" or at > ctx.now then return end
        local sitting, gap = SittingAt(sittings, at)
        local day
        if sitting then
            day = sittingDates[sitting] or DateAt(sitting.from)
            sittingDates[sitting] = day
        else
            day = DateAt(at)
        end
        if not day then return end
        local entry = DateEntry(day)
        local outing = sitting and bySitting[sitting] or nil
        if not sitting and entry.other then outing = entry.other[gap] end
        if not outing then
            outing = { from = sitting and sitting.from or at, to = at + 1, sitting = sitting, entry = entry, events = {} }
            bases[#bases + 1] = outing
            if sitting then
                bySitting[sitting] = outing
            else
                entry.other = entry.other or {}
                entry.other[gap] = outing
            end
        end
        outing.from = math.min(outing.from, at)
        outing.to = math.max(outing.to, (last or at) + 1)
        if source then
            local kind, id = source:match("^([%a%-]+):(%d+)$")
            local ref = factRef or prefixes[kind] and (prefixes[kind] .. ":" .. id)
            if ref then
                if facts[ref] == nil then facts[ref] = at
                elseif facts[ref] ~= at then facts[ref] = false end
            end
            Alias(outing, ReadRef(source), at)
            if not (sitting and sitting.entryID) and (not outing.anchorAt or at < outing.anchorAt
                or (at == outing.anchorAt and source < outing.anchor)) then
                outing.anchor, outing.anchorAt = source, at
            end
        end
        entry.from = math.min(entry.from or outing.from, outing.from)
        entry.to = math.max(entry.to or outing.to, outing.to)
        local zone
        if mapID then
            zone = zones[mapID] or ns.ZoneOf(mapID)
            if zone then zones[mapID] = zone end
        end
        -- Route intervals hand their endpoint to the next place observation.
        outing.events[#outing.events + 1] = { at = at, to = math.max(last or at, at + 1), zone = zone,
            subZone = subZone, fact = fact, reached = reached, source = source, chronicle = chronicle }
        if zone then
            if not entry.preview or at < entry.preview.at then
                entry.preview = { at = at, mapID = zone, subZone = subZone }
            end
            entry.observed[zone] = true
        end
        Reach(entry, at, fact, reached)
        if chronicle then
            AppendChronicle(entry, chronicle)
            outing.chronicleRef = outing.chronicleRef or chronicle.id
        end
        if pursuit and pursuit.id and (zone or pursuit.key or pursuit.area or pursuit.arc) then
            pursuit.at, pursuit.zone, pursuit.source, pursuit.base = at, zone, source, outing
            pursuit.place = subZone
            pursuit.area = pursuit.area or (pursuit.kind == "quest" and zone and ns.MapName(zone))
            pursuit.key = pursuit.key or (pursuit.kind .. ":" .. (zone or pursuit.area or pursuit.arc))
            pursuit.order = pursuit.accepted and 1 or pursuit.progress and 2 or 3
            outing.events[#outing.events].pursuit = pursuit
            if pursuit.accepted then
                starts[pursuit.id .. ":" .. tostring(pursuit.cycle)] = pursuit
            else
                signals[#signals + 1] = pursuit
            end
        end
        return outing
    end

    local function Route(base, at, outdoor)
        if not base then return end
        local event = base.events[#base.events]
        local zone = outdoor and event.zone or nil
        if zone then event.outdoor = true end
        local route = base.route or {}
        local last = route[#route]
        if not last or zone ~= last.zone then
            route[#route + 1] = { at = at, zone = zone }
            base.route = route
        end
    end
    for _, seg in ipairs(Journey.All(j)) do
        if seg.kind == "flight" or seg.kind == "boat" then
            Route(Observe(seg.from, seg.mapID1, seg.to, nil, nil, nil, Ref("route", seg.diaryRecordID)), seg.from, true)
            Route(Observe(seg.to, seg.mapID2, nil, nil, nil, nil, Ref("arrival", seg.diaryRecordID)), seg.to, true)
        else
            local base = Observe(seg.from, seg.mapID, seg.to, seg.subZone, nil, nil, Ref("route", seg.diaryRecordID))
            if base and seg.kind == "stop" then base.events[#base.events].stop = true end
            local land = seg.kind == "road" or seg.kind == "stop"
            Route(base, seg.from, land)
        end
    end
    for level, pin in pairs(j.levels or {}) do
        Observe(pin.at, pin.mapID, nil, pin.subZone,
            { kind = "level", level = level, t = pin.at, mapID = pin.mapID, subZone = pin.subZone }, pin, Ref("level", pin.diaryRecordID))
    end
    for _, mark in ipairs(j.marks or {}) do
        if mark.kind == "fight" then
            local pursuit = { kind = "world-pvp", id = mark.diaryRecordID or mark.t }
            Observe(mark.t, mark.mapID, nil, nil, nil, nil, Ref("mark", mark.diaryRecordID), nil, pursuit)
        end
    end
    for _, note in ipairs(ctx.notes or {}) do Observe(note.time, note.mapID, nil, nil, nil, nil, Ref("note", note.id)) end
    for _, visit in ipairs(ctx.visits or {}) do
        local worthy = Recap.RunWorthy(visit)
        local pursuit
        if visit.id and worthy then
            local dungeon = visit.instanceType == "party" or visit.instanceType == "raid"
            pursuit = { kind = "instance", key = "instance:" .. tostring(visit.instanceID or visit.id), id = visit.id,
                name = visit.name, progress = true, decisive = dungeon,
                ends = dungeon and InstanceExit(visit) or nil }
        end
        Observe(visit.startedAt, nil, nil, nil, nil, nil, Ref("visit", visit.id), nil, pursuit)
    end
    for _, match in ipairs(ctx.me and ns.Matches.All(ctx.me) or {}) do
        if match.id and type(match.startedAt) == "number" and type(match.endedAt) == "number" then
            local pursuit = { kind = "battleground", key = "battleground", id = match.id, progress = true,
                seconds = math.max(0, match.endedAt - match.startedAt) }
            Observe(match.startedAt, nil, nil, nil, nil, nil, Ref("match", match.id), nil, pursuit)
        end
    end
    for _, session in ipairs(ctx.sessions or {}) do
        local source = Ref("session", session.id)
        Observe(session.startedAt, nil, nil, nil, nil, nil, source)
        EachCompanionMoment(session, function(_, _, record)
            local anchor = source and (source .. ":companion:" .. tostring(record.time))
            Observe(record.time, nil, nil, nil, nil, nil, anchor)
        end)
    end
    Recap.VisitCards(j, function(rec, spec, authored, at, context)
        local source = rec.customOf or rec
        local passage = not context and CardPassage(rec, spec, authored) or nil
        if passage then passage.t = at end
        local pursuit = not authored and spec and spec.chapterEvidence and spec.chapterEvidence(rec, j)
        if not context or (pursuit and rec.mapID) or (spec.readingAnchor and spec.readingAnchor(rec)) then
            Observe(at, rec.mapID, nil, rec.subZone, passage, nil, Ref("card", source.diaryRecordID), nil, pursuit)
        end
    end, true, nil, nil, checkpoint)
    if not j.test then
        if ns.ReadingSources then
            ns.ReadingSources.VisitAnchors(ctx.me, ctx.now, function(at, mapID, subZone, entryID)
                local base = Observe(at, mapID, nil, subZone)
                if base and entryID then
                    Alias(base, entryID, at)
                    base.events[#base.events].readingAnchor = entryID
                end
            end)
        end
        for _, death in ipairs(ns.Journey.DeathHistory and ns.Journey.DeathHistory(ctx.me) or {}) do
            Observe(death.t, death.mapID, nil, death.subZone, nil, nil, "own-death:" .. death.id)
        end
        for _, note in ipairs(ns.JournalMemories and ns.JournalMemories.EncounterNotes(ctx.me) or {}) do
            Observe(note.at, note.mapID, nil, nil, nil, nil, "encounter-note:" .. note.ref, nil, nil,
                ns.History.Ref(note, "encounterNotes"))
        end
    end
    local history = not j.test and ns.ChronicleBridge and ns.ChronicleBridge.History(ctx.me)
    if history then
        local arcs = {}
        local function QuestArc(id)
            local arc = arcs[id]
            if arc == nil then
                arc = ns.ChronicleBridge.Quest(ctx.me, id)
                arcs[id] = arc or false
            end
            if arc and arc.chapterID and arc.step then return arc.chapterID, arc.step end
        end
        for _, signal in ipairs(signals) do
            if signal.kind == "quest" then signal.arc, signal.step = QuestArc(signal.id) end
        end
        for _, fact in ipairs(history.dated or {}) do
            local pursuit
            if fact.kind == "quest" then
                local arc, step = QuestArc(fact.questID)
                pursuit = { kind = "quest", id = fact.questID, handIn = true, arc = arc, step = step,
                    area = fact.zone, name = fact.zone, topic = fact.title, chronicleRef = fact.id }
            end
            Observe(fact.t, fact.mapID, nil, fact.subZone, nil, nil, nil, fact, pursuit)
        end
    end
    -- Sealed readings stay reachable after a capture buffer ages out.
    -- Their dates and anchors carry no new gameplay observations.
    for key in pairs(ns.PublishedBook.Editions(ctx.me) or {}) do
        local edition = ns.PublishedBook.Get(ctx.me, key)
        if edition then
            for i, part in ipairs(edition.parts) do
                local base = Observe(part.from, nil, part.to - 1)
                if base and i == 1 then
                    local id = tonumber(key:match("^e:(%d+)$"))
                    if id then Alias(base, id, part.from) end
                    base.publishedRef = base.publishedRef or key
                end
            end
        end
    end
    table.sort(bases, function(a, b) return a.from < b.from end)
    for i, base in ipairs(bases) do
        if checkpoint then checkpoint() end
        base.order = i
        base.ref = Ref("e", base.sitting and base.sitting.entryID or base.aliasID)
            or Allocate(base.anchor) or base.chronicleRef or base.publishedRef
    end
    local accepted = {}
    for _, signal in ipairs(signals) do
        if checkpoint then checkpoint() end
        local opening = signal.cycle and starts[signal.id .. ":" .. signal.cycle]
        if opening and opening.key == signal.key and opening.at <= signal.at
            and (opening.base == signal.base or signal.at - opening.at <= ns.DAY) then
            signal.opening = opening
            if not opening.seed then
                opening.seed = true
                accepted[#accepted + 1] = opening
            end
        end
    end
    for _, opening in ipairs(accepted) do signals[#signals + 1] = opening end
    local ranges = GroupChapters(bases, ns.ChapterPeriods.Find(signals, checkpoint), ReadRef, Allocate, checkpoint)
    for _, entry in ipairs(entries) do entry.other = nil end
    -- The diary date still follows the opening sitting. A crossed civil
    -- date has a link to that account, including before the diary's 5am turn.
    for _, range in ipairs(ranges) do
        if checkpoint then checkpoint() end
        local sitting = range.sitting
        if sitting then
            local first, outing = range.entry.day, range.outing
            local last = math.min(range.to - 1, sitting.to, ctx.now)
            local clock = date("*t", range.from)
            local day = clock and Midnight(clock, 1)
            while day and day <= last do
                local entry = DateEntry(day)
                if not entry.chapterDates[outing] then
                    entry.continuations = entry.continuations or {}
                    entry.continuations[#entry.continuations + 1] = { day = first, from = range.from, ref = outing.ref }
                end
                local current = date("*t", day)
                day = current and Midnight(current, 1)
            end
        end
    end
    if ns.JournalMemories then
        for _, day in ipairs(ns.JournalMemories.Dates(ctx.me)) do
            DateEntry(day)
        end
    end
    table.sort(entries, function(a, b) return a.day < b.day end)
    local maps, byOuting, byLegacy = {}, {}, {}
    local function IndexRef(ref, destination)
        if not ref then return end
        local previous = byOuting[ref]
        if previous == nil then byOuting[ref] = destination
        elseif previous and previous.outing ~= destination.outing then byOuting[ref] = false end
    end
    for i, entry in ipairs(entries) do
        if checkpoint then checkpoint() end
        entry.index = i
        entry.from, entry.to = entry.from or entry.day, entry.to or entry.day
        for k, outing in ipairs(entry.outings) do
            local destination = { entry = entry, index = k, outing = outing }
            local slice = entry.chapterDates[outing]
            slice.index, slice.ref = k, outing.ref
            slice.aliases = outing.aliases
            slice.owner, slice.book, slice.wipeGeneration = ctx.me, ns.db, ns.wipeGeneration
            outing.owner, outing.book, outing.wipeGeneration = ctx.me, ns.db, ns.wipeGeneration
            IndexRef(outing.ref, destination)
            for id in pairs(outing.aliases or {}) do IndexRef(Ref("e", id), destination) end
            for _, fact in ipairs(outing.chronicle or {}) do IndexRef(fact.id, destination) end
        end
        for mapID in pairs(entry.observed) do
            if not maps[mapID] then maps[mapID] = {} end
            table.insert(maps[mapID], entry)
        end
    end
    local bySittingRange, byGapRange = {}, {}
    for _, range in ipairs(ranges) do
        if checkpoint then checkpoint() end
        local container = range.sitting and bySittingRange or byGapRange
        local key = range.sitting or range.entry.day
        if not container[key] then container[key] = {} end
        table.insert(container[key], range)
        if range.ref then
            if not byLegacy[range.ref] then byLegacy[range.ref] = {} end
            table.insert(byLegacy[range.ref], range)
        end
    end
    return { entries = entries, zones = recap and recap.zones, dates = byDate, maps = maps, sittings = sittings, byOuting = byOuting,
        byLegacy = byLegacy, bySittingRange = bySittingRange, byGapRange = byGapRange, factTimes = facts,
        owner = ctx.me, book = ns.db, wipeGeneration = ns.wipeGeneration, chronicle = history,
        levelEvidence = ns.ChronicleBridge.LevelEvidence(ctx.me, history, ctx.now) }
end

function Days.OutingRef(outing) return outing and outing.ref end

function Days.ChapterDate(entry, outing) return entry.chapterDates and entry.chapterDates[outing] or outing end

function Days.ResolveOuting(index, ref, at)
    if not index or not index.byOuting
        or (index.book and (index.book ~= ns.db or index.wipeGeneration ~= ns.wipeGeneration)) then return end
    local destination = index.byOuting[ref]
    if not destination then return end
    if type(at) == "number" then
        local entry, k = Days.OutingAt(index, at)
        if entry and entry.outings[k] == destination.outing then return entry, k end
        for _, range in ipairs(index.byLegacy and index.byLegacy[ref] or {}) do
            if entry == range.entry and entry.outings[k] == range.outing and at >= range.from and at < range.to then
                return entry, k
            end
        end
    end
    return destination.entry, destination.index
end

function Days.DateOf(index, at)
    local sitting = SittingAt(index.sittings, at)
    return DateAt(sitting and sitting.from or at)
end

-- A long route segment must not borrow a time from another sitting.
local function RangeAt(index, at, sitting)
    local ranges = sitting and index.bySittingRange[sitting] or not sitting and index.byGapRange[DateAt(at)]
    for _, range in ipairs(ranges or {}) do
        if at >= range.from and at < range.to then return range end
    end
end

function Days.ReferenceAt(index, at)
    if index.bySittingRange and type(at) == "number" then
        local range = RangeAt(index, at, SittingAt(index.sittings, at))
        if range then return range.ref or range.outing.ref end
    end
end

function Days.OutingAt(index, at)
    local sitting = SittingAt(index.sittings, at)
    if not index.bySittingRange then
        local entry = index.dates[DateAt(sitting and sitting.from or at)]
        for k, outing in ipairs(entry and entry.outings or {}) do
            if outing.sitting == sitting and at >= outing.from and at < outing.to then return entry, k end
        end
        return
    end
    local range = RangeAt(index, at, sitting)
    if range then return range.entry, range.entry.chapterDates[range.outing].index end
end

local function Observed(outing, mapID, subZone)
    local place = outing.observed[mapID]
    if not subZone then return place end
    return place and place.subZones and place.subZones[subZone]
end

function Days.PlaceAt(outing, mapID, subZone)
    local place = Observed(outing, mapID, subZone)
    return place and (place.fact and place.fact.t or place.at)
end

function Days.SettledPlaceAt(outing, mapID)
    local place = Observed(outing, mapID)
    return place and place.settledAt
end

function Days.VisitAt(entry, mapID, from, subZone)
    for k, outing in ipairs(entry.outings) do
        local slice = Days.ChapterDate(entry, outing)
        if (slice.from == from or outing.from == from) and Observed(slice, mapID, subZone) then return k end
    end
end

-- Prefer a recorded match to the named spot when the current passage has
-- one. Otherwise the most recent outing shown on this zone map is enough.
function Days.Previous(index, mapID, before, subZone)
    local visits = index.maps[mapID] or {}
    local fallback, piece, fact, at
    for i = #visits, 1, -1 do
        local entry = visits[i]
        if entry.day < before then
            for k = #entry.outings, 1, -1 do
                local outing = Days.ChapterDate(entry, entry.outings[k])
                local place = Observed(outing, mapID, subZone)
                if place then return entry, k, place.fact, subZone, Days.PlaceAt(outing, mapID, subZone) end
                local zone = Observed(outing, mapID)
                if zone and not fallback then fallback, piece, fact, at = entry, k, zone.fact, Days.PlaceAt(outing, mapID) end
            end
        end
    end
    return fallback, piece, fact, nil, at
end

local function InOuting(e, at)
    return type(at) == "number" and at >= e.from and at < e.to
end

local function ReunionIn(piece, phase)
    local recall = piece.reunionRecall
    if recall and InOuting(phase, recall.at) then phase.reunionRecall = recall end
end

-- A named party join also survives when no Together session was opened.
-- Only the join itself is dated, so it never supplies company to another outing.
local function PartyJoins(e, ctx)
    if not ctx.partyJoins then
        local joins = {}
        for guid, rows in pairs(ctx.interactions or {}) do
            for _, row in ipairs(rows) do
                if ctx.me and row.me == ctx.me and row.type == "group_join" and type(row.time) == "number"
                    and not (row.context and row.context.raid) then
                    joins[#joins + 1] = { guid = guid, t = row.time, row = row }
                end
            end
        end
        table.sort(joins, function(a, b)
            if a.t ~= b.t then return a.t < b.t end
            return a.guid < b.guid
        end)
        ctx.partyJoins = joins
    end
    local joins, seen = {}, {}
    for _, join in ipairs(ctx.partyJoins) do
        if join.t >= e.to then break end
        if join.t >= e.from and not seen[join.guid] then
            joins[#joins + 1], seen[join.guid] = join, true
        end
    end
    e.partyJoins = joins
end

local function PartyMoments(e, session)
    for _, quest in ipairs(session.questTurnIns or {}) do
        if InOuting(e, quest.t) then e.partyTurnIns[#e.partyTurnIns + 1] = quest end
    end
    EachCompanionMoment(session, function(kind, guid, record)
        if InOuting(e, record.time) then
            e.companionMoments[#e.companionMoments + 1] = { kind = kind, guid = guid, rec = record }
        end
    end)
end

local function People(e, ctx)
    e.partyTurnIns, e.companionMoments = {}, {}
    PartyJoins(e, ctx)
    for _, session in ipairs(ctx.sessions or {}) do
        if session.startedAt < e.to then PartyMoments(e, session) end
    end
    table.sort(e.companionMoments, function(a, b)
        if a.rec.time ~= b.rec.time then return a.rec.time < b.rec.time end
        if a.guid ~= b.guid then return a.guid < b.guid end
        return a.kind < b.kind
    end)
end

local function ReadingPlace(slice)
    local zone, first, firstAt, settled
    for mapID, place in pairs(slice.observed) do
        local at, isSettled = place.settledAt or place.at, place.settledAt ~= nil
        if not first or (isSettled and not settled)
            or (isSettled == settled and (at < firstAt or (at == firstAt and mapID < zone))) then
            zone, first, firstAt, settled = mapID, place, at, isSettled
        end
    end
    local name, namedAt
    for subZone, place in pairs(first and first.subZones or {}) do
        local at = settled and place.settledAt or not settled and place.at
        if at and (not namedAt or at < namedAt or (at == namedAt and subZone < name)) then
            name, namedAt = subZone, at
        end
    end
    return zone, name
end

local function Finish(e, ctx, meta)
    e.kind, e.known, e.at = "day", true, meta.from
    e.level = meta.level
    e.reached = meta.reached
    People(e, ctx)
    e.runs = Recap.Runs(ctx, e.from, e.to)
    local runPages = Recap.Runs(ctx, e.from, e.to, true)
    if #runPages > #e.runs then e.runPages = runPages end
    e.attempts = {}
    for _, visit in ipairs(ctx.visits or {}) do
        local at = visit.startedAt or 0
        if at >= e.from and at < e.to and not Recap.RunWorthy(visit) and ns.Instances.Substantive(visit, ctx.now) then
            e.attempts[#e.attempts + 1] = visit
        end
    end
    table.sort(e.attempts, function(a, b) return a.startedAt < b.startedAt end)
    e.battlegrounds = ctx.me and ns.Matches.Between(ctx.me, e.from, e.to, true) or {}
    e.faces = Recap.Faces(e, ctx)
    return e
end

-- A passage is selected from recorded facts before any prose is composed.
-- Timestamps and the map belong to the same outing, even when the record
-- has no coordinates and could never have been a map pin.
local function Crossing(j, e, ctx)
    local best
    local function Compare(guid, prior, nextZone, after, session)
        local before = prior.last
        if not (InOuting(e, after) and before < after and after - before <= 15 * 60) then return end
        local arrival = e.chapterArrival
        local entering = arrival and before >= arrival.from and before < arrival.at
            and after >= arrival.at and after < arrival.to
        if not (entering or InOuting(e, before)) then return end
        local from, to = Journey.At(j, before), Journey.At(j, after)
        if not (from and to and from.mapID and to.mapID) then return end
        local fromZone, toZone = ns.ZoneOf(from.mapID) or from.mapID, ns.ZoneOf(to.mapID) or to.mapID
        if fromZone ~= prior.mapID or toZone ~= nextZone.mapID then return end
        if entering and (fromZone ~= arrival.fromZone or toZone ~= arrival.toZone) then return end
        if (from.kind ~= "road" and from.kind ~= "stop") or (to.kind ~= "road" and to.kind ~= "stop") then return end
        if not best or before < best.t or (before == best.t and (guid < best.guid or (guid == best.guid and after < best.after))) then
            best = { kind = "crossing", guid = guid, t = before, after = after,
                fromMap = fromZone, toMap = toZone, mapID = toZone, session = session }
        end
        return true
    end

    for _, session in ipairs(ctx.sessions or {}) do
        for guid, participant in pairs(session.participants or {}) do
            if ns.Characters.FullName(guid) then
                local previous
                for _, visit in ipairs(participant.nearbyZones or {}) do
                    if previous and previous.mapID ~= visit.mapID then
                        -- The journey may take its first route sample slightly
                        -- after the first nearby observation in the new zone.
                        if not Compare(guid, previous, visit, visit.first, session) and visit.last ~= visit.first then
                            Compare(guid, previous, visit, visit.last, session)
                        end
                    end
                    previous = visit
                end
            end
        end
    end
    return best
end

local function AfterDeath(e, death)
    for _, stop in ipairs(e.stops) do
        local seg = stop.seg
        local name = seg.subZone
        if name and (name == "" or name == ns.MapName(seg.mapID)) then name = nil end
        if seg.from > death.t and seg.from - death.t <= 15 * 60
            and (seg.mapID ~= death.mapID or name) and (seg.mapID or name) then
            return { kind = "death_stop", t = death.t, mapID = death.mapID or seg.mapID,
                deathMap = death.mapID, stopMap = seg.mapID, stopName = name }
        end
    end
end

local function Visit(e)
    local visit = e.runs[1]
    local attempt = e.attempts[1]
    if not visit or (attempt and attempt.startedAt < visit.startedAt) then visit = attempt end
    if not visit then return nil end
    for _, dungeon in ipairs(e.dungeons) do
        if dungeon.visit == visit then
            return { kind = "visit", name = visit.name or dungeon.name, mapID = dungeon.seg.mapID,
                t = visit.startedAt, instanceType = visit.instanceType }
        end
    end
    return { kind = "visit", name = visit.name, t = visit.startedAt, instanceType = visit.instanceType }
end

local function SelectPassage(j, e, ctx, cards)
    for _, note in ipairs(e.notes) do
        if type(note.text) == "string" and note.text ~= "" then
            return { kind = "note", text = note.text, mapID = note.mapID, t = note.time }
        end
    end

    local authored, linked, event, detail
    for _, card in ipairs(cards) do
        if InOuting(e, card.t) then
            if card.kind == "detail" then
                if not detail then
                    detail = { kind = "detail", mapID = card.mapID }
                elseif detail.mapID ~= card.mapID then
                    detail.mapID = nil
                end
            elseif card.authored then
                authored = First(authored, card)
            else
                event = First(event, card)
                if card.kind == "death" then
                    local follow = AfterDeath(e, card)
                    if follow then linked = First(linked, follow) end
                end
            end
        end
    end
    if authored then return authored end
    local crossing = Crossing(j, e, ctx)
    if crossing then linked = First(linked, crossing) end
    if linked then return linked end

    local visit = Visit(e)
    if visit then event = First(event, visit) end
    if event then return event end
    local longest
    for _, stop in ipairs(e.stops) do
        if (stop.seg.subZone or stop.seg.mapID) and (not longest or stop.seconds > longest.seconds) then
            longest = stop
        end
    end
    if longest then
        local seg = longest.seg
        return { kind = "stop", t = math.max(seg.from, e.from), mapID = seg.mapID, stopMap = seg.mapID, stopName = seg.subZone }
    end
    local place = e.places[1]
    if place and (not place.record or place.record.kind ~= "road") then
        return { kind = "place", t = place.first, mapID = place.mapID, name = place.name }
    end
    local flight = e.flights[#e.flights]
    if flight and flight.mapID2 then return { kind = "place", t = flight.to, mapID = flight.mapID2 } end
    local boat = e.boats[#e.boats]
    if boat and boat.mapID2 then return { kind = "place", t = boat.to, mapID = boat.mapID2 } end
    if detail or #e.fights > 0 or #e.people > 0 then return detail or { kind = "detail" } end
end

-- Only a change in recorded place, type of travel or substantive work
-- starts another passage. Short observations stay with their neighbours.
local PASSAGE_MIN = 3 * 60

local function PassageStarts(piece, j, checkpoint)
    local workAt = piece.chapterArrival and piece.chapterArrival.workAt
    local candidates, anchors, previous = {}, { opening = workAt or piece.from }, nil
    if workAt and workAt > piece.from then anchors["chapter-arrival"] = piece.from end
    local function Mark(at, ref, split, required)
        if type(at) ~= "number" or at < piece.from or at >= piece.to then return end
        if ref then anchors[ref] = at end
        if split then candidates[#candidates + 1] = { at = at, anchor = ref, required = required } end
    end
    for i, range in ipairs(piece.chapterRanges or {}) do
        if i > 1 then
            local anchor = range.ref and ("start:" .. range.ref)
            Mark(range.from, anchor, true, true)
        end
    end
    for _, seg in ipairs(Journey.All(j)) do
        if checkpoint then checkpoint() end
        if seg.from >= piece.to then break end
        local at = math.max(seg.from, piece.from)
        local ref = seg.to > piece.from and Ref("route", seg.diaryRecordID)
        if ref then Mark(at, ref) end
        if math.min(seg.to, piece.to) - at >= PASSAGE_MIN then
            local zone = ns.ZoneOf(seg.mapID or seg.mapID1)
            local kind = (seg.kind == "dungeon" or seg.kind == "flight" or seg.kind == "boat") and seg.kind or "land"
            local activity = seg.kind == "stop" and Recap.MainActivity(seg) or nil
            -- A confirmed chapter arrival can orient its own passage before
            -- the first sustained activity at the destination begins.
            if previous and (kind ~= previous.kind or (zone and previous.zone and zone ~= previous.zone)
                or (activity and activity ~= previous.activity and (previous.activity or piece.chapterArrival))) then
                Mark(at, ref, true)
            end
            previous = { kind = kind, zone = zone, activity = activity or (previous and previous.activity) }
        end
    end
    local activity
    for _, card in ipairs(piece.passageCards) do
        Mark(card.t, card.anchor)
        if card.activity then
            if activity and activity ~= card.activity then Mark(card.t, card.anchor, true) end
            activity = card.activity
        end
    end
    local function VisitMark(visit, split)
        Mark(visit.startedAt, Ref("visit", visit.id), split)
        local ended = InstanceExit(visit)
        if ended then Mark(ended, Ref("departure", visit.id), split) end
    end
    for _, visit in ipairs(piece.attempts) do VisitMark(visit, true) end
    for _, visit in ipairs(piece.runs or {}) do VisitMark(visit, false) end
    table.sort(candidates, function(a, b)
        if a.at ~= b.at then return a.at < b.at end
        if a.required ~= b.required then return a.required end
        return (a.anchor or "~") < (b.anchor or "~")
    end)
    local starts = { { at = piece.from, anchor = "opening" } }
    for _, candidate in ipairs(candidates) do
        if candidate.at > starts[#starts].at and (candidate.required
            or (candidate.at - starts[#starts].at >= PASSAGE_MIN and piece.to - candidate.at >= PASSAGE_MIN)) then
            starts[#starts + 1] = candidate
        end
    end
    return starts, anchors
end

local function FirstMention(people, seen)
    for i = #people, 1, -1 do
        local guid = people[i].guid
        if seen[guid] then table.remove(people, i) end
        seen[guid] = true
    end
end

-- Prepare the selected outing's reading ranges on demand. Features still
-- write from their own gathered facts. Each timed fact belongs to one range.
-- An older edition can end inside the chapter's current passage. Read the
-- unsealed part with an actual range query so its prose cannot claim old facts.
function Days.ReadingSlice(piece, phase, j, ctx, from, to, scope)
    if from == phase.from and to == phase.to then return phase end
    local sliced = Recap.GatherDay(j, from, to, ctx, true)
    sliced.kind, sliced.at, sliced.level, sliced.known = "day", from, piece.level, true
    sliced.outingRef, sliced.passageRef = piece.outingRef, phase.passageRef
    sliced.outingFrom, sliced.outingTo = piece.outingFrom or piece.from, piece.outingTo or piece.to
    ReunionIn(piece, sliced)
    sliced.attempts = {}
    for _, visit in ipairs(phase.attempts or {}) do
        if InOuting(sliced, visit.startedAt) then sliced.attempts[#sliced.attempts + 1] = visit end
    end
    People(sliced, ctx)
    sliced.runs = scope and Recap.Runs(ctx, from, to) or {}
    if scope then
        sliced.battlegrounds = ns.Matches.Between(ctx.me, from, to, true)
        -- Links and run stories belong to their starts. Results and receipts
        -- can come from an earlier start in this chapter, at their own times.
        sliced.specialistSource = piece.specialistSource or piece
        sliced.chapterArrival = piece.chapterArrival
        sliced.chronicle, sliced.chronicleHistory = {}, piece.chronicleHistory
        for _, event in ipairs(piece.chronicle or {}) do
            if InOuting(sliced, event.t) then sliced.chronicle[#sliced.chronicle + 1] = event end
        end
    end
    sliced.passage = SelectPassage(j, sliced, ctx, piece.passageCards)
    return sliced
end

function Days.Passages(piece, j, ctx, preview)
    if piece.passages ~= nil then return piece.passages or { piece } end
    j = j or EMPTY_ROUTE
    local starts, anchors = PassageStarts(piece, j, ctx.checkpoint)
    local saved = type(j.passageRefs) == "table" and j.passageRefs or nil
    local ids = saved and piece.outingRef and saved[piece.outingRef]
    if type(ids) ~= "table" then ids = nil end
    local canAllocate = not preview and piece.outingRef and CanSaveRefs(j, ctx)
    local function Identify(phase, anchor)
        phase.outingRef, phase.outingFrom, phase.outingTo = piece.outingRef, piece.from, piece.to
        if not anchor then return end
        if ctx.checkpoint then
            if type(j.passageRefs) == "table" then saved = j.passageRefs end
            ids = saved and saved[piece.outingRef]
            if type(ids) ~= "table" then ids = nil end
        end
        local id = ids and ids[anchor]
        if not Ref("p", id) and saved then
            for _, range in ipairs(piece.chapterRanges or {}) do
                if phase.from >= range.from and phase.from < range.to then
                    local prior = saved[range.ref]
                    if type(prior) == "table" then
                        local key = phase.from == range.legacyFrom and "opening" or anchor
                        if key ~= "opening" or phase.from == range.legacyFrom then id = prior[key] end
                    end
                    break
                end
            end
        end
        if not Ref("p", id) and canAllocate then
            id = ns.NewJourneyID()
            if id then
                if not saved then saved = {}; j.passageRefs = saved end
                if not ids then ids = {}; saved[piece.outingRef] = ids end
                ids[anchor] = id
            end
        end
        phase.passageRef = Ref("p", id)
    end
    if #starts == 1 then
        if preview then
            -- The one-passage chapter is its own phase. Give the preview
            -- a copy so assigning its references cannot cache a draft.
            local phase = {}
            for key, value in pairs(piece) do phase[key] = value end
            Identify(phase, "opening")
            return { phase }
        end
        piece.passages = false
        Identify(piece, "opening")
        piece.passageAnchors, piece.passageIDs = anchors, ids
        return { piece }
    end
    local passages, seen, namedCompany = {}, {}, {}
    local ranges, ri = piece.chapterRanges or {}, 1
    local detailDate
    for i, start in ipairs(starts) do
        local from = start.at
        local to = starts[i + 1] and starts[i + 1].at or piece.to
        while ranges[ri + 1] and ranges[ri + 1].from <= from do ri = ri + 1 end
        if ranges[ri] then to = math.min(to, ranges[ri].to) end
        local phase = Recap.GatherDay(j, from, to, ctx, true)
        phase.kind, phase.at, phase.level, phase.known = "day", from, piece.level, true
        ReunionIn(piece, phase)
        local anchor, opening = start.anchor, anchors.opening
        -- The old opening may be bookmarked at the start of the work. Keep
        -- its reference there if the newly included arrival has its own passage.
        if opening >= from and opening < to then anchor = "opening"
        elseif i == 1 then anchor = "chapter-arrival" end
        Identify(phase, anchor)
        phase.attempts = {}
        for _, visit in ipairs(piece.attempts) do
            if InOuting(phase, visit.startedAt) then phase.attempts[#phase.attempts + 1] = visit end
        end
        People(phase, ctx)
        -- Copy filters Details by date. A companion already mentioned on
        -- an earlier date still belongs to the evidence on this date.
        local day = ns.DayStart(from)
        if day ~= detailDate then seen, detailDate = {}, day end
        FirstMention(phase.people, seen)
        FirstMention(phase.company, namedCompany)
        phase.runs = {}
        phase.passage = SelectPassage(j, phase, ctx, piece.passageCards)
        passages[i] = phase
    end
    if not preview then
        piece.passages = passages
        piece.passageAnchors, piece.passageIDs = anchors, ids
    end
    return passages
end

function Days.PassageRef(piece, phase)
    local selected = phase or piece
    return selected and selected.passageRef
end

function Days.ResolvePassage(piece, j, ctx, ref)
    if not (piece and ref) then return end
    local passages = Days.Passages(piece, j, ctx)
    for _, phase in ipairs(passages) do
        if phase.passageRef == ref then return phase end
    end
    -- A split can change without deleting its source. Redirect only when
    -- that exact anchor still falls inside this same outing.
    local function Find(ids, opening)
        for anchor, id in pairs(type(ids) == "table" and ids or {}) do
            if Ref("p", id) == ref then
                local at = anchor == "opening" and opening or piece.passageAnchors[anchor]
                if not at then return end
                for _, phase in ipairs(passages) do
                    if at >= phase.from and at < phase.to then return phase end
                end
                return
            end
        end
    end
    local phase = Find(piece.passageIDs, piece.passageAnchors.opening)
    if phase then return phase end
    local saved = j and j.passageRefs
    if type(saved) == "table" then
        for alias, at in pairs(piece.outingAliases or {}) do
            phase = Find(saved[Ref("e", alias)], at)
            if phase then return phase end
        end
        -- A legacy sitting's passage can remain in the later chapter
        -- after the sitting itself has been divided.
        for _, range in ipairs(piece.chapterRanges or {}) do
            if range.ref and range.ref ~= piece.outingRef then
                phase = Find(saved[range.ref], range.legacyFrom)
                if phase then return phase end
            end
        end
    end
end

-- The same sitting can have separate outdoor and dungeon chapters. Build the
-- roster changes once from the recorded joins, readable entry and exit scans.
-- This carries membership only. Presence and deeds use their own evidence.
local function EntryCompany(before, visit, ctx)
    local from, size = visit.entryPartySince, visit.entryPartySize
    if not (from and size and size > 0) then return end
    local joins = {}
    for _, member in ipairs(visit.members or {}) do
        if member.guid ~= visit.me and member.joined == visit.startedAt then
            local join
            for _, row in ipairs(ctx.interactions[member.guid] or {}) do
                if row.me == visit.me and type(row.time) == "number" and row.time < visit.startedAt then
                    if row.type == "group_join" then join = row
                    elseif row.type == "group_leave" then join = nil end
                end
            end
            if not (join and join.time >= from and join.time >= before.from
                and join.context and join.context.observed and not join.context.raid
                and ns.Characters.FullName(member.guid)) then return end
            joins[#joins + 1] = { guid = member.guid, row = join }
        end
    end
    if #joins ~= size then return end
    table.sort(joins, function(a, b)
        if a.row.time ~= b.row.time then return a.row.time < b.row.time end
        return a.guid < b.guid
    end)
    return joins
end

local function ExitCompany(visit, after, joins, ctx)
    local exit = InstanceExit(visit)
    -- The next outdoor route sample can lag the observed exit by a tick.
    if not (exit and math.abs(after.from - exit) <= 5 and exit < after.to) then return end
    local stays, leaves, time, rows = {}, {}, nil, {}
    for _, join in ipairs(joins) do
        local departed
        for _, row in ipairs(ctx.interactions[join.guid] or {}) do
            if row.me == visit.me and type(row.time) == "number" and row.time >= visit.startedAt
                and row.time <= exit + 30 and row.time < after.to then
                if row.type == "group_join" then return end
                if row.type == "group_leave" then
                    local detail = row.context
                    if departed or row.time < exit or (time and row.time ~= time)
                        or not (detail and detail.partySince and detail.partySince <= visit.startedAt) then return end
                    departed, time = row, row.time
                end
            end
        end
        if departed then
            leaves[#leaves + 1], rows[#rows + 1] = join.guid, departed
        else
            stays[#stays + 1] = join.guid
        end
    end
    if #leaves == 0 or #stays == 0 then return end
    for _, row in ipairs(rows) do
        if row.context.partyRemaining ~= #stays then return end
    end
    return { at = math.max(time, after.from), leaves = leaves, stays = stays, rows = rows, visit = visit }
end

local function CompanyBoundaries(pieces, ctx)
    for i = 2, #pieces do
        local before, piece, after = pieces[i - 1], pieces[i], pieces[i + 1]
        if before.to == piece.from and before.sitting == piece.sitting then
            for _, visit in ipairs(piece.runs or {}) do
                if visit.instanceType == "party" and visit.startedAt == piece.from then
                    local joins = EntryCompany(before, visit, ctx)
                    if joins then
                        before.partyApproach = { joins = joins, visit = visit }
                        piece.partyEntry = visit
                        if after and after.from == piece.to and after.sitting == piece.sitting then
                            after.partyExit = ExitCompany(visit, after, joins, ctx)
                        end
                    end
                    break
                end
            end
        end
    end
end

function Days.Prepare(index, entry, j, ctx)
    if entry.pieces then return entry end
    j = j or EMPTY_ROUTE
    local day = Recap.GatherDay(entry.from < entry.to and j or EMPTY_ROUTE, entry.from, entry.to, ctx)
    for field, value in pairs(Finish(day, ctx, entry)) do entry[field] = value end
    entry.current = entry.day == Days.DateOf(index, ctx.now)
    entry.pieces = {}
    local cards, from, to = {}, entry.from, entry.to
    for _, outing in ipairs(entry.outings) do
        from, to = math.min(from, outing.from), math.max(to, outing.to)
    end
    Recap.VisitCards(j, function(record, spec, authored, at)
        if spec and from <= at and at < to then
            local card = CardPassage(record, spec, authored)
            if not card then
                if spec.fallbackDetail and not spec.fallbackDetail(j, record) then return end
                card = { kind = "detail", mapID = record.mapID }
            end
            card.t = at
            card.activity = spec.outingActivity and spec.kind or nil
            card.anchor = Ref("card", (record.customOf or record).diaryRecordID)
            cards[#cards + 1] = card
        end
    end, false, from, to, ctx.checkpoint)
    table.sort(cards, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return (a.activity or "") < (b.activity or "")
    end)
    for i, outing in ipairs(entry.outings) do
        local piece = outing.piece
        if not piece then
            piece = Finish(Recap.GatherDay(j, outing.from, outing.to, ctx), ctx, outing)
            piece.ref, piece.outingRef, piece.outingAliases = outing.ref, outing.ref, outing.aliases
            piece.chronicle, piece.chronicleHistory = outing.chronicle, index.chronicle
            piece.sitting, piece.many = outing.sitting, #index.dates[outing.day].outings > 1
            piece.chapterRanges, piece.multiDate = outing.ranges, outing.multiDate
            piece.focusZone, piece.focusName, piece.focusSource = outing.focusZone, outing.focusName, outing.focusSource
            piece.focusKind, piece.focusTopic, piece.focusPlace = outing.focusKind, outing.focusTopic, outing.focusPlace
            piece.focusGathering = outing.focusGathering
            piece.chapterArrival = outing.chapterArrival
            piece.reunionRecall = ns.DiaryRecall.Reunion(index, outing, ctx)
            local current = index.dates[Days.DateOf(index, ctx.now)]
            piece.current = current ~= nil and current.outings[#current.outings] == outing
            piece.passageCards = {}
            for _, card in ipairs(cards) do
                if InOuting(piece, card.t) then piece.passageCards[#piece.passageCards + 1] = card end
            end
            piece.passage = SelectPassage(j, piece, ctx, piece.passageCards)
            outing.piece = piece
        end
        entry.pieces[i] = piece
        if outing.focusGathering then
            -- The prepared chapter is shared by its dates. A quiet
            -- continuation has its own heading, while the chapter remains one.
            local slice = Days.ChapterDate(entry, outing)
            local focus, quest = slice.gatheringFocus, slice.questHeading
            local heading = { from = slice.from, multiDate = outing.multiDate, datedGathering = true }
            if quest then
                heading.focusKind, heading.focusTopic = "quest", quest.topic
                heading.focusZone, heading.focusName = quest.zone or focus.zone, quest.area
            elseif focus then
                heading.focusKind, heading.focusPlace = "profession", focus.place
                heading.focusZone, heading.focusName = focus.zone, focus.name
            else
                heading.focusZone, heading.focusName = ReadingPlace(slice)
            end
            ns.ListFor(entry, "chapterHeadings")[i] = heading
        end
    end
    CompanyBoundaries(entry.pieces, ctx)
    return entry
end

-- A stage borrows the dated chapter's references but reads only the
-- evidence inside its half-open estimate window.
function Days.EstimatedStage(index, day, span, j, ctx)
    j = j or EMPTY_ROUTE
    local from, to = math.max(day.from, span.from), math.min(day.to, span.to)
    local stage = setmetatable({ from = from, to = to, stageAt = span.from, outings = {}, pieces = {},
        chapterDates = {}, estimateLow = span.low, estimateHigh = span.high }, { __index = day })
    Days.Prepare(index, day, j, ctx)
    for k, outing in ipairs(day.outings) do
        local dated = Days.ChapterDate(day, outing)
        local first, last = math.max(from, dated.from), math.min(to, dated.to)
        local original = day.pieces[k]
        if first < last and original then
            local sliced = Days.ReadingSlice(original, original, j, ctx, first, last, true)
            if #(sliced.chronicle or {}) > 0 then
                local reading = {}
                for key, value in pairs(sliced) do reading[key] = value end
                reading.ref, reading.outingAliases = outing.ref, original.outingAliases
                reading.estimateSlice, reading.multiDate, reading.passages = true, nil, false
                local n = #stage.outings + 1
                stage.outings[n], stage.pieces[n] = outing, reading
                stage.chapterDates[outing] = { from = first, to = last, index = n }
            end
        end
    end
    if #stage.outings > 0 then return stage end
end
