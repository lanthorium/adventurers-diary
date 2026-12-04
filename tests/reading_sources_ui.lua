local T = ...
local ns = T.Boot()
local mock, Check, Eq = T.mock, T.Check, T.Eq
local Diary, Pad = ns.UI.YourDiary, ns.UI.Pad
local me, map = ns.ownGUID, 1429
local from = ns.DayStart(mock.now) + 36000
local road = ns.Journey.Begin(me, from, 12, map)
road.segments = { { kind = "stop", from = from, to = from + 600, seconds = 600, mapID = map,
    subZone = "Goldshire", x = 0.4, y = 0.5, levelFrom = 12, levelTo = 12 } }
road.sittings = ns.Sittings.Lines({ { from = from, to = from + 600,
    id = ns.NewJourneyID(), entryID = ns.NewJourneyID() } })
mock.now = from + 6
ns.Journey.Touch()
ns.UI.ShowJournal(nil, "journey")
Check(Diary.OpenOutingAt(from), "open the retained outing")
local page = ns.UI.JourneyPage()
page.dateTab:Click()
Check(page.archive.sources and page.archive.sources:IsShown(), "the date archive offers the source collection")
if not page.archive.sources then return end

local Sources, History = ns.ReadingSources, Diary.MemoryHistory
local book, where = {}, { mapID = map, zone = "Elwynn Forest", subZone = "Goldshire" }
local function Observe(p, text, terminal)
    return Sources.CapturePage(book, { title = "The folded letter", page = p, text = text,
        terminal = terminal, locale = "enUS", where = where, creator = "Archivist Moss" })
end
Observe(1, "Opening words | with a literal bar.")
mock.now = from + 9
Observe(3, "The end.", true)

local function Row(key)
    local view = History.View()
    for i, row in ipairs(view and view.rows.data or {}) do
        if row.key == key then
            view.rows:Reveal(i)
            return view.rows:RowOf(i), i
        end
    end
end
local function Has(words)
    for _, row in ipairs(History.View().rows.data) do
        if row.words:find(words, 1, true) or row.date:find(words, 1, true) then return true end
    end
end
local function Press(key)
    local catcher = Pad.Catcher(ns.UI.JournalFrame())
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end
local function FindPage(key)
    for i, item in ipairs(page.items) do
        if item.chapterKey == key then return item, i end
    end
end

local originalPopup = StaticPopup_Show
StaticPopup_Show = function(...)
    local dialog = originalPopup(...)
    dialog.EditBox = {
        SetMultiLine = function() end,
        SetText = function(self, text) self.text = text end,
        SetFocus = function() end,
        HighlightText = function(self) self.selected = true end,
    }
    return dialog
end

T.Section("Archive search and exact source reading")
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
Pad.Opened(ns.UI.JournalFrame())
local focus = Pad.Scope("yourdiary").focus
Check(focus:Focus("archive-sources", "archiveFooter"), "the controller finds sources in the calendar")
Press("PAD1")
local archiveView = History.View()
Check(archiveView ~= nil and archiveView.search:IsShown(), "archive source search opens within history")
if not archiveView then return end
local function Search(text)
    archiveView.search:SetText(text)
    archiveView.search:GetScript("OnTextChanged")(archiveView.search)
