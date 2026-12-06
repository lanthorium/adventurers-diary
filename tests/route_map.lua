local T = ...
local mock, Check, Eq, Section = T.mock, T.Check, T.Eq, T.Section
local ns = T.Boot()
C_Map = setmetatable({}, { __index = C_Map })
local J, Diary, Pad = ns.Journey, ns.UI.YourDiary, ns.UI.Pad
local RouteMap = Diary.RouteMap
local home, away = 1412, 1413

local function NativeHeat(plate, style)
    local paint = plate and plate.cartography
    if not (paint and paint.available) then return end
    local alphas = {}
    for band = 0, 3 do
        local _, _, _, alpha = ns.UI.Cartography.Paint.NativeInk(style, band)
        if alpha then alphas[alpha] = true end
    end
    for _, texture in ipairs(paint.over) do
        local color = texture.recorded.calls.SetColorTexture
        if texture:IsShown() and color and alphas[color[4]] then return texture end
    end
end

local function Road(mapID, from, to, pts, level)
    return { kind = "road", mapID = mapID, from = from, to = to, pts = J.PackPoints(pts),
        levelFrom = level or 10, levelTo = level or 10 }
end

Section("ordered visits use only geometry and moments within the scope")
local road = Road(home, 100, 120, { 0.1, 0.5, 0.3, 0.5, 0.5, 0.7 })
road.act = { deaths = 1 }
local later = Road(home, 123, 125, { 0.58, 0.6, 0.6, 0.6 })
local flight = { kind = "flight", from = 126, to = 130, levelFrom = 10, levelTo = 10,
    mapID1 = home, x1 = 0.64, y1 = 0.6, mapID2 = away, x2 = 0.1, y2 = 0.4 }
local foreign = Road(away, 130, 138, { 0.1, 0.4, 0.2, 0.5 })
local returned = Road(home, 140, 160, { 0.3, 0.4, 0.5, 0.4 })
local degenerate = Road(9999, 145, 149, { 0.4, 0.4, 0.4, 0.4 })
local moment = { kind = "travelnote", t = 130, mapID = away, x = 0.15, y = 0.45 }
local edge = { kind = "travelnote", t = 150, mapID = home, x = 0.5, y = 0.4 }
local visits = RouteMap.Build({ segments = { road, later, flight, foreign, returned, degenerate } },
    { from = 105, to = 150 }, { moment, edge })
