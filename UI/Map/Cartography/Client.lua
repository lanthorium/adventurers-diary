-- SPDX-License-Identifier: GPL-3.0-or-later
-- Map and add-on API reads only. Nothing here touches Blizzard's map frames.
local addonName, ns = ...
local C, U, L = ns.Cartography, ns.UI.Cartography, ns.L
local Client = {}
U.Client = Client
local Plain = ns.Plain

local function Read(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, result = pcall(fn, ...)
    if ok then return Plain(result) end
end

function Client.HasArtwork(pack)
    pack = pack or C.Packs.ordered[1]
    local api = C_AddOns
    return pack ~= nil and api ~= nil
        and Read(api.GetAddOnMetadata, addonName, "X-Cartography-Revision") == pack.revision
end

-- Record the art actually printed by the journal, in its drawing order.
local function PrintedArt(mapID)
    local layer, pieces = ns.UI.MapArt.For(mapID, true)
    if not layer or not pieces or #pieces == 0 then return nil end
    local result, baseTiles = {}, 0
    for _, piece in ipairs(pieces) do
        local id = Plain(piece.file)
        if not C.Finite(id) or id <= 0 then return nil end
        if not piece.explored then baseTiles = baseTiles + 1 end
        result[#result + 1] = table.concat({
            piece.explored and "area" or "tile", id,
            piece.x, piece.y, piece.w, piece.h, piece.fw, piece.fh,
        }, ":")
    end
    local expected = math.ceil(layer.layerWidth / layer.tileWidth) * math.ceil(layer.layerHeight / layer.tileHeight)
    if baseTiles ~= expected then return nil end
    return table.concat(result, ",")
end

local function Probe(mapID)
    local api = C_Map
    if not api or not C.Finite(mapID) or mapID <= 0 then return nil end
    local info = Read(api.GetMapInfo, mapID)
    local artID = Read(api.GetMapArtID, mapID)
    local layers = Read(api.GetMapArtLayers, mapID)
    if type(info) ~= "table" or not C.Finite(artID) or artID <= 0
        or type(layers) ~= "table" or #layers < 1 or #layers > 16 then return nil end
    local name, locale = Plain(info.name), Read(GetLocale)
    local version, build, _, interface = GetBuildInfo()
    version, build, interface = Plain(version), Plain(build), Plain(interface)
    if type(name) ~= "string" or type(locale) ~= "string" or type(version) ~= "string"
        or type(build) ~= "string" or not C.Finite(interface) then return nil end

    local parts = { "printed-v1", mapID, artID, locale, version, build, interface }
    local width, height
    for index, layer in ipairs(layers) do
        layer = Plain(layer)
        if type(layer) ~= "table" then return nil end
        for _, key in ipairs({ "layerWidth", "layerHeight", "tileWidth", "tileHeight" }) do
            local size = Plain(layer[key])
            if not C.Finite(size) or size <= 0 then return nil end
            parts[#parts + 1] = size
        end
        if index == 1 then width, height = Plain(layer.layerWidth), Plain(layer.layerHeight) end
        local files = Read(api.GetMapArtLayerTextures, mapID, index)
        if type(files) ~= "table" or #files == 0 or #files > 512 then return nil end
        parts[#parts + 1] = "layer:" .. index
        for _, id in ipairs(files) do
            id = Plain(id)
            if not C.Finite(id) or id <= 0 then return nil end
            parts[#parts + 1] = id
        end
    end

    local reveal = ns.Setting("revealMap") == true
    local artwork = Client.HasArtwork()
    local pack = C.Packs.ordered[1]
    if reveal and artwork and pack.mapNames[name] and pack.locales[locale] then
        local printed = PrintedArt(mapID)
        if not printed then return nil end
        parts[#parts + 1] = printed
    end
    return {
        mapID = mapID, artID = artID, name = name, width = width, height = height,
        locale = locale, build = build, interface = interface,
        signature = table.concat(parts, "|"), reveal = reveal, artwork = artwork,
    }
end

function Client.Context(mapID)
    local ok, result = pcall(Probe, Plain(mapID))
    if ok then return result end
end

function Client.Current()
    local mapID = C_Map and Read(C_Map.GetBestMapForUnit, "player")
    return Client.Context(mapID)
end

function Client.Position(mapID)
    local position = C_Map and Read(C_Map.GetPlayerMapPosition, mapID, "player")
    if not position then return nil end
    local ok, x, y = pcall(function() return position:GetXY() end)
    if not ok then return nil end
    x, y = Plain(x), Plain(y)
    if not C.Finite(x) or not C.Finite(y) or x < 0 or x > 1 or y < 0 or y > 1 then return nil end
    return x, y
end

local styleNames = {
    auto = L["Automatic"],
    ivory = L["Ivory Reserves"],
    blocks = L["Painted Blocks"],
    finish = L["Finished Map"],
}
function U.StyleName(style)
    return styleNames[style] or styleNames.auto
end

local reasons = {
    ["needs-review"] = L["Review the artwork to use a prepared style here."],
    ["map-art-changed"] = L["Review the artwork again for this map and client build."],
    ["map-unavailable"] = L["Map information is temporarily unavailable."],
    ["wrong-map"] = L["Travel to Stormwind to review its artwork."],
    ["locale-mismatch"] = L["The prepared artwork has English map labels."],
    ["art-aspect-mismatch"] = L["The client map and reference have different proportions."],
    ["discovery-protected"] = L["Enable fully discovered map sheets to use prepared artwork."],
    ["artwork-unavailable"] = L["The Stormwind reference artwork is unavailable in this copy of Adventurer’s Diary."],
    ["asset-load-failed"] = L["A prepared map texture could not be loaded."],
    ["geometry-budget"] = L["The prepared artwork is too detailed to draw here."],
    ["future-or-invalid-settings"] = L["Cartography settings are unavailable in this version."],
    ["review-incomplete"] = L["Compare both maps and complete all three checks first."],
    ["precincts-unavailable"] = L["Painted Blocks uses the sighting grid here."],
    ["draw-error"] = L["The prepared artwork could not be drawn."],
    ["invalid-data"] = L["Some sighting positions could not be drawn."],
}
function U.Reason(reason)
    return reasons[reason] or L["Prepared artwork is unavailable for this map."]
end
