local T = ...
local mock, Check, Eq = T.mock, T.Check, T.Eq
local ns = T.Boot()
local diary = ns.UI.YourDiary
local start = ns.DayStart(mock.now) + 10 * 3600
local older, latest = start - 60 * T.DAY, start + T.DAY
local map = 1436
local journey = ns.Journey.Begin(ns.ownGUID, older, 12, map)
local spot = { mapID = map, x = 0.53, y = 0.51, subZone = "Sentinel Hill" }
local sittings = {}
local quest = 990101
local function Sitting(at)
    sittings[#sittings + 1] = { from = at, to = at + 600, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
    journey.segments[#journey.segments + 1] = { kind = "stop", from = at, to = at + 600, seconds = 600,
        mapID = map, x = spot.x, y = spot.y, subZone = spot.subZone, r = 20, levelFrom = 12, levelTo = 12,
        diaryRecordID = ns.NewJourneyID() }
end
local function Step(at, id, cycle, state, title, recipient)
    return ns.Journey.Append(journey, "questEpisodes", { t = at, kind = state, state = state, questID = id,
        cycle = cycle, title = title, handInNpcName = recipient, handInNpcID = recipient and 42 }, spot)
end
for i = 0, 29 do
    local at = older + i * T.DAY
    Sitting(at)
    for q = 1, 36 do Step(at + q, quest + q, i + 1, "turnedIn", "Another Errand") end
end
Sitting(start)
Step(start + 35, quest, 100, "objectivesMet", "The Lantern Delivery")
Sitting(latest)
Step(latest + 40, quest, 100, "turnedIn", "The Lantern Delivery", "Warden Elm")
journey.sittings = ns.Sittings.Lines(sittings)
mock.now = latest + 700
ns.Journey.Touch()

T.Section("opening a dated outing computes each sitting's date once")
local originalDate = date
local calls = 0
_G.date = function(format, at)
    if format == "*t" and at == older then calls = calls + 1 end
    return originalDate(format, at)
end
local ok, opened = pcall(function()
    ns.UI.ShowJournal(nil, "journey")
    return diary.OpenOutingAt(latest + 40)
end)
_G.date = originalDate
Check(ok and opened, "the recorded outing opens through Your Diary")
Check(calls > 0 and calls < 10, "the first sitting's calendar day was computed " .. calls .. " times")

T.Section("a Details click avoids materializing older unrelated quest records")
local page = ns.UI.JourneyPage()
local function ClickDetails()
    for i, item in ipairs(page.items) do
        if item.detailScope and item.action then
            page.entries:Reveal(i)
            page.entries:RowOf(i):Click()
            return true
        end
    end
end
local originalRange = ns.Journey.Range
local originalKeyedRange = ns.Journey.RangeByKey
local read = 0
ns.Journey.Range = function(j, list, ...)
    local rows = originalRange(j, list, ...)
    if j == journey and list == "questEpisodes" then read = read + #rows end
    return rows
end
if originalKeyedRange then
    ns.Journey.RangeByKey = function(j, list, ...)
        local rows = originalKeyedRange(j, list, ...)
        if j == journey and list == "questEpisodes" then read = read + #rows end
        return rows
    end
end
local clicked, found = pcall(ClickDetails)
ns.Journey.Range, ns.Journey.RangeByKey = originalRange, originalKeyedRange
Check(clicked and found and page.outingDetails, "clicking Details expands the current reading")
Check(read < 50, "one Details click should not retrieve " .. read .. " unrelated quest records")
local words = {}
for _, item in ipairs(page.items) do
    words[#words + 1] = item.text or ""
end
Check(table.concat(words, "\n"):find("The Lantern Delivery", 1, true), "the expanded reading keeps the selected quest")
Eq(page.recap.entries[page.open].day, ns.DayStart(latest), "the selected date stays open")

T.Section("reading the same chapter reuses the scene plan")
local originalPlan = diary.BookText.ChapterPlan
local planned = 0
diary.BookText.ChapterPlan = function(...)
    planned = planned + 1
    return originalPlan(...)
end
local hidden, foundAgain = pcall(ClickDetails)
diary.BookText.ChapterPlan = originalPlan
Check(hidden and foundAgain and not page.outingDetails, "Details closes on the same chapter")
Eq(planned, 0, "changing display state does not compose the same chapter again")

T.Section("a cold Date tab keeps the reader open during preparation")
local selected, offset = page.open, page.entries.offset
mock.clockStep = 5
page.dateTab:Click()
Check(not diary.ArchiveOpen(page), "the click returns before a cold calendar has been built")
Check(page.entries:IsShown() and page.open == selected and page.entries.offset == offset,
    "the selected chapter and its scroll position stay visible")
Check(page.calendarStatus:IsShown(), "the pending request gives visible feedback")
local pendingTimers = #mock.timers
page.dateTab:Click()
Eq(#mock.timers, pendingTimers, "repeated presses share the running job")
for i = 1, 150 do
    mock.RunTimers()
    if diary.ArchiveOpen(page) then break end
end
mock.clockStep = 0
Check(diary.ArchiveOpen(page) and page.archive.left:IsShown(), "the prepared calendar opens from the timer")
Check(not page.calendarStatus:IsShown(), "the loading status is gone when the calendar is visible")
Eq(page.archive.selected.day, ns.DayStart(latest), "it opens on the selected date")

T.Section("live data invalidation offers a retry without moving the reader")
diary.ToggleHistory()
mock.clockStep = 5
page.dateTab:Click()
ns.Journey.Touch()
mock.RunTimers()
mock.clockStep = 0
Check(not diary.ArchiveOpen(page), "a request from the old version cannot publish")
Eq(page.calendarStatus:GetText(), ns.L["The diary changed. Try again."], "the reader is told how to retry")
Check(page.calendarStatus:IsShown(), "the retry message is visible")

T.Section("leave the book while the calendar is preparing")
ns.Journey.Touch()
ns.UI.RefreshJourneyPage(false)
mock.clockStep = 5
page.dateTab:Click()
Check(not diary.ArchiveOpen(page), "the refreshed calendar waits for its new data")
ns.UI.SetJournalView("people")
for i = 1, 5 do mock.RunTimers() end
mock.clockStep = 0
Check(ns.UI.JournalShowing("people") and not diary.ArchiveOpen(page), "the canceled job cannot reopen the calendar")
Check(not page.calendarStatus:IsShown(), "leaving the ribbon clears the pending status")

T.Section("the Level to Chapter tab also prepares its date index between frames")
ns.UI.ShowJournal(nil, "journey")
if page.daily then diary.ToggleOrder() end
Check(not page.daily, "the reader is on Level")
page.days = nil
mock.clockStep = 5
page.order:Click()
Check(not page.daily and page.calendarStatus:IsShown(), "the Level reader remains visible while preparing Chapter")
for i = 1, 500 do
    mock.RunTimers()
    if page.daily then break end
end
mock.clockStep = 0
Check(page.daily and page.recap == page.days, "the Chapter tab opens using the prepared dated index")
