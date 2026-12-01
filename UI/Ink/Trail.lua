-- Your Diary's map plates (JRN-14, JRN-21): the ink trail's arithmetic. The road
-- and its stops are one trail of ink, as a pen would leave it following
-- you across the map, built from the only two things the sheet draws them
-- with (UI/Journey/Plate.lua puts them on the paper):
--   quad  a texture with its four corners moved (K.Quad), so a stroke is a
--         chain of trapezoids that share their edges: no gaps, no overlaps,
--         no beads of doubled ink at the joints
--   disc  the circle art (Style.Disc), placed and turned (K.Place): washes,
--         dabs, sprinkles and droplets
--
-- What it says:
--   the pen moves   a road is a line, and its pressure is your pace against
--                   the sheet's own brisk pace: a brisk ride a thin, dry line
--                   fading where the ink ran short (never broken into dashes:
--                   dashes are flights on this sheet), a slow walk with fights
--                   on the way a full, wet one with ink sprinkled either side
--   the pen stays   a stop is inked inside the ground you covered, its
--                   footprint the measured spread at two standard deviations.
--                   A longer stay never makes it larger: the time goes into
--                   the ink, more passes (darker, browner), a coffee-ring rim
--                   that closes, a darker nib on a small one, and drops flicked
--                   onto the road as you leave. A stop of under two minutes
--                   without a death is a droplet, one dot of its tint
--   the fight       a fight is a stain of rust instead (STAIN): the fights
--                   near one another run together into one blot that grows
--                   and darkens the longer you fought there, never a droplet
--   the join       the line swells and darkens for a few pixels where it
--                   leaves or enters a stop, and inside the stop the pool's
--                   ink takes over, so roads and stops read as one trail
--
-- Pure arithmetic over plain tables, no client calls: Build turns a sheet's
-- stops and roads into primitives in sheet pixels, in draw order, so the
-- whole of it is tested off the client (tests/ink_trail.lua). Every look is
-- a named number below.
--
-- The pen it draws the roads with, and the geometry and primitives it
-- shares with the page's leaders and the cards, are ns.UI.Pen
-- (UI/Ink/Pen.lua, loaded first).

local addonName, ns = ...

local Style = ns.Style
local Pen = ns.UI.Pen
local Ink = {}
ns.UI.InkTrail = Ink
-- The pen's tuning (UI/Ink/Pen.lua): the very table /sd pen changes.
local PEN = Pen.PEN

--------------------------------------------------------------------------
-- Tuning
--------------------------------------------------------------------------

-- What was done at a stop, by its tint (UI/Journey/Text/Tips.lua's
-- StopKind; nil is "stayed"): rust for a fight, ochre for quests, moss for
-- rest, sepia for a plain stay. The sheet's key and glyphs take theirs from
-- here.
Ink.TINT = {
    fighting = { 0.62, 0.20, 0.07 },
    questing = { 0.68, 0.49, 0.10 },
    resting = { 0.30, 0.39, 0.21 },
    stayed = { 0.38, 0.23, 0.08 },
}

-- A stay's ink, T from 0 to 1: log(1 + minutes / `knee`) against `full`
-- minutes. 2 min 0.17, 10 min 0.44, 30 min 0.67, 1 h 0.84, 2 h and more 1.
local TIME = { knee = 2, full = 120 }

-- A stop's footprint: its ellipse at `sigmas` standard deviations of the
-- measured spread (sdx, sdy, rho on the map), or, for a stop saved before
-- shapes were kept, `r` yards over `rootTwo` (r is twice the RMS radius,
-- which is root 2 sigma for a round spread). At least `least` pixels across
-- (the pen's own pause, the one lie told for legibility), at most `aspect`
-- times as long as wide, at most `most` across. Time never enters it.
-- `yards` across a map whose size the client will not say.
local FOOT = { sigmas = 2, rootTwo = math.sqrt(2), least = 6, aspect = 4, most = 80, yards = 5000 }

-- A stop's ink. Under `droplet` seconds without a death: one dot `drop`
-- across, at dropAlpha by its time. Otherwise, all of it inside the
-- footprint:
--   wash    the footprint once, at wash[1] + wash[2] * T
--   passes  1 to `layers` of them by T, each a set of dabs at `layerAlpha`
--           (radius dab[1] of the short semi-axis, within dab[2]..dab[3]
--           px, `spacing` radii apart on a hex grid, jittered `jitter`,
--           their middles `inset` radii in from the edge), each pass
--           `deepen` nearer the ink: a long stay is darker and browner-
--           black, a short one pale and in its tint. A footprint too small
--           for dabs (short semi-axis under `tiny`) takes a `copy` of
--           itself per pass instead, a hair off its middle (`wander` px)
--   rim     on a footprint at least `rimAt` across: dabs `rimStep` px apart
--           on the edge, rimDab px, at rim[1] + rim[2] * T, `rimDark`
--           toward the ink, broken where the noise is under -1 + 2 *
--           `rimGap` * (1 - T): a short stay's rim is broken, a long one's
--           closed. (A fight's rim threw a streak out of it every few dabs;
--           a fight is a stain now, STAIN below, 9 Nov)
--   nib     on a footprint under `nibBelow` across: a dark core `nib` px in
--           radius at nibAlpha[1] + nibAlpha[2] * T
-- No dab reaches more than `edge` px past the footprint (its anti-aliasing).
-- At most `perPool` dabs a pool, and near the sheet's cap each pool still
-- to come keeps one. A stop whose middle lies within `merge` of a longer
-- stop's reach, of the same kind, is part of it: its time adds to the ink,
-- never to the ground.
local POOL = { droplet = 120, drop = 3.2, dropAlpha = { 0.55, 0.85 }, wash = { 0.22, 0.33 },
    layers = 5, layerAlpha = 0.20, dab = { 0.5, 0.9, 5 }, spacing = 1.25, inset = 0.5, jitter = 0.35,
    deepen = 0.10, tiny = 2.6, copy = 0.85, wander = 0.25, rimAt = 7.5, rimStep = 1.25, rimDab = { 0.45, 0.8 },
    rim = { 0.10, 0.70 }, rimDark = 0.55, rimGap = 0.45, nibBelow = 7.5, nib = 1.3,
    nibAlpha = { 0.35, 0.60 }, merge = 0.6, perPool = 160, edge = 0.4 }

-- A fight's stain (9 Nov, in the client, Ratchet to Northwatch: a fight
-- of a minute on the way was a 3 px droplet sitting on the road and
-- breaking its line, read as a glitch; a quarter of an hour round
-- Northwatch was a scatter of droplets, small rust pools with their
-- streaks, and rust sprinkles on the roads between, not one place). A
-- fight is never a droplet and never a pool of dabs. Its ink is a blot
-- (UI/Ink/Blot.lua) that runs together and deepens:
--   ground  the fight's stops whose footprints come within `join` px of
--           each other are one stain, while it stays within `span` px
--           across (a long grind along a road is still several). A stop
--           with any fighting in it whose middle lies on a stain is part
--           of it whatever its kind (a quest handed in between pulls),
--           and a road with fighting on it that left or reached a stain
--           adds its fighting to the stain, not rust sprinkles to the
--           road. The stain's ground is the ellipse holding its stops'
--           (their spread at `sigmas` standard deviations about the middle
--           of where the fighting went, no longer than `aspect` times its
--           width, then stretched along the axis a stop lies out on until
--           it holds each stop's middle and `hold` of its footprint)
--   time    the fight's score F, 0..1: log(1 + minutes of fighting /
--           score.knee) against score.full minutes. 1 min 0.20, 2 min
--           0.32, 5 min 0.52, 15 min 0.81, 30 min 1. Unlike a stay, a
--           fight grows with it (the user's ask, 9 Nov: "ink accumulating
--           in one spot, growing and deepening the longer they fought"):
--           its ground `bleed` * F px wider, at least least[1] +
--           least[2] * F px in radius (a minute's fight 9 px across, three
--           droplets), at most most[1] + most[2] * F (so a short fight on
--           wide ground is still small) and FOOT.most across, at most
--           `aspect` times as long as wide
--   blot    bumps `sigma` px on a hex grid `spacing` sigmas apart, the
--           ground shrunk by `inset` sigmas, so the first level's edge
--           falls about on the ground's: a lone bump is a stain 2.9 sigma
--           across. Its cores are the bumps within core[1] + core[2] * F
--           of the ground's reach and the stops' middles, at strength
--           0.5 + 0.5 * F at the heart, fading out to the core's edge (a
--           bump outside it 0.4): the deeper levels take them only from their
--           `from`, so a short fight is one even rust, a long one browns
--           and blackens at its heart. levels { sigma, edge, from, full }
--           and their `ink` { r, g, b toward INK_STRONG, alpha[1] +
--           alpha[2] * F }; a dried `rim` px wide at rimAlpha[1] +
--           rimAlpha[2] * F, `rimDark` toward the ink; the field wobbles
--           `warp` { px, wave }; a grid of `step` px, or coarser so that
--           at most `across` samples span it (a big stain is quick to
--           draw), at most `cap` pieces (InkBlot coarsens the grid to keep
--           to it); where that has no room, or the grid had to grow past
--           `coarsest` times its step (the shape lost), the ground once in
--           rust (a wash)
-- Its layers are a pool's: the first level as its wash (under the road,
-- which hands over to it inside stainHandOver of its reach), the first
-- core as its dabs, the deepest and the rim as its rim. So the tour's
-- pool comes in as a pool does, wash, dabs, rim (UI/Windows/Intro/Tour.lua).
local STAIN = { join = 8, span = 64, sigmas = 1.5, hold = 0.6, score = { knee = 1, full = 30 }, least = { 4.2, 1.6 },
    most = { 6, 30 }, bleed = 4, aspect = 2.5, sigma = 2.9, spacing = 1.7, inset = 0.9, core = { 0.4, 0.45 },
    levels = { { sigma = 2.9, edge = 0.34, from = 0, full = 0 }, { sigma = 2.2, edge = 0.42, from = 0.55, full = 1 },
        { sigma = 1.7, edge = 0.5, from = 0.72, full = 1 } },
    ink = { { 0, 0.42, 0.22 }, { 0.38, 0.40, 0.14 }, { 0.66, 0.42, 0.18 } }, rim = 0.75, rimDark = 0.5,
    rimAlpha = { 0.22, 0.38 }, warp = { 1.1, 7 }, step = 1.1, across = 44, coarsest = 4, cap = 160 }

