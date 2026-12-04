local T = ...
local Check, Eq, mock = T.Check, T.Eq, T.mock
local ns = T.Boot()
local Memories = ns.JournalMemories
local me, other = T.F.SELF.guid, T.F.STRANGER.guid
local at = os.time({ year = 2026, month = 11, day = 8, hour = 0 })
local MULGORE = 1412
local entry = { kind = "day", day = at, places = { { mapID = MULGORE } }, observed = { [MULGORE] = true },
    reached = { at = at + 36000 }, level = 10,
    stops = { { main = "questing", seconds = 300, seg = { mapID = MULGORE, guid = other } } },
    people = { { guid = other } } }

T.Section("day and place notes are separate from people, preserves a kept excerpt")
Check(Memories.SetNote(me, at, nil, "  I found the trail south. "), "write a day note without a person")
Check(Memories.SetNote(me, at, MULGORE, "The bridge made a good landmark."), "write a place note without a person")
Eq(Memories.Get(me, at, nil).note, "I found the trail south.", "day text is cleaned")
Eq(Memories.Get(me, at, MULGORE).note, "The bridge made a good landmark.", "map text is independent")
Eq(#Memories.Dates(other), 0, "another character cannot see this day")
Eq(next(ns.db.notes), nil, "standalone notes do not alter person notes")
Check(Memories.Keep(me, entry), "keep the observed day")
Check(Memories.Keep(me, entry, MULGORE), "keep the observed place")
Check(not Memories.Keep(me, entry, 1), "do not keep an unobserved place")
local kept = Memories.Get(me, at).kept
Eq(kept.maps[1], MULGORE, "keepsake remembers the place")
Eq(kept.level, 10, "keepsake remembers the observed level")
Eq(kept.activity, "questing", "keepsake remembers the observed activity")
Eq(kept.people, nil, "keepsake stores no participants")
Eq(kept.stops, nil, "keepsake stores no tracks or raw observations")
entry.stops, entry.places, entry.observed, entry.reached = nil, nil, nil, nil
ns.InitDB()
Eq(Memories.Dates(me)[1], at, "the date persists without the observations after a reload")
Eq(Memories.Get(me, at).kept.level, 10, "the excerpt persists after the observations are gone")
Eq(Memories.Get(me, at, MULGORE).kept.maps[1], MULGORE, "the place excerpt persists too")
Check(Memories.Unkeep(me, at, MULGORE), "remove a place keepsake")
Eq(Memories.Get(me, at, MULGORE).note, "The bridge made a good landmark.", "removing kept evidence leaves the note intact")
Check(Memories.SetNote(me, at, nil, ""), "delete a personal note")
Eq(Memories.Get(me, at).kept.level, 10, "deleting a note leaves the kept excerpt intact")

T.Section("read and edit the note on a day with no source route")
local originalPopup = StaticPopup_Show
StaticPopup_Show = function(...)
    local dialog = originalPopup(...)
    dialog.EditBox = {
        text = "",
        SetText = function(self, value) self.text = value end,
        GetText = function(self) return self.text end,
        SetFocus = function() end,
    }
    return dialog
end
local page = { ctx = { me = me }, mode = "plates", piece = 0 }
local function Item(key)
    for _, item in ipairs(ns.UI.YourDiary.MemoryItems(page, entry)) do
        if item.key == key then return item end
    end
end

Check(Item("day:kept:1"), "show saved map text when the original route is gone")
Check(Item("day:kept:2"), "show saved level text when the original route is gone")
Check(Item(tostring(MULGORE) .. ":note"), "place note remains reachable from the date")
Item("day:note").action()
local dialog = mock.popups[#mock.popups]
dialog.EditBox:SetText("I started out at dawn.")
Check(mock.AnswerPopup("accept"), "save the day note through the available action")
Eq(Memories.Get(me, at).note, "I started out at dawn.", "text from the actual input goes into the selected day")
Item("day:note:card").action()
Check(Item("day:note").card, "the day note can become a card")
Check(not Item(tostring(MULGORE) .. ":note").card, "promoting the day leaves the other note alone")
Item("day:note").action()
dialog = mock.popups[#mock.popups]
Eq(dialog.EditBox:GetText(), "I started out at dawn.", "editing opens with the previous words")
Check(mock.AnswerPopup("alt"), "ask to delete the note")
Check(mock.AnswerPopup("accept"), "confirm deleting the note")
Eq(Memories.Get(me, at).note, nil, "the note is deleted")
Eq(Memories.Get(me, at).card, nil, "deleting the note also clears its card presentation")
Check(Memories.Get(me, at).kept, "the kept excerpt survives deletion of the note")

T.Section("search retained places, activities, items, dates and written notes")
local noon = at + 12 * 3600
local j = ns.Journey.Begin(me, noon, 10, MULGORE)
j.segments[#j.segments + 1] = { kind = "stop", from = noon, to = noon + 3600, seconds = 3600,
    mapID = MULGORE, x = 0.4, y = 0.6, r = 20, subZone = "Red Rocks", act = { questsIn = 2 }, levelFrom = 10, levelTo = 10 }
local link = "|cff1eff00|Hitem:12345:0:0:0:0:0:0|h[Hiking Staff]|h|r"
ns.Firsts.Held(j, {})
local first = ns.Firsts.Found(j, "uncommon", { t = noon + 60, level = 10, link = link, from = "loot" }, { mapID = MULGORE })
Check(first, "the fixture found an item")
local ctx = { me = me, now = noon + 7200 }
local index = ns.JourneyDays.Build(j, ctx, { zones = {} })
local function Find(q) return Memories.Find(index, me, q) end
Eq(Find("red rocks")[1].day, at, "find a day by place name regardless of capitalisation")
Eq(Find(ns.L["questing"])[1].day, at, "find a day by observed activity")
Eq(Find("hiking staff")[1].day, at, "find a day by an item name")
Eq(Find("hiking staff")[1].at, noon + 60, "a found item points to its observation")
local dateHit = Find(ns.UI.Format.ShortDate(at, true))[1]
Eq(dateHit.day, at, "find a day by a local calendar label")
Eq(dateHit.outing, nil, "a date only result does not imply a particular outing")
local noteHit = Find("good   landmark")[1]
Eq(noteHit.note, MULGORE, "a place note can be found from a literal phrase with extra spacing")
Eq(noteHit.day, at, "notes lead to their own day")
Eq(#Memories.Find(index, other, "landmark"), 0, "the search does not borrow another character's written words")
Check(Memories.SetNote(me, at, MULGORE, "The stones marked the route."), "edit the place note")
Eq(#Find("landmark"), 0, "edited text stops matching immediately")
Eq(Find("stones marked")[1].note, MULGORE, "the edit is searchable immediately")
Check(Memories.SetNote(me, at, MULGORE, ""), "delete the place note")
Eq(#Find("stones marked"), 0, "deleted notes leave no search clue")
local datedOnly = { day = at, outings = {} }
local fallback = Memories.Find({ entries = { datedOnly }, dates = { [at] = datedOnly }, maps = {}, sittings = {} },
    me, "hiking staff")[1]
Eq(fallback.clue, "Hiking Staff", "a retained clue can still be found when only its day is known")
Eq(fallback.outing, nil, "missing outing context yields a day link")
Check(ns.Custom.Edit("find", first, { name = "Trail Staff" }), "rename the observed item")
Eq(Find("trail staff")[1].clue, "Trail Staff", "the search reads the edited card")
Eq(#Find("hiking staff"), 0, "the edited item no longer matches its old name")
first.custom = { hidden = true }
Eq(#Find("hiking staff") + #Find("trail staff"), 0, "a hidden item no longer produces a result")
Eq(#Find("something else"), 0, "unobserved terms do not produce a result")

T.Section("open a result from the date index and return to the search")
first.custom = nil
local evening = noon + 6 * 3600
local reachRedRocks = evening + 1200
j.segments[#j.segments + 1] = { kind = "stop", from = evening, to = reachRedRocks, seconds = 1200,
    mapID = 1413, x = 0.6, y = 0.5, r = 20, subZone = "The Crossroads", act = { questing = 1200 }, levelFrom = 10, levelTo = 10 }
j.segments[#j.segments + 1] = { kind = "stop", from = reachRedRocks, to = evening + 3600, seconds = 2400,
    mapID = MULGORE, x = 0.4, y = 0.6, r = 20, subZone = "Red Rocks", act = { resting = 2400 }, levelFrom = 10, levelTo = 10 }
local later = noon + T.DAY
j.segments[#j.segments + 1] = { kind = "stop", from = later, to = later + 3600, seconds = 3600,
    mapID = MULGORE, x = 0.5, y = 0.5, r = 20, subZone = "Bloodhoof", act = { resting = 3600 }, levelFrom = 10, levelTo = 10 }
j.sittings = ns.Sittings.Lines({ { from = noon, to = noon + 3600 }, { from = evening, to = evening + 3600 },
    { from = later, to = later + 3600 } })
mock.now = later + 7200
ns.Journey.Touch()
ns.UI.ShowJournal()
ns.UI.RefreshJourneyPage()
local book = ns.UI.JourneyPage()
if not book.daily then ns.UI.YourDiary.ToggleOrder() end
ns.UI.YourDiary.OpenLevel(#book.recap.entries)
local function ClickRow(field, key)
    for i, item in ipairs(book.items) do
        if item[field] == key then book.entries:Reveal(i); break end
    end
    for _, row in ipairs(book.entries.rows) do
        if row:IsShown() and row.item and row.item[field] == key then row:Click(); return true end
    end
    return false
end
local function ClickMemory(key) return ClickRow("memoryKey", key) end
local function OpenTools()
    book.dayHistory:Click()
    Check(book.archive.tools:IsShown(), "Entries exposes the diary tools")
    book.archive.tools:Click()
end
local function ManagePage()
    OpenTools()
    Check(ClickMemory("manage-page"), "History can open the current page's tools")
end
local function OutingKey(start)
    local entry, k = ns.UI.YourDiary.OutingAt(start)
    return ns.JourneyDays.OutingRef(entry.outings[k]) or start
end
local function FoundOuting(start)
    local key = OutingKey(start)
    return type(key) == "string" and "found:outing:" .. key or "found:" .. at .. ":" .. start
end
local function Search(text)
    book.historySearch:Click()
    mock.popups[#mock.popups].EditBox:SetText(text)
    Check(mock.AnswerPopup("accept"), "submit a search from the date index")
end
Eq(book.recap.entries[book.open].day, at + T.DAY, "start on the newest day")
local matched = Memories.Find(book.recap, me, "red rocks")
Eq(#matched, 2, "both outings on one day can match a place")
Eq(matched[1].outing, evening, "same-day outings are distinguished in reverse reading order")
Eq(matched[2].outing, noon, "the earlier outing remains a separate result")
OpenTools()
Check(book.readHistory and book.historySearch:IsShown(), "the diary tools expose the memory search")
Search("hiking staff")
Check(ClickMemory("manage-page"), "the page tools remain available during search")
Check(book.readHistory.manage, "the page tools use a separate view")
book.dayHistory:Click()
Eq(book.memorySearch.query, "hiking staff", "returning from the page tools keeps the query")
Check(ClickMemory(FoundOuting(noon)), "the rendered item result can be clicked")
Eq(book.recap.entries[book.open].day, at, "the result opens the day when the staff was found")
Eq(book.recap.entries[book.open].outings[book.piece].from, noon, "the result opens the matching outing on that day")
Check(ClickRow("chapterKey", "related-back"), "return through the reader's Back action")
Check(book.readHistory, "Back reopens the date index")
Eq(book.memorySearch.query, "hiking staff", "Back retains the active query")
Eq(book.recap.entries[book.open].day, at + T.DAY, "Back restores the day that invoked the index")
Check(ns.Custom.Hide(first), "hide the card while its result is still on the index")
Check(ClickMemory(FoundOuting(noon)), "click the result before the next redraw")
Check(book.readHistory, "a stale result does not leave the index")
Eq(#book.memorySearch.results, 0, "refresh removes the hidden card's result")
Check(Memories.SetNote(me, at, nil, "I found hazelnuts by the river."), "write a day note for another date")
ns.UI.RefreshJourneyPage(false)
Search("hazelnuts")
Check(ClickMemory("found:" .. at .. ":note:0"), "the rendered day note result can be clicked")
Eq(book.recap.entries[book.open].day, at, "the note result opens the note's own date")
Eq(book.piece, 0, "day notes open the date overview")
Check(ClickRow("chapterKey", "related-back"), "the note page also returns to search results")

Search("red rocks")
local redRocks = FoundOuting(noon)
Check(ClickMemory(redRocks), "open an outing before starting a second search")
OpenTools()
Search("hazelnuts")
Check(ClickMemory("found:" .. at .. ":note:0"), "open a result from the second search")
Check(ClickRow("chapterKey", "related-back"), "return to the second search")
Eq(book.memorySearch.query, "hazelnuts", "the latest search is restored first")
book.dayHistory:Click()
book.archive.back:Click()
Check(ClickRow("chapterKey", "related-back"), "return to the first search from its outing")
Eq(book.memorySearch.query, "red rocks", "the earlier search is restored with its owner")

local Pad = ns.UI.Pad
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
Pad.Opened(ns.UI.JournalFrame())
local scope = Pad.Scope("yourdiary")
local catcher = Pad.Catcher(ns.UI.JournalFrame())
local function Press(key)
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end
Check(scope.focus:Focus("history-search", "left"), "the fixed search link is controller-reachable")
local focusKey = "memory:" .. redRocks
Check(scope.focus:Focus(focusKey, "left"), "the result is controller-reachable")
Press("PAD1")
Check(not book.readHistory, "controller A opens the outing")
Press("PAD2")
Check(book.readHistory, "one controller Back returns to search")
Eq(scope.focus:Current().key, focusKey, "controller Back restores focus to the result")

Check(ClickMemory("clear"), "the rendered clear-search action can be clicked")
Eq(book.memorySearch, nil, "the search results can be cleared")

T.Section("Find a memory can browse, search and reopen exact personal marks")
do
    local currentTime = mock.now
    mock.now, mock.mapID, mock.subZone = later + 120, MULGORE, "Bloodhoof Bridge"
    SlashCmdList.ADVENTURERSDIARY("mark photo")
    SlashCmdList.ADVENTURERSDIARY("mark")
    local marked = Memories.EncounterNotes(me, mock.now, mock.now + 1)
    Check(marked[1] and marked[2], "two quick marks can share a time and place")
    Check(Memories.SetEncounterNote(me, marked[2], "Wildflowers grew by the river."), "caption only the second mark")
    mock.now, mock.subZone = currentTime, nil
    ns.UI.RefreshJourneyPage(false)

    book.historySearch:Click()
    local popup = mock.popups[#mock.popups]
    Eq(StaticPopupDialogs[popup.which].button3, ns.L["Personal marks"], "Find a memory offers personal marks before typing")
    Check(mock.AnswerPopup("alt"), "open the marks filter without a query")
    local found = book.memorySearch and book.memorySearch.results or {}
    Eq(#found, 2, "the filter lists both personal marks independently, including the blank one")
    local markKey = "found:mark:" .. marked[1].ref
    local focusKey = "memory:" .. markKey
    local label
    for _, row in ipairs(book.items) do
        if row.memoryKey == markKey then label = row.text end
    end
    Check(label and label:find(ns.UI.Format.Clock(marked[1].at), 1, true), "the blank mark shows its saved time")
    Check(label and label:find("Bloodhoof Bridge", 1, true), "the blank mark shows its saved place")
    Check(label and label:find("Photo mark", 1, true), "the photo shortcut is recognisable among personal marks")
    if scope.focus:Focus(focusKey, "left") then
        Press("PAD1")
        Check(not book.readHistory, "controller A opens the marked outing")
        Eq(scope.focus:Current().key, "encounter:" .. marked[1].ref, "controller focus moves to the exact mark")
        local editorKey = "encounter-note-action:" .. marked[1].ref
        Check(ClickRow("chapterKey", editorKey), "the exact mark offers its note action")
        Eq(mock.popups[#mock.popups].EditBox:GetText(), "", "the second mark's words are absent from the blank mark's editor")
        Press("PAD2")
        Check(book.readHistory, "controller Back returns to personal marks")
        Eq(scope.focus:Current().key, focusKey, "Back restores focus to the exact result")
    else
        Check(false, "the exact result is reachable by controller")
    end

    if book.memorySearch then
        Search("wildflowers grew")
        Eq(#book.memorySearch.results, 1, "the filter searches the later caption")
        Check(ClickMemory("found:mark:" .. marked[2].ref), "the caption opens the second mark")
        Check(ClickRow("chapterKey", "related-back"), "Back returns to the filtered query")
        Eq(book.memorySearch.query, "wildflowers grew", "Back preserves the filtered query")
        Check(book.memorySearch.marksOnly, "Back preserves the personal marks filter")
        Check(ClickMemory("mark-filter"), "switch to all memories from the results")
        Check(not book.memorySearch.marksOnly, "the personal marks filter is off")
        Eq(book.memorySearch.query, "wildflowers grew", "switching the filter keeps the query")
        Check(ClickMemory("mark-filter"), "switch back to personal marks from the results")
        Check(ClickMemory("clear"), "clear the marks search")
        Check(book.memorySearch.marksOnly and not book.memorySearch.query, "clearing text keeps the selected filter")
        Eq(#book.memorySearch.results, 2, "clearing text returns both marks")
        Check(ClickMemory("mark-filter"), "leave personal marks with no query")
        Eq(book.memorySearch, nil, "leaving the blank filtered search restores the date index")
    end
    Check(Memories.RemoveMoment(me, Memories.GetEncounterNote(me, marked[1].ref)), "remove the first fixture mark")
    Check(Memories.RemoveMoment(me, Memories.GetEncounterNote(me, marked[2].ref)), "remove the second fixture mark")
end

T.Section("saved named places read through ordinary diary search and personal marks")
do
    local atPlace = mock.now
    Check(not ClickMemory("places-filter"), "the date index has no separate places view")
    Check(Memories.MarkMoment(), "create the base of an older authored place fixture")
    local marks = Memories.EncounterNotes(me, atPlace, atPlace + 1)
    local mark = marks[#marks]
    mark.placeName, mark.placeID = "Willow Rest", "loc.215.red-rocks"
    Check(Memories.SetEncounterNote(me, mark, "I stayed until the river darkened."), "retain the original place note")
    ns.UI.RefreshJourneyPage(false)
    Search("Willow Rest")
    Eq(#book.memorySearch.results, 1, "normal memory search finds the saved name")
    Check(not ClickMemory("places-filter"), "search results have no separate places filter")
    Check(ClickMemory("mark-filter"), "open the existing personal marks filter")
    Check(book.memorySearch.marksOnly, "ordinary personal marks remain filterable")
    Eq(#book.memorySearch.results, 1, "the former place is an ordinary authored mark")
    local resultKey = "memory:found:mark:" .. mark.ref
    Check(scope.focus:Focus(resultKey, "left"), "the named mark is controller-reachable")
    Press("PAD1")
    Check(not book.readHistory, "controller A opens its dated entry")
    Eq(scope.focus:Current().key, "encounter:" .. mark.ref, "the mark retains its exact reading anchor")
    local anchor
    for _, row in ipairs(book.items) do if row.readKey == "encounter:" .. mark.ref then anchor = row.text end end
    Check(anchor and anchor:find("Willow Rest", 1, true), "the dated entry shows the saved place name")
    Check(scope.focus:Focus("encounter-place-rename:" .. mark.ref, "left"), "the saved place can be renamed")
    Press("PAD1")
    local rename = mock.popups[#mock.popups].EditBox
    Eq(rename:GetText(), "Willow Rest", "rename opens with the saved name")
    rename:SetText("Willow Bank")
    mock.now = mock.now + 1
    Check(mock.AnswerPopup("accept"), "save the revised place name")
    Eq(Memories.GetEncounterNote(me, mark.ref).writtenAt, atPlace, "renaming keeps the annotation's save time")
    Check(ClickRow("chapterKey", "related-back"), "return to ordinary personal marks")
    Check(book.memorySearch and book.memorySearch.marksOnly, "Back restores the personal marks filter")
    Search("river darkened")
    Eq(#book.memorySearch.results, 1, "the original note remains searchable")
    Eq(book.memorySearch.results[1].place, "Willow Bank", "the mark keeps its note and updated title")
    Check(ClickMemory("clear"), "clear the ordinary marks search")
    Check(ClickMemory("mark-filter"), "return to the date index")
    Check(Memories.RemoveMoment(me, Memories.GetEncounterNote(me, mark.ref)), "remove the fixture mark")
end

T.Section("a gear result opens the item story directly from History")
do
    local Upgrades = ns.Upgrades
    local oldWeapon = "|cff1eff00|Hitem:12347:0:0:0:0:0:0|h[Travelling Sceptre]|h|r"
    local receivedAt, tradeID = noon + 90, "copperwood-prior-trade"
    ns.Characters.Observe(other, T.F.STRANGER)
    local trade = ns.Interactions.Add(other, "trade", { time = receivedAt, session = false,
        where = { mapID = MULGORE }, context = { tradeId = tradeID, received = { { link = oldWeapon, count = 1 } } } })
    local gift = ns.Journey.Append(j, "upgrades", { t = receivedAt + 1, found = receivedAt, level = 23, from = "trade",
        guid = other, tradeId = tradeID, itemGUID = "Item-1-0-101", link = oldWeapon, key = Upgrades.Key(oldWeapon),
        slot = 16, quality = 2 }, { mapID = MULGORE })
    local weapon = "|cff1eff00|Hitem:12346:0:0:0:0:0:0|h[Copperwood Staff]|h|r"
    local upgrade = ns.Journey.Append(j, "upgrades", { t = noon + 120, level = 24, from = "vendor",
        link = weapon, key = Upgrades.Key(weapon), slot = 16, quality = 2,
        was = { link = oldWeapon, gift = gift.itemGUID } }, { mapID = MULGORE })
    Eq(Upgrades.Provenance(j, upgrade), nil, "the staff relies on its older first-wear story")
    Eq(Upgrades.TradeStory(j, upgrade, true).trade, trade, "the previous weapon has a verified trade to link back to")
    local equipped, location, item = mock.equipped[16], ItemLocation, C_Item
    mock.equipped[16] = { link = weapon, itemGUID = "Item-1-0-102" }
    _G.ItemLocation = { CreateFromEquipmentSlot = function(_, slot) return { slot = slot } end }
    _G.C_Item = setmetatable({
        GetItemGUID = function(loc)
            local worn = mock.equipped[loc.slot]
            return worn and worn.itemGUID
        end,
        DoesItemExist = function(loc) return mock.equipped[loc.slot] ~= nil end,
    }, { __index = item })

    Upgrades.Story.Open({ upgrade })
    local view = Upgrades.Story.View()
    Eq(view.title:GetText(), "Travelling Sceptre", "the regular replacement story still leads with the gift")
    view.back:Click()

    Search("copperwood staff")
    local key
    for _, row in ipairs(book.items) do
        if row.memoryKey and row.text:find("Copperwood Staff", 1, true) then
            key = row.memoryKey
            Check(row.text:find("Item story", 1, true), "the result tells the reader what it opens")
            break
        end
    end
    Check(key, "History finds the staff that did not get its own plate")
    local previousDay = book.recap.entries[book.open].day
    Check(ClickMemory(key), "open the staff's item story with the mouse")
    Check(view:IsShown(), "the result opens the existing item story")
    Eq(view.title:GetText(), "Copperwood Staff", "the opened story is about the searched item")
    Check(book.readHistory, "the search stays open underneath the sheet")
    Eq(book.recap.entries[book.open].day, previousDay, "the current date is unchanged")
    Eq(view.copy:GetText(), "Link equipped copy", "the equipped-copy action is available straight from search")
    view.back:Click()
    Check(not view:IsShown(), "putting the item story away reveals the search")

    mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
    Check(scope.focus:Focus("memory:" .. key, "left"), "the gear result is controller-reachable")
    Press("PAD1")
    Check(view:IsShown(), "controller A opens the item story")
    Check(Pad.Top().focus:Focus("copy", "story"), "the controller reaches the equipped-copy action")
    Press("PAD2")
    Check(not view:IsShown() and book.readHistory, "controller Back returns to the active search")
    Eq(book.memorySearch.query, "copperwood staff", "closing the story retains the search")
    Eq(scope.focus:Current().key, "memory:" .. key, "controller Back restores focus to the gear result")

    mock.equipped[16], _G.ItemLocation, _G.C_Item = equipped, location, item
    for i = #j.upgrades, 1, -1 do
        if j.upgrades[i] == upgrade or j.upgrades[i] == gift then table.remove(j.upgrades, i) end
    end
    ns.Interactions.Remove(other, trade)
    ns.Journey.Touch()
    Check(ClickMemory("clear"), "clear this search before reading another memory")
end

T.Section("the writing field keeps the date and outing chosen when it was opened")
Check(ClickMemory("write-today"), "the date index offers to write about the current day")
dialog = mock.popups[#mock.popups]
dialog.EditBox:SetText("Today I saw a swift fox.")
Check(mock.AnswerPopup("accept"), "save a current note while an older date is in the book")
Eq(Memories.Get(me, at + T.DAY).note, "Today I saw a swift fox.", "write today uses the current date")
Eq(Memories.Get(me, at).note, "I found hazelnuts by the river.", "today's note did not change the old words")
local Diary = ns.UI.YourDiary
Check(Diary.OpenOutingAt(noon), "open the outing to annotate")
Check(not ClickMemory("outing:" .. noon .. ":note"), "an unwritten note has no prompt in the reader")
ManagePage()
Check(ClickMemory("outing:" .. noon .. ":note"), "the outing has its own note action")
dialog = mock.popups[#mock.popups]
Check(dialog.args[1]:find(ns.UI.Format.Clock(noon), 1, true), "the writing field identifies the selected outing")
dialog.EditBox:SetText("Remember the hawthorn hedge.")
Check(Diary.OpenOutingAt(later), "play can move to a different outing while the field stays open")
Check(mock.AnswerPopup("accept"), "save the original outing's note")
Eq(Memories.GetOuting(me, at, noon).note, "Remember the hawthorn hedge.", "the old outing keeps its margin line")
Eq(Memories.GetOuting(me, at + T.DAY, later), nil, "the new outing did not take the old margin line")
Check(Diary.OpenOutingAt(noon), "reopen the annotated chapter")
local noteKey = "outing:" .. noon .. ":note"
local note
for _, item in ipairs(book.items) do
    if item.memoryKey == noteKey then note = item; break end
end
Check(note, "the reader shows the authored note")
Eq(note.text, "Remember the hawthorn hedge.\nNote dated " .. ns.UI.Format.DayMonth(mock.now, book.now),
    "the reader preserves the author's words with their own later date")
Check(not Diary.Opens(note), "the note reads as plain text")

Diary.OpenLevel(book.recap.dates[at].index)
Diary.OpenFull(MULGORE, book.open)
ManagePage()
Check(ClickMemory(MULGORE .. ":next-note"), "a place offers a note for next time")
mock.popups[#mock.popups].EditBox:SetText("Bring more lantern oil.")
Check(mock.AnswerPopup("accept"), "leave one line for next time")
local earlier, intention = Memories.PreviousNextNote(me, at + T.DAY, MULGORE)
Eq(earlier, at, "the next-time note belongs to its source date")
Eq(intention, "Bring more lantern oil.", "the same place can find the retained intention")
Eq(Memories.PreviousNextNote(other, at + T.DAY, MULGORE), nil, "another character has no access to the intention")
Eq(Memories.Find(book.recap, me, "lantern oil")[1].nextNote, MULGORE, "the written intention is searchable")

T.Section("places and people use the same returnable earlier-pages inset")
Diary.OpenLevel(book.recap.dates[at + T.DAY].index)
Diary.OpenFull(MULGORE, book.open)
ManagePage()
Check(ClickMemory(MULGORE .. ":earlier-note"), "a later visit offers the previous intention on demand")
Eq(mock.popups[#mock.popups].EditBox:GetText(), "Bring more lantern oil.", "reopening uses the earlier note verbatim")
Check(mock.AnswerPopup("accept"), "close the field without changing its words")
book.dayHistory:Click()
book.dayHistory:Click()
book.archive.back:Click()
Check(ClickRow("chapterKey", "place-history"), "the map has a link to its earlier pages")
local History = Diary.MemoryHistory
local inset = History.View()
Check(inset and inset:IsShown(), "the place opens the reusable inset")
Check(#inset.rows.data >= 2, "both earlier outings at this place remain visible")
local quick = Diary.EarlierPlace()
Eq(quick and quick.at, reachRedRocks, "the short map link points to the actual observed arrival")
local namedHistory = History.Place(MULGORE, at + T.DAY, "Red Rocks")
Eq(namedHistory.rows[#namedHistory.rows].at, reachRedRocks, "the named place also keeps its actual observation time")
Check(Pad.Top().focus:Focus("place:" .. OutingKey(evening), "pages"), "the earlier outing that reached this place later is reachable")
Press("PAD1")
local destinations = book.recap.entries[book.open]
Eq(destinations.outings[book.piece].from, evening, "the earlier place link opens its observed outing")
local readingLaterPlace
for i, row in ipairs(book.items) do
    if row.readAt == reachRedRocks then readingLaterPlace = book.entries:RowOf(i); break end
end
Check(readingLaterPlace, "the later visit's passage is brought into view instead of the outing's opening place")
Press("PAD2")
Check(History.View() == inset and book.mode == "full", "the later visit returns to the source map and history")
Check(Pad.Top().focus:Focus("place:" .. OutingKey(noon), "pages"), "a controller can reach the first earlier page")
Press("PAD1")
Eq(book.recap.entries[book.open].outings[book.piece].from, noon, "the place link reads that exact outing")
Check(not History.View(), "the earlier page is readable without the inset covering it")
Press("PAD2")
Check(History.View() == inset and book.mode == "full", "Back returns to the source map and the earlier-pages inset")
Eq(Pad.Top().focus:Current().key, "place:" .. OutingKey(noon), "Back restores the exact inset link's focus")
Press("PAD2")
Check(not History.View() and book.mode == "full", "Back again closes only the inset")

local friend = T.F.FRIEND.guid
ns.Characters.Observe(friend, { first = "Linden", surname = "Riverbank" })
ns.Diary.Add(friend, { source = "test" })
ns.Interactions.Add(friend, "trade", { time = noon + 90 })
ns.Interactions.Add(friend, ns.Duels.KIND, { time = evening + 90, context = { won = 1, last = "won" } })
ns.Interactions.Add(friend, "pvp_death", { time = later + 90, context = { probable = true } })
Check(History.Open(function() return History.Person(friend, later) end), "a retained confirmed trade supplies an earlier person page")
Eq(History.View(), inset, "the person reuses the place inset")
Eq(inset.heading:GetText(), "Linden Riverbank", "the person's full name identifies the inset")
Eq(#inset.rows.data, 2, "the inset lists the exact trade and duel as separate outings")
Check(inset.rows.data[2].words:find("Won a duel", 1, true), "the duel retains its actual result")
local named = Memories.Find(book.recap, me, "riverbank")
Eq(#named, 2, "the probable PvP death does not identify a confirmed opponent in search")
Eq(named[1].outing, evening, "the observed duel makes its exact name searchable")
ns.Diary.Remove(friend, "purge")
Check(not History.View(), "erasing the identity closes its open inset")
Eq(#Memories.Find(book.recap, me, "riverbank"), 0, "the erased name also leaves the index")

Diary.OpenLevel(book.recap.dates[at + T.DAY].index)
OpenTools()
Search("hazelnuts")

Check(ClickMemory("clear"), "clear the query to reopen the current-note shortcut")
Check(ClickMemory("write-today"), "open a draft immediately before erasure")
mock.popups[#mock.popups].EditBox:SetText("A stale draft must never come back.")
ns.WipeData()
Check(mock.AnswerPopup("accept"), "the native field might still report Save after erasure")
ns.UI.RefreshJourneyPage(false)
Eq(#Memories.Dates(me), 0, "delete everything also removes standalone memories")
Eq(book.memorySearch, nil, "erasing the diary also clears the active search")
ns.UI.ShowJournal(nil, "journey")
Pad.Opened(ns.UI.JournalFrame())
Check(book.state ~= "entries", "the wiped diary has an empty reading state (" .. tostring(book.state) .. ")")
Check(book.empty:IsShown(), "the empty-page controls are enabled")
Check(book.empty.write:IsVisible(), "a blank diary still offers to write today")
local emptyScope = Pad.Top()
Check(emptyScope.key == "journeyEmpty" and emptyScope.focus:Focus("write-today", "empty"),
    "the blank-diary shortcut is reachable with the controller")
Press("PAD1")
mock.popups[#mock.popups].EditBox:SetText("This is my first line.")
Check(mock.AnswerPopup("accept"), "save a note without any route or other people")
Eq(Memories.Get(me, at + T.DAY).note, "This is my first line.", "the independent note becomes the first diary page")
ns.WipeData()
T.Section("preserve an outing excerpt and an authored note independently of the route")
local start, another = noon, noon + 6 * 3600
local journal = ns.Journey.Begin(me, start, 10, MULGORE)
journal.segments = {
    { kind = "stop", from = start, to = start + 3600, seconds = 3600, mapID = MULGORE,
        x = 0.4, y = 0.6, r = 20, act = { questsIn = 2 } },
    { kind = "stop", from = another, to = another + 3600, seconds = 3600, mapID = 1411,
        x = 0.4, y = 0.6, r = 20, act = { resting = 3600 } },
}
journal.sittings = ns.Sittings.Lines({ { from = start, to = start + 3600 }, { from = another, to = another + 3600 } })
journal.levels[11] = { at = start + 300, mapID = MULGORE }
journal.finales = { { t = start + 305, mapID = MULGORE, title = "The Water Trail" } }
local keepContext = { me = me, now = another + 7200 }
local keptIndex = ns.JourneyDays.Build(journal, keepContext, { zones = {} })
local keptDay = ns.JourneyDays.Prepare(keptIndex, keptIndex.dates[at], journal, keepContext)
Eq(Memories.OutingRef(keptDay, 1), start, "the excerpt uses the outing's route anchor")
Check(not Memories.KeepOuting(other, keptDay, 1), "another owner cannot preserve this outing")
Eq(#Memories.Find(keptIndex, other, "mulgore"), 0, "another owner cannot search this reading index")
local keptPage = { mode = "plates", piece = 1, ctx = keepContext, recap = keptIndex }
ns.Journey.Touch()
ns.UI.RefreshJourneyPage(false)
Check(ns.UI.YourDiary.OpenOutingAt(start), "open the first outing through the reader")
local actionKey = "outing:" .. start .. ":keep"
ManagePage()
Check(scope.focus:Focus("memory:" .. actionKey, "left"), "the outing's keep action is controller-reachable")
Press("PAD1")
local keptOuting = Memories.GetOuting(me, at, start).kept
Eq(#keptOuting.maps, 1, "the excerpt leaves the other outing's place out")
Eq(keptOuting.maps[1], MULGORE, "the excerpt keeps the observed place")
Eq(keptOuting.level, 11, "the excerpt keeps the level from this outing")
Eq(keptOuting.activity, "questing", "the excerpt keeps this outing's activity")
Eq(keptOuting.stops, nil, "the excerpt omits raw geography")
Eq(keptOuting.people, nil, "the excerpt omits participant identities")
Eq(keptOuting.facts[1].title, "The Water Trail", "the excerpt retains a confirmed public quest title")
Eq(Memories.GetOuting(me, at, another), nil, "the other outing remains separate")
Check(Memories.SetOutingNote(me, at, start, "Met a squirrel near the tree."), "write a literal outing note")
Eq(Memories.GetOuting(me, at, start).writtenAt, mock.now, "the note preserves its writing time")
ns.UI.RefreshJourneyPage(false)
local cardKey = "outing:" .. start .. ":note:card"
Check(ClickMemory(cardKey), "the chapter's tools offer to keep the outing note as a card")
Check(Memories.GetOuting(me, at, start).card, "keeping the note as a card changes its presentation")
Check(ns.UI.YourDiary.OpenOutingAt(start), "reopen the outing to read its card")
local writtenCard
for i, item in ipairs(book.items) do
    if item.memoryKey == "outing:" .. start .. ":note" then
        book.entries:Reveal(i)
        writtenCard = book.entries:RowOf(i)
        break
    end
end
Check(writtenCard and writtenCard.noteCard:IsShown() and writtenCard.item.text:find("Met a squirrel", 1, true),
    "the reading chapter renders the card with the authored text")
ManagePage()
Check(ClickMemory(cardKey), "the same tool returns the outing card to a note")
Check(not Memories.GetOuting(me, at, start).card, "returning to a note keeps the same record")

T.Section("later note wording has its own date beside the earlier entry")
do
    local current = mock.now
    local function ReadNote(key)
        for _, item in ipairs(ns.UI.YourDiary.MemoryItems(keptPage, keptDay)) do
            if item.key == key then return item.text end
        end
    end
    mock.now = start + 60
    Check(Memories.SetOutingNote(me, at, start, "On the road."), "write new wording on the event date")
    Eq(ReadNote("outing:" .. start .. ":note"), "On the road.", "a same-day note needs no date label")
    mock.now = start + 2 * T.DAY
    local dated = "\nNote dated " .. ns.UI.Format.DayMonth(mock.now, keepContext.now)
    Check(Memories.SetOutingNote(me, at, start, "Met a squirrel near the tree."), "revise the outing note later")
    Eq(ReadNote("outing:" .. start .. ":note"), "Met a squirrel near the tree." .. dated,
        "the note shows the date of the displayed wording")
    local item = "Item-1-0-53"
    Check(Memories.SetItemNote(me, item, at, "I still carry it."), "write a later item note")
    Check(Memories.SetNote(me, at, nil, "I still take that road."), "write a later day note")
    Check(Memories.SetNote(me, at, MULGORE, "I visited it again."), "write a later place note")
    keptPage.piece = 0
    Eq(ReadNote("item:" .. item .. ":note"), "Item note\nI still carry it." .. dated, "the item note shows its own date")
    Eq(ReadNote("day:note"), "I still take that road." .. dated, "the day note shows its own date")
    local placeKey = tostring(MULGORE) .. ":note"
    Eq(ReadNote(placeKey):sub(-#dated), dated, "the place note shows its own date alongside the place")
    Memories.Get(me, at, MULGORE).writtenAt = nil
    Check(not ReadNote(placeKey):find(dated, 1, true), "a legacy note does not acquire an invented date")
    Check(Memories.SetNote(me, at, nil, ""), "remove the fixture's day note")
    Eq(Memories.Get(me, at), nil, "deleting the day note leaves no timestamp-only memory")
    Memories.SetNote(me, at, MULGORE, "")
    Memories.SetItemNote(me, item, at, "")
    keptPage.piece = 1
    mock.now = current
end

local segments, sittings, levels = journal.segments, journal.sittings, journal.levels
journal.segments, journal.sittings, journal.levels = {}, nil, {}
journal.finales = nil
ns.InitDB()
local excerpts = ns.JourneyDays.Build(journal, keepContext, { zones = {} })
Eq(#excerpts.entries, 1, "the day remains readable after its source route is gone")
Eq(#excerpts.entries[1].outings, 0, "an excerpt does not reconstitute a route")
Eq(Memories.Find(excerpts, me, "mulgore")[1].keptOuting, start, "find preserved place text on the anchor's day")
Eq(Memories.Find(excerpts, me, "squirrel")[1].outingNote, start, "find a note after its source route is gone")
Eq(Memories.Find(excerpts, me, "the water trail")[1].keptOuting, start, "find a confirmed completion after its source is gone")
Eq(#Memories.Find(excerpts, me, "durotar"), 0, "unrelated route details were never copied")
Eq(#Memories.Find(keptIndex, me, "mulgore"), 0, "the prior login view cannot leak stale results")
keptPage.piece, keptPage.recap = 0, excerpts
Eq(ns.UI.YourDiary.OutingKeepsakeItems(keptPage, excerpts.entries[1])[1].key, "outing:" .. start .. ":heading",
    "the date overview can display an excerpt after source loss")

ns.UI.RefreshJourneyPage(false)
ns.UI.YourDiary.OpenLevel(book.recap.dates[at].index)
OpenTools()
local function CheckSavedResult(query, kind, label, target)
    Search(query)
    local key = "found:" .. at .. ":" .. kind .. ":" .. start
    local result
    for _, row in ipairs(book.items) do if row.memoryKey == key then result = row; break end end
    Check(result and result.text:find(label, 1, true), "the result identifies the saved writing")
    Check(ClickMemory(key), "the result can be opened without a route")
    Eq(book.piece, 0, "the result opens the saved date overview")
    local visible
    for i, item in ipairs(book.items) do
        if item.memoryKey == target then visible = book.entries:RowOf(i); break end
    end
    Check(visible, "the saved writing is visible after following the result")
    Check(ClickRow("chapterKey", "related-back"), "Back returns to the saved result's search")
    Eq(book.memorySearch.query, query, "Back restores the original query")
end
CheckSavedResult("squirrel", "outing-note", "Outing note at", "outing:" .. start .. ":note")
CheckSavedResult("the water trail", "kept-outing", "Kept excerpt from", "outing:" .. start .. ":heading")
StaticPopup_Show = originalPopup

Check(Memories.UnkeepOuting(me, at, start), "remove the excerpt independently")
Eq(Memories.GetOuting(me, at, start).note, "Met a squirrel near the tree.", "removing an excerpt leaves the note")
journal.segments, journal.sittings, journal.levels = segments, sittings, levels
local staleIndex = ns.JourneyDays.Build(journal, keepContext, { zones = {} })
local staleDay = ns.JourneyDays.Prepare(staleIndex, staleIndex.dates[at], journal, keepContext)
keptPage.piece, keptPage.recap = 1, staleIndex
local keepAction
for _, item in ipairs(ns.UI.YourDiary.OutingKeepsakeItems(keptPage, staleDay)) do
    if item.key == actionKey then keepAction = item.action end
end
Check(keepAction, "the current reader can offer an excerpt before a wipe")
ns.WipeData()
Eq(#Memories.Dates(me), 0, "whole-book deletion removes all outing notes")
Eq(#Memories.Find(excerpts, me, "squirrel"), 0, "the stale index cannot return erased text")
Check(not Memories.KeepOuting(me, staleDay, 1), "the prior whole-book revision cannot restore a wiped excerpt")
Check(not Memories.Keep(me, staleDay), "the prior whole-book revision cannot restore a wiped day")
keepAction()
Eq(#Memories.Dates(me), 0, "a stale keep action cannot recreate the wiped excerpt")
