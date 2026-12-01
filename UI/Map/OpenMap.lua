-- An optional presentation of one outing on OpenMap's stitched world. Its
-- public API owns the world projection and view. Our frames draw the diary's
-- cartography and ink over the stitched artwork.
local _, ns = ...
local L, Style, UI = ns.L, ns.Style, ns.UI
local Route, Pool, Trail = UI.YourDiary.RouteMap, UI.Pool, UI.InkTrail
local Cartography, Store = UI.Cartography, ns.Cartography.Store
local Paint = Cartography.Paint
local Bridge = {}
ns.UI.OpenMap = Bridge

local AZEROTH, REFRESH, OPEN_TRIES, PIN = 947, 0.10, 10, 23
local FULL_MAP = { 0, 0, 1, 1 }
local HEAT_RESOLUTIONS = { 1, 2, 4, 8 }
local watch, overlay, active, request

local function Read(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, a, b = pcall(fn, ...)
    if ok then return ns.Plain(a), ns.Plain(b) end
end

local function Finite(x)
    return type(x) == "number" and x == x and math.abs(x) < math.huge
end

local function API()
    local api = _G.OpenMapAPI
    if type(api) == "table" and api.major == 1 and type(api.version) == "number" and api.version >= 2
        and type(api.IsStitched) == "function" and type(api.WorldFromMap) == "function"
        and type(api.MapFromWorld) == "function" and type(api.ShowWorld) == "function"
        and type(api.ArtTopLevel) == "function" then
        return api
    end
end

function Bridge.Available()
    return API() ~= nil
end

-- An affine transform for one registered map. Asking for the corners once
-- keeps projection work proportional to the route, including during zoom.
local function Project(fn, mapID)
    local x, y = Read(fn, mapID, 0, 0)
    local u, v = Read(fn, mapID, 1, 1)
    if not (Finite(x) and Finite(y) and Finite(u) and Finite(v)) or u <= x or v <= y then return end
    return function(a, b) return x + a * (u - x), y + b * (v - y) end
end

local function Outing(api, visits, first, last, selectVisit, selected)
    local data = { visits = {}, zones = {}, api = api, select = selectVisit,
        owner = ns.ownGUID, generation = ns.wipeGeneration, db = ns.db }
    local west, north, east, south = math.huge, math.huge, -math.huge, -math.huge
    local maps, zones = {}, {}
    local function Include(project, x, y)
        local u, v = project(x, y)
        west, north = math.min(west, u), math.min(north, v)
        east, south = math.max(east, u), math.max(south, v)
        return u, v
    end
    for i = first, last do
        local visit = visits[i]
        local mapID = visit.mapID
        local geometry = Route.VisitGeometry(visit)
        local anchor = geometry.anchor or geometry.paths[1] or geometry.points
        if not anchor[1] then return end
        local project = maps[mapID] or Project(api.WorldFromMap, mapID)
        if not project then return end
        maps[mapID] = project
        local u, v = Include(project, anchor[1], anchor[2])
        local left, top = project(0, 0)
        local right, bottom = project(1, 1)
        local zone = zones[mapID]
        if not zone then
            zone = { id = mapID, rect = { left, top, right, bottom }, visits = {} }
            zones[mapID] = zone
            data.zones[#data.zones + 1] = zone
        end
        zone.visits[#zone.visits + 1] = visit
        local x, y, r, b = u, v, u, v
        if geometry.bounds then
            local bounds = geometry.bounds
            x, y = Include(project, bounds[1], bounds[2])
            r, b = Include(project, bounds[3], bounds[4])
        end
        local number = i - first + 1
        data.visits[#data.visits + 1] = { x = u, y = v, i = i, n = number, label = Route.VisitLabel(visit, number),
            selected = i == (selected or first), rect = zone.rect, bounds = { x, y, r, b },
            mapID = mapID, roads = Route.RecordedRoads(visit), stops = visit.sheet.stops,
            spots = Route.VisitSpots(visit, geometry) }
    end
    if #data.visits > 0 then
        data.bounds = { west, north, east, south }
        data.flights = Route.FlightLinks(visits, first, last, function(id, x, y) return maps[id](x, y) end)
        return data
    end
end

local function HideOverlay()
    if overlay then
        overlay:Hide()
        overlay.heatFrame:Hide()
    end
end

local function Clear()
    active = nil
    if watch then watch:Hide() end
    HideOverlay()
end

local function SameBook(data)
    return data.owner == ns.ownGUID and data.generation == ns.wipeGeneration and data.db == ns.db
end

local function Place(region, parent, x, y, w, h)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    region:SetSize(w, h)
end

local function MakeOverlay(canvas)
    local root = CreateFrame("Frame", nil, canvas)
    local heat = CreateFrame("Frame", nil, canvas)
    heat.kit = {
        Pool = function(layer, sublevel)
            return Pool.New(function()
                local texture = heat:CreateTexture(nil, layer, nil, sublevel)
                if texture.SetSnapToPixelGrid then
                    texture:SetSnapToPixelGrid(false)
                    texture:SetTexelSnappingBias(0)
                end
                return texture
            end)
        end,
        Split = function(x, y, r, b, draw) draw(x, y, r, b, 1) end,
        Bend = function(texture, x, y, r, b) Place(texture, heat, x, y, r - x, b - y) end,
    }
    heat.paint = Paint.New(heat.kit)
    heat.density = heat.kit.Pool("ARTWORK", -1)
    root.heatFrame = heat
    local function Textures(layer)
        return Pool.New(function() return root:CreateTexture(nil, "ARTWORK", nil, layer) end)
    end
    root.spots, root.leaders = Textures(5), Textures(6)
    root.drawFlights = Route.NewFlightInk(root)
    root.quads, root.discs = {}, {}
    for layer = Trail.LAYER.wash, Trail.LAYER.worldDirection do
        root.quads[layer], root.discs[layer] = Textures(layer), Textures(layer)
    end
    root.inkKit = {
        Light = function() return 1 end,
        Quad = function(tex, ...) return Style.Quad(tex, root, ...) end,
        Place = function(tex, x, y, w, h, turn)
            Place(tex, root, x, y, w, h)
            tex:SetRotation(turn)
        end,
    }
    root.pins = Pool.New(function()
        local pin = CreateFrame("Button", nil, root)
        pin.paper = pin:CreateTexture(nil, "BACKGROUND")
        pin.paper:SetAllPoints()
        Style.Disc(pin.paper, 0.95, 0.88, 0.69, 1)
        pin.fill = pin:CreateTexture(nil, "ARTWORK")
        pin.fill:SetPoint("CENTER")
        local hover = pin:CreateTexture(nil, "HIGHLIGHT")
        hover:SetAllPoints()
        Style.Disc(hover, 1, 0.94, 0.71, 0.22)
        pin.label = Style.Text(pin, Style.FONT.small)
        pin.label:SetPoint("CENTER")
        pin:SetScript("OnClick", function(self)
            if active and active.select then
                local selectVisit, index = active.select, self.stop.i
                Clear()
                selectVisit(index)
            end
        end)
        pin:SetScript("OnEnter", function(self)
            local stop = self.stop
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(stop.label)
            GameTooltip:Show()
        end)
        pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return pin
    end)
    return root
end

local function Dot(root, pool, x, y, size, colour, alpha)
    local dot = pool:Next()
    Style.Disc(dot, colour[1], colour[2], colour[3], alpha)
    Place(dot, root, x - size / 2, y - size / 2, size, size)
end

local function CanvasSize(canvas)
    local w, h = Read(canvas.GetWidth, canvas), Read(canvas.GetHeight, canvas)
    if Finite(w) and Finite(h) and w > 0 and h > 0 then return w, h end
end

-- Give neighboring stop buttons room in screen units. Each moved label
-- keeps a stem to its exact point, including a return to the same spot.
local function Spread(placed, x, y)
    local step = PIN + 2
    local function Free(u, v)
        for _, prior in ipairs(placed) do
            if math.abs(prior[1] - u) < step and math.abs(prior[2] - v) < step then return false end
        end
        placed[#placed + 1] = { u, v }
        return true
    end
    if Free(x, y) then return x, y end
    for ring = 1, #placed do
        local top, bottom = y - ring * step, y + ring * step
        local left, right = x - ring * step, x + ring * step
        for i = -ring, ring do
            local u = x + i * step
            if Free(u, top) then return u, top end
            if Free(u, bottom) then return u, bottom end
        end
        for i = 1 - ring, ring - 1 do
            local v = y + i * step
            if Free(left, v) then return left, v end
            if Free(right, v) then return right, v end
        end
    end
    return x, y
end

-- The stitched view can go past the edges of its current host map. Keep a
-- padded window in canvas coordinates so panning can reuse nearby ink and
-- offscreen routes cannot consume the pen's budget at high zoom.
local function Window(map, api, project, w, h, uiScale)
    local u, v = Read(api.GetView)
    local viewport = Read(map.GetCanvasContainer, map)
    if not (Finite(u) and Finite(v) and viewport) then return end
    local vw, vh = CanvasSize(viewport)
    if not vw then return end
    local viewportScale = viewport:GetEffectiveScale() / uiScale
    if viewportScale <= 0 then return end
    vw, vh = vw * viewportScale / 2, vh * viewportScale / 2
    local x, y = project(u, v)
    x, y = math.floor(x * w / vw) * vw, math.floor(y * h / vh) * vh
    return x - vw - 64, y - vh - 64, x + 2 * vw + 64, y + 2 * vh + 64
end

local function PaintHeat(heat, zones, pixel, window, style, pixelsPerUnit)
    local l, t = pixel(0, 0)
    local r, b = pixel(1, 1)
    if window[1] then
        l, t = math.max(l, window[1]), math.max(t, window[2])
        r, b = math.min(r, window[3]), math.min(b, window[4])
    end
    if l >= r or t >= b then heat:Hide(); return end
    local pixels = math.max(.5, math.min(3, pixelsPerUnit or 1))
    local visible = {}
    for _, zone in ipairs(zones) do
        local rect = zone.rect
        local left, top = pixel(rect[1], rect[2])
        local right, bottom = pixel(rect[3], rect[4])
        local x0, y0, x1, y1 = math.max(l, left), math.max(t, top), math.min(r, right), math.min(b, bottom)
        if x0 < x1 and y0 < y1 then
            local w, h = right - left, bottom - top
            if style == "blocks" then
                if not zone.heat then
                    local mw, mh = UI.JourneyPlate.LayerSize(zone.id)
                    zone.heat = Route.OutingHeat(zone.visits, 1, #zone.visits, nil, mw / mh)
                end
                if zone.heat then
                    visible[#visible + 1] = { field = zone.heat, box = { x = x0, y = y0, w = x1 - x0, h = y1 - y0,
                        window = { (x0 - left) / w, (y0 - top) / h, (x1 - left) / w, (y1 - top) / h } } }
                end
            else
                -- A nearby observation should read at world scale without
                -- growing wide enough to cover a town when zoomed in.
                local span = math.min(w, h)
                local sigma = math.min(8 / pixels,
                    math.max(math.min(2.4 / pixels, span * .03), math.min(1.3 / pixels, span * .14), span * .009))
                local clip = { x0, y0, x1, y1 }
                local points = Route.DensityPoints(zone.visits, function(x, y)
                    return left + x * w, top + y * h
                end, clip, sigma)
                if #points > 0 then
                    local pad = 3.5 * sigma
                    local pl, pt, pr, pb = math.huge, math.huge, -math.huge, -math.huge
                    for _, point in ipairs(points) do
                        pl, pt = math.min(pl, point.x - pad), math.min(pt, point.y - pad)
                        pr, pb = math.max(pr, point.x + pad), math.max(pb, point.y + pad)
                    end
                    local box = { math.max(x0, pl), math.max(y0, pt), math.min(x1, pr), math.min(y1, pb) }
                    if box[1] < box[3] and box[2] < box[4] then
                        visible[#visible + 1] = { points = points, sigma = sigma, box = box }
                    end
                end
            end
        end
    end
    if style ~= "blocks" then
        heat.paint:Clear()
        local patches = Paint.DensityPatches(visible, pixels) or {}
        Paint.DrawDensity(patches, style, heat.density, heat)
        heat:SetShown(#patches > 0)
        return
    end
    heat.density:Begin()
    heat.density:Finish()
    for _, coarseness in ipairs(HEAT_RESOLUTIONS) do
        local bands = {}
        for _, zone in ipairs(visible) do
            local pieces = Route.CompileOutingBands(zone.field, style, heat.kit, zone.box, coarseness)
            if not pieces then bands = nil; break end
            for _, band in ipairs(pieces) do bands[#bands + 1] = band end
        end
        local regions = bands and Paint.CompositeNativeBands(bands, { l, t, r, b }, style)
        if regions then
            heat.paint:Draw(regions)
            heat:SetShown(#regions > 0)
            return
        end
    end
    heat:Hide()
end

local function PaintRoutes(root, visits, pixel, window, pixelsPerUnit)
    local shown, visible = 0, {}
    for i, visit in ipairs(visits) do
        local x, y = pixel(visit.bounds[1], visit.bounds[2])
        local r, b = pixel(visit.bounds[3], visit.bounds[4])
        if not window[1] or (r >= window[1] and b >= window[2] and x <= window[3] and y <= window[4]) then
            shown, visible[i] = shown + 1, true
        end
    end
    root.spots:Begin()
    for layer = Trail.LAYER.wash, Trail.LAYER.worldDirection do
        root.quads[layer]:Begin()
        root.discs[layer]:Begin()
    end
    for i, visit in ipairs(visits) do
        if visible[i] then
            local x, y = pixel(visit.rect[1], visit.rect[2])
            local r, b = pixel(visit.rect[3], visit.rect[4])
            local w, h = r - x, b - y
            local crop = window[1] and { (window[1] - x) / w, (window[2] - y) / h,
                (window[3] - x) / w, (window[4] - y) / h } or FULL_MAP
            local function At(u, v) return x + u * w, y + v * h end
            local prims = Route.VisitInk(visit, crop, { at = At, fullW = w, fullH = h }, pixelsPerUnit, 1 / shown, "world")
            local opacity = visit.selected and 1 or 0.76
            for _, prim in ipairs(prims) do
                local pool = prim.k == "q" and root.quads or root.discs
                local tex = pool[prim.layer]:Next()
                tex:SetShown(Trail.PaintPrimitive(prim, tex, root.inkKit, prim.part == "road" and 1 or opacity))
            end
            local colour = visit.selected and Style.RUBRIC or Style.INK_STRONG
            for k = 1, #visit.spots, 2 do
                local u, v = visit.spots[k], visit.spots[k + 1]
                if u >= crop[1] and v >= crop[2] and u <= crop[3] and v <= crop[4] then
                    local px, py = At(u, v)
                    Dot(root, root.spots, px, py, 4, colour, 1)
                end
            end
        end
    end
    for layer = Trail.LAYER.wash, Trail.LAYER.worldDirection do
        root.quads[layer]:Finish()
        root.discs[layer]:Finish()
    end
    root.spots:Finish()
end

local function Draw(map, force)
    local data = active
    if not data or not SameBook(data) or not map:IsShown() then
        Clear()
        return
    end
    -- OpenMap can move its own art to a different canvas in combat. Its
    -- documented world-map canvas is left alone while combat is in progress.
    if (InCombatLockdown and InCombatLockdown()) or not Read(data.api.IsStitched) then
        HideOverlay()
        return
    end
    local canvas = Read(map.GetCanvas, map)
    local host = Read(map.GetMapID, map)
    if not (canvas and host) then
        HideOverlay()
        return
    end
    local w, h = CanvasSize(canvas)
    if not w then
        HideOverlay()
        return
    end
    local uiScale = UIParent:GetEffectiveScale()
    local scale = canvas:GetEffectiveScale() / uiScale
    if scale <= 0 then return end
    local project = Project(data.api.MapFromWorld, host)
    if not project then
        HideOverlay()
        return
    end
    local top = Read(data.api.ArtTopLevel) or canvas:GetFrameLevel()
    if not overlay then overlay = MakeOverlay(canvas) end
    local left, north, right, south = Window(map, data.api, project, w * scale, h * scale, uiScale)
    local window = overlay.window
    local pixelsPerUnit = UI.Scale.PixelsPerUnit(UIParent)
    local style = Cartography.NativeStyle(Store.Preferred())
    if not force and overlay:IsShown() and overlay:GetParent() == canvas and overlay.host == host
        and overlay.w == w and overlay.h == h
        and math.abs(overlay.pxScale - scale) < 0.01 * scale and overlay.top == top
        and overlay.pixelsPerUnit == pixelsPerUnit and overlay.style == style
        and left == window[1] and north == window[2] and right == window[3] and south == window[4] then return end
    local heat = overlay.heatFrame
    if overlay:GetParent() ~= canvas then
        overlay:SetParent(canvas)
        heat:SetParent(canvas)
    end
    overlay.host, overlay.w, overlay.h, overlay.pxScale, overlay.top = host, w, h, scale, top
    overlay.window, overlay.pixelsPerUnit, overlay.style = { left, north, right, south }, pixelsPerUnit, style
    -- Keep the pen and pins in UI units even though the map canvas zooms.
    overlay:SetScale(1 / scale)
    overlay:SetAllPoints(canvas)
    overlay:SetFrameLevel(top + 2)
    -- The wash sits above OpenMap's artwork and below its markers.
    heat:SetScale(1 / scale)
    heat:SetAllPoints(canvas)
    heat:SetFrameLevel(top)
    local function Pixel(u, v)
        local x, y = project(u, v)
        return x * w * scale, y * h * scale
    end
    PaintHeat(heat, data.zones, Pixel, overlay.window, style, pixelsPerUnit)
    overlay.drawFlights(data.flights, Pixel, overlay.window, pixelsPerUnit)
    PaintRoutes(overlay, data.visits, Pixel, overlay.window, pixelsPerUnit)
    overlay.leaders:Begin()
    overlay.pins:Begin()
    local placed = {}
    for _, stop in ipairs(data.visits) do
        local x, y = Pixel(stop.x, stop.y)
        local u, v = Spread(placed, x, y)
        local dx, dy = u - x, v - y
        local dots = math.min(8, math.floor(math.sqrt(dx * dx + dy * dy) / 4))
        local colour = stop.selected and Style.RUBRIC or Style.INK_STRONG
        for i = 1, dots do
            local t = i / (dots + 1)
            Dot(overlay, overlay.leaders, x + dx * t, y + dy * t, 1.6, colour, 0.8)
        end
        local pin = overlay.pins:Next()
        pin.stop = stop
        pin:ClearAllPoints()
        pin:SetPoint("CENTER", overlay, "TOPLEFT", u, -v)
        pin:SetSize(PIN, PIN)
        if pin.selected ~= stop.selected then
            pin.selected = stop.selected
            local native = Style.MapPin(pin.fill, stop.selected)
            pin.paper:SetShown(not native)
            local size = native and PIN or PIN - 2
            pin.fill:SetSize(size, size)
            pin.label:SetTextColor(Style.MapPinText(stop.selected, native))
        end
        pin.label:SetText(stop.n)
    end
    overlay.leaders:Finish()
    overlay.pins:Finish()
    overlay:Show()
end

local function Fit(map, data)
    local canvas = Read(map.GetCanvas, map)
    local host = Read(map.GetMapID, map)
    if not (canvas and host) then return false end
    local w, h = CanvasSize(canvas)
    local project = Project(data.api.MapFromWorld, host)
    local sc = Read(map.GetCanvasContainer, map)
    local viewW, viewH
    if sc then viewW, viewH = CanvasSize(sc) end
    if not (project and w and viewW) then return false end
    local px, py = project(0, 0)
    local qx, qy = project(1, 1)
    local worldW, worldH = (qx - px) * w, (qy - py) * h
    local x0, y0, x1, y1 = unpack(data.bounds)
    local fit = math.min(viewW / worldW, viewH / worldH)
    local zoom = 0.83 * math.min(viewW / (worldW * math.max(0.001, x1 - x0)),
        viewH / (worldH * math.max(0.001, y1 - y0))) / fit
    return Read(data.api.ShowWorld, (x0 + x1) / 2, (y0 + y1) / 2, math.max(1, math.min(18, zoom))) == true
end

local function Begin(map, data)
    active = data
    if not watch then watch = CreateFrame("Frame", nil, UIParent) end
    local elapsed = 0
    watch:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < REFRESH then return end
        elapsed = 0
        Draw(map)
    end)
    Draw(map, true)
    watch:Show()
end

function Bridge.Show(visits, first, last, selectVisit, finished, selected)
    local api = API()
    if not api then return false, L["OpenMap is unavailable."] end
    if InCombatLockdown and InCombatLockdown() then return false, L["Open the outing on the world map after combat."] end
    if not (visits and visits[first] and visits[last] and first <= last) then return false, L["No route recorded"] end
    local data = Outing(api, visits, first, last, selectVisit, selected)
    if not data then return false, L["OpenMap can’t place every stop in this outing."] end
    local map = _G.WorldMapFrame
    if not (map and map:IsShown() and Read(api.IsStitched)) then
        local open = C_Map and C_Map.OpenWorldMap
        local ok = type(open) == "function" and pcall(open, AZEROTH)
        if not ok and (not map or not map:IsShown()) and type(ToggleWorldMap) == "function" then
            ok = pcall(ToggleWorldMap)
        end
        if not ok then return false, L["OpenMap’s stitched map is unavailable."] end
    end

    Clear()
    local token = {}
    request = token
    local function Finish(ok, reason)
        if finished then finished(ok, reason)
        elseif not ok then ns.Print(reason) end
    end
    local function Ready(attempt)
        if request ~= token then return end
        if not SameBook(data) then request = nil; return end
        local current = _G.WorldMapFrame
        if (not InCombatLockdown or not InCombatLockdown()) and current and current:IsShown()
            and Read(api.IsStitched) and Fit(current, data) then
            request = nil
            Begin(current, data)
            Finish(true)
        elseif attempt < OPEN_TRIES and C_Timer and C_Timer.After then
            C_Timer.After(REFRESH, function() Ready(attempt + 1) end)
        else
            request = nil
            Finish(false, L["OpenMap’s stitched map is unavailable."])
        end
    end
    Ready(1)
    return true
end
