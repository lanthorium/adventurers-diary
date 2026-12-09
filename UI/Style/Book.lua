-- The book itself (Style, from UI/Style/Tokens.lua): the open pages with
-- the stack beneath, paper grain, the gutter, the ribbons, and the brass
-- the cover's corners and the medallions share. The cover, the loose sheet
-- and the book closed are in UI/Style/Cover.lua.

local addonName, ns = ...

local Style = ns.Style

--------------------------------------------------------------------------
-- Pieces
--------------------------------------------------------------------------

local STACK = 12
local STACK_LIMIT = 26
local RIM_WIDTH, RIM_DEPTH = 38, 10
-- 32 x 256 cells with a one-texel gutter, baked by Dev/bake_diary_edges.py.
local RIM_COLUMNS, RIM_ROWS = 16, 4
local RIM_U, RIM_V = 1 / 512, 1 / 1024

local GUTTER_DIP = 7

-- Shading along the pages' top and bottom edges: { top?, depth, alpha at
-- the edge }. A tight dark band where the cover's lip overhangs the pages,
-- then a long soft falloff.
local EDGE_SHADES = {
    { "TOP", 24, 0, 0.22 },
    { "BOTTOM", 20, 0.18, 0 },
}

-- Each fore-edge is baked against the silhouette of its open leaf. The
-- chosen cell shows how many leaves lie beneath it, with the cover exposed
-- on a side that has none.
local function PageStack(book)
    local rims, loaded = {}, {}
    for i, side in ipairs({ "LEFT", "RIGHT" }) do
        local rim = book:CreateTexture(nil, "BACKGROUND", nil, -8)
        rim:SetPoint("TOP" .. side, book, "TOP" .. side)
        rim:SetPoint("BOTTOM" .. side, book, "BOTTOM" .. side)
        rim:SetWidth(RIM_WIDTH)
        loaded[i] = rim:SetTexture(Style.JOURNAL_ART.paperEdges) ~= false
        rims[i] = rim
    end

    local function Lay(side, count)
        local rim = rims[side]
        local visible = loaded[side] and count > 0
        rim:SetShown(visible)
        if not visible then return STACK end
        count = math.min(count, STACK_LIMIT)
        local cell = (side - 1) * STACK_LIMIT + count - 1
        local column, row = cell % RIM_COLUMNS, math.floor(cell / RIM_COLUMNS)
        local left, right = column / RIM_COLUMNS + RIM_U, (column + 1) / RIM_COLUMNS - RIM_U
        if side == 2 then left, right = right, left end
        rim:SetTexCoord(left, right, row / RIM_ROWS + RIM_V, (row + 1) / RIM_ROWS - RIM_V)
        return STACK - math.min(2 * count, RIM_DEPTH)
    end

    function book:SetStack(left, right)
        self.stackPages = { left, right }
        return Lay(1, left), Lay(2, right)
    end
    book:SetStack(2, 2)
end

