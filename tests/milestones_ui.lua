local T = ...
local mock, Check, Eq = T.mock, T.Check, T.Eq
local ns = T.Boot()
local UI, owner = ns.UI, ns.ownGUID
local Diary, Pad = UI.YourDiary, UI.Pad
local History = Diary.MemoryHistory
local Milestones = ns.Milestones
local first = ns.DayStart(mock.now) + 10 * 3600
local second = first + T.DAY
local journey = ns.Journey.Begin(owner, first, 40, 1412)
journey.sittings = ns.Sittings.Lines({
    { from = first, to = first + 600 }, { from = second, to = second + 600 },
})
journey.segments = {
    { kind = "stop", from = first, to = first + 600, seconds = 600, mapID = 1412,
        subZone = "Stonebrook Ford", x = 0.4, y = 0.5, r = 20, levelFrom = 40, levelTo = 40 },
    { kind = "stop", from = second, to = second + 600, seconds = 600, mapID = 1413,
        subZone = "The Crossroads", x = 0.4, y = 0.5, r = 20, levelFrom = 40, levelTo = 40 },
}
local rows = {
    { key = "challenge", at = second + 100, words = "Completed A Road of My Own", category = "Legacy challenges" },
    { key = "mount", at = first + 100, words = "First mount in the collection, Chestnut Mare", category = "Riding" },
    { key = "coincident", at = first + 100, words = "An unlinked lesson", category = "Riding", ref = "r:999999" },
    { key = "unavailable", at = first - 10 * T.DAY, words = "Learned Apprentice Riding", category = "Riding" },
}
local roads = { "the old foothill trail at the western end of the mountain pass", "The Forgotten Pools", "Ratchet",
    "The Crossroads", "The Stagnant Oasis", "Camp Taurajo", "The Great Lift", "Bael Modan", "Northwatch Hold",
    "The Merchant Coast", "Boulder Lode Mine", "Dreadmist Peak" }
for i = #roads, 1, -1 do
    table.insert(rows, 2, { key = "flight:" .. i, at = second + 100 - i,
        words = "Discovered " .. roads[i], category = "Travel" })
end
for _, row in ipairs(rows) do
    if row.key ~= "unavailable" and row.key ~= "coincident" then
        local record = ns.Journey.Append(journey, "travelMilestones", { t = row.at, kind = "discovery", name = row.words }, {})
        row.ref = ns.History.Ref(record, "travelMilestones")
    end
end
ns.Milestones = { Entries = function(who)
    Eq(who, owner, "the milestone list reads the current diarist")
    return rows
end }
mock.now = second + 620
ns.Journey.Touch()

local function SheetRow(key)
    local sheet = History.View()
    for i, item in ipairs(sheet and sheet.rows.data or {}) do
        if item.key == key then return item, i end
    end
end

local function Choose(key)
    local row, i = SheetRow(key)
    Check(row, "the visible sheet offers " .. key)
    local list = History.View().rows
    list:Reveal(i)
    list:RowOf(i):Click()
end

T.Section("milestones are available from the Date archive's Diary tools")
UI.ShowJournal(nil, "journey")
Check(Diary.OpenOutingAt(second + 100), "open the later outing")
local page = UI.JourneyPage()
page.dayHistory:Click()
page.archive.tools:Click()
local function OpenMilestones()
    for _, row in ipairs(page.items) do
        if row.memoryKey == "milestones" then return row.action() end
    end
end
Check(OpenMilestones(), "Diary tools opens the milestone history")
local sheet = History.View()
Eq(sheet.heading:GetText(), "Milestones", "the paper sheet is titled Milestones")
Eq(sheet.rows.data[2].key, "challenge", "the newest milestone is first")
Check(SheetRow("challenge").date ~= "" and SheetRow("mount").date ~= "", "dated groups have a visible heading")
Check(SheetRow("unavailable").readOnly, "a fact without a dated source remains visible and read-only")
Check(SheetRow("coincident").readOnly, "an unrelated outing at the same time does not create a source link")
Check(sheet.rows:RowOf(2).underline:IsShown(), "a dated source has the paper links' visible underline")
Check(sheet.sheet:GetHeight() <= UI.Journal.BOOK.BOOK_H - 66 - 12, "the inset fits inside the page")
Check(sheet.rows.bar:IsShown() and SheetRow("flight:1").words:find("of the mountain pass", 1, true),
    "a busy list scrolls and supplies full labels to the renderer")

T.Section("choose a category, open the dated source, and return to the same category")
Choose("milestone-filter")
Eq(History.View().heading:GetText(), "Filter milestones", "a category chooser uses the same inset")
Choose("category:Riding")
Check(SheetRow("mount") and not SheetRow("challenge"), "only Riding is shown under this filter")
Choose("mount")
Check(not History.View() and page.daily and page.recap.entries[page.open].day == ns.DayStart(first),
    "mouse activation opens the milestone's dated source")
Check(Diary.ReturnToOuting(), "the reading has a back path to the milestones")
Check(SheetRow("mount") and not SheetRow("challenge"), "return preserves the selected category")

T.Section("the filter and dated sources work from the controller")
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
Pad.Opened(UI.JournalFrame())
local scope, catcher = Pad.Scope("memoryHistory"), Pad.Catcher(UI.JournalFrame())
local function Press(key)
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end
Check(scope.focus:Focus("milestone-filter", "pages"), "the controller reaches the filter action")
Press("PAD1")
Check(scope.focus:Focus("category:all", "pages"), "the controller reaches All milestones")
Press("PAD1")
Check(SheetRow("challenge"), "resetting the filter restores all entries")
Check(scope.focus:Focus("mount", "pages"), "the controller reaches an off-screen entry")
local position = History.View().rows.pos
Check(position > 0, "controller focus scrolls to the earlier milestone")
Press("PAD1")
Check(not History.View() and page.recap.entries[page.open].day == ns.DayStart(first),
    "controller activation follows the dated source")
Press("PAD2")
Check(History.View(), "controller Back restores the list")
Eq(scope.focus:Current().key, "mount", "the controller returns to the source row")
Eq(History.View().rows.pos, position, "the earlier row keeps its scroll position")

T.Section("the sheet explains when there are no recorded milestones")
rows = {}
History.Refresh()
Check(SheetRow("empty") and SheetRow("empty").readOnly, "the empty view has readable feedback")

T.Section("a retained milestone reaches the inset and opens its real diary entry")
ns.Milestones = Milestones
local mount = ns.Journey.Append(journey, "mountMilestones",
    { t = first + 100, kind = "collect", name = "Chestnut Mare", mountID = 17 }, {})
UI.RefreshJourneyPage(false)
History.Refresh()
local ref = ns.History.Ref(mount, "mountMilestones")
local key
for _, entry in ipairs(Milestones.Entries(owner)) do
    if entry.ref == ref then key = entry.key; break end
end
Check(key and SheetRow(key), "the inset shows the real mount milestone from the shared model")
Choose(key)
Check(page.recap.entries[page.open].day == ns.DayStart(first), "the real record opens the day it was kept")
local named
for _, row in ipairs(page.items) do
    if type(row.text) == "string" and row.text:find("Chestnut Mare", 1, true) then named = true; break end
end
Check(named, "the dated diary shows the named mount alongside the other events")