Eq(#visits, 3, "the route keeps the return and drops a zero-length drawing")
Eq(visits[1].mapID, home, "departure zone first")
Eq(visits[2].mapID, away, "flight arrival and road stay on their zone")
Eq(visits[3].mapID, home, "returning creates another visit to the same zone")
Eq(visits[1].from, 120, "the first known endpoint falls within the scope")
Eq(visits[3].from, 140, "the return keeps its observed departure point")
Eq(#visits[3].sheet.roads, 0, "the other end of the return is outside the scope")
Eq(#visits[1].sheet.roads, 1, "an older undated stretch supplies a point rather than an interpolated line")
local endpoint = visits[1].moments[1]
Eq(endpoint.kind, "road-end", "the road's real endpoint is marked")
Eq(endpoint.x, J.Points(road)[5], "the endpoint uses the recorded position")
Eq(endpoint.t, road.to, "the endpoint retains the real timestamp")
Eq(endpoint.seg, road, "the mark leads back to the original road evidence")
Eq(visits[1].sheet.roads[1], later, "a complete stretch retains its saved record")
Eq(visits[2].moments[1], moment, "the map gets the exact moment at a shared timestamp")
Eq(#visits[3].moments, 1, "only the known endpoint remains when the later note is outside the view")
Eq(visits[1].sheet.flights[1].x2, nil, "departure keeps only its observed local point")
Eq(visits[2].sheet.flights[1].x1, nil, "arrival has no line back to the other map")
Eq(visits[2].sheet.flights[1].x2, flight.x2, "the arrival point is still available")
Eq(#RouteMap.Build(nil, { from = 105, to = 150 }, { moment }), 1,
    "a mapped event can be read on its own when there is no saved road")
Eq(#RouteMap.Build(nil, { from = 105, to = 150 }, { edge }), 0, "an unrelated event does not invent a visit")
local combat = { kind = "travel", contextOnly = true, t = 115, mapID = home, x = 0.4, y = 0.6 }
local between = { kind = "travel", contextOnly = true, t = 121, mapID = away, x = 0.4, y = 0.6 }
local after = { kind = "travel", contextOnly = true, t = 122, mapID = home, x = 0.4, y = 0.6 }
local scoped = RouteMap.Build({ segments = { road } }, { from = 105, to = 150 }, { combat, between, after })
Eq(#scoped, 1, "routine combat cannot create a visit around the recorded route")
Eq(scoped[1].moments[1].kind, "road-end", "the known endpoint anchors the visit")
Eq(scoped[1].moments[2], after, "an onset just after the last route sample can still annotate the visit")
Eq(scoped[1].to, 121, "routine combat does not extend the endpoint interval")
Eq(#RouteMap.Build(nil, { from = 105, to = 150 }, { combat }), 0, "a combat start alone does not establish a route")

Section("a close map keeps nearby observations distinct and on their recorded positions")
do
    local Paint = ns.UI.Cartography.Paint
    local function Stop(from, x)
        return { kind = "stop", mapID = home, from = from, to = from + 180, seconds = 180, x = x, y = 0.505 }
    end
    local records = RouteMap.Build({ segments = { Stop(10, .502), Stop(200, .516) } }, { from = 1, to = 400 })
    local field = RouteMap.OutingHeat(records, 1, #records, nil, 1)
    local kit = { Split = function(x, y, r, b, draw) draw(x, y, r, b, 1) end }
    local function Printed(style, left)
        left = left or .46
        local paint = { Draw = function(self, regions) self.regions = regions; return true end }
        Check(RouteMap.PrintOutingHeat(field, paint, { left, .46, left + .10, .56 },
            { x = 0, y = 0, w = 420, h = 420 }, style, nil, kit), style .. " renders on a zoomed client map")
        return function(x, y)
            local px, py = (x - left) * 4200, (y - .46) * 4200
            for _, region in ipairs(paint.regions) do
                if px >= region.x0 and px < region.x1 and py >= region.y0 and py < region.y1 then
                    return region.ink[4]
                end
            end
        end, paint.regions
    end
    local ivory, regions = Printed("ivory")
    Check(ivory(.502, .505) and ivory(.516, .505), "both stops are visible at their recorded coordinates")
    Eq(ivory(.509, .505), nil, "two distinct stops in one former grid cell have clear ground between them")
    Eq(ivory(.502, .515), nil, "a stop leaves background terrain clear a short distance away")
    local smallest = math.huge
    for _, region in ipairs(regions) do
        if region.y0 > 10 and region.y1 < 410 then smallest = math.min(smallest, region.y1 - region.y0) end
    end
    Check(smallest < 3, "the edge of the wash has fine detail on a close map")
    local panned = Printed("ivory", .475)
    Eq(panned(.5034, .505), ivory(.5034, .505), "panning keeps the same heat at the edge of a stop")
    local blocks = Printed("blocks")
    Check(blocks(.502, .505) and blocks(.516, .505), "both stops occupy their own visible Painted Blocks cells")
    Eq(blocks(.501, .515), nil, "the finer block grid does not fill the old 50-by-50 cell")

    records = RouteMap.Build({ segments = {
        Road(home, 10, 30, { .465, .5, .495, .5 }),
        Road(home, 40, 60, { .525, .5, .555, .5 }),
    } }, { from = 1, to = 80 })
    field = RouteMap.OutingHeat(records, 1, #records, nil, 1)
    ivory = Printed("ivory")
    Check(ivory(.48, .5) and ivory(.54, .5), "the wash follows each recorded stretch between its vertices")
    Eq(ivory(.51, .5), nil, "the gap between independent stretches stays clear")
end

Section("a boat puts its own evidence on each zone's visit")
local boat = { kind = "boat", from = 200, to = 260, levelFrom = 10, levelTo = 10,
    mapID1 = home, x1 = 0.4, y1 = 0.6, mapID2 = away, x2 = 0.7, y2 = 0.5,
    pts1 = J.PackPoints({ 0.4, 0.6, 0.42, 0.5 }), pts2 = J.PackPoints({ 0.6, 0.4, 0.7, 0.5 }) }
local gap = RouteMap.Build({ segments = { road, later } }, { from = 100, to = 130 })
Eq(#RouteMap.VisitGeometry(gap[1]).paths, 2, "two wholly included strokes retain the recorded gap")

local crossing = { segments = { boat } }
local itinerary = RouteMap.Build(crossing, { from = 190, to = 280 })
Eq(#itinerary, 2, "the crossing has a departure and an arrival visit")
local departure, arrival = itinerary[1].sheet.boats[1], itinerary[2].sheet.boats[1]
Eq(departure.pts1, boat.pts1, "a fully included crossing keeps the observed departure track")
Eq(departure.pts2, nil, "the departure visit has no arrival geometry")
Eq(arrival.pts2, boat.pts2, "a fully included crossing keeps the observed arrival track")
Eq(#itinerary[2].sheet.flights, 0, "the crossing is not an itinerary flight")
itinerary = RouteMap.Build(crossing, { from = 220, to = 280 })
Eq(#itinerary, 1, "a partial route keeps the one observed endpoint in scope")
arrival = itinerary[1].sheet.boats[1]
Eq(arrival.x2, boat.x2, "the scoped arrival still has its dock")
Eq(arrival.pts2, nil, "a partial route cannot place undated intermediate points")
local dock = { kind = "boat", t = boat.to, mapID = away, x = boat.x2, y = boat.y2, seg = boat }
itinerary = RouteMap.Build(crossing, { from = 190, to = 280 }, { dock })
local itineraryRows = RouteMap.Items({ now = mock.now, routeMap = { visits = itinerary, index = 2 } })
Check(itineraryRows[#itineraryRows].text:find("Boat from Mulgore", 1, true),
    "the itinerary names the boat arrival at the place it was observed")

Section("the itinerary names recorded landmarks and campfire stops")
do
    local function Stop(at, name, x)
        return { kind = "stop", from = at, to = at + 3, mapID = home, subZone = name, x = x, y = 0.5 }
    end
    local journey = { segments = {
        Stop(300, "Red Rocks", 0.2),
        Road(home, 303, 330, { 0.2, 0.5, 0.6, 0.5 }),
        Stop(331, "Bloodhoof Village", 0.6),
        Stop(335, "Mulgore", 0.7),
        Stop(345, "The Rolling Plains", 0.8),
    } }
    local fire = { t = 332, mapID = home, subZone = "Bloodhoof Village" }
    local unknown = { t = 336, mapID = home, subZone = "Mulgore" }
    local moments = {
        { kind = "campfire", t = fire.t, mapID = home, x = 0.6, y = 0.5, campfire = fire },
        { kind = "campfire", t = unknown.t, mapID = home, x = 0.7, y = 0.5, campfire = unknown },
    }
    local scoped = RouteMap.Build(journey, { from = 299, to = 340 }, moments)
    local items = RouteMap.Items({ now = mock.now, routeMap = { visits = scoped, index = 1 } })
    local row, rest, unnamed = items[2], items[3], items[4]
    Check(row.text:find("Stops at Red Rocks and Bloodhoof Village", 1, true), "the visit lists the named landmarks in order")
    Check(not row.text:find("The Rolling Plains", 1, true), "an out-of-scope stop does not label the visit")
    Check(rest.text:find("Campfire at Bloodhoof Village", 1, true), "a fire is named for its recorded stop")
    Check(unnamed.text:find("Sat by a campfire", 1, true), "a fire without a distinct place keeps the basic wording")
    local chosen, selected = nil, Diary.SelectRouteVisit
    Diary.SelectRouteVisit = function(index, moment) chosen = index == 1 and moment end
    rest.action()
    Diary.SelectRouteVisit = selected
    Eq(chosen, moments[1], "the campfire row still opens the original map mark")
end

Section("the adventure overview keeps recorded stretches and registers them on shared map artwork")
do
    local first = RouteMap.VisitGeometry(visits[1])
    Eq(#first.paths, 1, "the overview keeps the entirely recorded stretch")
    Check(math.abs(first.bounds[1] - endpoint.x) < 0.0001, "overview frames the first observed point")
    Eq(first.bounds[3], flight.x1, "the departure end contributes to its local extent")
    Eq(#first.points, 4, "the road end and take-off are separate from the off-map arrival")
    local crossing = RouteMap.VisitGeometry(itinerary[1])
    Eq(#crossing.paths, 1, "the observed boat departure has its own track")
    Check(math.abs(crossing.bounds[3] - 0.42) < 0.001, "the departure crop excludes the far dock")

    local oldRect = C_Map.GetMapRectOnMap
    local parent1, parent2 = mock.mapParents[home], mock.mapParents[away]
    mock.mapParents[home], mock.mapParents[away] = 1414, 1414
    C_Map.GetMapRectOnMap = function(id, parent)
        if parent ~= 1414 then return end
        if id == home then return 0.20, 0.40, 0.35, 0.65 end
        if id == away then return 0.40, 0.70, 0.30, 0.70 end
    end
    local chart = RouteMap.Geography(visits, 1, 3)
    Eq(chart.mapID, 1414, "neighbouring zones share their continent's chart")
    local x, y = chart.project(home, 1, 0.5)
    local u, v = chart.project(away, 0, 0.5)
    Check(math.abs(x - u) < 0.0001 and math.abs(y - v) < 0.0001,
        "positions on the same border line up from both local maps")
    Eq(chart.project(2000, 0.5, 0.5), nil, "no placement for an unregistered map")
    C_Map.GetMapRectOnMap = function(id)
        if id == away then return 0, 0, 0, 0 end
        return 0.2, 0.4, 0.35, 0.65
    end
    Eq(RouteMap.Geography(visits, 1, 3), nil, "empty registration keeps the maps on separate panels")
    mock.mapParents[away] = 0
    C_Map.GetMapRectOnMap = function(_, parent)
        if parent == 1414 then return 0.2, 0.4, 0.35, 0.65 end
    end
    Eq(RouteMap.Geography(visits, 1, 3), nil, "unrelated map trees cannot claim the same ground")
    C_Map.GetMapRectOnMap = function(id, parent)
        if parent == 947 then
            if id == home then return 0.17, 0.25, 0.38, 0.47 end
            if id == away then return 0.70, 0.79, 0.37, 0.48 end
        end
    end
    local world = RouteMap.Geography(visits, 1, 3)
    Eq(world.mapID, 947, "different landmasses use the common Azeroth chart")
    Check(world.project(home, 0.5, 0.5) < world.project(away, 0.5, 0.5),
        "each continent sits in its own registered part of the chart")
    C_Map.GetMapRectOnMap = oldRect
    mock.mapParents[home], mock.mapParents[away] = parent1, parent2
end

Section("the outing map retains registered detail while panning across a zone edge")
do
    local continent = 1414
    local oldRect = C_Map.GetMapRectOnMap
    local oldHomeParent, oldAwayParent = mock.mapParents[home], mock.mapParents[away]
    local oldContinentArt, oldHomeArt = mock.mapArt[continent], mock.mapArt[home]
    local awayLeft = 0.50
    local northSouth
    mock.mapParents[home], mock.mapParents[away], mock.mapArt[continent] = continent, continent, true
    C_Map.GetMapRectOnMap = function(id, parent)
        if parent ~= continent then return end
        if northSouth then
            if id == home then return 0.22, 0.58, 0.25, 0.50 end
            if id == away then return 0.30, 0.54, 0.43, 0.66 end
        end
        if id == home then return 0.20, 0.50, 0.28, 0.58 end
        if id == away then return awayLeft, 0.70, 0.35, 0.55 end
    end
    local localVisits = RouteMap.Build({ segments = {
        Road(home, 100, 120, { 0.80, 0.50, 0.86, 0.52 }),
        Road(away, 121, 140, { 0.70, 0.50, 0.73, 0.52 }),
    } }, { from = 100, to = 141 })
    local page = { right = CreateFrame("Frame", nil, UIParent) }
    local slot = { x = 0, y = 0, w = 420, h = 404 }
    local function Draw() return RouteMap.DrawAdventure(page, localVisits, 1, slot, function() end) end
    Check(Draw(), "the two visits open on a common chart")
    local atlas = page.adventure
    Check(atlas.cartography.active > 0 and atlas.cartography.available,
        "an outing uses the selected Cartography treatment on native artwork")
    local bare = { right = CreateFrame("Frame", nil, UIParent) }
    mock.mapArt[continent] = nil
    Check(RouteMap.DrawAdventure(bare, localVisits, 1, slot, function() end)
        and bare.adventure.cartography.active > 0,
        "the registered outing keeps its shading when the chart artwork is unavailable")
    mock.mapArt[continent] = true
    local function Shows(mapID)
        local function In(surface)
            for _, tile in ipairs(surface.tiles) do
                if tile:IsShown() and math.floor(tile.mapArtFile / 100) == mapID then return tile end
            end
        end
        local outer = In(atlas)
        if outer then return outer end
        for _, surface in ipairs(atlas.details) do
            if surface:IsShown() then
                local tile = In(surface)
                if tile then return tile end
            end
        end
    end
    local function PanTo(x, y)
        atlas:Pan((x - atlas.cx) * atlas.zoom * atlas.aspect, (y - atlas.cy) * atlas.zoom)
    end
    local function Overlays()
        local top, under = Shows(home), Shows(away)
        if not (top and under) then return false end
        return top:GetParent():GetFrameLevel() > under:GetParent():GetFrameLevel()
            and top:GetNumMaskTextures() == 1 and under:GetNumMaskTextures() == 1
    end
    atlas:Zoom(-100)
    Check(Shows(continent) and not Shows(home) and not Shows(away), "zooming out shows the outer chart")
    atlas:Zoom(3)
    PanTo(0.45, 0.43)
    Check(Shows(home) and Shows(away) and atlas.pins[1]:IsShown() and atlas.pins[2]:IsShown(),
        "the in-game maps appear while both zones and stops still fit with room around them")
    awayLeft = 0.43
    Draw()
    Check(Overlays(), "both maps in the overlap fade on two axes with a consistent drawing order")
    local edge = atlas:GetWidth() / 2 + (0.50 - atlas.cx) * atlas.zoom * atlas.aspect
    local awayTile = Shows(away)
    Check(awayTile and awayTile.recorded.points[1].args[3] < edge,
        "the second zone has actual artwork underneath the first zone's fade")
    Check(atlas.pins[1]:GetFrameLevel() > Shows(home):GetParent():GetFrameLevel(),
        "visit pins stay above the layered map art")
    atlas:Zoom(4)
    PanTo(0.54, 0.43)
    Check(Overlays(),
        "panning toward the smaller chart keeps the same geographic seam")
    northSouth = true
    Draw()
    PanTo(0.42, 0.49)
    Check(Overlays(), "north-south charts keep both maps through their shared edge")
    northSouth = nil
    awayLeft = 0.50
    Draw()
    atlas:Zoom(-100)
    atlas:Zoom(5)
    PanTo(0.445, 0.43)
    local localTile = Shows(home)
    Check(localTile and Shows(continent), "local detail and outer context share a viewport across the zone edge")
    Check(localTile and localTile:GetNumMaskTextures() == 1 and Shows(continent):GetNumMaskTextures() == 0,
        "detail artwork fades into the outer chart at an exposed edge")
    if localTile then
        local right = 0
        for _, tile in ipairs(localTile:GetParent().tiles) do
            if tile:IsShown() and math.floor(tile.mapArtFile / 100) == home then
                local x = tile.recorded.points[1].args[3]
                right = math.max(right, x + tile:GetWidth())
            end
        end
        local edge = atlas:GetWidth() / 2 + (0.50 - atlas.cx) * atlas.zoom * atlas.aspect
        Check(edge < atlas:GetWidth() and math.abs(right - edge) < 0.0001,
            "local art ends at the projected zone boundary")
        local mask = localTile:GetMaskTexture(1)
        local bounds = mask.recorded.points[1].args
        local left = atlas:GetWidth() / 2 + (0.20 - atlas.cx) * atlas.zoom * atlas.aspect
        Check(left < 0 and math.abs(bounds[3] - left) < 0.0001,
            "the zone feather stays registered to the whole chart while panning clips its tiles")
        Check(not mask.recorded.calls.SetTexCoord, "the feather uses the entire 2D mask at every zoom")
        Check(math.abs(bounds[3] + mask:GetWidth() - edge) < 0.0001,
            "the fade reaches the registered map edge inside the viewport")
    end
    Check(atlas.pins[1]:IsShown(), "the arrival pin is still visible over its chart")
    PanTo(0.51, 0.43)
    Check(Shows(home) and Shows(away), "both adjacent zones stay detailed while crossing their shared edge")
    local tile = Shows(home):GetParent().tiles[1]
    local setTexture = tile.SetTexture
    tile.SetTexture = function(self, file, ...)
        local loaded = setTexture(self, file, ...)
        if file and math.floor(file / 100) == home then return false end
        return loaded
    end
    PanTo(0.49, 0.43)
    Check(Shows(continent) and Shows(away) and not Shows(home),
        "a failed zone crop falls back without hiding the other zone's artwork")
    tile.SetTexture = setTexture
    PanTo(0.30, 0.43)
    Check(Shows(home) and not atlas.pins[1]:IsShown(), "local art stays detailed away from the recorded road")
    PanTo(0.63, 0.45)
    Check(Shows(away) and not Shows(home), "panning to the next zone switches the detail")
    PanTo(0.30, 0.43)
    mock.mapArt[home] = nil
    Draw()
    Check(Shows(continent) and not Shows(home), "missing detail leaves the outer chart visible")
    mock.mapArt[home] = oldHomeArt
    atlas:Pan(1, 0)
    Check(Shows(home), "panning retries detail that was temporarily unavailable")
    atlas:Zoom(-100)
    Check(Shows(continent) and not Shows(home), "zooming back out clears the detail artwork")
    atlas:Zoom(3)
    PanTo(0.45, 0.43)
    local isCity = C_Map.IsCityMap
    C_Map.IsCityMap = function(id) return id == away end
    Draw()
    Check(Shows(home) and not Shows(away) and atlas.pins[2]:IsShown(),
        "client-identified city maps stay accessible from the atlas without covering the landscape")
    C_Map.IsCityMap = isCity
    local awayType = mock.mapTypes[away]
    mock.mapTypes[away] = 5
    Draw()
    Check(Shows(home) and not Shows(away) and atlas.pins[2]:IsShown(),
        "interior maps also keep their pins without covering the landscape")
    mock.mapTypes[away] = awayType
    C_Map.GetMapRectOnMap = oldRect
    mock.mapParents[home], mock.mapParents[away] = oldHomeParent, oldAwayParent
    mock.mapArt[continent] = oldContinentArt
end

Section("a tightly clustered outing keeps its chart and pins readable")
do
    local continent = 1414
    local rect, oldSize = C_Map.GetMapRectOnMap, GetPhysicalScreenSize
    local oldHomeParent, oldAwayParent = mock.mapParents[home], mock.mapParents[away]
    local oldContinentArt = mock.mapArt[continent]
    mock.mapParents[home], mock.mapParents[away], mock.mapArt[continent] = continent, continent, true
    GetPhysicalScreenSize = function() return 2304, 1536 end
    C_Map.GetMapRectOnMap = function(id, parent)
        if parent == continent then
            if id == home then return 0.42, 0.48, 0.40, 0.46 end
            if id == away then return 0.48, 0.55, 0.40, 0.46 end
        end
    end
    local localVisits = RouteMap.Build({ segments = {
        Road(home, 100, 120, { .97, .50, .98, .51 }),
        Road(away, 121, 140, { .02, .50, .03, .51 }),
    } }, { from = 100, to = 141 })
    local page = { right = CreateFrame("Frame", nil, UIParent) }
    local chosen
    Check(RouteMap.DrawAdventure(page, localVisits, 1, { x = 0, y = 0, w = 400, h = 312 },
        function(index) chosen = index end), "the close visits share an atlas")
    local atlas = page.adventure
    Check(atlas.zoom * 2 <= 668, "the opening fit keeps the chart at native resolution on a high-density display")
    Check(atlas.pins[1]:IsShown() and atlas.pins[2]:IsShown(), "both visit pins stay visible at the initial fit")
    atlas:Zoom(4)
    Check(atlas.zoom * 2 > 2 * 668, "manual zoom goes past the shared chart's physical pixel scale")
    local hasZoneArt
    for _, surface in ipairs(atlas.details) do
        if surface:IsShown() and surface.tiles.used > 0 then hasZoneArt = true break end
    end
    Check(hasZoneArt, "manual zoom prints a more detailed zone chart")
    Check(atlas.pins[1]:IsShown() and atlas.pins[2]:IsShown(), "both visit pins stay visible at close zoom")
    local pin = atlas.pins[2]
    local priorZoom, priorPointer = atlas.zoom, mock.pointer
    atlas.at = { 500, 0, 400 }
    local scale = atlas:GetEffectiveScale()
    mock.pointer = { (500 + pin.x - atlas:GetWidth() / 2) * scale,
        (400 - pin.y + atlas:GetHeight() / 2) * scale }
    pin.scripts.OnMouseWheel(pin, 1)
    mock.pointer = priorPointer
    Check(pin:IsShown() and atlas.zoom > priorZoom and chosen == nil, "scrolling over a pin zooms the shared map")
    pin:Click()
    Eq(chosen, 2, "the numbered pin still opens its recorded visit")
    local cx, cy, zoom = atlas.cx, atlas.cy, atlas.zoom
    GetPhysicalScreenSize = function() return 3456, 2304 end
    mock.fire("DISPLAY_SIZE_CHANGED")
    Check(atlas.cx == cx and atlas.cy == cy and atlas.zoom == zoom, "a display change preserves the magnified view")
    atlas:Zoom(1)
    Check(atlas.zoom > zoom, "manual zoom keeps working after a display change")
    atlas:Zoom(10000)
    Check(atlas.zoom < math.huge and atlas.tiles.used > 0, "extreme input still leaves a finite, drawable viewport")
    atlas:Zoom(-1)
    atlas:Fit()
    Eq(atlas.zoom, atlas.fitZoom, "fit restores the overview even after extreme zoom")
    C_Map.GetMapRectOnMap, GetPhysicalScreenSize = rect, oldSize
    mock.mapParents[home], mock.mapParents[away], mock.mapArt[continent] = oldHomeParent, oldAwayParent, oldContinentArt
end

Section("the atlas registration keeps outdoor chart coordinates")
do
    local build = GetBuildInfo
    GetBuildInfo = function() return "1.60.1", "71139" end
    local l, r, t, b = ns.UI.MapArt.TerrainRect(1437, 1415)
    Check(l and l >= 0 and r <= 1 and l < r and t >= 0 and b <= 1 and t < b,
        "Wetlands still registers on the Eastern Kingdoms chart")
    Eq(ns.UI.MapArt.TerrainRect(1437, 1414), nil, "different landmasses have no shared continent coordinates")
    GetBuildInfo = build
end

Section("outing terrain only prints through native explored artwork")
do
    local mapID, maskFile = 1434, 8065952
    local build, getArtID = GetBuildInfo, C_Map.GetMapArtID
    local oldArt, oldExplored = mock.mapArt[mapID], mock.explored[mapID]
    local terrain, reveal = ns.Setting("outingTerrain"), ns.Setting("revealMap")
    GetBuildInfo = function() return "1.60.1", "71139" end
    C_Map.GetMapArtID = function() return 2160 end
    mock.mapArt[mapID] = true
    ns.db.settings.revealMap = true
    local visits = RouteMap.Build({ segments = { Road(mapID, 100, 120, { .39, .14, .46, .18 }) } },
        { from = 100, to = 120 })
    local slot = { x = 0, y = 0, w = 360, h = 280, pad = 6 }
    local plate = ns.UI.JourneyPlate(UIParent, slot)
    local textures, create = {}, plate.content.CreateTexture
    local denyBind = false
    plate.content.CreateTexture = function(self, ...)
        local region = create(self, ...)
        textures[#textures + 1] = region
        local bind = region.AddMaskTexture
        region.AddMaskTexture = function(texture, mask)
            if not denyBind then return bind(texture, mask) end
        end
        return region
    end
    local denyMask, createMask = false, plate.content.CreateMaskTexture
    plate.content.CreateMaskTexture = function(self, ...)
        local region = createMask(self, ...)
        local set = region.SetTexture
        region.SetTexture = function(mask, ...)
            if denyMask then return false end
            return set(mask, ...)
        end
        return region
    end
    local function Draw(f, x, y)
        Diary.DrawRoutePlate(plate, visits[1], slot, { f = f, cx = x, cy = y }, {})
    end
    local terrainIDs = {}
    for _, row in pairs(ns.UI.MapArt.terrain.tiles[0]) do
        for i = 2, #row do terrainIDs[row[i]] = true end
    end
    local function Terrain()
        local visible = {}
        for _, texture in ipairs(textures) do
            if texture:IsShown() and terrainIDs[texture:GetTexture()] then
                visible[#visible + 1] = texture
            end
        end
        return visible
    end
    local known = { fileDataIDs = { maskFile }, textureWidth = 256, textureHeight = 128, offsetX = 284, offsetY = 0 }
    mock.explored[mapID] = { known }
    ns.db.settings.outingTerrain = false
    Draw(1.8, .42, .15)
    Eq(#Terrain(), 0, "zoom still uses the chart with terrain disabled")
    ns.db.settings.outingTerrain = true
    Draw(0.9, .42, .15)
    Eq(#Terrain(), 0, "ordinary zoom keeps the chart")
    denyBind = true
    Draw(1.8, .42, .15)
    Eq(#Terrain(), 0, "a terrain texture cannot show when mask binding fails")
    denyBind = false
    Draw(1.8, .42, .15)
    local visible = Terrain()
    Check(#visible > 0, "close zoom prints terrain through an actually explored native mask")
    local heat = NativeHeat(plate, "ivory")
    Check(heat and heat.recorded.layer == visible[1].recorded.layer
        and heat.recorded.sublevel > visible[1].recorded.sublevel,
        "Cartography stays visible over close-zoom terrain")
    for _, texture in ipairs(visible) do
        local mask = texture:GetMaskTexture(1)
        Check(mask and mask:GetTexture() == maskFile and mask:IsShown(),
            "the minimap is clipped by the exploration artwork")
    end
    denyMask = true
    Draw(1.8, .42, .15)
    Eq(#Terrain(), 0, "an unloaded mask clears previously drawn minimap terrain")
    denyMask = false
    Draw(1.8, .8, .75)
    Eq(#Terrain(), 0, "panning outside exploration releases the previous terrain")
    mock.explored[mapID] = nil
    Draw(1.8, .42, .15)
    Eq(#Terrain(), 0, "the fully discovered chart preference grants no terrain coverage")
    mock.explored[mapID] = { known }
    known.isShownByMouseOver = true
    Draw(1.8, .42, .15)
    Eq(#Terrain(), 0, "hover-revealed chart artwork grants no terrain coverage")
    known.isShownByMouseOver, known.offsetX = nil, 285
    Draw(1.8, .42, .15)
    Eq(#Terrain(), 0, "a displaced mask cannot reveal terrain")
    known.offsetX = 284
    C_Map.GetMapArtID = function() return 100 end
    Draw(1.8, .42, .15)
    Eq(#Terrain(), 0, "different chart art cannot share the registered mask")
    C_Map.GetMapArtID = function() return 2160 end
    GetBuildInfo = function() return "1.60.1", "71140" end
    Draw(1.8, .42, .15)
    Eq(#Terrain(), 0, "a different build cannot reuse the minimap tile registration")

    Section("the shared atlas zooms into explored terrain without opening a visit")
    local parent, neighbor = 1415, 1436
    local oldRect = C_Map.GetMapRectOnMap
    local original = {}
    for _, id in ipairs({ mapID, parent, neighbor }) do
        original[id] = { mock.mapNames[id], mock.mapParents[id], mock.mapTypes[id], mock.mapArt[id] }
        mock.mapNames[id], mock.mapParents[id], mock.mapTypes[id], mock.mapArt[id] = "Fixture", parent, 3, true
    end
    mock.mapParents[parent], mock.mapTypes[parent] = nil, 2
    C_Map.GetMapRectOnMap = function(id, on)
        if on == parent then
            if id == mapID then return .30, .53, .32, .52 end
            if id == neighbor then return .53, .73, .32, .52 end
        end
    end
    GetBuildInfo = function() return "1.60.1", "71139" end
    local atlasVisits = RouteMap.Build({ segments = {
        Road(mapID, 100, 120, { .39, .14, .46, .18 }),
        Road(neighbor, 123, 141, { .34, .34, .37, .39 }),
    } }, { from = 100, to = 142 })
    local page = { right = CreateFrame("Frame", nil, UIParent) }
    ns.db.settings.outingTerrain = false
    local selections = 0
    Check(RouteMap.DrawAdventure(page, atlasVisits, 1, slot, function() selections = selections + 1 end),
        "the visits share an atlas")
    local atlas = page.adventure
    local x, y = .30 + .23 * .42, .35 -- the fixture's local .42, .15 point on the atlas
    local function ZoomThere(steps)
        atlas:Zoom(steps, (x - atlas.cx) * atlas.zoom * atlas.aspect, (y - atlas.cy) * atlas.zoom)
    end
    local function PrintedTerrain()
        local found = {}
        local function Take(surface)
            for _, tile in ipairs(surface.terrainTiles or {}) do
                if tile:IsShown() and terrainIDs[tile:GetTexture()] then found[#found + 1] = tile end
            end
        end
        Take(atlas)
        for _, surface in ipairs(atlas.details) do if surface:IsShown() then Take(surface) end end
        return found
    end
    ZoomThere(10)
    local chartZoom = atlas.zoom
    Eq(#PrintedTerrain(), 0, "the default overview is illustrated")
    ns.db.settings.outingTerrain = true
    atlas:RefreshTerrain()
    Eq(atlas.zoom, chartZoom, "turning on terrain preserves the zoom")
    ZoomThere(1)
    Check(atlas.zoom > chartZoom, "the overview keeps zooming over explored terrain")
    Eq(selections, 0, "zooming never selects a visit")
    local printed = PrintedTerrain()
    Check(#printed > 0, "the same atlas prints local minimap tiles")
    local registeredMask
    for _, tile in ipairs(printed) do
        local explored = false
        for i = 1, tile:GetNumMaskTextures() do
            local mask = tile:GetMaskTexture(i)
            if mask:GetTexture() == maskFile and mask:IsShown() then
                registeredMask, explored = mask, true
            end
        end
        Check(explored, "atlas minimap tiles require a live exploration mask")
    end
    local maskAnchor = registeredMask.recorded.points[1].args
    Check(math.abs(maskAnchor[3] - (atlas:GetWidth() / 2 + (.30 + .23 * 284 / 1002 - atlas.cx)
            * atlas.zoom * atlas.aspect)) < 1e-6
        and math.abs(maskAnchor[4] + atlas:GetHeight() / 2 + (.32 - atlas.cy) * atlas.zoom) < 1e-6,
        "the exploration mask follows the projected zone origin")
    Check(math.abs(registeredMask:GetWidth() - .23 * 256 / 1002 * atlas.zoom * atlas.aspect) < 1e-6
        and math.abs(registeredMask:GetHeight() - .20 * 128 / 668 * atlas.zoom) < 1e-6,
        "a stretched zone keeps its mask and terrain at the same scale")
    atlas:Pan(10000, 10000)
    Eq(#PrintedTerrain(), 0, "panning away releases terrain")
    atlas:Fit()
    mock.explored[mapID] = nil
    atlas:RefreshTerrain()
    ZoomThere(10)
    Eq(#PrintedTerrain(), 0, "revealMap alone cannot unlock overview terrain")
    Eq(atlas.zoom, chartZoom, "exploration does not change the magnification")
    mock.explored[mapID] = { known }
    atlas:RefreshTerrain()
    Check(#PrintedTerrain() > 0, "the overview can refresh newly explored terrain")
    ns.db.settings.outingTerrain = false
    atlas:RefreshTerrain()
    Check(#PrintedTerrain() == 0 and atlas.zoom == chartZoom, "turning off terrain clears the tiles and preserves magnification")
    for id, state in pairs(original) do
        mock.mapNames[id], mock.mapParents[id], mock.mapTypes[id], mock.mapArt[id] = unpack(state, 1, 4)
    end
    C_Map.GetMapRectOnMap = oldRect
    GetBuildInfo, C_Map.GetMapArtID = build, getArtID
    mock.mapArt[mapID], mock.explored[mapID] = oldArt, oldExplored
    ns.db.settings.outingTerrain, ns.db.settings.revealMap = terrain, reveal
end

Section("a mapped meeting names the person observed there")
local near, far = T.F.FRIEND.guid, T.F.STRANGER.guid
ns.Characters.Observe(near, { first = "Mara", faction = "Horde" })
ns.Characters.Observe(far, { first = "Brindle", faction = "Horde" })
local session = { startedAt = 120, participants = { [near] = {}, [far] = {} } }
local meeting = { kind = "session", session = session, guid = near, t = 120, mapID = home, x = 0.4, y = 0.5 }
local together = RouteMap.Build(nil, { from = 105, to = 150 }, { meeting })
local lines = RouteMap.Items({ now = mock.now, routeMap = { visits = together, index = 1 } })
Check(lines[#lines].text:find("Mara", 1, true) and not lines[#lines].text:find("Brindle", 1, true),
    "the itinerary does not move the entire roster to Mara's position")
local title = ns.UI.JourneyText.Company({ sessions = { { session = session, seconds = 60,
    participants = { [near] = true } } } }, mock.now)
Check(title:find("Mara", 1, true) and not title:find("Brindle", 1, true),
    "the map tooltip can name the party members observed at this spot")

Section("the diary link follows the route and opens its original card")
local start = mock.now - 1200
local j = J.Begin(ns.ownGUID, start - 25 * ns.DAY, 1, home)
for level = 1, 24 do
    local at = start - (25 - level) * ns.DAY
    if level > 1 then J.Level(j, level, at, { mapID = home, x = 0.61, y = 0.47 }) end
    j.segments[#j.segments + 1] = { kind = "stop", from = at, to = at + 90, seconds = 90, mapID = home,
        x = 0.61, y = 0.47, levelFrom = level, levelTo = level }
end
J.Level(j, 25, start, { mapID = home, x = 0.14, y = 0.47 })
local first = Road(home, start + 5, start + 120, { 0.14, 0.47, 0.45, 0.63, 0.87, 0.49 }, 25)
local second = Road(away, start + 140, start + 260, { 0.53, 0.53, 0.55, 0.53, 0.57, 0.53 }, 25)
local third = Road(home, start + 280, start + 360, { 0.66, 0.49, 0.63, 0.48 }, 25)
for _, seg in ipairs({ first, second, third }) do j.segments[#j.segments + 1] = seg end
J.Touch()
local continued = { from = first.from, to = third.to, chapterRanges = {
    { from = second.from, to = second.to }, { from = third.to - 1, to = third.to },
} }
Check(RouteMap.ScopedHeat(away, continued, {}, 1), "a continued chapter includes activity in its recorded range")
Eq(RouteMap.ScopedHeat(home, continued, {}, 1), nil, "a chapter illustration excludes intervening activity")
local words = "Waited on the hill until the patrol turned."
local where = { mapID = away, x = 0.55, y = 0.53, from = second.from, to = second.to }
local sameSpot = ns.Custom.Insert("travelnote", { description = "Took the ridge this time." }, where)
local note = ns.Custom.Insert("travelnote", { description = words }, where)
Check(note, "setup: a note was written on the middle road")
Eq(sameSpot.t, note.t, "setup: the notes share coordinates and time")

ns.UI.ShowJournal()
ns.UI.SetJournalView("journey")
local page, book = ns.UI.JourneyPage(), ns.UI.JournalFrame()
local entry, piece = page.open, page.piece
local store = ns.Cartography.Store
Check(NativeHeat(page.plates[1], "ivory"), "an inline illustration uses native Ivory Reserves")
store.SetPreferred("blocks")
Check(NativeHeat(page.plates[1], "blocks"), "changing Cartography repaints the inline illustration")
Diary.OpenFull(home, entry)
local full = page.plates[1]
Check(page.mode == "full" and NativeHeat(full, "blocks"), "the expanded zone page uses the same Cartography style")
full:ZoomAt(1)
local fullZoom = full.look.goal.f
store.SetPreferred("finish")
Check(NativeHeat(full, "finish") and full.look.goal.f == fullZoom,
    "changing Cartography repaints the zone while retaining its zoom")
Diary.OpenLevel(entry)
store.SetPreferred("auto")
page.entries:SetOffset(3)
local offset = page.entries.offset
Check(offset > 0, "setup: the diary has a nonzero scroll position")
Check(page.routeLink:IsShown(), "the route map is reachable from Your Diary")
mock.mapParents[home], mock.mapParents[away], mock.mapArt[1414] = 1414, 1414, true
ns.db.settings.revealMap = true
GetBuildInfo = function() return "1.60.1", "71139", "", 16001 end
C_AddOns = setmetatable({}, { __index = C_AddOns })
C_AddOns.GetAddOnMetadata = function(_, key)
    if key == "X-Outing-Art-Revision" then return ns.UI.Cartography.OutingMaterials.revision end
end
for _, id in ipairs({ 1414, home, away }) do
    for tile = 1, 12 do ns.UI.Cartography.OutingMaterials.files[id * 100 + tile] = true end
    for _, area in ipairs(ns.UI.MapOverlayData[id] or {}) do
        for _, file in ipairs(area[5]) do ns.UI.Cartography.OutingMaterials.files[file] = true end
    end
end
for _, id in ipairs({ home, away }) do
    ns.UI.Cartography.PrecinctData[id] = { artID = ns.UI.MapOverlayData[id].artID, width = 1002, height = 668,
        precincts = { { poly = { { .12, .38 }, { .58, .38 }, { .58, .70 }, { .12, .70 } } } } }
end
C_Map.GetMapArtID = function(id)
    local data = ns.UI.MapOverlayData[id]
    return data and data.artID
end
C_Map.GetMapRectOnMap = function(id, parent)
    if parent == 1414 then
        if id == home then return 0.23, 0.42, 0.38, 0.58 end
        if id == away then return 0.38, 0.62, 0.32, 0.64 end
    end
end
page.routeLink:Click()
local atlas = page.adventure
Check(page.routeMap and atlas:IsShown(), "the outing opens on one geographic map")
Check(page.foot.key and page.foot.key:IsShown(), "the outing map shows an ink key")
local overviewKey = page.foot.key:GetText()
Check(overviewKey:find("Ink lines trace your road.", 1, true)
    and overviewKey:find("Numbered pins show visit order.", 1, true)
    and overviewKey:find("open the zone map", 1, true)
    and overviewKey:find("Arrows show direction.", 1, true)
    and not overviewKey:find("Paper slips", 1, true), "the overview key describes the marks on the overview")
local keyTop = -page.foot.key.recorded.points[1].args[4]
local actionsMiddle = -page.foot.hint.recorded.points[1].args[4]
Check(keyTop + page.foot.key:GetStringHeight() < actionsMiddle,
    "the map key has room above the map actions")
local roadInk = atlas.inkQuads and atlas.inkQuads[ns.UI.InkTrail.LAYER.road]
local inkAlphas = {}
for _, texture in ipairs(roadInk or {}) do
    local color = texture.recorded.calls.SetColorTexture
    if texture:IsShown() and color and color[1] == 0.39 and color[2] == 0.12 and color[3] == 0.037 then
        inkAlphas[color[4]] = true
    end
end
local firstAlpha = next(inkAlphas)
Check(firstAlpha and next(inkAlphas, firstAlpha), "the shared chart uses the reference red-brown ink and varied pressure")
local heads = atlas.inkQuads[ns.UI.InkTrail.LAYER.direction]
Check(heads.used >= 2 and heads[1]:IsShown() and heads[2]:IsShown(), "recorded direction appears as a painted chevron")
local route = page.routeMap
local cartography = ns.Cartography.Store
local function HasImpression(view, variant, x, y)
    local function OnSurface(paint)
        if not paint then return end
        for _, pool in ipairs({ paint.base, paint.over }) do
            for _, texture in ipairs(pool) do
                if texture:IsShown() and type(texture.cartographyPath) == "string"
                    and texture.cartographyPath:match("_" .. variant .. "%d%.tga$") then
                    if not x then return true end
                    local args = texture.recorded.points[1].args
                    local left, top = args[3], -args[4]
                    if x >= left and x <= left + texture:GetWidth()
                        and y >= top and y <= top + texture:GetHeight() then return true end
                end
            end
        end
    end
    if OnSurface(view.paint or view.cartography) then return true end
    for _, surface in ipairs(view.details or {}) do
        if surface:IsShown() and OnSurface(surface.paint) then return true end
    end
end
Check(HasImpression(atlas, "ivory"), "Automatic prints the prepared ivory impressions on the shared chart")
Eq(#route.visits, 3, "the view is scoped to the current outing")
Check(atlas.geography.mapID == 1414 and atlas.pins[1]:IsShown() and atlas.pins[3]:IsShown(),
    "the shared canvas shows departure and return stops")
Check(not (page.plates[1] and page.plates[1]:IsShown()), "the overview uses the whole page")
cartography.SetPreferred("blocks")
local function OnAtlas(x, y)
    local u, v = atlas.geography.project(home, x, y)
    return atlas:GetWidth() / 2 + (u - atlas.cx) * atlas.zoom * atlas.aspect,
        atlas:GetHeight() / 2 + (v - atlas.cy) * atlas.zoom
end
Check(HasImpression(atlas, "blocks"), "Painted Blocks prints the mapped precincts from the chart art")
Check(not HasImpression(atlas, "blocks", OnAtlas(0.5, 0.05)),
    "Painted Blocks leaves the outside of the occupied precincts clear")
atlas:Zoom(2)
Check(atlas.zoom > atlas.fitZoom, "a reader can zoom in on the outing itself")
local zoom, cx, cy = atlas.zoom, atlas.cx, atlas.cy
cartography.SetPreferred("finish")
Check(HasImpression(atlas, "finish"), "Finished Map restores the original chart impression at mapped activity")
Check(atlas.zoom == zoom and atlas.cx == cx and atlas.cy == cy and atlas.pins[1]:IsShown(),
    "changing the style keeps the map position and its numbered pin")
page.outingFit:Click()
Eq(atlas.zoom, atlas.fitZoom, "Fit outing restores the overview framing")
atlas.pins[1]:Click()
Eq(page.plates[1].mapID, home, "the departure stop opens its recorded visit")
Check(not page.foot.key:GetText():find("Numbered pins", 1, true), "the detail key omits overview pins")
Check(HasImpression(page.plates[1], "finish"), "the visit detail inherits Finished Map")
local paintedPlate = page.plates[1]
local originals, hidden = 0, 0
for _, texture in ipairs(mock.frames) do
    if texture:GetParent() == paintedPlate.content and texture.mapArtFile then
        originals = originals + 1
        if not texture:IsShown() then hidden = hidden + 1 end
    end
end
Check(originals > 0 and originals == hidden, "the painted visit prints each source tile once")
local ground, explored = paintedPlate.cartography.base[1], paintedPlate.cartography.over[1]
Check(ground and explored and ground:IsShown() and explored:IsShown()
    and ground.recorded.layer == "BORDER" and explored.recorded.layer == "BORDER"
    and ground.recorded.sublevel < explored.recorded.sublevel,
    "prepared ground stays below the explored illustrations that carry map labels")
cartography.SetPreferred("auto")
Check(page.plates[1].counts.roads > 0, "the map draws the recorded road")
Check(page.plates[1]:InView(0.14, 0.47) and page.plates[1]:InView(0.87, 0.49),
    "a wide visit can show both ends on the initial map")
local ends = {}
for _, m in ipairs(page.plates[1]:Marks()) do ends[m.what] = true end
Check(ends["road-start"] and ends["road-end"], "the route identifies its direction with two marked ends")
Check(page.plates[1].counts.arrows > 0, "the visit detail also inks its recorded direction")
page.outingFit:Click()
atlas.pins[3]:Click()
Eq(page.plates[1].data.roads[1], third, "the return caption opens the later road on the same map")
mock.mapArt[1414] = nil
page.outingFit:Click()
Check(atlas:IsShown() and atlas.geography.mapID == 1414,
    "missing printed artwork keeps the registered route geometry together")

local function VisitKey(visit) return "route:" .. visit.mapID .. ":" .. visit.from end
local function Row(wanted)
    for i, item in ipairs(page.items) do
        if wanted(item) then
            page.entries:Reveal(i)
            for _, row in ipairs(page.entries.rows) do
                if row:IsShown() and row.item == item then return row end
            end
        end
    end
end

local function VisitRow(visit)
    return Row(function(item) return item.routeKey == VisitKey(visit) end)
end

Check(VisitRow(route.visits[2]), "the middle visit has a visible itinerary row")
VisitRow(route.visits[2]):Click()
Eq(page.plates[1].mapID, away, "the middle row opens the second map")
Check(page.foot.key:GetText():find("Paper slips mark your road notes.", 1, true),
    "the visit key explains its handwritten note marker")
local shown
for _, m in ipairs(route.visits[2].moments) do
    if m.travelnote and (m.travelnote.customOf or m.travelnote) == note then shown = m; break end
end
Check(shown, "the itinerary keeps the note on the road where it was written")
local noteRow = Row(function(item)
    return item.routeKey and item.text:find(words, 1, true)
end)
Check(noteRow, "the note is available in the itinerary")
-- Some marks, including gear, sort a shared spot for drawing.
local noteMark = ns.UI.JourneyPlate.MARKS.travelnote
local ordinaryArg = noteMark.arg
noteMark.arg = function(list)
    table.sort(list, function(a, b) return a.travelnote.description < b.travelnote.description end)
end
noteRow:Click()
Eq(route.moment, shown, "selecting the note points to its own location")
J.Touch()
ns.UI.RefreshJourneyPage(false)
shown = route.moment
Check(shown and (shown.travelnote.customOf or shown.travelnote) == note, "refresh keeps the exact selected note")
local mark
for _, m in ipairs(page.plates[1]:Marks()) do
    if m.what == "travelnote" and m.frame.action then mark = m; break end
end
Check(mark and mark.frame.spot.list[2] == shown, "the mark groups two cards and orders the selected card second")
mark.frame.scripts.OnMouseUp(mark.frame, "LeftButton")
noteMark.arg = ordinaryArg
local card = Diary.CardSheet.View()
Check(card and card:IsShown(), "the mark opens the existing road-note card")
Eq(card.rows[1].box:GetText(), words, "the card is the note that was picked")
card.cancel:Click()
Eq(page.routeMap.moment, shown, "closing the card returns to the selected moment")
VisitRow(route.visits[3]):Click()
Eq(route.index, 3, "the return row opens the third visit")
Eq(page.plates[1].mapID, home, "the road returns to its original zone")
Eq(#page.plates[1].data.roads, 1, "only the return road is drawn on that visit")
Eq(page.plates[1].data.roads[1], third, "the return map does not borrow the departure road")
page.routeBack:Click()
Eq(page.routeMap, nil, "back restores the diary")
Check(not page.foot.key:IsShown(), "the map key goes away when the outing map closes")
Eq(page.open, entry, "back returns to the original entry")
Eq(page.piece, piece, "back returns to the original outing")
Eq(page.entries.offset, offset, "back restores the original scroll position")

Section("the controller opens an itinerary visit and returns to the diary")
local originalPopup = StaticPopup_Show
StaticPopup_Show = function(...)
    local dialog = originalPopup(...)
    dialog.EditBox = {
        text = "",
        SetText = function(self, value) self.text = value end,
        GetText = function(self) return self.text end,
        SetFocus = function() end,
    }
    local spec = StaticPopupDialogs[dialog.which]
    if spec.OnShow then spec.OnShow(dialog) end
    dialog.Hide = spec.OnHide
    return dialog
end
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
local catcher = Pad.Catcher(book)
local function Press(key)
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end
local function Focus() return Pad.Top().focus end
Check(Focus():Focus("route-map", "left"), "the journey bookmark takes controller focus")
Press("PAD1")
Check(page.routeMap, "A opens the road view")
route = page.routeMap
local nextVisit = VisitKey(route.visits[2])
for _ = 1, #page.items do
    if Focus():Current().key == nextVisit then break end
    Press("PADDDOWN")
end
Eq(Focus():Current().key, nextVisit, "D-pad follows the itinerary to the next zone")
Press("PAD1")
Eq(route.index, 2, "A opens the focused visit")
Eq(Focus():Current().key, nextVisit, "changing maps retains the selected row")
Check(Focus():Focus(nextVisit .. ":place-note", "left"), "the selected map's note takes controller focus")
local popupCount = #mock.popups
Press("PAD1")
local captionEditor = mock.popups[#mock.popups]
Check(#mock.popups == popupCount + 1 and captionEditor.which == "ADVENTURERS_DIARY_JOURNEY_NOTE",
    "A opens the selected map's note editor")
captionEditor:Hide()
Eq(Focus():Current().key, nextVisit .. ":place-note", "closing the editor returns to its row")
Press("PADDRIGHT")
Eq(Focus():Current().group, "full", "right moves from the itinerary to the map")
Check(catcher:IsGamePadStickEnabled(), "the map takes the pan stick")
Press("PAD2")
Check(atlas:IsShown(), "B returns from the local detail to the outing map")
Press("PAD2")
Eq(page.routeMap, nil, "B returns to the diary")
Eq(page.open, entry, "controller back preserves the selected entry")
Eq(Focus():Current().key, "route-map", "back focuses its original link")

Section("writing from a day's route map keeps the day overview")
mock.pad.ui, mock.pad.enabled, mock.pad.devices = false, false, {}
mock.fire("GAME_PAD_ACTIVE_CHANGED", false)
j.sittings = ns.Sittings.Lines({ { from = start, to = start + 130 }, { from = start + 140, to = start + 370 } })
J.Touch()
ns.UI.RefreshJourneyPage(false)
page.order:Click()
Diary.OpenLevel(#page.recap.entries)
Check(page.daily and page.piece == 0 and #page.recap.entries[page.open].pieces == 2, "setup: two outings in an open day")
page.routeLink:Click()
local visitCount = #page.routeMap.visits
Check(not page.adventure:IsShown(), "opening the whole day respects the first outing's single-zone scope")
local single = page.plates[1]
Check(HasImpression(single, "ivory"), "a single-zone outing paints with Ivory Reserves")
local onlyVisit = page.routeMap.visits[page.routeMap.index]
cartography.SetPreferred("blocks")
Check(HasImpression(single, "blocks"), "a single-zone outing paints with Painted Blocks")
cartography.SetPreferred("finish")
Check(HasImpression(single, "finish"), "a single-zone outing restores the painted chart at mapped activity")
Eq(page.foot.meta:GetText(), "Shading shows places from your outing (Finished Map).",
    "the caption names the active style and explains what is shaded")
Eq(page.routeMap.visits[page.routeMap.index], onlyVisit, "the style switch keeps the selected outing")
cartography.SetPreferred("auto")
Diary.SelectRouteVisit(2)
Check(not page.adventure:IsShown(), "the selected visit opens its detailed map")
local mappedVisit = page.routeMap.visits[2]
local captionKey = VisitKey(mappedVisit) .. ":place-note"
local caption = Row(function(item) return item.routeKey == captionKey end)
Check(caption, "the detailed map offers its dated place note")
caption:Click()
captionEditor = mock.popups[#mock.popups]
captionEditor.EditBox:SetText("We almost turned back here.")
Diary.SelectRouteVisit(1)
Check(mock.AnswerPopup("accept"), "save the caption after changing the selected visit")
captionEditor:Hide()
local dateOfVisit = ns.DayStart(mappedVisit.from)
Eq(ns.JournalMemories.Get(ns.ownGUID, dateOfVisit, mappedVisit.mapID).note, "We almost turned back here.",
    "the original map and date receive the existing kind of place note")
Eq(ns.JournalMemories.Get(ns.ownGUID, dateOfVisit, page.routeMap.visits[1].mapID), nil,
    "a new map selected while writing receives no note")
Eq(page.routeMap.index, 1, "saving keeps the current map selected")
Diary.SelectRouteVisit(2)
caption = Row(function(item) return item.routeKey == captionKey end)
Check(caption and caption.item.text == "We almost turned back here.", "the selected road page displays the caption")
caption:Click()
captionEditor = mock.popups[#mock.popups]
Eq(captionEditor.EditBox:GetText(), "We almost turned back here.", "the caption reopens for editing")
captionEditor:Hide()
local plate = page.plates[1]
local sheet, slot = plate.sheet, plate.slot
sheet.GetCenter = function() return 500, 400 end
local pageX, pageY = plate:OnPage(0.55, 0.53)
mock.pointer = { 500 + (pageX - slot.x - slot.w / 2), 400 + (slot.y + slot.h / 2 - pageY) }
plate.clip.scripts.OnMouseUp(plate.clip, "RightButton")
Check(mock.MenuClick("Add a road note"), "a note can be written directly from the road view")
card.rows[1].box:SetText("Crossed the hill again.")
card.save:Click()
Eq(page.piece, 0, "saving leaves the day overview selected")
Eq(#page.routeMap.visits, visitCount, "the route still contains the whole day's visits")
Eq(page.routeMap.index, 2, "saving leaves the same visit on the map")
page.routeBack:Click()
Eq(page.piece, 0, "back returns to the day overview")
