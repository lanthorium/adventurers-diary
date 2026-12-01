-- A zone's familiar faces, derived from the logged-in character's road,
-- nearby encounters and retained sightings. No second copy of the history.
local _, ns = ...
local Faces = {}
ns.FamiliarFaces = Faces

local LIMIT = 5
-- When the road is missing, use different dates with at least an hour
-- between observations. Midnight alone must not turn one stop into two.
local DATE_GAP = 60 * 60

local function Before(list, time, exclusive)
    local first, last = 1, #list
    while first <= last do
        local mid = math.floor((first + last) / 2)
        local from = list[mid].from
        if from < time or (not exclusive and from == time) then first = mid + 1 else last = mid - 1 end
    end
    return last
end

local function At(list, time)
    local item = list[Before(list, time)]
    if item and item.to >= time then return item end
end

local function Road(me, mapID, zoneOf, zoneName)
    local journey = ns.Journey.For(me)
    local segments = journey and ns.Journey.All(journey) or {}
    local abroad, stops, stays, current = {}, {}, {}
    for _, seg in ipairs(segments) do
        if seg.kind == "dungeon" or seg.kind == "flight" or seg.kind == "boat"
            or (seg.mapID and zoneOf(seg.mapID) ~= mapID) then
            abroad[#abroad + 1] = seg
            current = nil
        elseif seg.mapID and zoneOf(seg.mapID) == mapID then
            if not current or seg.from - current.to > ns.Journey.T.mergeGap then
                current = { from = seg.from, to = seg.to }
                stays[#stays + 1] = current
            else
                current.to = math.max(current.to, seg.to)
            end
            local name = seg.kind == "stop" and seg.subZone
            if name and name ~= "" and name ~= zoneName then
                -- A road or an unnamed stop cannot say that we left a
                -- named place. Keep changes between recorded names.
                local last = stops[#stops]
                if not last or last.subZone ~= name then stops[#stops + 1] = seg end
            end
        end
    end
    return { segments = segments, abroad = abroad, stops = stops, stays = stays }
end

local function Separate(previous, event, samePlace, road)
    local away = road.abroad[Before(road.abroad, event.time, true)]
    if away and away.from > previous.time then return true end
    if samePlace then
        local stops = road.stops
        local i = Before(stops, event.time, true)
        if stops[i] and stops[i].subZone == event.subZone then i = i - 1 end
        if stops[i] and stops[i].from > samePlace.time then return true end
    end
    if event.time - previous.time < DATE_GAP then return false end
    if date("%Y-%m-%d", event.time) == date("%Y-%m-%d", previous.time) then return false end
    local stay = At(road.stays, previous.time)
    return not (stay and stay.to >= event.time)
end

local function ByTime(a, b)
    if a.time ~= b.time then return a.time < b.time end
    return a.weight > b.weight
end

local function Meetings(events, road)
    table.sort(events, ByTime)
    local visits, picked, previous = {}, nil, nil
    local inVisit = {}
    for _, event in ipairs(events) do
        if not previous or Separate(previous, event, inVisit[event.subZone], road) then
            visits[#visits + 1], picked = event, event
            wipe(inVisit)
        elseif event.weight > picked.weight or (event.weight == picked.weight and event.time > picked.time) then
            visits[#visits], picked = event, event
        end
        previous = event
        if event.subZone then inVisit[event.subZone] = event end
    end
    local recent, direct = {}, 0
    for i = #visits, 1, -1 do
        local meeting = visits[i]
        if meeting.row then direct = direct + 1 end
        recent[#recent + 1] = meeting
    end
    return recent, direct
end

function Faces.For(me, mapID, subZone)
    local faces = {}
    if not me or not mapID then return faces end
    local zoneName = ns.MapName(mapID)
    local zones = { [mapID] = mapID }
    local function ZoneOf(map)
        if zones[map] == nil then zones[map] = ns.ZoneOf(map) or false end
        return zones[map]
    end
    local road = Road(me, mapID, ZoneOf, zoneName)
    local own = ns.OwnCharacters()
    for guid, record in pairs(ns.history.characters) do
        if guid ~= me and guid ~= ns.ownGUID and not own[guid] and not record.isSelf then
            local events = {}
            local function Add(source, weight, field, later)
                if source.me ~= me or not source.time or source.instanceID then return end
                if source.mapID then
                    if ZoneOf(source.mapID) ~= mapID then return end
                elseif not zoneName or source.zone ~= zoneName then
                    return
                end
                local time = later or source.time
                local place = not later and source.subZone or nil
                if not place then
                    local seg = At(road.segments, time)
                    if seg and seg.kind == "stop" and seg.mapID and ZoneOf(seg.mapID) == mapID then
                        place = seg.subZone
                    end
                end
                if place == "" or place == zoneName then place = nil end
                if subZone and place ~= subZone then return end
                events[#events + 1] = { time = time, subZone = place, weight = weight, [field] = source }
            end
            for _, row in ipairs(ns.Interactions.For(guid) or {}) do
                local kind = ns.Rows.Get(row.type)
                if kind.proximity and not kind.observed and not kind.hidden then
                    Add(row, kind.meeting and 3 or 2, "row")
                end
            end
            for _, row in ipairs(ns.Sightings.For(guid)) do
                Add(row, 1, "sighting")
                -- A zone-hour keeps its first place, but its last sighting
                -- may be after a documented return to the zone.
                if row.last and row.last > row.time then Add(row, 1, "sighting", row.last) end
            end
            if #events > 1 then
                local meetings, direct = Meetings(events, road)
                local name = #meetings >= 2 and ns.Characters.FullName(guid)
                if name and name ~= "" then
                    faces[#faces + 1] = { guid = guid, name = name, record = record, meetings = meetings, direct = direct }
                end
            end
        end
    end
    table.sort(faces, function(a, b)
        if a.direct ~= b.direct then return a.direct > b.direct end
        if #a.meetings ~= #b.meetings then return #a.meetings > #b.meetings end
        if a.meetings[1].time ~= b.meetings[1].time then return a.meetings[1].time > b.meetings[1].time end
        if a.name ~= b.name then return a.name < b.name end
        return a.guid < b.guid
    end)
    for i = #faces, LIMIT + 1, -1 do faces[i] = nil end
    return faces
end
