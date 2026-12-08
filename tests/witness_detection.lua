-- Attributed interventions and continuous witnessing, driven through the
-- same public events as the client. All names and GUIDs are synthetic.
local T = ...
local mock, F, Eq, Check, Section = T.mock, T.F, T.Eq, T.Check, T.Section
local ns = T.Boot()
local W = ns.Witnesses
local SELF, FRIEND, STRANGER = F.SELF, F.FRIEND, F.STRANGER
local FOE = "Creature-0-4615-1-832-2955-00004B69A3"
local OTHER = "Creature-0-4615-1-832-2955-00004B69A4"
local catalog, data, reads = {}, {}, 0
local HEAL, ABSORB, DISPEL = 2, 4, 6
Enum.DamageMeterType = { HealingDone = HEAL, Absorbs = ABSORB, Dispels = DISPEL, DamageTaken = 7, Deaths = 9 }
Enum.DamageMeterSessionType = { Current = 1 }
_G.C_DamageMeter = {
    GetAvailableCombatSessions = function()
        local list = {}
        for id, duration in pairs(catalog) do list[#list + 1] = { sessionID = id, durationSeconds = duration } end
        return list
    end,
    GetCombatSessionFromID = function(id, kind)
        reads = reads + 1
        if mock.inCombat then return mock.secret({}) end
        local sources = {}
        for guid, actor in pairs(data[id] and data[id][kind] or {}) do
            sources[#sources + 1] = { sourceGUID = guid, sourceCreatureID = actor.creature,
                isLocalPlayer = guid == SELF.guid, totalAmount = 50 }
        end
        return { combatSources = sources, durationSeconds = catalog[id] }
    end,
    GetCombatSessionSourceFromID = function(id, kind, guid)
        if mock.inCombat then return mock.secret({}) end
        local actor = data[id] and data[id][kind] and data[id][kind][guid]
        return { combatSpells = actor and actor.spells or {} }
    end,
}

_G.GetTime = function() return mock.now end
_G.UnitAffectingCombat = function(unit)
    if unit == "player" then return mock.inCombat end
    local def = mock.units[unit]
    if def and def.combat ~= nil then return def.combat end
    return false
end
_G.UnitIsDeadOrGhost = function(unit)
    if unit == "player" then return mock.dead or mock.ghost end
    local def = mock.units[unit]
    if def and def.dead ~= nil then return def.dead end
    return false
end
_G.UnitIsAFK = function(unit)
    local def = mock.units[unit]
    if def and def.afk ~= nil then return def.afk end
    return false
end

local function Copy(def, extra)
    local result = {}
    for k, v in pairs(def) do result[k] = v end
    for k, v in pairs(extra or {}) do result[k] = v end
    return result
end

local function Fresh()
    mock.timers = {}
    T.BlankDiary()
    ns.db.journey = {}
    ns.Roster.Update({}, true, false)
    mock.ClearUnits()
    mock.SetUnit("player", SELF)
    mock.inCombat, mock.dead, mock.ghost, mock.feigning = false, false, false, false
    mock.now = mock.now + 100
    catalog, data, reads = { [10] = 40 }, {}, 0
    ns.Fire("SD_DIARY_CHANGED")
end

local function Actor(def, extra, target)
    mock.SetUnit("nameplate1", Copy(def, extra))
    mock.SetUnit("nameplate1target", target)
    mock.fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
end

local function Threat(guid, extra)
    mock.SetUnit("target", Copy({ guid = guid or FOE, name = { "Plainstrider" }, isPlayer = false,
        hostile = true, combat = true }, extra))
    mock.SetUnit("targettarget", SELF)
    mock.fire("PLAYER_TARGET_CHANGED")
end

local function Start()
    mock.inCombat = true
    mock.fire("PLAYER_REGEN_DISABLED")
end

local function Pass(n)
    for _ = 1, n do mock.now = mock.now + 1; ns._test.WitnessesScan() end
end

local function Flush()
    for _ = 1, 8 do mock.RunTimers() end
end

local function End()
    mock.inCombat = false
    mock.fire("PLAYER_REGEN_ENABLED")
    Flush()
end

local function Die()
    mock.dead = true
    mock.fire("PLAYER_DEAD")
    mock.inCombat = false
    mock.fire("PLAYER_REGEN_ENABLED")
    Flush()
end

local function Row(guid, kind) return ns._test.LatestInteraction(guid or FRIEND.guid, kind or W.AID) end
local function Count(guid) return #(ns.Interactions.For(guid or FRIEND.guid) or {}) end

local function Spell(kind, amount, opts)
    opts = opts or {}
    local id, guid = opts.session or 11, opts.guid or FRIEND.guid
    data[id] = data[id] or {}
    data[id][kind] = data[id][kind] or {}
    local actor = data[id][kind][guid] or { spells = {}, creature = opts.sourceCreature }
    data[id][kind][guid] = actor
    local detail = { unitName = opts.target or SELF.name[1], isPet = false, isMob = false, amount = amount }
    for k, v in pairs(opts.detail or {}) do detail[k] = v end
    actor.spells[#actor.spells + 1] = { spellID = opts.spell or (1000 + kind), creatureName = opts.pet or "",
        totalAmount = opts.total or amount, combatSpellDetails = opts.details or detail }
    return actor.spells[#actor.spells]
end

local function Session(id, duration)
    catalog[id or 11] = duration or 3
    mock.fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", HEAL, id or 11)
end

Section("directed contributions by the owner and by a witnessed player")
Fresh()
local route = ns.Journey.Begin(ns.ownGUID, mock.now, 12, mock.mapID)
Actor(FRIEND, { combat = true })
mock.SetUnit("nameplate2", Copy(STRANGER, { combat = true }))
Start(); Pass(3); Session()
Spell(HEAL, 19, { guid = SELF.guid, target = ns.Characters.FullName(FRIEND.guid) })
Spell(ABSORB, 28, { target = ns.Characters.FullName(STRANGER.guid) })
End()
local encounter = ns.CombatStories.List(route)[1]
Check(encounter and #encounter.aids == 2, "both directed contributions remain available as facts")
Eq(encounter.aids[1].actor, nil, "an empty actor is the diary owner")
Eq(encounter.aids[1].recipient, FRIEND.guid, "the outgoing heal is bound to its recipient")
Eq(encounter.aids[2].actor, FRIEND.guid, "third-party aid keeps the actual caster")
Eq(encounter.aids[2].recipient, STRANGER.guid, "third-party aid keeps the actual patient")
Eq(Count(), 0, "neither contribution is stored as an incoming heal")

Section("witnessed help and a companion death share a fight without assuming order")
Fresh()
route = ns.Journey.Begin(ns.ownGUID, mock.now, 12, mock.mapID)
local from = mock.now
Actor(FRIEND, { combat = true })
mock.SetUnit("nameplate2", Copy(STRANGER, { combat = true }))
Start(); Pass(3); Session()
Spell(ABSORB, 28, { target = ns.Characters.FullName(STRANGER.guid) })
mock.units.nameplate2.dead = true
mock.fire("UNIT_DIED", STRANGER.guid)
End()
local entry = ns.JourneyRecap.Gather(route, from, mock.now + 1, ns.JourneyRecap.Context(ns.ownGUID), nil, true)
local stories = {}
ns.CombatStories.Episodes(entry, route, function(story) stories[#stories + 1] = story end)
Eq(#stories, 1)
Check(stories[1].text:find(ns.Characters.FullName(FRIEND.guid) .. " shielded", 1, true), "credits the giver")
Check(stories[1].text:find(ns.Characters.FullName(STRANGER.guid) .. " fell during the fight.", 1, true), "credits the recipient")

Section("an outgoing spell with a namesake does not establish a recipient")
Fresh()
route = ns.Journey.Begin(ns.ownGUID, mock.now, 12, mock.mapID)
Actor(FRIEND, { combat = true })
mock.SetUnit("nameplate2", Copy(STRANGER, { combat = true, name = FRIEND.name }))
Start(); Pass(3); Session()
Spell(HEAL, 19, { guid = SELF.guid, target = ns.Characters.FullName(FRIEND.guid) })
End()
local ownFight = ns.CombatStories.List(route)[1]
Eq(ownFight and ownFight.combatTotals.healing, 50, "the personal healing total is attributable")
Check(not ownFight.aids, "the ambiguous outgoing target is discarded")

Section("a group member's actual kill of an observed threat")
Fresh()
ns.Roster.Update({ [FRIEND.guid] = {} }, true, false)
Actor(FRIEND, { combat = true })
Start(); Threat(); Pass(2)
mock.fire("PARTY_KILL", FRIEND.guid, FOE)
mock.fire("PARTY_KILL", FRIEND.guid, FOE)
End()
local row = Row()
Check(row, "the attributed group intervention was lost")
Eq(row.context.evidence, 1, "provenance")
Eq(row.context.method, "party_kill", "kill method")
Eq(row.context.kills, 1, "duplicate kill counted")
Eq(row.context.npcID, 2955, "attributed creature")
Eq(row.context.grouped, true, "observed group status")
Eq(T.Rows(FRIEND.guid, W.SAVED), 0, "survival became an unmeasured rescue")

Section("a same-frame plate loss can still leave the known actor visible")

Fresh(); Actor(FRIEND, { combat = true }); Start(); Threat(); Pass(2)
mock.SetUnit("focus", Copy(FRIEND, { combat = true }))
mock.SetUnit("nameplate1", nil)
mock.fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
mock.fire("PARTY_KILL", FRIEND.guid, FOE)
End()
Check(Row(), "a still-visible actor was lost before the queued sample")

Section("an alternate plate is readable before its own arrival callback")

Fresh(); Actor(FRIEND, { combat = true }); Start(); Threat(); Pass(2)
mock.SetUnit("nameplate2", Copy(FRIEND, { combat = true }))
mock.SetUnit("nameplate1", nil)
mock.fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
mock.fire("PARTY_KILL", FRIEND.guid, FOE)
End()
Check(Row(), "an exact actor on an uncached alternate plate was lost")

Section("a removed plate cannot prove the actor while its token is stale")

Fresh(); Actor(FRIEND, { combat = true }); Start(); Threat(); Pass(2)
mock.fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
mock.fire("PARTY_KILL", FRIEND.guid, FOE)
End()
Eq(Count(), 0, "a removed token still supplied evidence for the kill")

Section("the same attributable action before a real death")
Fresh(); Actor(FRIEND, { combat = true }); Start(); Threat(); Pass(2)
mock.fire("PARTY_KILL", FRIEND.guid, FOE)
Die()
row = Row(FRIEND.guid, W.HELPED)
Check(row, "fatal assistance was lost")
Eq(row.context.pct, nil, "invented remaining health")

Section("targeting and unrelated combat cannot establish help")
Fresh(); Actor(FRIEND, {}, Copy({ guid = FOE, name = { "Plainstrider" }, isPlayer = false }))
Start(); Threat(); Pass(2)
mock.units.nameplate1.combat = true
mock.SetUnit("nameplate1target", nil)
Pass(2); mock.fire("UNIT_DIED", FOE); Die()
Eq(Count(), 0, "target/combat coincidence became assistance")

Section("precise victim, actor and creature-combat gates")
for _, bad in ipairs({ "different", "self", "pet", "idle", "hostile", "secret", "unseen", "afterdeath" }) do
    Fresh(); Actor(FRIEND, { combat = true }); Start(); Threat(nil, bad == "idle" and { combat = false } or nil); Pass(2)
    local actor, victim = FRIEND.guid, FOE
    if bad == "different" then victim = OTHER end
    if bad == "self" then actor = SELF.guid end
    if bad == "pet" then actor = "Pet-0-4615-1-832-123-00004B69A3" end
    if bad == "hostile" then mock.units.nameplate1.hostile = true end
    if bad == "secret" then actor = mock.secret(actor) end
    if bad == "unseen" then mock.SetUnit("nameplate1", nil) end
    if bad == "afterdeath" then mock.dead = true; mock.fire("PLAYER_DEAD") end
    mock.fire("PARTY_KILL", actor, victim)
    End()
    Eq(Count(), 0, "bad kill accepted: " .. bad)
end

Section("continuous pre-death observation includes a fall")
Fresh(); Actor(STRANGER, {}, SELF); Pass(2); Die()
row = Row(STRANGER.guid, W.WATCHED)
Check(row, "ambient witness was lost")
Eq(row.context.method, "target_streak", "witness method")
Eq(row.context.watched, 2, "sampled interval")
Eq(row.context.name, nil, "fall acquired a targeted creature cause")

Section("first-at-death, stale, invisible and unknown observations stay unclaimed")
for _, bad in ipairs({ "first", "stale", "broken", "hidden", "afk", "secretcombat", "secretdead", "secretafk", "removed" }) do
    Fresh(); Start()
    if bad ~= "first" then Actor(STRANGER, {}, SELF); Pass(2) end
    if bad == "first" then Actor(STRANGER, {}, SELF) end
    if bad == "stale" then mock.now = mock.now + 5 end
    if bad == "broken" then mock.SetUnit("nameplate1target", nil); ns._test.WitnessesScan() end
    if bad == "hidden" then mock.units.nameplate1.visible = false end
    if bad == "afk" then mock.units.nameplate1.afk = true end
    if bad == "secretcombat" then mock.units.nameplate1.combat = mock.secret(false) end
    if bad == "secretdead" then mock.units.nameplate1.dead = mock.secret(false) end
    if bad == "secretafk" then mock.units.nameplate1.afk = mock.secret(false) end
    if bad == "removed" then mock.SetUnit("nameplate1", nil) end
    Die()
    Eq(Count(STRANGER.guid), 0, "bad witness accepted: " .. bad)
end

Section("actual recipient-specific healing, absorption and dispelling")
for _, kind in ipairs({ HEAL, ABSORB, DISPEL }) do
    Fresh(); Actor(FRIEND, { combat = true }); Start(); Pass(3); Session()
    Spell(kind, 30)
    End()
    row = Row()
    Check(row, "direct aid missing for meter kind " .. kind)
    Eq(row.context.method, "meter", "meter provenance")
    Eq(row.context.meterSession, 11, "explicit meter session")
    Eq(row.context.amount, 30, "recipient amount")
    Eq(row.context.pct, nil, "meter aid acquired health")
end

Section("new session allocated just before combat-start event")
Fresh(); Actor(FRIEND, { combat = true }); catalog[11] = 0; Start(); Pass(3); Session()
Spell(HEAL, 30); End()
Check(Row(), "new session allocated before REGEN was rejected")

Section("one row retains all contributions without double-counting shields as healing")
Fresh(); Actor(FRIEND, { combat = true }); Start(); Threat(); Pass(3); Session()
Spell(HEAL, 30, { spell = 100 }); Spell(ABSORB, 30, { spell = 100 }); Spell(DISPEL, 1)
mock.fire("PARTY_KILL", FRIEND.guid, FOE); End()
row = Row()
Check(row, "combined aid missing")
Eq(Count(), 1, "one encounter produced multiple rows")
Eq(row.context.action, "absorb", "shield total was called a heal")
Eq(row.context.healed, nil, "absorption counted as healing")
Eq(row.context.absorbed, 30, "absorption lost")
Eq(row.context.dispelled, 1, "dispel lost")
Eq(row.context.kills, 1, "kill lost")

Fresh(); Actor(FRIEND, { combat = true }); Start(); Pass(3); Session()
Spell(HEAL, 20, { spell = 101 }); Spell(ABSORB, 30, { spell = 100 }); End()
row = Row()
Eq(row.context.action, "absorb", "the substantial shield leads while the smaller heal is retained")
Eq(row.context.healed, 20, "separate heal lost")
Eq(row.context.absorbed, 30, "separate shield lost")

Section("substantial help from and for strangers leads an ordinary fight")
Fresh()
route = ns.Journey.Begin(ns.ownGUID, mock.now, 12, mock.mapID)
from = mock.now
Actor(FRIEND, { combat = true })
mock.SetUnit("nameplate2", Copy(STRANGER, { combat = true }))
Start(); Pass(3); Session()
Spell(HEAL, 50)
Spell(ABSORB, 35, { guid = SELF.guid, target = ns.Characters.FullName(STRANGER.guid) })
End()
local recap = ns.JourneyRecap.Gather(route, from, mock.now + 1, ns.JourneyRecap.Context(ns.ownGUID), nil, true)
local report = {}
ns.CombatStories.Episodes(recap, route, function(story) report[#report + 1] = story end)
Eq(#report, 1, "the verified contributions form the encounter's lead")
Check(report[1].text:find(ns.Characters.Name(FRIEND.guid) .. " healed me", 1, true), "incoming aid names its giver")
Check(report[1].text:find("I shielded " .. ns.Characters.FullName(STRANGER.guid), 1, true), "outgoing aid names its recipient")
Check(not report[1].text:find("saved", 1, true), "measured aid establishes no rescue")
local row = ns._test.LatestInteraction(STRANGER.guid, "combat_aid_given")
Check(row and row.context.substantial, "significant outgoing aid is also kept in the person's history")
Check(not ns.Diary.IsDiary(STRANGER.guid), "the deed does not add a stranger to the diary")
Check(ns.Diary.Add(STRANGER.guid, { quiet = true }), "the stranger can be added later")
local shared = ns.UI.StoryText.For(ns.Timeline.For(STRANGER.guid)[1], STRANGER.guid)
Check(shared and shared.passage:find("I shielded", 1, true), "the person's story uses the same deed")

Fresh(); Actor(FRIEND, { combat = true }); mock.healthMax = mock.secret(100); Start(); Pass(3); Session()
Spell(HEAL, 50); End()
row = Row()
Check(row and not row.context.substantial, "an unreadable maximum cannot make aid significant")
mock.healthMax = 100

Section("large contributions also earn the lead inside a party")
Fresh()
ns.Roster.Update({ [FRIEND.guid] = {}, [STRANGER.guid] = {} }, true, false)
route = ns.Journey.Begin(ns.ownGUID, mock.now, 12, mock.mapID)
from = mock.now
Actor(FRIEND, { combat = true })
mock.SetUnit("nameplate2", Copy(STRANGER, { combat = true }))
Start(); Pass(3); Session()
Spell(HEAL, 12)
Spell(ABSORB, 26, { guid = STRANGER.guid })
Spell(HEAL, 25, { guid = SELF.guid, target = ns.Characters.FullName(FRIEND.guid) })
End()
recap = ns.JourneyRecap.Gather(route, from, mock.now + 1, ns.JourneyRecap.Context(ns.ownGUID), nil, true)
report = {}
ns.CombatStories.Episodes(recap, route, function(story) report[#report + 1] = story end)
Eq(#report, 1, "verified party aid can lead a fight")
local passage = report[1].text
Check(passage:find(ns.Characters.Name(STRANGER.guid) .. " shielded me", 1, true), "the larger incoming contribution leads")
Check(passage:find("I healed " .. ns.Characters.FullName(FRIEND.guid), 1, true), "the larger outgoing contribution leads")
Check(not passage:find(ns.Characters.Name(FRIEND.guid) .. " healed me", 1, true), "routine group healing stays in Details")
Check(table.concat(report[1].sources, " "):find(ns.Characters.Name(FRIEND.guid) .. " healed me", 1, true),
    "the small verified heal remains readable")
row = ns._test.LatestInteraction(FRIEND.guid, "combat_aid_given")
Check(row and row.context.grouped and row.context.substantial, "the deed is kept in the recipient's history")

Section("an attackable player needs a directed contribution to count as help")
Fresh()
route = ns.Journey.Begin(ns.ownGUID, mock.now, 12, mock.mapID)
from = mock.now
Actor(STRANGER, { combat = true, hostile = true })
Start(); Pass(3); Session()
Spell(DISPEL, 1, { guid = STRANGER.guid })
End()
recap = ns.JourneyRecap.Gather(route, from, mock.now + 1, ns.JourneyRecap.Context(ns.ownGUID), nil, true)
report = {}
ns.CombatStories.Episodes(recap, route, function(story) report[#report + 1] = story end)
Eq(#report, 1, "readable help supplies an outing moment even from an attackable player")
Check(report[1].text:find(ns.Characters.Name(STRANGER.guid) .. " removed a harmful effect from me", 1, true),
    "the story credits the act without assigning a relationship")

Section("recipient identity, pet ownership and amount ambiguity fail closed")
for _, bad in ipairs({ "blank", "other", "firstname", "zero", "secretamount", "pettarget", "mobtarget", "petspell",
    "secretpetspell", "petsource", "secretsource", "unknownactor", "duplicate", "collision" }) do
    Fresh(); Actor(FRIEND, { combat = true }); Start(); Pass(3); Session()
    local opts, amount = {}, 30
    if bad == "blank" then opts.target = "" end
    if bad == "other" then opts.target = "Other Person" end
    if bad == "firstname" then opts.target = SELF.name[1]:match("^%S+") end
    if bad == "zero" then amount, opts.total = 0, 100 end
    if bad == "secretamount" then amount, opts.total = mock.secret(30), 100 end
    if bad == "pettarget" then opts.detail = { isPet = true } end
    if bad == "mobtarget" then opts.detail = { isMob = true } end
    if bad == "petspell" then opts.pet = "A summoned pet" end
    if bad == "secretpetspell" then opts.pet = mock.secret("") end
    if bad == "petsource" then opts.sourceCreature = 123 end
    if bad == "secretsource" then opts.sourceCreature = mock.secret(0) end
    if bad == "unknownactor" then opts.guid = STRANGER.guid end
    if bad == "collision" then
        local record = ns.Characters.Get(FRIEND.guid)
        local name = record.names[#record.names]
        name.first, name.surname = ns.NameFromUnit("player")
    end
    Spell(HEAL, amount, opts)
    if bad == "duplicate" then Spell(HEAL, 30, opts) end
    End()
    Eq(Count(), 0, "ambiguous meter aid accepted: " .. bad)
end

Section("same-session old totals, missing baseline, reset and overlap are not new help")
for _, bad in ipairs({ "reused", "noevent", "oldnew", "reset", "overlap", "resurrect", "forget", "forgetall", "world", "baseline" }) do
    Fresh(); Actor(FRIEND, { combat = true });
    if bad == "oldnew" then catalog[11] = 40 end
    if bad == "baseline" then mock.inCombat = true; ns.Fire("SD_DIARY_CHANGED") end
    Start(); Pass(3)
    if bad == "reused" then Session(10); Spell(HEAL, 30, { session = 10 })
    else Session(); Spell(HEAL, 30) end
    if bad == "noevent" then
        -- A second session, not the one whose update was observed, cannot
        -- be selected merely because it has the highest ID.
        data[11], catalog[11] = nil, nil
        catalog[12] = 3; Spell(HEAL, 30, { session = 12 })
    end
    if bad == "reset" then mock.fire("DAMAGE_METER_RESET") end
    if bad == "resurrect" then mock.dead = true; mock.fire("PLAYER_DEAD") end
    mock.inCombat = false; mock.fire("PLAYER_REGEN_ENABLED")
    if bad == "overlap" then mock.inCombat = true; mock.fire("PLAYER_REGEN_DISABLED") end
    if bad == "resurrect" then mock.dead = false; mock.fire("PLAYER_ALIVE") end
    if bad == "forget" then ns.Characters.Forget(FRIEND.guid) end
    if bad == "forgetall" then ns.ForgetEverywhere(nil) end
    if bad == "world" then mock.fire("PLAYER_ENTERING_WORLD") end
    Flush()
    Eq(Count(), 0, "unbound meter aid accepted: " .. bad)
end

Section("healing cannot be separated from shields without readable absorption evidence")
Fresh(); Actor(FRIEND, { combat = true }); Start(); Pass(3); Session()
Spell(HEAL, 30)
Enum.DamageMeterType.Absorbs = nil
End()
Eq(Count(), 0, "missing absorption capability became pure healing")
Enum.DamageMeterType.Absorbs = ABSORB

for _, bad in ipairs({ "source", "spell", "petmarker" }) do
    Fresh(); Actor(FRIEND, { combat = true }); Start(); Pass(3); Session()
    Spell(HEAL, 30, { spell = 100 })
    if bad == "source" then Spell(ABSORB, 30, { guid = "unknown", sourceCreature = 0, spell = 100 }) end
    if bad == "spell" then Spell(ABSORB, 30, { spell = 0 }) end
    if bad == "petmarker" then Spell(ABSORB, 30, { spell = 100, pet = 123 }) end
    End()
    Eq(Count(), 0, "incomplete absorption identity became pure healing: " .. bad)
end

Section("forgetting during combat cannot replay pre-forget assistance on a later scan")
Fresh(); Actor(FRIEND, { combat = true }); Start(); Pass(3); Session(); Spell(HEAL, 30)
ns.Characters.Forget(FRIEND.guid)
Pass(1)
End()
Eq(Count(), 0, "forgotten actor was reacquired for the old encounter's meter total")

Section("ineligible or distant namesakes still make recipient identity ambiguous")
for _, status in ipairs({ "afk", "hidden" }) do
    Fresh(); Actor(FRIEND, { combat = true }); Start(); Pass(3); Session(); Spell(HEAL, 30)
    mock.SetUnit("party1", Copy(STRANGER, { name = SELF.name, afk = status == "afk", visible = status ~= "hidden" }))
    ns._test.WitnessesScan()
    End()
    Eq(Count(), 0, "an ineligible namesake was ignored: " .. status)
end

Section("a corpse observed at combat-end belongs to the same fatal encounter")
Fresh(); Actor(FRIEND, { combat = true }); Start(); Threat(); Pass(2)
mock.fire("PARTY_KILL", FRIEND.guid, FOE)
mock.inCombat, mock.dead = false, true
mock.fire("PLAYER_REGEN_ENABLED")
mock.now = mock.now + 1
mock.fire("PLAYER_DEAD"); Flush()
row = Row(FRIEND.guid, W.HELPED)
Check(row, "death-before-regeneration ordering lost the actual assistance")
Eq(row.context.ended, mock.now, "fatal evidence did not bind to the death's time")

Section("a late fall does not turn a survived intervention into failed rescue")
Fresh(); Actor(FRIEND, { combat = true }); Start(); Threat(); Pass(2)
mock.fire("PARTY_KILL", FRIEND.guid, FOE)
mock.inCombat = false; mock.fire("PLAYER_REGEN_ENABLED")
mock.now = mock.now + 2
mock.dead = true; mock.fire("PLAYER_DEAD"); Flush()
Eq(T.Rows(FRIEND.guid, W.AID), 1, "survived aid was lost")
Eq(T.Rows(FRIEND.guid, W.HELPED), 0, "unrelated fall borrowed previous helpers")

Section("duels and duplicate combat-start events")
Fresh(); Actor(FRIEND, { combat = true }); Start(); Threat(); Pass(2)
local fight = ns._test.Witnesses()
mock.fire("PLAYER_REGEN_DISABLED")
Eq(ns._test.Witnesses(), fight, "duplicate start replaced the fight")
mock.fire("PARTY_KILL", FRIEND.guid, FOE)
ns.Fire("SD_DUEL_FINISHED"); End()
Eq(Count(), 0, "duel became rescue or assistance")
