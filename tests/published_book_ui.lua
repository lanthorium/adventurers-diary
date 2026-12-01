local T = ...
local mock, Check, Eq = T.mock, T.Check, T.Eq
local ns = T.Boot()
local Diary, Pad = ns.UI.YourDiary, ns.UI.Pad
local start = ns.DayStart(mock.now) + 10 * 3600
local journey = ns.Journey.Begin(ns.ownGUID, start, 12, 1412)
journey.sittings = ns.Sittings.Lines({ { from = start, to = start + 600 } })
local spot = { mapID = 1412, x = 0.44, y = 0.52 }
ns.Journey.Append(journey, "finales", { t = start + 65, title = "The Lost Courier", questID = 801 }, spot)
mock.now = start + 650
ns.UI.ShowJournal(nil, "journey")
Check(Diary.OpenOutingAt(start + 65), "open the dated chapter")
local page = ns.UI.JourneyPage()

-- Exercise the management rows and their input paths independently of the writer.
local available, valid, current, undo = true, true, "I crossed the bridge."
local proposal
Diary.BookRewriteAvailable = function() return available end
Diary.BookRewritePreview = function()
    local initial = available == "publish"
    proposal = { initial = initial, before = initial and "" or current,
        after = "I crossed the stone bridge.\n\nThe sign read |A|." }
    return proposal
end
Diary.BookRewriteValid = function(pending) return pending == proposal and valid end
Diary.BookRewriteAccept = function(pending)
    if not Diary.BookRewriteValid(pending) then return false end
    if not pending.initial then undo = current end
    available, current = true, pending.after
    ns.Touch()
    return true
end
Diary.BookRewriteCanUndo = function() return undo ~= nil end
Diary.BookRewriteUndo = function()
    if not undo then return false end
    current, undo = undo, nil
    ns.Touch()
    return true
end

local function Item(key)
    for i, row in ipairs(page.items) do
        if row.memoryKey == key then return row, i end
    end
end

local function Click(key)
    local _, index = Item(key)
    Check(index, "the management page offers " .. key)
    page.entries:Reveal(index)
    page.entries:RowOf(index):Click()
end

page.dayHistory:Click()
page.archive.tools:Click()
Click("manage-page")
available = false
Diary.Rebuild(true)
Check(not Item("rewrite-chapter"), "a chapter without an edition offers no rewrite")
available = true
Diary.Rebuild(true)
Click("rewrite-chapter")
Check(not Item("copy-outing"), "the review keeps space for the compared text")
Eq(Item("rewrite-before:1").text, current, "review shows the book's current words")
Eq(Item("rewrite-after:2").text, "The sign read ||A||.", "a literal bar cannot become WoW markup")
Eq(current, "I crossed the bridge.", "previewing changes nothing in the book")
local staleAccept = Item("accept-rewrite").action
valid = false
Diary.Rebuild(true)
Check(not Item("rewrite-after:1") and Item("rewrite-status"), "a stale preview returns to the management page")
staleAccept()
Eq(current, "I crossed the bridge.", "a stale acceptance cannot replace the reading")

valid = true
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
Pad.Opened(ns.UI.JournalFrame())
local focus = Pad.Scope("yourdiary").focus
local catcher = Pad.Catcher(ns.UI.JournalFrame())
local function Press(key)
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end

Check(focus:Focus("memory:rewrite-chapter", "left"), "the pad can reach a rewrite")
Press("PAD1")
Eq(focus:Current().key, "memory:rewrite-before", "opening the review lands on the current version")
Press("PADDDOWN")
Eq(focus:Current().key, "memory:rewrite-before:1", "the pad can read and scroll its paragraphs")
Eq(Pad.Top().legend()[1][2], ns.L["Cancel preview"], "the pad names the available Back action")
Press("PAD2")
Check(page.readHistory.manage and not Item("rewrite-after:1"), "Back closes the preview first")
Eq(focus:Current().key, "memory:rewrite-chapter", "Back returns focus to the rewrite link")
Press("PAD1")
Check(focus:Focus("memory:accept-rewrite", "left"), "the pad can reach acceptance")
Press("PAD1")
Check(current:find("stone bridge", 1, true), "A publishes only the reviewed wording")
Eq(focus:Current().key, "memory:undo-rewrite", "focus lands on Undo after acceptance")
Press("PAD1")
Eq(current, "I crossed the bridge.", "Undo restores the prior edition")
Eq(focus:Current().key, "memory:rewrite-chapter", "focus returns after restoring the wording")

Press("PAD1")
local old = Item("accept-rewrite").action
ns.ForgetEverywhere(T.F.STRANGER.guid)
Check(not Item("rewrite-after:1"), "forgetting clears the open review before any further reading")
old()
Eq(current, "I crossed the bridge.", "forgetting also makes the prior acceptance inaccessible")

available = "publish"
Diary.Rebuild(true)
Eq(Item("rewrite-chapter").text, ns.L["Preview first edition"], "existing chapters offer explicit first publication")
Click("rewrite-chapter")
Check(not Item("rewrite-before") and Item("rewrite-after:1"), "first publication only shows the proposed page")
Eq(Item("accept-rewrite").text, ns.L["Publish this chapter"], "the first publication has its own confirmation")
Click("accept-rewrite")
Eq(Item("rewrite-status").text, ns.L["Chapter published."], "management confirms publication")
Check(not Item("undo-rewrite"), "first publication is separate from a rewrite of an existing edition")

T.Section("range and whole-book actions work with the controller")
local firstDay, lastDay
Diary.BookRewriteBatchPreview = function(_, _, first, last)
    firstDay, lastDay = first, last
    proposal = { scopes = {}, before = current, after = "I crossed the stone bridge again." }
    return proposal
end
Check(focus:Focus("memory:rewrite-range", "left"), "the pad can select a starting date")
Press("PAD1")
Check(Item("rewrite-range-dates") and Item("clear-rewrite-range"), "the selected date remains visible with a clear action")
Press("PAD1")
Check(Item("cancel-rewrite") and not Item("rewrite-after:1"), "preparing a range yields to the reader")
mock.RunTimers()
Check(firstDay and firstDay == lastDay and Item("rewrite-after:1"), "the same date can be the other end of the range")
Press("PAD2")
Eq(focus:Current().key, "memory:rewrite-range", "Back returns to the selected range")
Check(focus:Focus("memory:clear-rewrite-range", "left"), "the user can clear a date selection")
Press("PAD1")
Check(not Item("rewrite-range-dates"), "clearing the range removes the selected date")
Check(focus:Focus("memory:rewrite-book", "left"), "the pad can reach whole-book review")
Press("PAD1")
mock.RunTimers()
Check(not firstDay and not lastDay and Item("rewrite-after:1"), "whole-book review has no date restriction")
Press("PAD2")
Eq(focus:Current().key, "memory:rewrite-book", "Back returns to whole-book review")
Press("PAD1")
Check(Item("cancel-rewrite"), "an unfinished whole-book review can be cancelled")
Press("PAD2")
mock.RunTimers()
Check(not Item("rewrite-after:1"), "cancellation prevents the pending preview from reopening")
Press("PAD1")
ns.Touch()
mock.RunTimers()
Check(not Item("rewrite-after:1") and Item("rewrite-status"),
    "a changed diary stops staging before exposing a mixed-snapshot preview")