-- A road: round the turns within `rounding` projected pixels of the
-- recorded corner. Keep significant bends between the points sampled
-- every `step` px (coarser under the sheet's quad cap). Pressure p from 0
-- to 1 is its pace against the sheet's brisk pace (the pace.ref quantile of
-- its roads' speeds in sheet pixels, so no yards are needed): pace.base +
-- pace.gain * log2(brisk / speed). The usual pace is a plain line, and a
-- road under pace.least seconds or pace.short px is taken as usual.
--   line      width[1] + width[2] * p px, wobbling `wobble` over
--             `wobbleScale` px; alpha[1] + alpha[2] * p, flickering
--             `flicker` over `flickerScale` px, at most `darkest`
--   dry pen   under `dryBelow`: `dryWidth` of the width, fading to
--             `dryFade` of its ink where the noise (over `dryScale` px) is
--             under `dryGap`. Never dashes, never two hairlines (a pixel
--             apart they read as a railway)
--   wet halo  over `haloAbove`: `halo` px wider at `haloAlpha`
--   joins     over `swell` px past a stop's edge it swells by `swellWidth`
--             * (0.5 + T) px and `swellAlpha` * T. It meets the pool at a
--             fixed fraction of the footprint (`handOver`, or
--             `stainHandOver` for a fight). A stop qualifies when the
--             recorded road end is within `poolRoom` px of it and its
--             time is within `gap` seconds.
--   free end  lifts over `lift` px to `liftTo` of the width, with a round
--             tip. A view cut stays a stroke at its full local width.
-- Ordinary joints share a mitre. Turnarounds and short, steep elbows
-- round off instead so their inner rails cannot fold over.
local ROAD = { step = 4, stepGrow = 2, stepMost = 24, stepRoom = 1.35, rounding = 8, corner = 0.26,
    width = { 0.9, 1.05 }, alpha = { 0.48, 0.34 }, darkest = 0.88, wobble = 0.13, wobbleScale = 10,
    flicker = 0.08, flickerScale = 14, routeWeight = 1.3, routeAlpha = 0.12,
    dryBelow = 0.3, dryWidth = 0.75, dryGap = -0.45, dryScale = 3, dryFade = 0.3, handOver = 0.8, haloAbove = 0.6,
    halo = 1.4, haloAlpha = 0.10, swell = 9, swellWidth = 0.6, swellAlpha = 0.17, lift = 4, liftTo = 0.45,
    miter = 2, gap = 120, poolRoom = 1.25, stainHandOver = 0.9,
    pace = { base = 0.45, gain = 0.35, ref = 0.75, least = 15, short = 8 } }

-- The Duskwood reference's red-brown pen, light casing and notched heads.
-- Direction marks use physical pixels so the same drawing reads on both
-- journal pages and at every zoom. The head sits on a straight bit of ink.
local OUTING = { ink = { 0.39, 0.12, 0.037 }, pale = { 0.96, 0.84, 0.61 },
    headInk = { 0.30, 0.087, 0.028 }, spacing = 31, size = 7.6, wing = 3.55, apart = 15,
    notch = 0.64, cap = 22 }

-- A stronger line and gilt engraver's heads for coloured terrain and water.
-- The casing, minimum weight, and arrow dimensions are in physical pixels.
local WORLD_ROUTE = { ink = { 0.37, 0.132, 0.064 }, pale = { 0.97, 0.84, 0.62 },
    width = 2.45, opacity = 0.92, casing = 2.7, casingAlpha = 0.91,
    headInk = { 1, 0.85, 0.52 }, headRim = { 0.24, 0.095, 0.036 }, edge = 1.4,
    spacing = 49, size = 13, minSize = 6.5, wing = 5.8, apart = 22, notch = 0.53, cap = 28 }
local HEAD_OFFSETS = { 0, -0.16, 0.16, -0.31, 0.31, -0.49, 0.49 }

-- The brisk road's nominal width in physical pixels. A single multiplier
-- preserves the pen's variation; the cap keeps very small windows usable.
function Ink.RoadWeight(pixelsPerUnit, route)
    if not pixelsPerUnit or pixelsPerUnit <= 0 then return 1 end
    local width = ROAD.width[1] * (route and ROAD.routeWeight or 1)
    return math.min(2.4, math.max(1, 1.35 / (width * pixelsPerUnit)))
end

-- Sprinkles. Along a road, per100[1] + per100[2] * p dots every 100 px,
-- one to a stretch (so they never clump), either side, `gap` px off the
-- line's edge plus |gauss| * (spread[1] + spread[2] * p); radius size[1] +
-- size[2] * u px; alpha alpha[1] - alpha[2] * distance, at least `least`.
-- Out of a stop: exit[1] + exit[2] * T drops within `exitReach` px past its
-- edge, in its tint. A road with fighting on the way: one rust drop for
-- every `rustEvery` seconds of it, at most `rustMost`.
local SPATTER = { per100 = { 1.5, 9 }, gap = 0.5, spread = { 0.8, 2.2 }, size = { 0.35, 0.45 },
    alpha = { 0.80, 0.08 }, least = 0.25, exit = { 1, 5 }, exitReach = 10, rustEvery = 12, rustMost = 10 }

-- What a sheet draws at most: road quads, sprinkles, the pools' dabs, and
-- the stops it considers, longest first. Past a cap the rest is left off.
local CAP = { quads = 1800, dots = 700, dabs = 1400, stops = 400 }

-- Draw order, bottom up: the sublevels within ARTWORK, all under the
-- sheet's creases (4), so the trail folds with the paper.
local LAYER = { wash = -6, halo = -5, road = -4, dab = -3, rim = -2, spatter = -1, nib = 0, direction = 1,
    worldDirectionRim = 2, worldDirection = 3 }

Ink.TIME, Ink.FOOT, Ink.POOL, Ink.ROAD, Ink.SPATTER, Ink.CAP, Ink.LAYER = TIME, FOOT, POOL, ROAD, SPATTER, CAP,
    LAYER
Ink.STAIN = STAIN

--------------------------------------------------------------------------
-- Small helpers
--------------------------------------------------------------------------

local floor, sqrt, abs, cos, sin, log, pi = math.floor, math.sqrt, math.abs, math.cos, math.sin, math.log, math.pi
local atan2 = math.atan2 or math.atan
local min, max = math.min, math.max

-- Both outing views put the same pen geometry on their paper. The host
-- supplies only its coordinate transform and the light at the ink.
function Ink.PaintPrimitive(prim, texture, kit, opacity)
    local alpha = prim.a * (opacity or 1)
    if prim.k == "q" then
        local light = kit.Light((prim.x1 + prim.x2 + prim.x3 + prim.x4) / 4,
            (prim.y1 + prim.y2 + prim.y3 + prim.y4) / 4)
        texture:SetColorTexture(prim.r * light, prim.g * light, prim.b * light, alpha)
        texture:SetVertexColor(1, 1, 1, 1)
        return kit.Quad(texture, prim.x1, prim.y1, prim.x2, prim.y2, prim.x3, prim.y3, prim.x4, prim.y4)
    end
    local light = kit.Light(prim.x, prim.y)
    texture:SetVertexColor(1, 1, 1, 1)
    ns.Style.Disc(texture, prim.r * light, prim.g * light, prim.b * light, alpha)
    kit.Place(texture, prim.x - prim.rx, prim.y - prim.ry, 2 * prim.rx, 2 * prim.ry, -prim.th)
    return true
end

-- The pen's (UI/Ink/Pen.lua): v kept within lo..hi.
local Clamp = Pen.Clamp
local function Toward(a, b, t) return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t } end

