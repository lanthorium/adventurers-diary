-- Adventurers Diary Memorable Places Research Atlas 0.1.0 (2026-11-30).
-- These labels match distinct parent areas in the atlas map export. The
-- route associates a visit when the client supplies the map and exact label.
local _, ns = ...
local Journey = ns.Journey
local Places = {}
ns.MemorablePlaces = Places
local VISITS = "memorablePlaceVisits"
Journey.RegisterList(VISITS, { retain = true })
ns.JourneyRecap.RegisterMoment("memorable-place", { order = 78.1, list = VISITS, readingOnly = true,
    searchTerms = function(record, add) add(record.subZone) end })

local sites = {
    [1411] = {
        { 640, "Shrine of the Dormant Flame", "loc.14.dormant-flame-shrine" },
        { 639, "Spirit Rock", "loc.14.spirit-rock" },
        { 2979, "Tor'kren Farm", "loc.14.torkren-farm" },
    },
    [1412] = {
        { 225, "Red Rocks", "loc.215.red-rocks" },
        { 396, "Winterhoof Water Well", "loc.215.winterhoof-well" },
    },
    [1413] = {
        { 2757, "Shrine of the Fallen Warrior", "loc.17.fallen-warrior-shrine" },
    },
    [1416] = {
        { 1357, "Gallows' Corner", "loc.36.gallows-corner" },
        { 3486, "Ravenholdt Manor", "loc.36.ravenholdt-manor" },
    },
    [1417] = {
        { 335, "Circle of Inner Binding", "loc.45.inner-binding-circle" },
    },
    [1418] = {
        { 337, "Apocryphan's Rest", "loc.3.apocryphan-rest" },
        { 346, "Hammertoe's Digsite", "loc.3.hammertoe-digsite" },
        { 1897, "The Maker's Terrace", "loc.3.maker-terrace-approach" },
    },
    [1420] = {
        { 158, "Agamand Family Crypt", "loc.85.agamand-crypt" },
        { 2119, "Gallows' End Tavern", "loc.85.gallows-end-tavern" },
        { 163, "Gunther's Retreat", "loc.85.gunther-island-retreat" },
    },
    [1421] = {
        { 237, "The Decrepit Ferry", "loc.130.decrepit-ferry" },
    },
    [1422] = {
        { 198, "The Weeping Cave", "loc.28.weeping-cave" },
        { 196, "Uther's Tomb", "loc.28.uthers-tomb" },
    },
    [1423] = {
        { 2268, "Light's Hope Chapel", "loc.139.lights-hope-chapel" },
    },
    [1425] = {
        { 1880, "Featherbeard's Hovel", "loc.47.featherbeard-hovel" },
        { 1881, "Shindigger's Camp", "loc.47.shindigger-camp" },
    },
    [1426] = {
        { 803, "Amberstill Ranch", "loc.1.amberstill-ranch" },
        { 138, "Misty Pine Refuge", "loc.1.misty-pine-refuge" },
        { 2102, "Thunderbrew Distillery", "loc.1.thunderbrew-distillery" },
    },
    [1427] = {
        { 1958, "Tanner Camp", "loc.51.tanner-camp" },
    },
    [1429] = {
        { 56, "Heroes' Vigil", "loc.12.heroes-vigil" },
        { 24, "Northshire Abbey", "loc.12.northshire-abbey" },
        { 63, "The Stonefield Farm", "loc.12.stonefield-farm" },
        { 61, "Thunder Falls", "loc.12.thunder-falls" },
    },
    [1430] = {
        { 2560, "Ariden's Camp", "loc.41.aridens-camp" },
        { 2563, "Morgan's Plot", "loc.41.morgans-plot" },
        { 2837, "The Master's Cellar", "loc.41.masters-cellar" },
    },
    [1431] = {
        { 2098, "Dawning Wood Catacombs", "loc.10.dawning-catacombs" },
        { 1098, "Manor Mistmantle", "loc.10.manor-mistmantle" },
    },
    [1432] = {
        { 2101, "Stoutlager Inn", "loc.38.stoutlager-inn" },
        { 147, "The Farstrider Lodge", "loc.38.farstrider-lodge" },
    },
    [1433] = {
        { 97, "Alther's Mill", "loc.44.alther-mill" },
        { 71, "Stonewatch Falls", "loc.44.stonewatch-falls" },
    },
    [1435] = {
        { 1777, "Itharius's Cave", "loc.8.itharius-cave" },
    },
    [1436] = {
        { 115, "Westfall Lighthouse", "loc.40.westfall-lighthouse" },
    },
    [1437] = {
        { 2104, "Deepwater Tavern", "loc.11.deepwater-tavern" },
        { 309, "Ironbeard's Tomb", "loc.11.ironbeards-tomb" },
    },
    [1439] = {
        { 449, "The Master's Glaive", "loc.148.masters-glaive" },
    },
    [1441] = {
        { 488, "The Weathered Nook", "loc.400.weathered-nook" },
    },
    [1442] = {
        { 3157, "Boulderslide Cavern", "loc.406.boulderslide-cavern" },
        { 468, "The Talon Den", "loc.406.talon-den" },
    },
    [1443] = {
        { 2407, "Kormek's Hut", "loc.405.kormeks-hut" },
    },
    [1444] = {
        { 2518, "Lariss Pavilion", "loc.357.lariss-pavilion" },
    },
    [1445] = {
        { 501, "Beezil's Wreck", "loc.15.beezils-wreck" },
        { 403, "Shady Rest Inn", "loc.15.shady-rest-inn" },
        { 497, "Swamplight Manor", "loc.15.swamplight-manor" },
    },
    [1446] = {
        { 986, "Zalashji's Den", "loc.440.zalashji-den" },
    },
    [1447] = {
        { 1232, "Ravencrest Monument", "loc.16.ravencrest-monument" },
        { 1235, "Shadowsong Shrine", "loc.16.shadowsong-shrine" },
    },
    [1448] = {
        { 1765, "Bloodvenom Falls", "loc.361.bloodvenom-falls" },
    },
    [1450] = {
        { 2362, "Shrine of Remulos", "loc.493.remulos-shrine" },
    },
    [1451] = {
        { 3257, "Bones of Grakkarond", "loc.1377.grakkarond-bones" },
        { 3447, "Ortell's Hideout", "loc.1377.ortell-hideout" },
        { 2741, "The Scarab Dais", "loc.1377.scarab-dais" },
    },
    [1456] = {
        { 2197, "The Pools of Vision", "loc.1638.pools-vision-interior" },
    },
    [2521] = {
        { 17684, "Fairweather Stables", "loc.16593.fairweather-stables" },
        { 17677, "Overlook Standing Stones", "loc.16593.overlook-standing-stones" },
    },
}

