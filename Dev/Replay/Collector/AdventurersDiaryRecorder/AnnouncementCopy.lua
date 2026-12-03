-- The standalone recorder uses the client's standard popup and edit box.
local _, ns = ...
local COPY = "ADVENTURERS_DIARY_RECORDER_COPY_ANNOUNCEMENTS"

local function EditBox(dialog)
    return dialog and (dialog.EditBox or dialog.editBox)
end

local dialogInfo = {
    text = "Announcement log\nReview the lines before sharing. Press Ctrl+C to copy.",
    button1 = CLOSE or "Close",
    hasEditBox = true,
    maxLetters = 0,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    OnHide = function(dialog)
        local box = EditBox(dialog)
        if box then
            box:SetText("")
            box:SetMultiLine(false)
        end
    end,
}

function ns.ShowAnnouncementCopy(report)
    if type(StaticPopupDialogs) ~= "table" or type(StaticPopup_Show) ~= "function" then return end
    StaticPopupDialogs[COPY] = dialogInfo
    local dialog = StaticPopup_Show(COPY)
    local box = EditBox(dialog)
    if not box then
        if dialog and StaticPopup_Hide then StaticPopup_Hide(COPY) end
        return
    end
    box:SetMultiLine(true)
    box:SetText(report)
    box:SetFocus()
    box:HighlightText()
    return true
end
