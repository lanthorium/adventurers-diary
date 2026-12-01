-- The book's cover and the sheets like it (Style, from UI/Style/Tokens.lua):
-- the leather cover with its corner repairs (Style.Cover), the loose sheet
-- the entry editor sits on outside the journal (Style.EntryPaper), the book
-- closed for the parcel at login (Style.ClosedBook). The open book, its
-- ribbons and the brass are
-- in UI/Style/Book.lua, which loads first.

local addonName, ns = ...

local Style = ns.Style
local JOURNAL_ART = "Interface\\AddOns\\" .. addonName .. "\\Art\\Journal\\"
local BOARD_PATH = JOURNAL_ART .. "Boards\\"
local BOARD_FACTIONS = { Alliance = "alliance", Horde = "horde" }
local FIRST_REPAIR_LEVEL, FRESH_FINISH = 10, 0.32
-- The brass (UI/Style/Book.lua), and shadows cast by paper.
local BRASS_LIGHT, BRASS_MID, BRASS_DARK = Style.BRASS_LIGHT, Style.BRASS_MID, Style.BRASS_DARK
local PAPER_SHADOW_ALPHA = 0.5
local PAPER_SHADOW_PAD = 16  -- the transparent margin baked by Dev/shape_diary_paper.py

-- Leather and wear for the journal when closed.
local LEATHER = { 0.32, 0.14, 0.07 }

local LEATHER_GRIME = {
    { { 0.05, 0.85, 0.10, 0.70 }, { 0.12, 0.06, 0.03 }, 0.26 },
    { { 0.95, 0.55, 0.95, 0.35 }, { 0.10, 0.05, 0.02 }, 0.18 },
}

-- The loose entry sheet casts a shadow below and to the right. Both strips
-- fade out, and the corner fades both ways so they meet without overlapping.
local function DropShadow(frame, size)
    local function Texture() return frame:CreateTexture(nil, "BACKGROUND", nil, -8) end
    local right = Texture()
    right:SetPoint("TOPLEFT", frame, "TOPRIGHT", 0, -size)
    right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", size, 0)
    Style.Shade(right, "HORIZONTAL", 0, 0, 0, PAPER_SHADOW_ALPHA, 0)
    local below = Texture()
    below:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", size, 0)
    below:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, -size)
    Style.Shade(below, "VERTICAL", 0, 0, 0, 0, PAPER_SHADOW_ALPHA)
    for row = 0, size - 1 do
        local corner = Texture()
        corner:SetPoint("TOPLEFT", frame, "BOTTOMRIGHT", 0, -row)
        corner:SetSize(size, 1)
        Style.Shade(corner, "HORIZONTAL", 0, 0, 0, PAPER_SHADOW_ALPHA * (1 - (row + 0.5) / size), 0)
    end
end

