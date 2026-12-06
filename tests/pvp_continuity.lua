local T = ...
local Eq, Check, Section, mock = T.Eq, T.Check, T.Section, T.mock
local ns = T.Boot()
local PvP, Journey = ns.WorldPvP, ns.Journey
local opponent, other = T.F.HOSTILE.guid, T.F.STRANGER.guid
local route = Journey.Begin(ns.ownGUID, mock.now, 20, 1424)
local today = ns.DayStart(mock.now) + 2 * T.DAY
local yesterday = today - T.DAY

local function Contact(guid, from, to, new)
    local record = { guid = guid, t = from, combatStartedAt = from, combatEndedAt = to,
        incomingInterrupt = { at = from } }
    for k, v in pairs(new or {}) do record[k] = v end
    return Journey.Append(route, PvP.contacts, record, { mapID = 1424 })
end

local function Prior(person, at, before)
    return PvP.PriorEncounter and PvP.PriorEncounter(route, person, at, before)
end

Section("continuity names only a known opponent from a distinct, completed encounter")
ns.Characters.Observe(opponent, { first = "Rowan", surname = "Ash" })
ns.Characters.Observe(other, { first = "Rowan", surname = "Ash" })
local previous = Contact(opponent, yesterday + 4000, yesterday + 4020)
Contact(other, yesterday + 5000, yesterday + 5020)
Contact(opponent, yesterday + 5500, yesterday + 5520, { custom = { hidden = true } })
local overnight = Contact(opponent, today - 10, today + 10)
local earlier = Prior(opponent, today + 100)
Check(earlier and earlier.record == previous, "a repeat refers to the previous exact opponent and no hidden or overlapping encounter")
Eq(earlier.kind, "contact", "a contact does not establish a previous win or loss")

local sameDay = Contact(opponent, today + 80, today + 90)
Eq(Prior(opponent, today + 100, today + 95).record, sameDay,
    "a known start supports separate combat windows on the same day")
Eq(Prior(opponent, today + 100, today + 85).record, overnight,
    "an episode that is still active at the next start has no callback")

Section("a comeback names an earlier personal defeat with its exact receipt")
local loss = assert(PvP.Died({ source = "recap", player = true, guid = opponent },
    today + 300, { mapID = 1424 }))
Journey.Fight(route, "won", opponent, today + 350, { mapID = 1424 })
mock.now = today + 360
local groupWin = assert(PvP.Kill(opponent, other))
Check(groupWin.context.by == other, "fixture contains a real party killing blow")
local probable = assert(PvP.Died({ source = "recap", player = true, guid = opponent },
    today + 400, { mapID = 1424 }))
probable.row.context.probable = true
local crossOwner = assert(PvP.Died({ source = "recap", player = true, guid = opponent },
    today + 500, { mapID = 1424 }))
crossOwner.row.me = "Player-4620-00123456"
local back = Prior(opponent, today + T.DAY + 100)
Check(back and back.record == loss.mark and back.row == loss.row,
    "a comeback uses the exact owner's confirmed personal outcome")
Eq(back.kind, "death", "a generic contact and an outcome remain distinct")

Section("a mutual kill needs the same native encounter and two personal receipts")
mock.now = today + 610
local win = assert(PvP.Kill(opponent))
local winMark
for _, mark in ipairs(route.marks) do
    if mark.diaryRecordID == win.fightMarkID then winMark = mark end
end
Check(winMark, "the native personal kill has an exact mark")
local reciprocal = assert(PvP.Died({ source = "recap", player = true, guid = opponent },
    today + 611, { mapID = 1424 }))
local function Mutual(a, b, guid)
    return PvP.MutualOutcome and PvP.MutualOutcome(route, a, b, guid or opponent)
end
Eq(Mutual(winMark, reciprocal.mark), nil, "nearby legacy marks alone do not prove a mutual kill")
winMark.encounterID, reciprocal.mark.encounterID = 170, 170
local pair = Mutual(winMark, reciprocal.mark)
Check(pair and pair.killRow == win and pair.deathRow == reciprocal.row, "keep both exact source receipts")
Eq(pair.order, "kill-first", "confirmed timestamps have a direction")
Eq(Mutual(reciprocal.mark, winMark).order, "kill-first", "input order does not decide the narrative")
Eq(Mutual(winMark, reciprocal.mark, other), nil, "plain matching names and times do not identify another opponent")
win.context.by = other
Eq(Mutual(winMark, reciprocal.mark), nil, "a group member's kill is a distinct action")
win.context.by = nil
reciprocal.mark.t, reciprocal.row.time = winMark.t + 3, winMark.t + 3
Eq(Mutual(winMark, reciprocal.mark), nil, "a distant kill in one long combat interval stays separate")
reciprocal.mark.t, reciprocal.row.time = winMark.t, winMark.t
local tied = Mutual(winMark, reciprocal.mark)
Check(tied and tied.order == nil, "same-second outcomes keep both receipts with no invented order")

ns.Characters.Forget(opponent)
local forgotten = Prior(opponent, today + T.DAY + 100)
Eq(forgotten, nil, "forgotten opponent evidence cannot revive the callback")
