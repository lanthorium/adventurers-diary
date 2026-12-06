local T = ...
local ns = T.Boot()
local Check, Eq, mock = T.Check, T.Eq, T.mock
local Diary, Journey = ns.UI.YourDiary, ns.Journey
local day = ns.DayStart(mock.now) - 4 * T.DAY
local first = day + 11 * 3600
local second = first + T.DAY
local home = 1436
local place = "Westfall Lighthouse"
local me = ns.ownGUID
mock.mapNames[home] = "Westfall"

local j = Journey.Begin(me, first, 20, home)
local function Stop(at, name)
    return { kind = "stop", mapID = home, subZone = name, from = at, to = at + 240,
        x = 0.3, y = 0.85, seconds = 240, levelFrom = 20, levelTo = 20, diaryRecordID = Journey.NewID(j) }
end
local arrival, away, back = Stop(first, place), Stop(second, "Moonbrook"), Stop(second + 300, place)
away.x, away.y = 0.46, 0.68
j.segments = { back, arrival, away }
local function Sitting(from, to)
    return { from = from, to = to, id = Journey.NewID(j), entryID = Journey.NewID(j) }
end
j.sittings = ns.Sittings.Lines({ Sitting(first, first + 240), Sitting(second, second + 540) })
mock.now = first + 15
local observation = Journey.Append(j, "memorablePlaceVisits", { t = first + 10, observedSince = first,
    placeID = "loc.40.westfall-lighthouse", subZone = place }, { mapID = home, x = 0.3, y = 0.85, zone = "Westfall" })
mock.now = second + 700
Journey.Touch()
ns.UI.ShowJournal(nil, "journey")
ns.UI.RefreshJourneyPage(false)

