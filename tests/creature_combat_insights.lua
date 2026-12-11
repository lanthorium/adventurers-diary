local T = ...
local ns, mock, F = T.Boot(), T.mock, T.F
local Check, Eq, Section = T.Check, T.Eq, T.Section
local History, owner = ns.CreatureHistory, ns.ownGUID
local wolf = { npcID = 62101, name = "Frostfen Wolf" }
local hare = { npcID = 62102, name = "Frostfen Hare" }
local knownPlayer = F.Like(F.SELF, { level = 30 })
mock.SetUnit("player", knownPlayer)
mock.fire("PLAYER_ENTERING_WORLD", true, false)
mock.RunTimers()

local function Source(creature, i)
    return ("Creature-0-1-2-3-%d-%x"):format(creature.npcID, i)
end
local function Aim(creature, i, threat)
    local guid = Source(creature, i)
    mock.SetUnit("target", { guid = guid, name = { creature.name }, isPlayer = false, hostile = true })
    mock.SetUnit("targettarget", threat and knownPlayer or F.FRIEND)
    return guid
end
_G.UnitThreatSituation = function(_, token) return token == "target" and 3 or nil end
_G.UnitIsUnit = function(a, b) return UnitGUID(a) ~= nil and UnitGUID(a) == UnitGUID(b) end
local function Read(creature)
    local profile = History.Get(creature.npcID)
    return History.CombatInsights and History.CombatInsights(owner, creature.npcID, profile and profile.encounters or {})
        or { sections = {} }
end
local function Stat(creature, key)
    for _, section in ipairs(Read(creature).sections) do
        for _, row in ipairs(section.rows) do if row.key == key then return row end end
    end
end

Section("lifetime counts keep confirmed actors and unique corpses separate")
mock.zone, mock.mapID = "Frostfen", 1412
local reused = Aim(wolf, 1, true)
mock.fire("PARTY_KILL", owner, reused)
mock.now = mock.now + 1801
mock.fire("PARTY_KILL", owner, reused)
mock.SetUnit("party1", F.FRIEND)
mock.groupSize = 2
mock.fire("GROUP_ROSTER_UPDATE")
local ally = Aim(wolf, 2, true)
mock.fire("PARTY_KILL", F.FRIEND.guid, ally)
mock.groupSize = 0
mock.SetUnit("party1", nil)
mock.fire("GROUP_ROSTER_UPDATE")
mock.zone, mock.mapID = "Redbank", 1413
mock.now = mock.now + 10
mock.fire("PARTY_KILL", owner, Aim(wolf, 3, true))
mock.fire("PARTY_KILL", owner, Aim(hare, 1, true))
History.Record(wolf, { kind = "kill", time = mock.now, me = F.GARRICK.guid, source = Source(wolf, 70),
    partyKill = true, personal = true })
History.Record(wolf, { kind = "kill", time = mock.now - 1, me = owner, personal = true })
Check(Stat(wolf, "combat-personal"), "owner-bound kill statistics are available")
Eq(Stat(wolf, "combat-personal").title, "2 personal defeats", "an alias receipt and an unattributed victory add no defeats")
Eq(Stat(wolf, "combat-party").title, "1 party defeat", "the other player's kill is listed separately")
Eq(Stat(wolf, "combat-zone:1412").title, "Frostfen", "the zone keeps the recorded name")
Eq(Stat(wolf, "combat-zone:1413").detail, "1 personal defeat", "the zone has its own count")
Eq(Stat(wolf, "combat-first").detail, "Level 30", "the first exact personal kill retains its actual character level")
Check(not Read(wolf).line, "a low routine tally stays out of the tooltip")

Section("a real contact and victory bound a survivable, ungrouped timed fight")
local function Fight(creature, spawn, seconds, health, threat, other)
    local guid = Aim(creature, spawn, threat)
    mock.health, mock.healthMax = 100, 100
    mock.inCombat = true
    mock.fire("PLAYER_REGEN_DISABLED")
    mock.now = mock.now + seconds
    if other then
        Aim(hare, spawn, true)
        mock.fire("PLAYER_TARGET_CHANGED")
    end
    mock.fire("PARTY_KILL", owner, guid)
    mock.health = health
    mock.now = mock.now + 1
    mock.inCombat = false
    mock.fire("PLAYER_REGEN_ENABLED")
