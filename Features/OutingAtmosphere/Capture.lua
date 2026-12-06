-- The route already supplies fresh, readable locations. Sample conditions
-- only along that route, independently of the paper treatment and preview.
local _, ns = ...
local Journey, Atmosphere = ns.Journey, ns.OutingAtmosphere
local REQUIRED = { rain = 15, dive = 10, ["heavy-snow"] = 15, sandstorm = 15 }
-- Give the weather time to settle on the new map before keeping an observation.
local HEAVY, WEATHER_DWELL, FLIGHT_DWELL = .8, 15, 10
-- The API defaults to Clear. Only an active effect is evidence of weather here.
local WEATHER_TYPES = { Rain = "rain", Snow = "snow", Sandstorm = "sandstorm", Miscellaneous = "other" }
local current, weather, flight

local function Observed()
    if not (IsInInstance and ns.Plain((IsInInstance())) == false) then return end
    local submerged = IsSubmerged and ns.Plain(IsSubmerged())
    if submerged == true then return "dive" end
    if submerged ~= false or not (IsIndoors and ns.Plain(IsIndoors()) == false) then return end

    local types = Enum and Enum.WeatherType
    local info = types and C_Weather and C_Weather.GetCurrentWeather and ns.Plain(C_Weather.GetCurrentWeather())
    if type(info) ~= "table" then return end
    local typeID, intensity = ns.Plain(info.type), ns.Plain(info.intensity)
    if type(typeID) ~= "number" or type(intensity) ~= "number" or not (intensity > 0 and intensity <= 1) then return end
    for enum, kind in pairs(WEATHER_TYPES) do
        if typeID == ns.Plain(types[enum]) then
            local context = kind == "sandstorm" and kind
                or intensity >= HEAVY and (kind == "rain" and "rain" or kind == "snow" and "heavy-snow") or nil
            return context, kind
        end
    end
end

local function CloseContext()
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

local function Continues(interval, journey, sample, kind)
    local last = interval and interval.last
    return last and interval.journey == journey and interval.kind == kind and last.mapID == sample.mapID
        and last.subZone == sample.subZone and last.inst == sample.inst
        and sample.t >= last.t and sample.t - last.t <= Journey.T.roadSampleGap
        and ns.DayStart(sample.t) == ns.DayStart(last.t)
end

local function ObserveWeather(journey, sample, kind)
    if not kind then weather = nil; return end
    if not Continues(weather, journey, sample, kind) then
        weather = { journey = journey, kind = kind, first = sample, last = sample }
        return
    end
    weather.last = sample
    local first = weather.first
    if not weather.recorded and sample.t - first.t >= WEATHER_DWELL then
        Journey.Append(journey, Atmosphere.weatherList, {
            kind = kind, t = first.t, subZone = first.subZone,
        }, first)
        weather.recorded = true
    end
end

ns.On("SD_ROAD_SAMPLE", function(_, journey, sample, replayed)
    -- Boat detection can replay older positions. The API reads conditions
    -- at this instant, so none can be assigned to those samples.
    if replayed then return end
    if ns.dbReadOnly or Journey.Kept() ~= journey then current, weather = nil, nil; return end
    local kind, condition = Observed()
    ObserveWeather(journey, sample, condition)
    if not sample.subZone then kind = nil end
    if Continues(current, journey, sample, kind) then
        current.last = sample
        return
    end
    CloseContext()
    if kind then current = { journey = journey, kind = kind, first = sample, last = sample } end
end)

ns.On("SD_TRANSPORT_SAMPLE", function(_, journey, mode, trip, sample)
    if mode ~= "flight" or ns.dbReadOnly or Journey.Kept() ~= journey then return end
    if not flight or flight.trip ~= trip then flight = { trip = trip, observations = {} } end
    local context, kind
    if sample then context, kind = Observed() end
    local streak = flight.streak
    if not kind then flight.streak = nil; return end
    if not (streak and streak.kind == kind and streak.context == context and streak.first.mapID == sample.mapID
        and sample.t > streak.last and sample.t - streak.last <= Journey.T.roadSampleGap
        and ns.DayStart(sample.t) == ns.DayStart(streak.first.t)) then
        flight.streak = { first = sample, last = sample.t, kind = kind, context = context }
        return
    end
    streak.last = sample.t
    if not streak.recorded and sample.t - streak.first.t >= FLIGHT_DWELL then
        flight.observations[#flight.observations + 1] = streak
        streak.recorded = true
    end
end)

ns.On("SD_TRANSPORT_FINISHED", function(_, journey, mode, trip, _, segment)
    if mode ~= "flight" or not flight or flight.trip ~= trip then return end
    local observations = flight.observations
    flight = nil
    if ns.dbReadOnly or Journey.Kept() ~= journey or not (segment and segment.diaryRecordID) then return end
    for _, observation in ipairs(observations) do
        local first = observation.first
        Journey.Append(journey, Atmosphere.weatherList, {
            kind = observation.kind, condition = observation.context, t = first.t,
            flightID = segment.diaryRecordID,
        }, first)
    end
end)

local function Close()
    weather = nil
    CloseContext()
end

ns.On("SD_ROAD_PAUSE", Close)
local function LeaveWorld()
    flight = nil
    Close()
end
ns.On("PLAYER_LEAVING_WORLD", LeaveWorld)
ns.On("PLAYER_LOGOUT", LeaveWorld)
ns.On("SD_SETTING_CHANGED", function(_, key)
    if key == "keepRoute" then current, weather, flight = nil, nil, nil end
end)
