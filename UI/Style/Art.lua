-- The journal's art (Style, from UI/Style/Tokens.lua): each key a list of
-- candidate files, the first the client has winning, and flat colour when
-- none does. Character pictures come from the client. The sounds are in
-- UI/Style/Sound.lua; the gradients, shades,
-- hairlines and noise the book is drawn with in UI/Style/Draw.lua.

local addonName, ns = ...

local Style = ns.Style

-- These textures ship with the addon and have no client file IDs.
local addonArt = "Interface\\AddOns\\" .. addonName .. "\\Art\\"
local journalArt = addonArt .. "Journal\\"
local chapterArt = journalArt .. "Chapters\\"
Style.JOURNAL_ART = {
    emblem = addonArt .. "Minimap\\logo.tga",
    leather = journalArt .. "leather.tga",
    indexTab = journalArt .. "index-tab.tga",
    dateTab = journalArt .. "tab-date.tga",
    chapterTab = journalArt .. "tab-chapter.tga",
    levelTab = journalArt .. "tab-level.tga",
    mapTab = journalArt .. "tab-map.tga",
    calendarStamps = {
        location = journalArt .. "calendar-outing.tga",
        capital = journalArt .. "calendar-capital.tga",
        dungeon = journalArt .. "calendar-dungeon.tga",
        memory = journalArt .. "calendar-memory.tga",
    },
    closeButton = journalArt .. "journal-close.tga",
    parchment = journalArt .. "parchment.tga",
    paperEdges = journalArt .. "paper-edges.tga",
    paperShadow = journalArt .. "paper-shadow.tga",
    spine = journalArt .. "spine.tga",
    bookmark = journalArt .. "bookmark.tga",
    mapEdge = journalArt .. "map-edge.tga",
    mapFeather = journalArt .. "map-feather.tga",
    mapClipped = journalArt .. "map-clipped.tga",
    mapWorn = journalArt .. "map-worn.tga",
    mapDeckled = journalArt .. "map-deckled.tga",
    mapTapered = journalArt .. "map-tapered.tga",
    photoRim = journalArt .. "photo-rim.tga",
    photoTape = journalArt .. "photo-tape.tga",
    photoCorner = journalArt .. "photo-corner.tga",
    photoClip = journalArt .. "photo-keeper.tga",
    portraitParchment = journalArt .. "portrait-parchment.tga",
    paperFibre = journalArt .. "paper-fibre.tga",
    creatureFieldPrint = journalArt .. "creature-field-print.tga",
    creatureHabitats = {
        badlands = journalArt .. "creature-badlands.tga",
        grassland = journalArt .. "creature-grassland.tga",
        snow = journalArt .. "creature-snow.tga",
        wetland = journalArt .. "creature-wetland.tga",
        woodland = journalArt .. "creature-woodland.tga",
        dungeon = journalArt .. "creature-dungeon.tga",
    },
    chapterPlaces = {
        [1411] = chapterArt .. "durotar.tga",
        [1412] = chapterArt .. "mulgore.tga",
        [1413] = chapterArt .. "the-barrens.tga",
        [1416] = chapterArt .. "alterac-mountains.tga",
        [1417] = chapterArt .. "arathi-highlands.tga",
        [1418] = chapterArt .. "badlands.tga",
        [1419] = chapterArt .. "blasted-lands.tga",
        [1420] = chapterArt .. "tirisfal-glades.tga",
        [1421] = chapterArt .. "silverpine-forest.tga",
        [1422] = chapterArt .. "western-plaguelands.tga",
        [1423] = chapterArt .. "eastern-plaguelands.tga",
        [1424] = chapterArt .. "hillsbrad-foothills.tga",
        [1425] = chapterArt .. "the-hinterlands.tga",
        [1426] = chapterArt .. "dun-morogh.tga",
        [1427] = chapterArt .. "searing-gorge.tga",
        [1428] = chapterArt .. "burning-steppes.tga",
        [1429] = chapterArt .. "elwynn-forest.tga",
        [1430] = chapterArt .. "deadwind-pass.tga",
        [1431] = chapterArt .. "duskwood.tga",
        [1432] = chapterArt .. "loch-modan.tga",
        [1433] = chapterArt .. "redridge-mountains.tga",
        [1434] = chapterArt .. "stranglethorn-vale.tga",
        [1435] = chapterArt .. "swamp-of-sorrows.tga",
        [1436] = chapterArt .. "westfall.tga",
        [1437] = chapterArt .. "wetlands.tga",
        [1438] = chapterArt .. "teldrassil.tga",
        [1439] = chapterArt .. "darkshore.tga",
        [1440] = chapterArt .. "ashenvale.tga",
        [1441] = chapterArt .. "thousand-needles.tga",
        [1442] = chapterArt .. "stonetalon-mountains.tga",
        [1443] = chapterArt .. "desolace.tga",
        [1444] = chapterArt .. "feralas.tga",
        [1445] = chapterArt .. "dustwallow-marsh.tga",
        [1446] = chapterArt .. "tanaris.tga",
        [1447] = chapterArt .. "azshara.tga",
        [1448] = chapterArt .. "felwood.tga",
        [1449] = chapterArt .. "ungoro-crater.tga",
        [1450] = chapterArt .. "moonglade.tga",
        [1451] = chapterArt .. "silithus.tga",
        [1452] = chapterArt .. "winterspring.tga",
        [1453] = chapterArt .. "stormwind-city.tga",
        [1454] = chapterArt .. "orgrimmar.tga",
        [1455] = chapterArt .. "ironforge.tga",
        [1456] = chapterArt .. "thunder-bluff.tga",
        [1457] = chapterArt .. "darnassus.tga",
        [1458] = chapterArt .. "undercity.tga",
        [2482] = chapterArt .. "mount-hyjal.tga",
        [2521] = chapterArt .. "zephras-isle.tga",
        [2548] = chapterArt .. "riverglades.tga",
        [2652] = chapterArt .. "shendralas.tga",
        [2665] = chapterArt .. "zephras-isle.tga", -- Alternate Zephras map
        Dalaran = chapterArt .. "dalaran.tga", -- Outdoor city shares Alterac's map.
    },
}

