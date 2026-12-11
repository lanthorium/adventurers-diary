local T = ...
local mock, F, Section, Check, Eq = T.mock, T.F, T.Section, T.Check, T.Eq
local PET, OTHER_PET = "BattlePet-0-000000000101", "BattlePet-0-000000000102"
local owned, petInfo = { OTHER_PET }, {}
_G.C_PetJournal = {
    GetOwnedPetIDs = function() return owned end,
    GetPetInfoTableByPetID = function(id) return petInfo[id] end,
}

local ns = T.Boot()
local Journey = ns.Journey
local first = ns.DayStart(mock.now) + T.DAY + 10 * 3600
local second = first + T.DAY
local where = { mapID = 1412, subZone = "Stonebrook Ford" }
mock.SetUnit("player", F.Like(F.SELF, { level = 43 }))

local function Enter(at)
    mock.fire("PLAYER_LEAVING_WORLD")
    mock.now, mock.mapID, mock.zone, mock.subZone = at, 1412, "Mulgore", "Stonebrook Ford"
    mock.fire("PLAYER_ENTERING_WORLD", true, false)
    mock.RunTimers()
end

local function Entries(owner)
    return ns.Milestones and ns.Milestones.Entries(owner or ns.ownGUID) or {}
end

local function Find(words, owner)
    for _, row in ipairs(Entries(owner)) do
        if row.words:find(words, 1, true) then return row end
    end
end

Section("the same index can look up existing personal milestones across dated outings")
Enter(first)
local j = Journey.Mine()
Journey.Level(j, 45, first + 15, where)
Journey.Append(j, "mountMilestones", { t = first + 20, kind = "learn", name = "Journeyman Riding", spellID = 33391 }, where)
local legacy = Journey.Append(j, "progressionMilestones", { t = first + 22, kind = "legacy", achievementID = 70001,
    name = "A Road of My Own" }, where)
Journey.Append(j, "skillTraining", { t = first + 24, name = "Cooking", before = 75, limit = 150 }, where)
Journey.Append(j, "travelMilestones", { t = first + 26, kind = "discovery", name = "Stonebrook Ford" }, where)
Journey.Append(j, "travelMilestones", { t = first + 30, kind = "return", name = "Stonebrook Ford" }, where)
Check(Find("Reached level 45"), "an observed level pin has a milestone even on an older route")
Check(Find("Journeyman Riding") and Find("A Road of My Own") and Find("Cooking"), "different sources have entries together")
Check(Entries()[1].words:find("Discovered Stonebrook Ford", 1, true), "latest milestone comes before older ones")
Eq(Find("Journeyman Riding").at, first + 20, "the milestone points to the exact recorded time")

Section("the index honours visibility and character ownership")
Check(ns.History.EraseRevision(ns.ownGUID, ns.History.Ref(legacy, "progressionMilestones")), "erase the fictional challenge")
Eq(Find("A Road of My Own"), nil, "erased evidence does not resurface")
local alt = Journey.Begin(F.FRIEND.guid, first, 20, 1412)
Journey.Append(alt, "mountMilestones", { t = first + 23, kind = "ride", name = "Swift Grey Steed", mountID = 8 }, where)
Check(Find("Swift Grey Steed", F.FRIEND.guid), "another character's own route has its own entries")
Eq(Find("Swift Grey Steed"), nil, "the active diary does not claim another character's ride")

Section("the first confirmed companion pet makes a dated entry")
petInfo[PET] = { speciesID = 83, name = "Silver Tabby Cat" }
mock.now = first + 50
owned = { PET, OTHER_PET }
mock.fire("NEW_PET_ADDED", PET)
mock.RunTimers()
Eq(Find("Silver Tabby Cat"), nil, "another addition to an existing collection is not its first")

owned = {}
Enter(second)
mock.now = second + 20
mock.fire("NEW_PET_ADDED", PET)
Eq(Find("Silver Tabby Cat"), nil, "the event waits for the collection to confirm the new pet")
owned = { PET }
mock.RunTimers()
mock.fire("NEW_PET_ADDED", PET)
mock.now = second + 60
ns.Campfire.Add(j, mock.now, ns.Where())
local copy = dofile("tests/fixtures/WetlandsCopy.lua").Copy
local words = copy(ns, second + 20, false)
Check(words:find("My pet collection was empty when Silver Tabby Cat joined it.", 1, true),
    "dated Copy names the first companion without claiming who acquired it: " .. words)
