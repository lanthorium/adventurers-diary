local T = ...
local mock, F, Section, Check, Eq = T.mock, T.F, T.Section, T.Check, T.Eq
local SPELL = 5697
local known, submerged, aura = true, false, nil

_G.C_SpellBook = {
    IsSpellKnown = function(spell) return spell == SPELL and known end,
    IsSpellInSpellBook = function(spell, _, overrides)
        return spell == SPELL and known and overrides == false
    end,
}
_G.C_Spell = { GetSpellName = function(spell) return spell == SPELL and "Unending Breath" or nil end }
_G.C_UnitAuras = {
    GetPlayerAuraBySpellID = function(spell) return spell == SPELL and aura or nil end,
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

local function Words(from)
    local j = Journey.Mine()
    local outing = ns.JourneyRecap.Gather(j, from, mock.now + 1, ns.JourneyRecap.Context(me), nil, true)
    return table.concat(Text.OutingStory(outing, mock.now, {}, Text.PlanOuting(outing, j)).lines, " ")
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

local function Dive()
    submerged = true
    mock.now = mock.now + 5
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
Check(words:find("I learned Unending Breath.", 1, true), "the lesson remains in the account")
Check(words:find("I cast Unending Breath on myself before diving.", 1, true), "the account recalls the evidenced use")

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
