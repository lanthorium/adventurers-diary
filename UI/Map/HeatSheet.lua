-- The journal's map: where you saw someone, as heat over the map art, on a
-- loose sheet of paper lying across both pages of the open book.
--
-- The map follows the folds of the paper. It uses the client's tiles and
-- exploration layers (UI/Map/Art.lua), or plain paper when art is unavailable.
-- Cartography paints the sighting styles over that ground and can replace it
-- with separately reviewed artwork. The last-seen mark and map links belong
-- to the sheet so they stay in place across style changes.

local addonName, ns = ...

local Format = ns.UI.Format
local L, Fmt = ns.L, ns.Fmt

local Style = ns.Style

-- The sheet and what is on it, in its own coordinates. The map gets the
-- room under the header and is fitted into it by its art's shape.
local SHEET = { w = 600, h = 492, margin = 30, header = 34, mapTop = 58, mapW = 540, mapH = 360,
    key = 20, also = 44 }
local DEFAULT_ASPECT = 1002 / 668  -- a classic zone map
local NATIVE_TINT = { 1, 1, 1 }
local FRAME = { width = 4, alpha = 0.65 }
local ALSO_LINKS = 6

local function MapName(mapID)
    return ns.MapName(mapID) or Fmt(L["Map %d"], mapID)
end

ns.UI.MapSheet = {}

