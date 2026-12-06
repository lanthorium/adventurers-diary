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
