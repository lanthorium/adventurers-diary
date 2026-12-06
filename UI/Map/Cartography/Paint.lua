-- SPDX-License-Identifier: GPL-3.0-or-later
-- Only this adapter creates texture regions. Compile counts final fold-split pieces
-- before touching the visible pool, so budget failure cannot leave a half-new map.
local addonName, ns = ...
local C = ns.Cartography
ns.UI.Cartography = ns.UI.Cartography or {}
local U = ns.UI.Cartography
local Paint={}; U.Paint=Paint
local Blot, Style = ns.UI.InkBlot, ns.Style

-- The client map supplies the illustration. These washes preserve its roads,
-- labels and exploration state. Band three of Finished Map is left in colour.
-- The 6 Dec diary plates showed how a heavy wash could obscure terrain even
-- at a sparse stop. Keep the undertone visible and deepen Ivory with warmer
-- ink toward the recorded activity.
local NATIVE_INK = {
    ivory = { { .99, .94, .80, .16 }, { .99, .89, .64, .27 }, { .98, .81, .48, .40 } },
    blocks = { { .65, .16, .18, .40 }, { .60, .11, .14, .57 }, { .53, .07, .11, .72 } },
    finish = { [0] = { .83, .78, .67, .39 }, { .83, .78, .67, .26 }, { .83, .78, .67, .12 } },
}

function Paint.NativeInk(style, level)
    local ink = NATIVE_INK[style][level]
    if ink then return unpack(ink) end
end

-- The 50 × 50 grid can have 2,500 differently painted cells. The current
-- paper adds at most five vertical and three horizontal cuts (2,915 pieces).
-- Solid-colour blocks can use this ceiling without loading additional art.
local MAX_GRID_REGIONS = 3200

