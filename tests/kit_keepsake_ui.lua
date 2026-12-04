local T = ...
local mock, Check, Eq = T.mock, T.Check, T.Eq
local ns = T.Boot()
local UI = ns.UI
local Diary, Pad = UI.YourDiary, UI.Pad
local me = ns.ownGUID
local History = Diary.MemoryHistory
local Kits = ns.KitKeepsakes

local function Sheet(key)
    local sheet = History.View()
    for i, item in ipairs(sheet and sheet.rows.data or {}) do
        if item.key == key then return item, i end
    end
end

local function ClickSheet(key)
    local item, i = Sheet(key)
    Check(item, "the kit sheet offers " .. key)
    local rows = History.View().rows
    rows:Reveal(i)
    rows:RowOf(i):Click()
end

local function DiaryRow(key)
    for i, row in ipairs(UI.JourneyPage().items) do
        if row.memoryKey == key or row.chapterKey == key then return row, i end
    end
end

local function ClickDiary(key)
    local item, i = DiaryRow(key)
    Check(item, "the diary page offers " .. key)
    local rows = UI.JourneyPage().entries
    rows:Reveal(i)
    rows:RowOf(i):Click()
end

local function Back()
    History.View().back:Click()
end

local function Link(id, name)
    return ("|cffffffff|Hitem:%d::::::::::::|h[%s]|h|r"):format(id, name)
end

T.Section("keeping equipment without a route")
UI.ShowJournal(nil, "journey")
local page = UI.JourneyPage()
Check(page.empty:IsShown() and page.empty.kit and page.empty.kit:IsVisible(),
    "an empty diary offers My kit then")
local firstAt = os.time({ year = 2026, month = 11, day = 12, hour = 14, min = 15, sec = 16 })
mock.now = firstAt
local sword, mace = Link(1830, "Long Ironwood Blade of the Northern Watch"), Link(1831, "Stone-headed Mace")
local swordGUID, maceGUID = "Item-1-0-BLADE", "Item-1-0-MACE"
local bladeLine = "A fine blade with a long inscription from the northern watch."
_G.ItemLocation = { CreateFromEquipmentSlot = function(_, slot) return { slot = slot } end }
local function Equipped(location) return mock.equipped[location.slot] end
_G.C_Item = setmetatable({
    DoesItemExist = function(location) return Equipped(location) ~= nil end,
    GetItemGUID = function(location) return Equipped(location) and Equipped(location).guid end,
}, { __index = C_Item })
_G.GetInventoryItemID = function(_, slot) return mock.equipped[slot] and mock.equipped[slot].id end
_G.C_TooltipInfo = {
    GetInventoryItem = function(_, slot)
        local item = mock.equipped[slot]
        if item and item.words then
            return { id = item.id, guid = item.guid, hyperlink = item.link, lines = { { leftText = item.words } } }
        end
    end,
}
mock.itemInfo[1830] = { icon = 132401, classID = 2, subclassID = 7 }
mock.equipped[16] = { id = 1830, link = sword, words = bladeLine, guid = swordGUID }
mock.equipped[17] = { id = 1832 }

page.empty.kit:Click()
Eq(History.View().heading:GetText(), "My kit then", "the native history inset serves the kit index")
local function Key(key)
    local opened = History.View()
    opened:GetScript("OnKeyDown")(opened, key)
