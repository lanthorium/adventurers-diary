-- The whole outing on one geographic sheet. Roads and transport
-- observations keep their own recorded geometry at any magnification.
local _, ns = ...
local Style = ns.Style
local UI = ns.UI
local Route, MapArt, Plate = UI.YourDiary.RouteMap, UI.MapArt, UI.JourneyPlate
local Pool, Pad, Format, Trail = UI.Pool, UI.Pad, UI.Format, UI.InkTrail
local Cartography, Store = UI.Cartography, ns.Cartography.Store
local PIN, PADDING, ZOOM = 23, 36, 1.35
local TIME_GAP, TIME_PAD, TIME_HEIGHT = 2, 4, 17
local DETAIL_SHARE, DETAIL_PIXELS = 0.25, 48
-- Keep the crop wide enough to subtract nearby map coordinates accurately.
local PRECISION_SCALE = 2 ^ 24
local INK, PAPER, TINT = Style.INK_STRONG, Style.PAPER, { 0.98, 0.94, 0.85 }
local FULL_MAP = { 0, 0, 1, 1 }
local MAP_TYPE = Enum and Enum.UIMapType
local CONTINENT, ZONE = MAP_TYPE and MAP_TYPE.Continent or 2, MAP_TYPE and MAP_TYPE.Zone or 3

local function Place(region, parent, x, y, w, h)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    region:SetSize(w, h)
end

local function Clamp(n, lo, hi)
    return math.max(lo, math.min(hi, n))
end

local function SurfaceMap(mapID)
    local ok, info = pcall(C_Map.GetMapInfo, mapID)
    info = ok and ns.Plain(info)
    local kind = info and ns.Plain(info.mapType)
    if kind == CONTINENT then return true end
    -- City and interior charts describe their own floors. Their routes and
    -- pins still use the atlas projection, and selecting them opens that chart.
    if kind ~= ZONE or ns.CapitalMap(mapID) then return false end
    if not C_Map.IsCityMap then return true end
    local known, city = pcall(C_Map.IsCityMap, mapID)
    return not known or ns.Plain(city) ~= true
end

