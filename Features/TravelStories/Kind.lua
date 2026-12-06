-- Passages between places actually reached. Ordinary arrivals supply an
-- earlier approach for later, but only the best passage opens on an outing.
local _, ns = ...
local Journey, Recap, L = ns.Journey, ns.JourneyRecap, ns.L
local Travel = {}
ns.TravelStories = Travel

Travel.RANGE = {
    gap = Journey.T.roadSampleGap,
    samePlace = 75,           -- yards when comparing actual endpoints
    changedRoad = 65,         -- yards separating recorded interior points
    minimum = 110,           -- movement before a named boundary makes a passage
    trace = 24,              -- evenly sampled points kept on a completed approach
    note = 65,               -- yards from a mouse/pad choice to a recorded road
    expiry = 8 * 60,          -- a passage cannot hold working evidence indefinitely
    landmarkExpiry = 12 * 60, -- bounded coverage for longer walks within a zone
    context = 2 * 60,         -- a road long enough to orient an outing
    approachContext = 60,     -- minimum duration for a named leg in a quiet outing
    returnTime = 12 * 60,     -- a return to the death's observed place
}

Journey.RegisterList("travels", { cap = 180 })

function Travel.List(j)
    return Journey.List(j, "travels")
end

function Travel.Distance(a, b)
    local dx, dy = a.wx - b.wx, a.wy - b.wy
    return math.sqrt(dx * dx + dy * dy)
end

local function Quantize(n)
    return math.floor(math.max(0, math.min(1, n)) * 1000 + 0.5)
end