end
Key("TAB")
Check(History.View().rows:RowOf(1).selected:IsShown(), "Tab visibly focuses the first kit action")
Key("ENTER")
local first = Kits.List(me)[1]
local firstDate = History.View().heading:GetText()
Check(firstDate:find("12 November 2026 at 14:15:16", 1, true), "the dated kit has its capture date and time")
Check(Sheet("first-kit"), "an isolated kit explains how comparison becomes available")
Check(Sheet("quality").words:find("unavailable", 1, true), "the partial reading is disclosed")
Check(Sheet("slot:16").words:find("Long Ironwood Blade", 1, true), "the observed item is named")
Eq(Sheet("slot:16").icon, 132401, "the observed item icon appears in the row")
Check(Sheet("slot:17").words:find("Details incomplete", 1, true), "occupied, uncached gear remains explicitly partial")
Eq(Sheet("slot:18").words, "Empty", "a confirmed empty slot is shown as empty")
for _, slot in ipairs(ns.Upgrades.SLOTS) do Check(Sheet("slot:" .. slot), "the sheet shows slot " .. slot) end
local inset = History.View()
Check(inset.sheet:GetHeight() <= UI.Journal.BOOK.BOOK_H - 66 - 12, "the full slot list scrolls above the book's foot")
local itemRow = Sheet("slot:16")
Check(itemRow.height >= 18 + 9, "a row leaves room for its icon and measured item name")

mock.equipped[16] = { id = 1831, link = mace, words = "From the old quarry.", guid = maceGUID }
mock.equipped[17] = nil
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
Pad.Opened(UI.JournalFrame())
local catcher = Pad.Catcher(UI.JournalFrame())
local function Press(key)
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end

T.Section("saved evidence and exact Back through the controller")
Check(Pad.Top().focus:Focus("slot:16", "pages"), "the pad reaches the main hand evidence")
Press("PAD1")
Eq(Sheet("details").words:gsub("\n", " "), bladeLine, "the inset reads kept tooltip words after the equipped item changes")
Check(History.View().heading:GetText():find("Long Ironwood Blade", 1, true), "the evidence sheet uses the retained item name")
Press("PAD2")
Eq(History.View().heading:GetText(), firstDate, "Back restores the selected kit")
Eq(Pad.Top().focus:Current().key, "slot:16", "Back restores focus to the exact slot")
local popup = StaticPopup_Show
_G.StaticPopup_Show = function(...)
    local dialog = popup(...)
    dialog.EditBox = {
        text = "", SetText = function(self, words) self.text = words end,
        GetText = function(self) return self.text end, SetFocus = function() end,
    }
    return dialog
end
ClickSheet("write")
mock.popups[#mock.popups].EditBox:SetText("I kept the blade after the northern watch.")
Check(mock.AnswerPopup("accept"), "the existing note editor saves to the kit")
Eq(Sheet("note").words:gsub("\n", " "), "I kept the blade after the northern watch.", "the kit shows the player's words")
Back()
Check(Sheet("kit:" .. first.id), "Back restores the dated kit index")
Back()
Check(not History.View(), "closing the kit index leaves the diary open")

T.Section("a new reading linked to an older outing")
local older = firstAt - 2 * T.DAY
local journal = ns.Journey.Begin(me, older, 10, 1412)
journal.segments = { { kind = "stop", from = older, to = older + 120, seconds = 120, mapID = 1412,
    x = 0.45, y = 0.55, subZone = "Red Rocks", levelFrom = 10, levelTo = 10 },
    { kind = "stop", from = firstAt + 30, to = firstAt + 150, seconds = 120, mapID = 1412,
        x = 0.5, y = 0.5, subZone = "Bloodhoof Village", levelFrom = 10, levelTo = 10 } }
journal.sittings = ns.Sittings.Lines({ { from = older, to = older + 120 }, { from = firstAt + 30, to = firstAt + 150 } })
ns.Journey.Append(journal, "upgrades", { t = older + 20, itemGUID = maceGUID, key = ns.Upgrades.Key(mace),
    link = mace, slot = 16, name = "Stone-headed Mace", ilvl = 14 }, { mapID = 1412, x = 0.45, y = 0.55 })
ns.Journey.Touch()
mock.now = firstAt + T.DAY
UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(older), "open the historical outing through the reader")
page.dayHistory:Click()
page.archive.tools:Click()
ClickDiary("manage-page")
Check(DiaryRow("kit:keep").text:find("wearing now", 1, true), "capture explains the attachment at the point of action")
ClickDiary("kit:keep")
local second = Kits.List(me)[1]
Eq(second.at, mock.now, "the later capture keeps its actual date")
Eq(second.association.ref, older, "the new capture is linked to the selected historical outing")
Check(History.View().heading:GetText():find("13 November 2026", 1, true), "the heading is the equipment observation date")
Check(Sheet("outing").words:find("10 November 2026", 1, true), "the linked outing shows its own date")
ClickSheet("slot:16")
Check(Sheet("source").words:find("wore", 1, true), "the exact retained upgrade gives the later kit an item-to-outing link")
ClickSheet("source")
Check(not History.View() and page.recap.entries[page.open].day == ns.DayStart(older), "the source link opens the original dated entry")
Press("PAD2")
Eq(Pad.Top().focus:Current().key, "source", "Back from the source restores the exact item checkpoint")
Press("PAD2")
Eq(Pad.Top().focus:Current().key, "slot:16", "Back from the checkpoint restores the originating main hand row")
ClickSheet("compare")
ClickSheet("kit:" .. first.id)
Check(Sheet("dates").words:find("12 November 2026", 1, true), "comparison identifies the earlier date")
Check(Sheet("dates").words:find("13 November 2026", 1, true), "comparison identifies the later date")
Eq(Sheet("changes").date, "Differences between these kits", "the comparison labels its changed slots")
Check(Sheet("change:16").words:find("Different item types", 1, true), "comparison notices a different item in the same slot")
Check(Sheet("change:16").words:find("Stone%-headed Mace"), "comparison shows the later item name")
Press("PAD2")
Eq(Pad.Top().focus:Current().key, "kit:" .. first.id, "comparison Back restores the chosen date")
Press("PAD2")
Eq(Pad.Top().focus:Current().key, "compare", "the date chooser returns to the selected kit")
ClickSheet("outing")
Check(not History.View(), "the linked outing reads unobstructed")
Check(DiaryRow("kit:" .. second.id), "the linked outing itself offers the exact keepsake")
Press("PAD2")
Eq(Pad.Top().focus:Current().key, "outing", "Back from the outing restores focus to the originating link")
Back()

