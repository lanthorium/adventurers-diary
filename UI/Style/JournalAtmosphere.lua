-- The journal picks up surface weather throughout the current session.
-- Only the player's immersion checkpoint survives a reload.
local addonName, ns = ...
local Style = ns.Style
local art = "Interface\\AddOns\\" .. addonName .. "\\Art\\Journal\\weather-"

local MAX_EXPOSURE, DUST_BASELINE, MIST_BASELINE = 1, 0.18, 0.34
local SOAK_DRY, SOAK_POOL, SOAK_FILM, SOAK_RUNOFF = 180, 95, 38, 9
local SWIM_CAP, SWIM_DRY = .35, 60
local IMMERSION_PREVIEW = { swim = SWIM_CAP, dive = 1 }

local SURFACES = {
    { file = "rain", weather = "Rain", gather = 8, recover = 24, diffuse = 0.26, finish = 0.84, spread = 0.25,
        pageOnly = true, gutter = { gather = 5.5, recover = 9.5, limitedByIntensity = true, layer = -1 } },
    { file = "frost", climate = "Snow", ambient = MAX_EXPOSURE, gather = 12, recover = 36,
        diffuse = 0.82, finish = 0.85, spread = 0.28 },
    { file = "snow", weather = "Snow", gather = 15, recover = 32, diffuse = 0.27, finish = 0.80, spread = 0.32,
        gutter = { gather = 11, recover = 40, layer = -1, binding = true } },
    { file = "sandstorm", weather = "Sandstorm", climate = "Sandstorm", ambient = DUST_BASELINE,
        gather = 7, recover = 27, diffuse = 0.83, finish = 0.90, spread = 0.24,
        pageOnly = true, singlePaperPass = true, gutter = { gather = 4, recover = 52, layer = -1, banks = "sand-drifts" } },
    { file = "miscellaneous", weather = "Miscellaneous", climate = "Mist", ambient = MIST_BASELINE, gather = 5, recover = 12,
        diffuse = 0.64, finish = 0.64, spread = 0.19 },
}

-- IDs from the Forever UiMap data (see UI/Map/TerrainData.lua). Only
-- unambiguous climates belong here. A micro-map can inherit its zone.
local CLIMATE = {
    [1416] = "Snow",       -- Alterac Mountains
    [1426] = "Snow",       -- Dun Morogh
    [1452] = "Snow",       -- Winterspring
    [1446] = "Sandstorm",  -- Tanaris
    [1451] = "Sandstorm",  -- Silithus
    [1431] = "Mist",       -- Duskwood
    [1435] = "Mist",       -- Swamp of Sorrows
}

