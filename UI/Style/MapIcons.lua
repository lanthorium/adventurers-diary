-- The diary's original map artwork, packed in reading order in four
-- columns. See Art/Journal/map-icons.tga. Native glyphs and engraved
-- shapes cover clients that cannot apply the supplied artwork.
local addonName, ns = ...
local Style = ns.Style
local SHEET = "Interface\\AddOns\\" .. addonName .. "\\Art\\Journal\\map-icons.tga"

local CELLS = {
    dungeon = 2, boss = 3,
    death = 4, boat = 5, flight = 6, quest = 7,
    sighting = 8, level = 9, loot = 10, fight = 11,
    meeting = 12, rest = 13, note = 14, tame = 15,
}

-- Atlas names in Forever's UiTextureAtlasMember table.
local CLIENT = {
    boat = "Ships_CargoShip-Map",
    boss = "DungeonSkull",
    death = "poi-graveyard-neutral",
    dungeon = "dungeon",
    flight = "TaxiNode_Neutral",
    level = "levelup-icon-arrow",
    loot = "VignetteLoot",
    quest = "QuestTurnin",
    sighting = "WhiteDotCircle-RaidBlips",
}

local function Paint(texture, index)
    if index == nil or texture:SetTexture(SHEET) ~= true then return false end
    local col, row = index % 4, math.floor(index / 4)
    texture:SetTexCoord(col / 4, (col + 1) / 4, row / 4, (row + 1) / 4)
    return true
end

local function SetAtlas(texture, atlas)
    if not (atlas and texture.SetAtlas and C_Texture and C_Texture.GetAtlasInfo) then return false end
    local ok, info = pcall(C_Texture.GetAtlasInfo, atlas)
    if not ok or not info then return false end
    local applied, result = pcall(texture.SetAtlas, texture, atlas, false, nil, true)
    return applied and result ~= false
end

function Style.MapIcon(texture, key, r, g, b, a)
    local painted = Paint(texture, CELLS[key])
    if not painted and not SetAtlas(texture, CLIENT[key]) then return false end
    r, g, b = r or 1, g or 1, b or 1
    if not painted and key == "sighting" then
        local ink = Style.RUBRIC
        r, g, b = r * ink[1], g * ink[2], b * ink[3]
    end
    texture:SetVertexColor(r, g, b, a or 1)
    return true
end

local NUMBERED = "UI-QuestPoi-QuestNumber"
local SELECTED = "UI-QuestPoi-QuestNumber-SuperTracked"

-- Painted number plates make the stop sequence legible on both parchment
-- and terrain. Callers keep a light rim behind the ink version.
function Style.MapPin(texture, selected)
    if Paint(texture, selected and 1 or 0) or SetAtlas(texture, selected and SELECTED or NUMBERED) then
        texture:SetVertexColor(1, 1, 1, 1)
        return true
    end
    local ink = selected and Style.RUBRIC or Style.INK_STRONG
    texture:SetTexCoord(0, 1, 0, 1)
    Style.Disc(texture, ink[1], ink[2], ink[3], 1)
    return false
end

function Style.MapPinText(selected, artwork)
    if selected and artwork then return 0.20, 0.11, 0.03 end
    return 1, 0.96, 0.84
end
