local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()
local Meter = ns.WorldPvP.Meter
local self, first, second = F.SELF.guid, F.HOSTILE.guid, F.STRANGER.guid
local kinds = { DamageTaken = 7, DamageDone = 0 }

local function Spell(name, amount, mob, pet, creature)
    return { spellID = 123, creatureName = creature or "",
        combatSpellDetails = { unitName = name, amount = amount, isMob = mob == true, isPet = pet == true } }
end

local sessions, spells, outgoing, sources, queried, queriedKinds
local own = { sourceGUID = self, isLocalPlayer = true, totalAmount = 100 }

local function Setup()
    _G.Enum = _G.Enum or {}
    _G.Enum.DamageMeterType = kinds
    sessions, spells, outgoing, sources, queried, queriedKinds = {}, {}, {}, { own }, nil, {}
    _G.C_DamageMeter = {
        GetAvailableCombatSessions = function() return sessions end,
        GetCombatSessionFromID = function(id, kind)
            Check(kind == kinds.DamageTaken or kind == kinds.DamageDone, "qualify only a directional damage kind")
            queried = id
            queriedKinds[kind] = id
            return { combatSources = sources, durationSeconds = 4 }
        end,
        GetCombatSessionSourceFromID = function(id, kind, guid)
            Eq(id, queried, "reuse the verified native session")
            Eq(queriedKinds[kind], id, "spell details belong to the same meter kind")
            Eq(guid, self, "always read the exact local player row")
            return { combatSpells = kind == kinds.DamageTaken and spells or outgoing }
        end,
    }
    mock.dead, mock.ghost, mock.inCombat = false, false, false
    mock.now = mock.now + 60
    mock.fire("DAMAGE_METER_RESET")
end

local function Begin()
    Meter.Snapshot()
    local fight = { started = mock.now, names = { ["Una Lowbank"] = first, ["Bram Redfen"] = second } }
    mock.inCombat = true
    Meter.Start(fight)
    return fight
end

local function Read(fight, polls)
    mock.inCombat = false
    mock.now = mock.now + 4
    fight.ended = mock.now
    local called, results, sessionID
    Meter.Finish(fight, function(values, id)
        Check(not called, "only one resolution for the fight")
        called, results, sessionID = true, values, id
    end)
    for _ = 1, polls or 6 do mock.RunTimers() end
    Check(called, "pending fight resolves")
    return results, sessionID
end

