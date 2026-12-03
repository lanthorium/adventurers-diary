local T = ...
local Check, Eq = T.Check, T.Eq
local ns = {}

T.Section("the standalone recorder supplies selectable announcement text")
assert(loadfile("Dev/Replay/Collector/AdventurersDiaryRecorder/AnnouncementCopy.lua"))("AdventurersDiaryRecorder", ns)
local box, shown, focused, selected, closed = {}
box.SetText = function(self, value) self.text = value end
box.SetMultiLine = function(self, value) self.multiline = value end
box.SetFocus = function(self) focused = self end
box.HighlightText = function(self) selected = self end

local show, hide = StaticPopup_Show, StaticPopup_Hide
StaticPopup_Show = function(which)
    shown = which
    return { EditBox = box }
end
StaticPopup_Hide = function(which) closed = which end

local report = "Announcement log\n+00.020 CHAT_MSG_SYSTEM text=The lanterns are lit.\n" .. string.rep("line\n", 4000)
Check(ns.ShowAnnouncementCopy(report), "the command can open the native copy box")
local popup = StaticPopupDialogs[shown]
Check(popup and popup.hasEditBox and popup.hideOnEscape, "the copy popup uses the game's edit box and Escape handling")
Eq(popup.maxLetters, 0, "give the edit box the whole report without a letter cap")
Eq(box.text, report, "the copy box displays the full supplied report")
Check(box.multiline and focused == box and selected == box, "the report is ready for keyboard copying")

popup.OnHide({ EditBox = box })
Eq(box.text, "", "closing clears the report from the reusable box")
Eq(box.multiline, false, "closing restores the shared box's normal mode")

StaticPopup_Show = function() return { editBox = box } end
Check(ns.ShowAnnouncementCopy(report), "the legacy edit box field can also be used")

StaticPopup_Show = function() return {} end
Check(not ns.ShowAnnouncementCopy(report), "a popup without an edit box reports failure")
Eq(closed, shown, "a popup without a copy box closes")
StaticPopup_Show = nil
Check(not ns.ShowAnnouncementCopy(report), "a client without the popup API can use the saved report fallback")

StaticPopup_Show, StaticPopup_Hide = show, hide
