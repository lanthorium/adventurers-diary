local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()
local J, Diary, Pad = ns.UI.Journal, ns.UI.YourDiary, ns.UI.Pad
local guid = F.FRIEND.guid
local earlier = ns.DayStart(mock.now) - 2 * T.DAY + 36000
local reunion = ns.DayStart(mock.now) + 36000
local map = 1413
mock.now = reunion

ns.Characters.Observe(guid, { first = "Numa", surname = "Pompilius", class = "WARRIOR", faction = "Horde" })
ns.Diary.Add(guid, { quiet = true })
local journey = ns.Journey.Begin(ns.ownGUID, earlier, 10, map)
local function Visit(at)
    local finish = at + 1200
    journey.segments[#journey.segments + 1] = { kind = "stop", from = at, to = finish, seconds = 1200,
        mapID = map, x = 0.5, y = 0.5, r = 20, levelFrom = 10, levelTo = 10, act = { combat = 100 },
        diaryRecordID = ns.Journey.NewID(journey) }
    ns.Sessions.New({ source = "group", startedAt = at, endedAt = finish,
        participants = { [guid] = { since = at, last = finish, seconds = 1200, zones = { "The Barrens" } } } })
    local join = ns.Interactions.Add(guid, "group_join", { time = at + 30 })
    return { from = at, to = finish, id = ns.Journey.NewID(journey), entryID = ns.Journey.NewID(journey) }, join
end
local first = Visit(earlier)
journey.sittings = ns.Sittings.Lines({ first })
ns.Journey.Touch()
ns.GearHistory.Record(guid, { [1] = { link = "|cff1eff00|Hitem:155:0:0:0|h[Travel cap]|h|r", icon = 5155 } })
for i = 1, 15 do
    ns.Notes.Add(guid, ("A note for the road %d."):format(i), { time = earlier + 1300 + i * 60 })
end

local function Find(action)
    local list = J.journal.profile.timeline
    for i, line in ipairs(list.data) do
        if line.actionKey == action then return i, line end
    end
end

Section("person recall opens from the existing reunion toast and returns to the profile")
ns.SetSetting("toasts", true)
ns.UI.Reunion(guid, "group")
local toast = ns.UI.Toast.toast
Check(toast and toast:IsShown(), "reunion toast is shown")
toast.button:Click("LeftButton")
Eq(ns.UI.JournalView(), "people", "the toast still opens the person's profile")
Eq(J.selected, guid, "the right person is selected")
local index, line = Find("recall-open")
Check(index, "the profile offers a recall link")
Check(line.text:find(ns.UI.Format.DayMonth(earlier), 1, true), "the recall link identifies the earlier date")

local list = J.journal.profile.timeline
list:SetPosition(72)
list:Reveal(index)
local position = list.pos
Check(position > 0, "the mock tests restoration at a scrolled position")
local row = list:RowOf(index)
row.scripts.OnMouseUp(row, "LeftButton")
Eq(ns.UI.JournalView(), "journey", "the link opens the outing in Your Diary")
local entry = Diary.OutingAt(earlier)
Eq(Diary.page.recap.entries[Diary.page.open].day, entry.day, "the earlier date was selected")
local back
for i, item in ipairs(Diary.page.items) do
    if item.chapterKey == "chapter-person-return" then
        Diary.page.entries:Reveal(i)
        back = Diary.page.entries:RowOf(i)
        break
    end
end
Check(back, "the outing offers the profile return")
back:Click("LeftButton")
Eq(ns.UI.JournalView(), "people", "Back returns to People")
Eq(J.selected, guid, "Back restores the person")
Eq(list.pos, position, "Back restores the profile position")

Section("the same link and hide action can be reached with a controller")
local book = J.journal
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
local catcher = Pad.Catcher(book)
local function Press(key)
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end
local function Current()
    return Pad.Scope("people").focus:Current()
end
local _, recall = Find("recall-open")
J.FocusTimelineLine(recall)
Eq(Current().line, recall, "the pad can focus the recall row")
Press("PAD1")
Eq(ns.UI.JournalView(), "journey", "A follows the same link")
Press("PAD2")
Eq(ns.UI.JournalView(), "people", "B returns to the person")
Eq(Current().line and Current().line.actionKey, "recall-open", "B restores the recall link focus")
Press("PADDDOWN")
Eq(Current().line and Current().line.actionKey, "recall-hide", "Hide suggestion is next to the link")
Press("PADDDOWN")
Eq(Current().key, "gear", "the existing outfit follows recall in controller order")
Press("PADDUP")
Press("PAD1")
Eq(Find("recall-open"), nil, "A hides the suggestion")
Check(Diary.OutingAt(earlier), "hiding the suggestion retained its outing")
ns.UI.ShowJournal(guid)
Eq(Find("recall-open"), nil, "ordinary profile entry still respects the hidden suggestion")

Section("a deferred reunion keeps its earlier date and stale links stay on the profile")
Check(ns.DiaryRecall.Restore(), "restore the hidden earlier entry")
mock.now = reunion + ns.Reunions.Cooldown() + 1
local request = { defer = true }
ns.UI.Reunion(guid, "group", request)
Check(request.release, "the reunion snapshot was held")

local later = reunion + T.DAY
mock.now = later + T.DAY
local second, latestJoin = Visit(later)
journey.sittings = ns.Sittings.Lines({ first, second })
ns.Journey.Touch()
request.release()
Check(toast:IsShown(), "the deferred toast was shown")
toast.button:Click("LeftButton")
local _, deferred = Find("recall-open")
Check(deferred and deferred.text:find(ns.UI.Format.DayMonth(earlier), 1, true), "the reunion opens its own pre-join context")
ns.UI.ShowJournal(guid)
local _, stale = Find("recall-open")
Check(stale and stale.text:find(ns.UI.Format.DayMonth(later), 1, true), "ordinary profile entry uses the later evidence")
ns.Interactions.Remove(guid, latestJoin)
stale.action()
Eq(ns.UI.JournalView(), "people", "a deleted source cannot redirect the link")
local _, remaining = Find("recall-open")
Check(remaining and remaining.text:find(ns.UI.Format.DayMonth(earlier), 1, true), "the profile refreshes to the supported earlier outing")

Section("a verified earlier fight leads through the ordinary People recall link")
ns.Interactions.Add(guid, "group_join", { time = later + 60 })
local confirmedAt = earlier + 130
ns.Instances.New({
    instanceType = "party", instanceID = 33, name = "Shadowfang Keep",
    startedAt = earlier + 30, endedAt = earlier + 150,
    members = { { guid = guid, joined = earlier + 30, sharedEncounters = { [9004] = true } } },
    pulls = { { id = 1004, name = "Test Guardian", start = earlier + 70, stop = confirmedAt,
        killed = true, memorableID = 9004 } },
})
ns.UI.ShowJournal(guid)
local confirmedIndex, confirmed = Find("recall-open")
Check(confirmed and confirmed.text:find(ns.UI.Format.DayMonth(earlier), 1, true),
    "the profile links to the verified earlier fight even after a more recent group join")
list:Reveal(confirmedIndex)
local confirmedRow = list:RowOf(confirmedIndex)
confirmedRow.scripts.OnMouseUp(confirmedRow, "LeftButton")
Eq(ns.UI.JournalView(), "journey", "the existing People action opens the verified outing")
Eq(Diary.page.recap.entries[Diary.page.open].day, ns.DayStart(earlier), "recall opens the fight's date")
