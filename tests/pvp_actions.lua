local T = ...
local mock, F = T.mock, T.F
local Eq, Section = T.Eq, T.Section
local ns = T.Boot()

local observed = {}
ns.WorldPvP.ObserveContact = function(guid, action)
    observed[#observed + 1] = { guid = guid, action = action }
end

local function Interrupted(unit, spellID, guid)
    mock.fire("UNIT_SPELLCAST_INTERRUPTED", unit, "Cast-0-1-2-3-4-00000001", spellID, guid, 1)
end

Section("an exact opposing player interrupts my cast even without a target")
Interrupted("player", 5782, F.HOSTILE.guid)
Eq(#observed, 1, "one attributed contact")
Eq(observed[1].guid, F.HOSTILE.guid, "identity came from the event, not a unit lookup")
Eq(observed[1].action.action, "interrupt", "hostile action")
Eq(observed[1].action.direction, "incoming", "the player was interrupted")
Eq(observed[1].action.spellID, 5782, "the interrupted spell")
Eq(observed[1].action.time, ns.Now(), "the event time")

Section("a personal interrupt binds to the readable hostile caster")
mock.SetUnit("focus", F.HOSTILE)
Interrupted("focus", 118, F.SELF.guid)
Eq(#observed, 2, "one outgoing contact")
Eq(observed[2].guid, F.HOSTILE.guid, "the interrupted player's exact GUID")
Eq(observed[2].action.direction, "outgoing", "we caused the interrupt")
Eq(observed[2].action.spellID, 118, "the other player's interrupted spell")

Section("targeting, an unattributed interrupt and a third party create no contact")
mock.SetUnit("target", F.HOSTILE)
mock.fire("PLAYER_TARGET_CHANGED")
mock.fire("UNIT_COMBAT", "player", "WOUND", "", 100, 1)
Interrupted("player", 5782, nil)
Interrupted("player", 5782, mock.secret(F.HOSTILE.guid))
Interrupted("player", 5782, "Creature-0-1-2-3-4-00000001")
Interrupted("player", 5782, F.SELF.guid)
Interrupted("target", 118, F.PUG.guid)
Interrupted(mock.secret("player"), 5782, F.HOSTILE.guid)
mock.SetUnit("focus", F.Like(F.HOSTILE, { guid = mock.secret(F.HOSTILE.guid) }))
Interrupted("focus", 118, F.SELF.guid)
mock.SetUnit("focus", F.STRANGER)
Interrupted("focus", 118, F.SELF.guid)
Eq(#observed, 2, "no combat action guessed from proximity, a secret or a cast ending")

Section("a readable interrupter does not require the interrupted spell to be readable")
Interrupted("player", mock.secret(5782), F.HOSTILE.guid)
Eq(#observed, 3, "the identity alone still confirms the interrupt")
Eq(observed[3].action.spellID, nil, "the secret spell is withheld")

Section("a duel, instance or group member is outside world PvP")
ns.Fire("SD_DUEL_STARTED", F.HOSTILE.guid)
Interrupted("player", 5782, F.HOSTILE.guid)
ns.Fire("SD_DUEL_FINISHED")
Interrupted("player", 5782, F.HOSTILE.guid)
Eq(#observed, 3, "the duel and its grace stay outside world PvP")
mock.now = mock.now + 6
local isInInstance = _G.IsInInstance
_G.IsInInstance = function() return true, "pvp" end
Interrupted("player", 5782, F.HOSTILE.guid)
_G.IsInInstance = isInInstance
Eq(#observed, 3, "the battleground stays outside world PvP")
mock.groupSize = 2
mock.SetUnit("party1", F.STRANGER)
ns._test.SettleGroup()
mock.fire("GROUP_ROSTER_UPDATE")
Interrupted("player", 5782, F.STRANGER.guid)
Eq(#observed, 3, "a group member does not become an opponent")
