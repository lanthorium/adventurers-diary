local T = ...
local mock, Eq, Check = T.mock, T.Eq, T.Check
local ns = T.Boot()
local Diary, Journey = ns.UI.YourDiary, ns.Journey

mock.mapID, mock.zone, mock.subZone = 1412, "Mulgore", "Reedwater Pool"
mock.position, mock.world = { x = .6, y = .7 }, { x = 3000, y = 2333 }
mock.now = ns.DayStart(mock.now) + 36000
local indoors, weather = false, nil
_G.IsIndoors = function() return indoors end
_G.IsSubmerged = function() return false end
Enum.WeatherType = { Clear = 0, Rain = 1, Snow = 2, Sandstorm = 3, Miscellaneous = 4 }
C_Weather = { GetCurrentWeather = function() return weather end }
mock.fire("PLAYER_ENTERING_WORLD")

local function Tick(count, seconds)
    for _ = 1, count do
        mock.now = mock.now + (seconds or 5)
        ns._test.JourneyTick()
    end
end

local function Observations() return Journey.List(Journey.Mine(), "outingWeather") end

T.Section("fresh outdoor weather becomes a dated observation while it is still happening")
weather = { type = Enum.WeatherType.Snow, intensity = .45 }
local snowAt = mock.now + 5
Tick(3)
Eq(#Observations(), 0, "brief sightings do not start a diary observation")
Tick(1)
Eq(#Observations(), 1, "sustained snow is captured before it stops")
local snow = Observations()[1]
Eq(snow.t, snowAt, "the observation is anchored at the first qualifying place and time")
Eq(snow.subZone, "Reedwater Pool", "the observation keeps its actual place")
local ref = assert(ns.History.RefFor(ns.ownGUID, snow))
weather.intensity = .7
Tick(7)
Eq(#Observations(), 1, "continuous snow and changing intensity do not create more observations")

T.Section("unreadable weather, dry spells and shelter cannot fill in observations")
weather = { type = Enum.WeatherType.Clear, intensity = 0 }
Tick(4)
weather = { type = mock.secret(Enum.WeatherType.Rain), intensity = .5 }
Tick(4)
weather = { type = Enum.WeatherType.Rain, intensity = mock.secret(.5) }
Tick(4)
weather = { type = Enum.WeatherType.Rain, intensity = .3 }
indoors = true
Tick(4)
indoors = false
Tick(2)
Tick(1, Journey.T.roadSampleGap + 1)
Tick(2)
Eq(#Observations(), 1, "none of those samples creates a weather entry")
Tick(1)
Eq(#Observations(), 2, "light rain can be recorded after readable outdoor samples resume")
mock.subZone = "Farbank"
weather = { type = Enum.WeatherType.Sandstorm, intensity = .8 }
Tick(4)
Eq(#Observations(), 3, "a different condition at a new place has its own observation")
Eq(Observations()[3].subZone, "Farbank", "the new weather stays with the new place")
mock.subZone = ""
weather = { type = Enum.WeatherType.Miscellaneous, intensity = .4 }
Tick(4)
Eq(#Observations(), 4, "weather is retained when only its zone is known")
local otherRef = assert(ns.History.RefFor(ns.ownGUID, Observations()[4]))

T.Section("Details lets the player write and revisit a note on a weather observation")
ns.UI.ShowJournal(nil, "journey")
Check(Diary.OpenOutingAt(snowAt), "open the weather outing by its date")
local page = ns.UI.JourneyPage()
local function Find(field, value)
    for _, item in ipairs(page.items) do
        if item[field] == value then return item end
    end
end
local detailKey = "encounter-detail:" .. ref
local actionKey = "encounter-note-action:" .. ref
local noteKey = "encounter-note:" .. ref
Check(not Find("readKey", detailKey), "unannotated weather belongs to Details")
local details = Find("text", ns.L["Show details"])
Check(details and details.action, "weather enables the Details action on the outing")
details.action()
local row = Find("readKey", detailKey)
Check(row and row.text:find("Snow", 1, true) and row.text:find("Reedwater Pool", 1, true),
    "the note anchor identifies the saved condition and place")
local other = Find("readKey", "encounter-detail:" .. otherRef)
Check(other and other.text:find("Other weather in Mulgore", 1, true), "uncategorised weather keeps its known zone")
local add = Find("chapterKey", actionKey)
Check(add and add.action, "the observation offers the ordinary note editor")

local showPopup = StaticPopup_Show
StaticPopup_Show = function(...)
    local dialog = showPopup(...)
    dialog.EditBox = { SetFocus = function() end, SetText = function(box, value) box.text = value end,
        GetText = function(box) return box.text end, SetMultiLine = function() end, HighlightText = function() end }
    return dialog
end
local words = "The snow covered my tracks.\nI could still see the lake."
add.action()
mock.popups[#mock.popups].EditBox:SetText(words)
Check(mock.AnswerPopup("accept"), "save a note through the weather row")
Eq(ns.JournalMemories.GetEncounterNote(ns.ownGUID, ref).note, words, "the note preserves the player's wording")
Check(Find("readKey", noteKey), "the saved note is visible in the reading")

ns.SaveDB()
ns.InitDB()
ns.UI.RefreshJourneyPage(false)
Eq(ns.History.RefFor(ns.ownGUID, Observations()[1]), ref, "the observation keeps its identity after saving")
Check(Find("readKey", noteKey) and Find("chapterKey", actionKey), "the note and its edit action survive a reload")
Diary.OutingCopyItem(page, page.recap.entries[page.open]).action()
local copied = mock.popups[#mock.popups].EditBox:GetText()
local conditionAt = copied:find("Snow", 1, true)
local noteAt = copied:find(words, 1, true)
Check(conditionAt and noteAt and conditionAt < noteAt, "expanded Copy includes the weather followed by the note")
local hide = Find("text", ns.L["Hide details"])
Check(hide and hide.action, "the expanded reading can collapse Details")
hide.action()
local anchor = Find("readKey", "encounter:" .. ref)
Check(anchor and anchor.text == row.text and Find("readKey", noteKey), "the saved note keeps its weather context outside Details")
Diary.OutingCopyItem(page, page.recap.entries[page.open]).action()
copied = mock.popups[#mock.popups].EditBox:GetText()
conditionAt, noteAt = copied:find("Snow", 1, true), copied:find(words, 1, true)
Check(conditionAt and noteAt and conditionAt < noteAt, "collapsed Copy includes the annotated weather and exact note")
Check(not copied:find("Other weather", 1, true), "collapsed Copy leaves out unannotated observations")
StaticPopup_Show = showPopup

T.Section("weather follows an observed taxi leg through the zone below")
ns.UI.CloseJournal()
mock.now = ns.DayStart(mock.now) + 86400 + 36000
mock.mapNames[1432], mock.mapNames[1426], mock.mapNames[1427] = "Loch Modan", "Dun Morogh", "Searing Gorge"
mock.mapID, mock.zone, mock.subZone = 1432, "Loch Modan", "Thelsamar"
weather = { type = Enum.WeatherType.Clear, intensity = 0 }
Tick(2)
mock.onTaxi = true
weather = { type = Enum.WeatherType.Snow, intensity = .3 }
Tick(3)
mock.mapID, mock.zone, mock.subZone = 1426, "Dun Morogh", "Dun Morogh"
weather = { type = Enum.WeatherType.Snow, intensity = .92 }
local flyoverAt = mock.now + 5
local world = mock.world
mock.world = nil
Tick(3)
mock.world = world
local beforeLanding = #Observations()
mock.onTaxi = false
mock.mapID, mock.zone, mock.subZone = 1427, "Searing Gorge", "Thorium Point"
weather = { type = Enum.WeatherType.Clear, intensity = 0 }
local landedAt = mock.now + 5
Tick(8)
Eq(#Observations(), beforeLanding + 2, "the flight keeps both confirmed zones even with only map coordinates")
local flyover = Observations()[#Observations()]
Eq(flyover.t, flyoverAt, "the observation uses its actual time in the air")
Eq(flyover.mapID, 1426, "the observation belongs to the zone below, not the destination")
ns.UI.ShowJournal(nil, "journey")
Check(Diary.OpenOutingAt(landedAt), "open the outing that recorded the flight")
StaticPopup_Show = function(...)
    local dialog = showPopup(...)
    dialog.EditBox = { SetFocus = function() end, SetText = function(box, value) box.text = value end,
        GetText = function(box) return box.text end, SetMultiLine = function() end, HighlightText = function() end }
    return dialog
end
Diary.OutingCopyItem(page, page.recap.entries[page.open]).action()
local flightCopy = mock.popups[#mock.popups].EditBox:GetText()
Check(flightCopy:find("I flew to Searing Gorge. I saw heavy snow in Dun Morogh along the way.", 1, true),
    "Copy tells the weather as part of the flight and names the actual zone: " .. flightCopy)
ns.SaveDB()
ns.InitDB()
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(landedAt), "reopen the weather flight after a reload")
Diary.OutingCopyItem(page, page.recap.entries[page.open]).action()
Check(mock.popups[#mock.popups].EditBox:GetText():find("I saw heavy snow in Dun Morogh along the way.", 1, true),
    "the saved observation still belongs to this flight")

local pastFlightWeather = #Observations()
mock.onTaxi = true
weather = { type = Enum.WeatherType.Snow, intensity = .92 }
Tick(1)
local position = mock.position
mock.position = nil
Tick(3)
mock.position, mock.onTaxi = position, false
Tick(2)
Eq(#Observations(), pastFlightWeather, "snow at one time cannot supply the weather over an unreadable flyover")

mock.subZone = "Thorium Point"
local beganHeavySnow = mock.now + 5
Tick(4)
weather = { type = Enum.WeatherType.Clear, intensity = 0 }
Tick(1)
local groundWeather = Journey.List(Journey.Mine(), "outingAtmosphere")
local lastHeavySnow = groundWeather[#groundWeather]
Check(lastHeavySnow and lastHeavySnow.kind == "heavy-snow" and lastHeavySnow.observedSince <= beganHeavySnow
    and lastHeavySnow.t == mock.now - 5, "the outdoor route keeps the supported interval of heavy snow")
ns.UI.CloseJournal()
StaticPopup_Show = showPopup

T.Section("heavy snow belongs with a quest action in the same time and place")
local root = ((arg[0] or ""):match("^(.*)[/\\]") or "tests") .. "/.."
local Fixtures = dofile(root .. "/tests/fixtures/WriterReadings.lua")
local function QuestInSnow(samePlace, offset)
    local seeded
    local fixture = Fixtures.Quest(root, mock, function(addon)
        if seeded then return end
        seeded = addon
        local route = addon.Journey.Mine()
        local objectives
        for _, record in ipairs(route.questEpisodes) do
            if record.state == "objectivesMet" then objectives = record; break end
        end
        assert(objectives and objectives.subZone, "the fixture has placed quest work")
        local place = { mapID = objectives.mapID, subZone = samePlace and objectives.subZone or "Farbank" }
        addon.Journey.Append(route, "outingAtmosphere", {
            kind = "heavy-snow", observedSince = objectives.t + offset - 10, t = objectives.t + offset + 5,
            subZone = place.subZone,
        }, place)
        addon.UI.RefreshJourneyPage(false)
    end)
    return fixture, seeded
end
local questInSnow, questAddon = QuestInSnow(true, 0)
Check(questInSnow.main:find("I worked through heavy snow.", 1, true),
    "Copy gives the recorded quest action its actual weather: " .. questInSnow.main)
local questPage = questAddon.UI.JourneyPage()
local chapter = questAddon.UI.YourDiary.OpenPieceOf(questPage.recap.entries[questPage.open])
local questJourney, text = questAddon.Journey.Mine(), questAddon.UI.JourneyText
local phases = questAddon.JourneyDays.Passages(chapter, questJourney, questPage.ctx)
local plan = text.PlanOuting(chapter, questJourney, phases, nil, questPage.now, questPage.fights)
local certified
for _, phase in ipairs(phases) do
    local reading = text.OutingStory(phase, questPage.now, questPage.fights, plan)
    local bind = questAddon.UI.YourDiary.BookText.DetailEvidence(questAddon.ownGUID, phase)
    for _, paragraph in ipairs(reading.lineEvidence) do
        if paragraph.text:find("I worked through heavy snow.", 1, true) then
            certified = bind(paragraph.text, paragraph.claims)
        end
    end
end
Check(certified and certified.claimsComplete, "the quest action, weather and following death keep their complete evidence")
Check(not QuestInSnow(false, 0).main:find("heavy snow", 1, true), "a quest cannot borrow snow from another place")
Check(not QuestInSnow(true, 40).main:find("heavy snow", 1, true), "later snow cannot be assigned to earlier quest work")
