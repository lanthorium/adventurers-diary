-- A sheet over the open map. Both approaches share a crop of the same chart.
-- Only complete recorded stretches get drawn.
local _, ns = ...
local Travel, Style, L = ns.TravelStories, ns.Style, ns.L
local Diary, Pad, Format, MapArt = ns.UI.YourDiary, ns.UI.Pad, ns.UI.Format, ns.UI.MapArt
local WIDTH, INSET, GAP = 404, 24, 12
local MAP = { height = 102, gap = 16, context = 0.08 }
local TINT, MAP_ALPHA = { 0.96, 0.96, 0.94 }, 0.82
-- The painted stock carries the wear on this card. Shallower folds keep the
-- light from breaking the paper and chart into conspicuous rectangles.
local CREASE = {
    columns = { 0, 1 / 3, 2 / 3, 1 }, rows = { 0, 0.5, 1 },
    folds = { columns = { [2] = 1, [3] = -1 }, rows = { [2] = -1 } },
    ridge = 4, crumple = 1.2, drift = 0.65, light = 0.8, lo = 0.955, hi = 1.035,
    valley = 0.14, shade = 0.09, shine = 0.2,
}
local view, paper, stock, tiles, explored, tracks, edges, chartPaper

local function Close()
    if not (view and view:IsShown()) then return false end
    view:Hide(true)
    Pad.Refresh()
    return true
end

local function Label(frame, font, width)
    local words = Style.Text(frame, font)
    words:SetWidth(width)
    words:SetWordWrap(true)
    return words
end

local function Build(page)
    view, paper = ns.UI.LooseSheet(page.parent, WIDTH, 220, { straight = true, level = 44, crease = CREASE })
    local sheet = view.sheet
    view.heading = Label(sheet, Style.FONT.page, WIDTH - 2 * INSET)
    view.summary = Label(sheet, Style.FONT.body, WIDTH - 2 * INSET)
    view.foes = Label(sheet, Style.FONT.body, WIDTH - 2 * INSET)
    view.last = Label(sheet, Style.FONT.small, (WIDTH - 2 * INSET - MAP.gap) / 2)
    view.current = Label(sheet, Style.FONT.small, (WIDTH - 2 * INSET - MAP.gap) / 2)
    view.back = paper.Link(Style.FONT.body, Close)
    view.back:SetText(L["Put the card away"])
    view.onPutAway = function(button) if button == "LeftButton" then Close() end end
    paper.Wear(nil, 0.65)
    stock = paper.Pool("BACKGROUND", -4, function(texture)
        texture.stockLoaded = texture:SetTexture(Style.JOURNAL_ART.parchment) ~= false
    end)
    tiles = paper.Pool("ARTWORK", -2)
    explored = paper.Pool("ARTWORK", -1)
    tracks = paper.Pool("ARTWORK", 2)
    edges = { MapArt.NewFeather(sheet), MapArt.NewFeather(sheet) }
    -- Opaque prints overlap flat tile borders to seal them. The same
    -- overlap would darken the seams on this translucent print.
    chartPaper = { Split = paper.Split, Bend = function(texture, x0, y0, x1, y1)
        paper.Bend(texture, x0, y0, x1, y1)
    end }
    page.parent:HookScript("OnHide", Close)
    ns.UI.Journal.journal:HookScript("OnHide", Close)
    view:Hide(true)
end

local function LayStock(height)
    local alpha = math.min(1, 0.66 * Style.GrainStrength())
    stock:Begin()
    if alpha > 0 then
        -- An interior crop of the book's right leaf, clear of the binding
        -- and page edge. All facets sample the same continuous grain.
        local u0, spanU = 0.56, 0.39
        local spanV = math.min(0.84, spanU * 2 * height / WIDTH)
        local v0 = (1 - spanV) / 2
        paper.Split(0, 0, WIDTH, height, function(x0, y0, x1, y1, light)
            local texture = stock:Next()
            if not texture.stockLoaded then
                texture:Hide()
                return
            end
            texture:SetTexCoord(u0 + x0 / WIDTH * spanU, u0 + x1 / WIDTH * spanU,
                v0 + y0 / height * spanV, v0 + y1 / height * spanV)
            texture:SetVertexColor(light, light, light)
            texture:SetAlpha(alpha)
            paper.Bend(texture, x0, y0, x1, y1)
        end)
    end
    stock:Finish()
end

-- Fit in source pixels. At an edge, slide the chart inside its bounds and
-- centre it in the panel when the panel is wider or taller than the chart.
local function CropAxis(low, high, extent, room, scale, hasArt)
    local span = room / scale
    if hasArt then span = math.min(extent, span) end
    local start = ((low + high) * extent - span) / 2
    if hasArt then start = math.max(0, math.min(extent - span, start)) end
    return start, start + span, (room - span * scale) / 2
end

