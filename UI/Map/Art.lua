-- A zone's map art as the player's own world map shows it, for the sheets
-- and plates that print it (UI/Map/HeatSheet.lua, UI/Journey/Plate.lua).
--
-- A classic zone's base art is only its frame: the mountains round the
-- edge and the neighbours' names, the inside plain parchment. What fills
-- it in is the overlay of each area the character has explored, laid over
-- the base the way Blizzard's MapExplorationPinMixin lays it:
-- C_MapExplorationInfo.GetExploredMapTextures gives each explored area's
-- size and offset in the layer's pixels and its own tiles, row by row. An
-- area's last row and column are cut from a tile only as big as they need,
-- the least power of two from 16 up. Areas drawn only under the mouse
-- (isShownByMouseOver) are left off, as the world map leaves them. Where
-- the character has not been stays the base's plain parchment, unless the
-- revealMap setting ("Always show the whole map") asks for every area:
-- those the client does not hand back come from UI/Map/OverlayData.lua
-- when it matches the map's active art. They are laid the same way.
--
-- Nothing here touches WorldMapFrame, so there is nothing to taint.

local addonName, ns = ...

local MapArt = {}
ns.UI.MapArt = MapArt

local overlayData = ns.UI.MapOverlayData
local artMaps, fileMaps = {}, {}

local function RememberMap(index, asset, mapID)
    local maps = index[asset]
    if not maps then
        maps = {}
        index[asset] = maps
    end
    maps[mapID] = true
end

for mapID, data in pairs(overlayData) do
    RememberMap(artMaps, data.artID, mapID)
    for _, area in ipairs(data) do
        for _, file in ipairs(area[5]) do
            RememberMap(fileMaps, file, mapID)
        end
    end
end

-- Only rule out artwork belonging exclusively to other catalogued maps.
-- The client can supply new files and phases, and maps can share tiles.
local function Foreign(index, asset, mapID)
    local maps = index[asset]
    return maps and overlayData[mapID] and not maps[mapID]
end

local function AreaMatches(files, mapID)
    for _, file in ipairs(files) do
        if Foreign(fileMaps, file, mapID) then return false end
    end
    return true
end

-- The least power of two from 16 up that holds `pixels`.
local function FileSize(pixels)
    local size = 16
    while size < pixels do size = size * 2 end
    return size
end

-- An area's tiles, as pieces (see MapArt.For), onto `pieces`: AW by AH
-- at x, y, its files row by row.
local function AddArea(pieces, AW, AH, x, y, files, TW, TH)
    local wide, tall = math.ceil(AW / TW), math.ceil(AH / TH)
    for j = 1, tall do
        local h = j < tall and TH or AH - (tall - 1) * TH
        local fh = j < tall and TH or FileSize(h)
        for k = 1, wide do
            local file = files[(j - 1) * wide + k]
            if file then
                local w = k < wide and TW or AW - (wide - 1) * TW
                pieces[#pieces + 1] = { file = file, explored = true,
                    x = x + (k - 1) * TW, y = y + (j - 1) * TH,
                    w = w, h = h, fw = k < wide and TW or FileSize(w), fh = fh }
            end
        end
    end
end

-- The areas' tiles onto `pieces`: the explored ones the client hands back,
-- and with `all` every other one the map has. Returns how many areas.
local function AddAreas(pieces, mapID, TW, TH, data)
    local Explored = C_MapExplorationInfo and C_MapExplorationInfo.GetExploredMapTextures
    local seen, count = {}, 0
    for _, area in ipairs(Explored and Explored(mapID) or {}) do
        local files, AW, AH = area.fileDataIDs, area.textureWidth, area.textureHeight
        if files and not area.isShownByMouseOver and AW and AW > 0 and AH and AH > 0
                and AreaMatches(files, mapID) then
            seen[AW .. ":" .. AH .. ":" .. area.offsetX .. ":" .. area.offsetY] = true
            AddArea(pieces, AW, AH, area.offsetX, area.offsetY, files, TW, TH)
            count = count + 1
        end
    end
    for _, area in ipairs(data or {}) do
        local AW, AH, x, y, files = area[1], area[2], area[3], area[4], area[5]
        if not seen[AW .. ":" .. AH .. ":" .. x .. ":" .. y] then
            AddArea(pieces, AW, AH, x, y, files, TW, TH)
            count = count + 1
        end
    end
    return count
end

