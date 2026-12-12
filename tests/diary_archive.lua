local T = ...
local mock, Check, Eq = T.mock, T.Check, T.Eq
local ns = T.Boot()
local Diary, Memories = ns.UI.YourDiary, ns.JournalMemories
local me = ns.ownGUID
local function Date(year, month, day)
    return os.time({ year = year, month = month, day = day, hour = 12 })
end
local first, second, latest = Date(2025, 12, 23), Date(2026, 11, 18), Date(2026, 11, 19)
local alterac, dalaran = Date(2026, 11, 12), Date(2026, 11, 13)
local zephras, zephrasFlight, childMap = Date(2026, 11, 14), Date(2026, 11, 15), Date(2026, 11, 16)
local burning, blackrock, harbor, valanaar = Date(2026, 11, 7), Date(2026, 11, 8), Date(2026, 11, 9), Date(2026, 11, 10)
local mixedCity = Date(2026, 11, 11)
local overnight, winter = first + 12 * 3600 - 30, Date(2025, 12, 24)
local route = ns.Journey.Begin(me, first, 12, 1412)
mock.mapNames[1412], mock.mapNames[1413] = "Mulgore", "The Barrens"
mock.mapNames[1416], mock.mapNames[2521], mock.mapNames[2665] = "Alterac Mountains", "Zephras Isle", "Zephras Isle"
mock.mapNames[1428], mock.mapNames[1453] = "Burning Steppes", "Stormwind City"
mock.mapNames[2000] = "A Mulgore sub-map"
local firstPlace, secondPlace, latestPlace = "Camp Narache", "Stone Bridge", "Old Watchtower"
local function Stop(at, mapID, name)
    return { kind = "stop", from = at, to = at + 90, seconds = 90, mapID = mapID,
        x = 0.45, y = 0.55, subZone = name, levelFrom = 12, levelTo = 12 }
end
route.segments = {
    Stop(first, 1412, firstPlace), Stop(overnight, 1412, "Lantern Trail"),
    Stop(burning, 1428, "Dreadmaul Rock"), Stop(blackrock, 1428, "Blackrock Mountain"),
    Stop(valanaar, 2665, "Valanaar Skydocks"),
    Stop(winter, 1413, "Snowy Camp"), Stop(alterac, 1416, "A Mountain Pass"), Stop(dalaran, 1416, "The Eventide"),
    Stop(zephras, 2521, "A Wind Terrace"), Stop(zephrasFlight, 2665, "A Landing"), Stop(second, 1413, secondPlace),
    Stop(second + 1200, 1412, "Quiet Ridge"), Stop(latest, 1412, latestPlace),
}
local function CityStop(at, ending)
    for t = at, at + 180, 15 do
        local name = t >= at + 90 and ending or "Stormwind Harbor"
        ns.Journey.Feed(route, { t = t, mapID = 1453, city = true, subZone = name, level = 12,
            x = 0.4, y = 0.5, wx = 300, wy = 400, inst = 0 })
    end
    ns.Journey.Settle(route)
end
CityStop(harbor, "Stormwind Harbor")
CityStop(mixedCity, "The Trade District")
local function RecordStart(record)
    return (type(record) == "string" and ns.Journey.Unpack(record) or record).from
end
table.sort(route.segments, function(a, b) return RecordStart(a) < RecordStart(b) end)
route.sittings = ns.Sittings.Lines({
    { from = first, to = first + 90 }, { from = overnight, to = overnight + 90 },
    { from = burning, to = burning + 90 }, { from = blackrock, to = blackrock + 90 },
    { from = harbor, to = harbor + 180 }, { from = valanaar, to = valanaar + 90 },
    { from = mixedCity, to = mixedCity + 180 },
    { from = winter, to = winter + 90 }, { from = alterac, to = alterac + 90 }, { from = dalaran, to = dalaran + 90 },
    { from = zephras, to = zephras + 90 }, { from = zephrasFlight, to = zephrasFlight + 90 }, { from = second, to = second + 90 },
    { from = second + 1200, to = second + 1290 }, { from = latest, to = latest + 90 },
})
mock.now = latest + 600
local saved = "I waited by the watchtower."
Check(Memories.SetEncounterNote(me, { ref = "fixture:watchtower", at = latest + 60, mapID = 1412 }, saved),
    "save a memory through the durable note store")
Check(Memories.SetNote(me, childMap, 2000, "I stopped here."), "a saved date can retain a raw child map")
ns.Journey.Touch()
ns.UI.ShowJournal(nil, "journey")
Check(Diary.OpenOutingAt(second), "start reading the middle date")
local page = ns.UI.JourneyPage()

