-- Atlas maps use a continuous tiled edge around their outline. A custom
-- silhouette supplies clockwise points (0..1, y down) and a matching
-- alpha mask. The dated prints add a cream edge and a slight contact shadow.
local _, ns = ...
local Style = ns.Style
local Atlas = {}
Style.Atlas = Atlas

local RECTANGLE = { { 0, 0 }, { 1, 0 }, { 1, 1 }, { 0, 1 } }
local EDGE = { outside = 4, inside = 3, repeatWidth = 64 }
Atlas.photoEdge = { outside = 4.4, inside = 1, foot = 1.2, repeatWidth = 64 }

-- Expand the print's rail a fraction at a time to soften the contact
-- shadow, just under the stock. Offset toward the bottom-right page edge.
local SHADOW = { x = 0.9, y = 1.15, bands = { { 0, -1.5, 0.23 }, { 0.45, 0, 0.095 } } }

Atlas.clipped = {
    mask = Style.JOURNAL_ART.mapClipped,
    points = { { .10, 0 }, { .90, 0 }, { 1, .13 }, { 1, .87 },
        { .90, 1 }, { .10, 1 }, { 0, .87 }, { 0, .13 } },
}
Atlas.worn = {
    mask = Style.JOURNAL_ART.mapWorn,
    points = { { .035, 0 }, { .95, 0 }, { 1, .071 }, { 1, .95 },
        { .97, 1 }, { .025, 1 }, { 0, .949 }, { 0, .058 } },
}

-- A broad deckled print and a narrow one cut down from a taller sheet.
-- The packaged masks trace these same points, including the shallow tears.
Atlas.deckled = {
    mask = Style.JOURNAL_ART.mapDeckled,
    points = { { .045, .012 }, { .34, 0 }, { .43, .018 }, { .52, .002 }, { .955, .018 },
        { 1, .116 }, { .987, .53 }, { 1, .89 }, { .93, 1 }, { .035, .982 }, { 0, .895 },
        { .01, .265 }, { 0, .111 } },
}
Atlas.tapered = {
    mask = Style.JOURNAL_ART.mapTapered,
    points = { { .119, 0 }, { .935, .022 }, { 1, .103 }, { .97, .68 }, { .95, .91 },
        { .84, 1 }, { .12, .98 }, { .015, .902 }, { 0, .075 } },
}

-- Try a less cut sheet before giving up the shape to keep a mark visible.
function Atlas.Shapes(w, h, light)
    if light then return { Atlas.clipped, Atlas.worn } end
    if h > w * 1.12 then return { Atlas.tapered, Atlas.worn } end
    if w > h * 1.35 then return { Atlas.deckled, Atlas.worn } end
    return { Atlas.worn }
end

function Atlas.Outline(shape, x, y, w, h)
    local outline = {}
    for i, point in ipairs(shape and shape.points or RECTANGLE) do
        outline[i] = { x + w * point[1], y + h * point[2] }
    end
    return outline
end