-- `parent` is what the sheet lies on: it covers it, and a click on it
-- outside the sheet puts the sheet away.
function ns.UI.MapSheet.New(parent, atmosphere)
    local W, H = SHEET.w, SHEET.h
    local P = Style.PAPER

    local view, K = ns.UI.LooseSheet(parent, W, H)
    local S = view.sheet
    local Place, PlaceText, Width = K.Place, K.PlaceText, K.Width
    local Texture, Pool, Split, Bend, Link = K.Texture, K.Pool, K.Split, K.Bend, K.Link

    ----------------------------------------------------------------------
    -- The map

    -- Under the art, and in its place where there is none; the border;
    -- the art's tiles, and over them the areas explored. All cut along the
    -- mesh.
    local backgroundPool = Pool("BORDER", 1)
    local framePool = Pool("ARTWORK", 3)
    local tilePool = Pool("BORDER", 2)
    local exploredPool = Pool("BORDER", 3)

    local weatherPool = Pool("BORDER", 5)
    local weatherCoats, weatherScale, weatherFacets
    local function PaintWeather()
        if not (view:IsShown() and weatherCoats and weatherFacets) then return end
        weatherPool:Begin()
        for _, coat in ipairs(weatherCoats) do
            local file = "Interface\\AddOns\\" .. addonName .. "\\Art\\Journal\\weather-sheet-" .. coat.file .. ".tga"
            for stage, amount in ipairs(coat) do
                if amount * weatherScale > 0.006 then
                    local u, v = (stage - 1) % 2 * 0.5, math.floor((stage - 1) / 2) * 0.5
                    local tx, ty = 0.5 / 1024, 0.5 / 512
                    for _, facet in ipairs(weatherFacets) do
                        local texture = weatherPool:Next()
                        if texture.weatherFile ~= file then
                            texture.weatherFile = file
                            texture.weatherLoaded = texture:SetTexture(file) ~= false
                        end
                        if texture.weatherFacet ~= facet or texture.weatherStage ~= stage then
                            texture.weatherFacet, texture.weatherStage = facet, stage
                            local x0, y0, x1, y1 = facet.x0, facet.y0, facet.x1, facet.y1
                            texture:SetTexCoord(u + tx + x0 / W * (0.5 - 2 * tx), u + tx + x1 / W * (0.5 - 2 * tx),
                                v + ty + y0 / H * (0.5 - 2 * ty), v + ty + y1 / H * (0.5 - 2 * ty))
                            Bend(texture, x0, y0, x1, y1)
                        end
                        if texture.weatherLoaded then
                            local alpha = amount * weatherScale * facet.wash
                            if texture.weatherAlpha ~= alpha then
                                texture.weatherAlpha = alpha
                                texture:SetAlpha(alpha)
                            end
                        else
                            texture:Hide()
                        end
                    end
                end
            end
        end
        weatherPool:Finish()
    end

    local function WeatherLayout(mx, my, mw, mh)
        if not atmosphere then return end
        weatherFacets = {}
        local function Facets(x0, y0, x1, y1, wash)
            local function Add(a, b, c, d)
                weatherFacets[#weatherFacets + 1] = { x0 = a, y0 = b, x1 = c, y1 = d, wash = wash }
            end
            if view.bends then Split(x0, y0, x1, y1, Add) else Add(x0, y0, x1, y1) end
        end
        local right, bottom = mx + mw, my + mh
        -- Printed geographic names share the tiles' layer, so keep the
        -- weather lighter over the print. The paper margins catch more.
        Facets(0, 0, W, my, 0.62)
        Facets(0, bottom, W, H, 0.62)
        Facets(0, my, mx, bottom, 0.62)
        Facets(right, my, W, bottom, 0.62)
        Facets(mx, my, right, bottom, 0.18)
        PaintWeather()
    end

    if atmosphere then
        atmosphere:SetMapPainter(function(coats, scale)
            weatherCoats, weatherScale = coats, scale
            PaintWeather()
        end)
    end

    -- Prints ink over the rectangle x0, y0 to x1, y1, cut along the mesh
    -- and lit with it.
    local function Ink(x0, y0, x1, y1)
        local I = Style.INK_STRONG
        Split(x0, y0, x1, y1, function(a, b, c, d, light)
            local texture = framePool:Next()
            texture:SetColorTexture(I[1] * light, I[2] * light, I[3] * light, FRAME.alpha)
            Bend(texture, a, b, c, d)
        end)
    end

    -- The border round the map's box: a band of ink all round.
    local function PrintFrame(mx, my, mw, mh)
        local d = FRAME.width
        local x0, y0, x1, y1 = mx, my, mx + mw, my + mh
        Ink(x0 - d, y0 - d, x1 + d, y0)
        Ink(x0 - d, y1, x1 + d, y1 + d)
        Ink(x0 - d, y0, x0, y1)
        Ink(x1, y0, x1 + d, y1)
    end

    -- The same location symbol in the artwork and its key. A paper spot
    -- keeps it legible on the busiest areas of the map.
    local function Sighting(size, layer)
        local parts = {}
        local icon = Texture(layer, 2)
        if Style.MapIcon(icon, "sighting") then
            local halo = Texture(layer, 1)
            Style.Disc(halo, P[1], P[2], P[3], 0.9)
            parts = { { texture = halo, w = size + 2, h = size + 2 }, { texture = icon, w = size, h = size } }
        else
            icon:Hide()
            -- An inked X on clients without the location symbol.
            local length = size * 0.8
            for _, part in ipairs({ { length + 3, 4.5, P, 0.85, 1 }, { length, 2, Style.RUBRIC, 1, 2 } }) do
                for _, turn in ipairs({ math.pi / 4, -math.pi / 4 }) do
                    local stroke = Texture(layer, part[5])
                    stroke:SetColorTexture(part[3][1], part[3][2], part[3][3], part[4])
                    parts[#parts + 1] = { texture = stroke, w = part[1], h = part[2], turn = turn }
                end
            end
        end
        local mark = {}
        function mark:Place(x, y)
            for _, p in ipairs(parts) do Place(p.texture, x - p.w / 2, y - p.h / 2, p.w, p.h, p.turn) end
        end
        function mark:SetShown(on)
            self.shown = on
            for _, p in ipairs(parts) do p.texture:SetShown(on) end
        end
        function mark:IsShown() return self.shown == true end
        function mark:Hide() self:SetShown(false) end
        return mark
    end
    view.marker = Sighting(16, "OVERLAY")
    view.marker:Hide()

    view.empty = Style.Text(S, Style.FONT.faded)
    view.empty:SetJustifyH("CENTER")

    ----------------------------------------------------------------------
    -- Header and key

    -- The map's menu's generator (the maps as they are now), or nil where
    -- there is none: the mouse's menu and the pad's (UI/Journal/PeoplePad.lua).
    function view.mapMenu()
        if not view.maps or #view.maps == 0 then return nil end
        local choices = {}
        for _, entry in ipairs(view.maps) do
            choices[#choices + 1] = { label = Fmt(L["%1$s (%2$d)"], MapName(entry.mapID), entry.total), key = entry.mapID }
        end
        return Style.ChoiceGenerator(L["Show map"], choices, function() return view.mapID end, function(mapID)
            view.mapID = mapID
            view:Refresh()
        end)
    end
    view.mapButton = Link(Style.FONT.page, function(self)
        local generator = view.mapMenu()
        if generator then MenuUtil.CreateContextMenu(self, generator) end
    end)

    local function SetScope(everyone)
        return function()
            if view.everyone == everyone then return end
            view.everyone = everyone
            view.mapID = nil
            view:Refresh()
        end
    end
    view.everyoneButton = Link(Style.FONT.body, SetScope(true))
    view.everyoneButton:SetText(L["Everyone"])
    view.bar = Style.Text(S, Style.FONT.small)
    view.bar:SetText("|")
    view.themButton = Link(Style.FONT.body, SetScope(false))

    view.legend = Style.Text(S, Style.FONT.small)
    view.seen = Style.Text(S, Style.FONT.small)
    view.seenCross = Sighting(12, "ARTWORK")

    view.alsoLabel = Style.Text(S, Style.FONT.heading)
    view.alsoLabel:SetText(L["ALSO SEEN IN"])
    view.also = {}
    for i = 1, ALSO_LINKS do
        view.also[i] = Link(Style.FONT.body, function(self)
            view.mapID = self.mapID
            view:Refresh()
        end)
    end

    ----------------------------------------------------------------------
    -- Drawing

    -- The map's box on the sheet, fitted to the art's shape.
    local function MapBox(aspect)
        local mw, mh = SHEET.mapW, SHEET.mapW / aspect
        if mh > SHEET.mapH then mw, mh = SHEET.mapH * aspect, SHEET.mapH end
        return (W - mw) / 2, SHEET.mapTop, mw, mh
    end

    -- Keep the complete map extent, including the outermost sighting cells.
    local function DrawArt(mapID)
        local layer, pieces = ns.UI.MapArt.For(mapID)
        local mx, my, mw, mh = MapBox(layer and layer.layerWidth / layer.layerHeight or DEFAULT_ASPECT)

        backgroundPool:Begin()
        local B = Style.MAP_BACKGROUND
        Split(mx, my, mx + mw, my + mh, function(x0, y0, x1, y1, light)
            local texture = backgroundPool:Next()
            texture:SetColorTexture(B[1] * light, B[2] * light, B[3] * light, 1)
            Bend(texture, x0, y0, x1, y1, true)
        end)
        backgroundPool:Finish()

        framePool:Begin()
        PrintFrame(mx, my, mw, mh)
        framePool:Finish()

        tilePool:Begin()
        exploredPool:Begin()
        local tiles, explored = 0, 0
        if layer then
            tiles, explored = ns.UI.MapArt.Print(layer, pieces, 0, mx, my, mw, NATIVE_TINT, K, tilePool, exploredPool)
        end
        tilePool:Finish()
        exploredPool:Finish()
        view.tileCount, view.exploredCount = tiles, explored
        WeatherLayout(mx, my, mw, mh)

        return { x = mx, y = my, w = mw, h = mh, crop = 0 }
    end

    local function DrawHeat(cells, box)
        view.box = box
        view.cartography:Draw(cells, box)
        view.cellCount = view.cartography.cellCount or 0
    end

    -- The person's last-seen spot, when it is on this map.
    local function DrawMarker(mapID, box)
        local record = view.guid and not view.everyone and ns.Characters.Get(view.guid)
        local seen = record and record.seen
        local visible = seen and seen.mapID == mapID and seen.x and seen.y
            and seen.x >= 0 and seen.x <= 1 and seen.y >= 0 and seen.y <= 1
        if visible then view.marker:Place(box.x + seen.x * box.w, box.y + seen.y * box.h) end
        view.marker:SetShown(visible == true)
    end

    ----------------------------------------------------------------------
    -- Choosing what to show

    local function Scope()
        return (not view.everyone) and view.guid or nil
    end

    -- The header: the map, which opens the list of maps, and whose heat.
    local function FillHeader()
        local y = SHEET.header
        view.mapButton:PlaceAt(SHEET.margin, y - 2)
        local right = W - SHEET.margin
        view.everyoneButton:PlaceAt(right, y, "RIGHT")
        local left = PlaceText(view.bar, right - Width(view.everyoneButton.label) - 10, y, "RIGHT")
        view.themButton:PlaceAt(left - 4, y, "RIGHT")
    end

    -- The key under the map: the heat, the last sighting where available, and
    -- links to the other maps. All of it hidden while there are no maps.
    local function FillKey(maps, total, my, mh)
        local any = #maps > 0
        local styled = view.cartography.plan ~= nil
        local y, left = my + mh + SHEET.key, (W - SHEET.mapW) / 2
        local n = total or 0
        local legend = L["%d sighting here|%d sightings here##plural"]
        view.legend:SetText(any and ns.Plural(n, legend) or "")
        PlaceText(view.legend, left, y)
        local keyWrap = styled and view.cartography:PlaceKey(left, W - left, y + 16)

        local record = view.marker:IsShown() and ns.Characters.Get(view.guid) or nil
        local when = record and record.seen and record.seen.time or nil
        view.seen:SetText(when and Fmt(L["Last seen %s"], Format.At(when)) or "")
        local seenLeft = PlaceText(view.seen, W - left, y, "RIGHT")
        view.seenCross:Place(seenLeft - 9, y)
        view.seenCross:SetShown(when ~= nil)

        local alsoY = my + mh + SHEET.also + (styled and (keyWrap and 22 or 12) or 0)
        local _, labelW = PlaceText(view.alsoLabel, left, alsoY)
        local x, shown = left + labelW + 8, 0
        for _, entry in ipairs(maps) do
            local link = view.also[shown + 1]
            if not link then break end
            if entry.mapID ~= view.mapID then
                link:SetText(Fmt(L["%1$s (%2$d)"], MapName(entry.mapID), entry.total))
                local w = Width(link.label)
                if x + w > W - left then break end
                link.mapID = entry.mapID
                link:PlaceAt(x, alsoY)
                link:Show()
                x, shown = x + w + 14, shown + 1
            end
        end
        for i = shown + 1, #view.also do view.also[i]:Hide() end
        view.alsoLabel:SetShown(shown > 0)
    end

    function view:Refresh()
        local maps = ns.Heat.Maps(Scope())
        self.maps = maps

        K.Lay()

        local record = self.guid and ns.Characters.Get(self.guid)
        local first = record and ns.Characters.Name(self.guid)
        self.themButton:SetText(first and Fmt(L["Just %s"], first:match("^(%S+)")) or L["Just them"])
        self.themButton:SetCurrent(not self.everyone)
        self.everyoneButton:SetCurrent(self.everyone == true)

        if #maps == 0 then
            local box = DrawArt(0)
            DrawHeat({}, box)
            self.marker:Hide()
            self.mapID = nil
            self.mapButton:SetText(L["No maps yet"])
            self.empty:SetText(self.everyone and L["Nobody from your diary seen on a map yet."]
                or L["Not seen on a map yet.\nThis fills in as you see them nearby."])
            PlaceText(self.empty, box.x + box.w / 2, box.y + box.h / 2, "CENTER")
            FillHeader()
            FillKey(maps, 0, box.y, box.h)
            return
        end
        self.empty:SetText("")

        local known = false
        for i = 1, #maps do
            if maps[i].mapID == self.mapID then known = true end
        end
        if not known then
            -- Where the user is now, if they have history here; else the busiest.
            local here = ns.Plain(C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player"))
            self.mapID = maps[1].mapID
            for i = 1, #maps do
                if maps[i].mapID == here then self.mapID = here end
            end
        end

        local cells, total = ns.Heat.Cells(Scope(), self.mapID)
        local box = DrawArt(self.mapID)
        DrawHeat(cells, box)
        DrawMarker(self.mapID, box)

        self.mapButton:SetText(MapName(self.mapID))
        FillHeader()
        FillKey(maps, total, box.y, box.h)
    end

    -- A new person's sheet falls their way; the scope and map are kept for
    -- the same person.
    function view:SetPerson(guid)
        if guid ~= self.guid then self.mapID = nil end
        self.guid = guid
        K.Fall(guid)
        self:Refresh()
    end

    ns.UI.Cartography.Attach(view, K)
    view:Hide()
    return view
end