T.Section("Entries browses dates without moving the reading bookmark")
Check(page.dateTab and page.dateTab:IsShown(), "the Date thumb tab is visible from a chapter")
page.dateTab:Click()
local archive = page.archive
Check(archive and archive.left:IsShown() and archive.right:IsShown(), "Entries opens both archive leaves")
Check(page.dateTab:IsShown() and page.dateTab.current, "Date stays visible and selected on the calendar")
do
    local left, right = archive.left.recorded.points[1].args, archive.right.recorded.points[1].args
    Check(left[1] >= 44 and right[1] + archive.right:GetWidth() <= 852, "both archive leaves clear the outer trim")
    Check(left[2] <= -30 and left[2] == right[2] and -right[2] + archive.right:GetHeight() <= 536,
        "the archive follows the header and footer margins")
    local toolsTop = archive.right:GetHeight() - archive.tools:GetHeight() - archive.tools.recorded.points[1].args[2]
    local calendarFoot = 0
    for _, cell in ipairs(archive.grid) do
        if cell:IsShown() then calendarFoot = math.max(calendarFoot, cell:GetHeight() - cell.recorded.points[1].args[2]) end
    end
    Check(archive.grid[36]:IsShown() and calendarFoot + 6 <= toolsTop,
        "a six-week month keeps its last dates clear of Diary tools")
    local monday, tuesday = archive.grid[8], archive.grid[9]
    local x = monday.recorded.points[1].args[1]
    Eq(x + monday:GetWidth(), tuesday.recorded.points[1].args[1],
        "consecutive dates share an edge on the ruled month")
    local gridTop = -archive.monthGrid.recorded.points[1].args[2]
    Check(archive.monthGrid:IsShown() and gridTop + archive.monthGrid:GetHeight() == calendarFoot + 1,
        "the ink rules span the six displayed weeks")
    Check(not archive.grid[1]:IsShown(), "padding before the first day has no date button")
end
local function ReadingDay()
    return page.recap.entries[page.open].day
end
local function SelectCell(day)
    for _, cell in ipairs(archive.grid) do
        if cell:IsShown() and cell.archiveRow and cell.archiveRow.day == ns.DayStart(day) then
            cell:Click()
            return cell
        end
    end
