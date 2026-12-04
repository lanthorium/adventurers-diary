-- Studies are projections of the diary's original records. Nothing is marked
-- seen or written back when the book is opened.
local addonName, ns = ...
local Illustrations = {}
ns.Illustrations = Illustrations

local Journey, Places = ns.Journey, ns.MemorablePlaces
local ART = "Interface\\AddOns\\" .. addonName .. "\\Art\\Journal\\Studies\\"
local landmarks = {
    ["loc.40.westfall-lighthouse"] = "westfall-lighthouse.tga",
    ["loc.215.red-rocks"] = "red-rocks.tga",
}

local function Time(value)
    return type(value) == "number" and value >= 0 and value < math.huge
end

local function Name(value)
    return type(value) == "string" and value ~= ""
end


-- A place observation is often captured before a complete stop is ready.
-- Prefer its date and identity if the later, longer record covers it.
local function Covered(stop, observations)
    for _, observation in ipairs(observations or {}) do
        if observation.at >= stop.at and observation.at <= stop.finish then return true end
    end
    return false
end

local function OwnedScope(journey, scope)
    return journey and scope and scope.me and journey == Journey.For(scope.me)
        and Time(scope.from) and Time(scope.to) and scope.from < scope.to
end

function Illustrations.Outdoor(journey, scope)
    local studies = {}
    if not OwnedScope(journey, scope) then return studies end

    local records, observations = {}, {}
    for _, entry in ipairs(Journey.List(journey, "memorablePlaceVisits")) do
        if Time(entry.t) and entry.t < scope.to and Name(entry.subZone) and Places.Known(entry.mapID, entry.placeID)
            and ns.Custom.Read(entry) == entry then
            local item = { record = entry, at = entry.t, finish = entry.t, mapID = entry.mapID,
                name = entry.subZone, id = entry.placeID }
            records[#records + 1] = item
            local group = ns.ListFor(observations, item.id)
            group[#group + 1] = item
        end
    end
    for _, stop in ipairs(Journey.All(journey)) do
        if stop.kind == "stop" and Time(stop.from) and Time(stop.to) and stop.from < stop.to
            and stop.from < scope.to and type(stop.mapID) == "number" and Name(stop.subZone) then
            local id = Places.ID(stop.mapID, stop.subZone)
            local item = { record = stop, at = stop.from, finish = stop.to,
                mapID = stop.mapID, name = stop.subZone, id = id }
            -- The stop still bounds presence for evaluating a later departure.
            item.covered = id and Covered(item, observations[id])
            records[#records + 1] = item
        end
    end
    table.sort(records, function(a, b)
        if a.at ~= b.at then return a.at < b.at end
        if a.finish ~= b.finish then return a.finish > b.finish end
        if a.mapID ~= b.mapID then return a.mapID < b.mapID end
        if a.name ~= b.name then return a.name < b.name end
        return (a.record.diaryRecordID or 0) < (b.record.diaryRecordID or 0)
    end)

    local places, last = {}, nil
    for _, item in ipairs(records) do
        local state = item.id and places[item.id]
        local earlier = state and state.study
        local away = earlier and last and last.at >= state.finish and last.at > earlier.at
            and last.finish <= item.at and last.at < item.at
            and Places.Departed(earlier.record, last.record, item.record, item.id, last.id) and last
        if item.id and not item.covered and (not earlier or away) then
            local file = landmarks[item.id]
            local study = {
                kind = earlier and "return" or "place",
                key = table.concat({ scope.me, item.id, item.at }, ":"),
                at = item.at, mapID = item.mapID, name = item.name,
                texture = not earlier and file and ART .. file or nil,
                record = item.record, sources = { item.record },
            }
            if away then
                study.earlierAt, study.awayName = earlier.at, away.name
                study.sources[2], study.sources[3] = earlier.record, away.record
            end
            if study.at >= scope.from then studies[#studies + 1] = study end
            state = { study = study, finish = item.finish }
            places[item.id] = state
        elseif state then
            state.finish = math.max(state.finish, item.finish)
        end
        -- An overlapping or tied position cannot be used to establish a departure.
        if not last or item.at >= last.finish and item.at > last.at then last = item end
    end
    return studies
end

local function Point(x, y)
    return Time(x) and Time(y) and x <= 1 and y <= 1
end

-- One archive study can give a reading its place. Stops can name a
-- destination. A road endpoint or landing can establish the wider zone.
function Illustrations.Context(journey, scope, resolveArt)
    if not OwnedScope(journey, scope) or not resolveArt then return end
    local best, bestRank
    local function InScope(at)
        if not Time(at) or at < scope.from or at >= scope.to then return false end
        local ranges = scope.chapterRanges
        if not ranges or #ranges == 0 then return true end
        for _, range in ipairs(ranges) do
            if at >= range.from and at < range.to then return true end
        end
        return false
    end
    local function Consider(record, mapID, label, at, rank)
        if not Time(mapID) or mapID == 0 or not InScope(at) then return end
        if best and (rank < bestRank or rank == bestRank and at > best.at) then return end
        local texture, name = resolveArt(mapID, label)
        if not texture or not Name(name) then return end
        if best and rank == bestRank and at == best.at then
            if mapID > best.mapID or mapID == best.mapID and (name > best.name or name == best.name
                and (record.diaryRecordID or 0) >= (best.record.diaryRecordID or 0)) then return end
        end
        bestRank = rank
        best = { kind = "context", key = "context:" .. scope.me .. ":" .. mapID .. ":" .. at,
            at = at, mapID = mapID, name = name, texture = texture, record = record, sources = { record } }
    end
    for _, record in ipairs(Journey.List(journey, "memorablePlaceVisits")) do
        if Places.Known(record.mapID, record.placeID) and ns.Custom.Read(record) == record then
            Consider(record, record.mapID, record.subZone, record.t, 3)
        end
    end
    for _, seg in ipairs(Journey.All(journey)) do
        if seg.kind == "stop" and not seg.open and Point(seg.x, seg.y) and Time(seg.to) and Time(seg.from) and seg.to > seg.from then
            Consider(seg, seg.mapID, seg.subZone, seg.from, 3)
        elseif (seg.kind == "flight" or seg.kind == "boat") and Point(seg.x2, seg.y2) then
            Consider(seg, seg.mapID2, nil, seg.to, 2)
        elseif seg.kind == "road" and (InScope(seg.from) or InScope(seg.to)) then
            local points = Journey.Points(seg)
            if Point(points[1], points[2]) then Consider(seg, seg.mapID, nil, seg.from, 1) end
            if Point(points[#points - 1], points[#points]) then Consider(seg, seg.mapID, nil, seg.to, 1) end
        end
    end
    return best
end

local order = { entry = 1, encounter = 2, exit = 3, boundary = 3 }

function Illustrations.Dungeon(visit, now)
    local notes = {}
    if not (visit and Time(visit.startedAt)) then return notes end
    local spans = visit.spans
    if not spans or #spans == 0 then spans = { { from = visit.startedAt, to = visit.endedAt } } end
    now = now or ns.Now()
    local valid, start = {}, visit.startedAt
    for _, span in ipairs(spans) do
        local stop = span.to
        if Time(span.from) and span.from >= start and span.from <= now and (stop == nil or Time(stop) and stop >= span.from and stop <= now) then
            valid[#valid + 1] = span
        end
    end
    table.sort(valid, function(a, b) return a.from < b.from end)
    local bound
    for _, span in ipairs(valid) do
        if not bound or span.from >= bound and span.from > valid[1].from then
            notes[#notes + 1] = { kind = "entry", at = span.from, source = span }
            if span.to then
                local exited = not span.interrupted and (span.exitObserved or span.ghost)
                notes[#notes + 1] = { kind = exited and "exit" or "boundary", at = span.to, source = span }
            end
            bound = span.to or math.huge
        end
    end

    local encounters = {}
    -- Match a pull to exactly one recorded interval. Reject a result that
    -- straddles a break, even if its encounter began during the run.
    for _, pull in ipairs(visit.pulls or {}) do
        if not pull.secret and Time(pull.start) and Name(pull.name) and pull.id then
            for _, note in ipairs(notes) do
                local span = note.source
                if note.kind == "entry" and pull.start >= span.from and pull.start < (span.to or now) then
                    local at = pull.confirmedAt or pull.stop
                    local result = Time(at) and at >= pull.start and at <= (span.to or now)
                        and ns.Instances.PullOutcome(pull) or nil
                    if result ~= "success" and result ~= "failure" then result = nil end
                    local key = tostring(pull.id) .. ":" .. pull.start
                    local prior = encounters[key]
                    if not prior then
                        encounters[key] = { kind = "encounter", at = result and at or pull.start, name = pull.name, id = pull.id,
                            source = pull, outcome = result }
                    elseif prior.name ~= pull.name or prior.outcome ~= result then
                        prior.at, prior.outcome = pull.start, nil
                        if pull.name < prior.name then prior.name, prior.source = pull.name, pull end
                    elseif result and at < prior.at then
                        prior.at, prior.source = at, pull
                    end
                    break
                end
            end
        end
    end
    for _, encounter in pairs(encounters) do notes[#notes + 1] = encounter end
    table.sort(notes, function(a, b)
        if a.at ~= b.at then return a.at < b.at end
        if order[a.kind] ~= order[b.kind] then return order[a.kind] < order[b.kind] end
        return tostring(a.id or "") < tostring(b.id or "")
    end)
    return notes
end
