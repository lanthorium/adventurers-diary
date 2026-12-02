local T = ...
local mock, F, Section, Check, Eq = T.mock, T.F, T.Section, T.Check, T.Eq
local SPELL, AQUATIC, TELEPORT = 5697, 1066, 3561
local known, submerged, aura = true, false, nil
local otherKnown = {}
local spellNames = { [SPELL] = "Unending Breath", [AQUATIC] = "Aquatic Form",
    [TELEPORT] = "Teleport: Stormwind" }

local function Known(spell)
    if spell == SPELL then return known end
    return otherKnown[spell] == true
end

_G.C_SpellBook = {
    IsSpellKnown = Known,
    IsSpellInSpellBook = function(spell, _, overrides)
        return Known(spell) and overrides == false
    end,
}
_G.C_Spell = { GetSpellName = function(spell) return spellNames[spell] end }
_G.C_UnitAuras = {
    GetPlayerAuraBySpellID = function(spell) return aura and aura.spellId == spell and aura or nil end,
}
_G.IsSubmerged = function() return submerged end

local ns = T.Boot()
local Journey, Text = ns.Journey, ns.UI.JourneyText
local me = ns.ownGUID
local start = ns.DayStart(mock.now) + 10 * 3600
mock.now = start
mock.world = { x = 3000, y = 2333 }
mock.SetUnit("player", F.Like(F.SELF, { level = 16, class = { "Warlock", "WARLOCK", 9 } }))

local function Enter()
    mock.fire("PLAYER_ENTERING_WORLD", true, false)
    mock.RunTimers()
end

local function Records()
    return Journey.List(Journey.Mine(), "classAbilities")
end

local function Reading(from)
    local j = Journey.Mine()
    local outing = ns.JourneyRecap.Gather(j, from, mock.now + 1, ns.JourneyRecap.Context(me), nil, true)
    outing.kind = "day"
    return Text.OutingStory(outing, mock.now, {}, Text.PlanOuting(outing, j))
end

local function Words(from)
    return table.concat(Reading(from).lines, " ")
end

local function Learn(guildPerk)
    mock.fire("LEARNED_SPELL_IN_SKILL_LINE", SPELL, 2, guildPerk)
end

local function Sent(cast)
    mock.fire("UNIT_SPELLCAST_SENT", "player", "", cast, SPELL)
end

local function Done(cast, unit)
    mock.fire("UNIT_SPELLCAST_SUCCEEDED", unit or "player", cast, SPELL)
end

local function Applied(instance, caster)
    aura = { spellId = SPELL, auraInstanceID = instance, isHelpful = true, sourceUnit = caster }
    mock.fire("UNIT_AURA", "player", { addedAuras = { aura } })
end

local function Dive(distance)
    submerged = true
    mock.now = mock.now + 5
    mock.world.x = mock.world.x + (distance or 0)
    ns._test.JourneyTick()
    submerged, aura = false, nil
end

