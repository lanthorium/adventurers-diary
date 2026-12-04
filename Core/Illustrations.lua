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

function Illustrations.Outdoor(journey, scope)
    local studies = {}
    if not (journey and scope and scope.me and journey == Journey.For(scope.me)
        and Time(scope.from) and Time(scope.to) and scope.from < scope.to) then return studies end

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
