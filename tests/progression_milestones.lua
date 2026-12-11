local T = ...
local mock, F, Section, Check, Eq = T.mock, T.F, T.Section, T.Check, T.Eq
local PVP_FACTION, LEGACY_CHALLENGE, ENCORE_CHALLENGE = 2800, 61502, 64031
local rank, week = 2, 4
local achievements = {
    [LEGACY_CHALLENGE] = { name = "A Road of My Own", category = 15577 },
    [ENCORE_CHALLENGE] = { name = "The Long Road Back", category = 15620 },
    [300] = { name = "An Unrelated Achievement", category = 96, personal = true },
    [61503] = { name = "Someone Else's Road", category = 15577, personal = false },
    [61504] = { name = "An Old Accomplishment", category = 15577, personal = true },
    [63972] = { name = "An Unreadable Accomplishment", category = 15577, personal = mock.secret(true) },
}

_G.ToggleLegacySystemUI = function() error("the diary must leave the panel closed") end
_G.GetAchievementCategory = function(id)
    local achievement = achievements[id]
    return achievement and achievement.category
end
_G.GetAchievementInfo = function(id)
    local a = achievements[id]
    if a then return id, a.name, 0, true, 12, 1, 2026, nil, nil, nil, nil, false, a.personal end
end
_G.C_MajorFactions = { GetMajorFactionProgressionInfo = function(faction)
    if faction == PVP_FACTION then return { renownLevel = rank, maxLevel = 14, weekNumber = week } end
end }

local ns = T.Boot()
local Journey, Text = ns.Journey, ns.UI.JourneyText
local start = ns.DayStart(mock.now) + 10 * 3600
mock.now, mock.mapID, mock.zone, mock.subZone = start, 1412, "Mulgore", "Stonebrook Ford"
mock.SetUnit("player", F.Like(F.SELF, { level = 43 }))
local function Records()
    return Journey.List(Journey.Mine(), "progressionMilestones")
end
local function Enter()
    mock.fire("PLAYER_ENTERING_WORLD", true, false)
    mock.RunTimers()
end
local function Renown(faction, after, before)
    mock.fire("MAJOR_FACTION_RENOWN_LEVEL_CHANGED", faction, after, before)
end

