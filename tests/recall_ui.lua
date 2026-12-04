local T = ...
local mock, F = T.mock, T.F
local Check, Eq, Section = T.Check, T.Eq, T.Section
local ns = T.Boot()
local Journey, Diary, Pad = ns.Journey, ns.UI.YourDiary, ns.UI.Pad
local earlier = os.time({ year = 2026, month = 11, day = 15, hour = 12 })
local today = earlier + 3 * T.DAY
local mapID, owner = 1412, ns.ownGUID
local where = { mapID = mapID, x = 0.6, y = 0.7 }
mock.now = today
mock.SetUnit("player", F.Like(F.SELF, { level = 12 }))
mock.mapID, mock.zone, mock.subZone = mapID, "Mulgore", "Red Rocks"
mock.position, mock.world = { x = 0.6, y = 0.7 }, { x = 3000, y = 2300 }
local journey = Journey.Begin(owner, earlier, 12, mapID)
journey.segments[1] = { kind = "stop", from = earlier, to = earlier + 300, seconds = 300,
    mapID = mapID, x = where.x, y = where.y, subZone = "Red Rocks", levelFrom = 12, levelTo = 12 }
journey.sittings = ns.Sittings.Lines({ { from = earlier, to = earlier + 300,
    id = Journey.NewID(journey), entryID = Journey.NewID(journey) } })
local note = "Bring a spare lantern."
ns.JournalMemories.SetNextNote(owner, earlier, mapID, note)
Journey.Touch()
mock.fire("PLAYER_ENTERING_WORLD", true, false)

local function Tick()
    ns._test.JourneyTick()
    mock.now = mock.now + Journey.T.tick
end

local function Open()
    ns.UI.ShowJournal(nil, "journey")
    return ns.UI.JourneyPage()
end

local function Row(page, key, field)
    for i, data in ipairs(page.items or {}) do
        if data[field or "chapterKey"] == key then return data, i end
    end
end

local function Click(page, key, field)
    local row, i = Row(page, key, field)
    Check(row, "there is a link for " .. key)
    page.entries:Reveal(i)
    page.entries:RowOf(i):Click()
end

Section("normal diary opening offers an earlier note after a verified current place")
Tick()
local page = Open()
Check(not Row(page, "recall-place"), "an isolated login sample does not confirm the place")
ns.UI.CloseJournal()
Tick()
Tick()
page = Open()
local suggestion = Row(page, "recall-place")
Check(suggestion and suggestion.text:lower():find("note", 1, true), "the current page offers the dated note")
local entry = page.recap.entries[page.open]
mock.mapID = 1413
Click(page, "recall-place")
Eq(page.recap.entries[page.open], entry, "the visible link is revalidated against the current map on click")
mock.mapID = mapID
mock.fire("ZONE_CHANGED_NEW_AREA")
Tick()
ns.UI.RefreshJourneyPage(true)
Check(not Row(page, "recall-place"), "a quick boundary bounce does not reuse a verified place")
Tick()
Tick()
ns.UI.RefreshJourneyPage(true)
entry = page.recap.entries[page.open]
Click(page, "recall-place")
Eq(page.recap.entries[page.open].day, ns.DayStart(earlier), "the note’s own day opens")
local revealed
for i, data in ipairs(page.items) do
    if data.memoryKey == mapID .. ":next-note" then revealed = page.entries:RowOf(i) end
end
Check(revealed and revealed:IsShown(), "the older note itself is in view")
Click(page, "related-back")
Check(page.recap.entries[page.open] == entry, "Back restores the previous diary entry")
Click(page, "recall-place-hide")
Check(not Row(page, "recall-place"), "hiding the suggestion removes it from the current page")
Eq(ns.JournalMemories.Get(owner, earlier, mapID).nextNote, note, "the author’s note stays in the diary")
local byDate = page.daily
if not byDate then Diary.ToggleOrder() end
page.dayHistory:Click()
if Diary.ArchiveOpen(page) then page.archive.tools:Click() end
Click(page, "manage-page", "memoryKey")
Click(page, "restore-suggestions", "memoryKey")
for _ = 1, 3 do
    if page.readHistory then page.dayHistory:Click() end
end
if not byDate then Diary.ToggleOrder() end
ns.UI.RefreshJourneyPage(true)
Check(Row(page, "recall-place"), "restoring from Diary tools offers the same note again")

