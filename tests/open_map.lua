local T = ...
local mock, Check, Eq, Section = T.mock, T.Check, T.Eq, T.Section
local ns = T.Boot()
local Route, OpenMap = ns.UI.YourDiary.RouteMap, ns.UI.OpenMap
local quads, drawQuad = {}, ns.Style.Quad
ns.Style.Quad = function(texture, parent, ...)
    quads[texture] = { ... }
    return drawQuad(texture, parent, ...)
end
local home, away, world = 1412, 1413, 947
C_Map = setmetatable({}, { __index = C_Map })

Section("the world-map action is optional")
Check(not OpenMap.Available(), "there is no world-map action without OpenMap")
OpenMapAPI = { major = 2, version = 2 }
Check(not OpenMap.Available(), "an unknown API major cannot place the road")

local function Road(mapID, from, to, points)
    return { kind = "road", mapID = mapID, from = from, to = to, pts = ns.Journey.PackPoints(points),
        levelFrom = 12, levelTo = 12 }
end
local visits = Route.Build({ segments = {
    Road(home, 10, 20, { 0.2, 0.3, 0.4, 0.5 }),
    { kind = "stop", mapID = home, from = 20, to = 200, x = 0.4, y = 0.5,
        seconds = 180, sdx = 0.013, sdy = 0.007, levelFrom = 12, levelTo = 12 },
    Road(home, 203, 208, { 0.6, 0.3, 0.7, 0.4 }),
    Road(away, 210, 220, { 0.1, 0.6, 0.4, 0.4 }),
    Road(home, 225, 230, { 0.8, 0.4, 0.9, 0.5 }),
} }, { from = 8, to = 232 })
Eq(#visits, 3, "the return is its own stop")

local stitches, host, view, opening, picked = false, world
local viewU, viewV
local wm = CreateFrame("Frame", nil, UIParent)
local canvas = CreateFrame("Frame", nil, wm)
local viewport = CreateFrame("Frame", nil, wm)
canvas:SetSize(1002, 668)
viewport:SetSize(680, 380)
wm.ScrollContainer = viewport
wm.GetCanvasContainer = function() return viewport end
wm.GetCanvas = function() return canvas end
wm.GetMapID = function() return host end
wm:Hide()
C_Map.OpenWorldMap = function(id)
    opening = id
    C_Timer.After(0, function()
        WorldMapFrame = wm
        wm:Show()
        stitches = true
    end)
end
mock.mapArt[world] = true
mock.loadedTextures["Interface\\AddOns\\AdventurersDiary\\Art\\Journal\\map-icons.tga"] = true
OpenMapAPI = {
    major = 1,
    version = 4,
    IsStitched = function() return stitches end,
    ArtTopLevel = function() return 150 end,
    GetView = function() return viewU, viewV end,
    WorldFromMap = function(id, x, y)
        if id == home then return 0.10 + x * 0.10, 0.45 + y * 0.10 end
        if id == away then return 0.60 + x * 0.10, 0.40 + y * 0.10 end
    end,
    MapFromWorld = function(id, u, v)
        if id == world then return u, v end
        if id == home then return (u - 0.10) * 10, (v - 0.45) * 10 end
    end,
    ShowWorld = function(u, v, zoom)
        view = { u, v, zoom }
        return true
    end,
}

Section("a hidden world map opens and fits the whole outing")
local ready, reason
local function Done(ok, why) ready, reason = ok, why end
Check(OpenMap.Available(), "a compatible OpenMap enables the action")
Check(OpenMap.Show(visits, 1, 3, function(i) picked = i end, Done), "the handoff is accepted")
Eq(opening, world, "start on Azeroth, including both continents")
Eq(ready, nil, "success waits for the stitched world")
mock.RunTimers()
Check(ready and not reason, "the world map is ready once loaded")
Check(math.abs(view[1] - 0.38) < 0.001 and view[3] >= 1, "the fit considers the far continent and the first stop")
local ink, watch
for _, frame in ipairs(mock.frames) do
    if frame:GetParent() == canvas and frame.pins then ink = frame end
    if frame:IsShown() and frame.scripts.OnUpdate and frame:GetParent() == UIParent then watch = frame end
end
Check(ink and ink:IsShown() and ink:GetFrameLevel() > 150, "ink is anchored above the stitched canvas")
local function GradientAt(p, gradient, x, y)
    local function Triangle(i, j, k)
        local ax, ay, bx, by, cx, cy = p[i], p[i + 1], p[j], p[j + 1], p[k], p[k + 1]
        local area = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
        if math.abs(area) < 1e-8 then return end
        local u = ((x - ax) * (cy - ay) - (y - ay) * (cx - ax)) / area
        local v = ((bx - ax) * (y - ay) - (by - ay) * (x - ax)) / area
        if u < -1e-6 or v < -1e-6 or u + v > 1 + 1e-6 then return end
        local top = (i <= 3 and 1 - u - v or 0) + (j <= 3 and u or 0) + (k <= 3 and v or 0)
        local low, high = gradient[2], gradient[3]
        local a = low.a + (high.a - low.a) * top
        if a <= 1e-5 then return end
        return { low.r + (high.r - low.r) * top, low.g + (high.g - low.g) * top,
            low.b + (high.b - low.b) * top, a }
    end
    return Triangle(1, 3, 5) or Triangle(1, 5, 7)
end
local function WashAt(x, y)
    local colour, level, count = nil, nil, 0
    for _, region in ipairs(mock.frames) do
        local parent = region:GetParent()
        if parent and parent ~= ink and parent:GetParent() == canvas and parent:IsShown() and region:IsShown() then
            local calls = region.recorded.calls
            local paint = calls.SetColorTexture
            local point = region.recorded.points[1]
            if quads[region] and calls.SetGradient then
                local gradient = GradientAt(quads[region], calls.SetGradient, x, y)
                if gradient then colour, level, count = gradient, parent:GetFrameLevel(), count + 1 end
            elseif paint and point then
                local left, top = point.args[3], -point.args[4]
                if x >= left and x < left + region:GetWidth() and y >= top and y < top + region:GetHeight() then
                    colour, level, count = paint, parent:GetFrameLevel(), count + 1
                end
            end
        end
    end
    return colour, level, count
end
local homeX, homeY, awayX, awayY = 0.14 * 1002, 0.5 * 668, 0.61 * 1002, 0.46 * 668
local ivory, heatLevel = WashAt(homeX, homeY)
Check(ivory and ivory[1] > ivory[2] and ivory[4] > .25,
    "the world map paints the recorded stop with warm density ink")
Check(heatLevel == 150 and heatLevel < ink:GetFrameLevel(), "the wash sits over map art and under ink and pins")
Check(WashAt(awayX, awayY), "the heatmap includes recorded positions from a neighboring visit")
Check(not WashAt(380, 322), "Ivory Reserves leaves the unrecorded gap between visits clear")
local Store = ns.Cartography.Store
Check(Store.SetPreferred("blocks"), "the diary selects Painted Blocks")
watch.scripts.OnUpdate(watch, 0.2)
local blocks = WashAt(awayX, awayY)
Check(blocks and blocks[1] == 0.65 and blocks[2] == 0.16,
    "Painted Blocks uses a recorded cell when precinct artwork is unavailable")
Check(Store.SetPreferred("finish"), "the diary selects Finished Map")
watch.scripts.OnUpdate(watch, 0.2)
local blank, explored = WashAt(380, 322), WashAt(homeX, homeY)
local surrounding = WashAt(20, 20)
Check(not blank and not surrounding and explored,
    "Finished Map shows activity while leaving unrecorded terrain clear")

Section("unrecorded water stays clear on both sides of the world edge")
viewU, viewV = 0.95, 0.04
watch.scripts.OnUpdate(watch, 0.2)
Check(not WashAt(0.96 * 1002, 0.03 * 668) and not WashAt(1.12 * 1002, -0.07 * 668),
    "Finished Map leaves both nominal and extended sea clear")

viewport:SetSize(200, 200)
viewU, viewV = 1.31, -0.32
watch.scripts.OnUpdate(watch, 0.2)
Check(not WashAt(viewU * 1002, viewV * 668), "a viewport wholly past the world rectangle stays clear")
Check(Store.SetPreferred("blocks"), "the diary switches to Painted Blocks")
watch.scripts.OnUpdate(watch, 0.2)
Check(not WashAt(viewU * 1002, viewV * 668), "Painted Blocks adds no wash to extended open sea")
Check(Store.SetPreferred("auto"), "the diary restores its default Cartography style")
watch.scripts.OnUpdate(watch, 0.2)
Check(not WashAt(viewU * 1002, viewV * 668), "Ivory Reserves adds no wash to extended open sea")
viewport:SetSize(680, 380)
viewU, viewV = nil, nil
watch.scripts.OnUpdate(watch, 0.2)

local layers = ns.UI.InkTrail.LAYER
local function PaintAt(layer)
    local found = {}
    for _, region in ipairs(mock.frames) do
        if region:GetParent() == ink and region:IsShown() and region.recorded.sublevel == layer then
            found[#found + 1] = region
        end
    end
    return found
end
local arrowLayer = layers.worldDirection or layers.direction
local road, arrows, wash = PaintAt(layers.road), PaintAt(arrowLayer), PaintAt(layers.wash)
local color = road[1] and road[1].recorded.calls.SetColorTexture
Check(color and color[1] > color[2] and color[2] > color[3] and color[4] >= 0.87,
    "the world map uses strong warm ink even over busy terrain")
Check(#arrows >= 2 and arrows[1].recorded.calls.SetColorTexture[1] > 0.9,
    "the direction marks have a bright gold face")
local rim = PaintAt(layers.worldDirectionRim)
Check(#rim == #arrows and rim[1].recorded.calls.SetColorTexture[1] < 0.4,
    "a dark outline sets each gold chevron apart from both land and sea")
Eq(#wash, 0, "a recorded stay has only Cartography heat, with no second wash in the route overlay")
Eq(#PaintAt(5), 0, "a stay already drawn in ink does not get a second dot")
local crossing = false
for _, stroke in ipairs(road) do
    local point = stroke.recorded.points[1]
    if point and point.args[3] > 245 and point.args[3] < 570 then crossing = true end
end
Check(not crossing, "separate continents have no invented crossing")
Eq(ink.pins.used, 3, "numbered pins include the return to the first map")
Eq(ink.pins[3].label:GetText(), 3, "the later visit keeps its own number")
Check(math.abs(ink.pins[1].recorded.points[1].args[4] + 0.48 * 668) < 0.05,
    "an unblocked pin stays at its recorded location")
local before, pinWidth = ink.pins[2].recorded.points[1].args[3], ink.pins[2]:GetWidth()
host = home
watch.scripts.OnUpdate(watch, 0.2)
Check(ink.pins[2].recorded.points[1].args[3] > before, "ink follows OpenMap's host map when zoomed in")
canvas.effectiveScale = 2
watch.scripts.OnUpdate(watch, 0.2)
Check(ink.pins[2]:GetWidth() * ink:GetScale() * canvas:GetEffectiveScale() == pinWidth,
    "stop pins retain their screen size while zoomed")
viewU, viewV = 0.13, 0.49
watch.scripts.OnUpdate(watch, 0.2)
local function NearPin(index)
    local x = ink.pins[index].recorded.points[1].args[3]
    for _, stroke in ipairs(PaintAt(layers.road)) do
        if math.abs(stroke.recorded.points[1].args[3] - x) < 800 then return true end
    end
end
Check(NearPin(1) and not NearPin(2), "the detailed view inks nearby routes")
local x, y = (0.14 - 0.10) * 10 * 1002 * 2, (0.5 - 0.45) * 10 * 668 * 2
Check(WashAt(x, y), "the heatmap stays on the recorded place through zoom and host changes")
viewU, viewV = 0.62, 0.45
watch.scripts.OnUpdate(watch, 0.2)
Check(NearPin(2) and not NearPin(1), "panning inks a neighboring zone beyond the host canvas bounds")
Check(WashAt((0.61 - 0.10) * 10 * 1002 * 2, (0.46 - 0.45) * 10 * 668 * 2) and not WashAt(x, y),
    "the heatmap pans across host bounds and clears regions outside the window")
viewU, viewV = nil, nil
wm:Hide()
watch.scripts.OnUpdate(watch, 0.2)
Check(not ink:IsShown() and not watch:IsShown(), "closing the map puts away the previous outing")
Check(not WashAt(x, y), "closing the map also hides the outing heatmap")
wm:Show()
Check(OpenMap.Show(visits, 1, 3, function(i) picked = i end, Done), "the outing can be shown again")
ink.pins[3]:Click()
Eq(picked, 3, "clicking the return pin selects that diary visit")
Check(not ink:IsShown(), "going back to the diary dismisses the world-map ink")

Section("distance between visits does not enlarge a zone's heatmap")
host, canvas.effectiveScale = world, 1
local stop = { kind = "stop", mapID = home, from = 10, to = 18, x = 0.94, y = 0.5,
    seconds = 8, levelFrom = 12, levelTo = 12 }
local distant = { kind = "stop", mapID = away, from = 40, to = 48, x = 0.5, y = 0.5,
    seconds = 8, levelFrom = 12, levelTo = 12 }
local byZone = Route.Build({ segments = { stop, distant } }, { from = 8, to = 50 })
local edgeX, edgeY, beyond = 0.194 * 1002, 0.5 * 668, 0.203 * 1002
Check(OpenMap.Show(byZone, 1, 1, nil, Done), "the local visit opens")
local localHeat = WashAt(edgeX, edgeY)
Check(localHeat and not WashAt(beyond, edgeY), "a local visit paints only within its registered zone")
Check(OpenMap.Show(byZone, 1, 2, nil, Done), "the outing with a distant visit opens")
local outingHeat = WashAt(edgeX, edgeY)
Check(outingHeat and outingHeat[4] == localHeat[4] and not WashAt(beyond, edgeY),
    "the same hotspot keeps its local size beside a distant visit")

Section("nearby recorded stops separate on the detailed map")
local nearby = Route.Build({ segments = {
    { kind = "stop", mapID = home, from = 10, to = 18, x = .503, y = .5, seconds = 8, levelFrom = 12, levelTo = 12 },
    { kind = "stop", mapID = home, from = 25, to = 33, x = .517, y = .5, seconds = 8, levelFrom = 12, levelTo = 12 },
} }, { from = 8, to = 35 })
host, canvas.effectiveScale = home, 2
viewU, viewV = .151, .5
Check(OpenMap.Show(nearby, 1, 1, nil, Done), "the detail opens with two nearby stops in the same former grid cell")
local xa, xb, yy = .503 * 2004, .517 * 2004, 668
local stopA, stopB, centreGap = WashAt(xa, yy), WashAt(xb, yy), WashAt((xa + xb) / 2, yy)
Check(stopA and stopB and centreGap and stopA[4] > centreGap[4] and stopB[4] > centreGap[4],
    "the two recorded centers each read as a distinct peak")
local shoulder, fringe = WashAt(xa - 6, yy), WashAt(xa - 14, yy)
Check(shoulder and fringe and stopA[4] > shoulder[4] and shoulder[4] > fringe[4]
    and not WashAt(xa - 32, yy), "the heat falls away smoothly and stays compact at detail zoom")
host, canvas.effectiveScale, viewU, viewV = world, 1, nil, nil

local distantPatches = ns.UI.Cartography.Paint.DensityPatches({ {
    points = { { x = 1.5, y = 1.5, w = .65 }, { x = 7.5, y = 7.5, w = .65 } },
    box = { 0, 0, 9.285, 9.285 }, sigma = .51,
} }, 1)
Check(#distantPatches > 0, "sparse world-scale observations cannot fall between mesh samples")

Section("return visits build local heat and overlapping zones paint it just once")
local defaultProjection = OpenMapAPI.WorldFromMap
OpenMapAPI.WorldFromMap = function(id, x, y)
    if id == away then return 0.13 + x * 0.10, 0.45 + y * 0.10 end
    return defaultProjection(id, x, y)
end
local repeated = {}
for i = 1, 35 do
    local isHome = i % 2 == 1
    local stop = { kind = "stop", mapID = isHome and home or away, from = 10 * i, to = 10 * i + 2,
        x = isHome and 0.65 or 0.35, y = isHome and 0.51 or (i == 2 and 0.51 or 0.81),
        seconds = 2, levelFrom = 12, levelTo = 12 }
    repeated[i] = stop
end
local overlappingHeat = Route.Build({ segments = repeated }, { from = 8, to = 355 })
local repeatedX, repeatedY = 0.1653 * 1002, 0.50127 * 668
Check(OpenMap.Show(overlappingHeat, 1, #overlappingHeat, nil, Done), "the outing with many revisits opens")
local strong, _, coats = WashAt(repeatedX, repeatedY)
Check(strong and strong[4] > localHeat[4] and strong[2] < localHeat[2] and coats == 1,
    "return visits produce warmer, denser heat and overlap paints it only once")
Check(Store.SetPreferred("finish"), "the mixed zone chart can use Finished Map")
watch.scripts.OnUpdate(watch, 0.2)
local hot, _, hotspotCoats = WashAt(repeatedX, repeatedY)
Check(hot and hot[4] > .55 and hotspotCoats == 1 and not WashAt(380, 322),
    "Finished Map uses the strongest hotspot and leaves unrecorded terrain clear")
OpenMapAPI.WorldFromMap = defaultProjection
Store.SetPreferred("auto")

Section("dense Painted Blocks stays visible across three zones")
local third = 1437
OpenMapAPI.WorldFromMap = function(id, x, y)
    if id == third then return 0.35 + x * 0.10, 0.45 + y * 0.10 end
    return defaultProjection(id, x, y)
end
local checkerboard = {}
for row = 0, 49 do
    for col = row % 2, 49, 2 do
        checkerboard[#checkerboard + 1], checkerboard[#checkerboard + 2] = (col + 0.5) / 50, (row + 0.5) / 50
    end
end
local dense = Route.Build({ segments = {
    Road(home, 10, 35, checkerboard),
    Road(third, 45, 70, checkerboard),
    Road(away, 80, 105, checkerboard),
} }, { from = 8, to = 110 })
Check(Store.SetPreferred("blocks") and OpenMap.Show(dense, 1, 3, nil, Done), "the three dense zones open")
Check(WashAt(0.15 * 1002, 0.5 * 668) and WashAt(0.40 * 1002, 0.5 * 668) and WashAt(0.65 * 1002, 0.45 * 668),
    "Painted Blocks coarsens across the three zones when the full grids exceed the texture limit")
OpenMapAPI.WorldFromMap = defaultProjection
Store.SetPreferred("auto")

Section("a single visit keeps its diary precincts and combat hides both layers")
host, canvas.effectiveScale = world, 1
mock.mapArt[home] = true
local priorArtID = C_Map.GetMapArtID
C_Map.GetMapArtID = function(id) if id == home then return 5900 end end
ns.UI.Cartography.PrecinctData[home] = { artID = 5900, width = 1002, height = 668,
    precincts = { { poly = { { 0.1, 0.2 }, { 0.5, 0.2 }, { 0.5, 0.6 }, { 0.1, 0.6 } } } } }
Check(Store.SetPreferred("blocks") and OpenMap.Show(visits, 1, 1, nil, Done),
    "a local visit opens in the diary's Painted Blocks style")
local blockX, blockY = 0.147 * 1002, 0.477 * 668
Check(WashAt(blockX, blockY) and not WashAt(0.152 * 1002, blockY),
    "a supported precinct colours its recorded area up to its boundary")
mock.inCombat = true
watch.scripts.OnUpdate(watch, 0.2)
Check(not ink:IsShown() and not WashAt(blockX, blockY), "combat puts away the route and heat")
mock.inCombat = false
watch.scripts.OnUpdate(watch, 0.2)
Check(ink:IsShown() and WashAt(blockX, blockY), "the same map and heat recover after combat")
C_Map.GetMapArtID = priorArtID
ns.UI.Cartography.PrecinctData[home] = nil
Store.SetPreferred("auto")

Section("direction stays readable when zooming and follows the recorded order")
local function Track(first, last)
    return Route.Build({ segments = { Road(home, 10, 28, { first, 0.3, last, 0.3 }) } }, { from = 8, to = 32 })
end
local forward, backward = Track(0.15, 0.84), Track(0.84, 0.15)
local function Head()
    local drawn = PaintAt(arrowLayer)
    return drawn[1], drawn[1] and quads[drawn[1]]
end
Check(OpenMap.Show(forward, 1, 1, nil, Done), "the eastbound recording opens")
local head, points = Head()
Check(head and points[3] - points[1] >= 11, "the arrow's readable gold tip points east")
local arrowWidth = head:GetWidth() * ink:GetScale() * canvas:GetEffectiveScale()
canvas.effectiveScale = 1.5
watch.scripts.OnUpdate(watch, 0.2)
local zoomed = Head()
Check(zoomed and math.abs(zoomed:GetWidth() * ink:GetScale() * canvas:GetEffectiveScale() - arrowWidth) < 0.05,
    "zoom keeps the chevron's screen size")
canvas.effectiveScale = 1
Check(OpenMap.Show(backward, 1, 1, nil, Done), "the westbound recording opens")
head, points = Head()
Check(head and points[1] - points[3] >= 11, "reversing the observations points the gold tip west")
Check(OpenMap.Show(Track(0.35, 0.515), 1, 1, nil, Done), "the short recording opens")
head, points = Head()
Check(head and points[3] - points[1] >= 7, "a short visible recording still shows a direction")

Section("each recorded boat track points the way the boat moved")
local crossing = Route.Build({ segments = { {
    kind = "boat", from = 10, to = 120, mapID1 = home, mapID2 = away,
    x1 = 0.8, y1 = 0.35, x2 = 0.2, y2 = 0.45, levelFrom = 12, levelTo = 12,
    pts1 = ns.Journey.PackPoints({ 0.8, 0.35, 0.15, 0.35 }),
    pts2 = ns.Journey.PackPoints({ 0.85, 0.45, 0.2, 0.45 }),
} } }, { from = 8, to = 122 })
Check(OpenMap.Show(crossing, 1, 2, nil, Done), "the boat crossing opens")
local departure, arrival, gap
for _, arrow in ipairs(PaintAt(arrowLayer)) do
    local p = quads[arrow]
    if p[3] < 200 and p[3] < p[1] then departure = true end
    if p[3] > 600 and p[3] < p[1] then arrival = true end
    if p[3] >= 200 and p[3] <= 600 then gap = true end
end
Check(departure and arrival, "both visible sides point towards the destination")
Check(not gap, "there is no direction marker across the unrecorded crossing")

Section("saved taxi flights draw dashed links between their recorded ends")
local taxi = { kind = "flight", from = 10, to = 120, mapID1 = home, mapID2 = away,
    x1 = 0.8, y1 = 0.5, x2 = 0.2, y2 = 1, levelFrom = 12, levelTo = 12 }
local flights = Route.Build({ segments = { taxi } }, { from = 8, to = 122 })
Check(OpenMap.Show(flights, 1, 2, nil, Done), "the outing with an existing taxi record opens")
local dashes = PaintAt(-7)
Check(#dashes > 4 and dashes[1]:GetWidth() < 12, "the world map draws a distinct dashed flight link")
local heads = PaintAt(4)
Check(#heads > 0 and quads[heads[1]][3] > quads[heads[1]][1], "the flight arrow points toward the landing")
Check(not WashAt(400, 334) and #PaintAt(layers.road) == 0,
    "the connector does not invent a ground track or heat beneath the flight")
host, canvas.effectiveScale = home, 2
viewU, viewV = 0.40, 0.50
watch.scripts.OnUpdate(watch, 0.2)
Check(#PaintAt(-7) > 0, "a flight is visible when only its middle crosses the viewport")
host, canvas.effectiveScale = world, 1
viewU, viewV = nil, nil
Check(OpenMap.Show(flights, 2, 2, nil, Done), "one visit can still show its recorded landing")
Check(#PaintAt(-7) == 0, "a visit with only the landing does not imply a flight to an excluded visit")
local sameZone = { kind = "flight", from = 10, to = 120, mapID1 = home, mapID2 = home,
    x1 = 0.2, y1 = 0.5, x2 = 0.8, y2 = 0.5, levelFrom = 12, levelTo = 12 }
local localTaxi = Route.Build({ segments = { sameZone } }, { from = 8, to = 122 })
Check(OpenMap.Show(localTaxi, 1, 1, nil, Done) and #PaintAt(-7) > 0,
    "both ends of a flight within one zone also draw a link")
local localDashCount = #PaintAt(-7)
local returns = Route.Build({ segments = { sameZone,
    { kind = "flight", from = 130, to = 240, mapID1 = home, mapID2 = home,
        x1 = 0.8, y1 = 0.5, x2 = 0.2, y2 = 0.5, levelFrom = 12, levelTo = 12 },
    { kind = "flight", from = 250, to = 360, mapID1 = home, mapID2 = home,
        x1 = 0.2, y1 = 0.5, x2 = 0.8, y2 = 0.5, levelFrom = 12, levelTo = 12 },
} }, { from = 8, to = 362 })
Check(OpenMap.Show(returns, 1, 1, nil, Done), "the repeated taxi trip opens")
Eq(#PaintAt(-7), localDashCount, "repeated taxi trips share the span")
local eastbound, westbound = false, false
for _, arrow in ipairs(PaintAt(4)) do
    local p = quads[arrow]
    if p then eastbound, westbound = eastbound or p[3] > p[1], westbound or p[3] < p[1] end
end
Check(eastbound and westbound, "a return flight shows both travel directions")

local cropFrame = CreateFrame("Frame", nil, UIParent)
local drawFlight = Route.NewFlightInk(cropFrame)
drawFlight({ { 0, 0, 200, 0, out = true } }, function(x, y) return x, y end, { 72, -20, 112, 20 }, 1)
local croppedArrow, overlappingStamp
for _, region in ipairs(mock.frames) do
    if region:GetParent() == cropFrame and region:IsShown() and region.recorded.sublevel == 4 then
        if quads[region] then croppedArrow = true end
        if region:GetTexture() then overlappingStamp = true end
    end
end
Check(croppedArrow and not overlappingStamp, "the taxi symbol yields to a cropped direction arrow")

local mapRect = C_Map.GetMapRectOnMap
local homeParent, awayParent, continentArt = mock.mapParents[home], mock.mapParents[away], mock.mapArt[1414]
mock.mapParents[home], mock.mapParents[away], mock.mapArt[1414] = 1414, 1414, true
C_Map.GetMapRectOnMap = function(id, parent)
    if parent == 1414 and id == home then return 0.1, 0.2, 0.45, 0.55 end
    if parent == 1414 and id == away then return 0.6, 0.7, 0.40, 0.50 end
    return mapRect(id, parent)
end
local atlasPage = { right = CreateFrame("Frame", nil, UIParent) }
Check(Route.DrawAdventure(atlasPage, flights, 1, { x = 0, y = 0, w = 450, h = 320 }, function() end),
    "the same outing opens in the diary's geographic overview")
local hasAtlasFlight
for _, region in ipairs(mock.frames) do
    if region:GetParent() == atlasPage.adventure.ink and region:IsShown() and region.recorded.sublevel == -7 then
        hasAtlasFlight = true
        break
    end
end
Check(hasAtlasFlight, "the diary overview also draws the saved taxi link")
C_Map.GetMapRectOnMap = mapRect
mock.mapParents[home], mock.mapParents[away], mock.mapArt[1414] = homeParent, awayParent, continentArt

Section("direction stays visible on the main stretch of a fragmented outing")
local stretches = {}
for i = 1, 5 do
    local y = i * 0.08
    stretches[i] = Road(home, i * 10, i * 10 + 3, { 0.3, y, 0.315, y })
end
stretches[6] = Road(home, 60, 100, { 0.13, 0.64, 0.89, 0.64 })
for i = 7, 10 do
    local id = i % 2 == 0 and home or away
    stretches[i] = Road(id, i * 20, i * 20 + 3, { 0.2, 0.95, 0.22, 0.95 })
end
local fragmented = Route.Build({ segments = stretches }, { from = 8, to = 204 })
host = home
Check(OpenMap.Show(fragmented, 1, 5, nil, Done), "the fragmented outing opens")
local onMainStretch
for _, arrow in ipairs(PaintAt(arrowLayer)) do
    if math.abs(quads[arrow][4] - 0.64 * 668) < 1 then onMainStretch = true; break end
end
Check(onMainStretch, "short fragments cannot spend every arrow before the long route")
host = world

Section("returning to the same spot leaves both world-map stops accessible")
local overlapping = Route.Build({ segments = {
    Road(home, 10, 20, { 0.2, 0.3, 0.4, 0.5 }),
    Road(away, 30, 40, { 0.1, 0.6, 0.4, 0.4 }),
    Road(home, 45, 50, { 0.2, 0.3, 0.3, 0.5 }),
} }, { from = 8, to = 52 })
Check(OpenMap.Show(overlapping, 1, 3, function(i) picked = i end, Done), "the two visits share their world point")
local a, b = ink.pins[1].recorded.points[1].args, ink.pins[3].recorded.points[1].args
Check(math.abs(a[3] - b[3]) >= ink.pins[1]:GetWidth() or math.abs(a[4] - b[4]) >= ink.pins[1]:GetHeight(),
    "their stop buttons have separate hit areas")
Check(#PaintAt(6) > 0, "the moved label has a dotted leader")
ink.pins[1]:Click()
Eq(picked, 1, "the first stop remains selectable")
OpenMap.Show(overlapping, 1, 3, function(i) picked = i end, Done)
ink.pins[3]:Click()
Eq(picked, 3, "the displaced return selects the later stop")

Section("unsupported modes do not report a successful handoff")
local bad = Route.Build({ segments = { Road(9999, 10, 25, { 0.2, 0.3, 0.4, 0.5 }) } }, { from = 8, to = 30 })
local accepted, why = OpenMap.Show(bad, 1, 1)
Check(not accepted and why:find("every stop", 1, true), "unmapped stops do not silently disappear")
stitches, ready, reason = false, nil, nil
C_Map.OpenWorldMap = function() end
Check(OpenMap.Show(visits, 1, 3, nil, Done), "the action waits for OpenMap to switch modes")
for i = 1, 11 do mock.RunTimers() end
Check(ready == false and reason and not ink:IsShown(), "a map that never stitches reports failure")

Section("the Map ribbon hands off, then reopens the exact diary visit")
local start = mock.now - 450
local journey = ns.Journey.Begin(ns.ownGUID, start, 12, home)
journey.segments = {
    Road(home, start + 10, start + 25, { 0.2, 0.3, 0.4, 0.5 }),
    Road(away, start + 40, start + 110, { 0.1, 0.6, 0.4, 0.4 }),
}
journey.sittings = ns.Sittings.Lines({ { from = start, to = start + 120 } })
ns.Journey.Touch()
ns.UI.ShowJournal(nil, "map")
local page = ns.UI.JournalMapPage()
Check(page.world:IsShown(), "the browser reveals the action when OpenMap is available")
page.world:Click()
for i = 1, 11 do mock.RunTimers() end
Check(ns.UI.JournalShowing("map"), "a failed handoff leaves the diary open")
stitches = true
page.world:Click()
Check(not ns.UI.JournalShowing() and ink:IsShown(), "the successful handoff gives the world map room")
Check(WashAt(homeX, homeY), "the Map ribbon handoff shows the selected outing's heatmap")
local function PaintedSelected(index)
    return ink.pins[index].fill.recorded.calls.SetTexCoord[1] == 0.25
end
Check(PaintedSelected(1) and not PaintedSelected(2), "the world map highlights the journal's selected visit")
ink.pins[2]:Click()
Check(ns.UI.JournalShowing("map") and page.plate.mapID == away,
    "the world map's second stop returns to the diary's second visit")
page.world:Click()
Check(not PaintedSelected(1) and PaintedSelected(2), "the highlight follows the new selection on the next handoff")
