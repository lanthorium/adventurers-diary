-- The road view reads saved zone visits in order. Its map and itinerary
-- share the same places and use the original moments for their marks.
local _, ns = ...
local Diary, Plate = ns.UI.YourDiary, ns.UI.JourneyPlate
local Format, Text = ns.UI.Format, ns.UI.JourneyText
local Journey, L, Fmt = ns.Journey, ns.L, ns.Fmt
local Cartography, Paint = ns.Cartography, ns.UI.Cartography.Paint
local Trail = ns.UI.InkTrail
local Style, Pool = ns.Style, ns.UI.Pool
local FONT = ns.Style.FONT

local RouteMap = {}
Diary.RouteMap = RouteMap
local AZEROTH = 947

local function Point(x, y)
    return type(x) == "number" and type(y) == "number" and x >= 0 and x <= 1 and y >= 0 and y <= 1
end

local function Placed(mapID, x, y)
    return type(mapID) == "number" and mapID > 0 and mapID % 1 == 0 and Point(x, y)
end

-- Each path is one observed stretch. In particular, two ends of a flight
-- or two sides of a crossing never describe the intervening route.
function RouteMap.VisitGeometry(visit)
    if visit.geometry then return visit.geometry end
    local g, earliest = { paths = {}, points = {} }, math.huge
    local function Anchor(at, x, y)
        if type(at) == "number" and Point(x, y) and at < earliest then
            g.anchor, earliest = { x, y }, at
        end
    end
    local function Include(x, y)
        local b = g.bounds
        if not b then g.bounds = { x, y, x, y }; return end
        b[1], b[2] = math.min(b[1], x), math.min(b[2], y)
        b[3], b[4] = math.max(b[3], x), math.max(b[4], y)
    end
    local function Pin(x, y)
        if not Point(x, y) then return end
        Include(x, y)
        g.points[#g.points + 1], g.points[#g.points + 2] = x, y
    end
    local function Path(pts)
        if #pts < 4 or #pts % 2 ~= 0 then return end
        for i = 1, #pts, 2 do
            if not Point(pts[i], pts[i + 1]) then return end
        end
        for i = 1, #pts, 2 do Include(pts[i], pts[i + 1]) end
        g.paths[#g.paths + 1] = pts
    end
    local function End(mapID, x, y, packed, at)
        if mapID ~= visit.mapID then return end
        Anchor(at, x, y)
        Pin(x, y)
        if packed then Path(Journey.Points({ pts = packed })) end
    end
    local sheet = visit.sheet
    for _, road in ipairs(sheet.roads) do
        local pts = Journey.Points(road)
        Anchor(road.from, pts[1], pts[2])
        Path(pts)
    end
    for _, group in ipairs({ sheet.stops, sheet.dungeons, visit.moments }) do
        for _, entry in ipairs(group) do
            Anchor(entry.t or entry.from, entry.x, entry.y)
            Pin(entry.x, entry.y)
        end
    end
    for _, group in ipairs({ sheet.flights, sheet.boats }) do
        for _, seg in ipairs(group) do
            End(seg.mapID1, seg.x1, seg.y1, seg.pts1, seg.from)
            End(seg.mapID2, seg.x2, seg.y2, seg.pts2, seg.to)
        end
    end
    visit.geometry = g
    return g
end

function RouteMap.RecordedRoads(visit)
    local sheet, roads = visit.sheet, {}
    for _, road in ipairs(sheet.roads) do roads[#roads + 1] = road end
    local function Track(mapID, packed, at)
        if mapID == visit.mapID and packed then
            roads[#roads + 1] = { kind = "road", mapID = mapID, from = at, to = at, pts = packed }
        end
    end
    for _, passages in ipairs({ sheet.flights, sheet.boats }) do
        for _, seg in ipairs(passages) do
            -- Each observed end keeps its own stroke across a transport gap.
            Track(seg.mapID1, seg.pts1, seg.from)
            Track(seg.mapID2, seg.pts2, seg.to)
        end
    end
    return roads
end

function RouteMap.VisitSpots(visit, geometry)
    local stops, spots = {}, {}
    for _, seg in ipairs(visit.sheet.stops) do
        if Point(seg.x, seg.y) then
            stops[seg.x] = stops[seg.x] or {}
            stops[seg.x][seg.y] = true
        end
    end
    for i = 1, #geometry.points, 2 do
        local x, y = geometry.points[i], geometry.points[i + 1]
        if not (stops[x] and stops[x][y]) then spots[#spots + 1], spots[#spots + 2] = x, y end
    end
    return spots
end

-- The pen takes each visit in its own map coordinates, including the stop
-- footprints. A host supplies the crop and the transform to its drawing units.
function RouteMap.VisitInk(record, crop, box, pixelsPerUnit, share, route)
    local roads, stops = {}, {}
    for _, road in ipairs(record.roads) do Plate.Pieces(road, crop, roads) end
    for _, seg in ipairs(record.stops) do
        local x, y = seg.x, seg.y
        if x and y and x >= crop[1] and x <= crop[3] and y >= crop[2] and y <= crop[4] then
            stops[#stops + 1] = seg
        end
    end
    local yards = Journey.MapYards(record.mapID)
    box.pxPerYard = box.fullW / (yards and yards > 0 and yards or Trail.FOOT.yards)
    return Trail.Build({ roads = roads, stops = stops }, box,
        { points = Journey.Points, cap = share, route = route or true, pixelsPerUnit = pixelsPerUnit })
end

-- A taxi record identifies the trip. Only pair the ends present in this
-- view's visits, even when the other end exists elsewhere in the diary.
function RouteMap.FlightLinks(visits, first, last, project)
    local pairsByTrip, trips, links, byEnds = {}, {}, {}, {}
    for i = first, last do
        local visit = visits[i]
        for _, stop in ipairs(visit.sheet.flights) do
            local trip = stop.trip
            if trip then
                local pair = pairsByTrip[trip]
                if not pair then
                    pair = {}
                    pairsByTrip[trip], trips[#trips + 1] = pair, pair
                end
                if stop.x1 then pair[1], pair[2] = project(visit.mapID, stop.x1, stop.y1) end
                if stop.x2 then pair[3], pair[4] = project(visit.mapID, stop.x2, stop.y2) end
            end
        end
    end
    for _, pair in ipairs(trips) do
        local x, y, u, v = unpack(pair, 1, 4)
        if x and u and (x ~= u or y ~= v) then
            local reverse = x > u or (x == u and y > v)
            if reverse then x, y, u, v = u, v, x, y end
            local key = table.concat({ x, y, u, v }, ":")
            local link = byEnds[key]
            if not link then
                link = { x, y, u, v }
                byEnds[key], links[#links + 1] = link, link
            end
            link[reverse and "back" or "out"] = true
        end
    end
    return links
end

local FLIGHT_INK, FLIGHT_PAPER = { .09, .27, .29 }, { .98, .86, .61 }
local FLIGHT_DASH_LIMIT = 600

local function VisibleFlights(links, at, window)
    local visible, distance = {}, 0
    for _, link in ipairs(links) do
        local x, y = at(link[1], link[2])
        local u, v = at(link[3], link[4])
        local dx, dy = u - x, v - y
        local length = math.sqrt(dx * dx + dy * dy)
        local t0, t1 = 0, 1
        if window[1] then
            local _, _, _, _, a, b = Plate.Clip(x, y, u, v, unpack(window))
            t0, t1 = a, b
        end
        if t0 and t1 > t0 and length > 0 then
            local start, finish = t0 * length, t1 * length
            visible[#visible + 1] = { link = link, x = x, y = y, u = u, v = v, dx = dx / length, dy = dy / length,
                length = length, start = start, finish = finish }
            distance = distance + finish - start
            if #visible >= FLIGHT_DASH_LIMIT / 3 then break end
        end
    end
    return visible, distance
end

-- A dashed link signifies a taxi trip between saved positions. It shares
-- neither the continuous road's ink nor its contribution to the heatmap.
function RouteMap.NewFlightInk(parent)
    local function Textures(layer)
        return Pool.New(function() return parent:CreateTexture(nil, "ARTWORK", nil, layer) end)
    end
    local casing, dashes, arrowRim, arrows, icons = Textures(-8), Textures(-7), Textures(3), Textures(4), Textures(4)
    local pools = { casing, dashes, arrowRim, arrows, icons }
    local function Quad(pool, colour, ...)
        local tex = pool:Next()
        tex:SetColorTexture(colour[1], colour[2], colour[3], 1)
        tex:SetShown(Style.Quad(tex, parent, ...))
    end
    return function(links, at, window, pixels)
        for _, pool in ipairs(pools) do pool:Begin() end
        local unit = 1 / math.max(.5, math.min(3, pixels or 1))
        local visible, distance = VisibleFlights(links, at, window)
        -- Allow two partial dashes per link before sharing the remaining
        -- budget by its visible length. The cadence starts at a saved end.
        local dash = 8 * unit
        local step = math.max(13 * unit, distance / (FLIGHT_DASH_LIMIT - 2 * #visible))
        for _, line in ipairs(visible) do
            local link, x, y, dx, dy = line.link, line.x, line.y, line.dx, line.dy
            local length, start, finish = line.length, line.start, line.finish
            local used = dashes.used
            local function Strip(pool, colour, a, b, half)
                local ax, ay, bx, by = x + a * dx, y + a * dy, x + b * dx, y + b * dy
                local nx, ny = -dy * half * unit, dx * half * unit
                Quad(pool, colour, ax + nx, ay + ny, bx + nx, by + ny, bx - nx, by - ny, ax - nx, ay - ny)
            end
            for d = math.floor(start / step) * step, finish, step do
                local a, b = math.max(d, start), math.min(d + dash, finish)
                if b > a then
                    Strip(casing, FLIGHT_PAPER, a, b, 2.2)
                    Strip(dashes, FLIGHT_INK, a, b, 1.1)
                end
            end
            local span = finish - start
            if dashes.used > used then
                local iconClear = true
                local both = link.out and link.back
                local first, last = start + 8 * unit, finish - 8 * unit
                local relativePair = both and (length * .32 < first or length * .68 > last)
                if span >= (both and 42 or 20) * unit then
                    local function Head(fraction, direction)
                        local s = length * fraction
                        if relativePair or s < first or s > last then s = start + span * fraction end
                        if math.abs(s - length / 2) < 19 * unit then iconClear = false end
                        local function Triangle(pool, colour, size, wing)
                            local hx, hy = x + s * dx, y + s * dy
                            local tx, ty = dx * size * unit * direction, dy * size * unit * direction
                            local nx, ny = -dy * wing * unit * direction, dx * wing * unit * direction
                            Quad(pool, colour, hx - tx + nx, hy - ty + ny, hx + tx, hy + ty,
                                hx - tx - nx, hy - ty - ny, hx - tx - nx, hy - ty - ny)
                        end
                        Triangle(arrowRim, FLIGHT_PAPER, 7.5, 5)
                        Triangle(arrows, FLIGHT_INK, 5.5, 3.3)
                    end
                    if link.out then Head(.68, 1) end
                    if link.back then Head(.32, -1) end
                end
                if iconClear and start + 10 * unit < length / 2 and length / 2 < finish - 10 * unit
                    and length >= 110 * unit then
                    local tex = icons:Next()
                    tex:SetPoint("CENTER", parent, "TOPLEFT", (x + line.u) / 2, -(y + line.v) / 2)
                    tex:SetSize(20 * unit, 20 * unit)
                    tex:SetShown(Style.MapIcon(tex, "flight"))
                end
            end
        end
        for _, pool in ipairs(pools) do pool:Finish() end
    end
end

-- The itinerary has already clipped each measured stretch to this outing.
function RouteMap.DensityPoints(visits, at, clip, sigma)
    local points, reach = {}, 3.5 * sigma
    local l, t, r, b = clip[1] - reach, clip[2] - reach, clip[3] + reach, clip[4] + reach
    for _, visit in ipairs(visits) do
        local known = {}
        local function Keep(x, y, weight)
            if not x or not y or x < l or x > r or y < t or y > b then return end
            local column = known[x]
            if not column then column = {}; known[x] = column end
            local point = column[y]
            if point then
                point.w = math.max(point.w, weight)
            else
                point = { x = x, y = y, w = weight }
                column[y], points[#points + 1] = point, point
            end
        end
        local geometry = RouteMap.VisitGeometry(visit)
        for i = 1, #geometry.points, 2 do
            local x, y = at(geometry.points[i], geometry.points[i + 1], visit.mapID)
            Keep(x, y, .65)
        end
        for _, stop in ipairs(visit.sheet.stops) do
            if Point(stop.x, stop.y) then
                local x, y = at(stop.x, stop.y, visit.mapID)
                local seconds = math.max(0, stop.seconds or stop.to - stop.from)
                Keep(x, y, 1 + math.min(3, math.sqrt(seconds / 65)))
            end
        end
        -- Even spacing along each recorded stretch avoids hotter corners
        -- merely because route simplification needed more vertices there.
        local spacing = 1.5 * sigma
        for _, path in ipairs(geometry.paths) do
            local x, y = at(path[1], path[2], visit.mapID)
            local travelled = 0
            for i = 3, #path, 2 do
                local u, v = at(path[i], path[i + 1], visit.mapID)
                if x and y and u and v and (x ~= u or y ~= v) then
                    local dx, dy = u - x, v - y
                    local length = math.sqrt(dx * dx + dy * dy)
                    local _, _, _, _, start, finish = Plate.Clip(x, y, u, v, l, t, r, b)
                    if start then
                        local first = math.ceil((travelled + start * length) / spacing)
                        local last = math.floor((travelled + finish * length) / spacing)
                        for sample = first, last do
                            local f = (sample * spacing - travelled) / length
                            Keep(x + dx * f, y + dy * f, .6)
                        end
                    end
                    travelled = travelled + length
                end
                x, y = u, v
            end
            Keep(x, y, .6)
        end
    end
    return points
end

-- Register each visit's recorded geometry against the printed chart.
function RouteMap.OutingHeat(visits, first, last, geography, aspect)
    local points, maps, chartVisits = {}, {}, {}
    local l, t, r, b = 1, 1, 0, 0
    local function At(mapID, x, y)
        if geography then return geography.project(mapID, x, y) end
        return x, y
    end
    for i = first, last do
        local visit = visits[i]
        maps[visit.mapID] = true
        chartVisits[#chartVisits + 1] = visit
        local geometry = RouteMap.VisitGeometry(visit)
        local seen = {}
        local function Collect(path)
            for k = 1, #path, 2 do
                local x, y = At(visit.mapID, path[k], path[k + 1])
                if x then
                    local row = seen[x]
                    if not row then row = {}; seen[x] = row end
                    if not row[y] then
                        row[y] = true
                        points[#points + 1], points[#points + 2] = x, y
                        l, t, r, b = math.min(l, x), math.min(t, y), math.max(r, x), math.max(b, y)
                    end
                end
            end
        end
        Collect(geometry.points)
        for _, path in ipairs(geometry.paths) do Collect(path) end
    end
    if #points == 0 then return nil end

    -- Native visits span their map. On a continent or world chart, size the
    -- field around the outing so nearby locations still separate when zoomed.
    if geography then
        local span = math.max((r - l) * aspect, b - t, .05)
        local cx, cy = (l + r) / 2, (t + b) / 2
        local dx = math.max((r - l) / 2, .25 * span / aspect) + .10 * span / aspect
        local dy = math.max((b - t) / 2, .25 * span) + .10 * span
        l, t, r, b = math.max(0, cx - dx), math.max(0, cy - dy), math.min(1, cx + dx), math.min(1, cy + dy)
    else
        l, t, r, b = 0, 0, 1, 1
    end
    local w, h = r - l, b - t
    local engine, plans = Cartography.Engine.New(), {}
    local map = Paint.NativeSource({}, "ivory", w * aspect, h, 50)
    local data = { bounds = { l, t, r, b }, map = map }
    data.radius = math.max(3, math.floor(math.min(map.width, map.height) * .026 + .5))
    local precincts, locations, missingPrecincts, nativeBlocks, blockSnapshot, blockPlans
    local function Project(x, y)
        return (x - l) / w * map.width, (y - t) / h * map.height
    end
    local density, densityRadius
    local function FieldFor(radius)
        if densityRadius ~= radius then
            local samples = RouteMap.DensityPoints(chartVisits, function(x, y, mapID)
                local u, v = At(mapID, x, y)
                if u and v then return Project(u, v) end
            end, { 0, 0, map.width, map.height }, radius / 2)
            -- The lowest printed band is .7; even a lone observed point
            -- should leave a mark. Road samples stay weaker than stops.
            for _, point in ipairs(samples) do point.w = 2 * point.w end
            -- Every chart owns its engine. Its radius and step distinguish
            -- cached plans for this one fixed set of recorded visits.
            density, densityRadius = { points = samples, key = "outing" }, radius
        end
        return density
    end
    local function BlockSource(grid)
        local cells = {}
        for i = 1, #points, 2 do
            local col = math.max(0, math.min(grid - 1, math.floor((points[i] - l) / w * grid)))
            local row = math.max(0, math.min(grid - 1, math.floor((points[i + 1] - t) / h * grid)))
            local cell = row * grid + col
            cells[cell] = (cells[cell] or 0) + 1
        end
        return Paint.NativeSource(cells, "blocks", w * aspect, h, grid)
    end
    local function PreparePrecincts()
        locations, precincts = { points = {}, total = #points / 2 }, {}
        for i = 1, #points, 2 do
            local x, y = Project(points[i], points[i + 1])
            locations.points[#locations.points + 1] = { x = x, y = y, w = 1 }
        end
        for mapID in pairs(maps) do
            local count = #precincts
            for _, precinct in ipairs(ns.UI.MapArt.Precincts(mapID)) do
                local poly, xmin, ymin, xmax, ymax = {}, math.huge, math.huge, -math.huge, -math.huge
                for _, p in ipairs(precinct.poly) do
                    local x, y = At(mapID, p[1], p[2])
                    if x then
                        x, y = Project(x, y)
                        poly[#poly + 1] = { x, y }
                        xmin, ymin, xmax, ymax = math.min(xmin, x), math.min(ymin, y), math.max(xmax, x), math.max(ymax, y)
                    end
                end
                if #poly == #precinct.poly then
                    precincts[#precincts + 1] = { poly = poly, x = xmin, y = ymin, w = xmax - xmin, h = ymax - ymin }
                end
            end
            if #precincts == count then missingPrecincts = true end
        end
    end
    function data:Plan(style, step, radius, window)
        if style ~= "blocks" then
            radius = radius or self.radius
            return map, engine:Runs(FieldFor(radius), map, radius, step, window)
        end
        if not precincts then PreparePrecincts() end
        if missingPrecincts then return map, nil end
        if not plans[step] then
            plans[step] = Cartography.Engine.PrecinctRuns(locations, precincts, map.width, map.height, step)
        end
        return map, plans[step]
    end
    function data:NativePlan(style, step, gridStep, radius, window)
        if style == "blocks" then
            if not precincts then PreparePrecincts() end
            -- Use one grid when a visited map has no precincts, so its
            -- places are represented along with the other visits.
            if missingPrecincts then
                if not nativeBlocks then
                    -- Keep fine blocks around sparse activity, with the
                    -- standard grid as a bounded fallback for broad coverage.
                    nativeBlocks, blockSnapshot = BlockSource(100)
                    if not blockSnapshot then nativeBlocks, blockSnapshot = BlockSource(50) end
                    blockPlans = {}
                end
                if not blockPlans[gridStep] then
                    blockPlans[gridStep] = engine:BuildNative(nativeBlocks, blockSnapshot, style, gridStep)
                end
                return nativeBlocks, blockPlans[gridStep]
            end
        end
        local source, commands = self:Plan(style, step, radius, window)
        return source, { native = true, style = style, commands = commands }
    end
    return data
end

local function OutingHeatScale(map, box)
    local window = box.window
    return math.max(box.w / ((window[3] - window[1]) * map.width),
        box.h / ((window[4] - window[2]) * map.height))
end

local function OutingHeatStep(scale)
    return math.max(1, math.min(3, math.floor(1.4 / scale)))
end

-- Keep the positive bands, including the fully coloured band of Finished
-- Map, for a host that must merge several overlapping zone charts.
function RouteMap.CompileOutingBands(data, style, kit, box, coarseness)
    local step = OutingHeatStep(OutingHeatScale(data.map, box)) * coarseness
    while true do
        local map, plan = data:NativePlan(style, step, coarseness)
        local regions = Paint.Compile(map, { native = true, style = style, commands = plan.commands, bandsOnly = true },
            kit, box)
        if regions then return regions end
        local ceiling = math.max(map.width, map.height)
        if step >= ceiling then return end
        step = math.min(ceiling, math.ceil(step * 1.35))
    end
end

function RouteMap.PrintOutingHeat(data, paint, window, box, style, art, kit)
    paint.available = false
    local l, t, r, b = unpack(data.bounds)
    local w, h = r - l, b - t
    box.window = { (window[1] - l) / w, (window[2] - t) / h, (window[3] - l) / w, (window[4] - t) / h }
    local scale = OutingHeatScale(data.map, box)
    local step, ceiling = OutingHeatStep(scale), math.max(data.map.width, data.map.height)
    if style ~= "blocks" and scale > 1.4 then step = scale > 2.8 and .25 or .5 end
    -- Keep heat legible at a glance and close to its source at detail zoom.
    -- Whole field pixels keep panning stable and bound the plan cache.
    local radius = math.max(3, math.min(data.radius, math.floor(14 / scale + .5)))
    local function Draw(compile)
        local resolution, grid = step, 1
        while true do
            local regions, reason = compile(resolution, grid)
            if regions then return paint:Draw(regions) end
            if reason ~= "geometry-budget" or resolution >= ceiling then return false end
            resolution = resolution < 1 and resolution * 2 or math.min(ceiling, math.ceil(resolution * 1.35))
            grid = grid + 1
        end
    end
    local prepared = art and #art > 0 and Paint.HasOutingArt()
    if prepared then
        for _, sample in ipairs(art) do
            if not Paint.OutingFile(sample.file, "draft") then prepared = false; break end
        end
    end
    if prepared and Draw(function(resolution)
        local map, commands = data:Plan(style, resolution, radius, box.window)
        if commands then return Paint.OutingRegions(map, commands, style, box, art) end
    end) then
        for _, sample in ipairs(art) do sample.texture:Hide() end
        paint.available = true
        return true
    end

    -- Style the client terrain in place when prepared art cannot cover the map.
    paint.available = Draw(function(resolution, grid)
        local map, plan = data:NativePlan(style, resolution, grid, radius, box.window)
        return Paint.Compile(map, plan, kit, box)
    end)
    if not paint.available then paint:Clear() end
    return paint.available
end

function RouteMap.OutingRange(visits, index)
    local visit = visits[index]
    if not visit then return end
    local first, last = index, index
    while first > 1 and visits[first - 1].outing == visit.outing do first = first - 1 end
    while last < #visits and visits[last + 1].outing == visit.outing do last = last + 1 end
    return first, last
end

function RouteMap.Key(visits, index, overview, day)
    local first, last = index, index
    if overview then first, last = RouteMap.OutingRange(visits, index) end
    if overview and day then first, last = 1, #visits end
    local hasRoad, hasNote = false, false
    for i = first, last do
        local visit = visits[i]
        local roads = overview and #RouteMap.VisitGeometry(visit).paths or #visit.sheet.roads
        hasRoad = hasRoad or roads > 0
        if not overview then
            for _, moment in ipairs(visit.moments) do
                if moment.kind == "travelnote" then hasNote = true; break end
            end
        end
    end
    local words = {}
    if overview then words[#words + 1] = L["Numbered pins show visit order. Choose one to open the zone map."] end
    if hasRoad then
        words[#words + 1] = L["Ink lines trace your road."]
        words[#words + 1] = L["Arrows show direction."]
    end
    if hasNote then words[#words + 1] = L["Paper slips mark your road notes."] end
    return table.concat(words, " ")
end

function RouteMap.VisitLabel(visit, number)
    local name = ns.MapName(visit.mapID) or Fmt(L["Map %s"], visit.mapID)
    return number and Fmt(L["%1$d. %2$s##visit on map"], number, name) or name
end

local function VisitLandmarks(visit)
    local zone = ns.MapName(visit.mapID)
    local first, last
    for _, stop in ipairs(visit.sheet.stops) do
        local name = stop.subZone
        if type(name) == "string" and name ~= "" and name ~= zone then
            first, last = first or name, name
        end
    end
    if first == last then return first end
    return Fmt(L["Stops at %1$s and %2$s"], first, last)
end

function RouteMap.ShowOnWorldMap(view, visits, index, currentVisits, select, day)
    local first, last = RouteMap.OutingRange(visits, index)
    if not first then return end
    if day then first, last = 1, #visits end
    local owner, book, generation = ns.ownGUID, ns.db, ns.wipeGeneration
    local function OnStop(i)
        if owner ~= ns.ownGUID or book ~= ns.db or generation ~= ns.wipeGeneration then return end
        local stop = visits[i]
        ns.UI.ShowJournal(nil, view)
        for k, visit in ipairs(currentVisits() or {}) do
            if visit.mapID == stop.mapID and visit.from == stop.from then select(k); return end
        end
    end
    local function Finished(ok, reason)
        if ok and visits == currentVisits() and ns.UI.JournalShowing(view) then
            ns.UI.CloseJournal()
        elseif not ok and reason then
            ns.Print(reason)
        end
    end
    local ok, reason = ns.UI.OpenMap.Show(visits, first, last, OnStop, Finished, index)
    if not ok then Finished(false, reason) end
end

-- Find the closest shared local chart before trying the world map.
local function MapChain(id)
    local order, seen = {}, {}
    while type(id) == "number" and id > 0 and not seen[id] do
        local ok, info = pcall(C_Map.GetMapInfo, id)
        info = ok and ns.Plain(info)
        local kind = info and ns.Plain(info.mapType)
        if type(kind) ~= "number" or kind < 2 then break end
        order[#order + 1], seen[id] = id, true
        if kind == 2 then break end
        id = ns.Plain(info.parentMapID)
    end
    return order, seen
end

local function Rect(left, right, top, bottom)
    if Point(left, top) and Point(right, bottom) and left < right and top < bottom then
        return { left, top, right, bottom }
    end
end

local function MapRect(id, parent)
    if id == parent then return { 0, 0, 1, 1 } end
    if C_Map.GetMapRectOnMap then
        local ok, l, r, t, b = pcall(C_Map.GetMapRectOnMap, id, parent)
        if ok then
            local rect = Rect(ns.Plain(l), ns.Plain(r), ns.Plain(t), ns.Plain(b))
            if rect then return rect end
        end
    end
    return Rect(ns.UI.MapArt.TerrainRect(id, parent))
end

local function WorldRect(id, chain)
    local rect = MapRect(id, AZEROTH)
    if rect then return rect end
    -- Some clients only provide the zone and continent rectangles separately.
    local continent = #chain > 1 and chain[#chain]
    local world = continent and MapRect(continent, AZEROTH)
    local localRect = world and MapRect(id, continent)
    if localRect then
        local w, h = world[3] - world[1], world[4] - world[2]
        return { world[1] + localRect[1] * w, world[2] + localRect[2] * h,
            world[1] + localRect[3] * w, world[2] + localRect[4] * h }
    end
end

function RouteMap.Geography(visits, first, last)
    if not C_Map or not C_Map.GetMapInfo or not visits[first] then return nil end
    local chains, candidates = {}
    for i = first, last do
        local id = visits[i].mapID
        if not chains[id] then
            local chain, ancestors = MapChain(id)
            candidates = candidates or chain
            chains[id] = { order = chain, ancestors = ancestors }
        end
    end
    candidates[#candidates + 1] = AZEROTH
    for _, parent in ipairs(candidates) do
        local rects = {}
        local complete = true
        for id, chain in pairs(chains) do
            if parent == AZEROTH then
                rects[id] = WorldRect(id, chain.order)
            elseif chain.ancestors[parent] then
                rects[id] = MapRect(id, parent)
            end
            if not rects[id] then complete = false; break end
        end
        if complete then
            return { mapID = parent, project = function(id, x, y)
                local r = rects[id]
                if r and Point(x, y) then
                    return r[1] + x * (r[3] - r[1]), r[2] + y * (r[4] - r[2])
                end
            end }
        end
    end
end

function RouteMap.FitText(visits, index, overview)
    local first, last = RouteMap.OutingRange(visits, index)
    if not overview and first and first < last and not RouteMap.Geography(visits, first, last) then
        return L["Fit visit"], L["These visits have no shared map."]
    end
    return L["Fit outing"]
end

local function ClipStay(seg, from, to)
    if from == seg.from and to == seg.to then return seg end
    local stay = {}
    for key, value in pairs(seg) do stay[key] = value end
    stay.from, stay.to, stay.act = from, to, nil
    stay.reviewSource = seg
    local span = seg.to - seg.from
    if type(seg.seconds) == "number" and span > 0 then
        stay.seconds = seg.seconds * (to - from) / span
    end
    return stay
end

local function AtEnd(seg, start, at, whole)
    -- Give the map the observed local endpoint. Boat vertices are known
    -- in order only, so include the observed local track for a whole trip.
    local level = start and seg.levelFrom or seg.levelTo
    return { kind = seg.kind, from = at, to = at, levelFrom = level, levelTo = level, reviewSource = seg,
        trip = seg.kind == "flight" and seg or nil,
        mapID1 = seg.mapID1, mapID2 = seg.mapID2,
        x1 = start and seg.x1 or nil, y1 = start and seg.y1 or nil,
        x2 = not start and seg.x2 or nil, y2 = not start and seg.y2 or nil,
        pts1 = whole and start and seg.pts1 or nil, pts2 = whole and not start and seg.pts2 or nil }
end

local function Sheet(mapID)
    return { mapID = mapID, roads = {}, stops = {}, dungeons = {}, flights = {}, boats = {}, pins = {}, meetings = {} }
end

local function Put(visit, item)
    local sheet, value = visit.sheet, item.value
    if item.field == "moments" then
        visit.moments[#visit.moments + 1] = value
        local kind = value.kind
        if kind == "level" and type(value.level) == "number" then
            sheet.pins[#sheet.pins + 1] = { at = value.t, x = value.x, y = value.y, level = value.level, moment = value }
        elseif kind == "session" or kind == "fight" or kind == "note" then
            sheet.meetings[#sheet.meetings + 1] = value
        end
    else
        local list = sheet[item.field]
        list[#list + 1] = value
    end
    visit.to = math.max(visit.to, item.to)
end

function RouteMap.Build(journey, scope, moments, owner, outing)
    local visits = {}
    if not scope or type(scope.from) ~= "number" or type(scope.to) ~= "number" or scope.from >= scope.to then
        return visits
    end
    local evidence, context, unplaced = {}, {}, {}
    local part = { scope = scope, outing = outing or scope, owner = owner, unplaced = unplaced, first = 1 }
    visits.reviewParts = { part }
    local function Add(mapID, from, to, field, value)
        if not (type(mapID) == "number" and mapID > 0 and mapID % 1 == 0 and value) then return end
        evidence[#evidence + 1] = { mapID = mapID, from = from, to = to, order = #evidence + 1,
            field = field, value = value }
    end
    local function InScope(at)
        return type(at) == "number" and at >= scope.from and at < scope.to
    end
    local function Instant(mapID, at, field, value)
        Add(mapID, at, math.min(scope.to, at + 1), field, value)
    end
    for _, seg in ipairs(Journey.All(journey)) do
        local kind = seg.kind
        if kind == "flight" or kind == "boat" then
            local field = kind == "boat" and "boats" or "flights"
            local whole = kind == "boat" and InScope(seg.from) and InScope(seg.to)
            local function Endpoint(start, at, mapID, x, y)
                if not InScope(at) then return end
                if Placed(mapID, x, y) then
                    Instant(mapID, at, field, AtEnd(seg, start, at, whole))
                else
                    unplaced[#unplaced + 1] = { kind = kind .. (start and "-depart" or "-arrive"), t = at, seg = seg }
                end
            end
            Endpoint(true, seg.from, seg.mapID1, seg.x1, seg.y1)
            Endpoint(false, seg.to, seg.mapID2, seg.x2, seg.y2)
        elseif type(seg.from) == "number" and type(seg.to) == "number" then
            local from, to = math.max(scope.from, seg.from), math.min(scope.to, seg.to)
            if kind == "road" then
                if from == seg.from and to == seg.to then
                    Add(seg.mapID, from, to, "roads", Journey.RoadWithin(seg, from, to))
                elseif InScope(seg.from) or InScope(seg.to) then
                    -- Historic roads keep an ordered line with times for the
                    -- two ends only. A dated slice can place the known sample,
                    -- but cannot assign the intervening vertices to that date.
                    local points = Journey.Points(seg)
                    local function End(at, x, y)
                        if InScope(at) and Point(x, y) then
                            Instant(seg.mapID, at, "moments", { kind = "road-end", t = at, mapID = seg.mapID,
                                x = x, y = y, seg = seg })
                        end
                    end
                    End(seg.from, points[1], points[2])
                    End(seg.to, points[#points - 1], points[#points])
                end
            elseif kind == "stop" or kind == "dungeon" then
                local field = kind == "stop" and "stops" or "dungeons"
                if not Placed(seg.mapID, seg.x, seg.y) then
                    if from < to or (seg.from == seg.to and InScope(seg.from)) then
                        unplaced[#unplaced + 1] = { kind = kind, t = from, to = to, seg = seg }
                    end
                elseif from < to then
                    Add(seg.mapID, from, to, field, ClipStay(seg, from, to))
                elseif seg.from == seg.to and InScope(seg.from) then
                    Instant(seg.mapID, seg.from, field, seg)
                end
            end
        end
    end
    for _, record in ipairs(Journey.List(journey, "memorablePlaceVisits")) do
        if InScope(record.t) and Point(record.x, record.y) and ns.MemorablePlaces.Known(record.mapID, record.placeID)
            and ns.Custom.Read(record) == record and type(record.subZone) == "string" and record.subZone ~= "" then
            Instant(record.mapID, record.t, "moments", { kind = "landmark-study", t = record.t, mapID = record.mapID,
                x = record.x, y = record.y, seg = record })
        end
    end
    for _, moment in ipairs(moments or {}) do
        if moment.kind ~= "road" and InScope(moment.t) then
            if not Placed(moment.mapID, moment.x, moment.y) then
                if not moment.contextOnly then unplaced[#unplaced + 1] = moment end
            elseif moment.contextOnly and not moment.mapObservation then
                context[#context + 1] = moment
            else
                Instant(moment.mapID, moment.t, "moments", moment)
            end
        end
    end
    table.sort(evidence, function(a, b)
        if a.from ~= b.from then return a.from < b.from end
        return a.order < b.order
    end)

    local at, simultaneous
    for _, item in ipairs(evidence) do
        local latest = visits[#visits]
        if item.from ~= at then
            at, simultaneous = item.from, {}
            -- A mark at the last reading can belong to the map just left
            -- when the next map begins in the same second.
            if latest and latest.to >= at then simultaneous[latest.mapID] = latest end
        end
        local visit = simultaneous[item.mapID]
        if not visit then
            visit = latest
            if not visit or visit.mapID ~= item.mapID then
                visit = { mapID = item.mapID, from = at, to = item.to, sheet = Sheet(item.mapID), moments = {} }
                visits[#visits + 1] = visit
            end
            simultaneous[item.mapID] = visit
        end
        Put(visit, item)
    end
    -- A routine observation can annotate the most recent same-zone visit,
    -- including its final sampling gap, without extending the recorded road.
    for _, moment in ipairs(context) do
        for i = #visits, 1, -1 do
            local visit = visits[i]
            if visit.mapID == moment.mapID and visit.from <= moment.t then
                if moment.t <= visit.to + Journey.T.roadSampleGap then
                    local at = #visit.moments
                    while at > 0 and visit.moments[at].t > moment.t do at = at - 1 end
                    table.insert(visit.moments, at + 1, moment)
                end
                break
            end
        end
    end
    part.last = #visits
    return visits
end

local function AppendVisits(visits, piece, outing, number)
    local offset = #visits
    for _, part in ipairs(piece.reviewParts or {}) do
        part.first, part.last = part.first + offset, part.last + offset
        visits.reviewParts[#visits.reviewParts + 1] = part
    end
    for _, visit in ipairs(piece) do
        visit.outing = outing
        visit.key = ("visit:%d:%d:%d"):format(number, visit.mapID, visit.from)
        visits[#visits + 1] = visit
    end
end

-- A continued chapter can contain disjoint play ranges. Its bounding
-- times alone do not identify observations belonging to that chapter.
local function BuildScope(journey, scope, moments, owner)
    if not scope.chapterRanges or #scope.chapterRanges < 2 then
        return RouteMap.Build(journey, scope, moments, owner)
    end
    local visits = { reviewParts = {} }
    for i, range in ipairs(scope.chapterRanges) do
        local from, to = math.max(scope.from, range.from), math.min(scope.to, range.to)
        if from < to then
            AppendVisits(visits, RouteMap.Build(journey, { from = from, to = to }, moments, owner, scope), scope, i)
        end
    end
    return visits
end

function RouteMap.ScopeVisits(journey, scope, ctx)
    local moments = ns.JourneyRecap.Moments(journey, scope, ctx, "review")
    return BuildScope(journey, scope, moments, ctx.me)
end

function RouteMap.ScopedHeat(mapID, scope, moments, aspect)
    local visits = {}
    for _, visit in ipairs(BuildScope(Journey.Mine(), scope, moments, ns.ownGUID)) do
        if visit.mapID == mapID then visits[#visits + 1] = visit end
    end
    return RouteMap.OutingHeat(visits, 1, #visits, nil, aspect)
end

-- A chapter can continue for several dates. Draw the selected date's
-- recorded section and preserve the link from each visit to its chapter.
function RouteMap.DayVisits(journey, day, ctx)
    local visits = { reviewParts = {} }
    local recap = ns.JourneyRecap
    for i, outing in ipairs(day.outings) do
        local dated = ns.JourneyDays.ChapterDate(day, outing)
        for _, range in ipairs(dated.ranges or { dated }) do
            local piece = day.pieces and day.pieces[i]
            if not piece or piece.from ~= range.from or piece.to ~= range.to then
                piece = recap.Gather(journey, range.from, range.to, ctx)
                local reached = dated.reached
                if reached and reached.at >= range.from and reached.at < range.to then
                    piece.reached, piece.level = reached, dated.level
                end
            end
            local moments = recap.Moments(journey, piece, ctx, "review")
            AppendVisits(visits, RouteMap.Build(journey, piece, moments, ctx.me, outing), outing, i)
        end
    end
    return visits
end

Plate.RegisterMark("road-end", {
    order = 71.1, cap = 12, count = "roadEndpoints", radius = 4, halo = 10, hover = 12,
    tip = function(moment, now) return L["Recorded road point"], { Text.When(moment.t, nil, now) } end,
    draw = function(kit, x, y)
        kit.Dot(kit.ink, x, y, 5, kit.INK_STRONG, 1)
    end,
})

Plate.RegisterMark("landmark-study", {
    order = 71.2, cap = 16, count = "landmarkStudies", radius = 5, halo = 12, hover = 14,
    tip = function(moment, now) return Text.Written(moment.seg.subZone), { Text.When(moment.t, nil, now) } end,
    draw = function(kit, x, y)
        kit.Dot(kit.ink, x, y, 8, kit.INK_STRONG, 1)
        kit.Dot(kit.inner, x, y, 4, kit.P, 1)
    end,
})

function RouteMap.MomentRecord(moment)
    local spec = ns.JourneyRecap.MOMENTS[moment.sourceKind or moment.kind]
    local record = spec and spec.field and moment[spec.field]
        or moment.note or moment.mark or moment.session or moment.first or moment.reached or moment.seg
    if type(record) == "table" then return ns.UI.JourneyText.Narrative.Source(record) end
end

local function Source(moment)
    local record = RouteMap.MomentRecord(moment)
    if record and record.marker and type(record.ref) == "string" then return record.ref end
    return record
end

function RouteMap.MatchMoment(visit, prior)
    if not prior then return nil end
    local source = Source(prior)
    for _, moment in ipairs(visit.moments) do
        if (moment.sourceKind or moment.kind) == (prior.sourceKind or prior.kind) and moment.guid == prior.guid then
            if source then
                if source == Source(moment) then return moment end
            elseif moment.kind == prior.kind and moment.t == prior.t and moment.x == prior.x and moment.y == prior.y then
                return moment
            end
        end
    end
end

-- A visit can span a gap on the same map. Pick a chapter's visit from
-- the observations it actually contains, not from the bounding times.
local visitPaths = { "roads", "stops", "dungeons", "flights", "boats" }
function RouteMap.VisitForChapter(visits, chapter)
    local function Overlaps(from, to)
        if from == to then return from >= chapter.from and from < chapter.to end
        return from < chapter.to and to > chapter.from
    end
    local fallback
    local mapID = chapter.passage and chapter.passage.mapID
    for i, visit in ipairs(visits) do
        if visit.from < chapter.to and visit.to > chapter.from then
            local recorded
            for _, field in ipairs(visitPaths) do
                for _, segment in ipairs(visit.sheet[field]) do
                    if Overlaps(segment.from, segment.to) then recorded = true; break end
                end
                if recorded then break end
            end
            if not recorded then
                for _, moment in ipairs(visit.moments) do
                    if not moment.contextOnly and Overlaps(moment.t, moment.t) then recorded = true; break end
                end
            end
            if recorded then
                if not mapID or visit.mapID == mapID then return i end
                fallback = fallback or i
            end
        end
    end
    return fallback
end

function RouteMap.MomentTitle(moment, page)
    local kind, now = moment.kind, page.now or ns.Now()
    if kind == "road" or kind == "arrive" or kind == "stay" then return nil end
    local spec = Plate.MARKS[kind]
    local itineraryTitle = spec and spec.itineraryTitle and spec.itineraryTitle(moment)
    if itineraryTitle then return itineraryTitle end
    if spec and spec.tip then
        local title, lines = spec.tip(moment, now)
        if kind == "travelnote" and lines and lines[1] and lines[1] ~= "" then return lines[1] end
        return title
    end
    if kind == "level" and moment.level then return Fmt(L["Level %d"], moment.level) end
    if kind == "boat" then return Text.Boats({ moment }, now) end
    if kind == "dungeon" then return moment.name end
    if kind == "death" then return L["Died here"] end
    if kind == "first" then return Text.FirstSeen(moment.first or moment, now) end
    if kind == "session" then
        local name = moment.guid and Text.Short(moment.guid)
        return name and Fmt(L["With %s"], name)
    end
    if kind == "fight" or kind == "note" then return Text.Meeting(moment, now, page.fights) end
end

function RouteMap.Items(page)
    local items, route = {}, page.routeMap
    local function Add(text, font, action, key, current)
        local height = 24
        if page.measure then
            page.measure:SetFontObject(font)
            page.measure:SetText(text)
            height = math.max(height, math.ceil(page.measure:GetStringHeight() or 0) + Diary.ENTRY.para)
        end
        local item = { text = text, font = font, height = height, action = action, routeKey = key, current = current }
        items[#items + 1] = item
        return item
    end
    if not route or #route.visits == 0 then
        Add(L["Nothing of your road is on this map yet."], FONT.body)
        if not route then return items end
    end
    if route.phase then
        Add(Diary.ChapterLabel(route.phase), FONT.strong)
    elseif route.canScope then
        Add(route.chapterOnly and L["This chapter"] or L["Whole day"], FONT.faded)
    end
    local lastDay
    local first, last = RouteMap.OutingRange(route.visits, route.index)
    for i, visit in ipairs(route.visits) do
        local day = date("%Y-%m-%d", visit.from)
        if day ~= lastDay then
            Add(Format.DayLabel(visit.from, page.now), FONT.faded)
            lastDay = day
        end
        local current = i == route.index
        local key = "route:" .. visit.mapID .. ":" .. visit.from
        local number = first and first < last and first <= i and i <= last and i - first + 1
        local name = RouteMap.VisitLabel(visit, number)
        local label = Fmt(L["%1$s, %2$s"], Format.Clock(visit.from), name)
        local landmarks = VisitLandmarks(visit)
        if landmarks then label = label .. "\n" .. landmarks end
        Add(label, FONT.strong, function() Diary.SelectRouteVisit(i) end, key, current)
        if current then
            local owner = page.ctx and page.ctx.me
            if owner and owner == ns.ownGUID and not page.tourReading and not ns.dbReadOnly then
                local noteDay, mapID = ns.DayStart(visit.from), visit.mapID
                local memory = ns.JournalMemories.Get(owner, noteDay, mapID)
                local note = memory and memory.note
                Add(note and note:gsub("|", "||") or L["Write a note for this place"],
                    note and FONT.noteWritten or FONT.body, function() Diary.WritePlaceNote(owner, noteDay, mapID) end,
                    key .. ":place-note")
            end
            local seen = {}
            for _, moment in ipairs(visit.moments) do
                local title = RouteMap.MomentTitle(moment, page)
                if type(title) == "string" and title ~= "" then
                    local sameDay = date("%Y-%m-%d", moment.t) == day
                    local when = sameDay and Format.Clock(moment.t) or Format.At(moment.t, page.now)
                    local mk = key .. ":" .. moment.kind .. ":" .. moment.t .. ":" .. moment.x .. ":" .. moment.y
                        .. ":" .. (moment.guid or "")
                    seen[mk] = (seen[mk] or 0) + 1
                    Add(Fmt(L["%1$s, %2$s"], when, title), FONT.body,
                        function() Diary.SelectRouteVisit(i, moment) end, mk .. ":" .. seen[mk], moment == route.moment)
                end
            end
        end
    end
    if route.day and not route.phase then
        local chapter = Diary.OpenPieceOf(route.day)
        if chapter then
            local phases = ns.JourneyDays.Passages(chapter, Journey.Mine(), page.ctx)
            local heading
            if #phases > 1 then
                for _, phase in ipairs(phases) do
                    if Diary.PassageHasRoute(phase) then
                        if not heading then
                            Add(L["Passages"], FONT.faded)
                            heading = true
                        end
                        local item = Add(Diary.ChapterLabel(phase), FONT.body,
                            function() Diary.SelectRoutePassage(phase) end)
                        item.chapterKey = "passage-route:" .. phase.from
                    end
                end
            end
        end
        local chapters = Diary.PiecesOf(route.day)
        if #chapters > 0 then Add(L["Chapters"], FONT.faded) end
        for k, chapter in ipairs(chapters) do
            local heading = route.day.chapterHeadings and route.day.chapterHeadings[k]
            local label = Diary.ChapterLabel(chapter, false, heading)
            if not RouteMap.VisitForChapter(route.dayVisits, chapter) then
                label = label .. "\n" .. L["No route recorded"]
            end
            local index = k
            local item = Add(label, FONT.body, function() Diary.OpenChapter(route.day.index, index) end, nil, page.piece == k)
            item.chapterKey = "map-chapter:" .. chapter.from
        end
    end
    return items
end