T.Section("reopening by date and deleting one precise kit")
ns.InitDB()
UI.RefreshJourneyPage(false)
Check(Diary.OpenDay(page.recap.dates[first.day].index) and page.piece > 0,
    "date navigation can resume a chapter on a day with a kit")
Check(DiaryRow("kit:" .. first.id), "the chapter reached via the date still offers its unassociated kit")
Check(Diary.OpenDay(page.recap.dates[second.day].index), "the later capture is readable on its own date without new route data")
ClickDiary("kit:" .. second.id)
Eq(History.View().heading:GetText():find("13 November 2026", 1, true) ~= nil, true, "the saved kit reopens by date after reloading")
ClickSheet("remove")
Check(mock.AnswerPopup("accept"), "only the chosen kit is removed after confirmation")
Eq(Kits.Get(me, second.id), nil, "the selected kit was deleted")
Eq(Kits.Get(me, first.id).note, "I kept the blade after the northern watch.", "deleting the later kit preserves the earlier kit and note")
Check(not DiaryRow("kit:" .. second.id), "the deleted keepsake is absent from the dated reader")

T.Section("unavailable equipment can be kept again without replacing the old reading")
mock.pad.ui = false
mock.fire("GAME_PAD_ACTIVE_CHANGED", false)
Check(Diary.KitPages.OpenIndex(), "reopen the kit index")
ClickSheet("kit:" .. first.id)
mock.now = firstAt
mock.fire("PLAYER_LEAVING_WORLD")
ClickSheet("retry")
local retry = Kits.List(me)[1]
Check(retry.id ~= first.id and retry.at == first.at, "a same-second retry is a distinct observation")
Check(Sheet("quality").words:find("No equipment slots", 1, true), "all unavailable slots have an explicit state")
Check(History.View().heading:GetText():find("kit 2", 1, true), "same-second readings have distinct date labels")
Key("ESCAPE")
Check(History.View().heading:GetText():find("kit 1", 1, true), "keyboard Back restores the earlier observation")
Eq(Sheet("slot:16").words, "Long Ironwood Blade of the Northern Watch", "the retry leaves the earlier evidence intact")

