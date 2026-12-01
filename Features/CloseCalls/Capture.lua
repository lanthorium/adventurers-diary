-- A mapped fight that the player was observed to leave alive. It stays
-- on the Day map until the player chooses to mark it as a close call.
local _, ns = ...
local Journey, CloseCalls = ns.Journey, ns.CloseCalls

local RANKS = { elite = true, rare = true, rareelite = true, worldboss = true }
local fight

local function Target()
    if not fight or ns.Plain(UnitCanAttack("player", "target")) ~= true then return end
    local guid = ns.Plain(UnitGUID("target"))
    local npcID = ns.NpcID(guid)
    if not npcID or fight.seen[guid] then return end
    local name = ns.Plain((UnitName("target")))
    if type(name) ~= "string" or name == "" then return end
    ns.CreatureNames.Note(npcID, name)
    -- A selected creature need not be in the fight. Require readable
    -- threat and the player as that creature's current target.
    local threat = UnitThreatSituation and ns.Plain(UnitThreatSituation("player", "target"))
    if type(threat) ~= "number" or threat <= 0
        or not UnitIsUnit or ns.Plain(UnitIsUnit("targettarget", "player")) ~= true then return end
    fight.foes = fight.foes + 1
    local kind = fight.kinds[npcID]
    if not kind then
        local level = ns.Plain(UnitLevel("target"))
        local rank = UnitClassification and ns.Plain(UnitClassification("target"))
        kind = { n = 0, name = name, level = type(level) == "number" and level ~= 0 and level or nil,
            rank = RANKS[rank] and rank or nil }
        fight.kinds[npcID] = kind
    end
    kind.n = kind.n + 1
    fight.seen[guid] = { npcID = npcID, name = kind.name, rank = kind.rank }
end

local function Main(kinds)
    local best, npcID
    for id, kind in pairs(kinds) do
        if not best or kind.n > best.n or (kind.n == best.n and id < npcID) then best, npcID = kind, id end
    end
    return npcID, best
end

ns.On("PLAYER_REGEN_DISABLED", function()
    local j = Journey.Kept()
    if fight or not j or ns.InBattleground() or ns.Duelling() then return end
    if IsInInstance and ns.Plain((IsInInstance())) == true then return end
    fight = { j = j, started = ns.Now(), seen = {}, foes = 0, kinds = {} }
    Target()
end)

ns.On("PLAYER_TARGET_CHANGED", Target)
ns.On("UNIT_THREAT_SITUATION_UPDATE", function(_, unit)
    unit = ns.Plain(unit)
    if unit == "player" or unit == "target" then Target() end
end)

local function BreakFight()
    fight = nil
end
ns.On("SD_DUEL_FINISHED", BreakFight)
ns.On("SD_YOU_DIED", BreakFight)
ns.On("PLAYER_ENTERING_WORLD", BreakFight)

ns.On("PLAYER_REGEN_ENABLED", function()
    local f = fight
    fight = nil
    if not f or Journey.Kept() ~= f.j or ns.Duelling() or ns.InBattleground()
        or ns.Plain(UnitIsDeadOrGhost("player")) ~= false then return end
    local where = Journey.Spot()
    if not (where.mapID and where.x and where.y) then return end
    local now, level = ns.Now(), ns.Plain(UnitLevel("player"))
    local npcID, foe = Main(f.kinds)
    local record = CloseCalls.RecordFight(f.j, { t = now, seconds = math.max(0, now - f.started),
        level = type(level) == "number" and level or nil, npcID = npcID, name = foe and foe.name,
        rank = foe and foe.rank, foeLevel = foe and foe.level, foes = f.foes > 1 and f.foes or nil }, where)
    ns.Fire("SD_FIGHT_SURVIVED", record, f.seen)
end)

ns.On("SD_SETTING_CHANGED", function(_, key, value)
    if key == "keepRoute" and not value then BreakFight() end
end)
