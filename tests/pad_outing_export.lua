local T = ...
local Check, Eq, mock = T.Check, T.Eq, T.mock
local ns = T.Boot()
local Diary, Pad = ns.UI.YourDiary, ns.UI.Pad
local at = ns.DayStart(mock.now) + 36000
local journey = ns.Journey.Begin(ns.ownGUID, at, 12, 1412)
journey.sittings = ns.Sittings.Lines({ { from = at, to = at + 600,
    id = ns.NewJourneyID(), entryID = ns.NewJourneyID() } })
journey.segments = { { kind = "stop", mapID = 1412, from = at, to = at + 600, subZone = "Silver Hill" } }
mock.now = at + 650
ns.Journey.Touch()
ns.UI.ShowJournal(nil, "journey")
Check(Diary.OpenOutingAt(at), "open the synthetic outing")
local page = ns.UI.JourneyPage()
local entry = page.recap.entries[page.open]
local ref = ns.JournalMemories.OutingRef(entry, page.piece)
local note = ("Řeka |H u lesa. "):rep(30)
Check(ns.JournalMemories.SetOutingNote(ns.ownGUID, entry.day, ref, note), "save a long note with literal pipes")
ns.UI.RefreshJourneyPage(false)

local function ExportAction()
    for _, row in ipairs(Diary.ManagementItems(page, page.recap.entries[page.open])) do
        if row.memoryKey == "export-outing" then return row.action end
    end
end
local action = ExportAction()
Check(action, "the current outing offers a selective export alongside Copy and Draft")
action()
local scope = Pad.Scope("outingExport")
local sheet = scope.host()
Check(sheet:IsShown() and sheet.text:GetText() ~= "", "opening previews text")
Check(not sheet.options.notes:GetChecked() and not sheet.text:GetText():find("Řeka", 1, true), "notes start private")
sheet.options.notes:Click()
Check(sheet.text:GetText():find("Řeka ||H u lesa.", 1, true), "the preview displays a verbatim note as inert text")
local show = StaticPopup_Show
StaticPopup_Show = function(...)
    local dialog = show(...)
    dialog.EditBox = CreateFrame("EditBox", nil, UIParent)
    StaticPopupDialogs[dialog.which].OnShow(dialog)
    return dialog
end
sheet.copy:Click()
local dialog = mock.popups[#mock.popups]
Eq(dialog.EditBox:GetText():gsub("|", "||"), sheet.text:GetText(), "copy contains precisely the reviewed text")
local reviewed = dialog.EditBox:GetText()
dialog.EditBox:SetText("accidental typing")
StaticPopupDialogs[dialog.which].EditBoxOnTextChanged(dialog.EditBox)
Eq(dialog.EditBox:GetText(), reviewed, "typing cannot replace the reviewed export text")
StaticPopupDialogs[dialog.which].OnHide(dialog)
sheet:GetScript("OnKeyDown")(sheet, "TAB")
sheet:GetScript("OnKeyDown")(sheet, "SPACE")
Check(sheet.options.details:GetChecked(), "Tab and Space change the first option")
sheet:GetScript("OnKeyDown")(sheet, "ESCAPE")
Check(not sheet:IsShown(), "Escape closes the sheet")

mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
action()
Eq(Pad.Top(), scope, "the player-opened sheet owns controller navigation")
local catcher = Pad.Catcher(sheet)
local function Press(key)
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end
-- The mock's font strings have a single-line height even for a wrapped
-- paragraph. Give the long note its overflowing height for scrolling.
local measured = sheet.text.GetStringHeight
function sheet.text:GetStringHeight()
    return self:GetText():find("Řeka", 1, true) and sheet.scroll:GetHeight() * 3 or measured(self)
end
for _, key in ipairs({ "details", "names", "notes", "times", "locations" }) do
    Eq(scope.focus:Current().key, key, "controller reaches " .. key)
    Press("PAD1")
    Check(sheet.options[key]:GetChecked(), "A includes " .. key)
    Press("PADDDOWN")
end
Eq(scope.focus:Current().key, "preview", "overflowing text can be read with the controller")
Press("PADDRIGHT")
Check(sheet.scroll:GetVerticalScroll() > 0, "right reveals more of the preview")
Press("PADDLEFT")
Eq(sheet.scroll:GetVerticalScroll(), 0, "left returns to the beginning")
Press("PADDDOWN")
Eq(scope.focus:Current().key, "copy", "the copy box is reachable from the preview")
Press("PAD1")
dialog = mock.popups[#mock.popups]
Eq(dialog.EditBox:GetText():gsub("|", "||"), sheet.text:GetText(), "A opens a matching native copy selection")
StaticPopupDialogs[dialog.which].OnHide(dialog)
Press("PAD2")
Check(not sheet:IsShown() and Pad.Top() ~= scope, "B returns to the underlying outing")
action()
sheet.options.notes:Click()
sheet.copy:Click()
local privateBox = mock.popups[#mock.popups].EditBox
ns.JournalMemories.SetOutingNote(ns.ownGUID, entry.day, ref, "")
sheet:GetScript("OnUpdate")(sheet, 1)
Check(not sheet.text:GetText():find("Řeka", 1, true) and privateBox:GetText() == "",
    "removing a note clears the exposed preview and copy")
ns.UI.RefreshJourneyPage(false)
assert(ExportAction())()
sheet.copy:Click()
dialog = mock.popups[#mock.popups]
Check(dialog.EditBox:GetText() ~= "", "a replacement copy starts populated")
page.piece = 0
StaticPopupDialogs[dialog.which].OnUpdate(dialog, 0)
Eq(dialog.EditBox:GetText(), "", "the popup independently clears on a selection change")
page.piece = 1
ns.UI.RefreshJourneyPage(false)
assert(ExportAction())()
Check(ns.JournalMemories.SetOutingNote(ns.ownGUID, entry.day, ref, "First wording"), "save a fresh source")
ns.UI.RefreshJourneyPage(false)
assert(ExportAction())()
sheet.options.notes:Click()
sheet.copy:Click()
dialog = mock.popups[#mock.popups]
Check(dialog.EditBox:GetText():find("First wording", 1, true), "the current source entered the selection")
-- An external source can change without raising a diary version event.
ns.JournalMemories.GetOuting(ns.ownGUID, entry.day, ref).note = "Revised wording"
dialog.EditBox:GetScript("OnKeyDown")(dialog.EditBox, "C")
Eq(dialog.EditBox:GetText(), "", "a clipboard shortcut discards text that no longer matches the source")