-- Style.Noise's hash, in 0..1: the same every time.
local function Hash(n)
    local x = sin(n * 12.9898 + 78.233) * 43758.5453
    return x - floor(x)
end

-- Smooth value noise in -1..1 along x. The seed is kept small: sin loses
-- its digits on epoch-sized arguments.
function Ink.Noise(seed, x)
    seed = (seed % 9973) * 0.618
    local i = floor(x)
    local f = x - i
    local a, b = Hash(seed + i), Hash(seed + i + 1)
    local t = f * f * (3 - 2 * f)
    return (a + (b - a) * t) * 2 - 1
end

local function Gauss(rand) return (rand() + rand() + rand() - 1.5) * 2 end

-- A stay's ink, 0..1, from its seconds.
function Ink.TimeScore(seconds)
    local m = (seconds or 0) / 60
    return Clamp(log(1 + m / TIME.knee) / log(1 + TIME.full / TIME.knee), 0, 1)
end

-- A fight's ink, 0..1, from its seconds of fighting (STAIN.score).
function Ink.FightScore(seconds)
    local m, K = (seconds or 0) / 60, STAIN.score
    return Clamp(log(1 + m / K.knee) / log(1 + K.full / K.knee), 0, 1)
end

-- What was done at a stop, when the caller does not say: JourneyText's
-- word, looked up as it is needed (it loads after this file).
local function DefaultKind(seg)
    local Text = ns.UI.JourneyText
    return Text and Text.StopKind(seg) or "stayed"
end

--------------------------------------------------------------------------
-- Footprints
--------------------------------------------------------------------------

-- A stop's footprint on the sheet, { x, y, a1, a2, theta }: its semi-axes
-- in px (a1 the long one) and the long axis's angle (y down). `fullW`,
-- `fullH` are the whole map's size in px; `pxPerYard` serves a stop
-- without a shape.
function Ink.Footprint(seg, x, y, fullW, fullH, pxPerYard)
    local a1, a2, theta
    if seg.sdx and seg.sdy then
        local sx, sy = seg.sdx * fullW, seg.sdy * fullH
        local a, c, b = sx * sx, sy * sy, (seg.rho or 0) * sx * sy
        local mid, diff = (a + c) / 2, sqrt(((a - c) / 2) ^ 2 + b * b)
        a1 = FOOT.sigmas * sqrt(max(mid + diff, 0))
        a2 = FOOT.sigmas * sqrt(max(mid - diff, 0))
        theta = 0.5 * atan2(2 * b, a - c)
    else
        a1 = (seg.r or 30) / FOOT.rootTwo * pxPerYard
        a2 = a1
        theta = Hash((seg.from or 0) % 997) * pi
    end
    local least = FOOT.least / 2
    a1, a2 = Clamp(a1, least, FOOT.most / 2), Clamp(a2, least, FOOT.most / 2)
    a2 = max(a2, a1 / FOOT.aspect)
    return { x = x, y = y, a1 = a1, a2 = a2, theta = theta }
end

-- The footprint's radius toward the unit vector (dx, dy).
function Ink.Extent(e, dx, dy)
    local c, s = cos(e.theta), sin(e.theta)
    local u, v = dx * c + dy * s, -dx * s + dy * c
    return 1 / sqrt((u * u) / (e.a1 * e.a1) + (v * v) / (e.a2 * e.a2))
end

-- How far out a point lies: 1 on the footprint's edge.
function Ink.Reach(e, x, y)
    local c, s = cos(e.theta), sin(e.theta)
    local dx, dy = x - e.x, y - e.y
    local u, v = dx * c + dy * s, -dx * s + dy * c
    return sqrt((u / e.a1) ^ 2 + (v / e.a2) ^ 2)
end

-- Footprint-local (u along the long axis) to the sheet.
local function FromLocal(e, u, v)
    local c, s = cos(e.theta), sin(e.theta)
    return e.x + u * c - v * s, e.y + u * s + v * c
end

-- The pen's primitives and its walk along a road (UI/Ink/Pen.lua).
local Quad, Disc, Along = Pen.Quad, Pen.Disc, Pen.Along

--------------------------------------------------------------------------
-- Pace: the pen's pressure
--------------------------------------------------------------------------