T.Section("reading the kit from the outing of the first finale")
while History.View() do Back() end
local started = firstAt + 3 * 3600
local nextMorning = started + 13 * 3600
local route = ns.Journey.Mine()
route.sittings = ns.Sittings.Lines({ { from = started, to = started + 300 },
    { from = nextMorning, to = nextMorning + 300 }, { from = nextMorning + 3 * 3600, to = nextMorning + 3 * 3600 + 300 } })
for _, at in ipairs({ started, nextMorning, nextMorning + 3 * 3600 }) do
    route.segments[#route.segments + 1] = { kind = "stop", from = at, to = at + 300, seconds = 300,
        mapID = 1436, x = 0.4, y = 0.4, levelFrom = 10, levelTo = 10 }
end
ns.Journey.Touch()
mock.now = started
mock.fire("PLAYER_ENTERING_WORLD")
mock.inInstance, mock.instanceID, mock.instanceName = true, 36, "The Deadmines"
mock.fire("ZONE_CHANGED_NEW_AREA")
local function Win()
    mock.now = mock.now + 10
    mock.fire("ENCOUNTER_START", 2747, "Edwin VanCleef", 1, 5)
    mock.now = mock.now + 30
    mock.fire("ENCOUNTER_END", 2747, "Edwin VanCleef", 1, 5, 1)
end
mock.now = nextMorning
Win()
local kit = Kits.List(me)[1]
Check(kit.victory and kit.at == mock.now, "the live finale produced a dated kit")
mock.equipped[16] = { id = 1830, link = sword, words = bladeLine, guid = swordGUID }
mock.fire("BOSS_KILL", 2747, "Edwin VanCleef")
mock.inInstance = false
mock.fire("ZONE_CHANGED_NEW_AREA")
ns.Instances.Reset()
mock.now = nextMorning + 3 * 3600
mock.inInstance = true
mock.fire("ZONE_CHANGED_NEW_AREA")
local repeatAt = mock.now
Win()
mock.inInstance = false
mock.fire("ZONE_CHANGED_NEW_AREA")
ns.Instances.Reset()
ns.InitDB()
UI.RefreshJourneyPage(false)
local kitKey = "kit:" .. kit.id
Check(Diary.OpenOutingAt(repeatAt), "the later outing opens through the reader")
Check(not DiaryRow(kitKey), "the repeat on the same day does not claim the first victory's kit")
Check(Diary.OpenOutingAt(started), "the previous day's visit entrance opens through the reader")
Check(not DiaryRow(kitKey), "the opening outing does not claim a victory recorded the next morning")
Check(Diary.OpenOutingAt(kit.at), "the original finale outing opens through the reader")
local row = DiaryRow(kitKey)
Check(row and row.text:find("Edwin VanCleef", 1, true), "the original outing names the fight beside its kit")
-- Level estimates can slice the same dated outing at the exact result second.
local entry = page.recap.entries[page.open]
local function StageHasKit(from, to)
    local stage = setmetatable({ estimateLow = 9, from = from, to = to }, { __index = entry })
    for _, item in ipairs(Diary.KitPages.Items(page, stage)) do
        if item.key == kitKey then return true end
    end
    return false
end
Check(not StageHasKit(nextMorning, kit.at), "a level slice ending at the result does not claim it")
Check(StageHasKit(kit.at, kit.at + 60), "the level slice beginning at the result contains its kit")
mock.pad.ui = true
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
Pad.Opened(UI.JournalFrame())
Check(Pad.Top().focus:Focus(kitKey, "left"), "the controller can reach the dated victory kit on its outing")
Press("PAD1")
Check(Sheet("slot:16").words:find("Stone-headed Mace", 1, true), "the original victory still shows the pre-swap weapon")
ClickSheet("compare")
ClickSheet("kit:" .. first.id)
Check(Sheet("change:16").words:find("Different item types", 1, true), "the first victory can be compared with the manual kit")