function Places.ID(mapID, subZone)
    local candidates = sites[mapID]
    if not candidates or type(subZone) ~= "string" then return end
    local locale = GetLocale and GetLocale()
    local english = locale == "enUS" or locale == "enGB"
    local areaName = C_Map and C_Map.GetAreaInfo
    local match
    for _, site in ipairs(candidates) do
        local name = areaName and ns.Plain(areaName(site[1]))
        if english and (type(name) ~= "string" or name == "") then name = site[2] end
        if name == subZone then
            if match then return end
            match = site[3]
        end
    end
    return match
end

-- Old observations retain the atlas identity even when the client locale changes.
function Places.Known(mapID, id)
    for _, site in ipairs(sites[mapID] or {}) do
        if site[3] == id then return true end
    end
    return false
end

-- Old stops carry names in the locale of the recording. A different
-- name on the same map alone cannot distinguish a return after relogging
-- in another locale. Where an atlas match is unavailable, also require a
-- recorded position outside the immediate area of both landmark samples.
function Places.Departed(prior, stop, current, id, stopID)
    if stop.mapID ~= current.mapID then return true end
    if stopID then return stopID ~= id end
    if stop.subZone == prior.subZone or stop.subZone == current.subZone then return false end
    local function Away(a)
        if type(a.x) ~= "number" or type(a.y) ~= "number"
            or type(stop.x) ~= "number" or type(stop.y) ~= "number" then return false end
        local dx, dy = a.x - stop.x, a.y - stop.y
        return dx * dx + dy * dy >= 0.02 ^ 2
    end
    return Away(prior) and Away(current)
end

function Places.Record(journey, sample, id, firstAt)
    if ns.dbReadOnly or Journey.Kept() ~= journey then return end
    local earlier
    for _, visit in ipairs(Journey.List(journey, VISITS)) do
        if visit.placeID == id and type(visit.t) == "number" and (not earlier or visit.t > earlier.t) then
            earlier = visit
        end
    end
    if earlier then
        local departed
        for _, stop in ipairs(Journey.All(journey)) do
            if stop.kind == "stop" and not stop.open and stop.from > earlier.t and stop.to <= firstAt
                and stop.mapID and stop.subZone and stop.subZone ~= ""
                and Places.Departed(earlier, stop, sample, id, Places.ID(stop.mapID, stop.subZone)) then
                departed = true
                break
            end
        end
        if not departed then return end
    end
    return Journey.Append(journey, VISITS, { t = sample.t, subZone = sample.subZone,
        placeID = id, observedSince = firstAt }, sample)
end
