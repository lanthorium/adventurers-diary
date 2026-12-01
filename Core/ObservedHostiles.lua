-- A nameplate says a creature is visible, but supplies no distance. Keep
-- only the hostile creatures the client also places within a readable range.
local _, ns = ...

local LIMIT = 8

local function Position(unit)
    local y, x, z, world = UnitPosition(unit)
    x, y, z, world = ns.Plain(x), ns.Plain(y), ns.Plain(z), ns.Plain(world)
    if type(x) == "number" and type(y) == "number" and type(z) == "number" and type(world) == "number" then
        return x, y, z, world
    end
end

-- Results are local to this observation. The GUID is for deduplication
-- in memory and is not written into the diary.
function ns.ObservedHostiles(radius)
    local nearby = {}
    if not (UnitExists and UnitGUID and UnitCanAttack and UnitReaction and UnitIsDeadOrGhost) then return nearby end
    local seen, readPlayer = {}, false
    local x, y, z, world
    local function Distance(unit)
        if UnitDistanceSquared then
            local squared, checked = UnitDistanceSquared(unit)
            squared = ns.Plain(squared)
            if ns.Plain(checked) == true and type(squared) == "number" and squared >= 0 then
                return math.sqrt(squared)
            end
        end
        if not UnitPosition then return end
        if not readPlayer then
            x, y, z, world = Position("player")
            readPlayer = true
        end
        if not world then return end
        local ux, uy, uz, instance = Position(unit)
        if instance == world then
            local dx, dy, dz = ux - x, uy - y, uz - z
            return math.sqrt(dx * dx + dy * dy + dz * dz)
        end
    end
    local function Read(unit)
        if ns.Plain(UnitExists(unit)) ~= true or UnitIsVisible and ns.Plain(UnitIsVisible(unit)) ~= true then return end
        local guid = ns.Plain(UnitGUID(unit))
        if type(guid) ~= "string" or seen[guid] or guid:sub(1, 9) ~= "Creature-" then return end
        local npcID = ns.NpcID(guid)
        if not npcID or ns.Plain(UnitCanAttack("player", unit)) ~= true
            or ns.Plain(UnitIsDeadOrGhost(unit)) ~= false then return end
        local reaction = ns.Plain(UnitReaction(unit, "player"))
        if type(reaction) ~= "number" or reaction >= 4 then return end
        local distance = Distance(unit)
        if not (distance and distance <= radius) then return end
        seen[guid] = true
        local name = ns.Plain(UnitName and UnitName(unit))
        local level = ns.Plain(UnitLevel and UnitLevel(unit))
        nearby[#nearby + 1] = { guid = guid, npcID = npcID, unit = unit, distance = distance,
            name = type(name) == "string" and name ~= "" and name ~= UNKNOWNOBJECT and name or nil,
            level = type(level) == "number" and level > 0 and level or nil }
        if #nearby == LIMIT then return true end
    end
    if not Read("target") then ns.Units.Each(ns.Units.Plates, Read) end
    return nearby
end