-- The map's art layer and its pieces, or nil when the API or the art is
-- missing. A piece is one texture file over x..x+w, y..y+h of the layer's
-- pixels, the file `fw` by `fh` of them; the base's tiles come first, then
-- the areas' (`explored`), and then how many areas. `all` is every area,
-- explored or not (the revealMap setting by default).
function MapArt.For(mapID, all)
    if all == nil then all = ns.Setting("revealMap") == true end
    if not (C_Map.GetMapArtLayers and C_Map.GetMapArtLayerTextures) then return nil end
    local artID = C_Map.GetMapArtID and C_Map.GetMapArtID(mapID)
    if Foreign(artMaps, artID, mapID) then return nil end
    local layers = C_Map.GetMapArtLayers(mapID)
    local layer = layers and layers[1]
    if not layer or not layer.layerWidth or layer.layerWidth <= 0 then return nil end
    local textures = C_Map.GetMapArtLayerTextures(mapID, 1)
    if not textures or #textures == 0 then return nil end

    local TW, TH = layer.tileWidth, layer.tileHeight
    local cols, rows = math.ceil(layer.layerWidth / TW), math.ceil(layer.layerHeight / TH)
    local pieces = {}
    for row = 1, rows do
        for col = 1, cols do
            local file = textures[(row - 1) * cols + col]
            if file and not Foreign(fileMaps, file, mapID) then
                pieces[#pieces + 1] = { file = file, x = (col - 1) * TW, y = (row - 1) * TH,
                    w = TW, h = TH, fw = TW, fh = TH }
            end
        end
    end
    local data = overlayData[mapID]
    local reveal = all and data and data.artID == artID and data
    local areas = AddAreas(pieces, mapID, TW, TH, reveal)
    return layer, pieces, areas
end

-- A precinct set is authored for one registration and map coordinate space.
function MapArt.Precincts(mapID)
    local chart = ns.UI.Cartography.PrecinctData[mapID]
    if not chart or not C_Map.GetMapArtID or ns.Plain(C_Map.GetMapArtID(mapID)) ~= chart.artID then return {} end
    local layers = C_Map.GetMapArtLayers(mapID)
    local layer = layers and layers[1]
    if layer and layer.layerWidth == chart.width and layer.layerHeight == chart.height then return chart.precincts end
    return {}
end

-- This registration describes how normalized zone charts fit on the atlas.
local function TerrainData()
    if not (GetBuildInfo and MapArt.terrain) then return nil end
    local version, build = GetBuildInfo()
    if version and build and version .. "." .. build == MapArt.terrain.build then
        return MapArt.terrain
    end
end

-- Same result order as C_Map.GetMapRectOnMap.
function MapArt.TerrainRect(childID, parentID)
    local data = TerrainData()
    if not data then return nil end
    local child, parent = data.maps[childID], data.maps[parentID]
    if not child or not parent or child[1] ~= parent[1] then return nil end
    local left, top = (child[2] - parent[2]) / parent[4], (child[3] - parent[3]) / parent[5]
    return left, left + child[4] / parent[4], top, top + child[5] / parent[5]
end

local MINIMAP_TILE_PIXELS = 512

local function OutingTerrainSource(mapID, layer)
    local data, catalog = TerrainData(), overlayData[mapID]
    local extent = data and data.maps[mapID]
    local rows = extent and data.tiles and data.tiles[extent[1]]
    if not (rows and catalog and C_Map.GetMapArtID and C_Map.GetMapArtLayers
            and C_MapExplorationInfo and C_MapExplorationInfo.GetExploredMapTextures) then return end
    if ns.Plain(C_Map.GetMapArtID(mapID)) ~= catalog.artID then return end
    if not layer then
        local layers = C_Map.GetMapArtLayers(mapID)
        layer = layers and layers[1]
    end
    if layer and layer.layerWidth == 1002 and layer.layerHeight == 668
            and layer.tileWidth == 256 and layer.tileHeight == 256 then
        return extent, rows, layer, catalog
    end
end

function MapArt.OutingTerrainMax(mapID)
    local extent, _, layer = OutingTerrainSource(mapID)
    if extent then
        return math.min(extent[4] * MINIMAP_TILE_PIXELS / layer.layerWidth,
            extent[5] * MINIMAP_TILE_PIXELS / layer.layerHeight, 6)
    end
end

local function ExploredMasks(mapID, catalog, layer)
    local explored = C_MapExplorationInfo.GetExploredMapTextures(mapID)
    local masks, seen = {}, {}
    for _, live in ipairs(explored or {}) do
        if not live.isShownByMouseOver and live.fileDataIDs then
            for _, area in ipairs(catalog) do
                local w, h, x, y, files = unpack(area)
                if not seen[area] and live.textureWidth == w and live.textureHeight == h
                        and live.offsetX == x and live.offsetY == y and #live.fileDataIDs == #files then
                    local matches = true
                    for i, file in ipairs(files) do
                        if ns.Plain(live.fileDataIDs[i]) ~= file then matches = false break end
                    end
                    if matches then
                        seen[area] = true
                        AddArea(masks, w, h, x, y, files, layer.tileWidth, layer.tileHeight)
                        break
                    end
                end
            end
        end
    end
    return masks
