local T = ...
local ns = T.Boot()
local Diary, mock = ns.UI.YourDiary, T.mock
local owner = ns.ownGUID
local noon = ns.DayStart(mock.now) - 9 * T.DAY + 12 * 3600
local nextDay, lastDay = noon + 2 * T.DAY, noon + 4 * T.DAY
local archive = {
    version = 1,
    journal = {
        { id = 19001, t = noon + 90, title = "The Miller’s Letter", zone = "Eastwood" },
        { id = 19002, t = nextDay + 70, title = "The Broken Sluice", zone = "Eastwood" },
        { id = 19003, t = lastDay, title = "Salt for the Watch", zone = "West Heath" },
        { id = 19004, title = "An Undated Delivery", zone = "West Heath" },
    },
    areaSeen = { ["area:Eastwood:Willow Mill"] = noon,
        ["area:Eastwood:Lower Sluice"] = nextDay, ["area:West Heath:Low Gate"] = lastDay + 90 },
    levelObservations = { { t = noon - 30, level = 4 }, { t = nextDay + 180, level = 8 } },
}
local required = { [19001] = 4, [19002] = 6, [19003] = 9, [19004] = 55 }
local prerequisites = {}
_G.LibQuestieDB = { RequireContract = function(version) return version == 3 end, Quest = {
    Get = function(id, field)
        if field == "requiredLevel" then return required[id] end
        if field == "preQuestSingle" then return prerequisites[id] end
    end,
} }
ns.db.chronicleArchive = { [owner] = archive }
ns.Journey.Begin(owner, noon + 6 * T.DAY, 12, 1429)
ns.UI.ShowJournal(nil, "journey")
local page = ns.UI.JourneyPage()
local function refresh()
    ns.Touch()
    ns.UI.RefreshJourneyPage(false)
    if not page.daily then Diary.ToggleOrder() end
end
local function read(at, expanded)
    local opened = Diary.OpenOutingAt(at)
    if not opened then return "" end
    for _, item in ipairs(page.items) do
        if item.chapterKey == "outing-details" then
            if (page.outingDetails == item.detailScope) ~= expanded then item.action() end
            break
        end
    end
    local previous, copied = StaticPopup_Show, ""
    StaticPopup_Show = function(which, ...)
        if which ~= "ADVENTURERS_DIARY_COPY_OUTING" then return previous(which, ...) end
        return { EditBox = { SetMultiLine = function() end, SetFocus = function() end,
            HighlightText = function() end, SetText = function(_, text) copied = text end } }
    end
    local action = Diary.OutingCopyItem(page, page.recap.entries[page.open])
    if action then action.action() end
    StaticPopup_Show = previous
    return copied
end
local function contains(text, phrase)
    return text:find(phrase, 1, true) ~= nil
