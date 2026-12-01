-- Rare kills capture (Kind.lua). PARTY_KILL gives attacker and victim GUIDs
-- (Session 1, even under combat lockdown), but no classification: that has
-- to come off a unit token still pointing at the corpse.
--
-- Was a part of Capture/Together.lua. PARTY_KILL is heard by World PvP's
-- capture, this file, Hunts' and the witnesses' (both after Capture/), and
-- the TOC lists this file right after World PvP's, so the order is the
-- old one. None reads what another writes anyway: World PvP takes only
-- players, this only creatures.

local addonName, ns = ...

local RARE_KINDS = { rare = true, rareelite = true, worldboss = true }
local recent = {}
local REPEAT_SECONDS = 5

-- The plates come last, after every token the user points at on purpose.
local VICTIM_UNITS = { "target", "focus", "mouseover" }
for i = 1, 5 do VICTIM_UNITS[#VICTIM_UNITS + 1] = "boss" .. i end

local function FindUnit(guid)
    local function On(unit)
        if ns.Plain(UnitExists(unit)) == true and ns.Plain(UnitGUID(unit)) == guid then return unit end
    end
    return ns.Units.Each(VICTIM_UNITS, On) or ns.Units.Each(ns.Units.Plates, On)
end

-- Kills count as together only for participants grouped right now
-- (Sessions.Rare).
local function Grouped(guid)
    return ns.Roster.Has(guid)
end

local function VisibleGroup()
    local visible = {}
    if UnitIsVisible then
        ns.Units.Each(ns.Units.Group(), function(unit)
            local guid = ns.PlayerGUIDFromUnit(unit, { visible = true })
            if guid then visible[guid] = true end
        end)
    end
    return function(guid) return visible[guid] == true end
end

ns.On("PARTY_KILL", function(_, attacker, victim)
    attacker = ns.SafeGUID(attacker)
    if not attacker or not (attacker == ns.ownGUID or ns.Roster.Has(attacker)) then return end
    local session = ns.Sessions.Current()
    if not session and attacker ~= ns.ownGUID then return end

    victim = ns.Plain(victim)
    local npcID = ns.NpcID(victim)
    if not npcID then return end

    local unit = FindUnit(victim)
    local kind = unit and UnitClassification and ns.Plain(UnitClassification(unit))
    if not kind or not RARE_KINDS[kind] then return end

    local name = ns.Plain((UnitName(unit)))
    local at = ns.Now()
    for guid, when in pairs(recent) do
        if at < when or at - when > REPEAT_SECONDS then recent[guid] = nil end
    end
    if recent[victim] then return end
    if session then
        local n, written = ns.Sessions.Rare({ name = name, npcID = npcID, kind = kind },
            Grouped, VisibleGroup(), attacker)
        ns.Rares.MemorableSaved(session, written, attacker, victim)
        if n > 0 then recent[victim] = at; return end
    end

    local j = attacker == ns.ownGUID and not ns.InBattleground() and ns.Journey.Kept()
    if not j or type(name) ~= "string" or not name:find("%S") then return end
    local where = ns.Where()
    if where.instanceID or not where.mapID then return end
    if ns.Rares.Add(j, name, npcID, kind, at, where) then recent[victim] = at end
end)

ns.On("PLAYER_ENTERING_WORLD", function() wipe(recent) end)