-- Use only the sampled points, with at most one small trace for a whole
-- quiet approach. A fight, loading pause or map edge has no trace across it.
function Travel.Trace(points)
    if not points or #points < 2 then return nil end
    local count, out = math.min(#points, Travel.RANGE.trace), {}
    for i = 1, count do
        local point = points[1 + math.floor((i - 1) * (#points - 1) / (count - 1))]
        out[i] = ("%03x%03x"):format(Quantize(point.fx or point.x), Quantize(point.fy or point.y))
    end
    return table.concat(out)
end

function Travel.Points(rec)
    local points = {}
    for x, y in (rec.trace or ""):gmatch("(%x%x%x)(%x%x%x)") do
        points[#points + 1] = tonumber(x, 16) / 1000
        points[#points + 1] = tonumber(y, 16) / 1000
    end
    return points
end

local function SamePlace(a, b)
    return a and b and a.mapID == b.mapID and a.name == b.name and Travel.Distance(a, b) <= Travel.RANGE.samePlace
end

function Travel.Previous(j, rec)
    if not (rec.covered and rec.trace and rec.arrival and rec.origin and rec.mode ~= "unknown") then return nil end
    local list = Travel.List(j)
    for i = #list, 1, -1 do
        local earlier = ns.Custom.Read(list[i])
        if earlier and earlier.t < rec.from and earlier.covered and earlier.trace and earlier.mapID == rec.mapID
            and earlier.mode == rec.mode and SamePlace(earlier.origin, rec.origin)
            and SamePlace(earlier.arrival, rec.arrival) and Travel.Different(rec, earlier) then
            return earlier
        end
    end
end

local function Closest(x, y, ax, ay, bx, by)
    local dx, dy = bx - ax, by - ay
    local length = dx * dx + dy * dy
    local amount = length > 0 and math.max(0, math.min(1, ((x - ax) * dx + (y - ay) * dy) / length)) or 0
    local ex, ey = x - (ax + dx * amount), y - (ay + dy * amount)
    return ex * ex + ey * ey, amount
end

-- Only call it another way when interior observations actually depart
-- from the other trace. Endpoints alone tell where the road began and ended.
function Travel.Different(a, b)
    local width, height = Journey.MapYards(a.mapID)
    if not width then return false end
    local one, other = Travel.Points(a), Travel.Points(b)
    local function Apart(left, right)
        for i = 3, #left - 2, 2 do
            local x, y = left[i] * width, left[i + 1] * height
            local near = math.huge
            for k = 1, #right - 2, 2 do
                near = math.min(near, (Closest(x, y, right[k] * width, right[k + 1] * height,
                    right[k + 2] * width, right[k + 3] * height)))
            end
            if near > Travel.RANGE.changedRoad ^ 2 then return true end
        end
        return false
    end
    return #one >= 6 and #other >= 6 and (Apart(one, other) or Apart(other, one))
end

local function Anchor(sample)
    return { mapID = sample.mapID, x = sample.x, y = sample.y, wx = sample.wx, wy = sample.wy, name = sample.place }
end

function Travel.Add(j, first, last, details)
    local rec = details
    rec.t, rec.from, rec.level = last.t, first and first.t or last.t, last.level
    rec.origin, rec.subZone = first and Anchor(first), last.place
    if not (rec.died or rec.fightOnly) then rec.arrival = Anchor(last) end
    return Journey.Append(j, "travels", rec, last)
end

function Travel.IsCombatContext(rec)
    return (rec.fightOnly or rec.fought) and not (rec.died or rec.retreated or (rec.arrival and rec.leftCombat))
end

function Travel.Weight(j, rec)
    if rec.mode == "unknown" or rec.died or Travel.IsCombatContext(rec) then return 0 end
    if rec.retreated or (rec.arrival and rec.leftCombat) then return 4 end
    if rec.foes then return 3 end
    if j and Travel.Previous(j, rec) then return 2 end
    if rec.arrival and (not rec.origin or rec.origin.mapID ~= rec.mapID or rec.firstArrival) then return 1 end
    return 0
end

function Travel.StoryPriority(j, rec, call)
    if rec.died then return end
    if call or rec.retreated then return 55 end
    local earlier = j and Travel.Previous(j, rec)
    if earlier then return 48, earlier end
end

-- The click becomes a point on a real road, never the arbitrary centre of
-- the map or a gap. Coordinates are projected onto the drawn section and
-- the approximate time is used only to choose the existing outing.
function Travel.NoteAnchor(j, where)
    if not (j and where) then return nil end
    local width, height = Journey.MapYards(where.mapID)
    if not width then return nil end
    local nearest, known = Travel.RANGE.note ^ 2
    for _, seg in ipairs(Journey.All(j)) do
        if seg.from >= where.to then break end
        if seg.kind == "road" and seg.mapID == where.mapID and seg.to >= where.from then
            local points = Journey.Points(seg)
            local count = #points / 2
            for i = 1, #points - 2, 2 do
                local ax, ay, bx, by = points[i], points[i + 1], points[i + 2], points[i + 3]
                if ax ~= bx or ay ~= by then
                    local distance, at = Closest(where.x * width, where.y * height, ax * width, ay * height,
                        bx * width, by * height)
                    -- Use the retained order to find the outing. The saved
                    -- road stores only its start and end times.
                    local t = math.floor(seg.from + (seg.to - seg.from) * ((i - 1) / 2 + at) / (count - 1))
                    if distance <= nearest and t >= where.from and t < where.to then
                        nearest, known = distance, { mapID = where.mapID, x = ax + (bx - ax) * at, y = ay + (by - ay) * at, t = t }
                    end
                end
            end
        end
    end
    return known
end

-- Only capture can bind the two legs. Similar names and overlapping times
-- in older journeys cannot establish that the sampling continued.
local function ReturnsAlongRoad(out, back)
    return out and back.continues and back.continues == out.diaryRecordID
        and out.t <= back.from and SamePlace(out.arrival, back.origin) and SamePlace(out.origin, back.arrival)
end

Recap.RegisterMoment("travel", { order = 77, list = "travels", entry = "travels", field = "travel", rank = 5.75, light = true,
    contextOnly = Travel.IsCombatContext,
    fallbackDetail = function(j, rec) return Travel.StoryPriority(j, rec) ~= nil end,
    moment = function(_, rec)
        local kind = Travel.IsCombatContext(rec) and "travelcombat" or "travel"
        return { kind = kind, t = rec.t, travel = rec }, rec.mapID, rec.x, rec.y
    end,
    gather = function(j, a, b, e, ctx)
        local best, weight, priority, earlier, closeCall, priorLandmark
        e.roadArrivals = {}
        for _, saved in ipairs(Travel.List(j)) do
            local rec = saved.t >= a and saved.t < b and ns.Custom.Read(saved)
            if rec then
                if rec.died or Travel.IsCombatContext(rec) then
                    e.travels[#e.travels + 1] = rec
                else
                    local call
                    if rec.retreated or (rec.arrival and rec.leftCombat) then
                        call = ns.CloseCalls.Match(j, rec.combatStarted, rec.combatEnded, rec.combatMapID)
                        if ns.CloseCalls.SameRecord(call, e.gatheringCloseCall) then call = nil end
                    end
                    local story, prior = Travel.StoryPriority(j, rec, call)
                    if not (rec.custom or rec.inserted or rec.customOf) and rec.origin and rec.arrival then
                        if not story and (not rec.landmark or rec.trace) then e.roadArrivals[#e.roadArrivals + 1] = rec end
                        if rec.landmark and rec.continuous and rec.from >= a then
                            if not e.landmarkReturn and ReturnsAlongRoad(priorLandmark, rec)
                                and rec.t - priorLandmark.from >= Travel.RANGE.context then
                                e.landmarkRoad, e.landmarkReturn = priorLandmark, rec
                            elseif not e.landmarkRoad and rec.t - rec.from >= Travel.RANGE.approachContext then
                                e.landmarkRoad = rec
                            end
                            priorLandmark = rec
                        end
                    end
                    local candidate = story or Travel.Weight(nil, rec)
                    if candidate > 0 and (not best or candidate > weight) then
                        best, weight, priority, earlier, closeCall = rec, candidate, story, prior, call
                    end
                end
            end
        end
        if e.landmarkReturn and not priority and (not best or best == e.landmarkRoad or best == e.landmarkReturn) then
            for i = #e.roadArrivals, 1, -1 do
                local road = e.roadArrivals[i]
                if road == e.landmarkRoad or road == e.landmarkReturn then table.remove(e.roadArrivals, i) end
            end
        end
        if best then
            table.insert(e.travels, 1, best)
            e.travelPriority, e.travelEarlier, e.travelCloseCall = priority, earlier, closeCall
            if best.retreated or (best.arrival and best.leftCombat) then
                local aid = ns.Witnesses.AidForFight(ctx, best.combatStarted, best.combatEnded, best.combatMapID)
                if aid ~= e.gatheringAid then e.travelAid = aid end
            end
        end
    end,
    searchTerms = function(rec, add)
        add(rec.subZone)
        add(rec.origin and rec.origin.name)
        add(rec.foes and rec.foes.name)
    end,
})

Recap.RegisterMoment("travelnote", { order = 78, entry = "travelnotes", field = "travelnote", rank = 4, light = true,
    gather = function() end,
    passage = function(rec)
        if rec.description then return { kind = "note", text = rec.description } end
    end,
    searchTerms = function(rec, add) add(rec.description) end,
    custom = {
        label = L["Road note"], heading = L["A note on the road"], group = "other", anchor = Travel.NoteAnchor,
        describe = function(rec) return rec.description or L["Road note"] end,
        fields = { { key = "description", type = "text", most = 140, label = L["Description"],
            hint = L["What happened along the road"] } },
    },
})
