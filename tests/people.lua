-- The People index and the data version it is kept by (JNL-1, JNL-6):
-- what moves ns.dataVersion, what must not, and that the index follows.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()

local A, B = F.STRANGER, F.PUG
local Builds = ns._test.PeopleBuilds

local function Names(list)
    local names = {}
    for i = 1, #list do names[i] = list[i].name end
    return table.concat(names, ",")
end

mock.mapID, mock.zone, mock.inInstance, mock.pvpType = 1412, "Mulgore", false, nil
mock.position = { x = 0.5, y = 0.5 }
mock.fire("PLAYER_ENTERING_WORLD", false, false)

ns.Characters.Observe(A.guid, { first = "Bram", surname = "Redfen", level = 12, faction = "Horde" })
ns.Diary.Add(A.guid, { source = "test" })

--------------------------------------------------------------------------
Section("the data version (People index)")

local v = ns.dataVersion
ns.Diary.SetNote(A.guid, "met at the well")
Check(ns.dataVersion > v, "a diary edit did not move the data version")

-- A rename reaches the list: name, sort order and search.
Eq(Names(ns.People.Query({ search = "redfen" })), "Bram Redfen", "before the rename")
ns.Characters.Observe(A.guid, { first = "Bram", surname = "Moonhoof" })
Eq(Names(ns.People.Query({})), "Bram Moonhoof", "a rename did not reach the People list")
Eq(Names(ns.People.Query({ search = "moonhoof" })), "Bram Moonhoof", "the new name is not searchable")
Eq(Names(ns.People.Query({ search = "redfen" })), "Bram Moonhoof", "the old name is no longer searchable (DIA-9)")
Eq(ns.People.Stats(A.guid).sortName, "bram moonhoof", "sort name not renamed")

-- A level or faction change is indexed too.
ns.Characters.Observe(A.guid, { level = 13 })
Eq(ns.People.Stats(A.guid).levelNow, 13, "a level-up did not reach the index")

-- Observing without a change keeps the index: the same name, a first-name-
-- only read (DIA-2a), the same level, a field the index does not copy.
ns.People.Index()
local built = Builds()
v = ns.dataVersion
ns.Characters.Observe(A.guid, { first = "Bram", surname = "Moonhoof", level = 13, faction = "Horde" })
ns.Characters.Observe(A.guid, { first = "Bram" })
ns.Characters.Observe(A.guid, { guild = "Some Guild", class = "DRUID" })
Eq(ns.dataVersion, v, "an unchanged observation moved the data version")
ns.People.Index()
Eq(Builds(), built, "an unchanged observation rebuilt the index")

-- A stranger is not in the index: their renames and rows change nothing.
ns.Characters.Observe(B.guid, { first = "Norwood", surname = "Sparks", level = 10 })
ns.Characters.Observe(B.guid, { first = "Norwood", surname = "Longs", level = 11 })
ns.Interactions.Add(B.guid, "trade", {})
Eq(ns.dataVersion, v, "a stranger moved the data version")

-- A diary entry's row is a meeting.
ns.Interactions.Add(A.guid, "trade", {})
Check(ns.dataVersion > v, "a diary entry's trade did not move the data version")
Eq(ns.People.Stats(A.guid).timesMet, 1, "the trade is not a meeting")

-- Opening the journal twice with nothing written in between builds once.
ns.UI.ShowJournal()
built = Builds()
ns.UI.CloseJournal()
ns.UI.ShowJournal()
Eq(Builds(), built, "reopening an unchanged journal rebuilt the index")
ns.UI.SetJournalView("people")
Eq(Builds(), built, "turning to People rebuilt an unchanged index")
ns.UI.RefreshJournal()
Eq(Builds(), built, "RefreshJournal rebuilt an unchanged index")

-- ... and a write in between is seen on the next open.
ns.UI.CloseJournal()
ns.Diary.AddTag(A.guid, "friend")
ns.UI.ShowJournal()
Eq(Builds(), built + 1, "a write while closed was not picked up on opening")
Eq(Names(ns.People.Query({ tag = "friend" })), "Bram Moonhoof", "the tag is not in the index")

