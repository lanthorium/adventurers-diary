local T = ...
local mock, F, Section, Check, Eq = T.mock, T.F, T.Section, T.Check, T.Eq
local APPRENTICE, JOURNEYMAN = 33388, 33391
local known, listed, collected = {}, {}, {}
local catalog = { 17, 18 }

_G.Enum = { SpellBookSpellBank = { Player = 0 } }
_G.C_SpellBook = {
    IsSpellKnown = function(spell) return known[spell] == true end,
    IsSpellInSpellBook = function(spell) return listed[spell] == true end,
}
_G.C_Spell = { GetSpellName = function(spell)
    return spell == APPRENTICE and "Apprentice Riding" or spell == JOURNEYMAN and "Journeyman Riding" or nil
end }
_G.C_MountJournal = {
    GetMountIDs = function() return catalog end,
    GetMountInfoByID = function(id)
        local name = id == 17 and "Chestnut Mare" or "Swift White Steed"
        local owned = collected[id]
        if owned == nil then owned = false end
        return name, 40000 + id, 1, false, false, 1, false, false, nil, false, owned, id
    end,
}

local ns = T.Boot()
local Journey = ns.Journey
local CopyOuting = dofile("tests/fixtures/WetlandsCopy.lua").Copy
local first = ns.DayStart(mock.now) + T.DAY + 10 * 3600
local second, third = first + T.DAY, first + 2 * T.DAY
local mountWords = "Chestnut Mare was the first mount in my collection."

mock.SetUnit("player", F.Like(F.SELF, { level = 43 }))

local function Enter(at)
    mock.fire("PLAYER_LEAVING_WORLD")
    mock.now, mock.mapID, mock.zone, mock.subZone = at, 1412, "Mulgore", "Stonebrook Ford"
    mock.fire("PLAYER_ENTERING_WORLD", true, false)
    mock.RunTimers()
end

local function Record(kind)
    return ns.MountMilestones.Record(Journey.Mine(), kind)
end

local function Copy(at, label, details)
    local words = CopyOuting(ns, at, details)
    if os.getenv("AD_MOUNT_SAMPLE") then io.write(label, "\n", words, "\n\n") end
    return words
end

Section("a mount on an already populated account is not a first")
collected[18] = true
Enter(first)
collected[17] = true
mock.fire("NEW_MOUNT_ADDED", 17)
mock.RunTimers()
Eq(Record("collect"), nil, "a later account mount does not become this character's first acquisition")

Section("an unreadable collection or ambiguous simultaneous additions cannot establish a first")
collected[17], collected[18] = false, mock.secret(false)
Enter(first + 3)
collected[17], collected[18] = true, false
mock.fire("NEW_MOUNT_ADDED", 17)
mock.RunTimers()
Eq(Record("collect"), nil, "an unreadable baseline does not prove an empty collection")
collected[17], collected[18] = false, false
Enter(first + 6)
mock.fire("NEW_MOUNT_ADDED", 17)
collected[17], collected[18] = true, true
mock.fire("NEW_MOUNT_ADDED", 18)
mock.RunTimers()
Eq(Record("collect"), nil, "two mounts without a confirmed first cannot establish their order")

Section("route suspension cancels pending confirmations")
collected[17], collected[18] = false, false
Enter(first + 9)
mock.fire("NEW_MOUNT_ADDED", 17)
ns.JourneyCapture.SetEnabled(false)
collected[17] = true
mock.RunTimers()
ns.JourneyCapture.SetEnabled(true)
mock.fire("NEW_MOUNT_ADDED", 17)
mock.RunTimers()
Eq(Record("collect"), nil, "the interruption cannot date the new collection state")