Section("a settled baseline supplies no retrospective promotion")
Enter()
Renown(PVP_FACTION, 2, 1)
Eq(#Records(), 0, "login state and stale event are baseline only")

Section("the rank event names the faction and a corroborated promotion")
rank = 3
Renown(2801, 3, 2)
Renown(PVP_FACTION, mock.secret(3), 2)
Eq(#Records(), 0, "other faction and restricted payload do not record a promotion")
Renown(PVP_FACTION, 3, 2)
Renown(PVP_FACTION, 3, 2)
Eq(#Records(), 1, "a matching promotion is kept once")
Eq(Records()[1].before, 2, "the earlier rank is retained")
Eq(Records()[1].rank, 3, "the new rank is retained")
Check(Records()[1].diaryRecordID, "promotion has a durable diary identity")

Renown(PVP_FACTION, 4, 3)
Eq(#Records(), 1, "a lagging read does not invent an immediate promotion")
rank = 4
mock.RunTimers()
Eq(#Records(), 2, "matching delayed client state confirms the earning event")
mock.fire("PLAYER_LEAVING_WORLD")
Enter()
Renown(PVP_FACTION, 4, 3)
Eq(#Records(), 2, "a stale promotion after loading is skipped")

Section("a Legacy challenge needs current-character credit and a new earning event")
mock.fire("ACHIEVEMENT_EARNED", 300, false)
mock.fire("ACHIEVEMENT_EARNED", 61503, false)
mock.fire("ACHIEVEMENT_EARNED", 61504, true)
mock.fire("ACHIEVEMENT_EARNED", 63972, false)
mock.RunTimers()
Eq(#Records(), 2, "unrelated, account-only, old and unreadable completions cannot become entries")
mock.fire("ACHIEVEMENT_EARNED", LEGACY_CHALLENGE, false)
achievements[LEGACY_CHALLENGE].personal = true
mock.RunTimers()
mock.fire("ACHIEVEMENT_EARNED", LEGACY_CHALLENGE, false)
Eq(#Records(), 3, "confirmation and duplicate delivery produce one character entry")
Eq(Records()[3].achievementID, LEGACY_CHALLENGE, "the entry preserves the challenge identity")
Check(Records()[3].diaryRecordID, "challenge has a durable diary identity")

achievements[ENCORE_CHALLENGE].personal = true
mock.fire("ACHIEVEMENT_EARNED", ENCORE_CHALLENGE)
Eq(#Records(), 4, "a recognised Encore category and nullable receipt can be confirmed")

Section("state changes while route recording is paused are baseline on resume")
ns.SetSetting("keepRoute", false)
rank = 5
Renown(PVP_FACTION, 5, 4)
ns.SetSetting("keepRoute", true)
Renown(PVP_FACTION, 5, 4)
Eq(#Records(), 4, "paused and stale promotions are skipped")

Section("the diary writes attributed promotion and challenge entries")
local journey = Journey.Mine()
local outing = ns.JourneyRecap.Gather(journey, start, mock.now + 1, ns.JourneyRecap.Context(ns.ownGUID), nil, true)
local story = Text.OutingStory(outing, mock.now, {}, Text.PlanOuting(outing, journey))
local words = table.concat(story.lines, " ")
Check(words:find("I was promoted to PvP rank 3.", 1, true), "the promoted rank reaches the outing story")
Check(words:find("I completed the Legacy challenge “A Road of My Own”.", 1, true), "the confirmed challenge reaches the outing story")
Check(not words:find("Someone Else's Road", 1, true), "another character's accomplishment stays out of the story")

Section("contiguous promotions can arrive before the rank read updates")
mock.now = start + T.DAY
local chainAt = mock.now
Renown(PVP_FACTION, 6, 5)
Renown(PVP_FACTION, 7, 6)
Eq(#Records(), 4, "the chain remains pending until client state confirms it")
rank = 7
mock.RunTimers()
Eq(#Records(), 5, "the final read confirms the contiguous promotion chain")
Eq(Records()[5].before, 5, "the chain retains the rank before it began")
Eq(Records()[5].rank, 7, "only the confirmed final rank is recorded")
local root = ((arg[0] or ""):match("^(.*)[/\\]") or "tests") .. "/.."
local Copy = dofile(root .. "/tests/fixtures/WetlandsCopy.lua").Copy
local chain = Copy(ns, chainAt, false)
Check(chain:find("My PvP rank rose from 5 to 7.", 1, true) and not chain:find("rank 6", 1, true),
    "Copy describes the confirmed endpoints without adding an intermediate promotion: " .. chain)

Section("a saved rank without its previous value reads as a milestone")
mock.now = mock.now + 60
Journey.Append(journey, ns.ProgressionMilestones.list, { kind = "rank", rank = 9 }, {})
local legacy = ns.JourneyRecap.Gather(journey, mock.now, mock.now + 1, ns.JourneyRecap.Context(ns.ownGUID), nil, true)
local legacyStory = Text.OutingStory(legacy, mock.now, {}, Text.PlanOuting(legacy, journey))
Check(table.concat(legacyStory.lines, " "):find("I reached PvP rank 9.", 1, true),
    "a record with no previous rank keeps the wording neutral")

mock.now = mock.now + T.DAY
Journey.Append(journey, ns.ProgressionMilestones.list, { kind = "rank", before = 4.5, rank = 7 }, {})
local malformed = Copy(ns, mock.now, false)
Check(malformed:find("I reached PvP rank 7.", 1, true) and not malformed:find("from 4 to 7", 1, true),
    "a fractional starting rank does not describe a promotion: " .. malformed)

Section("Legacy points identify new challenge categories without an addon update")
local newChallenge, accountChallenge, oldChallenge = 66001, 66002, 66003
local newCategory, legacyCurrency = 15901, 4225
achievements[newChallenge] = { name = "Beyond the Far Ridge", category = newCategory, personal = true }
achievements[accountChallenge] = { name = "An Account Accomplishment", category = newCategory, personal = false, points = 1 }
achievements[oldChallenge] = { name = "An Earlier Accomplishment", category = newCategory, personal = true, points = 1 }
_G.Constants = { LegacyConsts = { LEGACY_POINTS_TRAIT_CURRENCY_ID = legacyCurrency } }
_G.C_Traits = {
    GetTraitCurrencyForAchievement = function(currency, id)
        if currency == legacyCurrency and achievements[id] then return achievements[id].points or 0 end
    end,
}

mock.now = mock.now + T.DAY
local earnedAt, before = mock.now, #Records()
mock.fire("ACHIEVEMENT_EARNED", 300, false)
mock.fire("ACHIEVEMENT_EARNED", accountChallenge, false)
mock.fire("ACHIEVEMENT_EARNED", oldChallenge, true)
mock.RunTimers()
Eq(#Records(), before, "zero points, another character and old credit cannot write an entry")

mock.fire("ACHIEVEMENT_EARNED", newChallenge, false)
Eq(#Records(), before, "unconfirmed challenge data does not write an immediate entry")
achievements[newChallenge].points = 1
mock.now = earnedAt + 1
mock.RunTimers()
mock.fire("ACHIEVEMENT_EARNED", newChallenge, false)
Eq(#Records(), before + 1, "a live challenge outside the old category list is recorded exactly once")
local record = Records()[before + 1]
Eq(record.t, earnedAt, "confirmation preserves the earning time")
Eq(record.achievementID, newChallenge, "the achievement retains its game identity")
Eq(record.categoryID, newCategory, "the achievement retains its new game category")
local fresh = Copy(ns, earnedAt, false)
Check(fresh:find("I completed the Legacy challenge “Beyond the Far Ridge”.", 1, true),
    "Copy writes the newly recognised challenge as a personal accomplishment: " .. fresh)