end

-- The chart and the minimap use the same zone coordinates. Intersect live
-- explored artwork with the visible area (plus one tile for dragging).
-- Its rectangle only limits work; the native texture's alpha clips the land.
function MapArt.OutingTerrain(mapID, layer, view)
    local extent, rows, _, catalog = OutingTerrainSource(mapID, layer)
    if not extent then return {} end
    local _, west, north, wide, tall = unpack(extent)
    local lw, lh = layer.layerWidth, layer.layerHeight
    local tw, th = lw / wide, lh / tall
    local left, right = math.max(0, view.left * lw - tw), math.min(lw, view.right * lw + tw)
    local top, bottom = math.max(0, view.top * lh - th), math.min(lh, view.bottom * lh + th)
    local pieces = {}
    for _, mask in ipairs(ExploredMasks(mapID, catalog, layer)) do
        local x0, y0 = math.max(left, mask.x), math.max(top, mask.y)
        local x1, y1 = math.min(right, mask.x + mask.w), math.min(bottom, mask.y + mask.h)
        if x1 > x0 and y1 > y0 then
            for y = math.floor(north + y0 / th), math.ceil(north + y1 / th) - 1 do
                local row = rows[y]
                if row then
                    for x = math.floor(west + x0 / tw), math.ceil(west + x1 / tw) - 1 do
                        local file = row[x - row[1] + 2]
                        if x >= row[1] and file and file > 0 then
                            pieces[#pieces + 1] = { file = file, mask = mask, clip = { x0, y0, x1, y1 },
                                x = (x - west) * tw, y = (y - north) * th, w = tw, h = th, fw = tw, fh = th }
                        end
                    end
                end
            end
        end
    end
    return pieces
end

-- The four-sided map fade is baked from the sheet-edge ramp. A full mask
-- avoids sampling a narrow cropped strip and turning it in the client.
function MapArt.NewFeather(parent)
    local mask = parent:CreateMaskTexture()
    local wrap = "CLAMPTOBLACKADDITIVE"
    if mask:SetTexture(ns.Style.JOURNAL_ART.mapFeather, wrap, wrap) == false then return end
    if mask.SetSnapToPixelGrid then
        mask:SetSnapToPixelGrid(false)
        mask:SetTexelSnappingBias(0)
    end
    mask:Show()
    return mask
end

