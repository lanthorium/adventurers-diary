-- Your Diary's profession caps (JRN-29): a profession's skill reaching the
-- most its training allows, read off the modern profession API; what was
-- had before the diary looked is never one; training is not one; their
-- moments and ranks.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local DAY = T.DAY
local ns = T.Boot()

local J, R, P = ns.Journey, ns.JourneyRecap, ns.ProfessionCaps
local SELF = F.SELF
local MULGORE = 1412
local FIRST_AID, MINING = 129, 186

local function Skill(slot, name, rank, max, line)
    mock.professions[slot] = { name = name, rank = rank, max = max, line = line }
end

-- A skill change as the client signals it, the burst gathered.
local function Changed(event)
    mock.fire(event or "SKILL_LINES_CHANGED")
    mock.RunTimers()
end

--------------------------------------------------------------------------
Section("what counts as reaching a cap")

local Is = P.IsCap
Check(Is({ rank = 74, max = 75 }, { rank = 75, max = 75 }), "74 to 75 of 75")
Check(Is({ rank = 70, max = 75 }, { rank = 76, max = 75 }), "a climb past the max was not taken for a cap")
Check(not Is({ rank = 75, max = 75 }, { rank = 75, max = 150 }), "training was taken for a cap")
Check(not Is({ rank = 75, max = 75 }, { rank = 75, max = 75 }), "staying at the cap was taken for reaching it")
Check(not Is({ rank = 0, max = 0 }, { rank = 75, max = 75 }), "a reading not yet loaded was taken for a climb")
Check(not Is({ rank = 140, max = 150 }, { rank = 149, max = 150 }), "below the cap")
Check(not Is(nil, { rank = 75, max = 75 }), "a profession just learned, at its cap")
Check(Is({ rank = 299, max = 300 }, { rank = 300, max = 300 }), "the last cap")

--------------------------------------------------------------------------
Section("what is held when the diary first looks is never a cap")

Skill(5, "First Aid", 75, 75, FIRST_AID)
Skill(1, "Mining", 60, 75, MINING)
mock.position = { x = 0.4, y = 0.6 }
mock.fire("PLAYER_ENTERING_WORLD")
local j = ns.db.journey[SELF.guid]
Check(j, "setup: no route")
mock.RunTimers()
Eq(j.skillCaps, nil, "a profession already at its cap at login became a cap")

-- A skill-up under the cap, then training: neither is a moment.
Skill(1, "Mining", 61, 75, MINING)
Changed()
Skill(5, "First Aid", 75, 150, FIRST_AID)
Changed()
Eq(j.skillCaps, nil, "a skill-up or training was kept")
local limit = j.skillTraining and j.skillTraining[1]
Check(limit, "the known limit increase is a distinct observation")
Eq(limit.skillLine, FIRST_AID, "the same profession is identified by skill line")
Eq(limit.before, 75, "the previous known limit")
Eq(limit.limit, 150, "the latest known limit")
local limitEntry = R.Gather(j, limit.t, limit.t + 1, {})
Check(table.concat(ns.UI.JourneyText.Lines(limitEntry, limit.t), " "):find("My skill limit in First Aid rose from 75 to 150.", 1, true),
    "the account describes the new limit without inferring a trainer")

--------------------------------------------------------------------------
Section("a cap reached, where and when")