Section("the first confirmed collection mount is distinct from a ride and a Riding lesson")
collected[17] = false
Enter(first + 12)
mock.now = first + 25
known[APPRENTICE], listed[APPRENTICE] = true, true
mock.fire("LEARNED_SPELL_IN_SKILL_LINE", APPRENTICE, 7, false)
mock.now = first + 42
mock.fire("NEW_MOUNT_ADDED", mock.secret(17))
mock.fire("NEW_MOUNT_ADDED", 17)
Eq(Record("collect"), nil, "an event alone does not establish a collection addition")
collected[17] = true
mock.now = first + 43
mock.RunTimers()
mock.fire("NEW_MOUNT_ADDED", 17)
collected[18] = true
mock.fire("NEW_MOUNT_ADDED", 18)
local mount = Record("collect")
mock.now = first + 70
ns.Campfire.Add(Journey.Mine(), mock.now, ns.Where())
local sittings = {}
for _, at in ipairs({ first, second, third }) do
    sittings[#sittings + 1] = { from = at, to = at + 90, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
end
Journey.Mine().sittings = ns.Sittings.Lines(sittings)
Journey.Touch()
-- Render the baseline too, so both versions can be reviewed on the same input.
local firstCopy = Copy(first + 25, "FIRST OUTING", false)
Check(firstCopy:find(mountWords, 1, true), "dated Copy names the first mount in the collection: " .. firstCopy)
Eq(mount.mountID, 17, "the first addition keeps its exact native identity")
Eq(mount.t, first + 42, "confirmation preserves the earning event's time")
Check(mount.diaryRecordID and not Record("ride"), "an unlock has its own identity without creating a ride")
Check(firstCopy:find("I learned Apprentice Riding at Stonebrook Ford.", 1, true), "the lesson remains in the same outing")
local firstDetails = Copy(first + 25, "FIRST OUTING WITH DETAILS", true)
Check(firstDetails:find(mountWords, 1, true) and firstDetails:find("campfire", 1, true),
    "expanded Copy retains the named mount and the nearby campfire")

Section("an exact spellbook change includes Riding granted without the trainer event")
Enter(second)
mock.now = second + 20
known[JOURNEYMAN] = true
mock.fire("SPELLS_CHANGED")
Eq(ns.MountMilestones.Record(Journey.Mine(), "learn", JOURNEYMAN), nil, "a temporary known spell outside the book is insufficient")
mock.now = second + 45
listed[JOURNEYMAN] = true
mock.fire("SPELLS_CHANGED")
local lesson = ns.MountMilestones.Record(Journey.Mine(), "learn", JOURNEYMAN)
Check(lesson and lesson.t == mock.now, "the spellbook event alone records the exact rank and time")
mock.fire("LEARNED_SPELL_IN_SKILL_LINE", JOURNEYMAN, 7, false)
mock.fire("SPELLS_CHANGED")
local lessonCopy = Copy(mock.now, "LATER OUTING", false)
Check(lessonCopy:find("I learned Journeyman Riding at Stonebrook Ford.", 1, true),
    "the genuine spellbook transition writes the higher rank in Copy: " .. lessonCopy)
Eq(#Journey.List(Journey.Mine(), ns.MountMilestones.list), 3, "the two Riding signals create one lesson per rank")

Section("a mount vendor hand-in does not repeat the preceding Riding lesson")
Journey.Append(Journey.Mine(), "questEpisodes", {
    t = mock.now + 10, questID = 99202, cycle = 1, title = "Swift as the Wind", state = "turnedIn",
    gameBuild = 71139, handInNpcID = 3690, handInNpcName = "Harb Clawhoof", subZone = mock.subZone,
}, ns.Where())
mock.now = mock.now + 20
local training = Copy(mock.now - 20, "TRAINING AND VENDOR HAND-IN", false)
local _, times = training:gsub("I learned Journeyman Riding", "")
Eq(times, 1, "one training completion has one learning claim in Copy: " .. training)
local trainingDetails = Copy(mock.now - 20, "TRAINING AND VENDOR HAND-IN WITH DETAILS", true)
Check(trainingDetails:find("Harb Clawhoof", 1, true), "expanded Copy preserves the separate vendor hand-in")

Section("loading already owned mounts and ridden ranks writes no new milestones")
Enter(third)
mock.now = third + 25
mock.fire("SPELLS_CHANGED")
mock.fire("NEW_MOUNT_ADDED", 18)
ns.Campfire.Add(Journey.Mine(), mock.now, ns.Where())
local contrast = Copy(mock.now, "CONTRASTING OUTING", false)
Check(not contrast:find("Riding", 1, true) and not contrast:find("mount", 1, true),
    "stale state adds no dated accomplishment: " .. contrast)

Section("the first mount remains readable in the settled diary")
Journey.Mine().sittings = ns.Sittings.Lines(sittings)
Journey.Touch()
mock.now = third + ns.Sittings.GAP + 900
ns.UI.YourDiary.BookText.Settle(mock.now)
Check(#ns.PublishedBook.FindPassages(ns.ownGUID, mountWords, ns.UI.YourDiary.PlainOutingText) == 1,
    "settled passages keep the first mount exactly once")
Eq(Copy(first + 25, "FIRST OUTING AFTER SETTLING", false), firstCopy, "settled Copy preserves the full outing")
Eq(Copy(first + 25, "SETTLED FIRST OUTING WITH DETAILS", true), firstDetails, "the expanded settled reading keeps both moments")

Section("enabling the route for the first time arms mount capture after the journey is created")
local mountAPI = C_MountJournal
mock.Reset()
_G.C_MountJournal = mountAPI
collected[17], collected[18] = false, false
local fresh = T.Load()
mock.SetUnit("player", F.SELF)
mock.fire("ADDON_LOADED", fresh.addonName)
fresh.SetSetting("keepRoute", false)
mock.fire("PLAYER_LOGIN")
mock.fire("PLAYER_ENTERING_WORLD", true, false)
mock.RunTimers()
Eq(fresh.Journey.Mine(), nil, "the character starts with no journey")
fresh.JourneyCapture.SetEnabled(true)
collected[17] = true
mock.fire("NEW_MOUNT_ADDED", 17)
local firstAfterEnable = fresh.MountMilestones.Record(fresh.Journey.Mine(), "collect")
Check(firstAfterEnable and firstAfterEnable.mountID == 17, "first enable observes the new collection mount without a reload")
