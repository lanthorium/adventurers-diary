-- SPDX-License-Identifier: GPL-3.0-or-later
local _, ns = ...
local C, U, L = ns.Cartography, ns.UI.Cartography, ns.L
local Style, UI = ns.Style, ns.UI
local W, H, INSET = 132, 88, 3
local SAMPLE_MAP, SAMPLE_GRID = 1453, 14 -- Stormwind, with larger cells for the thumbnail

local function Place(texture, x, y, right, bottom)
    texture:SetPoint("TOPLEFT", x, -y)
    texture:SetSize(right - x, bottom - y)
end

local function FlatMap(button)
    return {
        Split = function(x, y, right, bottom, draw) draw(x, y, right, bottom, 1) end,
        Bend = Place,
        Pool = function(layer, sublevel)
            return UI.Pool.New(function() return button:CreateTexture(nil, layer, nil, sublevel) end)
        end,
    }
end

local function DrawNative(K, paint, engine, style, box, layer, pieces, cells)
    if layer then
        local scale = math.min(box.w / layer.layerWidth, box.h / layer.layerHeight)
        local w, h = layer.layerWidth * scale, layer.layerHeight * scale
        local x, y = box.x + (box.w - w) / 2, box.y + (box.h - h) / 2
        local tiles, explored = K.Pool("BORDER", 1), K.Pool("BORDER", 2)
        local count, _, loaded = UI.MapArt.Print(layer, pieces, 0, x, y, w, { 1, 1, 1 }, K, tiles, explored)
        if count > 0 and loaded then
            box = { x = x, y = y, w = w, h = h }
        else
            tiles:Begin(); tiles:Finish()
            explored:Begin(); explored:Finish()
        end
    end
    local map, snapshot = U.Paint.NativeSource(cells, style, box.w, box.h, SAMPLE_GRID)
    local plan = engine:BuildNative(map, snapshot, style, style == "blocks" and 1 or 12)
    local compiled = U.Paint.Compile(map, plan, K, box)
    if compiled then paint:Draw(compiled) end
end

local function DrawPreviews(options)
    local pack = C.Packs.ordered[1]
    local points = C.Fixtures.crowded
    local prepared = U.Client.HasArtwork(pack) and C.FromPoints(points, pack.width, pack.height)
    local ok, layer, pieces = pcall(UI.MapArt.For, SAMPLE_MAP, false)
    if not ok then layer, pieces = nil, nil end
    local cells = {}
    for _, point in ipairs(points) do
        local x = math.floor(point.x / pack.width * SAMPLE_GRID)
        local y = math.floor(point.y / pack.height * SAMPLE_GRID)
        local cell = y * SAMPLE_GRID + x
        cells[cell] = (cells[cell] or 0) + point.w
    end

    local engine = C.Engine.New()
    for id, button in pairs(options) do
        local K = FlatMap(button)
        local box = { x = INSET, y = INSET, w = W, h = H }
        local ground = button:CreateTexture(nil, "BORDER")
        ground:SetColorTexture(0.69, 0.62, 0.46, 1)
        Place(ground, box.x, box.y, box.x + box.w, box.y + box.h)
        ground:Show()

        local paint = U.Paint.New(K)
        local style = U.NativeStyle(id)
        local compiled
        if prepared then
            local _
            _, compiled = U.Paint.Prepare(engine, pack, prepared, style, K, box)
        end
        if not (compiled and paint:Draw(compiled)) then
            DrawNative(K, paint, engine, style, box, layer, pieces, cells)
        end
    end
end

UI.Settings.RegisterSection("cartography", { parent = "interface", order = 27, label = L["Cartography"],
    build = function(pane, column)
        local options, ids = {}, { "auto", unpack(C.STYLES) }
        for _, id in ipairs(ids) do
            local button = Style.Link(pane, Style.FONT.body, function() U.SetStyle(id) end)
            button:SetText(U.StyleName(id))
            button.label:ClearAllPoints()
            button.label:SetPoint("LEFT", W + 34, 0)
            button.label:SetWidth(math.min(button.label:GetStringWidth() + 1, column.width - W - 44))
            button.label:SetJustifyH("LEFT")
            button:SetSize(column.width, math.max(H + 2 * INSET, button.label:GetStringHeight() + 10))

            local selected = button:CreateTexture(nil, "BACKGROUND")
            selected:SetAllPoints()
            selected:SetColorTexture(unpack(Style.SELECTED))
            button.selection = selected
            local tick = Style.Tick(button)
            tick:SetPoint("LEFT", W + 13, 0)
            tick:SetChecked(true)
            button.selectionMark = tick

            local hover = button:CreateTexture(nil, "HIGHLIGHT")
            hover:SetAllPoints()
            hover:SetColorTexture(Style.INK[1], Style.INK[2], Style.INK[3], Style.HOVER_ALPHA)

            options[id] = button
            column:Place(button, button:GetHeight(), nil, 4)
            button:Show()
        end
        column:Hint(L["Automatic uses Painted Blocks on People maps with reviewed precincts and Ivory Reserves elsewhere. Applies to every character."])

        function pane:RefreshStyles()
            local current = C.Store.Preferred()
            for id, button in pairs(options) do
                local selected = id == current
                button.current = selected
                button.line:SetShown(not selected)
                button.selection:SetShown(selected)
                button.selectionMark:SetShown(selected)
            end
        end

        function pane:OpenStyles()
            if not self.previewsDrawn then
                DrawPreviews(options)
                self.previewsDrawn = true
            end
            self:RefreshStyles()
        end

        C.Store.Subscribe(pane, function(owner)
            if owner:IsVisible() then owner:RefreshStyles() end
        end)
        pane:HookScript("OnShow", pane.OpenStyles)
    end,
    open = function() UI.Settings.page.panes.cartography:OpenStyles() end,
})