function Paint.Compile(pack,plan,K,box,budget)
    budget = budget or (plan.native and plan.style == "blocks" and MAX_GRID_REGIONS or C.MAX_REGIONS)
    local out, regions = {}, 0
    local window = box.window
    if not window then
        local crop = box.crop or 0
        assert(C.Finite(crop) and crop >= 0 and crop < .5, "invalid crop")
        window = { crop, crop, 1 - crop, 1 - crop }
    end
    local rx0, ry0 = window[1] * pack.width, window[2] * pack.height
    local rw, rh = (window[3] - window[1]) * pack.width, (window[4] - window[2]) * pack.height
    local function piece(command,base)
        local asset = not plan.native and assert(pack.assets[command.id], "unknown asset")
        if plan.bandsOnly and command.level == 0 then return end
        local ink = plan.native and NATIVE_INK[plan.style][command.level]
        local x0=math.max(command.x,rx0);local y0=math.max(command.y,ry0)
        local x1=math.min(command.x+command.w,rx0+rw);local y1=math.min(command.y+command.h,ry0+rh)
        if x1<=x0 or y1<=y0 then return end
        local sx0=box.x+(x0-rx0)/rw*box.w;local sy0=box.y+(y0-ry0)/rh*box.h
        local sx1=box.x+(x1-rx0)/rw*box.w;local sy1=box.y+(y1-ry0)/rh*box.h
        K.Split(sx0,sy0,sx1,sy1,function(a,b,c,d,light)
            if regions > budget then return end
            regions = regions + 1
            if plan.native then
                -- Include invisible bands in the budget so both field styles
                -- keep precisely the same sampling even on dense maps.
                if plan.bandsOnly then
                    out[#out + 1] = { level = command.level, x0 = a, y0 = b, x1 = c, y1 = d }
                elseif ink then
                    out[#out + 1] = { ink = ink, x0 = a, y0 = b, x1 = c, y1 = d, light = light or 1,
                        masks = box.masks }
                end
                return
            end
            local lx0=rx0+(a-box.x)/box.w*rw; local ly0=ry0+(b-box.y)/box.h*rh
            local lx1=rx0+(c-box.x)/box.w*rw; local ly1=ry0+(d-box.y)/box.h*rh
            local u0=(asset.x+command.sx+(lx0-command.x)/command.w*command.sw)/asset.pw
            local u1=(asset.x+command.sx+(lx1-command.x)/command.w*command.sw)/asset.pw
            local v0=(asset.y+command.sy+(ly0-command.y)/command.h*command.sh)/asset.ph
            local v1=(asset.y+command.sy+(ly1-command.y)/command.h*command.sh)/asset.ph
            out[#out+1]={path=asset.path,x0=a,y0=b,x1=c,y1=d,u0=u0,u1=u1,v0=v0,v1=v1,
                alpha=command.alpha or 1,light=light or 1,base=base,id=command.id}
        end)
    end
    if not plan.native then
        piece({id=plan.base,x=0,y=0,w=pack.width,h=pack.height,sx=0,sy=0,sw=pack.width,sh=pack.height,alpha=1},true)
    end
    for _,command in ipairs(plan.commands) do
        if regions > budget then break end
        piece(command,false)
    end
    if regions > budget then return nil,"geometry-budget" end
    return out
end
function Paint.Prepare(engine,pack,snapshot,style,K,box)
    local step,ceiling=3,math.max(pack.width,pack.height)
    local baseOnly={base=style=="finish" and "draft" or "original",commands={}}
    if not Paint.Compile(pack,baseOnly,K,box,C.MAX_REGIONS) then return nil,nil,"geometry-budget" end
    while step<=ceiling do
        local plan=engine:Build(pack,snapshot,style,{step=step})
        local compiled
        if #plan.commands<=C.MAX_COMMANDS then compiled=Paint.Compile(pack,plan,K,box,C.MAX_REGIONS) end
        if compiled then plan.finalRegions=#compiled; return plan,compiled end
        if style=="blocks" then return nil,nil,"geometry-budget" end
        if step==ceiling then break end
        -- Match the approved run-resolution ladder before applying fold-budget LOD.
        step=math.min(ceiling,#plan.commands>C.MAX_COMMANDS and (step+1) or math.max(step+1,math.ceil(step*1.35)))
    end
    return nil,nil,"geometry-budget"
end

function Paint.NativeSource(cells, style, width, height, grid)
    local map = { id = "client", revision = "1", width = grid, height = grid }
    if style ~= "blocks" then
        local scale = 701 / math.max(width, height)
        map.width = math.max(1, math.floor(width * scale + .5))
        map.height = math.max(1, math.floor(height * scale + .5))
        map.radius = map.width * (42 / 701)
    end
    local snapshot, problem = C.FromCells(cells, grid, map.width, map.height)
    return map, snapshot, problem
end

function Paint.PrepareNative(engine, cells, style, K, box, grid)
    local map, snapshot, problem = Paint.NativeSource(cells, style, box.w, box.h, grid)
    if not snapshot then return nil, nil, problem end
    if style == "blocks" then
        local plan = engine:BuildNative(map, snapshot, style, 1)
        local regions, reason = Paint.Compile(map, plan, K, box)
        if not regions then return nil, nil, reason end
        return plan, regions
    end

    local ceiling = math.max(map.width, map.height)
    local step = math.min(3, ceiling)
    while true do
        local plan = engine:BuildNative(map, snapshot, style, step)
        if #plan.commands <= C.MAX_COMMANDS then
            local regions = Paint.Compile(map, plan, K, box)
            if regions then return plan, regions end
        end
        if step == ceiling then return nil, nil, "geometry-budget" end
        step = math.min(ceiling, math.ceil(step * 1.35))
    end
end

local ART_ROOT = "Interface\\AddOns\\" .. addonName .. "\\Art\\Cartography\\Outing\\"
local material = U.OutingMaterials

function Paint.HasOutingArt()
    local version, build = GetBuildInfo()
    local locale = GetLocale()
    local metadata = C_AddOns and C_AddOns.GetAddOnMetadata
    return version and build and (locale == "enUS" or locale == "enGB") and version .. "." .. build == material.client
        and metadata and metadata(addonName, "X-Outing-Art-Revision") == material.revision
end

-- Prepared material is identified by the exact client texture it was made
-- from. The paint pass has no synthetic substitute for an unregistered tile.
function Paint.OutingFile(file, variant)
    if material.files[file] then
        return ART_ROOT .. file .. "_" .. variant .. ".tga"
    end
end

function Paint.OutingRegions(map, commands, style, box, art)
    local l, t, r, b = unpack(box.window)
    local sx, sy = box.w / ((r - l) * map.width), box.h / ((b - t) * map.height)
    local x, y = box.x - l * map.width * sx, box.y - t * map.height * sy
    local right, bottom = x + map.width * sx, y + map.height * sy
    local visible = {}
    for _, mark in ipairs(commands) do
        local a, b = x + mark.x * sx, y + mark.y * sy
        local c, d = a + mark.w * sx, b + mark.h * sy
        if a < box.x + box.w and b < box.y + box.h and c > box.x and d > box.y then
            visible[#visible + 1] = { a, b, c, d, mark.level }
        end
    end

    local out = {}
    -- Split each original tile in place. In particular, the base tile stays
    -- below the explored illustration, whose alpha is composed just once.
    for _, tile in ipairs(art) do
        local du, dv = (tile.u1 - tile.u0) / (tile.x1 - tile.x0), (tile.v1 - tile.v0) / (tile.y1 - tile.y0)
        local function Stamp(a, b, c, d, path)
            a, b = math.max(a, tile.x0), math.max(b, tile.y0)
            c, d = math.min(c, tile.x1), math.min(d, tile.y1)
            if c <= a or d <= b then return end
            out[#out + 1] = { path = path, x0 = a, y0 = b, x1 = c, y1 = d,
                u0 = tile.u0 + (a - tile.x0) * du, u1 = tile.u0 + (c - tile.x0) * du,
                v0 = tile.v0 + (b - tile.y0) * dv, v1 = tile.v0 + (d - tile.y0) * dv,
                alpha = 1, light = tile.light or 1, tint = tile.tint, base = not tile.explored,
                masks = tile.masks, seal = false }
        end
        local stock = style == "finish" and Paint.OutingFile(tile.file, "draft") or tile.file
        local split
        if material.files[tile.file] then
            for _, mark in ipairs(visible) do
                if mark[5] > 0 and mark[1] < tile.x1 and mark[2] < tile.y1
                    and mark[3] > tile.x0 and mark[4] > tile.y0 then
                    split = true
                    break
                end
            end
        end
        if split then
            local paths = { [0] = stock, Paint.OutingFile(tile.file, style .. "1"),
                Paint.OutingFile(tile.file, style .. "2"), Paint.OutingFile(tile.file, style .. "3") }
            Stamp(tile.x0, tile.y0, tile.x1, y, stock)
            Stamp(tile.x0, bottom, tile.x1, tile.y1, stock)
            Stamp(tile.x0, y, x, bottom, stock)
            Stamp(right, y, tile.x1, bottom, stock)
            for _, mark in ipairs(visible) do
                Stamp(mark[1], mark[2], mark[3], mark[4], paths[mark[5]])
                if #out > C.MAX_REGIONS then return nil, "geometry-budget" end
            end
        else
            Stamp(tile.x0, tile.y0, tile.x1, tile.y1, stock)
        end
        if #out > C.MAX_REGIONS then return nil, "geometry-budget" end
    end
    return out
end

-- Registered zone charts can overlap. On each row, use the strongest
-- observed band once. Band zero supplies the surrounding Finished Map wash.
function Paint.CompositeNativeBands(bands, window, style)
    local l, t, r, b = unpack(window)
    local budget = style == "blocks" and MAX_GRID_REGIONS or C.MAX_REGIONS
    local out, rows, edits, active = {}, { t, b }, { [t] = {}, [b] = {} }, {}
    local function Edge(y, band, show)
        if not edits[y] then edits[y] = {}; rows[#rows + 1] = y end
        edits[y][#edits[y] + 1] = { band, show }
    end
    for _, band in ipairs(bands) do
        Edge(band.y0, band, true)
        Edge(band.y1, band, false)
    end
    table.sort(rows)
    local previous = {}
    for i = 1, #rows - 1 do
        local top, bottom = rows[i], rows[i + 1]
        for _, edit in ipairs(edits[top]) do active[edit[1]] = edit[2] or nil end
        local columns, changes = {}, {}
        local function Change(x, level, delta)
            local counts = changes[x]
            if not counts then counts = { 0, 0, 0 }; changes[x] = counts; columns[#columns + 1] = x end
            counts[level] = counts[level] + delta
        end
        for band in pairs(active) do
            Change(band.x0, band.level, 1)
            Change(band.x1, band.level, -1)
        end
        table.sort(columns)
        local row, left, level = {}, l, 0
        local function Span(right)
            local ink = NATIVE_INK[style][level]
            if not ink or right <= left then return end
            local run = previous[left]
            if run and run.x1 == right and run.ink == ink then
                run.y1 = bottom
            else
                run = { ink = ink, light = 1, x0 = left, y0 = top, x1 = right, y1 = bottom }
                out[#out + 1] = run
            end
            row[left] = run
        end
        local low, middle, high = 0, 0, 0
        for _, x in ipairs(columns) do
            local delta = changes[x]
            low, middle, high = low + delta[1], middle + delta[2], high + delta[3]
            local nextLevel = high > 0 and 3 or middle > 0 and 2 or low > 0 and 1 or 0
            if nextLevel ~= level then
                Span(x)
                left, level = x, nextLevel
            end
        end
        Span(r)
        if #out > budget then return end
        previous = row
    end
    return out
end

local DENSITY_CUTOFF = .035

local function DensityGrid(fields, bounds, cutsX, cutsY, step)
    local xs = Blot.Axis(bounds[1], bounds[3], 0, step, cutsX)
    local ys = Blot.Axis(bounds[2], bounds[4], 0, step, cutsY)
    local cells = {}
    local function Slice(axis, lo, hi)
        local slice, offset = {}
        for i, value in ipairs(axis) do
            if value >= lo - 1e-6 and value <= hi + 1e-6 then
                offset = offset or i - 1
                slice[#slice + 1] = value
            end
        end
        return slice, offset
    end
    for _, field in ipairs(fields) do
        local l, t, r, b = unpack(field.box)
        local fx, ox = Slice(xs, l, r)
        local fy, oy = Slice(ys, t, b)
        local values = Blot.Field(field.points, field.sigma, fx, fy)
        for j = 1, #fy - 1 do
            local row = cells[j + oy] or {}
            cells[j + oy] = row
            local top, bottom = values[j], values[j + 1]
            for i = 1, #fx - 1 do
                local a, b, c, d = top[i], top[i + 1], bottom[i + 1], bottom[i]
                if math.max(a, b, c, d) > DENSITY_CUTOFF then
                    local k = i + ox
                    local cell = row[k]
                    -- Sample the strongest field once wherever chart bounds overlap.
                    if cell then
                        cell[1], cell[2] = math.max(cell[1], a), math.max(cell[2], b)
                        cell[3], cell[4] = math.max(cell[3], c), math.max(cell[4], d)
                    else
                        row[k] = { a, b, c, d }
                    end
                end
            end
        end
    end
    return xs, ys, cells
end

local function Intensity(density)
    return math.max(0, density - DENSITY_CUTOFF) / (density + 1.2)
end

-- A triangle split at its middle intensity makes two leaves a texture can
-- shade between equal-colour edges. Adjacent triangles share the same ramp.
local function DensityMesh(fields, bounds, cutsX, cutsY, step)
    local xs, ys, cells = DensityGrid(fields, bounds, cutsX, cutsY, step)
    local patches = {}
    local function Quad(a, b, c, d)
        local area = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
            + (c.x - a.x) * (d.y - a.y) - (c.y - a.y) * (d.x - a.x)
        if area < 0 then a, b, c, d = b, a, d, c end
        patches[#patches + 1] = { a.x, a.y, b.x, b.y, c.x, c.y, d.x, d.y, low = c.v, high = a.v }
    end
    local function Triangle(a, b, c)
        if a.v > b.v then a, b = b, a end
        if b.v > c.v then b, c = c, b end
        if a.v > b.v then a, b = b, a end
        if c.v == 0 then return end
        if a.v == c.v then Quad(a, b, c, c); return end
        local f = (b.v - a.v) / (c.v - a.v)
        local mid = { x = a.x + f * (c.x - a.x), y = a.y + f * (c.y - a.y), v = b.v }
        if f > 0 then Quad(b, mid, a, a) end
        if f < 1 then Quad(c, c, mid, b) end
    end
    for j = 1, #ys - 1 do
        for i, cell in pairs(cells[j] or {}) do
            local l, t, r, b = xs[i], ys[j], xs[i + 1], ys[j + 1]
            local a1, a2 = { x = l, y = t, v = Intensity(cell[1]) }, { x = r, y = t, v = Intensity(cell[2]) }
            local a3, a4 = { x = r, y = b, v = Intensity(cell[3]) }, { x = l, y = b, v = Intensity(cell[4]) }
            Triangle(a1, a2, a3)
            Triangle(a1, a3, a4)
            if #patches > C.MAX_REGIONS then return end
        end
    end
    return patches
end

function Paint.DensityPatches(fields, pixels)
    if #fields == 0 then return {} end
    local l, t, r, b = math.huge, math.huge, -math.huge, -math.huge
    local cutsX, cutsY = {}, {}
    for _, field in ipairs(fields) do
        local x0, y0, x1, y1 = unpack(field.box)
        l, t, r, b = math.min(l, x0), math.min(t, y0), math.max(r, x1), math.max(b, y1)
        cutsX[#cutsX + 1], cutsX[#cutsX + 2] = x0, x1
        cutsY[#cutsY + 1], cutsY[#cutsY + 2] = y0, y1
        if #field.points <= 4 then
            -- A sparse observation is a peak even on a world-scale chart.
            -- Give it a sample at its exact position when the mesh coarsens.
            for _, point in ipairs(field.points) do
                cutsX[#cutsX + 1], cutsY[#cutsY + 1] = point.x, point.y
            end
        end
    end
    local bounds = { l, t, r, b }
    local w, h = r - l, b - t
    local step = math.max(3 / pixels, math.sqrt(w * h / 30000), math.max(w, h) / 600)
    for _ = 1, 7 do
        local patches = DensityMesh(fields, bounds, cutsX, cutsY, step)
        if patches then return patches end
        step = step * 1.5
    end
end

local DENSITY_INK = {
    ivory = { { 1, .88, .49 }, { .81, .12, .035 } },
    finish = { { 1, .72, .24 }, { .76, .035, .025 } },
}

function Paint.DrawDensity(patches, style, pool, frame)
    local light, hot = unpack(DENSITY_INK[style])
    local function Colour(value)
        return { light[1] + (hot[1] - light[1]) * value, light[2] + (hot[2] - light[2]) * value,
            light[3] + (hot[3] - light[3]) * value, .85 * value }
    end
    pool:Begin()
    for _, patch in ipairs(patches) do
        local texture = pool:Next()
        Style.Gradient(texture, "VERTICAL", Colour(patch.low), Colour(patch.high))
        texture:SetShown(Style.Quad(texture, frame, unpack(patch)))
    end
    pool:Finish()
end

function Paint.New(K)
    local self={base=K.Pool("ARTWORK",-2),over=K.Pool("ARTWORK",-1),active=0,highWater=0}
    function self:Clear()
        self.base:Begin();self.base:Finish();self.over:Begin();self.over:Finish();self.active=0
    end
    function self:Draw(compiled)
        assert(#compiled<=MAX_GRID_REGIONS,"final texture budget exceeded")
        self.base:Begin();self.over:Begin()
        for _,p in ipairs(compiled) do
            local pool=p.base and self.base or self.over
            local t=pool:Next()
            if t.cartographyMasks ~= p.masks then
                for _, mask in ipairs(t.cartographyMasks or {}) do t:RemoveMaskTexture(mask) end
                for _, mask in ipairs(p.masks or {}) do t:AddMaskTexture(mask) end
                t.cartographyMasks = p.masks
            end
            if p.ink then
                t.cartographyPath = nil
                local r, g, b, alpha = unpack(p.ink)
                local light = p.light
                t:SetColorTexture(math.min(1, r * light), math.min(1, g * light), math.min(1, b * light), alpha)
                t:SetTexCoord(0, 1, 0, 1)
                t:SetVertexColor(1, 1, 1, 1)
                t:SetAlpha(1)
            else
                -- Addon-local files need not have CASC file IDs.
                if t.cartographyPath ~= p.path then
                    t:SetTexture(nil)
                    t.cartographyPath = nil
                    if t:SetTexture(p.path) == false then
                        self:Clear()
                        return false, "asset-load-failed"
                    end
                    t.cartographyPath = p.path
                end
                t:SetTexCoord(p.u0,p.u1,p.v0,p.v1)
                local shade = p.light
                if p.tint then
                    t:SetVertexColor(p.tint[1] * shade, p.tint[2] * shade, p.tint[3] * shade, 1)
                else
                    t:SetVertexColor(shade, shade, shade, 1)
                end
                t:SetAlpha(p.alpha)
            end
            t:SetBlendMode("BLEND")
            -- The flat-paper seal overlaps adjacent rectangles. Only seal
            -- prepared artwork, since two overlapping washes change colour.
            K.Bend(t, p.x0, p.y0, p.x1, p.y1, p.ink == nil and p.seal ~= false)
            t:Show()
        end
        self.base:Finish();self.over:Finish()
        self.active=#compiled;self.highWater=math.max(self.highWater,self.active)
        return true
    end
    return self
end