function Style.Cover(frame, margin, top)
    -- The cuts sit beyond the four repairs and match the painted board's
    -- proportions at the book's design size. The page shadows move independently.
    local leather = Style.JOURNAL_ART.leather
    -- The board art is stored opaque. Cut every slice to the same leather outline.
    local outline = frame:CreateMaskTexture()
    local wrap = "CLAMPTOBLACKADDITIVE"
    if outline:SetTexture(JOURNAL_ART .. "board-outline.tga", wrap, wrap) == false then
        outline = nil
    else
        outline:SetAllPoints(frame)
        outline:SetSnapToPixelGrid(false)
        outline:SetTexelSnappingBias(0)
        outline:Show()
    end

    local function Slices(path, layer)
        local slices = Style.NinePatch(frame, path, 116, 97.5, 1 / 8, 5 / 32, layer)
        if outline then
            for _, slice in ipairs(slices) do slice:AddMaskTexture(outline) end
        end
        return slices
    end

    local function Paint(slices, path)
        for _, piece in ipairs(slices) do
            if piece:SetTexture(path) == false then return false end
        end
        return true
    end

    local board, current = Slices(leather, -7), leather
    local finish, finishArt, finishAlpha = nil, nil, 0
    local function FreshFinish(alpha)
        if alpha > 0 then
            if not finish then
                finish = Slices(nil, -6)
                for _, piece in ipairs(finish) do
                    piece:SetBlendMode("ADD")
                    piece:SetVertexColor(1, 0.9, 0.78)
                end
            end
            if finishArt ~= current then
                if Paint(finish, current) then finishArt = current else finishArt, alpha = nil, 0 end
            end
        end
        if finishAlpha == alpha then return end
        for _, piece in ipairs(finish) do
            piece:SetAlpha(alpha)
            piece:SetShown(alpha > 0)
        end
        finishAlpha = alpha
    end

    function frame:SetBackingBoard(faction, level)
        local path = leather
        if BOARD_FACTIONS[faction] and type(level) == "number" and level >= 1 then
            local decade = math.min(6, math.floor(level / FIRST_REPAIR_LEVEL))
            path = ("%s%s-%d.blp"):format(BOARD_PATH, BOARD_FACTIONS[faction], decade)
        end
        if current ~= path then
            if Paint(board, path) then
                current = path
            else
                for _, fallback in ipairs(board) do fallback:SetTexture(leather) end
                current = leather
            end
        end
        -- The fresh binding catches more light until frequent use wears the
        -- finish down. Adding the board back in lifts its grain and hardware
        -- together, beneath the paper shadow and live weather.
        local alpha = current ~= leather and level < FIRST_REPAIR_LEVEL
            and FRESH_FINISH * (FIRST_REPAIR_LEVEL - level) / (FIRST_REPAIR_LEVEL - 1) or 0
        FreshFinish(alpha)
    end

    -- A soft cast from the shaped paper. The transparent margin lets it
    -- fade over the leather without hard joins at the corners.
    local shadow = frame:CreateTexture(nil, "BACKGROUND", nil, -5)
    shadow:SetShown(shadow:SetTexture(Style.JOURNAL_ART.paperShadow) ~= false)
    shadow:SetAlpha(PAPER_SHADOW_ALPHA)

    function frame:FitPages(left, right)
        local pad = PAPER_SHADOW_PAD
        shadow:ClearAllPoints()
        shadow:SetPoint("TOPLEFT", self, "TOPLEFT", margin + left - pad, pad - top)
        shadow:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", pad - margin - right, margin - pad)
    end
    frame:FitPages(0, 0)
end

-- A loose page on its own, for the entry editor outside the journal: the
-- journal's paper, grain and edge shading on one sheet, two more sheets
-- askew underneath, and its shadow on the world.
local UNDER_SHEETS = { { -1.6, -6, -4, 0.90 }, { 1.1, 5, -6, 0.94 } }  -- degrees, dx, dy, shade