-- Area IDs supply localized labels. The diary's saved map and exact name
-- must agree before a shared-map destination can override a zone drawing.
local sharedPlaces = {
    [1411] = { { 368, "Echo Isles", "echo-isles" }, { 363, "Valley of Trials", "valley-of-trials" } },
    [1412] = { { 17045, "Skywatcher Plateau", "skywatcher-plateau" }, { 221, "Camp Narache", "camp-narache" } },
    [1413] = { { 392, "Ratchet", "ratchet" } },
    [1416] = { { 279, "Dalaran", "dalaran" }, { 17824, "The Eventide", "dalaran" } },
    [1420] = { { 16602, "Bandarion Keep", "bandarion-keep" }, { 154, "Deathknell", "deathknell" } },
    [1426] = { { 132, "Coldridge Valley", "coldridge-valley" } },
    [1428] = { { 254, "Blackrock Mountain", "blackrock-mountain" } },
    [1429] = { { 9, "Northshire Valley", "northshire-valley" } },
    [1434] = { { 35, "Booty Bay", "booty-bay" }, { 117, "Grom'gol Base Camp", "gromgol-base-camp" } },
    [1437] = { { 150, "Menethil Harbor", "menethil-harbor" } },
    [1438] = { { 702, "Rut'theran Village", "ruttheran-village" }, { 188, "Shadowglen", "shadowglen" } },
    [1439] = { { 442, "Auberdine", "auberdine" } },
    [1441] = { { 439, "The Shimmering Flats", "the-shimmering-flats", "Shimmering Flats" } },
    [1444] = { { 1116, "Feathermoon Stronghold", "feathermoon-stronghold" }, { 3217, "The Maul", "the-maul" } },
    [1445] = { { 513, "Theramore Isle", "theramore-isle", "Theramore" } },
    [1446] = { { 977, "Steamwheedle Port", "steamwheedle-port" } },
    [1452] = { { 2255, "Everlook", "everlook" } },
    [2521] = { { 16638, "Valanaar", "valanaar" }, { 16628, "Valanaar Skydocks", "valanaar" } },
    [2548] = { { 16727, "Powderfuse Port", "powderfuse-port" },
        { 16724, "Farholde Keep", "farholde-keep" }, { 16743, "Rog'mar", "rogmar" } },
}
sharedPlaces[2665] = sharedPlaces[2521]

local function PlaceLabel(label)
    label = ns.Plain(label)
    return type(label) == "string" and label ~= "" and (label:gsub("’", "'")) or nil
end

function Style.NamedChapterPlace(mapID, place, capital)
    local name = PlaceLabel(place)
    if not name or not mapID then return end
    local zone = Style.JOURNAL_ART.chapterPlaces[mapID] and mapID or ns.ZoneOf(mapID)
    if (zone == 1453 or capital == 1453) and ns.IsStormwindHarbor(name) then
        return chapterArt .. "stormwind-harbor.tga"
    end
    local candidates = sharedPlaces[mapID] or sharedPlaces[capital] or sharedPlaces[zone]
    if not candidates then return end
    local areaName = C_Map and C_Map.GetAreaInfo
    local match
    for _, candidate in ipairs(candidates) do
        local localized = areaName and PlaceLabel(areaName(candidate[1]))
        if candidate[1] == 279 and localized == "Dalaran Crater" then localized = nil end
        if name == candidate[2] or name == candidate[4] or name == localized then
            if match and match ~= candidate[3] then return end
            match = candidate[3]
        end
    end
    return match and chapterArt .. match .. ".tga" or nil
end

