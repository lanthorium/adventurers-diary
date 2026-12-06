-- Weather is available to annotate. Sustained downpours and submersion
-- can also give a recorded deed some setting.
local _, ns = ...
local Atmosphere = { list = "outingAtmosphere", weatherList = "outingWeather" }
ns.OutingAtmosphere = Atmosphere

ns.Journey.RegisterList(Atmosphere.list, { cap = 512 })
ns.Journey.RegisterList(Atmosphere.weatherList, { cap = 512,
    keepPastCap = function(record)
        -- A written note keeps its observation as well as its own words.
        return ns.JournalMemories.GetEncounterNote(ns.ownGUID, ns.History.Ref(record)) ~= nil
    end,
})
