local _, ns = ...
local Travel, Text = ns.SharedTravel, ns.UI.JourneyText
local L, Fmt = ns.L, ns.Fmt

local WORDS = {
    flight = { title = L["Company on the flight"], prose = L["For part of the flight, I had %s for company."],
        onTrip = L["I flew %1$s, with %2$s alongside me for part of the way.##zone"],
        onTripSightings = L["On the flight %1$s, I saw %2$s.##zone"],
        ordered = L["On the flight %1$s, I saw %2$s, then %3$s.##zone"],
        englishOrdered = "On the flight %1$s, I saw %2$s, then %3$s.",
        sightings = L["I saw %s during the flight."], ledger = L["{You} flew alongside %s"] },
    boat = { title = L["Company on the crossing"], prose = L["I shared part of the ferry crossing with %s."],
        onTrip = L["I took the ferry %1$s, with %2$s alongside me for part of the crossing.##zone"],
        onTripSightings = L["On the ferry %1$s, I saw %2$s.##zone"],
        ordered = L["On the ferry %1$s, I saw %2$s, then %3$s.##zone"],
        englishOrdered = "On the ferry %1$s, I saw %2$s, then %3$s.",
        sightings = L["I saw %s during the ferry crossing."], ledger = L["{You} had %s for company on the crossing"] },
    follow = { title = L["On the road together"], prose = L["I followed %s for a stretch."],
        ledger = L["{You} followed %s for a stretch"], scope = "observed-autofollow" },
}
local FIELDS = { "guid", "kind", "t", "seenFrom", "seenTo", "gathering" }

local function Reference(id) return id and (Travel.row .. ":" .. id) end

local function ValidWindow(record)
    local from, to = record.seenFrom, record.seenTo
    return type(from) == "number" and type(to) == "number" and from > -math.huge and from < to and to < math.huge
end

local function CommonStretch(records)
    local from, to = -math.huge, math.huge
    for _, record in ipairs(records) do
        if not ValidWindow(record) then return false end
        from, to = math.max(from, record.seenFrom), math.min(to, record.seenTo)
    end
    return from < to
end

