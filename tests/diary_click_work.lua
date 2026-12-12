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
    sittings[#sittings + 1] = { from = at, to = at + 240, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
    journey.segments[#journey.segments + 1] = { kind = "stop", from = at, to = at + 240, seconds = 240,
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
mock.now = latest + 300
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