local function Studies(at)
    Check(Diary.OpenOutingAt(at), "open the recorded outing")
    local items = ns.UI.JourneyPage().items
    local studies = {}
    for _, item in ipairs(items) do
        if item.study then studies[#studies + 1] = item.study end
    end
    return studies
end

T.Section("a normal outing displays its place study")
local initial = Studies(first + 20)
Eq(#initial, 1, "the route stop and the atlas observation supply one study")
Check(initial[1].texture, "Westfall Lighthouse has a packaged place study")
Eq(initial[1].kind, "place", "the earlier outing is a first study")
Check(initial[1].record == arrival or initial[1].record == observation, "the study links to original evidence")

T.Section("later returns and reopenings")
local Copy = dofile("tests/fixtures/WetlandsCopy.lua").Copy
local study = initial[1]
local encounter = { ref = ns.History.RefFor(me, study.record), at = study.at, mapID = home }
local note = "I sketched the lantern."
Check(ns.JournalMemories.SetEncounterNote(me, encounter, note), "annotate the study")
local reading, _, box = Copy(ns, first, false)
Check(reading:find("I stopped at Westfall Lighthouse.\n\nYour note\n" .. note, 1, true),
    "the existing account anchors the note without a redundant caption: " .. reading)
ns.Fire("SD_DIARY_FACTS_CHANGED", me, { [encounter.ref] = true })
Eq(box.text, "", "changing the study source clears its open Copy")
ns.Campfire.Add(j, first + 80, { mapID = home, subZone = "Moonbrook" })
Journey.Touch()
for _, letter in ipairs({ false, true }) do
    reading = Copy(ns, first, false, letter)
    Check(reading:find(place .. "\n\nYour note\n" .. note, 1, true) and not reading:find("Place study", 1, true),
        "the study identifies the note when the day's story follows a different stop: " .. reading)
end
local later = Studies(second + 350)
Eq(#later, 1, "the return belongs to the later outing")
Eq(later[1].kind, "return", "a named departure and a new stop support a return")
Eq(later[1].earlierAt, initial[1].at, "the return points to the earlier study")
Eq(Studies(first + 20)[1].key, initial[1].key, "later observations preserve the original study")

T.Section("reopening and missing art preserve the study and its date")
ns.UI.CloseJournal()
ns.SetSetting("memorableMotion", false)
ns.UI.ShowJournal(nil, "journey")
Eq(Studies(first + 20)[1].key, initial[1].key, "the settled study is readable immediately after reopening")
local page = ns.UI.JourneyPage()
page.studyArtAvailable = {}
local isLoaded = page.studyProbe.IsObjectLoaded
page.studyProbe.IsObjectLoaded = function() return false end
Studies(first + 20)
for _, item in ipairs(page.items) do
    Check(not item.studyTexture, "unloaded art leaves the ordinary place reading with no empty image")
end
page.studyProbe.IsObjectLoaded = isLoaded

T.Section("older labels and later samples cannot create a return without a departure")
local locale, areaName = GetLocale, C_Map.GetAreaInfo
GetLocale = function() return "deDE" end
C_Map.GetAreaInfo = function(id) if id == 115 then return "Leuchtturm von Westfall" end end
local localName = C_Map.GetAreaInfo(115)
local oldLabel = Stop(second + 50, place)
oldLabel.x, oldLabel.y = 0.3, 0.85
j.segments = { oldLabel, arrival }
Journey.Touch()
local localSample = { t = second + 400, mapID = home, subZone = localName, zone = "Westfall", x = 0.3, y = 0.85 }
Check(not ns.MemorablePlaces.Record(j, localSample, observation.placeID, second + 390),
    "a stored stop under the earlier locale is still the same place")
local window = { me = me, from = second, to = second + 550 }
Eq(#ns.Illustrations.Outdoor(j, window), 0, "the same-place stop cannot add a dated return")
GetLocale, C_Map.GetAreaInfo = locale, areaName

T.Section("a confirmed new presentation is scoped to its owner and time")
j.segments = { away, arrival }
Journey.Touch()
localSample.subZone = place
local captured = ns.MemorablePlaces.Record(j, localSample, observation.placeID, second + 390)
Check(captured, "a distinct recorded stop supports a short return observation")
Check(not ns.MemorablePlaces.Record(j, localSample, observation.placeID, second + 390),
    "the same departure cannot be used to record the visit twice")
local recorded = ns.Illustrations.Outdoor(j, window)
Eq(#recorded, 1, "the short return can be read without a full stop")
Eq(recorded[1].record, captured, "the return retains the captured source")
local other = { me = T.F.FRIEND.guid, from = window.from, to = window.to }
Eq(#ns.Illustrations.Outdoor(j, other), 0, "another character cannot borrow this route")
local visits = Diary.RouteMap.Build(j, window)
local pin
for _, visit in ipairs(visits) do
    for _, moment in ipairs(visit.moments) do
        if moment.kind == "landmark-study" then pin = moment end
    end
end
Check(pin and pin.seg == captured, "the route map marks the same scoped source as the short return")
Eq(pin.t, captured.t, "the mark stays at the recorded date and time")

T.Section("the normal reading can use a contextual study from the Date artwork")
local third = second + T.DAY
local barrens = 1413
mock.mapNames[barrens] = "The Barrens"
local coast = Stop(third, "Ratchet")
coast.mapID = barrens
local inland = Stop(third + 280, "The Crossroads")
inland.mapID = barrens
j.segments = { arrival, coast, inland }
j.sittings = ns.Sittings.Lines({ Sitting(first, first + 240), Sitting(third, third + 520) })
mock.now = third + 700
Journey.Touch()
ns.UI.RefreshJourneyPage(false)
local regional = Studies(third + 25)
Eq(#regional, 1, "an outing without a landmark drawing gets one contextual study")
Eq(regional[1].kind, "context", "the archive illustration is geographic context")
Eq(regional[1].record, coast, "Ratchet is grounded in the saved stop")
Eq(regional[1].name, "Ratchet", "the exact shared-map destination supplies the title")
local studyRow
for index, item in ipairs(page.items) do
    if item.study == regional[1] then
        page.entries:Reveal(index)
        studyRow = page.entries:RowOf(index)
        break
    end
end
Check(studyRow, "the contextual study is visible in the reading list")
local art, caption = studyRow.studyArt.recorded, studyRow.text.recorded
local artPoint, captionPoint = art.points[1].args, caption.points[1].args
local format = ns.UI.Format
Eq(studyRow.text:GetText(), ns.Fmt(ns.L["%1$s, %2$s"], "Ratchet", format.DayMonth(coast.from, mock.now)),
    "the caption identifies the recorded place and date")
Check(studyRow.studyArt:IsShown() and artPoint[4] - art.height > captionPoint[2],
    "the location caption has clear paper beneath the illustration")
Check(math.abs(art.height - art.width * 170 / 512) < 1,
    "the illustration keeps its panorama proportions")
Check(-captionPoint[2] + studyRow.text:GetStringHeight() <= studyRow.item.height,
    "the caption fits in the scrollable row")
Check(regional[1].texture:find("Chapters\\ratchet.tga", 1, true), "the reader uses the archive's panoramic Ratchet illustration")

page.studyArtAvailable[regional[1].texture] = false
local fallback = Studies(third + 25)
Eq(#fallback, 1, "an unloaded destination illustration can fall back to another recorded study")
Eq(fallback[1].record, inland, "the fallback uses the actual later stop")
Eq(fallback[1].name, "The Barrens", "the regional stamp does not claim another landmark")
page.studyArtAvailable[fallback[1].texture] = false
Eq(#Studies(third + 25), 0, "missing illustrations leave the normal reading without reserved art")

T.Section("only recorded outdoor evidence within scope supplies a context sketch")
local endAt = third + 1020
local road = { kind = "road", mapID = barrens, from = third + 800, to = endAt,
    pts = Journey.PackPoints({ 0.4, 0.6, 0.5, 0.6 }), diaryRecordID = Journey.NewID(j) }
j.segments = { coast, road }
Journey.Touch()
local resolve = ns.Style.ChapterStudyArtwork
local partial = { me = me, from = third + 900, to = third + 1000 }
Eq(ns.Illustrations.Context(j, partial, resolve), nil, "a slice without a timestamped endpoint does not claim presence")
partial.to = endAt + 1
local context = assert(ns.Illustrations.Context(j, partial, resolve))
Eq(context.record, road, "the route ending is the source")
Eq(context.at, endAt, "the place study anchors to the observed endpoint")
Eq(context.name, "The Barrens", "a road uses the regional title")
Check(context.texture:find("Chapters\\the-barrens.tga", 1, true), "the zone drawing stays a regional reference")
partial.chapterRanges = { { from = third + 900, to = third + 950 } }
Eq(ns.Illustrations.Context(j, partial, resolve), nil, "a road outside the visible date ranges stays out of the reading")
partial.chapterRanges = nil
partial.me = T.F.FRIEND.guid
Eq(ns.Illustrations.Context(j, partial, resolve), nil, "a stranger cannot supply the source journey")