-- The open book: two parchment pages, a gutter between them, darker edges,
-- and the stack of pages beneath showing at the outer edges. Positions on
-- the pages stay measured from the book's own edges; the open pages start
-- STACK in from the outer ones.
function Style.Book(parent, leftWidth, width, height)
    local book = CreateFrame("Frame", nil, parent)
    local BOOK_RIGHT = width - STACK

    -- Leave the ends of the binding exposed between the leaves and cover.
    -- Both pieces are on the cover, behind all paper and controls.
    local spine = parent:CreateTexture(nil, "BACKGROUND", nil, -3)
    spine:SetPoint("TOP", book, "TOPLEFT", leftWidth, 3)
    spine:SetPoint("BOTTOM", book, "BOTTOMLEFT", leftWidth, -12)
    spine:SetWidth(34)
    spine:SetTexture(Style.JOURNAL_ART.spine)
    local bookmark = parent:CreateTexture(nil, "BACKGROUND", nil, -3)
    bookmark:SetPoint("TOPLEFT", book, "BOTTOMLEFT", leftWidth + 13, 12)
    bookmark:SetSize(13, 28)
    bookmark:SetTexture(Style.JOURNAL_ART.bookmark)

    -- The atlas paints each leaf in one pass. The plain stock follows its
    -- outline too, with a solid fill available if the atlas cannot load.
    local P, INK, W = Style.PAPER, Style.INK, Style.WORKSPACE
    local curvedEdges = {}
    local function Leaf(x1, x2, left)
        local flat = book:CreateTexture(nil, "BACKGROUND", nil, -6)
        flat:SetPoint("TOPLEFT", book, "TOPLEFT", x1, 0)
        flat:SetPoint("BOTTOMRIGHT", book, "BOTTOMLEFT", x2, 0)
        flat:SetColorTexture(P[1], P[2], P[3], 1)

        local mask = book:CreateMaskTexture()
        mask:SetAllPoints(flat)
        if mask:SetTexture(Style.JOURNAL_ART.parchment, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE") ~= false then
            flat:AddMaskTexture(mask)
        end
        local u = left and 0 or 0.5
        mask:SetTexCoord(u, u + 0.5, 0, 1)

        local painted = book:CreateTexture(nil, "BACKGROUND", nil, -5)
        painted:SetAllPoints(flat)
        for _, shade in ipairs(EDGE_SHADES) do
            local edge, depth, from, to = unpack(shade)
            local band = book:CreateTexture(nil, "BACKGROUND", nil, -4)
            band:SetPoint(edge .. "LEFT", flat, edge .. "LEFT")
            band:SetPoint(edge .. "RIGHT", flat, edge .. "RIGHT")
            band:SetHeight(depth)
            Style.Shade(band, "VERTICAL", INK[1], INK[2], INK[3], from, to)
            band:AddMaskTexture(mask)
            curvedEdges[#curvedEdges + 1] = band
        end
        local outer = left and "LEFT" or "RIGHT"
        local edge = book:CreateTexture(nil, "BACKGROUND", nil, -4)
        edge:SetPoint("TOP" .. outer, flat, "TOP" .. outer)
        edge:SetPoint("BOTTOM" .. outer, flat, "BOTTOM" .. outer)
        edge:SetWidth(24)
        Style.Shade(edge, "HORIZONTAL", INK[1], INK[2], INK[3], left and 0.20 or 0, left and 0 or 0.20)
        edge:AddMaskTexture(mask)
        curvedEdges[#curvedEdges + 1] = edge
        return painted, mask, flat
    end
    book.paperMasks, book.paperStock = {}, {}
    book.paperEdges = { STACK, leftWidth, BOOK_RIGHT }
    book.paperLeft, book.paperMasks[1], book.paperStock[1] = Leaf(STACK, leftWidth, true)
    book.paperRight, book.paperMasks[2], book.paperStock[2] = Leaf(leftWidth, BOOK_RIGHT, false)
    PageStack(book)
    Style.Grain(book, leftWidth, width)

    -- Same book and weather anchors, with different stationery on Settings.
    -- Weather coats start at -4 and remain visible above these surfaces.
    local surface = book:CreateTexture(nil, "BACKGROUND", nil, -6)
    surface:SetAllPoints()
    surface:SetColorTexture(unpack(W.paper))
    surface:Hide()
    book.settingsSurface = surface
    local sidebar = book:CreateTexture(nil, "BACKGROUND", nil, -5)
    sidebar:SetPoint("TOPLEFT")
    sidebar:SetPoint("BOTTOMLEFT")
    sidebar:SetWidth(leftWidth)
    sidebar:SetColorTexture(unpack(W.sidebar))
    sidebar:Hide()
    book.workspaceGrain = Style.WorkspaceGrain(book)

    function book:ApplyPaper()
        for i, side in ipairs({ "Left", "Right" }) do
            local texture = self["paper" .. side]
            local path, painted = Style.JournalPaper(side)
            local loaded = path ~= nil and texture:SetTexture(path) ~= false
            -- The painted leaves already carry their own cutout.
            local masked = loaded and not painted
            if masked ~= (texture.trialMask == true) then
                if masked then
                    texture:AddMaskTexture(self.paperMasks[i])
                else
                    texture:RemoveMaskTexture(self.paperMasks[i])
                end
                texture.trialMask = masked
            end
            local alpha = painted and math.min(1, Style.GrainStrength()) or 1
            local u = (i - 1) / 2
            if painted then texture:SetTexCoord(u, u + 0.5, 0, 1) else texture:SetTexCoord(0, 1, 0, 1) end
            texture:SetAlpha(self.workspace and 0 or alpha)
            texture:SetShown(loaded and alpha > 0)
            self.paperStock[i]:SetAlpha(self.workspace and 0 or 1)
            self.paperStock[i]:SetShown(not painted or not loaded or alpha < 1)
            for _, layer in ipairs(self.leafGrain[i]) do layer:SetShown(not painted) end
        end
    end
    book:ApplyPaper()
    Style.Gutter(book, leftWidth, curvedEdges)

    function book:SetWorkspace(workspace)
        if self.workspace == workspace then return end
        self.workspace = workspace
        surface:SetShown(workspace)
        sidebar:SetShown(workspace)
        spine:SetShown(not workspace)
        bookmark:SetShown(not workspace)
        for _, piece in ipairs(curvedEdges) do piece:SetShown(not workspace) end
        self:ApplyPaper()
        self:ApplyGrain()
    end

    return book
end

-- The painted leaves carry their own grain. For alternate paper trials,
-- layer the stationery texture twice per page at different crops and
-- strengths. Each entry is { page, texcoords (l, r, t, b), alpha }.
local GRAIN_LAYERS = {
    { 1, { 0.10, 0.95, 0.02, 0.98 }, 0.25 },
    { 1, { 0.90, 0.20, 0.95, 0.15 }, 0.11 },
    { 2, { 0.95, 0.12, 0.04, 0.96 }, 0.21 },
    { 2, { 0.35, 0.92, 0.45, 0.98 }, 0.125 },
}

-- { x, y as fractions of the book, diameter in pixels, alpha }. Each stain is
-- three stacked discs, so its edge steps off instead of ending sharp.
local STAINS = {
    { 0.06, 0.88, 120, 0.044 },
    { 0.27, 0.18, 70, 0.031 },
    { 0.52, 0.80, 170, 0.038 },
    { 0.83, 0.62, 90, 0.031 },
    { 0.95, 0.10, 140, 0.038 },
    { 0.70, 0.95, 60, 0.038 },
}

local grainStrength = 1

function Style.Grain(book, leftWidth, width)
    book.grain = {}
    book.leafGrain = { {}, {} }
    local path = Style.Art("grain")
    if path then
        for _, layer in ipairs(GRAIN_LAYERS) do
            local texture = book:CreateTexture(nil, "BORDER", nil, 0)
            -- Clear of the dip at the fold, where it would lighten the leather.
            if layer[1] == 1 then
                texture:SetPoint("TOPLEFT", STACK, -GUTTER_DIP)
                texture:SetPoint("BOTTOMRIGHT", book, "BOTTOMLEFT", leftWidth, GUTTER_DIP)
            else
                texture:SetPoint("TOPLEFT", leftWidth, -GUTTER_DIP)
                texture:SetPoint("BOTTOMRIGHT", -STACK, GUTTER_DIP)
            end
            texture:SetTexture(path)
            texture:SetTexCoord(unpack(layer[2]))
            texture:AddMaskTexture(book.paperMasks[layer[1]])
            book.grain[#book.grain + 1] = { texture = texture, alpha = layer[3] }
            local leaf = book.leafGrain[layer[1]]
            leaf[#leaf + 1] = texture
        end
    end

    local circle = Style.Art("circle")
    if circle then
        local INK = Style.INK
        book.stains = {}
        for _, stain in ipairs(STAINS) do
            for step = 1, 3 do
                local size = stain[3] * (1.1 - step * 0.2)
                local disc = book:CreateTexture(nil, "BORDER", nil, 1)
                disc:SetSize(size, size)
                disc:SetTexture(circle)
                disc:SetVertexColor(INK[1], INK[2], INK[3], 1)
                disc:AddMaskTexture(book.paperMasks[stain[1] * width < leftWidth and 1 or 2])
                book.stains[#book.stains + 1] = { texture = disc, alpha = stain[4] / 2, x = stain[1], y = stain[2] }
            end
        end
        book:SetScript("OnSizeChanged", function(self, width, height)
            for _, stain in ipairs(self.stains) do
                stain.texture:ClearAllPoints()
                stain.texture:SetPoint("CENTER", self, "TOPLEFT", stain.x * width, -stain.y * height)
            end
        end)
    end

    function book:ApplyGrain()
        local strength = self.workspace and 0 or grainStrength
        for _, layer in ipairs(self.grain) do layer.texture:SetAlpha(layer.alpha * strength) end
        for _, stain in ipairs(self.stains or {}) do stain.texture:SetAlpha(stain.alpha * strength) end
        if self.workspaceGrain then self.workspaceGrain:SetAlpha(self.workspace and 0.045 * grainStrength or 0) end
    end
    book:ApplyGrain()
end

-- "Paper Texture Intensity" in the settings, passed in from there, and
-- `/sd art grain <percent>`: 100 is the designed strength, 0 is flat colour.
function Style.SetGrain(percent)
    grainStrength = math.max(0, math.min(percent, 300)) / 100
    ns.Fire("SD_PAPER_CHANGED")
end

-- How strong the grain is now (Style.SetGrain), for the paper that is not
-- the book's: whatever carries the grain art multiplies its alpha by this.
function Style.GrainStrength() return grainStrength end

-- Dyes shared with the closed journal and the Dungeon View.
Style.RIBBONS = {
    red = { cloth = { 0.52, 0.07, 0.05 }, edge = { 0.28, 0.03, 0.02 } },
    purple = { cloth = { 0.34, 0.12, 0.42 }, edge = { 0.17, 0.05, 0.22 } },
    gray = { cloth = { 0.40, 0.39, 0.37 }, edge = { 0.21, 0.20, 0.19 }, sheen = { 1, 1, 0.95 } },
    green = { cloth = { 0.15, 0.30, 0.17 }, edge = { 0.06, 0.14, 0.07 } },
    teal = { cloth = { 0.10, 0.31, 0.33 }, edge = { 0.04, 0.14, 0.16 } },
    amber = { cloth = { 0.46, 0.24, 0.08 }, edge = { 0.23, 0.11, 0.03 }, sheen = { 1, 0.82, 0.55 } },
}

function Style.JournalClose(button)
    local function Cell(index, layer)
        local texture = button:CreateTexture(nil, layer)
        texture:Hide()
        if texture:SetTexture(Style.JOURNAL_ART.closeButton) == false then return end
        texture:SetAllPoints(button)
        local u = index / 4
        texture:SetTexCoord(u + .5 / 256, u + .25 - .5 / 256, .5 / 64, 1 - .5 / 64)
        texture:SetSnapToPixelGrid(false)
        texture:SetTexelSnappingBias(0)
        return texture
    end

    local normal = Cell(0, "ARTWORK")
    if not normal then return end
    local pushed = Cell(1, "ARTWORK")
    local disabled = Cell(2, "ARTWORK")
    local highlight = Cell(3, "HIGHLIGHT")
    if not (pushed and disabled and highlight) then return end

    -- Keep the journal button's native action and narration. Swap its art
    -- only once every state is available, so missing art leaves a usable X.
    button:SetNormalTexture(normal)
    button:SetPushedTexture(pushed)
    button:SetDisabledTexture(disabled)
    button:SetHighlightTexture(highlight, "BLEND")
    normal:Show()
end

-- The same button handles pointer input and the controller page turn.
function Style.JournalTab(cover, width, height, ribbon, reverse, onClick)
    local label = ribbon.label
    local cloth = (Style.RIBBONS[ribbon.colour] or Style.RIBBONS.gray).cloth
    local tab = CreateFrame("Button", nil, cover)
    tab:SetSize(width, height)
    tab:SetHitRectInsets(0, 0, 0, -4)
    tab.label = label

    -- The stock lies on the leather between the board's shadow and the
    -- binding. Its own shaded tail extends under the uneven paper lip.
    local stock = cover:CreateTexture(nil, "BACKGROUND", nil, -4)
    local painted = stock:SetTexture(Style.JOURNAL_ART.indexTab) ~= false
    if stock.SetSnapToPixelGrid then
        stock:SetSnapToPixelGrid(false)
        stock:SetTexelSnappingBias(0)
    end

    local text = Style.Text(tab, Style.FONT.strong)
    text:SetPoint("TOPLEFT", 9, -7)
    text:SetPoint("BOTTOMRIGHT", -9, -3)
    text:SetJustifyH("CENTER")
    text:SetJustifyV("MIDDLE")
    text:SetWordWrap(true)
    text:SetMaxLines(2)
    text:SetText(label)
    if text:GetUnboundedStringWidth() > width - 18 then text:SetFontObject(Style.FONT.small) end
    text:SetShadowOffset(0, -1)

    local W = Style.WORKSPACE
    local tabFill = tab:CreateTexture(nil, "BACKGROUND")
    tabFill:SetPoint("TOPLEFT", 0, -2)
    tabFill:SetPoint("BOTTOMRIGHT", 0, 0)
    tabFill:Hide()
    local underline = tab:CreateTexture(nil, "ARTWORK")
    underline:SetPoint("BOTTOMLEFT", 0, 0)
    underline:SetPoint("BOTTOMRIGHT", 0, 0)
    underline:SetHeight(2)
    underline:SetColorTexture(unpack(W.brass))
    underline:Hide()

    local hovered = false
    local function Paint()
        local workspace = tab.workspace
        stock:SetShown(not workspace)
        tabFill:SetShown(workspace == true)
        underline:SetShown(workspace == true and tab.active)
        if workspace then
            tabFill:SetColorTexture(unpack((tab.active or hovered) and { 0.22, 0.29, 0.32 } or W.slate))
            text:SetTextColor(0.98, 0.96, 0.89)
            text:SetShadowColor(0, 0, 0, 0)
            return
        end
        local light = hovered and 0.50 or 0.43
        local r, g, b = light + 0.40 * cloth[1], light + 0.40 * cloth[2], light + 0.40 * cloth[3]
        if painted then
            local u0, u1 = tab.active and 0.5 or 0, tab.active and 1 or 0.5
            stock:SetTexCoord(reverse and u1 or u0, reverse and u0 or u1, 0, 1)
            if tab.active then stock:SetVertexColor(1, 1, 1) else stock:SetVertexColor(r, g, b) end
        elseif tab.active then
            stock:SetColorTexture(unpack(Style.PAPER))
        else
            stock:SetColorTexture(r * 0.45, g * 0.39, b * 0.32)
        end
        if tab.active then
            text:SetTextColor(unpack(Style.INK_STRONG))
            text:SetShadowColor(0, 0, 0, 0)
        else
            if hovered then text:SetTextColor(1, 0.98, 0.91) else text:SetTextColor(0.99, 0.95, 0.85) end
            text:SetShadowColor(0.08, 0.04, 0.02, 0.8)
        end
    end
    function tab:SetActive(active, workspace)
        if self.active ~= active then
            -- The paper cut starts 13 texels higher, about 5 UI units here.
            -- Meet in the middle without moving the button or its label.
            local lift = painted and (active and -3 or 2) or 0
            stock:SetPoint("TOPLEFT", self, "TOPLEFT", 1, 1 + lift)
            stock:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -1, -20 + lift)
        end
        self.active = active
        self.workspace = workspace
        Paint()
    end
    Style.Tooltip(tab, function() return label end, "ANCHOR_BOTTOM", function(_, over)
        hovered = over
        Paint()
    end)
    tab:SetScript("OnClick", onClick)
    tab:SetActive(false)
    return tab
end

-- Where the pages meet. Each page curves down into the binding, so the
-- shadow deepens faster the closer it gets: three gradients of falling width
-- stack into that curve. Just before the dip the paper bulges toward the
-- light, so a faint highlight band sits there. The binding thread is
-- painted into the leaves.
--
-- { distance from the fold, width, alpha at the fold side }, mirrored on
-- both pages.
local GUTTER_SHADOWS = {
    { 0, 46, 0.10 },
    { 0, 20, 0.16 },
    { 0, 7, 0.28 },
}
local GUTTER_LIGHT = { 20, 9, 0.10 }  -- distance, half width, peak alpha

function Style.Gutter(book, x, pieces)
    local INK = Style.INK

    -- `side` is -1 for the left page, 1 for the right. `from` and `to` are
    -- distances from the fold; alphas follow the same direction.
    local function Band(sublevel, side, from, to, r, g, b, nearAlpha, farAlpha)
        local band = book:CreateTexture(nil, "BACKGROUND", nil, sublevel)
        pieces[#pieces + 1] = band
        local left, right = x + side * from, x + side * to
        if side < 0 then left, right = right, left end
        band:SetPoint("TOPLEFT", left, 0)
        band:SetPoint("BOTTOMRIGHT", book, "BOTTOMLEFT", right, 0)
        -- HORIZONTAL runs left to right, so the near end flips with the side.
        if side < 0 then
            Style.Shade(band, "HORIZONTAL", r, g, b, farAlpha, nearAlpha)
        else
            Style.Shade(band, "HORIZONTAL", r, g, b, nearAlpha, farAlpha)
        end
        band:AddMaskTexture(book.paperMasks[side < 0 and 1 or 2])
    end

    for _, side in ipairs({ -1, 1 }) do
        for _, shadow in ipairs(GUTTER_SHADOWS) do
            Band(-3, side, shadow[1], shadow[1] + shadow[2], INK[1], INK[2], INK[3], shadow[3], 0)
        end
        local d, half, peak = GUTTER_LIGHT[1], GUTTER_LIGHT[2], GUTTER_LIGHT[3]
        Band(-2, side, d, d + half, 1, 0.97, 0.88, 0, peak)
        Band(-2, side, d + half, d + 2 * half, 1, 0.97, 0.88, peak, 0)
    end
end

-- The cover's brass (UI/Style/Cover.lua): its corner guards. The medallions
-- (UI/Style/Person.lua) are ringed in the same brass.
Style.BRASS_LIGHT, Style.BRASS_MID, Style.BRASS_DARK = { 0.96, 0.82, 0.50 }, { 0.70, 0.53, 0.24 },
    { 0.30, 0.20, 0.08 }
