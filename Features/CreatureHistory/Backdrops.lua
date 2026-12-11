-- Field-photo scenery follows the encounter, independently of the model.
local _, ns = ...
local Style = ns.Style
local Creatures = ns.UI.Journal.Creatures

-- The stone passage is representative scenery for enclosed masonry.
-- A visit ID alone says nothing about the look of an instance.
local STONE_INTERIORS = {
    [34] = true,  -- Stormwind Stockade
    [230] = true, -- Blackrock Depths
    [289] = true, -- Scholomance
}

-- Outdoor zones share scenery by terrain. The names also cover old records
-- saved in English before a map ID was available.
local HABITATS = {
    [1411] = { "badlands", "Durotar" },
    [1412] = { "grassland", "Mulgore" },
    [1413] = { "grassland", "The Barrens" },
    [1416] = { "snow", "Alterac Mountains" },
    [1417] = { "grassland", "Arathi Highlands" },
    [1418] = { "badlands", "Badlands" },
    [1419] = { "badlands", "Blasted Lands" },
    [1420] = { "woodland", "Tirisfal Glades" },
    [1421] = { "woodland", "Silverpine Forest" },
    [1424] = { "grassland", "Hillsbrad Foothills" },
    [1425] = { "woodland", "The Hinterlands" },
    [1426] = { "snow", "Dun Morogh" },
    [1429] = { "woodland", "Elwynn Forest" },
    [1431] = { "woodland", "Duskwood" },
    [1432] = { "woodland", "Loch Modan" },
    [1433] = { "grassland", "Redridge Mountains" },
    [1434] = { "woodland", "Stranglethorn Vale" },
    [1435] = { "wetland", "Swamp of Sorrows" },
    [1436] = { "grassland", "Westfall" },
    [1437] = { "wetland", "Wetlands" },
    [1438] = { "woodland", "Teldrassil" },
    [1439] = { "woodland", "Darkshore" },
    [1440] = { "woodland", "Ashenvale" },
    [1441] = { "badlands", "Thousand Needles" },
    [1442] = { "woodland", "Stonetalon Mountains" },
    [1443] = { "badlands", "Desolace" },
    [1444] = { "woodland", "Feralas" },
    [1445] = { "wetland", "Dustwallow Marsh" },
    [1446] = { "badlands", "Tanaris" },
    [1447] = { "woodland", "Azshara" },
    [1448] = { "woodland", "Felwood" },
    [1449] = { "woodland", "Un'Goro Crater" },
    [1450] = { "woodland", "Moonglade" },
    [1451] = { "badlands", "Silithus" },
    [1452] = { "snow", "Winterspring" },
    [1459] = { "snow", "Alterac Valley" },
    [2482] = { "woodland", "Mount Hyjal" },
}

local byName
local function LegacyHabitat(name)
    if not byName then
        byName = {}
        for id, habitat in pairs(HABITATS) do
            byName[habitat[2]] = habitat
            local localized = ns.MapName(id)
            if localized then byName[localized] = habitat end
        end
    end
    return byName[name]
end

function Creatures.Backdrop(encounters)
    -- A row without a location cannot replace a known one. When the newest
    -- recorded place has no suitable scenery, the print stays neutral.
    for i = #encounters, 1, -1 do
        local row = encounters[i]
        if row.visitID then
            local visit = ns.history.instances[row.visitID]
            return visit and STONE_INTERIORS[visit.instanceID] and Style.JOURNAL_ART.creatureHabitats.dungeon or nil
        end
        if row.mapID or (row.zone and row.zone ~= "") then
            local id = HABITATS[row.mapID] and row.mapID or ns.ZoneOf(row.mapID)
            local habitat = id and HABITATS[id]
            if not id and row.zone and row.zone ~= "" then habitat = LegacyHabitat(row.zone) end
            return habitat and Style.JOURNAL_ART.creatureHabitats[habitat[1]]
        end
    end
end