-- A mouseover on an unchanged diary entry: sightings, "last seen", the
-- nearby toast's stats. None of it is a write the index reads.
built, v = Builds(), ns.dataVersion
local Unit = F.Like(A, { name = { "Bram", "Moonhoof" }, level = 13 })
mock.SetUnit("mouseover", Unit)
mock.fire("UPDATE_MOUSEOVER_UNIT")
ns._test.DrainSightings()
Check(#ns.Sightings.For(A.guid) > 0, "the mouseover never reached the sightings")
Check(ns.Characters.Get(A.guid).seen, "the mouseover did not set last seen")
ns.People.Index()
Eq(ns.dataVersion, v, "a mouseover on an unchanged diary entry moved the data version")
Eq(Builds(), built, "a mouseover on an unchanged diary entry rebuilt the index")
mock.SetUnit("mouseover", nil)
ns.UI.CloseJournal()

-- Together (the trade above opened the session): a pulse in the same second
-- as the last one changes nothing the index reads; a later one does.
mock.now = mock.now + 10
ns.Sessions.Together(A.guid, "nearby", true)
local seconds = ns.People.Stats(A.guid).seconds
v = ns.dataVersion
ns.Sessions.Together(A.guid, "nearby")
Eq(ns.dataVersion, v, "a same-second pulse moved the data version")
mock.now = mock.now + 30
ns.Sessions.Together(A.guid, "nearby")
Check(ns.dataVersion > v, "time together did not move the data version")
Eq(ns.People.Stats(A.guid).seconds, seconds + 30, "time together not in the index")

-- Forgetting someone drops them from the index.
ns.Characters.Forget(A.guid)
Eq(Names(ns.People.Query({})), "", "a forgotten entry is still indexed")

Section("finding people by a remembered encounter")
local function Search(text)
    return ns.People.Query({ search = text })
end
ns.Characters.Observe(A.guid, { first = "Bram", class = "PRIEST" })
ns.Diary.Add(A.guid, { source = "test" })
ns.Characters.Observe(B.guid, { first = "Norwood", class = "DRUID" })
local now = ns.Now()
local gift = ns.Interactions.Add(B.guid, "trade", {
    time = now - 120, where = { zone = "Westfall" }, context = { received = {
        { link = "|cff112233|Hitem:9001:0|h[Lesser Healing Potion]|h|r", count = 3 },
        { link = "Linen Cloth", count = 5 } } } })
local sent = ns.Interactions.Add(B.guid, "trade", { time = now - 60, where = { zone = "Redridge" },
    context = { given = { { link = "Iron Ore", count = 2 } } } })
local run = ns.Instances.New({ startedAt = now - 40, endedAt = now - 20, name = "The Deadmines",
    members = { { guid = A.guid, class = "PRIEST" }, { guid = B.guid, class = "DRUID" },
        { guid = ns.ownGUID, class = "PRIEST" } } })

local result = Search("  HeALing   Potion  ")
Eq(#result, 1, "one person behind the item")
Eq(result[1].guid, B.guid, "the stranger who gave the potion")
Eq(result[1].entry, nil, "search inked the stranger")
Eq(result[1].match.row, gift, "search lost the exact earlier exchange")
Check(result[1].match.text:find("Gave you 3", 1, true) and result[1].match.text:find("Lesser Healing Potion", 1, true)
    and result[1].match.text:find("Westfall", 1, true), "reason must name the direction, quantity, item and place")
Eq(Search("Iron Ore")[1].match.row, sent, "outgoing trade not found")
Check(Search("Iron Ore")[1].match.text:find("You gave them", 1, true), "outgoing trade direction reversed")
Eq(#Search("healing redridge"), 0, "words from two trades were combined")
Eq(#Search("healing linen"), 0, "words from two different items were combined")
Eq(#Search("9001"), 0, "matched hidden link metadata")
Eq(#Search("priest deadmines"), 1, "dungeon and class failed to narrow the roster")
Eq(Search("Deadmines priest")[1].match.visit, run, "wrong dungeon run")
Eq(Search("Deadmines druid")[1].guid, B.guid, "pencilled party member missing")
Eq(Search("Norwood ore")[1].match.row, sent, "name and item did not combine")
Eq(#ns.People.Query({ search = "ore", tag = "friend" }), 0, "stranger passed a diary-only filter")
Eq(ns.People.Query({ search = "potion", zone = "Redridge" })[1].match.row, gift, "their other meeting zone hid the matching trade")
Eq(Names(Search("   ")), "Bram", "blank query exposed strangers")
Eq(ns.People.Stats(A.guid).match, nil, "search reason leaked into the normal profile")
ns.Diary.AddTag(A.guid, "Deadmines")
Eq(Search("Deadmines priest")[1].match.visit, run, "a tag hid the matching meeting")
Eq(Search("Bram")[1].match.kind, "profile", "a plain name opened an arbitrary encounter")
Check(ns.People.HasPencilled(), "search unavailable for someone still pencilled in")
ns.Interactions.Remove(B.guid, gift)
Eq(#Search("potion"), 0, "removed trade stayed searchable")
ns.Characters.Forget(B.guid)
Eq(#Search("Norwood Deadmines"), 0, "run resurrected a forgotten stranger")