local function Exposure()
    if (IsInInstance and ns.Plain((IsInInstance())) == true)
        or (IsIndoors and ns.Plain(IsIndoors()) == true) then return end

    local mapID = ns.Plain(C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player"))
    local zone = CLIMATE[mapID] or CLIMATE[ns.ZoneOf(mapID)]
    local types = Enum and Enum.WeatherType
    local info = ns.Plain(types and C_Weather and C_Weather.GetCurrentWeather and C_Weather.GetCurrentWeather())
    if type(info) ~= "table" then return zone end
    local intensity = ns.Plain(info.intensity)
    if type(intensity) ~= "number" or intensity ~= intensity then return zone end
    return zone, ns.Plain(info.type), math.max(0, math.min(1, intensity))
end

local function WaterMode()
    local swimming, submerged = false, false
    if IsSwimming then swimming = ns.Plain(IsSwimming()) end
    if IsSubmerged then submerged = ns.Plain(IsSubmerged()) end
    if submerged == true then return "dive" end
    if swimming == true then return submerged == false and "swim" or "wet" end
    if swimming == false and submerged == false then return "dry" end
end

local function Amount(value, target, seconds, response)
    if value == target then return target end
    local amount = target + (value - target) * math.exp(-seconds / response)
    if math.abs(amount - target) < 0.003 then return target end
    return amount
end

local function Ease(start, span, amount)
    local t = math.max(0, math.min(1, (amount - start) / span))
    return t * t * (3 - 2 * t)
end

local function DryingDuration(wetness)
    return SWIM_DRY + (SOAK_DRY - SWIM_DRY) * Ease(SWIM_CAP, 1 - SWIM_CAP, wetness)
end

local function NewExposure()
    local state = { surfaces = {}, deposits = Style.WeatherDeposits(), intensity = 0, strength = 0,
        downpourTarget = 0, downpourWater = 0, downpourPaper = 0, sandWind = 0, wetness = 0 }
    for i in ipairs(SURFACES) do state.surfaces[i] = { amount = 0, light = 0, target = 0, gutter = 0 } end

    function state:Advance(now)
        local elapsed = self.at and now - self.at or 0
        self.at = now
        if elapsed <= 0 then return end
        local storm = self.downpourTarget
        self.deposits:Advance(elapsed, self.weather, self.intensity, self.strength, storm)
        self.downpourWater = Amount(self.downpourWater, storm, elapsed, storm > self.downpourWater and 4.5 or 6)
        self.downpourPaper = Amount(self.downpourPaper, storm, elapsed, storm > self.downpourPaper and 10 or 24)
        local wind = self.weather == "Sandstorm" and self.intensity or 0
        self.sandWind = Amount(self.sandWind, wind, elapsed, .95)
        for i, spec in ipairs(SURFACES) do
            local surface = self.surfaces[i]
            local building = surface.target > surface.amount
            local response = building and spec.gather or spec.recover
            local exposureTime = building and elapsed * (surface.rate or 1) or elapsed
            surface.amount = Amount(surface.amount, surface.target, exposureTime, response)
            local lightTarget = surface.lightTarget or surface.target
            local lightResponse = lightTarget > surface.light and 1.8 or 4.5
            surface.light = Amount(surface.light, lightTarget, elapsed, lightResponse)
            if spec.gutter then
                local gutterTarget = spec.gutter.limitedByIntensity and lightTarget or surface.target
                local collecting = gutterTarget > surface.gutter
                local gutterTime = collecting and elapsed * (surface.rate or 1) or elapsed
                local gutterResponse = collecting and spec.gutter.gather or spec.gutter.recover
                surface.gutter = Amount(surface.gutter, gutterTarget, gutterTime, gutterResponse)
            end
        end
    end

    function state:SetStrength(strength)
        if strength == 0 and self.strength > 0 then self.deposits:Clear() end
        self.strength = strength
    end

    function state:SetDownpour(target)
        if target > 0 then
            self.downpourStopped = nil
        elseif self.downpourTarget > 0 then
            self.downpourStopped = self.at
        end
        self.downpourTarget = target
    end

    function state:DryingAge()
        if self.inWater then return 0 end
        return self.soakExit and math.max(0, self.at - self.soakExit) or math.huge
    end

    function state:VisibleWetness()
        if self.waterChange then
            return self.waterFrom + (self.wetness - self.waterFrom) * Ease(0, .35, self.at - self.waterChange)
        end
        return self.wetness
    end

    function state:ObserveWater(mode)
        local elapsed = mode == self.waterSample and self.waterAt and self.at - self.waterAt or 0
        self.waterSample, self.waterAt = mode, self.at
        if not mode then return end
        if mode == "dry" then
            if not self.inWater then return end
            self.inWater, self.soakExit = nil, self.at
            return true
        end

        if not self.inWater then
            local dry = Ease(0, DryingDuration(self.wetness), self:DryingAge())
            self.wetness = self.wetness * (1 - dry)
            self.inWater, self.soakExit, self.waterChange = true, nil, nil
        end
        -- Only matching, recent observations establish an interval in water.
        -- In particular, a loading gap awards no underwater exposure.
        if elapsed < 0 or elapsed > 2.5 then elapsed = 0 end
        local wetness = self.wetness
        if mode == "dive" then
            wetness = math.min(1, math.max(wetness, .46) + .13 * elapsed)
        elseif mode == "swim" then
            wetness = math.max(wetness, math.min(SWIM_CAP, math.max(.10, wetness) + .055 * elapsed))
        end
        if wetness ~= self.wetness then
            self.waterFrom, self.waterChange = self:VisibleWetness(), self.at
            self.wetness = wetness
        end
    end

    return state
end

local function Strength()
    local _, painted = Style.JournalPaper("Left")
    return painted and math.min(1, Style.GrainStrength()) or 0
end

local live = NewExposure()
local inWorld, ticker = false, nil

local function SaveImmersion()
    local age = live:DryingAge()
    local checkpoint
    if live.wetness > 0 and age < DryingDuration(live.wetness) then
        checkpoint = { wetness = live.wetness, exited = ns.Now() - age }
    end
    ns.SaveDiaryImmersion(checkpoint)
end

local function ObserveLive()
    live:Advance(GetTime())
    live:SetStrength(Strength())
    if not inWorld then return end
    if live:ObserveWater(WaterMode()) then SaveImmersion() end
    local climate, weather, intensity = Exposure()
    local types = Enum and Enum.WeatherType
    live.weather, live.intensity = nil, 0
    for i, spec in ipairs(SURFACES) do
        local ambient = spec.climate and climate == spec.climate and spec.ambient or 0
        local active = spec.weather and types and weather ~= nil and weather == types[spec.weather] and intensity or 0
        local surface = live.surfaces[i]
        surface.target = active > 0 and MAX_EXPOSURE or ambient
        surface.lightTarget = ambient + (MAX_EXPOSURE - ambient) * active
        surface.rate = active > 0 and surface.lightTarget or 1
        if active > 0 then live.weather, live.intensity = spec.weather, active end
    end
    live:SetDownpour(live.weather == "Rain" and Ease(0.65, 0.29, live.intensity) or 0)
end

-- These observations are independent of the lazily built journal. The ticker
-- also catches shelter or intensity changes that do not emit a weather event.
ns.On("PLAYER_LOGIN", function()
    local checkpoint = ns.DiaryImmersion()
    if type(checkpoint) == "table" then
        local wetness, exited = checkpoint.wetness, checkpoint.exited
        local now = ns.Now()
        if type(wetness) == "number" and wetness > 0 and wetness <= 1
            and type(exited) == "number" and exited > 0 and exited <= now and now - exited < DryingDuration(wetness) then
            live.wetness, live.soakExit = wetness, GetTime() - (now - exited)
        else
            ns.SaveDiaryImmersion(nil)
        end
    elseif checkpoint ~= nil then
        ns.SaveDiaryImmersion(nil)
    end
    if not ticker and C_Timer and C_Timer.NewTicker then ticker = C_Timer.NewTicker(1, ObserveLive) end
end)
ns.On("PLAYER_LOGOUT", function()
    live:Advance(GetTime())
    SaveImmersion()
end)
ns.On("PLAYER_ENTERING_WORLD", function()
    inWorld = true
    ObserveLive()
end)
ns.On("PLAYER_LEAVING_WORLD", function()
    inWorld = false
    live:Advance(GetTime())
    live.waterSample, live.waterAt = nil, nil
    live.weather, live.intensity = nil, 0
    live:SetDownpour(0)
    for _, surface in ipairs(live.surfaces) do surface.target, surface.lightTarget = 0, 0 end
end)
for _, event in ipairs({ "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "SD_PAPER_CHANGED" }) do
    ns.On(event, ObserveLive)
end
if C_Weather and (not C_EventUtils or not C_EventUtils.IsEventValid or C_EventUtils.IsEventValid("WEATHER_CHANGED")) then
    ns.On("WEATHER_CHANGED", ObserveLive)
end

local function Opacity(texture, alpha)
    local previous = texture.weatherAlpha
    if previous == alpha then return end
    texture.weatherAlpha = alpha
    texture:SetAlpha(alpha)
    if previous == nil or (previous > 0) ~= (alpha > 0) then texture:SetShown(alpha > 0) end
end

-- The two owners sample the same mask in panel coordinates. The leather
-- and both leaves stay in their own draw layers, with the surface art fixed.
local function Mask(owner, panel, file, stage)
    local mask = owner:CreateMaskTexture()
    local wrap = "CLAMPTOBLACKADDITIVE"
    if mask:SetTexture(art .. "reveal-stages-" .. file .. ".tga", wrap, wrap) == false then return end
    mask:SetAllPoints(panel)
    local left = (stage - 1) / 2
    -- Stay within each 256-pixel cell of the two-stage atlas.
    mask:SetTexCoord(left + 0.5 / 512, left + 0.5 - 0.5 / 512, 0.5 / 256, 1 - 0.5 / 256)
    if mask.SetSnapToPixelGrid then
        mask:SetSnapToPixelGrid(false)
        mask:SetTexelSnappingBias(0)
    end
    mask:Show()
    return mask
end

local function Coat(owner, anchor, file, layer, u)
    local texture = owner:CreateTexture(nil, "BACKGROUND", nil, layer)
    texture:SetAllPoints(anchor)
    local loaded = texture:SetTexture(art .. file .. ".tga") ~= false
    if u then texture:SetTexCoord(u, u + 0.5, 0, 1) end
    Opacity(texture, 0)
    return texture, loaded
end

local function Gutter(book, file, layer)
    local edges = book.paperEdges
    local spine = edges[2]
    -- Each stage has 32 source texels on each side of the fold. Match the
    -- transfer from the 512-texel leaf atlas, including the unequal widths.
    local left = spine - (spine - edges[1]) * (32 / 512)
    local right = spine + (edges[3] - spine) * (32 / 512)
    local stages = {}
    for stage = 1, 2 do
        local u = (stage - 1) * 0.5
        local strips = {}
        for side = 1, 2 do
            local strip = book:CreateTexture(nil, "BACKGROUND", nil, layer)
            local loaded = strip:SetTexture(art .. "gutter-" .. file .. ".tga") ~= false
            strip:SetPoint("TOPLEFT", book, "TOPLEFT", side == 1 and left or spine, 0)
            strip:SetPoint("BOTTOMRIGHT", book, "BOTTOMLEFT", side == 1 and spine or right, 0)
            strip:SetTexCoord(u, u + 0.25, 0, 1)
            -- The gutter atlas already carries its feathered paper cutout.
            strip:SetSnapToPixelGrid(false)
            strip:SetTexelSnappingBias(0)
            Opacity(strip, 0)
            if loaded then strips[side] = strip end
            u = u + 0.25
        end
        stages[stage] = strips
    end
    return stages
end

local function BindingSnow(book, layer)
    local edges = book.paperEdges
    -- One soft strip crosses the spine. It sits on the thread and so does
    -- not use the per-leaf masks that clip paper-bound deposits at the fold.
    local width = (edges[3] - edges[1]) * (32 / 512)
    local stages = {}
    for stage = 1, 2 do
        local cap = book:CreateTexture(nil, "BACKGROUND", nil, layer)
        local loaded = cap:SetTexture(art .. "gutter-snow.tga") ~= false
        cap:SetPoint("TOP", book, "TOPLEFT", edges[2], 0)
        cap:SetPoint("BOTTOM", book, "BOTTOMLEFT", edges[2], 0)
        cap:SetWidth(width)
        local u = (stage - 1) * 0.5
        cap:SetTexCoord(u + 0.5 / 128, u + 0.5 - 0.5 / 128, 0.5 / 512, 1 - 0.5 / 512)
        cap:SetSnapToPixelGrid(false)
        cap:SetTexelSnappingBias(0)
        Opacity(cap, 0)
        stages[stage] = { binding = loaded and cap or nil }
    end
    return stages
end

-- Atlas order from bake_diary_downpour.py. Head and foot are fractions
-- of the leaf, followed by mask length, repeat time, phase and peak opacity.
-- Only the marked tracks also carry the brief trickle after a dive.
local RUNOFF_TRACKS = {
    { .03, .56,  .22, 4.4, .13, .84, true },
    { .59, .82,  .16, 3.9, .62, .72 },
    { .22, .985, .29, 5.6, .37, .91 },
    { .04, .26,  .15, 3.6, .46, .72 },
    { .07, .42,  .20, 4.7, .81, .79, true },
    { .04, .989, .30, 6.0, .02, .93 },
}

local function Runoff(book, height)
    local tracks, edges = {}, book.paperEdges
    local wrap = "CLAMPTOBLACKADDITIVE"
    for index, spec in ipairs(RUNOFF_TRACKS) do
        local side = math.floor((index - 1) / 3) + 1
        local leaf = book.paperStock[side]
        local mask = book:CreateMaskTexture()
        local hasMask = mask:SetTexture(art .. "downpour-wave.tga", wrap, wrap) ~= false
        if hasMask then
            mask:SetSize(edges[side + 1] - edges[side], spec[3] * height)
            mask:SetSnapToPixelGrid(false)
            mask:SetTexelSnappingBias(0)
            mask:Show()
            local ribbon, loaded = Coat(book, leaf, "downpour-runoff", -1)
            if loaded then
                local u, v = ((index - 1) % 4) / 4, math.floor((index - 1) / 4) / 2
                ribbon:SetTexCoord(u + .5 / 1024, u + .25 - .5 / 1024, v + .5 / 1024, v + .5 - .5 / 1024)
                -- The path cells already carry the full leaf cutout.
                ribbon:AddMaskTexture(mask)
                tracks[#tracks + 1] = { leaf = leaf, side = side, ribbon = ribbon, mask = mask, spec = spec }
            end
        end
    end

    return function(exposure, flow, left, right, drainAge, draining)
        local now, stopped = exposure.at, exposure.downpourStopped
        for _, track in ipairs(tracks) do
            local head, foot, length, period, phaseOffset, peak, afterDive = unpack(track.spec)
            local visible = track.side == 1 and left or track.side == 2 and right
            local alpha, phase = 0, 0
            if flow > 0 and visible then
                phase = (now / period + phaseOffset) % 1
                -- Freeze the entrance at the instant the rain weakens. The
                -- in-flight waves finish their travel and the next ones stay dry.
                local entrance = stopped and phase - (now - stopped) / period or phase
                alpha = flow * peak * Ease(0, .20, entrance) * (1 - Ease(.51, .44, phase))
            end
            if afterDive and draining > 0 and visible then
                -- A dive sends a pair of quieter ribbons down once.
                local pass = (drainAge - phaseOffset * 3) / period
                local spill = draining * peak * .48 * Ease(0, .11, pass) * (1 - Ease(.69, .17, pass))
                if spill > alpha then alpha, phase = spill, pass end
            end
            if alpha > .003 then
                local travel = math.min(1, phase / .88) ^ 1.28
                local crest = head + (foot - head) * travel
                track.mask:SetPoint("TOPLEFT", track.leaf, "TOPLEFT", 0, -(crest - .76 * length) * height)
            else
                alpha = 0
            end
            Opacity(track.ribbon, alpha)
        end
    end
end

local function Downpour(book, panel, height)
    local paintRunoff = Runoff(book, height)
    local cover, loaded = Coat(panel, panel, "downpour-cover", -2)
    local paper, water = {}, {}
    for side, leaf in ipairs(book.paperStock) do
        local u = (side - 1) / 2
        local soaked, paperReady = Coat(book, leaf, "downpour-paper", -3, u)
        local running, waterReady = Coat(book, leaf, "downpour-water", -2, u)
        if paperReady then paper[side] = soaked end
        -- Both still plates include the cutout. An atlas-cropped mask on
        -- the separate leaf texture can clip the plate at its midpoint.
        if waterReady then water[side] = running end
    end
    return function(exposure, strength, left, right, soak, freeWater, age, draining)
        local flow = exposure.downpourWater * strength * (1 - freeWater)
        if loaded then Opacity(cover, flow * 0.90) end
        for side = 1, 2 do
            local visible = (side == 1 and left) or (side == 2 and right)
            if paper[side] then Opacity(paper[side], visible and exposure.downpourPaper * (1 - soak) * strength * 0.92 or 0) end
            if water[side] then Opacity(water[side], visible and flow * 0.92 or 0) end
        end
        paintRunoff(exposure, flow, left, right, age, draining)
    end
end

local function Soaking(book, panel)
    local cover, coverLoaded = Coat(panel, panel, "soaked-cover", -2)
    local layers = {}
    local parts = { { "paper", -4 }, { "drying", -4, 0 }, { "drying", -4, .5 }, { "pools", -2 }, { "film", -1 } }
    for _, spec in ipairs(parts) do
        local regions = {}
        for side, leaf in ipairs(book.paperStock) do
            local u, v = (side - 1) / 2, spec[3]
            local layer, loaded = Coat(book, leaf, "soaked-" .. spec[1], spec[2])
            if loaded then
                -- The leaf outline and drying stages are baked into the
                -- plates. Another cropped mask can cut each leaf into blocks.
                local top, bottom = v or 0, v and v + .5 or 1
                local insetU, insetV = .5 / 1024, .5 / (v and 1024 or 512)
                layer:SetTexCoord(u + insetU, u + .5 - insetU, top + insetV, bottom - insetV)
                layer:SetSnapToPixelGrid(false)
                layer:SetTexelSnappingBias(0)
                regions[side] = layer
            end
        end
        layers[#layers + 1] = regions
    end
    local opacity = {}
    return function(field, margins, fold, pools, film, left, right)
        if coverLoaded then Opacity(cover, math.max(pools, fold * .81)) end
        opacity[1], opacity[2], opacity[3], opacity[4], opacity[5] = field, margins, fold, pools, film
        for index, regions in ipairs(layers) do
            local alpha = opacity[index]
            if regions[1] then Opacity(regions[1], left and alpha or 0) end
            if regions[2] then Opacity(regions[2], right and alpha or 0) end
        end
    end
end

-- Stitch centers are measured in the stock atlas. Cover anchors are measured
-- from the lower lip so they work on every faction and level backing board.
local BINDING_BEADS = {
    { .173, -5, 15, 2.8, 1 }, { .468, 2, 12, 4.7, 2 }, { .762, -4, 17, 6.1, 3 },
}
local COVER_BEADS = {
    { .13, 16, 3.2, 2 }, { .45, 21, 5.1, 3 }, { .82, 15, 6.7, 1 },
}

local function HangingWater(book, panel, height)
    local beads = {}
    local function SelectBeadCell(texture, u, v)
        texture:SetTexCoord(u + .5 / 256, u + .25 - .5 / 256, v + .5 / 128, v + .5 - .5 / 128)
    end
    local function Bead(owner, edge, x, y, size, release, cell)
        local texture = owner:CreateTexture(nil, "BACKGROUND", nil, 0)
        Opacity(texture, 0)
        if texture:SetTexture(art .. "soaked-beads.tga") ~= false then
            local u = (cell - 1) * .25
            SelectBeadCell(texture, u, 0)
            texture:SetSize(size, size * 1.17)
            texture:SetPoint("TOP", owner, edge, x, y)
            texture:SetSnapToPixelGrid(false)
            texture:SetTexelSnappingBias(0)
            beads[#beads + 1] = { texture = texture, owner = owner, edge = edge, x = x, y = y,
                release = release, travel = size * .63, u = u, fall = 0, detached = false }
        end
    end
    for _, spec in ipairs(BINDING_BEADS) do
        local row, shift, size, release, cell = unpack(spec)
        Bead(book, "TOPLEFT", book.paperEdges[2] + shift, -row * height - 5, size, release, cell)
    end
    local width = panel:GetWidth()
    for _, spec in ipairs(COVER_BEADS) do
        local x, size, release, cell = unpack(spec)
        Bead(panel, "BOTTOMLEFT", x * width, size * .19 + 3, size, release, cell)
    end
    return function(age, draining, fullSpread)
        for _, bead in ipairs(beads) do
            local alpha = 0
            if draining > 0 and (bead.owner == panel or fullSpread) then
                local gathering = Ease(0, bead.release * .67, age)
                local release = age - bead.release
                local fall = math.max(0, math.min(1, release / .46)) ^ 2
                local detached = release > 0
                if detached ~= bead.detached then
                    bead.detached = detached
                    SelectBeadCell(bead.texture, bead.u, detached and .5 or 0)
                end
                if fall ~= bead.fall then
                    bead.fall = fall
                    bead.texture:SetPoint("TOP", bead.owner, bead.edge, bead.x, bead.y - bead.travel * fall)
                end
                alpha = draining * (.25 + .75 * gathering) * (1 - Ease(.08, .38, release))
            end
            Opacity(bead.texture, alpha)
        end
    end
end

-- Panel-space positions and dimensions, drift ranges, rate, phase and peak
-- opacity. All of the patches have feathered alpha in their own atlas cells.
local FOG_WISPS = {
    { .47, .035, .92, .105, .061, .017, .34,  .7, .27 },
    { .85, .112, .47, .140, .058, .023, .29, 2.3, .35 },
    { .08, .38,  .34, .145, .045, .036, .41, 4.0, .30 },
    { .89, .59,  .43, .180, .047, .030, .32, 1.2, .36 },
    { .19, .92,  .58, .188, .080, .033, .26, 3.4, .40 },
    { .77, .87,  .62, .204, .079, .037, .31, 5.3, .41 },
}

local function Fog(book, panel)
    local layers = {}
    local width, height = panel:GetWidth(), panel:GetHeight()
    local guard = book:CreateMaskTexture()
    local wrap = "CLAMPTOBLACKADDITIVE"
    if guard:SetTexture(art .. "fog-guard.tga", wrap, wrap) == false then return function() end end
    -- Fade at the perimeter, with room for a small, soft overhang.
    guard:SetPoint("TOPLEFT", panel, "TOPLEFT", -10, 10)
    guard:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 10, -10)
    guard:SetSnapToPixelGrid(false)
    guard:SetTexelSnappingBias(0)
    guard:Show()
    for index, spec in ipairs(FOG_WISPS) do
        local x, y, w, h, dx, dy, rate, phase, peak = unpack(spec)
        -- The leaves and backing are already painted. Text and page
        -- controls live above this book-background sublayer.
        local wisp = book:CreateTexture(nil, "BACKGROUND", nil, 1)
        Opacity(wisp, 0)
        if wisp:SetTexture(art .. "fog-wisps.tga") ~= false then
            local u, v = ((index - 1) % 2) / 2, (math.floor((index - 1) / 2) % 2) / 2
            wisp:SetTexCoord(u + .5 / 1024, u + .5 - .5 / 1024, v + .5 / 512, v + .5 - .5 / 512)
            wisp:SetSize(w * width, h * height)
            wisp:SetPoint("CENTER", panel, "TOPLEFT", x * width, -y * height)
            wisp:AddMaskTexture(guard)
            wisp:SetSnapToPixelGrid(false)
            wisp:SetTexelSnappingBias(0)
            layers[#layers + 1] = { wisp, x, y, dx, dy, rate, phase, peak }
        end
    end
    return function(amount, now)
        for _, layer in ipairs(layers) do
            local wisp, x, y, dx, dy, rate, phase, peak = unpack(layer)
            local t = now * rate + phase
            local pulse = Ease(-.70, 1.58, math.sin(t * .81 + phase))
            local alpha = amount * peak * pulse
            if alpha > 0.002 then
                local across = (x + dx * math.sin(t)) * width
                local down = (y + dy * math.cos(t * .72 + phase)) * height
                wisp:SetPoint("CENTER", panel, "TOPLEFT", across, -down)
                Opacity(wisp, alpha)
            else
                Opacity(wisp, 0)
            end
        end
    end
end

-- Starting height, rise, width, height, travel time, phase and opacity.
-- Three overlapping passes drift across the spread with the same wind.
local SAND_GUSTS = {
    { .39, .16, .40, .106, 7.7, .07, .58 },
    { .70, .20, .33, .090, 6.1, .52, .66 },
    { .92, .17, .46, .121, 8.6, .35, .58 },
}

local function SandGusts(book, height, outlines)
    local edges = book.paperEdges
    local width = edges[3] - edges[1]
    local gusts = {}
    for index, spec in ipairs(SAND_GUSTS) do
        local track = { spec = spec, radius = width * spec[3] / 2 }
        for side, outline in ipairs(outlines) do
            local texture = book:CreateTexture(nil, "BACKGROUND", nil, 1)
            Opacity(texture, 0)
            if texture:SetTexture(art .. "sand-gusts.tga") ~= false then
                local u, v = ((index - 1) % 2) / 2, math.floor((index - 1) / 2) / 2
                texture:SetTexCoord(u + .5 / 512, u + .5 - .5 / 512, v + .5 / 256, v + .5 - .5 / 256)
                texture:SetSize(track.radius * 2, height * spec[4])
                texture:AddMaskTexture(outline)
                texture:SetSnapToPixelGrid(false)
                texture:SetTexelSnappingBias(0)
                track[side] = texture
            end
        end
        gusts[#gusts + 1] = track
    end

    local moving
    return function(wind, now, left, right)
        local showing = wind > .004 and (left or right)
        if not showing and not moving then return end
        moving = showing
        for _, track in ipairs(gusts) do
            local start, rise, _, _, duration, offset, peak = unpack(track.spec)
            local phase = (now / duration + offset) % 1
            local x = edges[1] - track.radius + phase * (width + 2 * track.radius)
            local y = height * (start - rise * phase + .016 * math.sin(phase * 2 * math.pi + offset))
            local opacity = wind * peak * Ease(.03, .15, phase) * (1 - Ease(.79, .19, phase))
            for side = 1, 2 do
                local texture = track[side]
                if texture then
                    local visible = showing and (side == 1 and left or side == 2 and right)
                        and x + track.radius > edges[side] and x - track.radius < edges[side + 1]
                    local alpha = visible and opacity > .003 and opacity or 0
                    if alpha > 0 then texture:SetPoint("CENTER", book, "TOPLEFT", x, -y) end
                    Opacity(texture, alpha)
                end
            end
        end
    end
end

function Style.JournalAtmosphere(book, height, margin, top)
    local panel = book:GetParent()
    local driver = CreateFrame("Frame", nil, book)
    local paintDeposits, outlines = Style.JournalWeatherSpots(book, height, margin, top, art)
    local paintDownpour = Downpour(book, panel, height)
    local paintSoaking = Soaking(book, panel)
    local paintHanging = HangingWater(book, panel, height)
    local paintFog = Fog(book, panel)
    local paintSand = SandGusts(book, height, outlines)
    local surfaces, coats, previewEffects, replaced = {}, {}, {}, {}
    local snowTabs = {}
    local preview, previewMode, paintMap
    local previewSpeed, previewRealAt = 1, nil
    local opened, sincePaint
    local strength = Strength()

    -- The preview's clock drives both accumulation and animated movement.
    -- Keep its rate independent of the live exposure's wall clock.
    local function AdvancePreview(now)
        local elapsed = now - previewRealAt
        if elapsed <= 0 then return end
        previewRealAt = now
        preview:Advance(preview.at + elapsed * previewSpeed)
    end

    for i, spec in ipairs(SURFACES) do
        coats[i], surfaces[i], previewEffects[spec.file] = { file = spec.file, 0, 0, 0 }, {}, i
        for index = 1, 3 do
            local stage, ready = {}, true
            if not spec.pageOnly then stage.backing, ready = Coat(panel, panel, "cover-finish-" .. spec.file, -2) end
            local paperMask
            if index < 3 and not spec.singlePaperPass then
                paperMask = Mask(book, panel, spec.file, index)
                ready = ready and paperMask
                if stage.backing then
                    local boardMask = Mask(panel, panel, spec.file, index)
                    if boardMask then stage.backing:AddMaskTexture(boardMask) end
                    ready = ready and boardMask
                end
            end
            if not spec.singlePaperPass or index == 3 then
                for side, leaf in ipairs(book.paperStock) do
                    local layer, loaded = Coat(book, leaf, "finish-" .. spec.file, -4, (side - 1) / 2)
                    if paperMask then layer:AddMaskTexture(paperMask) end
                    stage[side] = layer
                    ready = ready and loaded
                end
            end
            stage.ready = ready
            surfaces[i][index] = stage
        end
        if spec.gutter then
            local layer = spec.gutter.layer or -3
            surfaces[i].gutter = spec.gutter.binding and BindingSnow(book, layer) or Gutter(book, spec.file, layer)
            if spec.gutter.banks then
                local banks = {}
                for side, leaf in ipairs(book.paperStock) do
                    local deposit, loaded = Coat(book, leaf, spec.gutter.banks, -2, (side - 1) / 2)
                    if loaded then banks[side] = deposit end
                end
                surfaces[i].banks = banks
            end
        end
    end

    local function Paint()
        local exposure = preview or live
        local left, right = book.paperLeft:IsShown(), book.paperRight:IsShown()
        local age = exposure:DryingAge()
        local wetness = exposure:VisibleWetness()
        local duration = DryingDuration(exposure.wetness)
        local progress = age / duration
        local soaked = wetness * (1 - Ease(0, 1, progress))
        local saturation = Ease(SWIM_CAP, 1 - SWIM_CAP, wetness)
        local pools = wetness * (.55 + .45 * saturation) * (1 - Ease(0, SOAK_POOL / SOAK_DRY, progress))
        local film = wetness * (.64 + .36 * saturation) * (1 - Ease(0, SOAK_FILM / SOAK_DRY, progress))
        -- Even a surface swim dampens the exposed fibers. Partial exposure
        -- retains more of its moisture at the margins and in the fold.
        local field = wetness * (.70 + .30 * saturation) * (1 - Ease(0, .68 - .16 * saturation, progress))
        local margins = wetness * (1.42 - .42 * saturation) * (1 - Ease(.09, .73, progress))
        local fold = soaked * (1.30 - .30 * saturation)
        local draining = not exposure.inWater and age < SOAK_RUNOFF and strength * Ease(.43, .57, wetness) or 0
        local total = 0
        for i, spec in ipairs(SURFACES) do
            local material, layers, coat = exposure.surfaces[i], surfaces[i], coats[i]
            -- New areas fade in using distinct, fixed masks. During recovery
            -- the early masks leave the pigment that clings to seams and folds.
            local finish = layers[3].ready and Ease(0.52, 0.44, material.amount) or 0
            local spread = layers[2].ready and Ease(spec.spread, 0.42, material.amount) or 0
            local partial = spec.diffuse * math.max(material.amount, material.light * 0.52) * (1 - finish)
            local rainBlend = spec.weather == "Rain" and (1 - soaked) or 1
            coat[1] = layers[1].ready and partial * (1 - spread) * rainBlend or 0
            coat[2] = partial * spread * rainBlend
            coat[3] = spec.finish * finish * rainBlend
            total = total + coat[1] + coat[2] + coat[3]
            if spec.weather then replaced[spec.weather] = finish end
        end

        -- Incoming and receding materials share one opacity budget.
        local scale = strength / math.max(1, total / 0.94)
        for i, layers in ipairs(surfaces) do
            local coat, spec = coats[i], SURFACES[i]
            for index, stage in ipairs(layers) do
                local alpha = coat[index] * scale
                if stage.backing then Opacity(stage.backing, alpha) end
                if stage[1] then
                    -- Sand's settled details supply the spatial buildup. A
                    -- single pre-cut film keeps the leaf free of mask seams.
                    if spec.singlePaperPass then alpha = (coat[1] + coat[2] + coat[3]) * scale end
                    Opacity(stage[1], left and alpha or 0)
                    Opacity(stage[2], right and alpha or 0)
                end
            end
            if layers.gutter then
                -- The fold deposits gather and release independently of the page and
                -- its whole-book opacity budget. Both stages stay in place.
                local amount = exposure.surfaces[i].gutter
                local spread = Ease(0.40, 0.45, amount)
                local opacity = amount * strength * 0.90
                if spec.weather == "Rain" then opacity = opacity * (1 - pools) end
                for index, strips in ipairs(layers.gutter) do
                    local alpha = opacity * (index == 1 and 1 - spread or spread)
                    if strips[1] then Opacity(strips[1], left and alpha or 0) end
                    if strips[2] then Opacity(strips[2], right and alpha or 0) end
                    if strips.binding then Opacity(strips.binding, left and right and alpha or 0) end
                end
                if layers.banks then
                    local alpha = Ease(0.47, 0.52, amount) * strength * 0.94
                    if layers.banks[1] then Opacity(layers.banks[1], left and alpha or 0) end
                    if layers.banks[2] then Opacity(layers.banks[2], right and alpha or 0) end
                end
            end
        end

        local snow = exposure.surfaces[previewEffects.snow].amount
        local capAlpha = strength * 0.93 * Ease(0.04, 0.88, snow)
        for _, cap in ipairs(snowTabs) do Opacity(cap, capAlpha) end
        paintDownpour(exposure, strength, left, right, soaked, math.max(film, pools * .44), age, draining)
        paintSoaking(field * strength * .96, margins * strength * .74, fold * strength * .79,
            pools * strength * .92, film * strength * .94, left, right)
        paintHanging(age, draining, left and right)
        paintDeposits(exposure.deposits, strength, replaced, exposure.downpourWater, exposure.downpourPaper)
        paintSand(exposure.sandWind * strength, exposure.at, left, right)
        local haze = exposure.surfaces[previewEffects.miscellaneous]
        paintFog(haze.light * strength, exposure.at)
        if paintMap then paintMap(coats, scale) end
    end

    function driver:SetMapPainter(paint) paintMap = paint end

    function driver:RegisterSnowTab(tab, index)
        local cap = panel:CreateTexture(nil, "BACKGROUND", nil, -1)
        cap:SetPoint("TOPLEFT", tab, "TOPLEFT", 1, 4)
        cap:SetPoint("TOPRIGHT", tab, "TOPRIGHT", -1, 4)
        cap:SetHeight(14)
        local cell = (index - 1) % 6
        local u, v = (cell % 4) / 4, math.floor(cell / 4) / 2
        cap:SetTexCoord(u + 0.5 / 1024, u + 0.25 - 0.5 / 1024, v + 0.5 / 64, v + 0.5 - 0.5 / 64)
        cap:SetSnapToPixelGrid(false)
        cap:SetTexelSnappingBias(0)
        Opacity(cap, 0)
        if cap:SetTexture(art .. "snow-tabs.tga") ~= false then snowTabs[#snowTabs + 1] = cap end
    end

    function driver:Preview() return previewMode or "live" end
    function driver:CanPreview() return strength > 0 end
    function driver:PreviewSpeed() return previewSpeed end

    function driver:SetPreviewSpeed(speed)
        if speed == previewSpeed then return end
        if preview then
            AdvancePreview(GetTime())
            Paint()
        end
        previewSpeed = speed
    end

    function driver:SetPreview(choice)
        if not opened then return end
        local now = GetTime()
        local index = previewEffects[choice == "downpour" and "rain" or choice]
        if choice == "live" and preview then
            preview, previewMode = nil, nil
            ObserveLive()
        elseif choice == "fade" and preview then
            AdvancePreview(now)
            previewMode = choice
            preview.weather, preview.intensity = nil, 0
            preview:SetDownpour(0)
            for _, surface in ipairs(preview.surfaces) do surface.target = 0 end
        elseif (index or IMMERSION_PREVIEW[choice]) and self:CanPreview() then
            preview, previewMode = NewExposure(), choice
            previewRealAt = now
            preview:Advance(now)
            preview:SetStrength(strength)
            if IMMERSION_PREVIEW[choice] then
                preview.wetness, preview.soakExit = IMMERSION_PREVIEW[choice], now
            else
                local spec = SURFACES[index]
                preview.weather, preview.intensity = spec.weather, spec.weather and 1 or 0
                preview.surfaces[index].target = MAX_EXPOSURE
                if choice == "downpour" then preview:SetDownpour(MAX_EXPOSURE) end
            end
        else
            return
        end
        Paint()
    end

    function driver:ApplyGrain()
        strength = Strength()
        if preview then
            AdvancePreview(GetTime())
            preview:SetStrength(strength)
            if strength == 0 then preview, previewMode = nil, nil end
        end
        if opened then Paint() end
    end

    local function Update(_, elapsed)
        sincePaint = sincePaint + elapsed
        if sincePaint < 0.05 then return end
        local now = GetTime()
        if preview then AdvancePreview(now) else live:Advance(now) end
        Paint()
        sincePaint = 0
    end

    function driver:Open()
        if opened then return end
        opened, sincePaint = true, 0
        ObserveLive()
        self:ApplyGrain()
        self:SetScript("OnUpdate", Update)
    end

    function driver:Close()
        opened, preview, previewMode = false, nil, nil
        self:SetScript("OnUpdate", nil)
    end

    book.atmosphere = driver
    return driver
end