function Style.EntryPaper(frame)
    local P, INK = Style.PAPER, Style.INK

    DropShadow(frame, 12)

    for _, under in ipairs(UNDER_SHEETS) do
        local angle, dx, dy, shade = math.rad(under[1]), under[2], under[3], under[4]
        local edge = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
        edge:SetPoint("TOPLEFT", dx - 1, dy + 1)
        edge:SetPoint("BOTTOMRIGHT", dx + 1, dy - 1)
        edge:SetColorTexture(INK[1], INK[2], INK[3], 0.55)
        edge:SetRotation(angle)
        local sheet = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
        sheet:SetPoint("TOPLEFT", dx, dy)
        sheet:SetPoint("BOTTOMRIGHT", dx, dy)
        sheet:SetColorTexture(P[1] * shade, P[2] * shade, P[3] * shade, 1)
        sheet:SetRotation(angle)
    end

    local leaf = frame:CreateTexture(nil, "BACKGROUND", nil, -6)
    leaf:SetAllPoints()
    leaf:SetColorTexture(P[1], P[2], P[3], 1)

    local function Edge(a, b, size, orientation, from, to)
        local edge = frame:CreateTexture(nil, "BACKGROUND", nil, -5)
        edge:SetPoint(a)
        edge:SetPoint(b)
        if orientation == "HORIZONTAL" then edge:SetWidth(size) else edge:SetHeight(size) end
        Style.Shade(edge, orientation, INK[1], INK[2], INK[3], from, to)
    end
    Edge("TOPLEFT", "BOTTOMLEFT", 22, "HORIZONTAL", 0.24, 0)
    Edge("TOPRIGHT", "BOTTOMRIGHT", 22, "HORIZONTAL", 0, 0.24)
    Edge("TOPLEFT", "TOPRIGHT", 5, "VERTICAL", 0, 0.22)
    Edge("BOTTOMLEFT", "BOTTOMRIGHT", 5, "VERTICAL", 0.22, 0)

    Style.Hairline(frame, "BACKGROUND", -4, Style.HAIRLINE)

    -- The grain follows `/sd art grain` as the book's does: frame.grain in
    -- book.grain's shape, and ApplyGrain to call on SD_PAPER_CHANGED.
    frame.grain = {}
    local path = Style.Art("grain")
    if path then
        for _, layer in ipairs({ { { 0.10, 0.95, 0.02, 0.98 }, 0.18 }, { { 0.90, 0.20, 0.95, 0.15 }, 0.08 } }) do
            local grain = frame:CreateTexture(nil, "BORDER", nil, 0)
            grain:SetAllPoints()
            grain:SetTexture(path)
            grain:SetTexCoord(unpack(layer[1]))
            frame.grain[#frame.grain + 1] = { texture = grain, alpha = layer[2] }
        end
    end

    function frame:ApplyGrain()
        for _, layer in ipairs(self.grain) do layer.texture:SetAlpha(layer.alpha * Style.GrainStrength()) end
    end
    frame:ApplyGrain()
end

--------------------------------------------------------------------------
-- The book closed
--------------------------------------------------------------------------

-- The journal shut, seen from the front, for the parcel at login
-- (UI/Windows/Intro/Torn.lua). It is the open book's material (Style.Cover): the
-- same leather, mottled and grimed the same way, lit from the top left, its
-- edge raised; the hinge groove beside the spine on the left; a tooled gold
-- frame pressed in, its dark lip up and to the left, and a fainter one inside
-- it; the title in gold capitals with a rule and a lozenge under it; brass
-- guards on the two outer corners; the headband peeping out at the top of
-- the spine; and the pages' edges showing past the board at the fore edge
-- and the foot. In its own coordinates, x right and y down from the board's
-- top left:
--   block   the pages: in from the spine, and how far they show past the
--           fore edge and the foot
--   hinge   the groove's x, and its dark, light and dark widths
--   tool    the gold frame's insets (left, top, right, bottom), the inner
--           one's further inset, and their alphas
--   title   the title's top; the rule's gap under it, each half's length
--           and the lozenge's size
--   guard   the corner guards' arm, thickness and how far they stand out
--   head    the headband: x, y (above the board) and size
--   shadow  its shadow on what it lies on: down, right and dark
local CLOSED = {
    block = { left = 10, top = 5, fore = 3, foot = 4 },
    hinge = { x = 16, widths = { 2, 3, 1 } },
    tool = { left = 32, top = 12, right = 12, bottom = 12, inner = 6, alpha = 0.60, innerAlpha = 0.38 },
    title = { top = 92, gap = 14, half = 24, lozenge = 5 },
    guard = { arm = 26, thick = 8, out = 2 },
    head = { x = 3, y = -4, w = 12, h = 5 },
    shadow = { 3, 4, 0.30 },
}
local PAGE_EDGES = { { 0.91, 0.85, 0.69 }, { 0.80, 0.72, 0.54 } }
local TOOL_GOLD, TOOL_LIP = { 0.86, 0.68, 0.36 }, { 0, 0, 0, 0.55 }

-- Returns the frame, `w` by `h`, with `shadows` (for "Flat paper only" to
-- take away), `title` and `count` (how many textures it took).
function Style.ClosedBook(parent, w, h, title)
    local C = CLOSED
    local book = CreateFrame("Frame", nil, parent)
    book:SetSize(w, h)
    book.shadows, book.count = {}, 0

    local function Texture(layer, sublevel)
        book.count = book.count + 1
        return book:CreateTexture(nil, layer, nil, sublevel)
    end
    local function Rect(layer, sublevel, x, y, rw, rh, colour)
        local texture = Texture(layer, sublevel)
        texture:SetPoint("TOPLEFT", book, "TOPLEFT", x, -y)
        texture:SetSize(rw, rh)
        if colour then texture:SetColorTexture(colour[1], colour[2], colour[3], colour[4] or 1) end
        return texture
    end

    -- Its shadow, then the pages: a block of paper with a darker line
    -- between every other leaf where it shows.
    local B = C.block
    local bw, bh = w - B.left + B.fore, h - B.top + B.foot
    local S = C.shadow
    book.shadows[1] = Rect("BACKGROUND", -8, B.left + S[1], B.top + S[2], bw, bh, { 0, 0, 0, S[3] })
    Rect("BACKGROUND", -7, B.left, B.top, bw, bh, PAGE_EDGES[1])
    for x = w + 1, w + B.fore - 1, 2 do Rect("BACKGROUND", -6, x, B.top + 1, 1, bh - 1, PAGE_EDGES[2]) end
    for y = h + 1, h + B.foot - 1, 2 do Rect("BACKGROUND", -6, B.left + 1, y, bw - 1, 1, PAGE_EDGES[2]) end

    -- The board: leather, mottled and grimed as the open cover is.
    Rect("BACKGROUND", -5, 0, 0, w, h, LEATHER)
    local grain = Style.Art("grain")
    if grain then
        for _, layer in ipairs({
            { { 0.9, 0.05, 0.1, 0.95 }, { 0.35, 0.14, 0.06 }, 0.55 },  -- dark blotches
            { { 0.2, 0.75, 0.6, 0.05 }, { 1.00, 0.62, 0.40 }, 0.16 },  -- worn, lighter patches
        }) do
            local mottle = Rect("BACKGROUND", -4, 0, 0, w, h)
            mottle:SetTexture(grain)
            mottle:SetTexCoord(unpack(layer[1]))
            mottle:SetVertexColor(layer[2][1], layer[2][2], layer[2][3])
            mottle:SetAlpha(layer[3])
        end
    end
    local grime = Style.Art("grime")
    if grime then
        for _, layer in ipairs(LEATHER_GRIME) do
            local dirt = Rect("BACKGROUND", -4, 0, 0, w, h)
            dirt:SetTexture(grime)
            dirt:SetTexCoord(unpack(layer[1]))
            dirt:SetVertexColor(layer[2][1], layer[2][2], layer[2][3])
            dirt:SetAlpha(layer[3])
        end
    end

    -- Light across the face, brighter top left; darker toward the spine
    -- and the fore edge.
    Style.Gradient(Rect("BACKGROUND", -3, 0, 0, w, h), "HORIZONTAL", { 1, 0.85, 0.65, 0.08 }, { 0, 0, 0, 0.18 })
    Style.Gradient(Rect("BACKGROUND", -3, 0, 0, w, h), "VERTICAL", { 0, 0, 0, 0.25 }, { 1, 0.85, 0.65, 0.10 })
    Style.Shade(Rect("BACKGROUND", -2, 0, 0, 14, h), "HORIZONTAL", 0, 0, 0, 0.40, 0)
    Style.Shade(Rect("BACKGROUND", -2, w - 12, 0, 12, h), "HORIZONTAL", 0, 0, 0, 0, 0.45)

    -- A raised edge: a dark outline, light top and left, shadow bottom and
    -- right.
    local OUTLINE, LIGHT, SHADOW = { 0, 0, 0, 0.95 }, { 1, 0.80, 0.58, 0.30 }, { 0, 0, 0, 0.45 }
    Rect("BORDER", 0, 0, 0, w, 1, OUTLINE)
    Rect("BORDER", 0, 0, h - 1, w, 1, OUTLINE)
    Rect("BORDER", 0, 0, 0, 1, h, OUTLINE)
    Rect("BORDER", 0, w - 1, 0, 1, h, OUTLINE)
    Rect("BORDER", 1, 1, 1, w - 2, 2, LIGHT)
    Rect("BORDER", 1, 1, 1, 2, h - 2, LIGHT)
    Rect("BORDER", 1, 1, h - 3, w - 2, 2, SHADOW)
    Rect("BORDER", 1, w - 3, 1, 2, h - 2, SHADOW)

    -- The hinge: dark, light on its far lip, dark again.
    local x = C.hinge.x
    for i, colour in ipairs({ { 0, 0, 0, 0.45 }, { 1, 0.80, 0.58, 0.12 }, { 0, 0, 0, 0.20 } }) do
        local width = C.hinge.widths[i]
        Rect("BORDER", 2, x, 1, width, h - 2, colour)
        x = x + width
    end

    -- Tooled gold: a frame pressed in, its lip up and to the left, and a
    -- fainter one inside it.
    local T = C.tool
    local function Frame(x1, y1, x2, y2, colour, alpha)
        local c = { colour[1], colour[2], colour[3], alpha }
        Rect("BORDER", 3, x1, y1, x2 - x1 + 1, 1, c)
        Rect("BORDER", 3, x1, y2, x2 - x1 + 1, 1, c)
        Rect("BORDER", 3, x1, y1, 1, y2 - y1 + 1, c)
        Rect("BORDER", 3, x2, y1, 1, y2 - y1 + 1, c)
    end
    local x1, y1, x2, y2 = T.left, T.top, w - T.right, h - T.bottom
    Frame(x1 - 1, y1 - 1, x2 - 1, y2 - 1, TOOL_LIP, TOOL_LIP[4])
    Frame(x1, y1, x2, y2, TOOL_GOLD, T.alpha)
    Frame(x1 + T.inner, y1 + T.inner, x2 - T.inner, y2 - T.inner, TOOL_GOLD, T.innerAlpha)

    -- The title, centred in the frame, and a rule with a lozenge under it.
    local mid = (x1 + x2) / 2
    book.title = Style.Text(book, Style.FONT.cover)
    book.title:SetJustifyH("CENTER")
    book.title:SetSpacing(3)
    book.title:SetText(title)
    local innerWidth = x2 - x1 - 2 * T.inner
    local titleWidth = book.title:GetStringWidth()
    if titleWidth > innerWidth then
        local face, size, flags = Style.FONT.cover:GetFont()
        book.title:SetFont(face, math.floor(size * innerWidth / titleWidth), flags)
    end
    book.title:SetPoint("TOP", book, "TOPLEFT", mid, -C.title.top)
    local L = C.title
    for _, side in ipairs({ -1, 1 }) do
        local rule = Texture("ARTWORK", 0)
        rule:SetSize(L.half, 1)
        rule:SetPoint("CENTER", book.title, "BOTTOM", side * (L.lozenge + 4 + L.half / 2), -L.gap)
        rule:SetColorTexture(TOOL_GOLD[1], TOOL_GOLD[2], TOOL_GOLD[3], 0.7)
    end
    book.count = book.count + 1
    local lozenge = Style.Lozenge(book, "ARTWORK", L.lozenge, TOOL_GOLD, 1)
    lozenge:SetPoint("CENTER", book.title, "BOTTOM", 0, -L.gap)

    -- Brass guards on the outer corners: an L each, shaded metal casting a
    -- shadow on the leather, and a domed rivet.
    local G = C.guard
    for _, corner in ipairs({ { "TOPRIGHT", -1, -1 }, { "BOTTOMRIGHT", -1, 1 } }) do
        local point, sx, sy = corner[1], corner[2], corner[3]
        local ox, oy = G.out, sy < 0 and G.out or -G.out
        for _, horizontal in ipairs({ true, false }) do
            local aw, ah = horizontal and G.arm or G.thick, horizontal and G.thick or G.arm
            local function Arm(layer, sublevel, dx, dy, iw, ih)
                local texture = Texture(layer, sublevel)
                texture:SetSize(iw, ih)
                texture:SetPoint(point, book, point, ox + dx, oy + dy)
                return texture
            end
            local cast = Arm("ARTWORK", 1, 2, -2, aw, ah)
            cast:SetColorTexture(0, 0, 0, 0.45)
            book.shadows[#book.shadows + 1] = cast
            Arm("ARTWORK", 2, 0, 0, aw, ah):SetColorTexture(BRASS_DARK[1], BRASS_DARK[2], BRASS_DARK[3], 1)
            local metal = Arm("ARTWORK", 3, sx, sy, aw - 2, ah - 2)
            local light = { BRASS_LIGHT[1], BRASS_LIGHT[2], BRASS_LIGHT[3], 1 }
            local dark = { BRASS_MID[1] * 0.75, BRASS_MID[2] * 0.75, BRASS_MID[3] * 0.75, 1 }
            if horizontal then
                Style.Gradient(metal, "VERTICAL", dark, light)
            else
                Style.Gradient(metal, "HORIZONTAL", light, dark)
            end
            local shine = Texture("ARTWORK", 4)
            shine:SetColorTexture(1, 0.95, 0.75, 0.7)
            shine:SetPoint("TOPLEFT", metal, "TOPLEFT")
            if horizontal then
                shine:SetPoint("TOPRIGHT", metal, "TOPRIGHT")
                shine:SetHeight(1)
            else
                shine:SetPoint("BOTTOMLEFT", metal, "BOTTOMLEFT")
                shine:SetWidth(1)
            end
        end
        for i, part in ipairs({ { 5, BRASS_DARK, 0, 0 }, { 3, BRASS_MID, 0, 0 }, { 1.5, BRASS_LIGHT, -0.5, 0.5 } }) do
            local dot = Texture("ARTWORK", 4 + i)
            dot:SetSize(part[1], part[1])
            dot:SetPoint("CENTER", book, point, ox + sx * 4 + part[3], oy + sy * 4 + part[4])
            Style.Disc(dot, part[2][1], part[2][2], part[2][3], 1)
        end
    end

    -- The headband over the top of the spine: red and gold thread in a
    -- dark binding.
    local H = C.head
    Rect("BACKGROUND", -7, H.x, H.y, H.w, H.h, { 0.12, 0.05, 0.02, 1 })
    for i = 1, 3 do
        local red = i % 2 == 1
        Rect("BACKGROUND", -6, H.x + 1 + (i - 1) * 3.4, H.y + 1, 3.4, H.h - 2,
            red and { 0.58, 0.10, 0.07 } or { 0.86, 0.66, 0.30 })
    end

    return book
end