end
Fight(wolf, 4, 18, 30, true)
Fight(wolf, 5, 12, 6, true)
Fight(wolf, 6, 2, 1, false)
Fight(wolf, 7, 3, 1, true, true)
Check(Stat(wolf, "combat-speed"), "readable exact wins retain their elapsed time")
Eq(Stat(wolf, "combat-speed").detail, "About 12 seconds", "a selected bystander and multi-foe fight cannot set the record")
Eq(Stat(wolf, "combat-health").detail, "6% health left", "the lowest confirmed survival only uses an attributable fight")
Eq(Read(wolf).line, "I survived a fight with one of these at 6% health.", "the close call becomes one fact")

Section("the comeback uses two recorded levels and never the delayed recap level")
local death = { time = mock.now, where = ns.Where() }
ns.Fire("SD_YOU_DIED", death)
knownPlayer.level = 34
mock.SetUnit("player", knownPlayer)
ns.Fire("SD_DEATH_RECAP", death, { npcID = wolf.npcID, name = wolf.name })
mock.now = mock.now + 60
mock.fire("PARTY_KILL", owner, Aim(wolf, 8, true))
Eq(Stat(wolf, "combat-comeback").detail, "Died at level 30, won at level 34", "each level comes from the right encounter")
Eq(Read(wolf).line, "One killed me at level 30. I brought one down at level 34.", "the documented reversal leads the tooltip")
Eq(table.concat(mock.UnitTooltip(Source(wolf, 8))), Read(wolf).line,
    "the unit tooltip still shows a comeback supported by progression")

Section("the most-hunted creature earns a historical rank")
for i = 1, 12 do
    mock.now = mock.now + 1
    mock.fire("PARTY_KILL", owner, Aim(hare, i + 20, true))
end
Eq(Stat(hare, "combat-rank").detail, "1 of 2 creatures with personal defeats", "rank compares the same owner's recorded counts")
Eq(Read(hare).line, "I brought down 13 of these, more than any other creature in my diary.", "a clear personal record earns the tooltip")
Eq(table.concat(mock.UnitTooltip(Source(hare, 32))), Read(hare).line,
    "the ordinary unit tooltip realises the rank as one line")

Section("known defeats and comparative rank have separate archive requirements")
local retained = ns.History.RetainedDomain
ns.History.RetainedDomain = function(guid, domain, options)
    local records, complete = retained(guid, domain, options)
    return records, domain ~= "creatures" and complete
end
ns.History.Invalidate()
Eq(Stat(hare, "combat-personal").title, "13 personal defeats", "the known count survives an unavailable archive")
Check(not Stat(hare, "combat-rank") and not Read(hare).line, "incomplete species history cannot supply a comparative rank")
ns.History.RetainedDomain = retained

Section("an earlier victory with no saved level rules out a later progression claim")
local boar = { npcID = 62103, name = "Briarfen Boar" }
History.Record(boar, { kind = "death", me = owner, time = mock.now - 120, zone = "Redbank", playerLevel = 30 })
History.Record(boar, { kind = "kill", me = owner, time = mock.now - 60, zone = "Redbank",
    partyKill = true, personal = true, source = Source(boar, 1) })
History.Record(boar, { kind = "kill", me = owner, time = mock.now, zone = "Redbank", playerLevel = 34,
    partyKill = true, personal = true, source = Source(boar, 2) })
Eq(table.concat(mock.UnitTooltip(Source(boar, 2))), "One slew me in Redbank.",
    "a recorded win at a higher level cannot stand in for the earlier win")
Eq(Stat(boar, "combat-personal").title, "2 personal defeats", "both victories count")
Eq(Stat(boar, "combat-comeback"), nil, "the first victory needs its own recorded level")

mock.now = mock.now + 600
History.Record(boar, { kind = "death", me = owner, time = mock.now - 60, zone = "Redbank", playerLevel = 34 })
History.Record(boar, { kind = "kill", me = owner, time = mock.now, zone = "Redbank",
    partyKill = true, personal = true, source = Source(boar, 3) })
History.Record(boar, { kind = "kill", me = owner, time = mock.now, zone = "Redbank", playerLevel = 35,
    partyKill = true, personal = true, source = Source(boar, 4) })
Eq(Stat(boar, "combat-comeback"), nil, "simultaneous victories with different level evidence cannot establish progression")
