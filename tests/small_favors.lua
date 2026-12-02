local T = ...
local mock, F, Section, Check, Eq = T.mock, T.F, T.Section, T.Check, T.Eq
local SPELL = 5697
local alda = F.Like(F.STRANGER, { name = { "Alda", "Reed" } })
local mira = F.Like(F.FRIEND, { name = { "Mira", "Walker" } })
local ignored

_G.C_FriendList = { IsIgnoredByGuid = function(guid) return ignored == guid end }
_G.C_Spell = { GetSpellName = function(spell) return spell == SPELL and "Unending Breath" or nil end }

local ns = T.Boot()
local Journey, Text = ns.Journey, ns.UI.JourneyText
local start = ns.DayStart(mock.now) + 10 * 3600
mock.now = start
mock.zone, mock.subZone, mock.mapID = "Mulgore", "Bloodhoof Village", 1412
mock.position = { x = 0.42, y = 0.36 }
mock.world = { x = 3000, y = 2333 }
mock.SetUnit("target", alda)
mock.SetUnit("party1", alda)
mock.SetUnit("focus", mira)

local function Enter()
    mock.fire("PLAYER_ENTERING_WORLD", true, false)
    mock.RunTimers()
end
Enter()

local function Records()
    return Journey.List(Journey.Mine(), "smallFavors")
end

local function Sent(cast, target, spell)
    mock.fire("UNIT_SPELLCAST_SENT", "player", target or "Alda Reed", cast, spell or SPELL)
end

local function Done(cast, unit, spell)
    mock.fire("UNIT_SPELLCAST_SUCCEEDED", unit or "player", cast, spell or SPELL)
end

local function Aura(unit, id, source, full, spell)
    local aura = { spellId = spell or SPELL, auraInstanceID = id, isHelpful = true, sourceUnit = source }
    mock.fire("UNIT_AURA", unit, { isFullUpdate = full, addedAuras = { aura } })
end

local function Words()
    local j = Journey.Mine()
    local entry = ns.JourneyRecap.Gather(j, start, mock.now + 1, ns.JourneyRecap.Context(ns.ownGUID), nil, true)
    return table.concat(Text.OutingStory(entry, mock.now, {}, Text.PlanOuting(entry, j)).lines, " ")
end

Section("a small favor needs the actual cast and its own effect on the intended person")
Sent("wrong-cast")
Done("old-cast")
Done("wrong-cast", "party1")
Aura("target", 10, "player")
Eq(#Records(), 0, "another cast and another owner cannot finish mine")

Sent("wrong-effect")
Done("wrong-effect")
Aura("focus", 11, "player")
Aura("target", 12, "focus")
Aura("target", 13, "player", false, 17)
Aura("target", 14, "player", true)
Aura("target", 15, mock.secret("player"))
Eq(#Records(), 0, "wrong target, actor or spell, old aura states and restricted fields are ignored")

Sent("token-reused")
mock.SetUnit("target", mira)
Done("token-reused")
Aura("target", 16, "player")
Eq(#Records(), 0, "a reused unit token cannot change who was helped")
mock.SetUnit("target", alda)

Sent("namesake")
mock.SetUnit("target", F.Like(mira, { name = { "Alda", "Reed" } }))
Sent("ambiguous")
Done("ambiguous")
Aura("party1", 17, "player")
Eq(#Records(), 0, "two distinct recipient GUIDs with the same target name are ambiguous")
mock.SetUnit("target", alda)

Section("gaps and cancellation break an unfinished favor")
Sent("interrupted")
Aura("target", 18, "player")
mock.fire("UNIT_SPELLCAST_INTERRUPTED", "player", "interrupted", SPELL)
Done("interrupted")
Eq(#Records(), 0, "an interrupted cast cannot be credited")

Sent("expired")
Done("expired")
mock.now = mock.now + 10
Aura("target", 19, "player")
Eq(#Records(), 0, "a delayed aura is not paired with an old cast")

Sent("loading")
Done("loading")
mock.fire("PLAYER_LEAVING_WORLD")
Enter()
Aura("target", 20, "player")
Eq(#Records(), 0, "loading breaks the cast and aura sequence")

Sent("with-combat")
Done("with-combat")
mock.inCombat = true
mock.fire("PLAYER_REGEN_DISABLED")
Aura("target", 21, "player")
mock.inCombat = false
Eq(#Records(), 0, "ordinary combat buffs have no favor story")

Section("only a proved useful cast gets a line and ordinary repeats stay quiet")
mock.now = mock.now + 30
Sent("real")
Aura("party1", 22, "player")
Done("real")
Aura("target", 22, "player")
Done("real")
Eq(#Records(), 1, "both readable tokens refer to one recipient and one favor")
Eq(Records()[1].guid, alda.guid, "the route anchors the actual other player")
local passage = Words()
Check(passage:find("I gave Alda Reed Unending Breath.", 1, true), "the outing names the confirmed recipient and the spell")

mock.now = mock.now + 60
Sent("routine-repeat")
Done("routine-repeat")
Aura("target", 23, "player")
Eq(#Records(), 1, "ordinary recasts do not accumulate on a single date")

Section("recording and privacy settings apply to both saved and pending favors")
Check(ns.Diary.Add(alda.guid, { quiet = true }), "a saved person is eligible for normal retention")
Sent("another-favor", "Mira Walker")
Done("another-favor")
Aura("focus", 24, "player")
Eq(#Records(), 2, "a different person can receive a separate favor")
Journey.Prune(mock.now + (ns.BufferDays() + 1) * ns.DAY)
Eq(#Records(), 1, "stale favors by people outside the diary are pruned")
Eq(Records()[1].guid, alda.guid, "a saved person stays in the account")

ignored = mira.guid
Sent("ignored", "Mira Walker")
Done("ignored")
Aura("focus", 25, "player")
ignored = nil
ns.AutoAdd.Decline(mira.guid)
Sent("declined", "Mira Walker")
Done("declined")
Aura("focus", 26, "player")
Eq(#Records(), 1, "ignored and declined people aren't saved")

Sent("paused")
ns.JourneyCapture.SetEnabled(false)
ns.JourneyCapture.SetEnabled(true)
Done("paused")
Aura("target", 27, "player")
Eq(#Records(), 1, "resuming recording cannot complete a prior cast")

Sent("forgotten")
Done("forgotten")
ns.ForgetEverywhere(alda.guid)
Aura("target", 28, "player")
Eq(#Records(), 0, "forgetting someone clears their saved and unfinished favors")
Check(not Words():find("I gave Alda Reed Unending Breath.", 1, true), "forgotten favors also leave the draft")
