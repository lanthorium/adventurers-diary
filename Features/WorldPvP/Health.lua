local _, ns = ...
local WorldPvP = ns.WorldPvP
local DIRECT_UNITS = { "target", "focus", "mouseover" }

local function Read(fn, ...)
    if not fn then return end
    local ok, value = pcall(fn, ...)
    if ok then return ns.Plain(value) end
end

-- Only timed actions can use this snapshot. UnitHealth may be secret in
-- Forever. An action-time sample cannot establish health before a hit.
function WorldPvP.ActionHealth()
    local health = Read(UnitHealth, "player", false)
    if type(health) ~= "number" then return end
    local maximum = Read(UnitHealthMax, "player")
    if type(maximum) == "number" and maximum < math.huge and health > 0 and health <= maximum then
        return math.max(1, math.floor(health / maximum * 100 + 0.5))
    end
end

local function EngagedCreature(unit)
    if Read(UnitExists, unit) ~= true then return end
    local guid = Read(UnitGUID, unit)
    if type(guid) ~= "string" or guid:sub(1, 9) ~= "Creature-" then return end
    local npc = ns.NpcID(guid)
    if npc and Read(UnitPlayerControlled, unit) == false and Read(UnitCanAttack, "player", unit) == true
        and Read(UnitAffectingCombat, unit) == true and Read(UnitIsDeadOrGhost, unit) == false
        and Read(UnitIsUnit, unit .. "target", "player") == true then
        local threat = Read(UnitThreatSituation, "player", unit)
        if type(threat) == "number" and threat > 0 then return { unit = unit, npc = npc } end
    end
end

-- Positive threat and the creature's current target establish overlap even
-- when the player's own selected target is the hostile player.
function WorldPvP.ActionPvE()
    if Read(UnitAffectingCombat, "player") ~= true then return end
    local engaged = ns.Units.Each(DIRECT_UNITS, EngagedCreature) or ns.Units.Each(ns.Units.Plates, EngagedCreature)
    if not engaged then return end
    local name = Read(UnitName, engaged.unit)
    return engaged.npc, type(name) == "string" and name ~= "" and name ~= UNKNOWNOBJECT and name or nil
end