end
Eq(archive.selected.day, ns.DayStart(second), "the archive starts on the open day")
Check(archive.details and #archive.details.chapters == 2, "the left page lists both playable chapters")
Eq(archive.chapterSummary and archive.chapterSummary:GetText(), "2 chapters — Last opened chapter 1",
    "the header shows the selected date's actual chapter bookmark and count")
Check(archive.placeArt:IsShown() and archive.placeArt:GetTexture():find("the-barrens", 1, true),
    "the Barrens has its own illustration")
local nextPassageID = ns.db.meta.nextJourneyID
local latestCell = SelectCell(latest)
Check(latestCell, "the monthly calendar exposes the next recorded date")
Eq(latestCell.place:GetText(), "", "month cells leave place names to the tooltip and facing page")
Check(latestCell.icon:IsShown() and latestCell.icon:GetTexture():find("Stamps\\mulgore.tga", 1, true),
    "the subzone has the stamp for its outdoor zone")
local stamp = latestCell.icon
local stampInset = stamp.recorded.points[1].args[2]
local dateOffset = latestCell.date.recorded.points[1].args[2]
Check(stamp:GetWidth() >= latestCell:GetWidth() * 0.65,
    "the picture spans most of the day cell")
Check(latestCell:GetHeight() - stampInset - stamp:GetHeight() >= -dateOffset + latestCell.date:GetStringHeight(),
    "the picture fits below the date")
Check(latestCell.savedMark:IsShown() and latestCell.todayMark:IsShown(),
    "saved memory, Today and the selected date can be shown at the same time")
Eq(latestCell.tip[2][1], latestPlace, "the tooltip still gives the full place")
Eq(latestCell.tip[3][1], "1 chapter", "the tooltip explains the count")
Eq(ns.db.meta.nextJourneyID, nextPassageID, "previewing the date does not allocate saved passage IDs")
Eq(archive.selected.day, ns.DayStart(latest), "selecting a date updates the left page")
Eq(archive.date:GetText(), "19 November — Today", "the current date ribbon combines the date with Today")
Eq(archive.chapterSummary:GetText(), "1 chapter", "a date with no reading bookmark shows only its chapter count")
Check(archive.placeArt and archive.placeArt:IsShown(), "a supported zone illustrates the date preview")
Check(archive.placeArt:GetWidth() >= archive.left:GetWidth() - 8, "the drawing spans the illustrated header")
Eq(archive.placeArt:GetHeight(), 95, "the header displays the native-width illustration crop")
Check(archive.placeArt:GetTexture():find("mulgore", 1, true), "the subzone uses its parent map's artwork")
Eq(ReadingDay(), ns.DayStart(second), "browsing does not move the reader")
Check(archive.details.chapters[1].title:find(latestPlace, 1, true), "the chapter uses its real location")

T.Section("shared, alternate and saved map IDs resolve to the right illustration")
local mountainCell = SelectCell(blackrock)
Check(mountainCell and archive.placeArt:GetTexture():find("blackrock-mountain.tga", 1, true),
    "the recorded outdoor Blackrock Mountain gets its own drawing on Burning Steppes' map")
Check(mountainCell.icon:GetTexture():find("Stamps\\blackrock-mountain.tga", 1, true),
    "the calendar uses the matching crop of the mountain drawing")
local steppesCell = SelectCell(burning)
Check(steppesCell and archive.placeArt:GetTexture():find("burning-steppes.tga", 1, true),
    "another stop on the same map keeps the Burning Steppes drawing")
local harborCell = SelectCell(harbor)
Check(harborCell and archive.placeArt:GetTexture():find("stormwind-harbor.tga", 1, true),
    "the recorded harbor takes precedence over the Stormwind capital drawing")
Check(harborCell.icon:GetTexture():find("Stamps\\stormwind-harbor.tga", 1, true),
    "a named precinct also replaces the generic capital stamp")
Check(SelectCell(mixedCity) and archive.placeArt:GetTexture():find("stormwind-city.tga", 1, true),
    "a city stop across multiple precincts keeps the capital drawing")
Check(SelectCell(valanaar) and archive.placeArt:GetTexture():find("valanaar.tga", 1, true),
    "the localized-area candidate also works on the alternate Zephras map")
local passCell = SelectCell(alterac)
Check(passCell and archive.placeArt:GetTexture():find("alterac-mountains", 1, true),
    "a mountain pass uses Alterac artwork")
Check(passCell.icon:IsShown() and passCell.icon:GetTexture():find("Stamps\\alterac-mountains.tga", 1, true),
    "the mountain pass uses an outdoor stamp distinct from the Mulgore stamp")
local cityCell = SelectCell(dalaran)
Check(cityCell and archive.placeArt:GetTexture():find("dalaran", 1, true),
    "the Eventide uses outdoor Dalaran artwork on the same game map")
Check(cityCell.icon:GetTexture():find("Stamps\\dalaran.tga", 1, true), "the city uses its own stamp")

local areaInfo = C_Map.GetAreaInfo
C_Map.GetAreaInfo = function(id)
    if id == 254 then return "Mont Rochenoire" end
    if id == 279 then return "Dalaran Crater" end
    if id == 117 then return "Campement de Grom'gol" end
end
Check(ns.Style.ChapterPlaceArtwork(1428, "Mont Rochenoire"):find("blackrock-mountain.tga", 1, true),
    "a saved localized area name resolves without translating the diary text")
Check(ns.Style.ChapterPlaceArtwork(1427, "Blackrock Mountain"):find("searing-gorge.tga", 1, true),
    "a different parent map cannot select the southern entrance from a matching name alone")
Check(ns.Style.ChapterPlaceArtwork(1416, "Dalaran Crater"):find("alterac-mountains.tga", 1, true),
    "an old city-area name cannot relabel the crater")
local gromgol, gromgolStamp = ns.Style.ChapterPlaceArtwork(1434, "Campement de Grom'gol")
Check(gromgol:find("Chapters\\gromgol-base-camp.tga", 1, true), "a localized travel camp has its own illustration")
Check(gromgolStamp:find("Stamps\\gromgol-base-camp.tga", 1, true), "a localized travel camp has its own calendar stamp")
Check(ns.Style.ChapterPlaceArtwork(1444, "Campement de Grom'gol"):find("feralas.tga", 1, true),
    "another map cannot select the camp by name")
local maul, maulName = ns.Style.ChapterStudyArtwork(1444, "The Maul")
Check(maul:find("Chapters\\the-maul.tga", 1, true), "the contextual reader can use the outdoor courtyard drawing")
Eq(maulName, "The Maul", "the contextual reader uses the recorded locality in the caption")
C_Map.GetAreaInfo = areaInfo
T.Section("calendar text covers missing or failed stamps")
local stamps = ns.Style.JOURNAL_ART.calendarStamps
local CityTexture = cityCell.icon.SetTexture
cityCell.icon.SetTexture = function(self, path)
    if path then return false end
    return CityTexture(self, path)
end
SelectCell(dalaran)
Check(not cityCell.icon:IsShown(), "a failed city stamp does not substitute the ordinary book")
Check(cityCell.place:GetText():find("Eventide", 1, true), "an uncovered day shows its place in the cell")
cityCell.icon.SetTexture = CityTexture
SelectCell(dalaran)
Check(cityCell.icon:IsShown() and cityCell.place:GetText() == "", "restoring the stamp clears its fallback text")

local HeaderLoaded = archive.placeArt.IsObjectLoaded
archive.placeArt.IsObjectLoaded = function() return false end
SelectCell(blackrock)
Check(not archive.placeArt:IsShown() and archive.placeArt:GetTexture() == nil,
    "a header that fails to load clears the previous texture")
Check(archive.hero:IsShown() and archive.destination:GetText():find("Blackrock Mountain", 1, true),
    "the dated entry remains readable without the header art")
archive.placeArt.IsObjectLoaded = HeaderLoaded

local SetTexture = latestCell.icon.SetTexture
latestCell.icon.SetTexture = function() return false end
SelectCell(latest)
Check(not latestCell.icon:IsShown() and latestCell.place:GetText():find("Old", 1, true),
    "a texture load failure exposes the place instead")
Check(latestCell.savedMark:IsShown() and latestCell.todayMark:IsShown(), "the fallback retains Saved and Today")
Eq(latestCell.tip[2][1], latestPlace, "the fallback keeps the full name in the tooltip")
latestCell.icon.SetTexture = SetTexture
local IsObjectLoaded = latestCell.icon.IsObjectLoaded
latestCell.icon.IsObjectLoaded = function() return false end
SelectCell(latest)
Check(not latestCell.icon:IsShown() and latestCell.place:GetText():find("Old", 1, true),
    "an accepted but unloaded texture also exposes the place")
latestCell.icon.IsObjectLoaded = IsObjectLoaded
SelectCell(latest)
Check(latestCell.icon:IsShown() and latestCell.place:GetText() == "", "the fallback clears when the sketch loads again")

T.Section("alternate and saved map IDs")
local islandCell = SelectCell(zephras)
Check(islandCell and archive.placeArt:GetTexture():find("zephras-isle", 1, true),
    "Zephras Isle has artwork on its regular map ID")
Check(islandCell.icon:IsShown() and islandCell.icon:GetTexture():find("Stamps\\zephras-isle.tga", 1, true),
    "the island now has the matching calendar stamp")
Eq(islandCell.tip[2][1], "A Wind Terrace", "the calendar still gives the full location in the tooltip")
local islandArt = archive.placeArt:GetTexture()
Check(SelectCell(zephrasFlight), "the alternate island map has an entry")
Eq(archive.placeArt:GetTexture(), islandArt, "both Zephras Isle map IDs share one illustration")
local noteCell = SelectCell(childMap)
Check(noteCell and archive.placeArt:GetTexture():find("mulgore", 1, true),
    "a saved child map inherits its parent zone's illustration")
Check(noteCell.icon:GetTexture():find("calendar-memory.tga", 1, true) and not noteCell.savedMark:IsShown(),
    "a date with only a saved note uses the sealed note sketch")
local memoryStamp = stamps.memory
stamps.memory = nil
SelectCell(childMap)
Check(not noteCell.icon:IsShown() and noteCell.savedMark:IsShown() and noteCell.place:GetText() ~= "",
    "a saved-note day remains recognisable when its icon is missing")
stamps.memory = memoryStamp
Check(SelectCell(latest), "restore the last selected date for the filter tests")

T.Section("Date and location search, saved memories and years use the same archive")
local function Search(text)
    archive.search:SetText(text)
    archive.search:GetScript("OnTextChanged")(archive.search, true)
end
archive.modeButtons.list:Click()
Check(not archive.monthGrid:IsShown(), "the month rules are put away in List")
Search("camp narache")
Check(archive.list:IsShown() and #archive.list.data == 1, "location search narrows the chronological list")
Eq(archive.list.data[1].day, ns.DayStart(first), "place search matches case-insensitively")
Search("2026-11-18")
Eq(archive.list.data[1].day, ns.DayStart(second), "search accepts a full numeric date")
Search("Rosehold")
Eq(#archive.list.data, 0, "an unmatched query has no dates")
Check(not archive.continue:IsShown(), "an unmatched query cannot open a stale chapter")
Check(not archive.placeArt:IsShown() and archive.placeArt:GetTexture() == nil,
    "an empty result clears the previous illustration")
Check(not archive.hero:IsShown(), "an empty result clears the entire previous chapter header")
archive.clear:Click()
Eq(archive.search:GetText(), "", "clear returns to browsing the archive")
Eq(archive.selected.day, ns.DayStart(latest), "clearing a query recovers the last picked date")
archive.saved:Click()
Eq(#archive.list.data, 2, "saved memories filter uses the stored notes")
Eq(archive.list.data[1].day, ns.DayStart(latest), "the filtered result is the noted day")
archive.saved:Click()
archive.modeButtons.year:Click()
Check(not archive.monthGrid:IsShown(), "the month rules are put away in Year")
local yearHasStamp
for _, cell in ipairs(archive.grid) do
    yearHasStamp = yearHasStamp or cell:IsShown() and (cell.icon:IsShown() or cell.savedMark:IsShown())
end
Check(not yearHasStamp, "Year never draws a reused month's stamps")
archive.previous:Click()
Eq(archive.state.year, 2025, "Year view can turn to an earlier recorded year")
for _, cell in ipairs(archive.grid) do
    if cell:IsShown() and cell.archiveMonth == 12 then cell:Click(); break end
end
Eq(archive.state.mode, "month", "choosing a month opens it on this same leaf")
Eq(archive.state.month, 12, "the calendar opened on December")
local starterCell = SelectCell(first)
Check(starterCell, "the historical calendar opens the recorded date")
Check(archive.placeArt:GetTexture():find("Chapters\\camp-narache.tga", 1, true),
    "an archived stop at Camp Narache has the starting area's own header")
Check(starterCell.icon:GetTexture():find("Stamps\\camp-narache.tga", 1, true),
    "the archived stop uses the matching starting-area stamp")

T.Section("ribbon navigation and a continued chapter preserve the archive")
archive.modeButtons.list:Click()
Search("snowy camp")
ns.UI.SetJournalView("settings")
ns.UI.SetJournalView("journey")
Check(archive.right:IsShown(), "turning away and back resumes the archive")
Eq(archive.state.mode, "list", "the list remains the chosen view")
Eq(archive.search:GetText(), "snowy camp", "the query survives the ribbon turn")
Eq(archive.selected.day, ns.DayStart(winter), "the same matching date remains selected")
Check(archive.placeArt:IsShown() and archive.placeArt:GetTexture():find("the-barrens", 1, true),
    "the archive restores its illustration with the selected date")
Eq(#archive.details.chapters, 2, "the date indexes both the continued and the new chapter")
archive.continue:Click()
Eq(ReadingDay(), ns.DayStart(winter), "Continue uses the day's own preferred chapter")
Check(Diary.ReturnToOuting(), "return to the filtered archive")
local chapters = archive.chapters
chapters:Reveal(1)
chapters:RowOf(1):Click()
Eq(ReadingDay(), ns.DayStart(first), "the continued chapter opens its original date")
Eq(page.recap.entries[page.open].outings[page.piece].from, overnight, "the original chapter is opened")
Check(Diary.ReturnToOuting(), "return from the continued chapter")
archive.clear:Click()
archive.modeButtons.month:Click()
Check(SelectCell(first), "the calendar resumes the historical month")
Eq(archive.chapterSummary:GetText(), "2 chapters — Last opened chapter 2",
    "opening a continuation records the chapter at its original date")

T.Section("Continue reading restores the existing story and geographical page")
archive.continue:Click()
Check(not page.readHistory and not archive.right:IsShown(), "opening a chapter puts the archive away")
Eq(ReadingDay(), ns.DayStart(first), "the existing reader opens the chosen date")
Check(page.daily and page.right:IsShown(), "the geographical page is shown alongside the narrative")
Check(Diary.ReturnToOuting(), "Back to entries returns to the archive")
Check(archive.left:IsShown() and archive.selected.day == ns.DayStart(first), "the return restores the browsed date")
Eq(archive.state.month, 12, "the return restores the same month")

T.Section("a controller can search, select a date and return to the reader")
local Pad = ns.UI.Pad
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
Pad.Opened(ns.UI.JournalFrame())
local focus = Pad.Scope("yourdiary").focus
local catcher = Pad.Catcher(ns.UI.JournalFrame())
local function Press(key)
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end
Check(focus:Focus("archive-search", "archiveControls"), "the controller can reach the search")
Press("PAD1")
Check(archive.search:HasFocus(), "the search is writable")
Press("PAD2")
Check(not archive.search:HasFocus() and archive.right:IsShown(), "Back ends typing before closing the archive")
Check(focus:Focus("day:" .. ns.DayStart(first), "archiveDates"), "the controller can reach the recorded calendar day")
Press("PAD1")
Check(focus:Focus("archive-continue", "archiveLeft"), "the controller can reach Continue reading")
Press("PAD1")
Check(not archive.right:IsShown() and ReadingDay() == ns.DayStart(first), "the controller opens the selected story")
Press("PAD2")
Check(archive.right:IsShown() and archive.selected.day == ns.DayStart(first), "Back restores the browsed calendar")
Eq(focus:Current() and focus:Current().key, "archive-continue", "Back returns focus to the control that opened the reader")
Press("PAD2")
Check(not archive.right:IsShown() and ReadingDay() == ns.DayStart(second), "Back to the diary restores the original story")

T.Section("Back to entries keeps the date and chapter that opened an overnight outing")
page.dayHistory:Click()
archive.modeButtons.list:Click()
Search("snowy camp")
local linkRow = archive.chapters.data[1]
Check(focus:Focus(linkRow.archiveKey, "archiveLeft"), "focus the continuation on the selected date")
Press("PAD1")
Eq(ReadingDay(), ns.DayStart(first), "the controller opens the original date of the continuation")
Press("PAD2")
Eq(archive.state.mode, "list", "Back restores List")
Eq(archive.search:GetText(), "snowy camp", "Back restores the search")
Eq(archive.selected.day, ns.DayStart(winter), "Back restores the date the continuation was browsed from")
Eq(focus:Current() and focus:Current().key, linkRow.archiveKey, "Back restores the exact continuation row")

T.Section("Month preview stays within the calendar and Today works with an empty date")
Search("")
archive.modeButtons.month:Click()
SelectCell(latest)
local sixWeeks = archive.monthGrid:GetHeight()
archive.previous:Click()
Eq(archive.state.month, 10, "the previous month is October")
Check(archive.monthGrid:GetHeight() < sixWeeks, "a shorter month stops the rules at its own last week")
Check(not archive.hero:IsShown() and not archive.continue:IsShown(), "an empty month clears the previous month's preview and action")
archive.next:Click()
Eq(archive.selected and archive.selected.day, ns.DayStart(latest), "returning to November restores its selected date")

Check(archive.todayButton and archive.todayButton:IsShown(), "Entries offers a Today button")
if not archive.todayButton then return end
Search("camp narache")
archive.todayButton:Click()
Eq(archive.state.month, 11, "Today jumps to the current month from a historical search match")
Eq(archive.search:GetText(), "camp narache", "Today preserves the search")
Check(not archive.continue:IsShown() and archive.empty:GetText() == "No entries match.",
    "Today honours a search that hides today's entry")
archive.clear:Click()
Eq(archive.selected and archive.selected.day, ns.DayStart(latest), "clearing the search shows today's entry again")
Check(archive.excerpt:IsShown() and archive.chapters:IsShown(), "a recorded date shows its excerpt and chapters on the facing page")

local earlyMorning = Date(2026, 12, 1) + 13 * 3600
mock.now = earlyMorning
archive.modeButtons.list:Click()
archive.saved:Click()
Check(focus:Focus("archive-today", "archiveControls"), "the controller can reach Today")
Press("PAD1")
Eq(archive.state.mode, "month", "Today switches from List to Month")
Eq(archive.state.month, 12, "Today reaches the current month beyond the last dated entry")
Eq(archive.state.day, ns.DayStart(earlyMorning), "Today uses the civil date even before the diary day turns")
Check(archive.state.saved and not archive.continue:IsShown(), "Today keeps Saved enabled and cannot open a different date")
Eq(archive.empty:GetText(), "No entry today.", "the facing page explains that the date has no entry")
Eq(focus:Current() and focus:Current().key, "day:" .. ns.DayStart(earlyMorning), "Today focuses the civil date on the grid")
archive.saved:Click()
Eq(archive.state.month, 12, "turning off Saved keeps the selected civil date in view")
Eq(archive.empty:GetText(), "No entry today.", "changing filters keeps the empty date selected")
archive.modeButtons.list:Click()
Search("today")
Eq(#archive.list.data, 0, "search does not call an earlier date Today after the clock changes")
archive.clear:Click()
archive.todayButton:Click()
ns.UI.RefreshJourneyPage(false)
Eq(archive.state.month, 12, "a refresh keeps the empty current month visible")
archive.modeButtons.year:Click()
local december
for _, cell in ipairs(archive.grid) do
    if cell:IsShown() and cell.archiveMonth == 12 then december = cell; break end
end
Check(december and december.archiveKey, "Year can open the current month without entries")
if december and december.archiveKey then december:Click() end
Eq(archive.state.mode, "month", "Year returns to the current month")
Eq(ReadingDay(), ns.DayStart(second), "browsing Today does not move the underlying reader")

T.Section("Back to entries keeps its context when the earlier reader position expires")
archive.modeButtons.list:Click()
Search("snowy camp")
local continuation = archive.chapters.data[1]
Check(focus:Focus(continuation.archiveKey, "archiveLeft"), "focus a continuation before the archive changes")
Press("PAD1")
Eq(ReadingDay(), ns.DayStart(first), "open the continuation while the reader's earlier date is still retained")
local function ForgetSecondDay(rows)
    for i = #rows, 1, -1 do
        if ns.DayStart(RecordStart(rows[i])) == ns.DayStart(second) then table.remove(rows, i) end
    end
end
ForgetSecondDay(route.segments)
local sittings = ns.Sittings.List(route)
ForgetSecondDay(sittings)
route.sittings = ns.Sittings.Lines(sittings)
ns.Journey.Touch()
ns.UI.RefreshJourneyPage(false)
Check(not page.days.dates[ns.DayStart(second)], "the prior reading date is gone from the rebuilt index")
Press("PAD2")
Check(archive.right:IsShown(), "Back still returns to Entries")
Eq(archive.state.mode, "list", "Back keeps List when the prior reading date is unavailable")
Eq(archive.search:GetText(), "snowy camp", "Back keeps the archive search")
Eq(archive.selected.day, ns.DayStart(winter), "Back keeps the continuation's selected date")
Eq(focus:Current() and focus:Current().key, continuation.archiveKey, "Back keeps the continuation's focused row")

T.Section("Back to entries also survives an expired level-ordered origin")
Press("PAD2")
ns.Journey.Level(route, 13, latest + 3600, { mapID = 1412 })
ns.UI.RefreshJourneyPage(false)
Diary.ToggleOrder()
local origin
for i, entry in ipairs(page.recap.entries) do
    if entry.kind == "level" and entry.level == 13 then origin = i; break end
end
Check(origin, "the reader can start on the level milestone")
Diary.OpenPiece(origin)
page.dayHistory:Click()
archive.modeButtons.list:Click()
Search("snowy camp")
continuation = archive.chapters.data[1]
Check(focus:Focus(continuation.archiveKey, "archiveLeft"), "focus a continuation from level-ordered reading")
Press("PAD1")
route.levels[13] = nil
ns.Journey.Touch()
ns.UI.RefreshJourneyPage(false)
Press("PAD2")
Check(archive.right:IsShown(), "Back still returns to Entries from the level-ordered origin")
Eq(archive.search:GetText(), "snowy camp", "Back preserves the search after losing the level milestone")
Eq(archive.selected.day, ns.DayStart(winter), "Back preserves the continuation's archive date")
Eq(focus:Current() and focus:Current().key, continuation.archiveKey, "Back restores the chapter focus")

T.Section("Date is the calendar tab alongside Chapter, Level and Map")
Check(page.daily and page.dateTab.current, "the calendar remains selected after returning from a chapter")
Check(focus:Focus("archive-back", "archiveLeft"), "focus a control on the facing page")
Press("PADDLEFT")
Eq(focus:Current().key, "reading-current", "the controller can reach Chapter from the facing page")
Press("PAD1")
Check(page.daily and page.orderCurrent.current and not Diary.ArchiveOpen(page),
    "Chapter resumes the reader and takes its selected tab")
Check(focus:Focus("route-map", "left"), "Map is reachable from Chapter")
Press("PAD1")
Check(page.routeMap, "Map opens from the chapter reader")
Check(focus:Focus("reading-date", "left"), "Date is reachable from Map")
mock.clockStep = 5
Press("PAD1")
Check(page.routeMap and not Diary.ArchiveOpen(page), "Date keeps the current map visible while preparing")
for i = 1, 150 do
    mock.RunTimers()
    if Diary.ArchiveOpen(page) then break end
end
mock.clockStep = 0
Check(not page.routeMap and Diary.ArchiveOpen(page) and page.dateTab.current,
    "Date opens the calendar directly from Map")
Eq(focus:Current().group, "archiveDates", "the delayed calendar focuses its selected date")
Press("PAD2")
Eq(focus:Current().key, "reading-date", "the controller returns to the Date tab")
page.order:Click()
Check(not page.daily and page.orderCurrent.current, "Level switches to level reading")
page.dateTab:Click()
Check(Diary.ArchiveOpen(page) and page.dateTab.current, "Date opens the same calendar from Level")
page.order:Click()
Check(page.daily and page.orderCurrent.current and not Diary.ArchiveOpen(page),
    "Chapter is selectable from the calendar even when it opened from Level")
page.dateTab:Click()
SelectCell(first)
archive.continue:Click()
Check(page.orderCurrent.current and not page.dateTab.current, "opening a calendar chapter selects Chapter")
Check(Diary.ReturnToOuting(), "the chapter offers Back to entries")
Check(page.dateTab.current and archive.selected.day == ns.DayStart(first),
    "Back to entries reselects Date and restores its calendar selection")

T.Section("a recorded dungeon draws its own sketch")
local dungeonDay = Date(2026, 11, 17)
ns.Instances.New({ instanceID = 43, instanceType = "party", name = "Wailing Caverns",
    startedAt = dungeonDay, endedAt = dungeonDay + 600, bossesKilled = { "Lady Anacondra" },
    members = { { guid = me, joined = dungeonDay } } })
ns.Journey.Touch()
ns.UI.RefreshJourneyPage(false)
Search("Wailing Caverns")
local dungeonCell = SelectCell(dungeonDay)
Check(dungeonCell and dungeonCell.icon:GetTexture():find("calendar-dungeon.tga", 1, true),
    "a recorded dungeon day uses the gate sketch")
Eq(dungeonCell.tip[2][1], "Wailing Caverns", "the dungeon's name remains available")
T.Section("Archive search finds a private note in its own chapter")
local matchingAt = second + 1230
local matchingText = "Check the brass compass. | Exactly as written."
local receipt = { ref = "fixture:compass", at = matchingAt, mapID = 1412 }
Check(Memories.SetEncounterNote(me, receipt, matchingText), "record the note in the second chapter")
ns.UI.RefreshJourneyPage(false)
archive.modeButtons.list:Click()
Search("BRASS  compass")
Eq(#archive.list.data, 1, "search matches authored words without case or spacing differences")
if archive.selected then
    Eq(archive.selected.day, ns.DayStart(second), "the match belongs to the note's diary date")
    local matchingRow = archive.chapters.data[1]
    Check(matchingRow.title:find("Check the brass compass.", 1, true) and matchingRow.subtitle == "Note",
        "the match shows the authored words that were found")
    Check(focus:Focus(matchingRow.archiveKey, "archiveLeft"), "the controller can reach the matching note")
    Press("PAD1")
    Eq(ReadingDay(), ns.DayStart(second), "the matching note opens its date")
    local entry, k = Diary.OutingAt(matchingAt)
    Eq(page.recap.entries[page.open].outings[page.piece].from, entry.outings[k].from,
        "the reader opens the chapter that owns the matching note")
    Press("PAD2")
    Check(archive.right:IsShown(), "the note link returns to the Archive")
    Eq(archive.search:GetText(), "BRASS  compass", "Back preserves the query")
    Eq(focus:Current().key, matchingRow.archiveKey, "Back restores the note result's controller focus")
end
Check(Memories.SetEncounterNote(me, receipt, "Check the silver lantern."), "correct the authored note")
ns.UI.RefreshJourneyPage(false)
Eq(#archive.list.data, 0, "corrected words disappear from the active results")
Check(not archive.chapters:IsShown(), "a stale preview cannot disclose the original note")
Search("silver lantern")
Eq(#archive.list.data, 1, "the new text is findable")
Check(Memories.SetEncounterNote(me, receipt, ""), "clear the authored note")
ns.UI.RefreshJourneyPage(false)
Eq(#archive.list.data, 0, "cleared words disappear from the active results")

T.Section("Archive search follows an admitted person and separate item copies")
local companion = T.F.FRIEND.guid
ns.Characters.Observe(companion, { first = "Amel", surname = "Cinderwick" })
ns.Diary.Add(companion, { source = "test" })
ns.Interactions.Add(companion, "trade", { time = first + 30, session = false })
ns.Interactions.Add(companion, "whisper_in", { time = latest + 15, session = false, excerpt = "cedar sextant" })
local itemName = "Windward Satchel"
local function Satchel(at, mapID, copy)
    return ns.Workmanship.Add(route, { kind = "craft", t = at, quantity = 1, itemID = 4496, itemGUID = copy,
        name = itemName, profession = "Tailoring" }, { mapID = mapID })
end
Check(Satchel(second + 30, 1413, "Item-1-0-451"), "craft a first copy on one date")
Check(Satchel(latest + 30, 1412, "Item-1-0-452"), "craft a different copy on the next date")
ns.UI.RefreshJourneyPage(false)
Search("cedar sextant")
Eq(#archive.list.data, 0, "private whisper excerpts are outside Archive search")
Search("Cinderwick")
Eq(#archive.list.data, 1, "an identified archived encounter matches the kept person's name")
Eq(archive.selected.day, ns.DayStart(first), "the person's result belongs to the confirmed encounter")
archive.continue:Click()
Eq(ReadingDay(), ns.DayStart(first), "open the person's dated occurrence")
Check(Diary.ReturnToOuting(), "return to the Archive from the person")
Check(ns.Diary.Remove(companion, "purge"), "forget the person while the Archive is open")
ns.UI.RefreshJourneyPage(false)
Eq(#archive.list.data, 0, "forgetting drops the cached subject result")
Check(not archive.chapters:IsShown(), "forgetting also removes the rendered match")
Search("Windward Satchel")
Eq(#archive.list.data, 2, "same-name copies on two dates retain two dated results")
Eq(archive.list.data[1].day, ns.DayStart(latest), "the later copy keeps its date")
Eq(archive.list.data[2].day, ns.DayStart(second), "the earlier copy keeps its own date")
archive.list:RowOf(2):Click()
archive.continue:Click()
Eq(ReadingDay(), ns.DayStart(second), "selecting the earlier item occurrence opens that date")
Check(Diary.ReturnToOuting(), "return to the Archive from the item")

T.Section("Archive search counts indistinguishable item receipts in the same passage")
local sharedAt = latest + 90
local firstCopy = Satchel(sharedAt, 1412, "Item-1-0-453")
local secondCopy = Satchel(sharedAt, 1412, "Item-1-0-454")
Check(firstCopy and secondCopy and firstCopy ~= secondCopy, "retain two differently identified copies at one timestamp")
ns.UI.RefreshJourneyPage(false)
archive.list:RowOf(1):Click()
local day = ns.DayStart(latest)
Eq(#archive.results.matches[day], 3, "the current date retains all three matching receipts")
local backing = {}
for _, match in ipairs(archive.results.matches[day]) do backing[match.target.source] = match.target.destination end
local firstRef, secondRef = ns.History.Ref(firstCopy, "workmanship"), ns.History.Ref(secondCopy, "workmanship")
Check(backing[firstRef] and backing[secondRef] and backing[firstRef].at == sharedAt and backing[secondRef].at == sharedAt,
    "both exact receipts resolve to the shared passage")
Eq(#archive.chapters.data, 2, "same-name receipts in one passage share a result row")
local pair = archive.chapters.data[1]
Eq(pair.subtitle, ns.UI.Format.Clock(sharedAt) .. ", twice", "the shared result shows its occurrence count")
Eq(archive.chapters.data[2].subtitle, ns.UI.Format.Clock(latest + 30), "a single receipt keeps its simple time label")
Check(focus:Focus(pair.archiveKey, "archiveLeft"), "focus the grouped occurrence")
Press("PAD1")
Eq(ReadingDay(), day, "the grouped occurrence opens its dated passage")
Press("PAD2")
Check(archive.right:IsShown(), "Back restores the grouped search")
Eq(focus:Current().key, pair.archiveKey, "Back restores the grouped occurrence's focus")
Check(ns.History.EraseRevision(me, firstRef), "erase one exact copy's historical receipt")
ns.UI.RefreshJourneyPage(false)
Eq(#archive.results.matches[day], 2, "an erased live receipt is excluded from a rebuilt result")
Eq(archive.chapters.data[1].subtitle, ns.UI.Format.Clock(sharedAt), "the other copy remains as a single match")

T.Section("Archive search finds a standalone day note from Level")
Check(Memories.SetNote(T.F.STRANGER.guid, childMap, nil, "A foreign lighthouse."), "another book owner has words on the same date")
Search("foreign lighthouse")
Eq(#archive.list.data, 0, "another owner's note is outside the search")
Check(Memories.SetNote(me, childMap, nil, "Follow the owl sign."), "add a day note on a date with no recorded route")
archive.back:Click()
if page.daily then Diary.ToggleOrder() end
page.dateTab:Click()
archive.modeButtons.list:Click()
Search("owl sign")
Eq(#archive.list.data, 1, "the route-free note remains searchable")
archive.continue:Click()
Eq(ReadingDay(), ns.DayStart(childMap), "the note link opens the original date even from Level")
local foundNote
for _, item in ipairs(page.items) do
    if item.memoryKey == "day:note" and item.text:find("Follow the owl sign.", 1, true) then foundNote = true; break end
end
Check(foundNote, "the dated reader displays the authored note")
Check(Diary.ReturnToOuting(), "the note can return to the same search")

T.Section("Date from the Level map follows the selected encounter")
archive.back:Click()
Check(not page.daily, "the archive returns to the Level reader")
page.entries:SetOffset(1)
Diary.RememberReadingEncounter({ ref = "fixture:watchtower", at = latest + 60, mapID = 1412 })
Check(Diary.ToggleRouteMap(), "Map opens from Level with an encounter selected")
page.dateTab:Click()
Check(Diary.ArchiveOpen(page), "Date opens the calendar from the Level map")
Eq(archive.selected.day, ns.DayStart(latest), "the calendar opens on the selected encounter's date")