local function Comparison(rec, earlier)
    if not (rec.covered and rec.trace) then return nil end
    local current = Travel.Points(rec)
    if #current < 4 then return nil end
    local prior = earlier and Travel.Points(earlier)
    if prior and #prior < 4 then prior = nil end
    local minX, minY, maxX, maxY = 1, 1, 0, 0
    local layer, pieces = MapArt.For(rec.mapID)
    local width, height
    if layer then
        width, height = layer.layerWidth, layer.layerHeight
    else
        width, height = ns.Journey.MapYards(rec.mapID)
    end
    if not width or not height then return nil end
    local function Include(points)
        for i = 1, #points - 1, 2 do
            local x, y = points[i], points[i + 1]
            minX, maxX, minY, maxY = math.min(minX, x), math.max(maxX, x), math.min(minY, y), math.max(maxY, y)
        end
    end
    Include(current)
    if prior then Include(prior) end
    local column = prior and (WIDTH - 2 * INSET - MAP.gap) / 2 or (WIDTH - 2 * INSET)
    local scale = math.min((column - 22) / math.max(1, width * (maxX - minX)),
        (MAP.height - 24) / math.max(1, height * (maxY - minY)))
    -- Keep enough terrain around a short trace to orient the reader.
    if layer then scale = math.min(scale, MAP.height / (height * MAP.context)) end
    local left, right, insetX = CropAxis(minX, maxX, width, column, scale, layer)
    local top, bottom, insetY = CropAxis(minY, maxY, height, MAP.height, scale, layer)
    return { current = current, prior = prior, width = column, layer = layer, pieces = pieces,
        window = { left, top, right, bottom }, insetX = insetX, insetY = insetY,
        chartWidth = (right - left) * scale, scale = scale, sx = width * scale, sy = height * scale }
end

local function PrintChart(map, left, top, mask)
    local x, y = left + map.insetX, top + map.insetY
    if mask then
        local height = (map.window[4] - map.window[2]) * map.scale
        paper.Place(mask, x, y, map.chartWidth, height)
    end
    local function SetFinish(texture)
        if texture.travelMask ~= mask then
            if texture.travelMask then texture:RemoveMaskTexture(texture.travelMask) end
            if mask then texture:AddMaskTexture(mask) end
            texture.travelMask = mask
        end
        texture:SetAlpha(MAP_ALPHA)
    end
    local base, areas, loaded = MapArt.Print(map.layer, map.pieces, map.window,
        x, y, map.chartWidth, TINT, chartPaper, tiles, explored, nil, SetFinish)
    return loaded and base + areas > 0
end

local function Sketch(points, map, left, top)
    local x0 = left + map.insetX - map.window[1] * map.scale
    local y0 = top + map.insetY - map.window[2] * map.scale
    local function At(i)
        return x0 + points[i] * map.sx, y0 + points[i + 1] * map.sy
    end
    local colour = Style.INK_STRONG
    for i = 1, #points - 2, 2 do
        local x, y = At(i)
        local nx, ny = At(i + 2)
        local dx, dy = nx - x, ny - y
        local width = math.sqrt(dx * dx + dy * dy)
        if width > 0.2 then
            local texture = tracks:Next()
            texture:SetColorTexture(colour[1], colour[2], colour[3], 0.8)
            paper.Place(texture, (x + nx - width) / 2, (y + ny - 1.6) / 2, width, 1.6, math.atan2(-dy, dx))
        end
    end
    -- A small dot starts the road and a larger dot says where it ended.
    for i, p in ipairs({ 1, #points - 1 }) do
        local x, y = At(p)
        local d = 2 * i + 1
        local point = tracks:Next()
        point:SetColorTexture(colour[1], colour[2], colour[3], 1)
        paper.Place(point, x - d / 2, y - d / 2, d, d, math.pi / 4)
    end
end

local function Put(frame, words, left, top)
    frame:SetShown(words ~= nil)
    if not words then return 0 end
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", view.sheet, "TOPLEFT", left, -top)
    frame:SetText(words)
    return math.ceil(frame:GetStringHeight() or 0) + GAP
end

function Travel.Open(rec)
    if not Diary.page or not ns.UI.JournalShowing("journey") then return end
    if not view then Build(Diary.page) end
    local earlier, now = Travel.Previous(ns.Journey.Mine(), rec), ns.Now()
    local map = Comparison(rec, earlier)
    local y = INSET
    y = y + Put(view.heading, Travel.Label(rec), INSET, y)
    y = y + Put(view.summary, Travel.Summary(rec), INSET, y)
    y = y + Put(view.foes, Travel.AlongTheWay(rec), INSET, y)
    local side = map and map.prior and (INSET + map.width + MAP.gap) or INSET
    local dateA = map and map.prior and Format.DayLabel(earlier.t, now) or nil
    local dateB = map and Format.DayLabel(rec.t, now) or nil
    if dateA and dateA == dateB then
        dateA, dateB = L["Earlier approach"], L["This approach"]
    end
    local labels = math.max(Put(view.last, dateA, INSET, y), Put(view.current, dateB, side, y))
    y = y + labels
    local mapAt = y
    if map then y = y + MAP.height + GAP end
    paper.Reshape(WIDTH, y + 40)
    paper.Fall("road:" .. tostring(rec.t))
    paper.Lay()
    LayStock(y + 40)
    tiles:Begin()
    explored:Begin()
    if map and map.layer then
        if not (PrintChart(map, side, mapAt, edges[1])
                and (not map.prior or PrintChart(map, INSET, mapAt, edges[2]))) then
            tiles:Begin()
            explored:Begin()
        end
    end
    tiles:Finish()
    explored:Finish()
    tracks:Begin()
    if map then
        if map.prior then Sketch(map.prior, map, INSET, mapAt) end
        Sketch(map.current, map, side, mapAt)
    end
    tracks:Finish()
    view.back:PlaceAt(INSET, y)
    GameTooltip:Hide()
    view:Show()
    Pad.Refresh()
end

function Travel.View()
    return view
end

Pad.RegisterScope("travel-story", {
    layer = 34,
    host = function() return ns.UI.Journal.journal end,
    active = function() return view and view:IsShown() and ns.UI.JournalShowing("journey") end,
    build = function(focus)
        focus:Group("road", { mode = "list" })
        focus:Add("road", { key = "put away", frame = view.back, words = view.back.label })
    end,
    back = Close,
    legend = function() return { { "PAD1", L["Put the card away"], main = true }, { "PAD2", L["Put the card away"] } } end,
})
