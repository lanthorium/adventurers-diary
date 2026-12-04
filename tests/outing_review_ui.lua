local T = ...
local ns = T.Boot()
local mock, Eq, Check = T.mock, T.Eq, T.Check
local Diary, Journey, Pad = ns.UI.YourDiary, ns.Journey, ns.UI.Pad
local t = ns.DayStart(mock.now) + 3600
local map = 1412
local journey = Journey.Begin(ns.ownGUID, t, 10, map)
journey.segments = {
    { kind = "road", from = t, to = t + 20, mapID = map, levelFrom = 10, levelTo = 10,
        pts = Journey.PackPoints({ .24, .38, .31, .48 }) },
    { kind = "road", from = t + 120, to = t + 135, mapID = map, levelFrom = 10, levelTo = 10,
        pts = Journey.PackPoints({ .72, .68, .75, .72 }) },
}
journey.sittings = ns.Sittings.Lines({ { from = t, to = t + 160 } })
Journey.Touch()
ns.UI.ShowJournal(nil, "journey")
Check(Diary.OpenOutingAt(t), "open the recorded outing")
Check(Diary.ToggleRouteMap(), "open its ordinary map")
local page = ns.UI.JourneyPage()
local review = page.routeReview
Check(review and review.start:IsShown(), "the outing map offers chronological review")
if not review then return end
Check(review.recorded.calls.EnableKeyboard and review.recorded.calls.EnableKeyboard[1],
    "the map takes review keys before the first click")
review.start:Click()
local first = page.routeMap.reviewKey
Check(first and review.next:IsShown(), "the first observation has a next step")
Check(not review.previous:IsShown(), "the start offers no earlier observation")
review.next:Click()
Check(page.routeMap.reviewKey ~= first, "next selects a different observation")
Check(review.summary:GetText():find("2 of ", 1, true), "the selected step is identifiable even for equal times and titles")
review:GetScript("OnKeyDown")(review, "LEFT")
Eq(page.routeMap.reviewKey, first, "left arrow returns to the original observation")

mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
local focus = Pad.Scope("yourdiary").focus
Check(focus:Focus("review-next", "mapFoot"), "the controller can reach the next moment")
local catcher = Pad.Catcher(ns.UI.JournalFrame())
mock.PadPress(catcher, "PAD1", true)
mock.PadPress(catcher, "PAD1", false)
Check(page.routeMap.reviewKey ~= first, "the controller steps to the same observation as a click")
Check(focus:Current().key:match("^review%-"), "stepping to the end keeps focus on a review action")
Check(Diary.ToggleRouteMap() and not review:IsShown(), "the review controls leave with the map")

T.Section("the day map opens the selected outing's chronology")
ns.UI.Journal.TurnTo("map")
local mapPage = ns.UI.JournalMapPage()
local function ReviewRow()
    for _, row in ipairs(mapPage.list.data) do
        if row.prompt == "Review outing" then return row end
    end
end
local row = ReviewRow()
Check(row, "the current visit offers its outing review")
row.action()
Eq(ns.UI.Journal.view, "journey", "the day map enters the outing map")
Eq(review.step.road, journey.segments[1], "the ribbon opens the same road the player selected")

T.Section("a chapter with an unplaced sighting on a mapped day")
local later = t + 7200
mock.now = later + 120
journey.sittings = ns.Sittings.Lines({ { from = t, to = t + 160 }, { from = later, to = later + 100 } })
local unknown = Journey.Append(journey, "worldMoments",
    { kind = "rare", name = "Mistwing", npcID = 97003, t = later + 10 }, { mapID = map })
Journey.Touch()
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(unknown.t), "read the outing with the unplaced observation")
Check(Diary.ToggleRouteMap(), "open the normal map from the unmapped chapter")
review.start:Click()
Eq(review.step.source, unknown, "review starts with this chapter's observation")
Check(review.summary:GetText():find("Mistwing", 1, true) and review.summary:GetText():find("Location not recorded.", 1, true),
    "the unmapped observation keeps its title and a clear location status")
Check(not page.plates[1]:IsShown(), "an unmapped observation displays no borrowed map")
ns.UI.Journal.TurnTo("map")
for _, item in ipairs(mapPage.list.data) do
    if item.key:match("^review:") then row = item; break end
end
Check(row.key:match("^review:"), "the day map lists the unmapped outing beside the mapped visit")
row.action()
Eq(review.step.source, unknown, "the ribbon opens the unmapped outing independently of its mapped neighbor")

T.Section("the pad can leave a one-step road without a diary source")
local alone = t + ns.DAY
mock.now = alone + 90
journey.segments[3] = { kind = "road", from = alone, to = alone + 20, mapID = map,
    levelFrom = 10, levelTo = 10, pts = Journey.PackPoints({ .63, .42, .65, .49 }) }
journey.sittings = ns.Sittings.Lines({ { from = t, to = t + 160 }, { from = later, to = later + 100 },
    { from = alone, to = alone + 60 } })
Journey.Touch()
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(alone) and Diary.ToggleRouteMap(), "open the single road's map")
review.start:Click()
Check(review.step and not review.previous:IsShown() and not review.next:IsShown() and not review.source:IsShown(),
    "one legacy road offers only the action it can perform")
Eq(review.start:GetText(), "Back to the map", "the one-step review has a visible exit")
Check(review.start:GetWidth() < review:GetWidth(), "the return action fits the footer")
Check(focus:Focus("review-start", "mapFoot"), "the controller can reach the return action")
mock.PadPress(catcher, "PAD1", true)
mock.PadPress(catcher, "PAD1", false)
Check(not review.step and review.start:IsShown(), "the controller returns to the ordinary outing map")
