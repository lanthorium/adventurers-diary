local T = ...
local mock, Check, Eq = T.mock, T.Check, T.Eq
local ns = T.Boot()
local Diary, Journey = ns.UI.YourDiary, ns.Journey
local start = ns.DayStart(mock.now) + 9 * 3600
local where = { mapID = 1412, zone = "Mulgore", subZone = "Red Rocks", x = 0.44, y = 0.54 }
local journey = Journey.Begin(ns.ownGUID, start, 10, where.mapID)
local sittings = {}
journey.segments = {}

local function Keep(day, properties, position)
    local at = start + day * 86400
    local stop = { kind = "stop", from = at, to = at + 160, seconds = 160,
        mapID = where.mapID, subZone = where.subZone, x = where.x, y = where.y, r = 20,
        levelFrom = 10, levelTo = 10 }
    journey.segments[#journey.segments + 1] = stop
    sittings[#sittings + 1] = { from = stop.from, to = stop.to }
    properties.kind, properties.t = "announcement", at + 80
    return Journey.Append(journey, "worldMoments", properties, position or {})
end

local nearby = Keep(0, { title = "Lantern Festival", state = "began", source = "nearby", name = "Valehorn",
    subZone = where.subZone }, where)
local realm = Keep(1, { title = "Lantern Festival", state = "ended", source = "realm" })
local news = Keep(2, { title = "River Procession", state = "began", source = "news" })
local unnamed = Keep(3, { title = "Winter Vigil", state = "ended", source = "nearby", subZone = where.subZone }, where)
mock.now = start + 3 * 86400 + 180
journey.sittings = ns.Sittings.Lines(sittings)
Journey.Touch()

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

ns.UI.ShowJournal(nil, "journey")
local page = ns.UI.JourneyPage()
local function SeeAndCopy(record, expected, source)
    Check(Diary.OpenOutingAt(record.t), "open the outing that received the announcement")
    local rows = Diary.EntryItems(page.recap, page.now, page.fights)
    local times = 0
    for _, row in ipairs(rows) do
        if row.readBlock and row.text and row.text:find(expected, 1, true) then times = times + 1 end
    end
    Eq(times, 1, "the outing preserves the kind of announcement")
    local copy = Diary.OutingCopyItem(page, page.recap.entries[page.open])
    Check(copy and copy.action, "the outing has a Copy action")
    copy.action()
    local popup = mock.popups[#mock.popups]
    local copied = popup and popup.EditBox and popup.EditBox.text or ""
    local first, last = copied:find(expected, 1, true)
    Check(first and not copied:find(expected, last + 1, true), "native Copy writes the same announcement once")
    for _, row in ipairs(rows) do
        if row.chapterKey == "outing-details" then row.action(); break end
    end
    copy.action()
    local expanded = mock.popups[#mock.popups].EditBox.text
    if source then
        Check(not copied:find(source, 1, true) and expanded:find(source, 1, true),
            "the realm-wide source appears in Details")
    end
    if os.getenv("AD_PRINT_DIRECT_ACTION_READINGS") == "1" then
        print(("\n%s (%s)\nMAIN\n%s\nDETAILS\n%s"):format(record.title, record.source, copied, expanded))
    end
end

T.Section("a nearby herald appears in the outing, Copy, and the map")
SeeAndCopy(nearby, "I heard Valehorn announce that the Lantern Festival had begun.")
Check(Diary.ToggleRouteMap(), "open the outing map")
local chosen
for _, item in ipairs(page.items) do
    if item.action and item.text:find("Opening announced for the Lantern Festival", 1, true) then
        item.action()
        chosen = page.routeMap.moment
        break
    end
end
Eq(chosen and chosen.worldMoment, nearby, "the itinerary opens the nearby announcement pin")
Eq(chosen and chosen.x, where.x, "the map uses the character's observed position")
Check(Diary.ToggleRouteMap(), "return to reading before opening another outing")

T.Section("realm-wide and unspecified news stay in the diary without a pin")
SeeAndCopy(realm, "The Lantern Festival had ended.", "Realm-wide news of the Lantern Festival")
SeeAndCopy(news, "Word reached me that the River Procession had begun.")
local moments = ns.JourneyRecap.Moments(journey,
    { from = start, to = mock.now, worldMoments = { nearby, realm, news } }, {})
local mapped = {}
for _, moment in ipairs(moments) do
    if moment.worldMoment then mapped[#mapped + 1] = moment.worldMoment end
end
Eq(#mapped, 1, "only the nearby announcement is shown on the map")
Eq(mapped[1], nearby, "the map keeps the nearby observation")
SeeAndCopy(unnamed, "I heard an announcement that the Winter Vigil had ended.")

StaticPopup_Show = showPopup
