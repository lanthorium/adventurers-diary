local T = ...
local mock, Eq, Section = T.mock, T.Eq, T.Section
local ns = T.Boot()
local PvP = ns.WorldPvP

Section("PvP health is an unpredicted snapshot of the action moment")

local requestedPrediction
_G.UnitHealth = function(_, usePredicted)
    requestedPrediction = usePredicted
    return mock.health
end
mock.health, mock.healthMax = 318, 1000
Eq(PvP.ActionHealth(), 32, "round the readable health percentage")
Eq(requestedPrediction, false, "sample actual health rather than projected health")

mock.health = 770
Eq(PvP.ActionHealth(), 77, "healing replaces the earlier lower reading")
mock.health = mock.secret(770)
Eq(PvP.ActionHealth(), nil, "leave a secret value unreadable without reusing the last reading")
mock.health = 0
Eq(PvP.ActionHealth(), nil, "a dead player has no usable action health sample")
mock.health = 900
mock.healthMax = mock.secret(1000)
Eq(PvP.ActionHealth(), nil, "restricted maximum health leaves the sample unknown")
mock.healthMax = 0
Eq(PvP.ActionHealth(), nil, "a zero maximum cannot produce a percentage")
mock.healthMax = 899
Eq(PvP.ActionHealth(), nil, "an inconsistent pair cannot produce a percentage")

Section("a visible NPC must be engaged with the player at the action moment")

local MOB = { guid = "Creature-0-1-2-3-501-00000001", name = "Rotwood Gnoll", hostile = true }
local PET = { guid = "Creature-0-1-2-3-502-00000002", name = "Earthen Sentry", hostile = true }
mock.SetUnit("target", T.F.HOSTILE)
mock.SetUnit("nameplate1", PET)
mock.SetUnit("nameplate2", MOB)
local threat, victim, playerFighting, mobFighting = 2, true, true, true
_G.UnitAffectingCombat = function(unit)
    if unit == "player" then return playerFighting end
    return mobFighting
end
_G.UnitThreatSituation = function(unit, mob)
    if unit == "player" and (mob == "nameplate1" or mob == "nameplate2") then return threat end
end
_G.UnitIsUnit = function(unit, other)
    return (unit == "nameplate1target" or unit == "nameplate2target") and other == "player" and victim
end
_G.UnitPlayerControlled = function(unit) return unit == "nameplate1" end

local npc, name = PvP.ActionPvE()
Eq(npc, 501, "can identify an engaged creature on a plate while targeting a player")
Eq(name, "Rotwood Gnoll", "names the creature with direct threat evidence")

victim = false
Eq(PvP.ActionPvE(), nil, "threat without the creature targeting the player is insufficient")
victim = true
threat = 0
Eq(PvP.ActionPvE(), nil, "targeting the player alone is insufficient")
threat = mock.secret(2)
Eq(PvP.ActionPvE(), nil, "restricted threat stays unknown")
threat = 2
mobFighting = false
Eq(PvP.ActionPvE(), nil, "a creature out of combat cannot establish overlap")
mobFighting = true
playerFighting = false
Eq(PvP.ActionPvE(), nil, "the player must still be in combat")
playerFighting = true
mock.SetUnit("nameplate2", nil)
Eq(PvP.ActionPvE(), nil, "a player-controlled creature cannot establish a PvE fight")
