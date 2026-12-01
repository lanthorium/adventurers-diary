-- The route already supplies fresh, readable locations. Sample conditions
-- only along that route, independently of the paper treatment and preview.
local _, ns = ...
local Journey, Atmosphere = ns.Journey, ns.OutingAtmosphere
local REQUIRED = { rain = 15, dive = 10 }
local HEAVY_RAIN = .8
local current

local function Observed()
    if not (IsInInstance and ns.Plain((IsInInstance())) == false) then return end
    local submerged = IsSubmerged and ns.Plain(IsSubmerged())
    if submerged == true then return "dive" end
    if submerged ~= false or not (IsIndoors and ns.Plain(IsIndoors()) == false) then return end

    local rain = Enum and Enum.WeatherType and ns.Plain(Enum.WeatherType.Rain)
    local info = rain and C_Weather and C_Weather.GetCurrentWeather and ns.Plain(C_Weather.GetCurrentWeather())
    if type(info) ~= "table" or ns.Plain(info.type) ~= rain then return end
    local intensity = ns.Plain(info.intensity)
    if type(intensity) == "number" and intensity >= HEAVY_RAIN and intensity <= 1 then return "rain" end
end

local function Close()
    local interval = current
    current = nil
    if ns.dbReadOnly or not interval or Journey.Kept() ~= interval.journey then return end
    local first, last = interval.first, interval.last
    if last.t - first.t >= REQUIRED[interval.kind] then
        Journey.Append(interval.journey, Atmosphere.list, {
            kind = interval.kind, observedSince = first.t, t = last.t, subZone = last.subZone,
        }, last)
    end
end

ns.On("SD_ROAD_SAMPLE", function(_, journey, sample, replayed)
    -- Boat detection can replay older positions. The API reads conditions
    -- at this instant, so none can be assigned to those samples.
    if replayed then return end
    if ns.dbReadOnly or Journey.Kept() ~= journey then current = nil; return end
    local kind = sample.subZone and Observed()
    local last = current and current.last
    if last and current.journey == journey and current.kind == kind and last.mapID == sample.mapID
        and last.subZone == sample.subZone and last.inst == sample.inst
        and sample.t >= last.t and sample.t - last.t <= Journey.T.roadSampleGap
        and ns.DayStart(sample.t) == ns.DayStart(last.t) then
        current.last = sample
        return
    end
    Close()
    if kind then current = { journey = journey, kind = kind, first = sample, last = sample } end
end)

ns.On("SD_ROAD_PAUSE", Close)
ns.On("PLAYER_LEAVING_WORLD", Close)
ns.On("PLAYER_LOGOUT", Close)
ns.On("SD_SETTING_CHANGED", function(_, key)
    if key == "keepRoute" then current = nil end
end)