mock.now = mock.now + 600
mock.position = { x = 0.5, y = 0.25 }
Skill(1, "Mining", 75, 75, MINING)
Changed("CHAT_MSG_SKILL")
Check(j.skillCaps and #j.skillCaps == 1, "the cap was not kept")
local cap = j.skillCaps[1]
Eq(cap.t, mock.now, "when it was reached")
Eq(cap.mapID, MULGORE, "the zone it was reached in")
Eq(cap.x, 0.5, "where it was reached")
Eq(cap.skillLine, MINING, "which profession")
Eq(cap.name, "Mining", "the profession's name")
Eq(cap.rank, 75, "the cap reached")
Check(cap.level, "the level it was reached at")

-- A burst: the chat line and the skill event of one skill-up are one
-- reading, and staying at the cap is nothing new.
mock.fire("CHAT_MSG_SKILL")
mock.fire("SKILL_LINES_CHANGED")
Eq(#mock.timers, 1, "a burst of skill changes was read more than once")
mock.RunTimers()
Eq(#j.skillCaps, 1, "staying at the cap was kept again")

-- Trained, climbed again, and the next cap is one more.
Skill(1, "Mining", 75, 150, MINING)
Changed()
Skill(1, "Mining", 149, 150, MINING)
Changed()
mock.now = mock.now + 60
Skill(1, "Mining", 150, 150, MINING)
Changed()
Eq(#j.skillCaps, 2, "the second cap was not kept")
Eq(j.skillCaps[2].rank, 150, "the second cap's rank")

-- A secret reading is no reading.
Skill(1, "Mining", mock.secret(150), 150, MINING)
Changed()
Eq(#j.skillCaps, 2, "a secret skill was read")

--------------------------------------------------------------------------
Section("not watching: a cap reached meanwhile is not one")

ns.JourneyCapture.SetEnabled(false)
Skill(5, "First Aid", 149, 150, FIRST_AID)
Changed()
Skill(5, "First Aid", 150, 150, FIRST_AID)
Changed()
ns.JourneyCapture.SetEnabled(true)
Changed()
Eq(#j.skillCaps, 2, "a cap reached while the route was off was kept")

-- A client without the API reads nothing and breaks nothing.
do
    local G, I = _G.GetProfessions, _G.GetProfessionInfo
    _G.GetProfessions, _G.GetProfessionInfo = nil, nil
    Changed()
    _G.GetProfessions, _G.GetProfessionInfo = G, I
    Eq(#j.skillCaps, 2, "no API, yet a cap")
    local before = #j.skillTraining
    Skill(5, "First Aid", 150, 225, FIRST_AID)
    Changed()
    Eq(#j.skillTraining, before, "an unavailable baseline cannot establish a limit change")
end

Section("an unreadable profession leaves readable professions observable")
do
    Skill(1, "Mining", 224, 225, MINING)
    Skill(5, "First Aid", 224, 225, FIRST_AID)
    Changed()
    local caps = #j.skillCaps
    Skill(1, "Mining", 225, 225, MINING)
    Skill(5, "First Aid", mock.secret(225), 225, FIRST_AID)
    Changed()
    Eq(#j.skillCaps, caps + 1, "Mining reaches its cap while First Aid's rank is unreadable")
    Eq(j.skillCaps[caps + 1].skillLine, MINING, "the milestone belongs to the readable profession")
    Skill(5, "First Aid", 225, 225, FIRST_AID)
    Changed()
    Eq(#j.skillCaps, caps + 1, "First Aid resumes with a fresh baseline after the unreadable rank")

    Skill(5, "First Aid", 299, 300, FIRST_AID)
    Changed()
    local limits = #j.skillTraining
    Skill(1, "Mining", 225, 300, MINING)
    Skill(5, "First Aid", 300, 300, mock.secret(FIRST_AID))
    Changed()
    Eq(#j.skillTraining, limits + 1, "Mining's higher limit survives another profession's unreadable identity")
    Eq(j.skillTraining[limits + 1].skillLine, MINING, "the higher limit belongs to Mining")
    Skill(5, "First Aid", 300, 300, FIRST_AID)
    Changed()
    Eq(#j.skillCaps, caps + 1, "restoring First Aid's identity does not backdate a cap")
end

-- Kept to T.skillCaps, the oldest going.
do
    local r = {}
    for i = 1, J.T.skillCaps + 3 do P.Add(r, { t = i, skillLine = MINING, rank = 75 }, {}) end
    Eq(#r.skillCaps, J.T.skillCaps, "more caps kept than T.skillCaps")
    Eq(r.skillCaps[1].t, 4, "the oldest caps were not the ones to go")
end

--------------------------------------------------------------------------
Section("caps on the plates: they rank with the level-up (JRN-29)")

local d0 = mock.now + DAY
local r = {
    startedAt = d0, startLevel = 5, levels = {}, marks = {}, deaths = {},
    segments = {
        { kind = "stop", from = d0, to = d0 + 600, mapID = MULGORE, x = 0.1, y = 0.1, seconds = 600 },
    },
    skillCaps = {
        { t = d0 + 100, mapID = MULGORE, x = 0.7, y = 0.3, level = 5, skillLine = MINING, name = "Mining", rank = 75 },
        -- Reached in a dungeon: no spot of its own, placed by the route.
        { t = d0 + 200, level = 5, skillLine = FIRST_AID, name = "First Aid", rank = 150 },
    },
}
local e = R.Gather(r, d0, d0 + 1000, {})
Eq(#e.skillCaps, 2, "the caps in the stretch")
local moments = R.Moments(r, e, {})
local skills = {}
for _, m in ipairs(moments) do
    if m.kind == "skill" then skills[#skills + 1] = m end
end
Eq(#skills, 2, "a cap has no moment")
Eq(skills[1].cap.name, "Mining", "the moment does not carry its cap")
Eq(skills[1].x, 0.7, "a cap's moment is not where it was reached")
Eq(skills[2].x, 0.1, "a cap with no spot was not placed by the route")
Eq(R.Rank(skills[1]), R.RANK.find, "a cap does not rank with a first found")
Check(R.Rank(skills[1]) < R.RANK.level, "a cap does not outrank a level-up")
Check(R.Rank(skills[1]) < R.RANK.death, "a cap ranks below a death")
Eq(#R.Gather(r, d0 + 150, d0 + 1000, {}).skillCaps, 1, "a cap not in its stretch")

Section("a later skill limit recalls the observed cap on that profession")
local raised = { t = d0 + DAY, skillLine = FIRST_AID, name = "First Aid", before = 150, limit = 225 }
r.skillTraining = { raised }
local later = R.Gather(r, raised.t, raised.t + 1, {})
local story = ns.UI.JourneyText.PlanOuting(later, r).episodes[later]
Check(story and story.relatedAt == r.skillCaps[2].t, "the new limit links to reaching the cap even on another outing")
Eq(story.text, "I’d reached the limit of 150 in First Aid and could now work towards 225.",
    "the diary remembers the old achievement before looking ahead")
Check(story.claims[1].unit and story.claims[1].unit == story.claims[2].unit,
    "the joined sentence is supported by both reaching the cap and the limit changing")
raised.skillLine, raised.name = MINING, "Mining"
local independent = ns.UI.JourneyText.PlanOuting(later, r).episodes[later]
Check(independent and not independent.relatedAt, "an equal rank on a different profession supplies no earlier chapter")
Eq(independent.text, "My skill limit in Mining rose from 150 to 225.",
    "the new limit alone gives no credit for reaching the old one")

Section("a signaled cap is settled before leaving the world")
mock.fire("PLAYER_ENTERING_WORLD")
Skill(1, "Mining", 299, 300, MINING)
mock.RunTimers()
local beforeLeaving = #j.skillCaps
Skill(1, "Mining", 300, 300, MINING)
mock.fire("SKILL_LINES_CHANGED")
mock.fire("PLAYER_LEAVING_WORLD")
mock.fire("PLAYER_ENTERING_WORLD")
mock.RunTimers()
Eq(#j.skillCaps, beforeLeaving + 1, "the pending read records the cap once across loading")
Eq(j.skillCaps[#j.skillCaps].rank, 300, "the cap retains the readable rank")

Section("immediate training preserves the signaled cap and the new limit")
Skill(1, "Mining", 449, 450, MINING)
Changed()
local capsBeforeTraining, limitsBeforeTraining = #j.skillCaps, #j.skillTraining
Skill(1, "Mining", 450, 450, MINING)
mock.fire("CHAT_MSG_SKILL")
Skill(1, "Mining", 450, 525, MINING)
mock.fire("SKILL_LINES_CHANGED")
mock.RunTimers()
Eq(#j.skillCaps, capsBeforeTraining + 1, "the signaled cap survives training before the deferred read")
Eq(j.skillCaps[#j.skillCaps].rank, 450, "the milestone uses the prior training cap")
Eq(#j.skillTraining, limitsBeforeTraining + 1, "the new limit is recorded separately")
Eq(j.skillTraining[#j.skillTraining].limit, 525, "training retains its new limit")
