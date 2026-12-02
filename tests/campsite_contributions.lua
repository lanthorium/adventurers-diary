-- Campsite actions and effects through the game's own cast and aura events.
local T = ...
local mock, Eq, Check, Section = T.mock, T.Eq, T.Check, T.Section

local basicKit, craftKit, chair = 1307227, 1229737, 1307229
local countdown, alternateCountdown, intellect, generic = 1229739, 1289723, 1229513, 1229741
local auras = {}
_G.GetTime = function() return mock.now end
_G.C_UnitAuras = {
    GetPlayerAuraBySpellID = function(id) return auras[id] end,
}
_G.C_Spell = { GetSpellName = function(id)
    return ({ [basicKit] = "Basic Campfire", [chair] = "Camp Chair", [intellect] = "Boosted Intellect" })[id]
end }

local ns = T.Boot()
mock.position = { x = 0.42, y = 0.66 }
mock.mapID, mock.zone, mock.subZone = 1412, "Mulgore", "Bloodhoof Village"
mock.fire("PLAYER_ENTERING_WORLD", true, false)
mock.RunTimers()
local j = ns.Journey.Mine()
local start = mock.now

local function Records()
    return ns.Journey.List(j, "campsiteMoments")
end

local function Cast(unit, cast, spell)
    mock.fire("UNIT_SPELLCAST_SUCCEEDED", unit, cast, spell)
end

local function Aura(spell, id, duration)
    return { spellId = spell, auraInstanceID = id, expirationTime = mock.now + duration }
end

local function Sit(spell, id)
    local aura = Aura(spell, id, 60)
    auras[spell] = aura
    mock.fire("UNIT_AURA", "player", { addedAuras = { aura } })
end

local function Finish(spell, id, list)
    auras[spell] = nil
    mock.fire("UNIT_AURA", "player", { addedAuras = list, removedAuraInstanceIDs = { id } })
end