-- The part of the art shown, in the layer's pixels: x0, y0, x1, y1. A
-- number is the old symmetric crop, that share of the edge cut all round; a
-- table is a window { x0, y0, x1, y1 } (a plate's close-up, JRN-21).
function MapArt.Window(layer, window)
    local LW, LH = layer.layerWidth, layer.layerHeight
    if type(window) == "table" then return window[1], window[2], window[3], window[4] end
    local crop = window or 0
    return crop * LW, crop * LH, (1 - crop) * LW, (1 - crop) * LH
end

local function BindMask(texture, mask)
    if not (texture.AddMaskTexture and texture.RemoveMaskTexture
            and texture.GetNumMaskTextures and texture.GetMaskTexture) then return false end
    if texture.mapArtMask ~= mask then
        if texture.mapArtMask then texture:RemoveMaskTexture(texture.mapArtMask) end
        texture:AddMaskTexture(mask)
        texture.mapArtMask = nil
    end
    -- Atlas pieces can also carry the fade around the edge of the chart.
    for i = 1, texture:GetNumMaskTextures() do
        if texture:GetMaskTexture(i) == mask then
            texture.mapArtMask = mask
            return true
        end
    end
    return false
end

-- Prints the pieces into the box mx, my, mw (its height follows) on a loose
-- sheet, showing `window` of the art (MapArt.Window), cut along the mesh
-- (`Split`, `Bend`, UI/Paper/Sheet.lua), each piece taking its part of its
-- file and its facet's light on the `tint`. The base's tiles come from
-- `tiles`, the explored areas' from `explored`, a pool drawn over it.
-- `open`: printed past the sheet's edge too (Split's `open`), where a
-- plate's picture is drawn round its window. Returns how many of each
-- were printed and whether all texture assignments succeeded.
-- A map treatment can reuse a printed tile's rectangle, UVs, tint and art layer.
-- A minimap piece can further restrict its bounds and supply an exploration mask.
function MapArt.Print(layer, pieces, window, mx, my, mw, tint, K, tiles, explored, open, sample)
    local Split, Bend = K.Split, K.Bend
    -- The part of the art shown, in its pixels, and its scale.
    local x0, y0, x1, y1 = MapArt.Window(layer, window)
    local scale = mw / (x1 - x0)
    local counts, loaded = { tiles = 0, explored = 0 }, true
    for _, p in ipairs(pieces) do
        local ix0, ix1 = math.max(p.x, x0), math.min(p.x + p.w, x1)
        local iy0, iy1 = math.max(p.y, y0), math.min(p.y + p.h, y1)
        if p.clip then
            ix0, ix1 = math.max(ix0, p.clip[1]), math.min(ix1, p.clip[3])
            iy0, iy1 = math.max(iy0, p.clip[2]), math.min(iy1, p.clip[4])
        end
        if ix1 > ix0 and iy1 > iy0 then
            local kind = p.explored and "explored" or "tiles"
            local pool = p.explored and explored or tiles
            counts[kind] = counts[kind] + 1
            local sx0, sy0 = mx + (ix0 - x0) * scale, my + (iy0 - y0) * scale
            local sx1, sy1 = mx + (ix1 - x0) * scale, my + (iy1 - y0) * scale
            Split(sx0, sy0, sx1, sy1, function(a, b, c, d, light)
                local piece = pool:Next()
                -- Leave blank paper while the new file loads. A reused
                -- slot must never carry its previous map into this crop.
                if piece.mapArtFile and piece.mapArtFile ~= p.file then piece:SetTexture(nil) end
                local visible = (not p.mask or BindMask(piece, p.mask)) and piece:SetTexture(p.file) ~= false
                if not visible and p.mask then piece:SetTexture(nil); piece:Hide() end
                if not visible then loaded = false end
                piece.mapArtFile = p.file
                local px0, px1 = x0 + (a - mx) / scale, x0 + (c - mx) / scale
                local py0, py1 = y0 + (b - my) / scale, y0 + (d - my) / scale
                local u0, u1, v0, v1 = (px0 - p.x) / p.fw, (px1 - p.x) / p.fw, (py0 - p.y) / p.fh, (py1 - p.y) / p.fh
                piece:SetTexCoord(u0, u1, v0, v1)
                piece:SetVertexColor(tint[1] * light, tint[2] * light, tint[3] * light)
                Bend(piece, a, b, c, d, not p.clip)
                if visible and sample then
                    sample(piece, p.file, a, b, c, d, u0, u1, v0, v1, light, tint, p.explored)
                end
            end, open)
        end
    end
    return counts.tiles, counts.explored, loaded
end

-- Both outing views print the same masked pieces. Placement follows the
-- camera and the paper of the caller, just like its illustrated chart.
function MapArt.TerrainPrinter(parent, place, pool, kit, tint)
    local maskPool = {}
    return function(mapID, layer, area, window, x, y, width)
        local used = 0
        if layer and area and parent.CreateMaskTexture then
            local pieces = MapArt.OutingTerrain(mapID, layer, area)
            local masks, printable = {}, {}
            local scale = width / (window[3] - window[1])
            for _, piece in ipairs(pieces) do
                local source = piece.mask
                local mask = masks[source]
                if mask == nil then
                    used = used + 1
                    mask = maskPool[used]
                    if not mask then
                        mask = parent:CreateMaskTexture()
                        if mask.SetBlockingLoadsRequested then mask:SetBlockingLoadsRequested(true) end
                        if mask.SetSnapToPixelGrid then
                            mask:SetSnapToPixelGrid(false)
                            mask:SetTexelSnappingBias(0)
                        end
                        maskPool[used] = mask
                    end
                    local wrap = "CLAMPTOBLACKADDITIVE"
                    if mask:SetTexture(source.file, wrap, wrap, "NEAREST") ~= false
                            and (not mask.GetTexture or ns.Plain(mask:GetTexture()) == source.file) then
                        mask:SetTexCoord(0, source.w / source.fw, 0, source.h / source.fh)
                        place(mask, x + (source.x - window[1]) * scale, y + (source.y - window[2]) * scale,
                            source.w * scale, source.h * scale)
                        mask:Show()
                    else
                        mask:Hide()
                        mask = false
                    end
                    masks[source] = mask
                end
                if mask then
                    piece.mask = mask
                    printable[#printable + 1] = piece
                end
            end
            MapArt.Print(layer, printable, window, x, y, width, tint, kit, pool, pool, true)
        end
        for i = used + 1, #maskPool do maskPool[i]:Hide() end
    end
end