Eq(Find("Silver Tabby Cat").at, second + 20, "delayed confirmation keeps the time of the native event")
local pets = 0
for _, row in ipairs(Entries()) do if row.words:find("Silver Tabby Cat", 1, true) then pets = pets + 1 end end
Eq(pets, 1, "duplicate notifications leave one achievement")

Section("learning a new profession is distinct from knowing it on login")
local third = second + T.DAY
mock.professions[1] = { name = "Mining", rank = 1, max = 75, line = 186 }
Enter(third)
mock.fire("SKILL_LINES_CHANGED")
mock.RunTimers()
Eq(Find("Learned Mining"), nil, "profession already known at login is only a baseline")
mock.now = third + 20
mock.professions[2] = { name = "Herbalism", rank = 1, max = 75, line = 182 }
mock.fire("SKILL_LINES_CHANGED")
mock.professions[2].rank = 2
mock.fire("SKILL_LINES_CHANGED")
mock.RunTimers()
Check(Find("Learned Herbalism"), "an observed new profession at starting skill appears in Milestones")
mock.now = third + 60
ns.Campfire.Add(j, mock.now, ns.Where())
local learning = copy(ns, third + 20, false)
Check(learning:find("I learned Herbalism.", 1, true), "dated Copy uses the learned profession: " .. learning)

mock.professions[2].line = mock.secret(182)
mock.fire("SKILL_LINES_CHANGED")
mock.RunTimers()
mock.professions[2].line = 182
mock.professions[3] = { name = "Cooking", rank = 1, max = 75, line = 185 }
mock.fire("SKILL_LINES_CHANGED")
mock.RunTimers()
Eq(Find("Learned Cooking"), nil, "recovering from an unreadable profession does not date a lesson")

Section("first victories require a confirmed outcome for this character")
local fourth = third + T.DAY
local function Raid(id, at, inferred)
    ns.history.instances[id] = { id = id, me = ns.ownGUID, name = "Onyxia’s Lair", instanceID = 249,
        instanceType = "raid", startedAt = at - 20, endedAt = at, bossTotal = 1, bossesKilled = { "Onyxia" },
        inferred = inferred and { Onyxia = "loot" } or nil }
end
Raid(101, fourth + 100, true)
Eq(Find("First recorded clear of Onyxia"), nil, "a loot-only inference is not a full confirmed clear")
Raid(102, fourth + 200)
Raid(103, fourth + 300)
Eq(Find("First recorded clear of Onyxia").at, fourth + 200, "the first confirmed clear has the right outing time")
local function Battle(at, winner, state)
    return ns.Matches.New({ map = 489, mapName = "Warsong Gulch", startedAt = at - 45, endedAt = at,
        faction = 0, winner = winner, state = state })
end
Battle(fourth + 400, 0, "left")
Battle(fourth + 500, 1, "complete")
Eq(Find("First recorded victory in Warsong Gulch"), nil, "an exit or defeat is not a victory")
Battle(fourth + 600, 0, "noboard")
Battle(fourth + 700, 0, "complete")
Eq(Find("First recorded victory in Warsong Gulch").at, fourth + 600, "the first confirmed win does not require the score board")

Section("new milestone passages survive settling without rewriting nearby entries")
local sittings = {}
for _, at in ipairs({ first, second, third }) do
    sittings[#sittings + 1] = { from = at, to = at + 90, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
end
j.sittings = ns.Sittings.Lines(sittings)
Journey.Touch()
mock.now = fourth + 800
local openPet, openProfession = copy(ns, second + 20, false), copy(ns, third + 20, false)
local diary = ns.UI.YourDiary
diary.BookText.Settle(mock.now)
Eq(#ns.PublishedBook.FindPassages(ns.ownGUID, "when Silver Tabby Cat joined it", diary.PlainOutingText), 1,
    "the pet survives as a settled passage")
Eq(#ns.PublishedBook.FindPassages(ns.ownGUID, "I learned Herbalism.", diary.PlainOutingText), 1,
    "the lesson survives as a settled passage")
Eq(copy(ns, second + 20, false), openPet, "settling preserves the full pet outing")
local settledProfession = copy(ns, third + 20, false)
Eq(settledProfession:match("^[^\n]+"), openProfession:match("^[^\n]+"), "the settled lesson stays on the day it was learned")
Eq(settledProfession:match("[^\n]+$"), openProfession:match("[^\n]+$"), "settling preserves the profession lesson's wording")

if os.getenv("AD_MILESTONE_SAMPLE") then
    local ordinary = copy(ns, first + 22, false)
    io.write("EARLIER OUTING\n", ordinary, "\n\nPET OUTING\n", words, "\n\nPROFESSION OUTING\n", learning, "\n")
end
