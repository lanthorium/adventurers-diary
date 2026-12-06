local T = ...
local F, Eq, Section = T.F, T.Eq, T.Section
local ns = T.Boot()
local pvp, witnesses = ns.WorldPvP, ns.Witnesses

local start = ns.Now()
local finish = start + 38
local mapID = 1429
local owner, foe, helper = F.SELF.guid, F.HOSTILE.guid, F.STRANGER.guid
local encounter = { guid = foe, mapID = mapID, meterSession = 6,
    combatStartedAt = start, combatEndedAt = finish }

local function Write(guid, action, overrides, where)
    local context = { evidence = 1, method = "meter", action = action, amount = 80,
        started = start, ended = finish, meterSession = 6 }
    for key, value in pairs(overrides or {}) do context[key] = value end
    return ns.Interactions.Add(guid, witnesses.AID, {
        time = finish, session = false, where = where or { mapID = mapID }, context = context,
    })
end

local function Read(contact, me)
    return pvp.EncounterAid and pvp.EncounterAid(contact or encounter, me or owner, ns.Journey.WitnessIndex())
end

Section("PvP aid links only a proven action for the same recipient and meter session")
Write(F.PUG.guid, "heal", { meterSession = 7 })
Write(F.PUG.guid, "heal", { started = start - 1 })
Write(F.PUG.guid, "heal", { ended = finish - 1 })
Write(F.PUG.guid, "heal", { evidence = false })
Write(F.PUG.guid, "heal", { amount = 0 })
Write(F.PUG.guid, "heal", nil, { mapID = 1436 })
Write(F.PUG.guid, "kill", { method = "party_kill" })
Write(owner, "absorb")
Write(foe, "heal")
Eq(Read(), nil, "unrelated receipts and actors do not contribute")

local row = Write(helper, "absorb")
local found = Read()
Eq(found and found.row, row, "the native shield receipt is used directly")
Eq(found and found.guid, helper, "the exact healer receives credit")
Eq(Read(nil, F.PUG.guid), nil, "the shield was applied to the other owner")
Eq(Read({ guid = foe, mapID = mapID, combatStartedAt = start, combatEndedAt = finish }),
    nil, "time alone does not link an interruption to the shield")