Section("the item inspection can open its verified earlier acquisition and return to the same selection")
local Upgrades = ns.Upgrades
local link = ns.TestData.Link(3, 12501, "Lantern Keeper’s Cloak")
local item = Journey.Append(journey, "upgrades", { t = mock.now, found = earlier + 100,
    link = link, key = Upgrades.Key(link), itemGUID = "Item-1-0-12501", from = "loot", soloOrigin = true,
    level = 12, slot = 15, quality = 3 }, where)
ns.UI.RefreshJourneyPage(false)
Check(Upgrades.Story.Open({ item }), "open the existing item story")
local view = Upgrades.Story.View()
Check(view.recall and view.recall:IsShown(), "the item card has a direct earlier entry link")
Check(view.recall:GetText():find("had this item", 1, true), "a known bag receipt makes no claim about how the item was found")
Check(view.recall:GetWidth() < view.sheet:GetWidth(), "the dated action fits on the card")
local selected = view.stories[view.index]
local title = view.title:GetText()
local book = ns.UI.JournalFrame()
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
Pad.Opened(book)
local catcher = Pad.Catcher(book)
local function Press(key)
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end
Check(Pad.Top().focus:Focus("recall", "story"), "the controller can reach the item's recall link")
Press("PAD1")
Check(not view:IsShown(), "following the item source puts the card away")
Eq(page.recap.entries[page.open].day, ns.DayStart(earlier), "the acquisition opens in the earlier chapter")
Press("PAD2")
Check(view:IsShown(), "Back reopens the item story")
Eq(view.stories[view.index], selected, "Back restores the exact item selection")
Eq(view.title:GetText(), title, "the selected item title stays the same")
Eq(Pad.Top().focus:Current().key, "recall", "Back restores focus to the item link")

local Format = ns.UI.Format
local month, stringHeight = Format.DayMonth, view.recall.label.GetStringHeight
Format.DayMonth = function() return ("Long date label "):rep(8) end
view.recall.label.GetStringHeight = function(self)
    return 14 * math.ceil(self:GetUnboundedStringWidth() / self:GetWidth())
end
mock.fire("PLAYER_EQUIPMENT_CHANGED")
Check(view.recall:GetHeight() > 18 and view.recall:GetWidth() < view.sheet:GetWidth(), "a longer translated action wraps")
local recallY = view.recall.recorded.points[1].args[4]
local hideY = view.hideRecall.recorded.points[1].args[4]
Check(hideY < recallY - view.recall:GetHeight(), "the hide action stays below the wrapped label")
Format.DayMonth, view.recall.label.GetStringHeight = month, stringHeight

Section("older wear of an item type stays distinct from a physical copy")
view.back:Click()
local sameType = ns.TestData.Link(3, 12502, "Riverkeep Sash")
local older = Journey.Append(journey, "upgrades", { t = earlier + 130, link = sameType,
    key = Upgrades.Key(sameType), itemGUID = "Item-1-0-12502", level = 12, slot = 6, quality = 3 }, where)
local current = Journey.Append(journey, "upgrades", { t = mock.now + 1, link = sameType,
    key = Upgrades.Key(sameType), level = 12, slot = 6, quality = 3 }, where)
mock.now = current.t
ns.UI.RefreshJourneyPage(false)
Check(Upgrades.Story.Open({ current }, true), "an older type-only item story still opens")
Check(view.recall:IsShown() and view.recall:GetText():find("item of this type", 1, true), "same type is described as such")
local before = page.recap.entries[page.open]
older.custom = { hidden = true }
Journey.Revise(journey, "upgrades", older)
view.recall:Click()
Check(view:IsShown() and not view.recall:IsShown() and page.recap.entries[page.open] == before,
    "an older entry hidden since the card was drawn cannot be opened")
older.custom = nil
Journey.Revise(journey, "upgrades", older)
mock.fire("PLAYER_EQUIPMENT_CHANGED")
Check(view.recall:IsShown(), "making the older gear visible also makes the link available")
view.hideRecall:Click()
Check(view:IsShown() and not view.recall:IsShown(), "hiding a suggestion stays on the item card")
Check(ns.History.RefFor(owner, older), "hiding keeps the older equipment entry")
