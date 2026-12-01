-- SPDX-License-Identifier: GPL-3.0-or-later
-- Pure data boundary. Nothing here writes the diary's recorded history.
local _, ns = ...
local C = { VERSION = "1.0.0-rc1", SCHEMA = 1, MAX_POINTS = 2500,
    MAX_REGIONS = 1600, MAX_COMMANDS = 950, FIELD_THRESHOLDS = {0.7, 4, 16},
    PRECINCT_THRESHOLDS = {1, 8, 32}, STYLES = {"ivory", "blocks", "finish"} }
ns.Cartography = C

function C.Finite(v)
    return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end
function C.Style(id)
    return id == "ivory" or id == "blocks" or id == "finish"
end
function C.Band(value, thresholds)
    if value >= thresholds[3] then return 3 end
    if value >= thresholds[2] then return 2 end
    if value >= thresholds[1] then return 1 end
    return 0
end
-- Cell footprints are retained. Their centres are approximations, not new precision.
function C.FromCells(cells, grid, width, height)
    assert(C.Finite(grid) and grid >= 1 and grid <= 128 and grid % 1 == 0, "invalid grid")
    assert(C.Finite(width) and width > 0 and C.Finite(height) and height > 0, "invalid size")
    local out = {points = {}, total = 0, ignored = 0, coarse = true, grid = grid}
    local keys = {}
    for cell, weight in pairs(type(cells) == "table" and cells or {}) do
        if C.Finite(cell) and cell % 1 == 0 and cell >= 0 and cell < grid * grid
            and C.Finite(weight) and weight > 0 then
            keys[#keys + 1] = cell
        else out.ignored = out.ignored + 1 end
    end
    table.sort(keys)
    -- No strongest-N truncation. This bridge currently accepts the host's 50x50 store.
    if #keys > C.MAX_POINTS then return nil, "too-many-cells" end
    local signature = {"cells", tostring(grid), tostring(width), tostring(height)}
    for _, cell in ipairs(keys) do
        local weight = cells[cell]
        if not C.Finite(out.total + weight) then return nil, "weight-overflow" end
        local row, col = math.floor(cell / grid), cell % grid
        local p = {x = (col + .5) * width / grid, y = (row + .5) * height / grid,
            x0 = col * width / grid, y0 = row * height / grid,
            x1 = (col + 1) * width / grid, y1 = (row + 1) * height / grid,
            w = weight, cell = cell}
        out.points[#out.points + 1] = p
        out.total = out.total + weight
        signature[#signature + 1] = cell .. ":" .. string.format("%.17g", weight)
    end
    out.key = table.concat(signature, "|")
    return out
end

-- Deterministic reference fixture / future precise-point input. Duplicates combine.
function C.FromPoints(points, width, height)
    local bins, keys = {}, {}
    local out = {points = {}, total = 0, ignored = 0, coarse = false}
    for _, p in ipairs(points or {}) do
        if type(p) == "table" and C.Finite(p.x) and C.Finite(p.y) and C.Finite(p.w) and p.w > 0
            and p.x >= 0 and p.x <= width and p.y >= 0 and p.y <= height then
            local key = string.format("%.17g:%.17g", p.x, p.y)
            if not bins[key] then bins[key] = {x = p.x, y = p.y, w = 0}; keys[#keys + 1] = key end
            local v = bins[key]
            if not C.Finite(v.w + p.w) or not C.Finite(out.total + p.w) then return nil, "weight-overflow" end
            v.w = v.w + p.w; out.total = out.total + p.w
        else out.ignored = out.ignored + 1 end
    end
    if #keys > C.MAX_POINTS then return nil, "too-many-points" end
    table.sort(keys)
    local signature = {"points", tostring(width), tostring(height)}
    for _, key in ipairs(keys) do
        local p = bins[key]; out.points[#out.points + 1] = p
        signature[#signature + 1] = key .. ":" .. string.format("%.17g", p.w)
    end
    out.key = table.concat(signature, "|")
    return out
end

local EPS = 1e-7
local function OnSegment(ax, ay, bx, by, x, y)
    local cross = (bx-ax)*(y-ay)-(by-ay)*(x-ax)
    return math.abs(cross) <= EPS and x >= math.min(ax,bx)-EPS and x <= math.max(ax,bx)+EPS
        and y >= math.min(ay,by)-EPS and y <= math.max(ay,by)+EPS
end
function C.InPolygon(poly, x, y)
    local inside, j = false, #poly
    for i = 1, #poly do
        local a, b = poly[i], poly[j]
        if OnSegment(a[1],a[2],b[1],b[2],x,y) then return true end
        if (a[2] > y) ~= (b[2] > y) and x < (b[1]-a[1])*(y-a[2])/(b[2]-a[2])+a[1] then
            inside = not inside
        end
        j = i
    end
    return inside
end

-- Reject uncertain cells that contain any polygon boundary in their interior.
-- Liang-Barsky segment clipping against an epsilon-inset open cell rectangle.
local function BoundaryInCell(a, b, p)
    local lo, hi, dx, dy = 0, 1, b[1]-a[1], b[2]-a[2]
    local xmin,xmax,ymin,ymax = p.x0+EPS,p.x1-EPS,p.y0+EPS,p.y1-EPS
    local function cut(q, r)
        if math.abs(q) < EPS then return r >= 0 end
        local t = r/q
        if q < 0 then if t > hi then return false end; if t > lo then lo=t end
        else if t < lo then return false end; if t < hi then hi=t end end
        return true
    end
    return cut(-dx,a[1]-xmin) and cut(dx,xmax-a[1]) and cut(-dy,a[2]-ymin) and cut(dy,ymax-a[2]) and lo <= hi
end
-- A cell wholly within one precinct can still cross another's boundary.
local function PrecinctCoverage(precinct, p)
    local poly = precinct.poly
    if not p.x0 then return C.InPolygon(poly, p.x, p.y) end
    if p.x1 <= precinct.x or p.x0 >= precinct.x + precinct.w
        or p.y1 <= precinct.y or p.y0 >= precinct.y + precinct.h then return false end
    for i = 1, #poly do
        if BoundaryInCell(poly[i], poly[i % #poly + 1], p) then return false, true end
    end
    return C.InPolygon(poly, p.x, p.y)
end
function C.SummarizePrecincts(snapshot, precincts)
    local result = {counts = {}, assigned = 0, unassigned = 0, total = snapshot.total}
    for i=1,#precincts do result.counts[i]=0 end
    for _, p in ipairs(snapshot.points) do
        local match, ambiguous
        for i, b in ipairs(precincts) do
            local within, crosses = PrecinctCoverage(b, p)
            if crosses then ambiguous = true; break end
            if within then
                if match then ambiguous=true; break end
                match=i
            end
        end
        if match and not ambiguous then
            result.counts[match]=result.counts[match]+p.w; result.assigned=result.assigned+p.w
        else result.unassigned=result.unassigned+p.w end
    end
    return result
end
