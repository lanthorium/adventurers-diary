local T = ...
local mock, Eq, Check = T.mock, T.Eq, T.Check
local ns = T.Boot()
local Memories, me = ns.JournalMemories, ns.ownGUID
local Journey, Diary = ns.Journey, ns.UI.YourDiary

T.Section("a confirmed visit becomes ordinary diary evidence")
mock.mapID, mock.zone, mock.subZone = 1412, "Mulgore", "Red Rocks"
mock.position, mock.world = { x = 0.6, y = 0.7 }, { x = 3000, y = 2333 }
mock.fire("PLAYER_ENTERING_WORLD")
local function Visits() return Journey.List(Journey.Mine(), "memorablePlaceVisits") end
local function Tick(seconds, x)
    mock.now = mock.now + seconds
    if x then
        mock.world.x = x
        mock.position.x = x / 5000
    end
    ns._test.JourneyTick()
end
Tick(0)
Tick(5, 3035)
Tick(5, 3070)
Eq(#Visits(), 0, "travel through a recognized subzone does not qualify as a stop")
Tick(5)
Tick(5)
Eq(#Visits(), 1, "a sustained local stop is saved automatically")
local visit = Visits()[1]
Eq(visit.placeID, "loc.215.red-rocks", "keep the qualified atlas identity")
Eq(visit.subZone, "Red Rocks", "keep the name the client gave")
Eq(visit.x, 0.614, "keep the observed position")
Eq(visit.observedSince, visit.t - 10, "keep the beginning of the continuous observation")
Check(ns.History.Ref(visit), "the visit has an evidence reference")
Eq(#Memories.EncounterNotes(me), 0, "a visit is ordinary journey evidence")
Eq(#mock.popups, 0, "recording stays quiet")

ns.UI.ShowJournal(nil, "journey")
Check(Diary.OpenOutingAt(visit.t), "open the outing containing the automatic visit")
local page = ns.UI.JourneyPage()
local sentence, count = "I visited Red Rocks.", 0
for _, row in ipairs(Diary.EntryItems(page.recap, page.now, page.fights)) do
    if row.readBlock and row.text and row.text:find(sentence, 1, true) then count = count + 1 end
end
Eq(count, 1, "the ordinary diary tells the visit once")
local showPopup = StaticPopup_Show
StaticPopup_Show = function(...)
    local dialog = showPopup(...)
    dialog.EditBox = {
        SetMultiLine = function() end,
        SetText = function(self, value) self.text = value end,
        SetFocus = function() end,
        HighlightText = function() end,
    }
    return dialog
end
local copy = assert(Diary.OutingCopyItem(page, page.recap.entries[page.open]))
copy.action()
local popup = mock.popups[#mock.popups]
Check(popup.EditBox.text:find(sentence, 1, true), "Copy includes the same first-person visit")
StaticPopup_Show = showPopup
Check(#Memories.Find(page.recap, me, "Red Rocks", page.now) > 0, "normal memory search finds the visit")
Eq(#Memories.Find(page.recap, me, "Red Rocks", page.now, true), 0, "automatic visits need not be personal marks")
ns.UI.CloseJournal()

T.Section("a full route stop and an atlas visit tell the same event once")
for _ = 1, 38 do Tick(5) end
local function PlaceMentions()
    local mentions = 0
    for _, row in ipairs(Diary.EntryItems(page.recap, page.now, page.fights)) do
        if row.readBlock and row.text then
            local _, count = row.text:gsub("Red Rocks", "")
            mentions = mentions + count
        end
    end
    return mentions
end
ns.UI.ShowJournal(nil, "journey")
Check(Diary.OpenOutingAt(visit.t), "read the full length of that stop by Date")
Eq(PlaceMentions(), 1, "the dated reading tells the place once")
Diary.ToggleOrder()
Check(not page.daily, "read the same outing by Level")
Eq(PlaceMentions(), 1, "the level reading tells the place once")
ns.UI.CloseJournal()

T.Section("a place is saved once per character, including after reload")
Tick(5)
Tick(5)
Eq(#Visits(), 1, "continued presence stays one visit")
mock.subZone = "Another path"
Tick(5)
mock.subZone = "Red Rocks"
ns.InitDB()
mock.fire("PLAYER_ENTERING_WORLD", false, true)
Tick(60)
Tick(5)
Tick(5)
Eq(#Visits(), 1, "a later stop at the same place does not repeat the discovery")

T.Section("recording gaps and missing or ambiguous location evidence are respected")
mock.subZone = "Winterhoof Water Well"
Tick(5)
Tick(5)
ns.JourneyCapture.SetEnabled(false)
Tick(5)
Tick(5)
Eq(#Visits(), 1, "stopping with route recording off keeps no automatic visit")
ns.JourneyCapture.SetEnabled(true)
Tick(5)
Tick(5)
Eq(#Visits(), 1, "time before the pause cannot complete a visit")
mock.afk = true
Tick(5)
mock.afk = false
Tick(5)
Tick(5)
Eq(#Visits(), 1, "the AFK interval breaks the observation")
Tick(12)
Tick(5)
Eq(#Visits(), 1, "a missing sample breaks the observation")
mock.subZone = mock.secret("Winterhoof Water Well")
Tick(5)
Tick(5)
Eq(#Visits(), 1, "a restricted name remains unknown")
mock.subZone, mock.mapID, mock.zone = "Winterhoof Water Well", 1413, "The Barrens"
Tick(5)
Tick(5)
Tick(5)
Eq(#Visits(), 1, "the same name on another map cannot match the atlas")

T.Section("localized names resolve through the live area label")
local locale, areaName = GetLocale, C_Map.GetAreaInfo
GetLocale = function() return "deDE" end
C_Map.GetAreaInfo = function() return "Gemeinsamer Name" end
mock.mapID, mock.zone, mock.subZone = 1412, "Mulgore", "Gemeinsamer Name"
Tick(5)
Tick(5)
Tick(5)
Eq(#Visits(), 1, "identical localized labels on one map are ambiguous")
C_Map.GetAreaInfo = function(id)
    if id == 396 then return "Winterhufbrunnen" end
end
mock.subZone = "Winterhufbrunnen"
Tick(5)
Tick(5)
Tick(5)
Eq(#Visits(), 2, "the current localized name qualifies another known stop")
local localized = Visits()[2]
Eq(localized and localized.subZone, "Winterhufbrunnen", "keep the localized name as evidence")
Eq(localized and localized.placeID, "loc.215.winterhoof-well", "the identity is the same across locales")
GetLocale, C_Map.GetAreaInfo = locale, areaName