local function Project(geography, visits, first, last)
    local records, regions, known = {}, {}, {}
    local bounds = { 1, 1, 0, 0 }
    for i = first, last do
        local visit = visits[i]
        local g = Route.VisitGeometry(visit)
        local function At(x, y)
            return geography.project(visit.mapID, x, y)
        end
        local function Include(points, marks)
            for k = 1, #points, 2 do
                local px, py = points[k], points[k + 1]
                local x, y = At(px, py)
                if x then
                    bounds[1], bounds[2] = math.min(bounds[1], x), math.min(bounds[2], y)
                    bounds[3], bounds[4] = math.max(bounds[3], x), math.max(bounds[4], y)
                    if marks then marks[#marks + 1], marks[#marks + 2] = x, y end
                end
            end
        end
        local anchor = g.anchor or g.paths[1] or g.points
        local x, y = At(anchor[1], anchor[2])
        local l, t = At(0, 0)
        local r, b = At(1, 1)
        local record = { index = i, x = x, y = y, from = visit.from,
            points = {}, rect = { l, t, r, b }, mapID = visit.mapID,
            roads = Route.RecordedRoads(visit), stops = visit.sheet.stops,
            name = Route.VisitLabel(visit, i - first + 1) }
        Include(g.points)
        Include(Route.VisitSpots(visit, g), record.points)
        for _, path in ipairs(g.paths) do Include(path) end
        records[#records + 1] = record
        -- Remember where each local sheet belongs on the shared chart.
        if visit.mapID ~= geography.mapID and not known[visit.mapID] then
            known[visit.mapID] = true
            if SurfaceMap(visit.mapID) then
                if l and r and r > l and b > t then
                    regions[#regions + 1] = { mapID = visit.mapID, l, t, r, b }
                end
            end
        end
    end
    if bounds[1] <= bounds[3] then return records, regions, bounds end
end

local function Window(view)
    local hx, hy = view:GetWidth() / (2 * view.zoom * view.aspect), view:GetHeight() / (2 * view.zoom)
    return view.cx - hx, view.cy - hy, view.cx + hx, view.cy + hy
end

local function Hold(view, x, y)
    local hx, hy = view:GetWidth() / (2 * view.zoom * view.aspect), view:GetHeight() / (2 * view.zoom)
    view.cx = hx >= 0.5 and 0.5 or Clamp(x, hx, 1 - hx)
    view.cy = hy >= 0.5 and 0.5 or Clamp(y, hy, 1 - hy)
end

local function ZoomRange(view)
    local w, h = view:GetWidth(), view:GetHeight()
    local pixelsPerUnit = UI.Scale.PixelsPerUnit(view) or 1
    local l, t, r, b = unpack(view.bounds)
    local bw, bh = math.max(0.025, r - l) * view.aspect, math.max(0.025, b - t)
    view.minZoom = math.min(w / view.aspect, h)
    view.nativeZoom, view.minDetail = view.artHeight / pixelsPerUnit, DETAIL_PIXELS / pixelsPerUnit
    view.precisionZoom = view.minZoom * PRECISION_SCALE
    view.fitZoom = Clamp(math.min((w - PADDING) / bw, (h - PADDING) / bh), view.minZoom,
        math.max(view.minZoom, view.nativeZoom))
    view.terrainZoom = {}
    local function Register(mapID, rect)
        if MapArt.OutingTerrainMax(mapID) then
            local lw, lh = Plate.LayerSize(mapID)
            local rw, rh = rect[3] - rect[1], rect[4] - rect[2]
            view.terrainZoom[mapID] = math.min(lw / (rw * view.aspect), lh / rh) / pixelsPerUnit
        end
    end
    Register(view.geography.mapID, FULL_MAP)
    for _, region in ipairs(view.regions) do Register(region.mapID, region) end
    view.terrainAvailable = next(view.terrainZoom) ~= nil
end

local function Native(view, mapID)
    local entry = view.native[mapID]
    if entry then return unpack(entry) end
    local layer, pieces = MapArt.For(mapID)
    -- Atlas artwork can become available while the same outing stays open.
    if layer and pieces and #pieces > 0 then
        view.native[mapID] = { layer, pieces }
        return layer, pieces
    end
end

local function Picture(view, surface, mapID, window, x, y, width, height, clip)
    local layer, pieces = Native(view, mapID)
    local tiles, areas = surface.tiles, surface.areas
    tiles:Begin()
    areas:Begin()
    surface.terrainTiles:Begin()
    local art = {}
    local function Sample(piece, file, x0, y0, x1, y1, u0, u1, v0, v1, light, tint, explored)
        art[#art + 1] = { texture = piece, file = file, x0 = x0, x1 = x1,
            y0 = view.artY + y0 * view.stretch, y1 = view.artY + y1 * view.stretch,
            u0 = u0, u1 = u1, v0 = v0, v1 = v1, light = light, tint = tint, explored = explored,
            masks = view.artMasks }
    end
    local printed = false
    if layer then
        view.artMasks = surface.masks
        local lw, lh = layer.layerWidth, layer.layerHeight
        local l, t, r, b = window[1] * lw, window[2] * lh, window[3] * lw, window[4] * lh
        -- Bend matches the source chart and its detail to the same window.
        view.stretch = height * (r - l) / (width * (b - t))
        view.artY = y
        local n, m, loaded = MapArt.Print(layer, pieces, { l, t, r, b }, x, 0, width, TINT,
            view.kit, tiles, areas, nil, Sample)
        printed = loaded and n + m > 0
        local terrainZoom = view.terrainZoom[mapID]
        if ns.Setting("outingTerrain") == true and terrainZoom and view.zoom > terrainZoom then
            surface.printTerrain(mapID, layer, { left = window[1], top = window[2], right = window[3], bottom = window[4] },
                { l, t, r, b }, x, 0, width)
        else
            surface.printTerrain()
        end
    else
        surface.printTerrain()
    end
    if not printed then tiles:Begin(); areas:Begin() end
    tiles:Finish()
    areas:Finish()
    surface.terrainTiles:Finish()
    local terrain = surface.terrainTiles.used > 0
    if (printed or terrain or surface == view) and view.outingHeat then
        local paint = surface.paint or Cartography.Paint.New(surface.heatKit)
        surface.paint = paint
        Route.PrintOutingHeat(view.outingHeat, paint, clip,
            { x = x, y = y, w = width, h = height, masks = surface.masks },
            view.style, not terrain and art, surface.heatKit)
        view.cartography.active = view.cartography.active + paint.active
        view.cartography.available = view.cartography.available or paint.available
    elseif surface.paint then
        surface.paint:Clear()
    end
    return printed or terrain
end

local function Intersection(a, b)
    local l, t = math.max(a[1], b[1]), math.max(a[2], b[2])
    local r, bottom = math.min(a[3], b[3]), math.min(a[4], b[4])
    if l < r and t < bottom then return { l, t, r, bottom } end
end

local function DetailRegions(view, window)
    local w, h = window[3] - window[1], window[4] - window[2]
    local candidates = {}
    for i, region in ipairs(view.regions) do
        local rw, rh = region[3] - region[1], region[4] - region[2]
        -- Once the atlas reaches native scale, use local artwork wherever
        -- its full footprint is large enough to see through the page-edge fade.
        local readable = view.zoom >= view.nativeZoom
            and math.min(rw * view.zoom * view.aspect, rh * view.zoom) >= view.minDetail
        if readable or (w * DETAIL_SHARE <= rw and h * DETAIL_SHARE <= rh) then
            local clip = Intersection(window, region)
            if clip then
                candidates[#candidates + 1] = { region = region, clip = clip, order = i, area = rw * rh }
            end
        end
    end
    table.sort(candidates, function(a, b)
        -- Use the whole map's area so the seam stays fixed while panning.
        if a.area ~= b.area then return a.area > b.area end
        return a.order < b.order
    end)
    return candidates
end

local function PaintArt(view, window, at)
    local function Crop(surface, mapID, rect, clip)
        if not clip then return end
        local ml, mt, mr, mb = unpack(rect)
        local left, top, right, bottom = unpack(clip)
        local x, y = at(left, top)
        local u, v = at(right, bottom)
        if surface.masks then
            -- Only the tiles are cropped to the viewport. The fade belongs
            -- to the registered chart and keeps its full texture coordinates.
            local x0, y0 = at(ml, mt)
            local x1, y1 = at(mr, mb)
            Place(surface.masks[1], view, x0, y0, x1 - x0, y1 - y0)
        end
        local w, h = mr - ml, mb - mt
        local crop = { (left - ml) / w, (top - mt) / h, (right - ml) / w, (bottom - mt) / h }
        return Picture(view, surface, mapID, crop, x, y, u - x, v - y, clip)
    end
    local details = view.details
    details:Begin()
    local geography = view.geography
    Crop(view, geography.mapID, FULL_MAP, Intersection(window, FULL_MAP))
    local level = view:GetFrameLevel() + 1
    local candidates = DetailRegions(view, window)
    -- Keep the complete neighbour below each fading edge. Artwork and
    -- its prepared impression share the same surface and perimeter mask.
    for i = #candidates, 1, -1 do
        local candidate = candidates[i]
        local region = candidate.region
        local surface = details:Next()
        if Crop(surface, region.mapID, region, candidate.clip) then
            surface:SetFrameLevel(level)
            level = level + 1
        else
            surface:Hide()
        end
    end
    details:Finish()
    view.ink:SetFrameLevel(level)
end

local function Leader(view, x, y, u, v, colour)
    local dx, dy = u - x, v - y
    local length = math.sqrt(dx * dx + dy * dy)
    -- A dotted pointer separates a displaced pin from the continuous road.
    local dots = math.min(8, math.floor(length / 4))
    for i = 1, dots do
        local t = i / (dots + 1)
        local dot = view.leaders:Next()
        Style.Disc(dot, colour[1], colour[2], colour[3], 0.8)
        Place(dot, view, x + dx * t - 0.8, y + dy * t - 0.8, 1.6, 1.6)
    end
end

-- The visit chart supplies the pen with the same local coordinates as a
-- diary plate. Converting the viewing window back to that chart clips a
-- road before it is inked and keeps recorded stop shapes at their scale.
local function Ink(view, record, window, at, selected, share)
    local l, t, r, b = unpack(record.rect)
    local rw, rh = r - l, b - t
    local w, h = view:GetWidth(), view:GetHeight()
    local fullW = rw * w / (window[3] - window[1])
    local fullH = rh * h / (window[4] - window[2])
    local crop = { (window[1] - l) / rw, (window[2] - t) / rh, (window[3] - l) / rw, (window[4] - t) / rh }
    local prims = Route.VisitInk(record, crop, {
        at = function(x, y) return at(l + rw * x, t + rh * y) end,
        fullW = fullW, fullH = fullH,
    }, UI.Scale.PixelsPerUnit(view), share)
    local opacity = selected and 1 or 0.76
    local function Draw(prim)
        local pools = prim.k == "q" and view.inkQuads or view.inkDiscs
        local tex = pools[prim.layer]:Next()
        tex:SetShown(Trail.PaintPrimitive(prim, tex, view.inkKit, opacity))
    end
    local box = { 0, 0, w, h }
    for _, prim in ipairs(prims) do
        if prim.k == "q" then
            if math.min(prim.x1, prim.x2, prim.x3, prim.x4) >= 0 and math.max(prim.x1, prim.x2, prim.x3, prim.x4) <= w
                and math.min(prim.y1, prim.y2, prim.y3, prim.y4) >= 0 and math.max(prim.y1, prim.y2, prim.y3, prim.y4) <= h then
                Draw(prim)
            else
                Plate.CropRoadQuad(prim, box, Draw)
            end
        elseif prim.x >= 0 and prim.x <= w and prim.y >= 0 and prim.y <= h then
            Draw(prim)
        end
    end
    local colour = selected and Style.RUBRIC or INK
    for k = 1, #record.points, 2 do
        local x, y = at(record.points[k], record.points[k + 1])
        if x >= 3 and y >= 3 and x <= w - 3 and y <= h - 3 then
            local dot = view.spots:Next()
            Style.Disc(dot, colour[1], colour[2], colour[3], 1)
            Place(dot, view, x - 2, y - 2, 4, 4)
        end
    end
end

local function Cursor(view)
    local x, y = GetCursorPosition()
    local scale = view:GetEffectiveScale() or 1
    return x / scale, y / scale
end

local function Wheel(view, delta)
    local x, y = Cursor(view)
    local cx, cy = view:GetCenter()
    view:Zoom(delta, cx and x - cx, cy and cy - y)
end

local function NewPin(view, timed)
    local pin = CreateFrame("Button", nil, view.ink)
    pin:EnableMouseWheel(true)
    pin:SetScript("OnMouseWheel", function(_, delta) Wheel(view, delta) end)
    pin:SetScript("OnClick", function() view.select(pin.record.index) end)
    pin.paper = pin:CreateTexture(nil, "BACKGROUND")
    Style.Disc(pin.paper, 0.95, 0.88, 0.69, 1)
    pin.fill = pin:CreateTexture(nil, "ARTWORK")
    local hover = pin:CreateTexture(nil, "HIGHLIGHT")
    Place(pin.paper, pin, 0, 0, PIN, PIN)
    Place(hover, pin, 0, 0, PIN, PIN)
    Style.Disc(hover, 1, 0.94, 0.71, 0.22)
    pin.number = Style.Text(pin, Style.FONT.small)
    pin.number:SetPoint("CENTER", pin, "TOPLEFT", PIN / 2, -PIN / 2)
    if timed then
        pin.timePaper = pin:CreateTexture(nil, "ARTWORK")
        pin.timePaper:SetColorTexture(0.94, 0.85, 0.65, 0.94)
        pin.timePaper:Show()
        pin.time = Style.Text(pin, Style.FONT.small)
        pin.time:SetPoint("CENTER", pin.timePaper)
        pin.time:Show()
    end
    Style.Tooltip(pin, function(self)
        return Style.TipList(self.record.name, { Format.Clock(self.record.from) })
    end)
    return pin
end

-- When visits share an arrival spot, give each pin room and a short stem
-- back to the recorded point. The itinerary also reaches off-screen stops.
local function PinPlace(occupied, x, y, w, h, width)
    local step = PIN + 2
    local half = PIN / 2
    if width > PIN then x = Clamp(x, half, w + half - width) end
    local function Try(dx, dy)
        local u, v = x + dx * step, y + dy * step
        local left, right = u - half, u - half + width
        if left < 0 or right > w or v < half or v > h - half then return end
        for _, prior in ipairs(occupied) do
            if left < prior[2] + 1 and right > prior[1] - 1 and math.abs(prior[3] - v) < PIN + 1 then return end
        end
        occupied[#occupied + 1] = { left, right, v }
        return u, v
    end
    local u, v = Try(0, -1)
    if u then return u, v end
    u, v = Try(0, 0)
    if u then return u, v end
    for ring = 1, math.ceil(math.max(w, h) / step) do
        for offset = -ring, ring do
            u, v = Try(offset, -ring)
            if u then return u, v end
            u, v = Try(offset, ring)
            if u then return u, v end
        end
        for offset = 1 - ring, ring - 1 do
            u, v = Try(ring, offset)
            if u then return u, v end
            u, v = Try(-ring, offset)
            if u then return u, v end
        end
    end
end

local function Paint(view)
    local l, t, r, b = Window(view)
    local window = { l, t, r, b }
    local w, h = view:GetWidth(), view:GetHeight()
    local function At(x, y) return (x - l) * w / (r - l), (y - t) * h / (b - t) end
    view.style = Cartography.NativeStyle(Store.Preferred())
    local available = view.cartography.available
    view.cartography.active, view.cartography.available = 0, false
    PaintArt(view, window, At)
    if available ~= view.cartography.available and view.onOutingArtwork then
        view.onOutingArtwork(view.cartography.available)
    end
    view.leaders:Begin()
    view.spots:Begin()
    for _, pool in ipairs(view.inkPools) do pool:Begin() end
    view.drawFlights(view.flights, At, { 0, 0, w, h }, UI.Scale.PixelsPerUnit(view))
    local visible, shown = {}, 0
    for i, record in ipairs(view.records) do
        visible[i] = Intersection(record.rect, window)
        if visible[i] then shown = shown + 1 end
    end
    local occupied, changed = {}, false
    local active = view.index - view.first + 1
    for n = 0, #view.records - 1 do
        local i = n == 0 and active or (n < active and n or n + 1)
        local record, selected = view.records[i], i == active
        if visible[i] then Ink(view, record, window, At, selected, 1 / shown) end
        local pin = view.pins[i]
        local u, v, x, y
        local width = record.timeWidth and PIN + TIME_GAP + record.timeWidth or PIN
        if record.x then
            x, y = At(record.x, record.y)
            if x >= 0 and x <= w and y >= 0 and y <= h then u, v = PinPlace(occupied, x, y, w, h, width) end
        end
        if u then
            if not pin then
                pin = NewPin(view, record.clock ~= nil)
                view.pins[i], changed = pin, true
            end
            pin:SetFrameLevel(view.ink:GetFrameLevel() + 1)
            local colour = selected and Style.RUBRIC or INK
            pin.record, pin.x, pin.y = record, u, v
            pin.number:SetText(tostring(i))
            if pin.selected ~= selected then
                pin.selected = selected
                pin.native = Style.MapPin(pin.fill, selected)
                pin.paper:SetShown(not pin.native)
                pin.number:SetTextColor(Style.MapPinText(selected, pin.native))
            end
            Place(pin, view, u - PIN / 2, v - PIN / 2, width, PIN)
            local inset = pin.native and 0 or 1
            Place(pin.fill, pin, inset, inset, PIN - 2 * inset, PIN - 2 * inset)
            if record.clock then
                Place(pin.timePaper, pin, PIN + TIME_GAP, (PIN - TIME_HEIGHT) / 2, record.timeWidth, TIME_HEIGHT)
                pin.time:SetText(record.clock)
                pin.time:SetTextColor(unpack(selected and Style.RUBRIC or INK))
            end
            Leader(view, x, y, u, v, colour)
        end
        if pin then
            changed = changed or pin:IsShown() ~= (u ~= nil)
            pin:SetShown(u ~= nil)
        end
    end
    for i, pin in pairs(view.pins) do if i > #view.records then pin:Hide() end end
    view.leaders:Finish()
    view.spots:Finish()
    for _, pool in ipairs(view.inkPools) do pool:Finish() end
    return changed
end

local function New(parent)
    local view = CreateFrame("Frame", nil, parent)
    view:SetClipsChildren(true)
    view:EnableMouse(true)
    view:EnableMouseWheel(true)
    local paper = view:CreateTexture(nil, "BACKGROUND")
    paper:SetAllPoints()
    paper:SetColorTexture(unpack(PAPER))
    local function Textures(owner, layer, sublevel)
        return Pool.New(function()
            local texture = owner:CreateTexture(nil, layer, nil, sublevel)
            if texture.SetSnapToPixelGrid then
                texture:SetSnapToPixelGrid(false)
                texture:SetTexelSnappingBias(0)
            end
            return texture
        end)
    end
    local function Surface(surface)
        surface.tiles = Textures(surface, "BORDER", 0)
        surface.areas = Textures(surface, "BORDER", 1)
        surface.terrainTiles = Textures(surface, "BORDER", 2)
        surface.printTerrain = MapArt.TerrainPrinter(surface, function(mask, x, y, w, h)
            Place(mask, view, x, view.artY + y * view.stretch, w, h * view.stretch)
        end, surface.terrainTiles, view.kit, TINT)
        surface.heatKit = {
            Pool = function(_, sublevel) return Textures(surface, "BORDER", sublevel + 4) end,
            Split = function(x0, y0, x1, y1, draw) draw(x0, y0, x1, y1, 1) end,
            Bend = function(tex, x0, y0, x1, y1) Place(tex, view, x0, y0, x1 - x0, y1 - y0) end,
        }
    end
    view.cartography = {}
    view.details = Pool.New(function()
        local surface = CreateFrame("Frame", nil, view)
        surface:SetAllPoints(view)
        Surface(surface)
        local mask = MapArt.NewFeather(surface)
        if mask then surface.masks = { mask } end
        return surface
    end)
    local ink = CreateFrame("Frame", nil, view)
    ink:SetAllPoints(view)
    ink:Show()
    view.ink, view.pins = ink, {}
    view.drawFlights = Route.NewFlightInk(ink)
    local function InkTextures(sublevel)
        return Pool.New(function() return ink:CreateTexture(nil, "ARTWORK", nil, sublevel) end)
    end
    view.leaders, view.spots = InkTextures(6), InkTextures(5)
    view.inkQuads, view.inkDiscs, view.inkPools = {}, {}, {}
    for _, layer in ipairs({ Trail.LAYER.halo, Trail.LAYER.road, Trail.LAYER.direction, Trail.LAYER.spatter }) do
        local quads, discs = InkTextures(layer), InkTextures(layer)
        view.inkQuads[layer], view.inkDiscs[layer] = quads, discs
        view.inkPools[#view.inkPools + 1] = quads
        view.inkPools[#view.inkPools + 1] = discs
    end
    view.inkKit = {
        Light = function() return 1 end,
        Quad = function(tex, ...) return Style.Quad(tex, ink, ...) end,
        Place = function(tex, x, y, w, h, rotation)
            Place(tex, ink, x, y, w, h)
            tex:SetRotation(rotation)
        end,
    }
    view.kit = {
        Split = function(x0, y0, x1, y1, draw) draw(x0, y0, x1, y1, 1) end,
        Bend = function(tex, x0, y0, x1, y1)
            y0, y1 = view.artY + y0 * view.stretch, view.artY + y1 * view.stretch
            Place(tex, view, x0, y0, x1 - x0, y1 - y0)
            local masks, previous = view.artMasks, tex.mapMasks
            if masks ~= previous then
                if previous then
                    for _, mask in ipairs(previous) do tex:RemoveMaskTexture(mask) end
                end
                if masks then
                    for _, mask in ipairs(masks) do tex:AddMaskTexture(mask) end
                end
                tex.mapMasks = masks
            end
            tex:SetBlendMode("BLEND")
        end,
    }
    Surface(view)

    function view:Fit()
        local l, t, r, b = unpack(self.bounds)
        self.zoom = self.fitZoom
        Hold(self, (l + r) / 2, (t + b) / 2)
        Paint(self)
        if Pad.Input.Active() then Pad.Refresh() end
    end

    function view:Zoom(delta, x, y)
        local dx, dy = (x or 0) / self.aspect, y or 0
        local z = Clamp(self.zoom * ZOOM ^ delta, self.minZoom, self.precisionZoom)
        if z == self.zoom then return false end
        local shift = 1 / self.zoom - 1 / z
        self.zoom = z
        Hold(self, self.cx + dx * shift, self.cy + dy * shift)
        if Paint(self) and Pad.Input.Active() then Pad.Refresh() end
        return true
    end

    function view:Pan(dx, dy)
        local x, y = self.cx, self.cy
        Hold(self, x + dx / (self.zoom * self.aspect), y + dy / self.zoom)
        if self.cx == x and self.cy == y then return false end
        if Paint(self) and Pad.Input.Active() then Pad.Refresh() end
        return true
    end

    function view:RefreshTerrain()
        self.native = {}
        ZoomRange(self)
        Paint(self)
    end

    local function EndDrag()
        view.dragX, view.dragY = nil, nil
        view:SetScript("OnUpdate", nil)
    end
    view:SetScript("OnHide", EndDrag)
    view:SetScript("OnMouseUp", EndDrag)
    view:SetScript("OnMouseWheel", Wheel)
    view:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" then return end
        view.dragX, view.dragY = Cursor(view)
        view:SetScript("OnUpdate", function()
            if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then EndDrag(); return end
            local x, y = Cursor(view)
            view:Pan(view.dragX - x, y - view.dragY)
            view.dragX, view.dragY = x, y
        end)
    end)
    UI.Scale.OnChange(function()
        if not view.bounds or not view:IsVisible() then return end
        local fitted = view.zoom == view.fitZoom
        ZoomRange(view)
        view.zoom = fitted and view.fitZoom or Clamp(view.zoom, view.minZoom, view.precisionZoom)
        Hold(view, view.cx, view.cy)
        Paint(view)
    end)
    return view
end

function Route.DrawAdventure(page, visits, index, slot, selectVisit, day)
    local first, last = Route.OutingRange(visits, index)
    if day then first, last = 1, #visits end
    local geography = first and first < last and Route.Geography(visits, first, last)
    local records, regions, bounds
    if geography then records, regions, bounds = Project(geography, visits, first, last) end
    if not bounds then
        if page.adventure then page.adventure:Hide() end
        return false
    end
    local view = page.adventure or New(page.right)
    page.adventure = view
    if day then
        if not view.clockMeasure then
            view.clockMeasure = Style.Text(view, Style.FONT.small)
            view.clockMeasure:Hide()
        end
        for _, record in ipairs(records) do
            record.clock = Format.Clock(record.from)
            view.clockMeasure:SetText(record.clock)
            record.timeWidth = math.ceil(view.clockMeasure:GetUnboundedStringWidth()) + 2 * TIME_PAD
        end
    end
    view.onOutingArtwork = nil
    local visit = visits[first]
    local start = day or visit.outing and visit.outing.from or visit.from
    local keep = view.start == start and view.geography and view.geography.mapID == geography.mapID
        and view.firstMapID == visit.mapID
    view.geography, view.first, view.last, view.index, view.select = geography, first, last, index, selectVisit
    view.records, view.regions, view.bounds, view.start, view.firstMapID = records, regions, bounds, start, visit.mapID
    view.flights = Route.FlightLinks(visits, first, last, geography.project)
    view.native = {}
    local lw, lh = Plate.LayerSize(geography.mapID)
    view.aspect, view.artHeight = lw / lh, lh
    view.outingHeat = Route.OutingHeat(visits, first, last, geography, view.aspect)
    local inset = 4
    local w, h = slot.w - 2 * inset, slot.h - 2 * inset
    Place(view, page.right, slot.x + inset, slot.y + inset, w, h)
    ZoomRange(view)
    view:Show()
    if keep then
        view.zoom = Clamp(view.zoom, view.minZoom, view.precisionZoom)
        Hold(view, view.cx, view.cy)
        Paint(view)
    else
        local l, t, r, b = unpack(view.bounds)
        view.zoom = view.fitZoom
        Hold(view, (l + r) / 2, (t + b) / 2)
        Paint(view)
    end
    view.onOutingArtwork = page.onOutingArtwork
    return true
end

function Route.AdventureFocus(f, page, left, down, prompt)
    local view = page.adventure
    if not (view and view:IsShown()) then return end
    f:Group("adventure", { mode = "spatial", left = left, down = down })
    for i = 1, #view.records do
        local pin = view.pins[i]
        if pin and pin:IsShown() then
            f:Add("adventure", { key = "adventure:" .. pin.record.index, frame = pin, words = pin.number,
                center = function() return pin.x, -pin.y end,
                press = function() view.select(pin.record.index) end, prompt = prompt })
        end
    end
end