local function Fresh(id, duration, kind)
    sessions[#sessions + 1] = { sessionID = id, durationSeconds = duration or 4 }
    mock.fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", kind or kinds.DamageTaken, id)
end

Section("PvP meter recognises a direct attacker during mixed PvE without using the target")
Setup()
local fight = Begin()
spells = {
    Spell("Grunter", 90, true), Spell("Una Lowbank", 32), Spell("Bram Redfen", 15),
    Spell("Una Lowbank", 60, false, true), Spell("Bram Redfen", 60, false, false, "Large cat"),
    Spell("Una", 18), Spell("Una Lowbank-OtherRealm", 18),
}
Fresh(2)
local result, id = Read(fight)
Eq(id, 2, "native session identity is retained")
Eq(result and result[first] and result[first].amount, 32, "incoming damage is attributed by exact identity")
Eq(result and result[first] and result[first].spells[123], 32, "the native spell is attributable")
Eq(result and result[second] and result[second].amount, 15, "another attacker remains separate")

Section("PvP meter binds outgoing damage to the local player and exact opponents in the same session")
Setup()
fight = Begin()
outgoing = { Spell("Una Lowbank", 21), Spell("A mob", 30, true), Spell("Bram Redfen", 50, false, false, "Large cat") }
Fresh(2, 4, kinds.DamageDone)
result, id = Read(fight)
Eq(id, 2, "outgoing-only combat can have positive evidence")
Eq(result and result[first] and result[first].dealt, 21, "the native spell target gets the dealt damage")
Eq(result[first].amount, nil, "outgoing damage does not prove that the opponent hit back")
Eq(result[second], nil, "pet damage does not prove personal participation")
Eq(queriedKinds[kinds.DamageTaken], nil, "do not query a damage kind with no observed update")

Setup()
fight = Begin()
outgoing = { Spell("Una Lowbank", 21), Spell("Bram Redfen", 55) }
spells = { Spell("Una Lowbank", 32) }
Fresh(3, 4, kinds.DamageDone)
mock.fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", kinds.DamageTaken, 3)
result = Read(fight, 1)
Eq(result and result[first] and result[first].dealt, 21, "dealt damage stays directional")
Eq(result and result[first] and result[first].amount, 32, "received damage stays directional")
Eq(result and result[second] and result[second].dealt, 55, "another outgoing opponent stays separate")
Eq(result[second].amount, nil, "the opponent's own damage remains unsupported")

Setup()
fight = Begin()
spells, outgoing = { Spell("Una Lowbank", 32) }, { Spell("Una Lowbank", 21) }
Fresh(3)
mock.inCombat = false
mock.now = mock.now + 4
fight.ended = mock.now
local reports = 0
Meter.Finish(fight, function(contacts)
    reports = reports + 1
    result = contacts
end)
mock.RunTimers()
Eq(reports, 0, "the first ready side gives a supported unannounced side one additional poll")
Eq(queriedKinds[kinds.DamageDone], nil, "wait for the outgoing update before querying")
mock.fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", kinds.DamageDone, 3)
mock.RunTimers()
Eq(reports, 1, "the late side completes the original encounter once")
Eq(result and result[first] and result[first].amount, 32, "the original incoming evidence is preserved")
Eq(result and result[first] and result[first].dealt, 21, "the delayed outgoing evidence is captured")

Setup()
fight = Begin()
spells, outgoing = { Spell("Una Lowbank", 32) }, mock.secret({})
Fresh(3, 4, kinds.DamageDone)
mock.fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", kinds.DamageTaken, 3)
result = Read(fight)
Eq(result and result[first] and result[first].amount, 32, "unreadable outgoing details do not erase incoming evidence")
Eq(result[first].dealt, nil, "unreadable outgoing details stay unknown")

Setup()
fight = Begin()
outgoing, spells = { Spell("Una Lowbank", 21) }, { Spell("Una Lowbank", 32) }
Fresh(4, 4, kinds.DamageDone)
Fresh(5)
Eq(Read(fight), nil, "neither direction resolves two distinct native sessions")
Eq(queried, nil, "no lookup uses an ambiguous native session")

Section("normal event capture saves an untargeted attacker and no PvE bystander")
do
    Setup()
    local route = assert(ns.Journey.Begin(self, mock.now - 5, 25, 1424))
    mock.SetUnit("target", nil)
    mock.SetUnit("nameplate8", F.HOSTILE)
    mock.SetUnit("nameplate9", F.STRANGER)
    mock.inCombat = true
    mock.fire("PLAYER_REGEN_DISABLED")
    spells = { Spell("Grunter", 90, true), Spell("Romulus Lupa", 32) }
    Fresh(7)
    mock.now = mock.now + 4
    mock.inCombat = false
    mock.fire("PLAYER_REGEN_ENABLED")
    for _ = 1, 6 do mock.RunTimers() end
    local contacts = ns.Journey.List(route, ns.WorldPvP.contacts)
    Eq(#contacts, 1, "a known nameplate that did nothing is absent from the outing")
    local contact = contacts[1]
    Check(contact and contact.guid == first and contact.damageTaken == 32 and contact.survived,
        "the attributed untargeted attack is saved by ordinary combat events")
    Eq(contact.meterSession, 7, "the native source window is saved for exact correlation")
    Eq(contact.healthAtPct, nil, "meter damage gives no observed health")
    Eq(contact.incomingInterrupt, nil, "meter damage gives no interrupt or opening")
    mock.SetUnit("nameplate8", nil)
    mock.SetUnit("nameplate9", nil)
end

Section("PvP meter checks all actor fields before using a number or a name")
Setup()
fight = Begin()
spells = {
    Spell(mock.secret("Una Lowbank"), 32),
    Spell("Una Lowbank", mock.secret(32)),
    Spell("Una Lowbank", 32, false, false, mock.secret("")),
    Spell("Bram Redfen", 7),
}
spells[4].combatSpellDetails.isMob = mock.secret(false)
Fresh(2)
result = Read(fight)
Check(not result or next(result) == nil, "unreadable actor fields cannot name an attacker")

Section("PvP meter leaves old sessions, overlapping sessions and ambiguous sources unclaimed")
Setup()
sessions = { { sessionID = 1, durationSeconds = 4 } }
fight = Begin()
mock.fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", kinds.DamageTaken, 1)
Eq(Read(fight), nil, "the previous session cannot stand in for the fight")
Eq(queried, nil, "do not request an old session")

Setup()
fight = Begin()
Fresh(2)
Fresh(3)
Eq(Read(fight), nil, "two updated sessions cannot both be this fight")
Eq(queried, nil, "do not guess a session")

Setup()
fight = Begin()
spells = { Spell("Una Lowbank", 32) }
Fresh(2)
sessions = {}
Fresh(3)
Eq(Read(fight), nil, "an expired new session does not resolve competing session updates")
Eq(queried, nil, "the newer update does not establish a unique fight")

Setup()
fight = Begin()
fight.names["Una Lowbank"] = false
spells = { Spell("Una Lowbank", 1), Spell("Bram Redfen", 0), Spell("Branna", 3) }
Fresh(4)
result = Read(fight)
Check(not result or next(result) == nil, "ambiguous names, absent identities and no positive damage stay unclaimed")

Setup()
fight = Begin()
sources = { { sourceGUID = first, isLocalPlayer = true, totalAmount = 50 } }
spells = { Spell("Una Lowbank", 32) }
Fresh(5)
Eq(Read(fight), nil, "another player's recipient row is never used")

Setup()
fight = Begin()
spells = { Spell("Una Lowbank", 32) }
Fresh(6, 50)
Eq(Read(fight), nil, "a session lasting longer than the fight is not attributed")

Setup()
fight = Begin()
spells = { Spell("Una Lowbank", 32) }
Fresh(7)
Meter.Cancel(fight)
Eq(Read(fight), nil, "a cancelled fight remains unclaimed")