function Atlas.Contains(outline, x, y)
    local inside = false
    for i, a in ipairs(outline) do
        local b = outline[i % #outline + 1]
        local dx, dy = b[1] - a[1], b[2] - a[2]
        local px, py = x - a[1], y - a[2]
        local along = px * dx + py * dy
        local lengthSquared = dx * dx + dy * dy
        if lengthSquared > 0 and math.abs(px * dy - py * dx) < 0.00001 and along >= 0 and along <= lengthSquared then
            return true
        end
        if (a[2] > y) ~= (b[2] > y) and x < a[1] + dx * py / dy then inside = not inside end
    end
    return inside
end

local function Rails(outline, profile)
    if not outline or #outline < 3 then return end
    local normals, lengths, total = {}, {}, 0
    for i, a in ipairs(outline) do
        local b = outline[i % #outline + 1]
        local dx, dy = b[1] - a[1], b[2] - a[2]
        local length = math.sqrt(dx * dx + dy * dy)
        if length < 0.001 then return end
        normals[i], lengths[i] = { dy / length, -dx / length }, length
        total = total + length
    end

    local rails = {}
    for i, point in ipairs(outline) do
        local a, b = normals[(i - 2) % #outline + 1], normals[i]
        -- Limit the spike at a very sharp point without opening the join.
        local divisor = math.max(0.5, 1 + a[1] * b[1] + a[2] * b[2])
        local x, y = (a[1] + b[1]) / divisor, (a[2] + b[2]) / divisor
        local foot = math.max(0, y) * (profile.foot or 0)
        rails[i] = { point[1] + x * profile.outside, point[2] + y * profile.outside + foot,
            point[1] - x * profile.inside, point[2] - y * profile.inside, x, y }
    end
    return rails, lengths, total
end

function Atlas.PaperOutline(outline)
    local rails = Rails(outline, Atlas.photoEdge)
    if not rails then return end
    local paper = {}
    for i, rail in ipairs(rails) do paper[i] = { rail[1], rail[2] } end
    return paper
end

local function Side(a, b, p)
    return (b[1] - a[1]) * (p[2] - a[2]) - (b[2] - a[2]) * (p[1] - a[1])
end

-- The deckle can be concave. Test both edge crossings and containment
-- instead of assuming the prints' corner cuts form convex polygons.
function Atlas.Intersects(a, b)
    for i, p in ipairs(a) do
        local q = a[i % #a + 1]
        if Atlas.Contains(b, p[1], p[2]) then return true end
        for j, r in ipairs(b) do
            local s = b[j % #b + 1]
            if Side(p, q, r) * Side(p, q, s) < 0 and Side(r, s, p) * Side(r, s, q) < 0 then return true end
        end
    end
    for _, p in ipairs(b) do
        if Atlas.Contains(a, p[1], p[2]) then return true end
    end
    return false
end

-- The outer/inner rails meet at every vertex. The repeat phase remains
-- continuous around the shape, including across the closing join.
function Atlas.Draw(pool, quad, outline, profile)
    profile = profile or EDGE
    local rails, lengths, total = Rails(outline, profile)
    if not rails then return end
    local repeats = math.max(1, math.floor(total / profile.repeatWidth + 0.5))
    local at = 0
    for i, a in ipairs(rails) do
        local b = rails[i % #rails + 1]
        local nextAt = i == #rails and repeats or at + lengths[i] * repeats / total
        local function Rail(k, t) return a[k] + (b[k] - a[k]) * t end
        local pos = at
        while pos < nextAt do
            local tile = math.floor(pos)
            local finish = math.min(nextAt, tile + 1)
            local u, v = (pos - at) / (nextAt - at), (finish - at) / (nextAt - at)
            local texture = pool:Next()
            quad(texture, Rail(1, u), Rail(2, u), Rail(1, v), Rail(2, v),
                Rail(3, v), Rail(4, v), Rail(3, u), Rail(4, u))
            texture:SetTexCoord(pos - tile, finish - tile, 0, 1)
            pos = finish
        end
        at = nextAt
    end
end

-- Keep both bands on the same transformed plane as the print, so even a
-- clipped corner casts the shadow of its cut rather than of its art box.
function Atlas.DrawShadow(pool, quad, outline)
    local rails = Rails(outline, Atlas.photoEdge)
    if not rails then return end
    local ink = Style.INK_STRONG
    local function At(rail, radius)
        return rail[1] + rail[5] * radius + SHADOW.x, rail[2] + rail[6] * radius + SHADOW.y
    end
    for _, band in ipairs(SHADOW.bands) do
        local outer, inner, alpha = unpack(band)
        for i, a in ipairs(rails) do
            local b = rails[i % #rails + 1]
            local ax, ay = At(a, outer)
            local bx, by = At(b, outer)
            local cx, cy = At(b, inner)
            local dx, dy = At(a, inner)
            local texture = pool:Next()
            texture:SetColorTexture(ink[1], ink[2], ink[3], alpha)
            quad(texture, ax, ay, bx, by, cx, cy, dx, dy)
        end
    end
end