Section("login only baselines old class abilities")
Enter()
Learn(false)
Eq(#Records(), 0, "an already known spell is not a new lesson")

Section("recording off loses an unconfirmed learn observation")
mock.fire("PLAYER_LEAVING_WORLD")
known = false
Enter()
Learn(false)
ns.JourneyCapture.SetEnabled(false)
known = true
mock.RunTimers()
Learn(false)
ns.JourneyCapture.SetEnabled(true)
Learn(false)
Eq(#Records(), 0, "resuming baselines the spell learned while recording was off")

Section("only a confirmed new class ability supplies a dated story")
mock.fire("PLAYER_LEAVING_WORLD")
known = false
Enter()
Learn(true)
Learn(mock.secret(true))
Eq(#Records(), 0, "guild or unreadable learning flags do not arm an ability")
mock.now = mock.now + 8
Learn(false)
Eq(#Records(), 0, "a notification alone does not prove acquisition")
known = true
mock.RunTimers()
Learn(false)
Eq(#Records(), 1, "the confirmed spellbook change records the lesson once")
Check(Words(start):find("I learned Unending Breath.", 1, true), "the lesson appears in the outing")

Section("casts and auras must belong to this character and this dive")
Sent("wrong-cast")
Done("other-cast")
Done("wrong-cast", "party1")
Applied(1, "player")
Dive()
Eq(#Records(), 1, "other completions fail to match the cast")

Sent("interrupted")
mock.fire("UNIT_SPELLCAST_INTERRUPTED", "player", "interrupted", SPELL)
Done("interrupted")
Applied(2, "player")
Dive()
Eq(#Records(), 1, "an interrupted cast cannot explain a dive")

Sent("another-caster")
Done("another-caster")
Applied(3, "party1")
Dive()
Eq(#Records(), 1, "another caster's aura cannot explain my cast")

Sent("across-loading")
Done("across-loading")
Applied(4, "player")
mock.fire("PLAYER_LEAVING_WORLD")
Enter()
Dive()
Eq(#Records(), 1, "loading breaks the connection between a cast and a dive")

Section("the first evidenced use appears once alongside its confirmed lesson")
Sent("before-dive")
Applied(5, "player")
Done("before-dive")
Done("before-dive")
Eq(#Records(), 1, "a successful cast on dry land is not yet a dive story")
Dive()
Eq(#Records(), 2, "confirmed self-cast and observed submersion form one use")
local words = Words(start)
Check(words:find("I learned Unending Breath. I cast it on myself, and it was still active underwater.", 1, true),
    "one paragraph recalls the lesson and the observed effect underwater: " .. words)
local useOnly = Words(Records()[2].t)
Check(useOnly:find("I cast Unending Breath on myself. It was still active underwater.", 1, true),
    "a passage with only the use still names the spell: " .. useOnly)

local lesson, use = Records()[1], Records()[2]
local History, Book = ns.History, ns.PublishedBook
local support = Book.Dependencies(me, { History.Ref(lesson), History.Ref(use) })
local scene
for _, paragraph in ipairs(Reading(start).lineEvidence) do
    if paragraph.text:find("I cast it on myself", 1, true) then scene = paragraph; break end
end
Check(scene, "the connected paragraph has its own reading evidence")
local claims, complete = Book.Claims(me, scene.text, scene.claims, support, History.Ref)
Check(complete and #claims == 2 and claims[1].first == claims[2].first and claims[1].last == claims[2].last
    and claims[2].sources[2].ref == History.Ref(lesson),
    "the published use stays with the lesson it refers to")

local note = { ref = "class-learning:" .. lesson.diaryRecordID, at = lesson.t, mapID = lesson.mapID }
local Memories = ns.JournalMemories
Check(Memories.SetEncounterNote(me, note, "The lesson was brief."), "attach words to the lesson")
local separate = Words(start)
Check(separate:find("I cast Unending Breath on myself. It was still active underwater.", 1, true),
    "a noted lesson leaves the use self-contained")
Check(Memories.SetEncounterNote(me, note, ""), "remove the fixture note before the later comparisons")

Sent("repeat")
Done("repeat")
Applied(6, "player")
Dive()
Eq(#Records(), 2, "routine repeated use does not accumulate stories")

Section("stopping route recording drops pending learn and cast observations")
ns.JourneyCapture.SetEnabled(false)
Learn(false)
Sent("recording-off")
Done("recording-off")
Applied(7, "player")
Dive()
ns.JourneyCapture.SetEnabled(true)
Eq(#Records(), 2, "recording while disabled produces no story")

Section("a druid learns a form and has to swim in it")
mock.fire("PLAYER_LEAVING_WORLD")
mock.SetUnit("player", F.Like(F.SELF, { level = 17, class = { "Druid", "DRUID", 11 } }))
Enter()
otherKnown[AQUATIC] = true
mock.fire("LEARNED_SPELL_IN_SKILL_LINE", AQUATIC, 2, false)
Eq(#Records(), 3, "the permanent form is recorded once")
Check(Words(start):find("I learned Aquatic Form.", 1, true), "the form lesson appears in the outing")

local function Aquatic(cast, instance)
    mock.fire("UNIT_SPELLCAST_SENT", "player", "", cast, AQUATIC)
    mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", cast, AQUATIC)
    aura = { spellId = AQUATIC, auraInstanceID = instance, isHelpful = true, sourceUnit = "player" }
    mock.fire("UNIT_AURA", "player", { addedAuras = { aura } })
end

Aquatic("lose-form", 11)
aura = nil
Dive()
Eq(#Records(), 3, "a lost form cannot explain how the druid swam")

submerged = true
Aquatic("swim-in-form", 12)
mock.now = mock.now + 5
ns._test.JourneyTick()
Eq(#Records(), 3, "a stationary underwater sample does not establish a swim")
mock.now = mock.now + 5
mock.world.x = mock.world.x + 100
ns._test.JourneyTick()
Eq(#Records(), 3, "a position jump does not establish a swim")
Dive(35)
Eq(#Records(), 4, "changing to the form underwater records its first evidenced use")
Check(Words(Records()[4].t):find("I took Aquatic Form and swam underwater.", 1, true), "the form and verified swim appear together")

Section("a mage's teleport needs a matched cast and the expected arrival")
mock.fire("PLAYER_LEAVING_WORLD")
mock.SetUnit("player", F.Like(F.SELF, { level = 20, class = { "Mage", "MAGE", 8 } }))
mock.mapNames[1429], mock.mapNames[1453], mock.mapNames[1455] = "Elwynn Forest", "Stormwind City", "Ironforge"
mock.mapID, mock.zone = 1429, "Elwynn Forest"
Enter()
otherKnown[TELEPORT] = true
mock.fire("LEARNED_SPELL_IN_SKILL_LINE", TELEPORT, 2, false)
Eq(#Records(), 5, "the permanent teleport spell is recorded")

local function Attempt(cast, completed, destination, zone, isLogin, isReload)
    mock.mapID, mock.zone = 1429, "Elwynn Forest"
    mock.fire("UNIT_SPELLCAST_SENT", "player", "", cast, TELEPORT)
    mock.now = mock.now + 10
    if completed then mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", cast, TELEPORT) end
    mock.fire("PLAYER_LEAVING_WORLD")
    mock.mapID, mock.zone = destination, zone
    mock.now = mock.now + 2
    mock.fire("PLAYER_ENTERING_WORLD", isLogin, isReload)
    mock.RunTimers()
end

Attempt("no-cast-receipt", false, 1453, "Stormwind City", false, false)
Attempt("wrong-city", true, 1455, "Ironforge", false, false)
Attempt("reloaded", true, 1453, "Stormwind City", false, true)
Eq(#Records(), 5, "a missing cast, wrong city or reload does not supply a teleport story")

Attempt("confirmed-town", true, 1453, "Stormwind City", false, false)
Eq(#Records(), 6, "the matching cast and changed destination supply one use")
local travel = Records()[6]
Eq(travel.mapID, 1453, "the use is set where the mage arrived")
Eq(travel.destinationMapID, 1453, "the destination evidence stays on the arrival")
Eq(travel.lessonID, Records()[5].diaryRecordID, "the arrival links the earlier observed lesson")
Check(Words(travel.t):find("I teleported to Stormwind City.", 1, true), "the verified arrival appears in the outing")
Attempt("routine-teleport", true, 1453, "Stormwind City", false, false)
Eq(#Records(), 6, "return journeys do not accumulate first-use stories")