local function Passage(kind, names, records, at, trip)
    local copy = WORDS[kind]
    local sightings = copy.sightings and #records > 1 and not CommonStretch(records)
    local destination = trip and trip.destination
    local first, second
    -- A matched trip has already checked that both sighting windows fit inside it.
    if destination and copy.ordered and #records == 2 then
        local a, b = records[1], records[2]
        if a.seenTo < b.seenFrom then first, second = a, b end
        if b.seenTo < a.seenFrom then first, second = b, a end
    end
    local words, predicate, scope
    if first then
        local place = copy.ordered == copy.englishOrdered and ns.ZoneIn(trip.arrival.mapID, trip.arrival.name, "to", true)
            or destination
        words = Fmt(copy.ordered, place, Text.Written(Text.Who(first.guid)), Text.Written(Text.Who(second.guid)))
        predicate, scope = "social.travel-sightings", "ordered-travel-sightings"
    else
        local people = Text.List(names)
        words = destination and Fmt(sightings and copy.onTripSightings or copy.onTrip, destination, people)
            or Fmt(sightings and copy.sightings or copy.prose, people)
        if sightings then
            predicate, scope = "social.travel-sightings", "observed-travel-sightings"
        else
            predicate, scope = "social.travelled-together", copy.scope or "observed-travel-overlap"
        end
    end
    local sources = {}
    for _, record in ipairs(records) do sources[#sources + 1] = { record = record, fields = FIELDS } end
    local claim = Text.Narrative.Claim(predicate, scope, at, words, sources, { activity = kind })
    return words, claim
end

local function FitsTrip(group, trip)
    if trip.kind ~= group.kind or trip.to ~= group.at or type(trip.from) ~= "number" then return false end
    for _, record in ipairs(group.records) do
        if record.kind ~= group.kind or record.t ~= group.at or not ValidWindow(record)
            or not (trip.from <= record.seenFrom and record.seenTo <= trip.to) then return false end
    end
    return true
end

local function JoinTrip(entry, group, story)
    local trips = group.kind == "flight" and entry.flights or group.kind == "boat" and entry.boats
    local match
    for _, trip in ipairs(trips or {}) do
        if FitsTrip(group, trip) then
            if match then return end
            match = trip
        end
    end
    if not match then return end

    story.followsTransport = match
    story.follow = function(previous)
        local trip = previous.transport
        if not (trip and trip.record == match and trip.destination) or story.manuallyChosen or previous.manuallyChosen then return end
        local words, company = Passage(group.kind, group.names, group.records, group.at, trip)
        local route, unit = previous.claims[1], {}
        company.unit = unit
        local travel = Text.Narrative.Claim(route.predicate, route.form, route.at, words, route.sources, route.arguments, unit)
        return words, "", nil, nil, { travel, company }
    end
end

local function Groups(entry)
    local byID, ordered = {}, {}
    for _, record in ipairs(entry[Travel.list] or {}) do
        local name = (record.kind ~= "boat" or ns.Diary.IsDiary(record.guid)) and Text.Who(record.guid)
        if name and WORDS[record.kind] then
            local id = record.gathering or record.diaryRecordID
            local key = id or record
            local group = byID[key]
            if not group then
                group = { at = record.t, kind = record.kind, id = Reference(id),
                    records = {}, names = {}, people = {}, actors = {} }
                byID[key], ordered[#ordered + 1] = group, group
            end
            group.records[#group.records + 1] = record
            group.names[#group.names + 1] = Text.Written(name)
            group.people[#group.people + 1] = record.guid
            group.actors[record.guid] = true
        end
    end
    for _, group in ipairs(ordered) do table.sort(group.names) end
    return ordered
end

local function SameFollow(previous, next, _, owner)
    return owner and previous.person and previous.person == next.person
        and not (previous.manuallyChosen or previous.authored or next.manuallyChosen or next.authored)
        and ns.DayStart(previous.at) == ns.DayStart(next.at)
        and #ns.JournalMemories.EncounterNotes(owner, previous.at, next.at + 1) == 0
end

local function RepeatedFollow(beats)
    local first, earliestEnd, repeated = beats[1], math.huge, false
    local sources = {}
    for _, beat in ipairs(beats) do
        local record = beat.records[1]
        if ValidWindow(record) and record.seenTo <= beat.at then
            repeated = repeated or earliestEnd < record.seenFrom
            earliestEnd = math.min(earliestEnd, record.seenTo)
            sources[#sources + 1] = { record = record, fields = FIELDS }
        end
    end
    if not repeated then return first.text, first.claims end
    local words = Fmt(L["I followed %s more than once."], Text.Written(Text.Who(first.person)))
    local claim = Text.Narrative.Claim("social.travelled-together", "repeated-autofollow", first.at, words,
        sources, { activity = "follow" })
    return words, { claim }
end

local function FollowDetail(beat)
    local record = beat.records[1]
    local words = Fmt(L["Followed %1$s at %2$s"], Text.Written(Text.Who(record.guid)), ns.UI.Format.Clock(record.t, true))
    local claim = Text.Narrative.Claim("social.travelled-together", WORDS.follow.scope, record.t, words,
        { { record = record, fields = FIELDS } }, { activity = "follow" })
    return words, { claim }
end

Travel.history.historyLabel = L["Shared travel"]
Travel.history.historyWords = function(record, row)
    local name = WORDS[record.kind] and Text.Who(record.guid)
    if not name then return end
    local words, claim = Passage(record.kind, { Text.Written(name) }, { record }, row.at)
    claim.sources[1].ref = row.ref
    return words, record.guid, { claim }
end

ns.Rows.Register(Travel.row, {
    icon = "together",
    proximity = true,
    moment = function() return true end,
    anchorID = function(row) return row.context and row.context.source end,
    relationship = function(row)
        local context = row.context
        if context and WORDS[context.kind] then return "travel", context.source end
    end,
    reason = L["travelled together"],
    text = function(row, guid)
        local words, name = row.context and WORDS[row.context.kind], Text.Who(guid)
        local line = words and name and Fmt(words.ledger, name) or L["{You} travelled with them"]
        return ns.UI.Format.You(row.me, line)
    end,
})

Text.RegisterLines(Travel.row, { at = 71.6,
    lines = function(entry)
        local lines, claims = {}, {}
        for _, group in ipairs(Groups(entry)) do
            local line, claim = Passage(group.kind, group.names, group.records, group.at)
            lines[#lines + 1], claims[#claims + 1] = line, claim
        end
        return #lines > 0 and table.concat(lines, " ") or nil, nil, claims
    end,
    episodes = function(entry, _, add)
        for _, group in ipairs(Groups(entry)) do
            local line, claim = Passage(group.kind, group.names, group.records, group.at)
            local story = { id = group.id, title = WORDS[group.kind].title, text = line, claims = { claim },
                at = group.at, priority = 76, records = group.records, travelCompany = WORDS[group.kind].onTrip ~= nil,
                person = #group.people == 1 and group.people[1] or nil, people = group.people, actors = group.actors }
            if group.kind == "follow" and story.person then
                story.join, story.compose = SameFollow, RepeatedFollow
                story.groupLimit, story.individualDetail = math.huge, FollowDetail
            else
                JoinTrip(entry, group, story)
            end
            add(Text.Story(story))
        end
    end,
})

ns.SharedStories.Register(function(item, guid, owner, add)
    local name = Text.Who(guid)
    if not name then return end
    local function Include(row)
        if not row or row.type ~= Travel.row or row.me ~= owner then return end
        local context = row.context or {}
        local words = WORDS[context.kind]
        if words then add({ kind = Travel.row, relationship = "travel", source = row, at = row.time,
            title = words.title, priority = 70, encounterRef = Reference(context.id), encounterAt = row.time,
            -- This surface knows the mode but has no named destination.
            -- Save higher ranks for the supported pattern across trips.
            recollectionWeight = 3,
            words = function() return Fmt(words.prose, name) end }) end
    end
    Include(item.row)
    for _, child in ipairs(item.all or {}) do Include(child.row) end
end)
