-- A settled deposit reveals the book's existing weather coat at the place
-- it landed. Its shape and art stay registered to the underlying surface
-- while the material fades in and out.
local _, ns = ...
local Style = ns.Style
local Noise = Style.Noise
local MIN_LIFE, MAX_LIFE = 0.83, 1.15
local TRACE_FRAMES, TRACE_PATHS, TRACE_CELL = 16, 8, 64

local DEPOSITS = {
    Rain = { file = "rain", mask = "wet", interval = 0.64, life = 13, width = 30, height = 34,
        landingW = 18, landingH = 20, settle = 0.95, fade = 0.68, opacity = 0.71, limit = 24, trace = true },
    Snow = { file = "snow", mask = "powder", interval = 0.83, life = 21, width = 46, height = 38,
        landingW = 24, landingH = 24, settle = 1.35, fade = 0.55, opacity = 0.85, limit = 30, cover = true },
}

local function Smooth(x)
    x = math.max(0, math.min(1, x))
    return x * x * (3 - 2 * x)
end

-- Keep the age and position seed independently of the rendered textures.
-- A long hidden interval only needs the deposits recent enough to survive.
function Style.WeatherDeposits()
    local deposits = { Rain = {}, Snow = {} }
    local serial, current, wait = 0, nil, nil

    function deposits:Clear()
        wipe(self.Rain)
        wipe(self.Snow)
        current, wait = nil, nil
    end

    function deposits:Advance(dt, kind, intensity, strength, storm)
        if strength <= 0 then return end
        local spec = DEPOSITS[kind]
        if current ~= spec then current, wait = spec, nil end
        for name in pairs(DEPOSITS) do
            local pool = self[name]
            local aging = dt * (name == kind and 1 or 1.55)
            for i = #pool, 1, -1 do
                local spot = pool[i]
                spot.age = spot.age + (spot.storm > 0 and dt or aging)
                if spot.age >= spot.life then table.remove(pool, i) end
            end
        end
        if not spec or intensity <= 0 then return end

        local interval = spec.interval / (intensity * strength)
        if interval == math.huge then return end
        local passed = dt - (wait and wait * interval or 0.2)
        if passed < 0 then
            wait = -passed / interval
            return
        end

        local pool = self[kind]
        local count = math.floor(passed / interval) + 1
        local recent = math.min(count, math.ceil(spec.life * MAX_LIFE / interval))
        serial = serial + count - recent
        local youngest = passed % interval
        for offset = recent - 1, 0, -1 do
            serial = serial + 1
            local age = youngest + offset * interval
            local life = spec.life * (MIN_LIFE + (MAX_LIFE - MIN_LIFE) * Noise(serial * 11 + 1))
            if age < life and #pool < spec.limit then
                pool[#pool + 1] = { serial = serial, age = age, life = life, storm = storm or 0 }
            end
        end
        wait = 1 - youngest / interval
    end

    return deposits
end

function Style.JournalWeatherSpots(book, height, margin, top, art)
    local panel = book:GetParent()
    local width, depth = panel:GetWidth(), panel:GetHeight()
    local edges = book.paperEdges
    local surfaces = {
        { owner = panel, x = 0, y = 0, w = width, h = depth, u = 0, span = 1, layer = -1, prefix = "cover-" },
        { owner = book, x = margin + edges[1], y = top, w = edges[2] - edges[1], h = height,
            u = 0, span = 0.5, layer = -3, prefix = "" },
        { owner = book, x = margin + edges[2], y = top, w = edges[3] - edges[2], h = height,
            u = 0.5, span = 0.5, layer = -3, prefix = "" },
    }
    local pools = { Rain = {}, Snow = {} }
    local unavailable = {}
    local paperOutlines = {}

    for side, leaf in ipairs(book.paperStock) do
        local mask = book:CreateMaskTexture()
        local file = side == 1 and "rain-leaf-left" or "rain-leaf-right"
        local wrap = "CLAMPTOBLACKADDITIVE"
        if mask:SetTexture(art .. file .. ".tga", wrap, wrap) ~= false then
            mask:SetAllPoints(leaf)
            mask:SetSnapToPixelGrid(false)
            mask:SetTexelSnappingBias(0)
            mask:Show()
            paperOutlines[side] = mask
        else
            paperOutlines[side] = book.paperMasks[side]
        end
    end

    local function Mask(owner, spec)
        local mask = owner:CreateMaskTexture()
        local wrap = "CLAMPTOBLACKADDITIVE"
        local paths = spec.trace and mask:SetTexture(art .. "spot-wet-paths.tga", wrap, wrap) ~= false
        if not paths and mask:SetTexture(art .. "spot-" .. spec.mask .. ".tga", wrap, wrap) == false then return end
        mask:SetSnapToPixelGrid(false)
        mask:SetTexelSnappingBias(0)
        mask:Show()
        return mask, paths
    end

    local function Create(spec)
        local paperMask, absorptionPaths = Mask(book, spec)
        if not paperMask then return end
        local coverMask = spec.cover and Mask(panel, spec)
        local spot = { masks = { paperMask, coverMask }, patches = {}, absorptionPaths = absorptionPaths }
        for i, surface in ipairs(surfaces) do
            if i ~= 1 or coverMask then
                local patch = surface.owner:CreateTexture(nil, "BACKGROUND", nil, surface.layer)
                patch.loaded = patch:SetTexture(art .. surface.prefix .. "finish-" .. spec.file .. ".tga") ~= false
                patch:SetSnapToPixelGrid(false)
                patch:SetTexelSnappingBias(0)
                patch:AddMaskTexture(i == 1 and coverMask or paperMask)
                patch:Hide()
                spot.patches[i] = patch
            end
        end
        if spec.trace then
            local trace = book:CreateTexture(nil, "BACKGROUND", nil, -2)
            if trace:SetTexture(art .. "rain-traces.tga") ~= false then spot.trace = trace end
            trace:SetSnapToPixelGrid(false)
            trace:SetTexelSnappingBias(0)
            trace:Hide()
        end
        return spot
    end

    local function Landing(serial, spec)
        local seed = serial * 11
        local x = 13 + (width - 26) * ((serial * 0.754877666) % 1)
        local y = 12 + (depth - 24) * ((serial * 0.569840296) % 1)
        -- Catch occasional deposits along the binding and head of the book.
        if serial % 9 == 3 then y = (spec.cover and 17 or top + 12) + 15 * Noise(seed + 3) end
        if serial % 11 == 6 then x = margin + edges[2] + 10 * (Noise(seed + 4) - 0.5) end

        -- Nearby hits can share a reveal. Jitter the landing sites and derive
        -- them from board coordinates so painting and stowing agree exactly.
        local column = math.floor(x / spec.landingW)
        local row = math.floor(y / spec.landingH + 0.5)
        local site = column + row * math.ceil(width / spec.landingW)
        seed = site * 11
        x = (column + 0.23 + 0.54 * Noise(seed + 3)) * spec.landingW
        y = (row - 0.27 + 0.54 * Noise(seed + 4)) * spec.landingH
        local size = 0.55 + 0.87 * Noise(seed + 2)
        return { site = site, x = x, y = y, w = spec.width * size, h = spec.height * size,
            path = spec.trace and math.min(TRACE_PATHS - 1, math.floor(Noise(seed + 5) * TRACE_PATHS)) }
    end

    local function Place(spot, landing)
        spot.site = landing.site
        local x, y, w, h = landing.x, landing.y, landing.w, landing.h
        for _, mask in ipairs(spot.masks) do
            mask:ClearAllPoints()
            mask:SetPoint("CENTER", panel, "TOPLEFT", x, -y)
            mask:SetSize(w, h)
        end
        if spot.absorptionPaths then
            local v = landing.path / TRACE_PATHS
            local insetU, insetV = 0.5 / TRACE_CELL, 0.5 / (TRACE_CELL * TRACE_PATHS)
            spot.masks[1]:SetTexCoord(insetU, 1 - insetU, v + insetV, v + 1 / TRACE_PATHS - insetV)
        end
        local trace = spot.trace
        if trace then
            local side = x < margin + edges[2] and 1 or 2
            local leafMask = paperOutlines[side]
            if spot.traceMask ~= leafMask then
                if spot.traceMask then trace:RemoveMaskTexture(spot.traceMask) end
                trace:AddMaskTexture(leafMask)
                spot.traceMask = leafMask
            end
            spot.traceSide = side
            trace:SetPoint("CENTER", panel, "TOPLEFT", x, -y)
            trace:SetSize(w, h)
        end
        for i, patch in pairs(spot.patches) do
            local surface = surfaces[i]
            local left = math.max(x - w / 2, surface.x)
            local right = math.min(x + w / 2, surface.x + surface.w)
            local head = math.max(y - h / 2, surface.y)
            local foot = math.min(y + h / 2, surface.y + surface.h)
            patch.inBounds = left < right and head < foot
            if patch.inBounds then
                patch:ClearAllPoints()
                patch:SetPoint("TOPLEFT", panel, "TOPLEFT", left, -head)
                patch:SetSize(right - left, foot - head)
                patch:SetTexCoord(
                    surface.u + surface.span * (left - surface.x) / surface.w,
                    surface.u + surface.span * (right - surface.x) / surface.w,
                    (head - surface.y) / surface.h, (foot - surface.y) / surface.h)
            end
        end
    end

    local function PaintTrace(spot, landing, left, right)
        local trace = spot.trace
        if not trace then return end
        local leafVisible = (spot.traceSide == 1 and left) or (spot.traceSide == 2 and right)
        local visible = leafVisible and landing.traceAlpha > 0.003
        if visible then
            local progress = Smooth((landing.traceAge - 0.09) / (0.96 + 0.40 * landing.traceStorm))
            local frame = math.floor(progress * (TRACE_FRAMES - 1) + 0.5)
            local path = landing.path
            if spot.traceFrame ~= frame or spot.tracePath ~= path then
                local u, v = frame / TRACE_FRAMES, path / TRACE_PATHS
                local insetU, insetV = 0.5 / (TRACE_CELL * TRACE_FRAMES), 0.5 / (TRACE_CELL * TRACE_PATHS)
                trace:SetTexCoord(u + insetU, u + 1 / TRACE_FRAMES - insetU, v + insetV, v + 1 / TRACE_PATHS - insetV)
                spot.traceFrame, spot.tracePath = frame, path
            end
            trace:SetAlpha(landing.traceAlpha)
        end
        trace:SetShown(visible)
    end

    local reveals, bySite = {}, {}
    return function(deposits, strength, replaced, downpour, saturated)
        local left, right = book.paperLeft:IsShown(), book.paperRight:IsShown()
        for kind, pool in pairs(pools) do
            local spec, active = DEPOSITS[kind], deposits[kind]
            local shown = 0
            wipe(reveals)
            wipe(bySite)
            local finish = replaced[kind] or 0
            local storm = spec.trace and saturated or 0
            local revealed = strength * (1 - finish + finish * 0.46 * storm)
            -- A downpour keeps renewing thin surface traces even after
            -- absorption has reached the full soaked finish.
            local traceStrength = spec.trace and strength * (1 - finish * (1 - 0.58 * downpour)) or 0
            if revealed > 0 or traceStrength > 0 then
                for _, entry in ipairs(active) do
                    local landing = entry.landing or Landing(entry.serial, spec)
                    entry.landing = landing
                    local age, life, stormAtImpact = entry.age, entry.life, entry.storm
                    local remaining = life - age
                    local alpha = revealed * spec.opacity * Smooth(age / spec.settle)
                        * Smooth(remaining / (life * spec.fade))
                    local traceAlpha = spec.trace and traceStrength * 0.82 * Smooth(age / 0.16)
                        * (1 - Smooth((age - 0.38 - 0.13 * stormAtImpact) / (1.38 + 1.18 * stormAtImpact))) or 0
                    local reveal = bySite[landing.site]
                    if reveal then
                        reveal.alpha = math.max(reveal.alpha, alpha)
                        if traceAlpha > reveal.traceAlpha then
                            reveal.traceAlpha, reveal.traceAge, reveal.traceStorm = traceAlpha, age, stormAtImpact
                        end
                    else
                        landing.alpha = alpha
                        landing.traceAlpha, landing.traceAge, landing.traceStorm = traceAlpha, age, stormAtImpact
                        bySite[landing.site] = landing
                        reveals[#reveals + 1] = landing
                    end
                end

                for i, landing in ipairs(reveals) do
                    local spot = pool[i]
                    if not spot then
                        if unavailable[kind] then break end
                        spot = Create(spec)
                        if not spot then unavailable[kind] = true; break end
                        pool[i] = spot
                    end
                    if spot.site ~= landing.site then Place(spot, landing) end
                    -- Reveal a little less on the leather behind the index labels.
                    local coverOpacity = 0.60 + 0.40 * Smooth((landing.y - top) / 34)
                    for j, patch in pairs(spot.patches) do
                        local visible = landing.alpha > 0 and patch.loaded and patch.inBounds
                            and (j == 1 or j == 2 and left or j == 3 and right)
                        patch:SetShown(visible)
                        if visible then
                            if spec.trace and patch.stormTint ~= storm then
                                patch.stormTint = storm
                                patch:SetVertexColor(1 - .16 * storm, 1 - .17 * storm, 1 - .23 * storm)
                            end
                            patch:SetAlpha(j == 1 and landing.alpha * coverOpacity or landing.alpha)
                        end
                    end
                    PaintTrace(spot, landing, left, right)
                    shown = i
                end
            end
            for i = shown + 1, #pool do
                local spot = pool[i]
                for _, patch in pairs(spot.patches) do patch:Hide() end
                if spot.trace then spot.trace:Hide() end
            end
        end
    end, paperOutlines
end