end
Search("Opening words")
local first = Sources.Search(me, "Opening words")[1]
local result = Row("source:" .. first.group)
Check(result ~= nil, "full-text search points to the exact acquired page")
if not result then return end
result:Click()
Check(Has("Opening words || with a literal bar."), "captured text is rendered literally")
Check(Has("Missing page 2"), "the unread page is an honest gap")
Check(Has("Written by Archivist Moss"), "the native letter's creator stays with the source")
Check(not Has("The end."), "another page does not appear in the exact reading")
Row("source-copy"):Click()
local copied = mock.popups[#mock.popups]
Check(copied.EditBox.selected, "source Copy uses the existing History edit box")
Eq(copied.EditBox.text, "Opening words | with a literal bar.", "source Copy selects only the current acquired page")
Press("PAD2")
Eq(copied.EditBox.text, "", "leaving the selected source clears its Copy")
Check(History.View() == archiveView and archiveView.search:GetText() == "Opening words",
    "Back restores the source results and query")
Press("PAD2")
Check(page.archive.left:IsShown(), "Back leaves the archive date open")
Eq(focus:Current().key, "archive-sources", "Back restores the controller to the archive action")

T.Section("A deliberately saved conversation can be reopened in the Archive")
local testimony = "I mended the sluice at dusk."
_G.C_GossipInfo = { GetText = function() return testimony end }
_G.GossipFrame = CreateFrame("Frame")
_G.GossipFrame.GreetingPanel = { ScrollBox = {
    FindElementData = function(_, index) if index == 1 then return { text = testimony } end end,
} }
mock.SetUnit("npc", { guid = "Creature-0-0-0-0-90127-00000001", name = { "Sluice Keeper" }, isPlayer = false })
GossipFrame:Show()
mock.fire("GOSSIP_SHOW")
mock.RunTimers()
Eq(#Sources.Search(me, "sluice"), 0, "opening a conversation leaves the archive unchanged")
SlashCmdList.ADVENTURERSDIARY("dialogue")
mock.fire("GOSSIP_CLOSED")
GossipFrame:Hide()
page.archive.sources:Click()
Search("mended the sluice")
local savedLine = Sources.Search(me, "mended the sluice")[1]
Check(savedLine and savedLine.speaker == "Sluice Keeper", "the native save reaches the character's archive")
Row("source:" .. savedLine.group):Click()
Check(Has(testimony), "the reader shows the exact saved words")
Check(History.View().rubric:GetText():lower():find("testimony", 1, true), "the greeting is presented as testimony")
History.Back()
History.Back()

T.Section("Later notes are dated and leave historical reads bounded")
page.archive.continue:Click()
Check(Diary.OpenOutingAt(from), "return to the original outing")
mock.now = from + T.DAY + 1000
Observe(2, "Learned the following day.")
ns.UI.RefreshJourneyPage(false)
local open = FindPage("outing-sources")
Check(open ~= nil, "the current outing offers its collected documents and dialogue")
if not open then return end
open.action()
local last = Sources.Search(me, "The end.")[1]
Row("source:" .. last.group):Click()
Check(Has("Missing page 2"), "the earlier outing never gains a later-acquired page")
History.Back()
History.Back()
FindPage("outing-source-note").action()
Search("Learned the following day")
local later = Sources.Search(me, "Learned the following day")[1]
Row("source:" .. later.group):Click()
Row("source-note-write"):Click()
local editor = History.View().editor
local longNote = string.rep("ří", math.ceil(Sources.MAX_NOTE_BYTES / 4) + 1)
editor:SetText(longNote)
History.View().save:Click()
Check(History.View().form.feedback:GetText():find("too long", 1, true), "over-limit multibyte notes ask to be shortened")
Eq(editor:GetText(), longNote, "validation preserves the complete note draft")
local noteText = "I can connect the missing page to this outing. " .. string.rep("ří", 85)
editor:SetText(noteText)
History.View().save:Click()
History.Back()
History.Back()
local selected = page.recap.entries[page.open]
local outing = ns.JourneyDays.ChapterDate(selected, selected.outings[page.piece])
local note = Sources.NotesForOuting(me, outing)[1]
Check(note ~= nil and note.sourceID == later.id, "the note pins the exact later-acquired page")
if not note then return end
Eq(note.text, noteText, "multibyte note text survives saving without truncation")
local backlink = FindPage("source-note-link:" .. note.id)
Check(backlink ~= nil, "the original outing offers the newly dated note's backlink")
if not backlink then return end
backlink.action()
Check(Has("Learned the following day."), "the note opens its exact later-acquired page")
Row("source-copy"):Click()
local laterCopy = mock.popups[#mock.popups]
page.dateTab:Click()
Check(page.archive.left:IsShown() and not History.View(), "changing to the Date archive dismisses the outing's reading")
Eq(laterCopy.EditBox.text, "", "changing the Diary selection clears its Copy")
page.archive.continue:Click()
Check(Diary.OpenOutingAt(from), "return from browsing to the original outing")
FindPage("source-note-link:" .. note.id).action()
mock.pad.ui = false
mock.fire("GAME_PAD_ACTIVE_CHANGED", false)
local reading = History.View()
reading:GetScript("OnKeyDown")(reading, "ESCAPE")
Check(not History.View() and page.entries:IsShown(), "Escape closes the source and keeps the originating chapter")
FindPage("source-note-link:" .. note.id).action()
Sources.DeleteSource(me, later.id)
Check(not History.View() or not Has("Learned the following day."), "deletion clears an open reading")
Check(not FindPage("source-note-link:" .. note.id), "the deleted source leaves no backlink")
Check(FindPage("source-note:" .. note.id), "the dated authored note survives deleting its source")
FindPage("source-note-edit:" .. note.id).action()
local editView = History.View()
editView.editor:GetScript("OnTabPressed")(editView.editor)
editView:GetScript("OnKeyDown")(editView, "TAB")
editView:GetScript("OnKeyDown")(editView, "ENTER")
Check(mock.AnswerPopup("accept"), "keyboard reaches the confirmable note deletion")
Check(not FindPage("source-note:" .. note.id), "confirmed deletion removes the dated note")

T.Section("A source-only outing remains available")
History.Close()
ns.WipeData()
ns.UI.ShowJournal(nil, "journey")
local quiet = mock.now + 1800
mock.now = quiet
local lone = Sources.CapturePage({}, { title = "A stray scrap", page = 1, text = "A weathered line." })
Check(Diary.OpenOutingAt(quiet), "open an outing based on a document alone")
local quietSources = FindPage("outing-sources")
Check(quietSources ~= nil, "the source-only outing offers its document")
if not quietSources then return end
quietSources.action()
Row("source:" .. lone):Click()
Check(Has("Unrecorded place"), "no location is inferred for an unknown source")
Sources.DeleteSource(me, lone)
Check(not History.View() or not Has("A weathered line."), "a deleted source-only outing leaks no text")