end
local function reading(at, label, title)
    local initial, details = read(at, false), read(at, true)
    local entry = page.recap.entries[page.open]
    local ref = entry.outings[page.piece].ref
    Diary.ToggleOrder()
    local level = page.recap.entries[page.open]
    if os.getenv("AD_ARCHIVE_PROOF") then
        local rubric = page.items[page.rubrics[page.open]]
        print("DATE\n" .. initial .. "\n\nEXPANDED DATE\n" .. details)
        print("\nLEVEL LEDGER\n" .. (rubric.title or "") .. "\n\nLEVEL\n" .. read(at, false))
        if not page.daily then print("\nEXPANDED LEVEL\n" .. read(at, true)) end
        print("\nOUTING REFERENCE\n" .. ref .. "\n")
    end
    T.Check(contains(initial, label), "Date Copy carries the evidence bounds for " .. title)
    T.Check(contains(initial, title), "Date Copy tells the dated hand-in " .. title)
    T.Check(not page.daily and level.kind == "day" and level.day == entry.day and level.outings[page.piece].ref == ref,
        "Level opens the same archived outing " .. title)
    T.Eq(read(at, false), initial, "ordinary Copy preserves the same events and uncertainty in Level")
    T.Eq(read(at, true), details, "expanded Copy preserves the same dated evidence in Level")
    T.Check(not page.daily, "reopening the archived moment stays in Level")
    T.Eq(#level.pieces, #level.outings, "Level prepares only the projected dated chapters")
    Diary.ToggleOrder()
    T.Check(page.daily and page.recap.entries[page.open].day == entry.day
        and page.recap.entries[page.open].outings[page.piece].ref == ref,
        "returning to Date keeps the same archived outing")
    return initial, details
end

T.Section("an older archive carries its own reading through Date and Level")
refresh()
local canPrint = os.getenv("AD_ARCHIVE_BASELINE")
if canPrint then
    for _, at in ipairs({ noon, nextDay, lastDay }) do
        print("DATE\n" .. read(at, false) .. "\n\nEXPANDED DATE\n" .. read(at, true))
        Diary.ToggleOrder()
        local rubric = page.items[page.rubrics[page.open]]
        print("\nLEVEL LEDGER\n" .. (rubric.title or "") .. "\n")
        if not page.daily then Diary.ToggleOrder() end
    end
    return
end
local main = reading(noon, "Level 4–8", "The Miller’s Letter")
T.Check(contains(main, "Willow Mill"), "the recorded place orients the opening without an authored note")
reading(nextDay, "Level 4–8", "The Broken Sluice")
reading(lastDay, "Level 9–12", "Salt for the Watch")
T.Check(not contains(read(lastDay, true), "An Undated Delivery"),
    "a quest without a date supplies neither dated prose nor a level requirement")

local dated, k = Diary.OutingAt(noon)
local authored = "Leave the letter dry. | Exactly as written."
T.Check(ns.JournalMemories.SetOutingNote(owner, dated.day, dated.outings[k].from, authored, dated.outings[k].ref),
    "a player can keep a note on the archived outing")
refresh()
local _, details = reading(noon, "Level 4–8", "The Miller’s Letter")
T.Check(contains(details, authored), "Copy keeps the player’s note verbatim")

T.Section("a separate archive sequence and conflicting records")
archive.journal = { { id = 19005, t = nextDay, title = "An Oilskin Parcel", zone = "North Bank" },
    { id = 19006, t = lastDay, title = "News for the Ferry", zone = "North Bank" } }
archive.areaSeen = { ["area:North Bank:River Ferry"] = nextDay + 40 }
archive.levelObservations = { { t = nextDay - 60, level = 5 }, { t = lastDay + 60, level = 10 } }
required[19005], required[19006] = 5, 8
refresh()
reading(nextDay, "Level 5–10", "An Oilskin Parcel")
reading(lastDay, "Level 8–10", "News for the Ferry")
required[19006] = 14
refresh()
local conflicting = read(lastDay, true)
T.Check(contains(conflicting, "News for the Ferry") and not contains(conflicting, "Level "),
    "conflicting records withhold the estimate and preserve the dated deed")
if os.getenv("AD_ARCHIVE_PROOF") then print("CONFLICTING ARCHIVE\n" .. conflicting .. "\n") end

T.Section("a place and undated hand-in cannot place the character at a level")
local route = ns.Journey.Mine()
route.startLevel = ns.Journey.MaxLevel()
archive.journal = { { id = 19004, title = "An Undated Delivery" } }
archive.levelObservations = nil
refresh()
local thin = read(nextDay + 40, true)
T.Check(contains(thin, "River Ferry") and not contains(thin, "An Undated Delivery")
    and not contains(thin, "Level "), "thin archive keeps the place without a guessed level or date")
if os.getenv("AD_ARCHIVE_PROOF") then print("THIN ARCHIVE\n" .. thin .. "\n") end

T.Section("one-sided bounds use only dated evidence")
local cap = ns.Journey.MaxLevel()
archive.journal[1] = { id = 19005, t = lastDay, title = "An Oilskin Parcel" }
archive.levelObservations = { { t = nextDay + 60, level = 5 }, { t = mock.now + 1, level = 11 } }
required[19005] = 8
refresh()
reading(nextDay + 40, "Level ≤5", "River Ferry")
reading(lastDay, "Level ≥8", "An Oilskin Parcel")
T.Check(not contains(read(lastDay, false), "I reached level"), "a bound never becomes a dated level-up")
required[19005] = cap
refresh()
local capped = read(lastDay, false)
T.Check(contains(capped, "Level " .. cap) and not contains(capped, "Level ≥"),
    "a requirement at the cap cannot imply levels above it")
ns.db.meta.chronicleAfter = nextDay + 80
refresh()
T.Check(not Diary.OutingAt(nextDay + 40), "the reset barrier removes earlier evidence and its navigation")
T.Check(contains(read(lastDay, true), "Based on quest requirements."),
    "later retained requirements can still bound a dated reading")

T.Section("an archived outing before recording began on the same book date")
route.startedAt, route.startLevel = lastDay + 1800, 12
route.sittings = ns.Sittings.Lines({ { from = lastDay + 1800, to = lastDay + 3000 } })
ns.Journey.Level(route, 13, lastDay + 2400, { mapID = 1429, subZone = "Goldshire" })
required[19005] = 8
refresh()
reading(lastDay, "Level 8–12", "An Oilskin Parcel")
local observed = read(lastDay + 2400, false)
T.Check(contains(observed, "I reached level 13") and not contains(observed, "Level "),
    "the native outing on the same date retains its observed level")

T.Section("an older route started with an unreadable level")
route.startLevel, route.levels = 1, {}
archive.journal[1] = { id = 19005, t = lastDay, title = "An Oilskin Parcel" }
required[19005] = nil
refresh()
T.Check(not contains(read(lastDay, false), "Level 1"),
    "the old default does not establish a level-one ceiling")
ns.Journey.Level(route, 9, lastDay + 2400, { mapID = 1429, subZone = "Goldshire" })
refresh()
reading(lastDay, "Level ≤9", "An Oilskin Parcel")

T.Section("archived outings remember a corroborated change of place")
ns.db.meta.chronicleAfter = nil
route.startLevel, route.startedAt = 12, lastDay + T.DAY
archive.levelObservations = nil
archive.journal = {
    { id = 19005, t = lastDay + 210, title = "An Oilskin Parcel", zone = "North Bank" },
    { id = 19006, t = lastDay + 220, title = "News for the Ferry", zone = "North Bank" },
}
archive.areaSeen = {
    ["area:West Heath:Low Gate"] = lastDay,
    ["area:West Heath:Border Water"] = lastDay + 60,
    ["area:North Bank:Border Water"] = lastDay + 65,
    ["area:North Bank:River Ferry"] = lastDay + 190,
}
required[19005], required[19006] = 8, 8
refresh()
local moved, movedDetails = reading(lastDay, "Level ≤12", "Low Gate")
T.Check(contains(moved, "I went from Low Gate to River Ferry.") and not contains(moved, "I reached Low Gate.")
    and not contains(moved, "I went to Border Water."),
    "a corroborated change of place carries the outing without a repeated opening or border alias")
T.Check(contains(movedDetails, "River Ferry at") and contains(movedDetails, "An Oilskin Parcel at"),
    "expanded Copy retains the exact place and confirming hand-in")
local _, handInReceipts = movedDetails:gsub("An Oilskin Parcel at ", "")
T.Eq(handInReceipts, 1, "expanded Copy keeps one receipt for the hand-in that confirms the arrival")

archive.journal = {}
archive.areaSeen["area:North Bank:Lower Reach"] = lastDay + 240
refresh()
local visited, visitedDetails = reading(lastDay, "Level ≤12", "Low Gate")
T.Check(contains(visited, "I went from Low Gate to River Ferry."),
    "a second named visit can corroborate an arrival on a quiet route")
local _, placeReceipts = visitedDetails:gsub("Lower Reach at ", "")
T.Eq(placeReceipts, 1, "expanded Copy keeps one receipt for the place that confirms the arrival")

archive.areaSeen["area:West Heath:Upper Crossing"] = lastDay + 240
refresh()
local ambiguous, ambiguousDetails = reading(lastDay, "Level ≤12", "Low Gate")
T.Check(not contains(ambiguous, "to River Ferry.") and contains(ambiguousDetails, "River Ferry at"),
    "a single new area and conflicting observations at the same second cannot explain the route")

archive.areaSeen["area:West Heath:Upper Crossing"] = nil
archive.areaSeen["area:West Heath:Miller’s Yard"] = lastDay + 300
archive.areaSeen["area:West Heath:Miller’s Orchard"] = lastDay + 360
refresh()
local returned = reading(lastDay, "Level ≤12", "River Ferry")
T.Check(contains(returned, "I went from River Ferry to Miller’s Yard.") and not contains(returned, "I reached Low Gate."),
    "after an observed return, the final corroborated arrival can be back in the opening zone")

T.Section("a dated quest sequence reads as one undertaking")
archive.areaSeen = { ["area:West Heath:Low Gate"] = lastDay }
archive.journal = {
    { id = 19005, t = lastDay - T.DAY + 60, title = "The Beacon", zone = "West Heath" },
    { id = 19006, t = lastDay + 60, title = "The Beacon", zone = "West Heath" },
    { id = 19010, t = lastDay + 90, title = "Supplies for the Watch", zone = "West Heath" },
    { id = 19007, t = lastDay + 120, title = "The Beacon", zone = "West Heath" },
    { id = 19011, t = lastDay + 150, title = "Supplies for the Watch", zone = "West Heath" },
    { id = 19008, t = lastDay + 180, title = "An Ordinary Errand", zone = "West Heath" },
}
prerequisites[19006], prerequisites[19007] = { 19005 }, { 19006 }
prerequisites[19011] = { 19010 }
refresh()
local progression, progressionDetails = reading(lastDay, "Level 8–12", "The Beacon")
local _, titleMentions = progression:gsub("The Beacon", "")
T.Eq(titleMentions, 1, "verified steps share their title in one story")
T.Check(contains(progression, "I worked through part of “The Beacon”.") and not contains(progression, "An Ordinary Errand")
    and not contains(progression, "Supplies for the Watch"), "the day follows one undertaking without a list of errands")
for _, stamp in ipairs({ "12:01", "12:02" }) do
    local _, uses = progressionDetails:gsub("The Beacon at " .. stamp, "")
    T.Eq(uses, 1, "each hand-in keeps one timed receipt at " .. stamp)
end
T.Check(contains(progressionDetails, "Supplies for the Watch at 12:01")
    and contains(progressionDetails, "Supplies for the Watch at 12:02"), "the other undertaking still has both receipts")
local note = "I left the wick dry. | Exactly as written."
local noted = { ref = "chronicle:quest:19007:" .. (lastDay + 120), at = lastDay + 120 }
T.Check(ns.JournalMemories.SetEncounterNote(owner, noted, note), "an archived hand-in can carry an encounter note")
refresh()
local notedCopy = read(lastDay, true)
T.Check(contains(notedCopy, "The Beacon at 12:02") and contains(notedCopy, note),
    "grouping preserves the noted hand-in and its verbatim note")
T.Check(ns.JournalMemories.SetEncounterNote(owner, noted, ""), "clear the synthetic encounter note")
prerequisites[19007] = { 19006, 19008 }
refresh()
local alternatives = read(lastDay, false)
T.Check(not contains(alternatives, "“The Beacon”") and contains(alternatives, "worked through part of “Supplies for the Watch”"),
    "alternative prerequisites leave the first quest ungrouped while another verified sequence can lead")
prerequisites[19006], prerequisites[19007], prerequisites[19011] = nil, nil, nil
refresh()
local unlinked, unlinkedDetails = read(lastDay, false), read(lastDay, true)
T.Check(not contains(unlinked, "worked through part of") and not contains(unlinked, "carried on with")
    and contains(unlinkedDetails, "The Beacon at 12:01")
    and contains(unlinkedDetails, "The Beacon at 12:02"), "a shared title alone cannot combine the hand-ins")

T.Section("solitary archived hand-ins carry forward verified work or their recorded setting")
archive.journal = {
    { id = 19011, t = noon, title = "The Gate Key", zone = "Eastwood" },
    { id = 19012, t = lastDay, title = "The Ferry Pass", zone = "North Bank" },
}
archive.areaSeen = {}
archive.levelObservations = nil
prerequisites[19012] = { 19011 }
refresh()
local continued, continuedDetails = read(lastDay, false), read(lastDay, true)
T.Check(contains(continued, "After “The Gate Key”, I turned in “The Ferry Pass” in North Bank."),
    "an archived result follows its uniquely observed prerequisite without needing chapter metadata")
T.Check(contains(continuedDetails, "The Gate Key at") and contains(continuedDetails, "The Ferry Pass at"),
    "the reader can check both dates in Details")
Diary.ToggleOrder()
T.Eq(read(lastDay, false), continued, "the connected entry also reads in Level")
prerequisites[19012] = nil
refresh()
local unlinked = read(lastDay, false)
T.Check(contains(unlinked, "In North Bank, I turned in “The Ferry Pass”.") and not contains(unlinked, "The Gate Key"),
    "nearby unrelated evidence supplies no callback")
prerequisites[19012] = { 19011 }
archive.journal[#archive.journal + 1] = { id = 19011, t = noon + 60, title = "The Gate Key", zone = "Eastwood" }
refresh()
T.Check(contains(read(lastDay, false), "In North Bank, I turned in “The Ferry Pass”."),
    "an ambiguous earlier hand-in leaves the local setting")
prerequisites[19012] = nil
archive.areaSeen["area:North Bank:Ferry Yard"] = noon - 120
refresh()
T.Check(contains(read(lastDay, false), "Back in North Bank, I turned in “The Ferry Pass”."),
    "an archived return recalls the earlier zone after a recorded change of setting")
archive.areaSeen["area:West Heath:Crossing"] = noon + 60
refresh()
T.Check(contains(read(lastDay, false), "In North Bank, I turned in “The Ferry Pass”."),
    "conflicting preceding places leave the current zone without calling it a return")

T.Section("dated archive reading receipts and quiet readings")
ns.db.meta.chronicleAfter = nil
local quietDay, taleDay = noon + T.DAY, noon + 3 * T.DAY
archive.journal = { { id = 19001, t = noon + 180, title = "The Miller’s Letter", zone = "Eastwood" } }
archive.areaSeen = { ["area:Eastwood:Willow Mill"] = noon }
archive.library = {
    ["The Cooper’s Clue"] = noon + 60,
    ["The Watch at Dusk"] = quietDay + 60,
    ["The Undated Ledger"] = 0,
    [""] = quietDay + 20,
}
archive.tales = { Eastwood = noon + 120, ["West Heath:2"] = taleDay + 60, [":1"] = quietDay + 120 }
archive.levelObservations = { { t = noon - 30, level = 4 }, { t = lastDay, level = 8 } }
refresh()
local busyCopy, busyDetails = read(noon, false), read(noon, true)
local quietCopy, quietDetails = read(quietDay + 60, false), read(quietDay + 60, true)
local taleCopy, taleDetails = read(taleDay + 60, false), read(taleDay + 60, true)
if os.getenv("AD_ARCHIVE_PROOF") then
    print("BUSY COPY\n" .. busyCopy .. "\nBUSY DETAILS\n" .. busyDetails)
    print("QUIET COPY\n" .. quietCopy .. "\nQUIET DETAILS\n" .. quietDetails)
    print("TALE COPY\n" .. taleCopy .. "\nTALE DETAILS\n" .. taleDetails)
end
T.Check(contains(busyCopy, "The Miller’s Letter") and not contains(busyCopy, "The Cooper’s Clue")
    and not contains(busyCopy, "A tale"), "reading receipts leave a stronger deed in the main entry")
T.Check(contains(busyDetails, "12:01, I opened “The Cooper’s Clue”.")
    and contains(busyDetails, "12:02, A tale from Eastwood played."), "Details retains both timed reading receipts")
T.Check(contains(quietCopy, "I opened “The Watch at Dusk”.") and not contains(quietDetails, "The Undated Ledger")
    and not contains(quietDetails, "I opened “”.") and not contains(quietDetails, "12:00, I opened"),
    "a quiet day has a supported opening and rejects evidence with no date or title")
T.Check(not contains(quietDetails, "A tale from  played."),
    "a suffixed playback key still needs a title after normalisation")
T.Check(contains(taleCopy, "A tale from West Heath played.")
    and not contains(taleDetails, "I heard"), "a tale records playback without a claim about hearing the story")
reading(quietDay + 60, "Level 4–8", "The Watch at Dusk")

T.Section("an overlapping archive opening does not retell a source already woven into a scene")
local savedLoad = mock.LoadAddon
mock.LoadAddon = function(...)
    local loaded = savedLoad(...)
    local capture = loaded.ReadingSources.CapturePage
    loaded.ReadingSources.CapturePage = function(session, data)
        local id = capture(session, data)
        if id then
            loaded.db.chronicleArchive = { [loaded.ownGUID] = { version = 1, journal = {},
                library = { [data.title] = mock.now } } }
        end
        return id
    end
    return loaded
end
local root = ((arg[0] or ""):match("^(.*)[/\\]") or "tests") .. "/.."
local fiction = dofile(root .. "/tests/fixtures/WriterReadings.lua")
local woven = fiction.QuestWithAnEnding(root, mock, "bookLore")
mock.LoadAddon = savedLoad
for _, copy in ipairs({ woven.main, assert(woven.settled) }) do
    local _, uses = copy:gsub("The Drover’s Ledger", "")
    T.Check(uses == 1 and contains(copy, "“The Drover’s Ledger” says Red Rocks")
        and not contains(copy, "I opened “The Drover’s Ledger”."), "live and settled Copy keep one woven source")
end
local _, expandedUses = woven.expanded:gsub("The Drover’s Ledger", "")
T.Check(expandedUses == 2 and contains(woven.expanded, "14:05, I opened “The Drover’s Ledger”."),
    "expanded Copy keeps one opening receipt alongside the woven source")
if os.getenv("AD_ARCHIVE_PROOF") then
    print("WOVEN COPY\n" .. woven.main .. "\nWOVEN DETAILS\n" .. woven.expanded
        .. "\nSETTLED WOVEN COPY\n" .. woven.settled)
end