function Style.ChapterPlaceArtwork(mapID, place, capital)
    local places = Style.JOURNAL_ART.chapterPlaces
    local named = Style.NamedChapterPlace(mapID, place, capital)
    local area = places[capital] and capital or places[mapID] and mapID or ns.ZoneOf(mapID)
    local art = named or places[area]
    if art then
        return art, chapterArt .. "Stamps\\" .. art:sub(#chapterArt + 1), named and place or area
    end
end

function Style.ChapterStudyArtwork(mapID, place)
    local art, _, subject = Style.ChapterPlaceArtwork(mapID, place)
    local name = type(subject) == "number" and ns.MapName(subject) or subject
    if art and type(name) == "string" and name ~= "" then return art, name end
end

--------------------------------------------------------------------------
-- Art, with fallbacks
--------------------------------------------------------------------------

function Style.Glyph(name)
    return journalArt .. "Glyphs\\" .. name .. ".tga"
end

local Glyph = Style.Glyph
Style.ART = {
    grain = { Style.JOURNAL_ART.paperFibre },
    sheetPaper = { Style.JOURNAL_ART.portraitParchment },
    grime = { journalArt .. "paper-wear.tga" },
    circle = { "Interface\\CharacterFrame\\TempPortraitAlphaMask" },
    classes = { "Interface\\TargetingFrame\\UI-Classes-Circles" },
    minimapLogo = { Style.JOURNAL_ART.emblem },
    book = { Glyph("book") },
    map = { Glyph("map") },
    search = { Glyph("search") },
    together = { Glyph("together") },
    talk = { Glyph("talk") },
    trade = { Glyph("trade") },
    dungeon = { Glyph("dungeon") },
    rare = { Glyph("rare") },
    death = { Glyph("death") },
    levelup = { Glyph("levelup") },
    hostile = { Glyph("hostile") },
    sortArrow = { Glyph("sort-arrow") },
    around = { Glyph("around") },
    added = { Glyph("added") },
    note = { Glyph("note") },
}

-- The art command can inspect the painted spread, the paper fibres, and
-- the flat paper during the current session.
local paperTrial = 0
local resolved = {}

local function Exists(path)
    if path:sub(1, #addonArt) == addonArt then return true end
    if not GetFileIDFromPath then return true end  -- cannot tell; try it
    return GetFileIDFromPath(path) ~= nil
end

function Style.Art(key)
    if resolved[key] == nil then
        resolved[key] = false
        for _, path in ipairs(Style.ART[key] or {}) do
            if Exists(path) then
                resolved[key] = path
                break
            end
        end
    end
    return resolved[key] or nil
end

function Style.JournalPaper()
    if paperTrial == 1 then return Style.JOURNAL_ART.paperFibre, false end
    if paperTrial == 2 then return nil, false end
    return Style.JOURNAL_ART.parchment, true
end

-- Art drawn in a colour (Style.ArtTint): each a function returning r, g, b,
-- asked each time it is drawn, so a colour read off the client's settings
-- follows them. Only a feature's own art is tinted (Style.AddArt).
local ART_TINT = {}

-- Art of a feature's own (Features/<Name>/), under `key`: its candidate
-- files, the first the client has winning, and optionally `tint`, a
-- function returning the r, g, b to draw it in. Asked again from scratch,
-- in case it was asked for before it was told.
function Style.AddArt(key, paths, tint)
    Style.ART[key] = paths
    ART_TINT[key] = tint
    resolved[key] = nil
end

function Style.NextPaper()
    paperTrial = (paperTrial + 1) % 3
    ns.Print(({ "painted parchment", "paper fibres", "flat colour" })[paperTrial + 1])
    ns.Fire("SD_PAPER_CHANGED")
end

-- The colour to draw art `key` in: white (as drawn) unless it is tinted.
function Style.ArtTint(key)
    local tint = ART_TINT[key]
    if tint then return tint() end
    return 1, 1, 1
end
function Style.SetTexture(texture, key, r, g, b, a)
    local path = Style.Art(key)
    if path and texture:SetTexture(path) ~= false then
        texture:SetTexCoord(0, 1, 0, 1)
        return true
    end
    if r then texture:SetColorTexture(r, g, b, a or 1) end
    return false
end

--------------------------------------------------------------------------
-- Character art
--------------------------------------------------------------------------

local RACE_ATLAS = { Scourge = "undead", NightElf = "nightelf" }

-- The race portraits are atlases in current clients ("raceicon-tauren-male").
function Style.SetRaceIcon(texture, record)
    if not (record and type(record.race) == "string") then return false end
    if not (C_Texture and C_Texture.GetAtlasInfo and texture.SetAtlas) then return false end

    local race = RACE_ATLAS[record.race] or record.race:lower()
    local sex = record.sex == 3 and "female" or "male"
    local atlas = ("raceicon-%s-%s"):format(race, sex)
    if not C_Texture.GetAtlasInfo(atlas) then return false end

    texture:SetTexCoord(0, 1, 0, 1)
    texture:SetAtlas(atlas)
    return true
end

function Style.SetClassIcon(texture, class)
    local coords = class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
    local path = coords and Style.Art("classes")
    if not path then return false end
    texture:SetTexture(path)
    texture:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
    return true
end

-- The class icon, else a faint ink square the same size, so a row without
-- a class keeps its column. For the small icons beside a name.
function Style.ClassIconOrInk(texture, class)
    if Style.SetClassIcon(texture, class) then return end
    local INK = Style.INK
    texture:SetTexCoord(0, 1, 0, 1)
    texture:SetColorTexture(INK[1], INK[2], INK[3], 0.35)
end