-- Each road's pressure, by its pace against the sheet's brisk pace, in
-- sheet pixels a second: the sheet calibrates itself, no yards needed.
-- `pts` are the roads' points on the sheet. Returns the pressures and the
-- brisk pace.
function Ink.Pace(roads, pts)
    local R = ROAD.pace
    local speeds, list = {}, {}
    for i, road in ipairs(roads) do
        local p, L = pts[i], 0
        for k = 3, #p, 2 do L = L + sqrt((p[k] - p[k - 2]) ^ 2 + (p[k + 1] - p[k - 1]) ^ 2) end
        local dt = (road.to or 0) - (road.from or 0)
        if dt >= R.least and L >= R.short then
            list[i] = L / dt
            speeds[#speeds + 1] = L / dt
        end
    end
    table.sort(speeds)
    local brisk = speeds[max(1, math.ceil(#speeds * R.ref))]
    local pressure = {}
    for i = 1, #roads do
        local v = list[i]
        if brisk and v and v > 0 then
            pressure[i] = Clamp(R.base + R.gain * log(brisk / v) / log(2), 0, 1)
        else
            pressure[i] = R.base
        end
    end
    return pressure, brisk
end

--------------------------------------------------------------------------
-- A road
--------------------------------------------------------------------------

local function RoadPath(flat, step, budget)
    local curve = Pen.RoundCorners(flat, ROAD.rounding)
    local points, length = Pen.Resample(curve, step, ROAD.corner)
    if budget and #points - 1 > budget then
        -- Long runs can still exceed a small plate's entire budget at
        -- its normal coarsest step. Keep the bend anchors and spend
        -- the remaining samples on the straight parts.
        local spacing = length / max(1, budget - #curve / 2)
        points, length = Pen.Resample(curve, max(step, spacing), ROAD.corner)
        if #points - 1 > budget then
            curve = Pen.RoundCorners(flat, 0)
            points, length = Pen.Resample(curve, math.huge, 0)
        end
    end
    return { curve = curve, points = points, length = length }
end
Ink.RoadPath = RoadPath

-- Find the first exit (or last entry) of the endpoint's pool. The inward
-- part is contiguous; a road that passes through that pool again stays
-- visible on its later pass. Intersect the actual edge instead of hiding
-- a whole quad with its width increasing as the map gets busier.
local function PoolBoundary(points, pool, start, reach)
    local i, step = start and 1 or #points, start and 1 or -1
    local a = points[i]
    if Ink.Reach(pool.e, a.x, a.y) >= reach then return a.s end
    for k = i + step, start and #points or 1, step do
        local b = points[k]
        if Ink.Reach(pool.e, b.x, b.y) >= reach then
            local lo, hi = 0, 1
            for _ = 1, 9 do
                local cut = (lo + hi) / 2
                if Ink.Reach(pool.e, a.x + (b.x - a.x) * cut, a.y + (b.y - a.y) * cut) < reach then
                    lo = cut
                else
                    hi = cut
                end
            end
            return a.s + (b.s - a.s) * (lo + hi) / 2
        end
        a = b
    end
    return a.s
end

local function RoadWindow(points, first, last)
    if first == points[1].s and last == points[#points].s then return points end
    local x, y = Along(points, first)
    local out = { { x = x, y = y, s = first } }
    for _, point in ipairs(points) do
        if point.s > first and point.s < last then out[#out + 1] = point end
    end
    x, y = Along(points, last)
    out[#out + 1] = { x = x, y = y, s = last }
    return out
end

-- One road's ink: its line (`flat`, its points on the sheet) at pressure
-- `p`, and its sprinkles. `ends` = { first, last }: the pools it left and
-- reached, or nil. `room` = { quads, dots, step }. Returns the quads and
-- dots made.
function Ink.Road(out, road, flat, p, ends, seed, room)
    local R, S = ROAD, SPATTER
    local weight = room.weight or 1
    local style = room.routeStyle or OUTING
    local pixels = room.pixels or 1
    local minWidth = (style.width or 0) / pixels
    local minAlpha, maxAlpha = style.opacity or 0, style.opacity and 1 or R.darkest
    local path = room.path or RoadPath(flat, room.step or R.step)
    local P, total = path.points, path.length
    if #P < 2 then return 0, 0 end
    local rand = Pen.Random(seed * 31 + 7)

    local first = not road.cutStart and ends.first
    local last = not road.cutEnd and ends.last
    local startFree = not (road.cutStart or first or room.continuedFrom)
    local endFree = not (road.cutEnd or last or room.continuedTo)
    local outAt = first and PoolBoundary(P, first, true, 1)
    local inAt = last and PoolBoundary(P, last, false, 1)
    local startS = first and PoolBoundary(P, first, true, first.stains and R.stainHandOver or R.handOver) or 0
    local endS = last and PoolBoundary(P, last, false, last.stains and R.stainHandOver or R.handOver) or total
    if endS - startS < 1e-6 then return 0, 0 end
    P = RoadWindow(P, startS, endS)
    -- A partial stroke would look like a gap in the record. Retain a
    -- complete one or leave it for a narrower view with more room.
    if #P - 1 > room.quads then return 0, 0 end

    -- How much of a stop's ink is still on the pen at s, 0..1, and whose.
    local function Swell(s)
        local best, pool = 0, nil
        if outAt then
            local d = s - outAt
            local w = d <= 0 and 1 or max(0, 1 - d / R.swell) ^ 2
            if w > best then best, pool = w, first end
        end
        if inAt then
            local d = inAt - s
            local w = d <= 0 and 1 or max(0, 1 - d / R.swell) ^ 2
            if w > best then best, pool = w, last end
        end
        return best, pool
    end

    -- Each vertex's width and alpha: the pace's weight, wobbling, shaped
    -- by the pen (its nib's angle, the ink a curve draws), swelling at a
    -- stop's edge, kept within the pen's widths, and lifting at a free end.
    -- A dry pen draws `dryWidth` of it.
    local dry = not room.route and p < R.dryBelow
    local base = (R.width[1] + R.width[2] * p) * (dry and R.dryWidth or 1)
    local ink = R.alpha[1] + R.alpha[2] * p
    local F = PEN.flow
    local nib, load = Pen.Pen(P, startFree)
    local W, A = {}, {}
    for i, pt in ipairs(P) do
        local s = pt.s
        local w = base * (1 + R.wobble * Ink.Noise(seed, s / R.wobbleScale))
            * nib[i] * F.straight * load[i] ^ F.widthGain
        local a = ink * (1 + R.flicker * Ink.Noise(seed + 7, s / R.flickerScale)) * (1 + F.alphaGain * (load[i] - 1))
        local k, pool = Swell(s)
        if pool then
            w = w + R.swellWidth * k * (0.5 + pool.T)
            a = a + R.swellAlpha * k * pool.T
        end
        w = Clamp(w, PEN.width[1], PEN.width[2])
        -- A free end: the pen lifts.
        if startFree and s < R.lift then w = w * (R.liftTo + (1 - R.liftTo) * s / R.lift) end
        if endFree and total - s < R.lift then
            w = w * (R.liftTo + (1 - R.liftTo) * (total - s) / R.lift)
        end
        if room.route then w, a = w * R.routeWeight, a + R.routeAlpha end
        W[i], A[i] = max(w * weight, minWidth), Clamp(a, minAlpha, maxAlpha)
    end

    local function IndexAt(s)
        local lo, hi = 1, #P
        while hi - lo > 1 do
            local mid = floor((lo + hi) / 2)
            if P[mid].s <= s then lo = mid else hi = mid end
        end
        return s - P[lo].s < P[hi].s - s and lo or hi
    end

    local INK = room.route and style.ink or Style.INK_STRONG
    local quads = 0
    local function Zero() return 0 end
    if dry then
        -- A dry pen: fading where the ink ran short, never gone.
        for i, pt in ipairs(P) do
            if Swell(pt.s) < 0.3 and Ink.Noise(seed + 101, pt.s / R.dryScale) < R.dryGap then
                A[i] = A[i] * R.dryFade
            end
        end
    end
    local function Half(i) return W[i] / 2 end
    local joints = Pen.Mitres(P, Half)
    quads = Pen.Stroke(out, LAYER.road, P, joints, Half, Zero, function(i) return A[i] end, INK)
    local haloRoom = room.quads - quads
    if not dry and (room.route or p > R.haloAbove) and haloRoom >= #P - 1 then
        local casing = style.casing and style.casing / pixels or R.halo
        local function Halo(i) return Half(i) + casing / 2 end
        quads = quads + Pen.Stroke(out, LAYER.halo, P, Pen.Mitres(P, Halo), Halo, Zero,
            function() return room.route and (style.casingAlpha or 0.48) or R.haloAlpha end,
            room.route and style.pale or INK)
    end

    local dots, rounded = 0, {}
    local B = PEN.bead
    local function Bead(x, y, i, size)
        if dots >= room.dots then return end
        Disc(out, LAYER.road, x, y, size * Half(i), size * Half(i), 0, INK, A[i])
        dots = dots + 1
    end
    if startFree then Bead(P[1].x, P[1].y, 1, B.start) end
    if endFree then Bead(P[#P].x, P[#P].y, #P, 1) end
    for i, joint in ipairs(joints) do
        if joint.round then
            Bead(P[i].x, P[i].y, i, 1)
            rounded[i] = true
        end
    end
    for _, bead in ipairs(Pen.Beads(path.curve)) do
        if bead.s > startS and bead.s < endS then
            local i = IndexAt(bead.s)
            if not rounded[i] then Bead(bead.x, bead.y, i, B.size) end
        end
    end

    -- Sprinkles along it, more the slower it went; none inside a pool.
    local function Drop(s, colour, spread, a0)
        if dots >= room.dots or s < startS or s > endS then return end
        local x, y, nx, ny = Along(P, s)
        local i = IndexAt(s)
        local side = rand() < 0.5 and 1 or -1
        local d = W[i] / 2 + S.gap + abs(Gauss(rand)) * spread
        x, y = x + nx * side * d, y + ny * side * d
        if first and Ink.Reach(first.e, x, y) < 1 then return end
        if last and Ink.Reach(last.e, x, y) < 1 then return end
        local r = S.size[1] + S.size[2] * rand()
        Disc(out, LAYER.spatter, x, y, r, r, 0, colour, Clamp(a0 - S.alpha[2] * d, S.least, 0.9))
        dots = dots + 1
    end
    local per100 = S.per100[1] + S.per100[2] * p
    local strata = max(0, floor(total * per100 / 100 + 0.5))
    for k = 0, strata - 1 do
        Drop((k + rand()) * total / max(strata, 1), INK, S.spread[1] + S.spread[2] * p, S.alpha[1])
    end
    -- Drops flicked out of the stops it joins, more the longer the stay.
    for _, which in ipairs({ { first, outAt, 1 }, { last, inAt, -1 } }) do
        local pool, at, dir = which[1], which[2], which[3]
        if pool and at then
            for _ = 1, floor(S.exit[1] + S.exit[2] * pool.T + 0.5) do
                Drop(Clamp(at + dir * rand() * S.exitReach, 0, total), pool.tint, 1.5, 0.85)
            end
        end
    end
    -- Rust where it fought on the way, unless the fight's stain at its end
    -- took it in (room.rust false).
    local combat = room.rust ~= false and road.act and road.act.combat or 0
    for _ = 1, min(S.rustMost, floor(combat / S.rustEvery)) do
        Drop(rand() * total, Ink.TINT.fighting, 1.8, 0.9)
    end
    return quads, dots, P
end

local function DirectionHead(out, points, at, size, wing, apart, taken, style, pixels)
    local x, y = Along(points, at)
    local ax, ay = Along(points, at - size)
    local bx, by = Along(points, at + wing)
    local dx, dy, ex, ey = x - ax, y - ay, bx - x, by - y
    local before, after = sqrt(dx * dx + dy * dy), sqrt(ex * ex + ey * ey)
    if before < size * 0.65 or after < wing * 0.65 or dx * ex + dy * ey < before * after * 0.76 then return end
    for _, tip in ipairs(taken) do
        if (x - tip[1]) ^ 2 + (y - tip[2]) ^ 2 < apart then return end
    end
    dx, dy = dx / before, dy / before
    local function Head(layer, tipX, tipY, length, halfWidth, colour, alpha)
        local px, py = tipX - dx * length, tipY - dy * length
        local wx, wy = -dy * halfWidth, dx * halfWidth
        local nx, ny = tipX - dx * length * style.notch, tipY - dy * length * style.notch
        Quad(out, layer, px + wx, py + wy, tipX, tipY, nx, ny, nx, ny, colour, alpha)
        Quad(out, layer, nx, ny, tipX, tipY, px - wx, py - wy, px - wx, py - wy, colour, alpha)
    end
    if style.headRim then
        local edge = style.edge / pixels
        Head(LAYER.worldDirectionRim, x + dx * edge, y + dy * edge, size + 2 * edge, wing + edge, style.headRim, 1)
    end
    Head(style.headRim and LAYER.worldDirection or LAYER.direction, x, y, size, wing, style.headInk,
        style.headRim and 1 or 0.98)
    taken[#taken + 1] = { x, y }
    return true
end

local function TrackLength(points)
    return points[#points].s - points[1].s
end

local function DrawDirections(out, tracks, pixels, share, style)
    local cap = floor(style.cap * (share or 1))
    if style == WORLD_ROUTE then
        cap = max(1, cap)
        -- Give the main stretches a cue before short sampling fragments
        -- can exhaust the visit's budget. Each track keeps its own direction.
        table.sort(tracks, function(a, b) return TrackLength(a) > TrackLength(b) end)
    end
    if cap == 0 then return 0 end
    local nominalSize = style.size / pixels
    local apart, total = (style.apart / pixels) ^ 2, 0
    for _, points in ipairs(tracks) do total = total + TrackLength(points) end
    local step, taken = max(style.spacing / pixels, total / cap), {}
    for _, points in ipairs(tracks) do
        local first, last = points[1].s, points[#points].s
        local length = last - first
        local size = style.minSize and min(nominalSize, length * 0.46) or nominalSize
        local wing = size * style.wing / style.size
        local enoughRoom = style.minSize and size >= style.minSize / pixels or length >= nominalSize * 3
        if enoughRoom then
            local count = max(1, floor(length / step))
            local pitch = length / count
            for i = 1, count do
                if #taken >= cap then return #taken end
                for _, offset in ipairs(HEAD_OFFSETS) do
                    local at = first + (i - 0.5 + offset) * pitch
                    if at - first >= size and last - at >= wing
                        and DirectionHead(out, points, at, size, wing, apart, taken, style, pixels) then
                        break
                    end
                end
            end
        end
    end
    return #taken
end

--------------------------------------------------------------------------
-- A stop
--------------------------------------------------------------------------

-- One stop's ink, all inside its footprint. `pool` = { e, T, kind, seconds,
-- droplet }; `room` = { dabs }. Returns the dabs used. A fight is no pool:
-- Ink.Build draws it with Ink.Stain.
function Ink.Pool(out, pool, seed, room)
    local Q = POOL
    local e, T, kind = pool.e, pool.T, pool.kind
    local tint = Ink.TINT[kind] or Ink.TINT.stayed
    local INK = Style.INK_STRONG
    local rand = Pen.Random(seed * 13 + 5)
    local used = 0
    if room.dabs <= 0 then return 0 end

    if pool.droplet then
        local r = Q.drop / 2
        Disc(out, LAYER.nib, e.x, e.y, r, r, 0, tint,
            Q.dropAlpha[1] + (Q.dropAlpha[2] - Q.dropAlpha[1]) * Clamp((pool.seconds or 0) / Q.droplet, 0, 1), pool)
        return 1
    end

    -- The wash: the footprint once.
    Disc(out, LAYER.wash, e.x, e.y, e.a1, e.a2, e.theta, tint, Q.wash[1] + Q.wash[2] * T, pool)
    used = used + 1

    -- The passes: more of them the longer the stay, on the same ground.
    local passes = 1 + floor((Q.layers - 0.001) * T)
    local rho = Clamp(Q.dab[1] * e.a2, Q.dab[2], Q.dab[3])
    for l = 1, passes do
        local c = Toward(tint, INK, Q.deepen * l)
        if e.a2 < Q.tiny then
            -- Too small for dabs: the footprint again, a hair off.
            if used < room.dabs then
                local j = Q.wander
                Disc(out, LAYER.dab, e.x + (rand() - 0.5) * j * 2, e.y + (rand() - 0.5) * j * 2,
                    e.a1 * Q.copy, e.a2 * Q.copy, e.theta, c, Q.layerAlpha + 0.04, pool)
                used = used + 1
            end
        else
            local step = Q.spacing * rho
            local ox, oy = rand() * step, rand() * step
            local ia1, ia2 = max(e.a1 - Q.inset * rho, 0.5), max(e.a2 - Q.inset * rho, 0.5)
            local row = 0
            local v = -e.a2 + oy
            while v <= e.a2 do
                local u = -e.a1 + ox + ((row % 2 == 1) and step / 2 or 0)
                while u <= e.a1 do
                    local ju = u + (rand() - 0.5) * 2 * Q.jitter * step
                    local jv = v + (rand() - 0.5) * 2 * Q.jitter * step
                    local r = rho * (0.8 + 0.4 * rand())
                    -- Its middle within the inset, and all of it within the
                    -- footprint, give or take its anti-aliased edge: inside
                    -- the footprint shrunk about its middle by `fit`, every
                    -- point lies at least (1 - fit) * a2 from the edge,
                    -- however long the footprint is.
                    local fit = 1 - (r - Q.edge) / e.a2
                    local fa1, fa2 = min(ia1, e.a1 * fit), min(ia2, e.a2 * fit)
                    if fa1 > 0 and fa2 > 0 and (ju / fa1) ^ 2 + (jv / fa2) ^ 2 <= 1 and used < room.dabs then
                        local x, y = FromLocal(e, ju, jv)
                        Disc(out, LAYER.dab, x, y, r, r, 0, c, Q.layerAlpha, pool)
                        used = used + 1
                    end
                    u = u + step
                end
                v = v + step * 0.866
                row = row + 1
            end
        end
    end

    if 2 * e.a2 >= Q.rimAt then
        -- The rim: a coffee ring, broken for a short stay, closed for a long one.
        local a, b = e.a1, e.a2
        local perimeter = pi * (3 * (a + b) - sqrt((3 * a + b) * (a + 3 * b)))
        local n = max(8, math.ceil(perimeter / Q.rimStep))
        local c = Toward(tint, INK, Q.rimDark)
        local alpha = Q.rim[1] + Q.rim[2] * T
        for i = 1, n do
            if used >= room.dabs then break end
            local phi = 2 * pi * (i - 1 + 0.3 * rand()) / n
            local gap = Ink.Noise(seed + 3, i * 0.45) < -1 + 2 * Q.rimGap * (1 - T)
            if not gap then
                local r = Q.rimDab[1] + (Q.rimDab[2] - Q.rimDab[1]) * rand()
                -- On the edge, never more than `edge` px past it.
                local q = min(0.92 + 0.04 * Gauss(rand), 1 + (Q.edge - r) / b)
                local x, y = FromLocal(e, a * cos(phi) * q, b * sin(phi) * q)
                Disc(out, LAYER.rim, x, y, r, r, 0, c, alpha, pool)
                used = used + 1
            end
        end
    elseif used < room.dabs then
        -- A small stop: the pen's nib rested here, darker the longer.
        Disc(out, LAYER.nib, e.x, e.y, Q.nib, Q.nib, 0, Toward(tint, INK, 0.55), Q.nibAlpha[1] + Q.nibAlpha[2] * T,
            pool)
        used = used + 1
    end
    return used
end

--------------------------------------------------------------------------
-- A fight
--------------------------------------------------------------------------

-- How far apart two footprints are along the line between their middles:
-- the gap between their edges, below 0 where they overlap.
local function Gap(a, b)
    local dx, dy = b.x - a.x, b.y - a.y
    local d = sqrt(dx * dx + dy * dy)
    if d < 1e-6 then return -a.a2 end
    return d - Ink.Extent(a, dx / d, dy / d) - Ink.Extent(b, -dx / d, -dy / d)
end

-- The ground holding footprints `list` ({ e, w }: each stop's footprint and
-- its weight, its seconds of fighting): the ellipse of their spread about
-- the middle of their weight (each footprint's own spread, a semi-axis
-- being FOOT.sigmas of it, and their middles' about that middle), at
-- FOOT.sigmas, made large enough to hold every middle and STAIN.hold of
-- each footprint. One footprint is its own ground.
function Ink.Ground(list)
    if #list == 1 then
        local e = list[1].e
        return { x = e.x, y = e.y, a1 = e.a1, a2 = e.a2, theta = e.theta }
    end
    local W, mx, my = 0, 0, 0
    for _, m in ipairs(list) do
        local w = max(m.w, 1)
        W, mx, my = W + w, mx + m.e.x * w, my + m.e.y * w
    end
    mx, my = mx / W, my / W
    local sxx, syy, sxy = 0, 0, 0
    for _, m in ipairs(list) do
        local e, w = m.e, max(m.w, 1)
        local c, s = cos(e.theta), sin(e.theta)
        local u, v = (e.a1 / FOOT.sigmas) ^ 2, (e.a2 / FOOT.sigmas) ^ 2
        local dx, dy = e.x - mx, e.y - my
        sxx = sxx + w * (u * c * c + v * s * s + dx * dx)
        syy = syy + w * (u * s * s + v * c * c + dy * dy)
        sxy = sxy + w * ((u - v) * c * s + dx * dy)
    end
    sxx, syy, sxy = sxx / W, syy / W, sxy / W
    local mid, diff = (sxx + syy) / 2, sqrt(((sxx - syy) / 2) ^ 2 + sxy * sxy)
    local g = { x = mx, y = my, a1 = STAIN.sigmas * sqrt(max(mid + diff, 0.01)),
        a2 = STAIN.sigmas * sqrt(max(mid - diff, 0.01)), theta = 0.5 * atan2(2 * sxy, sxx - syy) }
    -- No longer than STAIN.aspect times its width before it is made to
    -- hold its stops: a stop off the line of the rest widens it, rather
    -- than stretching the whole stain past its span.
    g.a2 = max(g.a2, g.a1 / STAIN.aspect)
    -- Large enough to hold each stop's middle and the most of its ground:
    -- the point furthest out stretches the axis it lies out along (a stop
    -- off to one side widens the stain, it does not lengthen it), a few
    -- times over, and what is still out after that grows the whole.
    local held = {}
    for _, m in ipairs(list) do
        local e = m.e
        held[#held + 1] = { e.x, e.y }
        for k = 0, 7 do
            local phi = k * pi / 4
            local x, y = FromLocal(e, e.a1 * STAIN.hold * cos(phi), e.a2 * STAIN.hold * sin(phi))
            held[#held + 1] = { x, y }
        end
    end
    local c, s = cos(g.theta), sin(g.theta)
    for round = 1, 9 do
        local most, U, V = 1, 0, 0
        for _, p in ipairs(held) do
            local dx, dy = p[1] - g.x, p[2] - g.y
            local u, v = (dx * c + dy * s) / g.a1, (-dx * s + dy * c) / g.a2
            local r = sqrt(u * u + v * v)
            if r > most then most, U, V = r, abs(u), abs(v) end
        end
        if most <= 1 + 1e-9 then break end
        if round == 9 then
            g.a1, g.a2 = g.a1 * most, g.a2 * most
        elseif U >= V then
            g.a1 = g.a1 * most
        else
            g.a2 = g.a2 * most
        end
    end
    if g.a2 > g.a1 then g.a1, g.a2, g.theta = g.a2, g.a1, g.theta + pi / 2 end
    return g
end

-- The stain's ground drawn: its ground, grown with the fight's score F,
-- within its least, FOOT.most and STAIN.aspect.
local function Grown(g, F)
    local least = STAIN.least[1] + STAIN.least[2] * F
    local most = min(STAIN.most[1] + STAIN.most[2] * F, FOOT.most / 2)
    local a1 = Clamp(g.a1 + STAIN.bleed * F, least, most)
    local a2 = Clamp(g.a2 + STAIN.bleed * F, least, most)
    a2 = max(a2, a1 / STAIN.aspect)
    return { x = g.x, y = g.y, a1 = a1, a2 = a2, theta = g.theta }
end

-- One fight's ink: a blot over its ground (STAIN), deepening with its
-- fighting. `pool` = { e (its ground, grown), F, tint, segs, stains (the
-- footprints of its stops, { e, w }) }; `room` = { dabs }. Returns the
-- pieces used.
function Ink.Stain(out, pool, seed, room)
    local Q = STAIN
    if room.dabs <= 0 then return 0 end
    local e, F, tint = pool.e, pool.F or 0, pool.tint or Ink.TINT.fighting
    local INK = Style.INK_STRONG
    local sigma = Q.sigma
    local strength = 0.5 + 0.5 * F

    -- The bumps: a hex grid over the ground shrunk by `inset` sigmas (or
    -- its middle alone, where nothing else fits), the cores those near
    -- the middle; and the middle of each stop, where the time went.
    local points = {}
    local step = Q.spacing * sigma
    local ia1, ia2 = e.a1 - Q.inset * sigma, e.a2 - Q.inset * sigma
    local core = Q.core[1] + Q.core[2] * F
    if ia1 > 0 and ia2 > 0 then
        local rand = Pen.Random(seed * 17 + 3)
        local ox, oy = (rand() - 0.5) * step, (rand() - 0.5) * step
        local row = 0
        for v = -ia2 + oy % step, ia2, step * 0.866 do
            for u = -ia1 + ((row % 2 == 1) and step / 2 or 0) + ox % step, ia1, step do
                if (u / ia1) ^ 2 + (v / ia2) ^ 2 <= 1 then
                    local x, y = FromLocal(e, u, v)
                    -- Deeper toward the heart, fading out to its edge.
                    local heart = Clamp(1 - Ink.Reach(e, x, y) / core, 0, 1)
                    points[#points + 1] = { x = x, y = y, t = 0.4 + (strength - 0.4) * heart ^ 0.35 }
                end
            end
            row = row + 1
        end
    end
    points[#points + 1] = { x = e.x, y = e.y, t = strength }
    for _, m in ipairs(pool.stains or {}) do
        if Ink.Reach(e, m.e.x, m.e.y) <= 1 then points[#points + 1] = { x = m.e.x, y = m.e.y, t = strength } end
    end

    local reach = max(e.a1, e.a2) + 4 * sigma
    local Blot = ns.UI.InkBlot
    -- The grid at most `across` samples over the stain: a big one is
    -- coarser (it is the field that is smooth, not the grid), and quick.
    local step = max(Q.step, 2 * reach / Q.across)
    local blot = Blot and Blot.Build(points, Q.levels, { step = step, warp = Q.warp, rim = Q.rim,
        cap = min(Q.cap, room.dabs), clip = { e.x - reach, e.y - reach, e.x + reach, e.y + reach } })
    if not blot or blot.count > room.dabs or #blot.levels[1] == 0 or blot.step > Q.coarsest * step then
        -- No room for the blot (a grid so coarse it lost the stain's shape,
        -- or lost the stain): the ground once, in its rust.
        local ink = Q.ink[1]
        Disc(out, LAYER.wash, e.x, e.y, e.a1, e.a2, e.theta, Toward(tint, INK, ink[1]), ink[2] + ink[3] * F, pool)
        return 1
    end
    local used = 0
    for n, quads in ipairs(blot.levels) do
        local ink = Q.ink[n]
        local c, a = Toward(tint, INK, ink[1]), ink[2] + ink[3] * F
        local layer = n == 1 and LAYER.wash or n == 2 and LAYER.dab or LAYER.rim
        for _, q in ipairs(quads) do
            Quad(out, layer, q[1], q[2], q[3], q[4], q[5], q[6], q[7], q[8], c, a, pool)
            used = used + 1
        end
    end
    local c, a = Toward(tint, INK, Q.rimDark), Q.rimAlpha[1] + Q.rimAlpha[2] * F
    for _, q in ipairs(blot.rim) do
        Quad(out, LAYER.rim, q[1], q[2], q[3], q[4], q[5], q[6], q[7], q[8], c, a, pool)
        used = used + 1
    end
    return used
end

--------------------------------------------------------------------------
-- The sheet
--------------------------------------------------------------------------

-- `sheet` = { stops, roads } (Core/JourneyRecap's sheet: segments as
-- Journey.All gives them, roads in time order). `box` = { at(x, y) -> px,
-- py or nil, fullW, fullH, pxPerYard }. `opts`: points(road) -> its flat
-- map points, kind(stop) -> its kind, pressure (a road's own, for the
-- ladder in the checks), cap (a share of CAP, for a plate smaller than a
-- page: UI/Journey/Plate.lua). Returns the primitives in draw order (each
-- with `n`, its place as made, and `part`, "road" or "pool"), the counts
-- { quads, dots, dabs, pools, droplets, stops, roads, step, length, brisk },
-- and the pools, longest first: { seg, segs (every stop drawn as it, its
-- own first), kind, e, T, seconds, deaths, more, droplet, tint; a stain's
-- also stains, ground, combat (its stops' and roads' fighting) and roads
-- (the fought roads it took in, or nil) }.
function Ink.Build(sheet, box, opts)
    opts = opts or {}
    local out = {}
    local counts = { quads = 0, dots = 0, dabs = 0, pools = 0, droplets = 0, stops = 0, roads = 0 }
    local points = opts.points or function(seg) return seg.pts end
    local KindOf = opts.kind or DefaultKind
    local CAP = CAP
    if opts.cap and opts.cap < 1 then
        local share = max(opts.cap, 0)
        CAP = { quads = floor(CAP.quads * share), dots = floor(CAP.dots * share), dabs = floor(CAP.dabs * share),
            stops = floor(CAP.stops * share) }
    end

    -- The pools, longest first; a stop on a longer one of its kind is part
    -- of it. Whether a pool is a droplet is settled once all its time is in.
    -- A fight's stops near one another are one stain (STAIN): `ground` the
    -- ground holding them, `stains` their footprints, `combat` its seconds
    -- of fighting.
    local list = {}
    for _, seg in ipairs(sheet.stops or {}) do list[#list + 1] = seg end
    table.sort(list, function(a, b) return (a.seconds or 0) > (b.seconds or 0) end)
    local pools, of = {}, {}
    -- The ground of a stain of `stains`, if it stays within its span.
    local function Joins(stains)
        local ground = Ink.Ground(stains)
        if 2 * ground.a1 <= STAIN.span then return ground end
    end
    local function Append(a, b)
        local all = {}
        for _, m in ipairs(a) do all[#all + 1] = m end
        for _, m in ipairs(b) do all[#all + 1] = m end
        return all
    end
    for i = 1, min(#list, CAP.stops) do
        local seg = list[i]
        local x, y = box.at(seg.x, seg.y)
        if x then
            counts.stops = counts.stops + 1
            local kind = KindOf(seg) or "stayed"
            local seconds = seg.seconds or ((seg.to or 0) - (seg.from or 0))
            local deaths = seg.act and seg.act.deaths or 0
            local combat = seg.act and seg.act.combat or 0
            local e = Ink.Footprint(seg, x, y, box.fullW, box.fullH, box.pxPerYard or 0)
            local into, ground
            for _, pool in ipairs(pools) do
                if pool.kind == kind then
                    if kind == "fighting" then
                        if Gap(pool.ground, e) <= STAIN.join then
                            ground = Joins(Append(pool.stains, { { e = e, w = combat } }))
                        end
                        if ground then into = pool end
                    elseif Ink.Reach(pool.e, x, y) < POOL.merge then
                        into = pool
                    end
                    if into then break end
                end
            end
            if into then
                into.seconds, into.deaths, into.more = into.seconds + seconds, into.deaths + deaths, into.more + 1
                into.segs[#into.segs + 1] = seg
                of[seg] = into
                if ground then
                    into.stains[#into.stains + 1] = { e = e, w = combat }
                    into.ground, into.combat = ground, into.combat + combat
                end
            else
                local pool = { seg = seg, segs = { seg }, kind = kind, seconds = seconds, deaths = deaths, more = 0,
                    e = e, tint = Ink.TINT[kind] or Ink.TINT.stayed, combat = combat }
                if kind == "fighting" then
                    pool.stains = { { e = e, w = combat } }
                    pool.ground = Ink.Ground(pool.stains)
                end
                pools[#pools + 1] = pool
                of[seg] = pool
            end
        end
    end

    -- A stain takes in what lies on it: another fight's stain its own
    -- footprints come near (stops taken longest first can leave two that a
    -- shorter one between them joins), and a stop of another kind with any
    -- fighting whose middle lies on it. The pool taken in keeps its place
    -- in no list: its stops are the stain's.
    local function Take(into, pool)
        into.seconds, into.deaths = into.seconds + pool.seconds, into.deaths + pool.deaths
        into.more = into.more + 1 + pool.more
        for _, seg in ipairs(pool.segs) do
            into.segs[#into.segs + 1] = seg
            of[seg] = into
        end
        into.combat = into.combat + (pool.combat or 0)
        pool.taken = true
    end
    local merged = true
    while merged do
        merged = false
        for a = 1, #pools do
            local p = pools[a]
            if p.stains and not p.taken then
                for b = a + 1, #pools do
                    local q = pools[b]
                    if q.stains and not q.taken then
                        local near = false
                        for _, m in ipairs(q.stains) do
                            if Gap(p.ground, m.e) <= STAIN.join then near = true; break end
                        end
                        local all = near and Append(p.stains, q.stains)
                        local ground = all and Joins(all)
                        if ground then
                            Take(p, q)
                            p.stains, p.ground, merged = all, ground, true
                        end
                    end
                end
            end
        end
    end
    for _, p in ipairs(pools) do
        if p.stains and not p.taken then
            for _, q in ipairs(pools) do
                if not q.stains and not q.taken and q.combat > 0 and Gap(p.ground, q.e) <= 0 then
                    Take(p, q)
                end
            end
        end
    end
    local kept = {}
    for _, pool in ipairs(pools) do
        if not pool.taken then kept[#kept + 1] = pool end
    end
    pools = kept
    for _, pool in ipairs(pools) do
        pool.T = Ink.TimeScore(pool.seconds)
        pool.droplet = not pool.stains and pool.seconds < POOL.droplet and pool.deaths == 0
    end

    -- The roads on the sheet, and each one's pressure.
    local roads, pts = sheet.roads or {}, {}
    for i, road in ipairs(roads) do
        local flat, onSheet = points(road) or {}, {}
        for k = 1, #flat - 1, 2 do
            local x, y = box.at(flat[k], flat[k + 1])
            if x then onSheet[#onSheet + 1], onSheet[#onSheet + 2] = x, y end
        end
        pts[i] = onSheet
    end
    local pressure, brisk = Ink.Pace(roads, pts)
    if opts.pressure then
        for i = 1, #roads do pressure[i] = opts.pressure[i] or pressure[i] end
    end
    counts.brisk = brisk

    -- Match an endpoint to a recorded stay by position as well as time.
    -- Time alone can put a dark join on an unrelated road and even give
    -- the wrong place credit for a fight.
    local footprint = {}
    for _, pool in ipairs(pools) do
        footprint[pool] = pool.stains and Grown(pool.ground, Ink.FightScore(pool.combat)) or pool.e
    end
    local function Near(road, p, atStart)
        if #p < 4 or (atStart and road.cutStart) or (not atStart and road.cutEnd) then return end
        local i = atStart and 1 or #p - 1
        local x, y = p[i], p[i + 1]
        local when = atStart and road.from or road.to
        if not when then return end
        local best, gap, reach = nil, ROAD.gap, math.huge
        for _, seg in ipairs(list) do
            local pool = of[seg]
            local observed = atStart and seg.to or seg.from
            local seconds = observed and abs(when - observed)
            if pool and not pool.droplet and seconds and seconds <= gap then
                local e = footprint[pool]
                local dx, dy = x - e.x, y - e.y
                local distance = sqrt(dx * dx + dy * dy)
                local edge = distance > 0 and distance - Ink.Extent(e, dx / distance, dy / distance) or 0
                if edge <= ROAD.poolRoom and (seconds < gap or edge < reach) then
                    best, gap, reach = pool, seconds, edge
                end
            end
        end
        return best
    end

    -- A road fought on that left or reached a stain: its fighting is the
    -- stain's, not sprinkles of rust on the road. Then each stain's score,
    -- and its ground as drawn, grown with it: what the roads hand over to.
    local ends, intoStain = {}, {}
    for i, road in ipairs(roads) do
        ends[i] = { first = Near(road, pts[i], true), last = Near(road, pts[i], false) }
        local combat = road.act and road.act.combat or 0
        local stain = ends[i].first and ends[i].first.stains and ends[i].first
            or ends[i].last and ends[i].last.stains and ends[i].last
        if combat > 0 and stain then
            stain.combat = stain.combat + combat
            stain.roads = stain.roads or {}
            stain.roads[#stain.roads + 1] = road
            intoStain[i] = true
        end
    end
    for _, pool in ipairs(pools) do
        if pool.stains then
            pool.F = Ink.FightScore(pool.combat)
            pool.e = Grown(pool.ground, pool.F)
        end
    end

    -- Room for the roads: under the cap, the step grows.
    local length = 0
    for i = 1, #roads do
        local p = pts[i]
        for k = 3, #p, 2 do length = length + sqrt((p[k] - p[k - 2]) ^ 2 + (p[k + 1] - p[k - 1]) ^ 2) end
    end
    local step = ROAD.step
    while length / step * ROAD.stepRoom > CAP.quads and step < ROAD.stepMost do step = step + ROAD.stepGrow end
    counts.step, counts.length = step, length

    local weight = Ink.RoadWeight(opts.pixelsPerUnit, opts.route)
    local routeStyle = opts.route == "world" and WORLD_ROUTE or OUTING
    local pixels = Clamp(opts.pixelsPerUnit or 1, 0.5, 3)
    local paths, selected, reserved = {}, {}, 0
    -- Give the pen enough room for each selected road's entire stroke.
    -- At an extreme density choose whole recent roads. A mid-road cut
    -- reads as missing data, and a dark halo must not displace a route.
    for i = #roads, 1, -1 do
        local path = RoadPath(pts[i], step, CAP.quads)
        local need = #path.points - 1
        if need > 0 and reserved + need <= CAP.quads then
            paths[i], selected[i] = path, need
            reserved = reserved + need
        end
    end
    local function Continues(i, j)
        if not (selected[i] and selected[j]) then return false end
        local a, b = roads[i], roads[j]
        if a.to ~= b.from or not a.to or a.cutEnd or b.cutStart then return false end
        local before, after = pts[i], pts[j]
        -- The recorder's length split repeats exactly this sample and
        -- timestamp. Close-looking endpoints alone never join.
        return before[#before - 1] == after[1] and before[#before] == after[2]
    end
    local driven = {}
    for i, road in ipairs(roads) do
        local need = selected[i]
        if need then
            reserved = reserved - need
            local room = { quads = CAP.quads - counts.quads - reserved, dots = CAP.dots - counts.dots,
                weight = weight, path = paths[i], rust = not intoStain[i], route = opts.route,
                routeStyle = routeStyle, pixels = pixels,
                continuedFrom = Continues(i - 1, i), continuedTo = Continues(i, i + 1) }
            local q, d, track = Ink.Road(out, road, pts[i], pressure[i], ends[i], floor(road.from or i) % 9973, room)
            counts.quads, counts.dots = counts.quads + q, counts.dots + d
            if q > 0 then counts.roads = counts.roads + 1 end
            if q > 0 and opts.route then driven[#driven + 1] = track end
        end
    end
    if opts.route then counts.arrows = DrawDirections(out, driven, pixels, opts.cap, routeStyle) end

    -- The pools, longest first, each keeping one dab for every pool still
    -- to come: past the cap a short stay is at least its wash or its dot.
    local roadsMade = #out
    for i, pool in ipairs(pools) do
        local room = { dabs = min(pool.stains and STAIN.cap or POOL.perPool, CAP.dabs - counts.dabs - (#pools - i)) }
        if room.dabs <= 0 then break end
        local Draw = pool.stains and Ink.Stain or Ink.Pool
        counts.dabs = counts.dabs + Draw(out, pool, floor(pool.seg.from or 0) % 9973, room)
        pool.drawn = true
        if pool.droplet then counts.droplets = counts.droplets + 1 else counts.pools = counts.pools + 1 end
    end

    -- A steady draw order: by layer, then as made. Each says what made it
    -- (`part`: "road" or "pool"), for a drawing that shows the two apart (the
    -- tour's plate, UI/Windows/Intro/Tour.lua, lays the road back as the pool
    -- comes in).
    for i, prim in ipairs(out) do
        prim.n = i
        prim.part = i <= roadsMade and "road" or "pool"
    end
    table.sort(out, function(a, b)
        if a.layer ~= b.layer then return a.layer < b.layer end
        return a.n < b.n
    end)
    return out, counts, pools, pressure
end

-- What a pool of Ink.Build stands for, all its stops (and a stain's fought
-- roads) together, for its tooltip (Text.Fought for a stain, else
-- Text.Stayed, UI/Journey/Text/Tips.lua),
-- so the words need not know how the ink was merged. (9 Nov, in the client:
-- a stain of five stops told only its longest one, "6 min" of a stay and
-- "1 min" of fighting, and "4 more short stays" for the rest.) Returns
-- { place (the first stop's subzone, longest first, that has one), mapID,
-- from, to (the first start and the last end), combat (seconds fought,
-- what the stain's ink is made from), deaths, questsIn, questsOut (its
-- stops' only: a death on a road is its own cross there), levelFrom,
-- levelTo, parts (how many stops and roads), kind (the pool's ink:
-- "fighting", "questing", "resting", "stayed") and seconds (its stops'
-- time, in all: a pool that is not a fight's says it, Text.Stayed) }.
function Ink.Account(pool)
    local a = { combat = 0, deaths = 0, questsIn = 0, questsOut = 0, parts = 0, seconds = 0, kind = pool.kind }
    local function Span(seg)
        a.parts = a.parts + 1
        if seg.from and (not a.from or seg.from < a.from) then a.from = seg.from end
        if seg.to and (not a.to or seg.to > a.to) then a.to = seg.to end
        local lo, hi = seg.levelFrom or seg.levelTo, seg.levelTo or seg.levelFrom
        if lo and (not a.levelFrom or lo < a.levelFrom) then a.levelFrom = lo end
        if hi and (not a.levelTo or hi > a.levelTo) then a.levelTo = hi end
        a.combat = a.combat + (seg.act and seg.act.combat or 0)
    end
    for _, seg in ipairs(pool.segs or { pool.seg }) do
        Span(seg)
        local act = seg.act or {}
        a.deaths = a.deaths + (act.deaths or 0)
        a.questsIn, a.questsOut = a.questsIn + (act.questsIn or 0), a.questsOut + (act.questsOut or 0)
        a.seconds = a.seconds + (seg.seconds or ((seg.to or 0) - (seg.from or 0)))
        a.place = a.place or seg.subZone
        a.mapID = a.mapID or seg.mapID
    end
    for _, road in ipairs(pool.roads or {}) do Span(road) end
    return a
end