Section("only successful own placement adds a camp action")
Cast("player", "Cast-1", craftKit)
Cast("party1", "Cast-2", basicKit)
Cast("player", "Cast-3", mock.secret(basicKit))
mock.fire("UNIT_SPELLCAST_FAILED", "player", "Cast-4", basicKit)
Eq(#Records(), 0, "crafting the kit or an unverified placement does not become a camp")
Cast("player", "Cast-5", basicKit)
Cast("player", "Cast-5", basicKit)
Eq(#Records(), 1, "the successful item-use cast represents one placement")
Eq(Records()[1].kind, "built", "campfire placement opens a campsite")
Eq(Records()[1].spellID, basicKit, "the placed tier is identified")
Check(Records()[1].diaryRecordID, "the placement has a durable record identity")
Cast("player", "Cast-6", chair)
Eq(#Records(), 2, "a successful profession item use adds a contribution")
Eq(Records()[2].kind, "contributed", "camp item placement is a separate action")
Eq(Records()[2].name, "Camp Chair", "the contributing item name is readable")

Section("a specific own benefit requires a completed countdown")
local stray = Aura(intellect, 10, 3600)
mock.fire("UNIT_AURA", "player", { addedAuras = { stray } })
Eq(#Records(), 2, "an isolated aura does not become a camp experience")
Sit(countdown, 11)
mock.now = mock.now + 30
Finish(countdown, 11, { Aura(intellect, 12, 3600) })
Eq(#Records(), 2, "an early countdown removal does not prove a benefit")
Sit(alternateCountdown, 13)
mock.now = mock.now + 60
Finish(alternateCountdown, 13, { Aura(generic, 14, 3600), Aura(intellect, 15, 3600) })
Eq(#Records(), 3, "the exact gained effect on countdown completion is saved")
Eq(Records()[3].spellID, intellect, "generic camp marker does not itself become a claimed benefit")
Eq(Records()[3].kind, "benefited", "the own effect is tracked independently of the contributor")
Eq(Records()[3].name, "Boosted Intellect", "the exact benefit is named")

Section("loading cancels campsite evidence")
Sit(countdown, 16)
mock.now = mock.now + 60
mock.fire("PLAYER_LEAVING_WORLD")
Finish(countdown, 16, { Aura(intellect, 17, 3600) })
Eq(#Records(), 3, "a delayed aura after leaving the world adds no benefit")

Section("same-spot split receipts and route recording boundaries")
Sit(countdown, 18)
mock.now = mock.now + 60
Finish(countdown, 18)
local late = Aura(intellect, 19, 3600)
mock.now = mock.now + 1
mock.fire("UNIT_AURA", "player", { addedAuras = { late } })
mock.fire("UNIT_AURA", "player", { addedAuras = { late } })
Eq(#Records(), 4, "the own aura may follow the timer removal and is saved once")

Sit(countdown, 20)
mock.now = mock.now + 60
Finish(countdown, 20)
mock.position = { x = 0.43, y = 0.66 }
mock.fire("UNIT_AURA", "player", { addedAuras = { Aura(intellect, 21, 3600) } })
Eq(#Records(), 4, "a moved position cannot associate a received effect with the prior timer")

Sit(countdown, 22)
ns.SetSetting("keepRoute", false)
Cast("player", "Cast-7", basicKit)
ns.SetSetting("keepRoute", true)
mock.now = mock.now + 60
Finish(countdown, 22, { Aura(intellect, 23, 3600) })
Eq(#Records(), 4, "neither casts while disabled nor timer evidence across the recording gap are saved")

Section("the outing tells placement and benefit without causal attribution")
local Text = ns.UI.JourneyText
local outing = ns.JourneyRecap.Gather(j, start, mock.now + 1, ns.JourneyRecap.Context(ns.ownGUID), nil, true)
local result = Text.OutingStory(outing, mock.now, {}, Text.PlanOuting(outing, j))
local words = table.concat(result.lines, " ")
Check(words:find("I set up a campfire", 1, true), "the successful fire reaches the outing story")
Check(words:find("I set out my Camp Chair at Bloodhoof Village.", 1, true), "the successful contribution names its recorded place")
local gain = "I gained Boosted Intellect at camp%."
Eq(select(2, words:gsub(gain, "")), 1, "the main account mentions a repeated benefit at the same stop once")
local repeated = false
for i, line in ipairs(result.details) do
    if line:find(gain) and result.detailTimes[i] == Records()[4].t then repeated = true end
end
Check(repeated, "the second receipt keeps its time in Details")

local receipt = Records()[4]
local note = { ref = "campsite:" .. receipt.diaryRecordID, at = receipt.t, mapID = receipt.mapID }
local Memories = ns.JournalMemories
Check(Memories.SetEncounterNote(ns.ownGUID, note, "I sat a while longer."), "attach my words to the second receipt")
local noted = Text.OutingStory(outing, mock.now, {}, Text.PlanOuting(outing, j))
local moments = {}
for i, line in ipairs(noted.lines) do
    if line:find(gain) then moments[#moments + 1] = noted.lineStories[i] end
end
Check(#moments == 2 and moments[2].id == note.ref and moments[2].at == receipt.t,
    "the noted repeat gets its own paragraph in the account")
Check(Memories.SetEncounterNote(ns.ownGUID, note, ""), "remove the fixture note before comparing places")

ns.Journey.Append(j, "campsiteMoments",
    { t = Records()[4].t + 1, kind = "benefited", spellID = intellect, name = "Boosted Intellect",
        zone = "Mulgore", subZone = "Red Cloud Mesa" },
    { mapID = 1412, x = 0.45, y = 0.68 })
local later = ns.JourneyRecap.Gather(j, start, mock.now + 1, ns.JourneyRecap.Context(ns.ownGUID), nil, true)
local second = Text.OutingStory(later, mock.now, {}, Text.PlanOuting(later, j))
Eq(select(2, table.concat(second.lines, " "):gsub(gain, "")), 2,
    "the same benefit at a different stop remains a distinct moment in the account")
