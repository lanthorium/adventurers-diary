-- Exact links resolve at the point of use. The focus sheet is the saved
-- record's read view, including moments that have no selected diary plate.
local _, ns = ...

local UI, Style, L, Fmt = ns.UI, ns.Style, ns.L, ns.Fmt
local FONT, Pad = Style.FONT, UI.Pad
local EntryLink = {}
UI.EntryLink = EntryLink

local W, MIN_H, M = 334, 124, 22
local focus, opened, highlightedRecord, highlight

local function Close()
    if not opened then return end
    opened, highlightedRecord = nil, nil
    if highlight then
        highlight:Hide()
        highlight:ClearAllPoints()
        highlight:SetParent(UI.JournalFrame().book)
    end
    if not focus then return end
    focus:Hide()
    focus.title:SetText("")
    focus.context:SetText("")
    focus.details:SetText("")
    focus.when:SetText("")
    Pad.Refresh()
end

local function Build(journal)
    local book = UI.Journal.BOOK
    local view, K = UI.LooseSheet(journal.book, W, MIN_H,
        { glued = true, straight = true, quiet = true, level = 75, painted = true })
    local S = view.sheet
    view.paper = K
    view:Hide()

    view.rubric = Style.Text(S, FONT.headingRubric)
    view.rubric:SetPoint("TOPLEFT", S, "TOPLEFT", M, -15)
    view.rubric:SetText(Style.Upper(L["A moment kept"]))
    view.rubric:Show()

    local mark = K.Texture("ARTWORK", 2)
    mark:SetSize(5, 5)
    mark:SetPoint("RIGHT", view.rubric, "LEFT", -6, 0)
    mark:SetColorTexture(unpack(Style.RUBRIC))
    mark:Show()

    view.title = Style.Text(S, FONT.lede)
    view.context = Style.Text(S, FONT.body)
    view.details = Style.Text(S, FONT.body)
    view.when = Style.Text(S, FONT.heading)
    for _, text in ipairs({ view.title, view.context, view.details, view.when }) do
        text:SetWidth(W - 2 * M)
        text:Show()
    end
    view.title:SetPoint("TOPLEFT", S, "TOPLEFT", M, -35)
    view.context:SetPoint("TOPLEFT", view.title, "BOTTOMLEFT", 0, -6)
    view.details:SetPoint("TOPLEFT", view.context, "BOTTOMLEFT", 0, -9)
    view.close = Style.Link(S, FONT.strong, Close)
    view.close:SetText(L["Close"])
    view.close:SetHeight(24)
    view.close:SetPoint("BOTTOMLEFT", S, "BOTTOMLEFT", M, 8)
    view.close:Show()
    view.left = book.RIGHT_X + (book.RIGHT_W - W) / 2
    return view
end

local function Draw(view, at)
    local journal = UI.JournalFrame()
    focus = focus or Build(journal)
    focus.title:SetText(view.title)
    focus.context:SetText(view.context)
    focus.details:SetText(view.details or "")
    focus.details:SetShown(view.details ~= nil and view.details ~= "")
    local textHeight = focus.title:GetStringHeight() + focus.context:GetStringHeight()
    local below = focus.context
    if focus.details:IsShown() then
        textHeight = textHeight + 9 + focus.details:GetStringHeight()
        below = focus.details
    end
    local date = Fmt(L["%1$s at %2$s##entry time"], UI.Format.ShortDate(at, true), UI.Format.Clock(at))
    local place = view.location or (view.mapID and ns.MapName(view.mapID))
    focus.when:SetText(place and Fmt(L["%1$s, %2$s##entry time and place"], date, place) or date)
    focus.when:ClearAllPoints()
    focus.when:SetPoint("TOPLEFT", below, "BOTTOMLEFT", 0, -9)
    textHeight = textHeight + 9 + focus.when:GetStringHeight()
    local height = math.max(MIN_H, math.ceil(35 + textHeight + 6 + 40))
    focus.paper.Mount(focus.left, 66, W, height)
    focus.paper.Lay()
    focus:Show()
end

local function MarkSelected(page, record)
    if not page or page.mode ~= "plates" or not record then return false end
    for _, plate in ipairs(page.plates) do
        local target = plate:IsShown() and plate:MarkForRecord(record)
        if target then
            if not highlight then
                highlight = CreateFrame("Frame", nil, target)
                highlight:SetSize(7, 7)
                local ink = highlight:CreateTexture(nil, "OVERLAY")
                ink:SetAllPoints()
                ink:SetColorTexture(unpack(Style.RUBRIC))
                if ink.SetRotation then ink:SetRotation(math.pi / 4) end
                ink:Show()
            end
            highlight:SetParent(target)
            highlight:SetFrameLevel(target:GetFrameLevel() + 1)
            highlight:ClearAllPoints()
            highlight:SetPoint("CENTER", target, "TOPRIGHT", -1, -1)
            highlight:Show()
            return true
        end
    end
    return false
end

function EntryLink.PageDrawn(page)
    -- A plate button may be reused for something else on a redraw.
    if highlightedRecord and not MarkSelected(page, highlightedRecord) then Close() end
end

function EntryLink.Open(notice)
    if not notice or notice.preview then return false end
    local view = notice.ownerGUID == ns.ownGUID and ns.Memorable.Resolve(notice)
    if not view then
        ns.Print(L["This diary entry is no longer available."])
        return false
    end

    Close()
    UI.ShowJournal(nil, "journey")
    local at = view.recordedAt or notice.occurredAt
    local onPage = UI.YourDiary.OpenMemorableAt(at, view.visitID)
    local shown = onPage and MarkSelected(UI.YourDiary.page, view.record)
    opened = notice
    Pad.Opened(UI.JournalFrame())
    if shown then
        highlightedRecord = view.record
    else
        Draw(view, at)
        Pad.Opened(focus)
    end
    return true
end

-- A forget or deletion also clears the text if its exact read view is open.
function EntryLink.Validate()
    if opened and not ns.Memorable.Resolve(opened) then Close() end
end

ns.On("SD_JOURNAL_BUILT", function(_, journal)
    journal:HookScript("OnHide", Close)
end)
ns.On("SD_DIARY_CHANGED", EntryLink.Validate)
ns.On("SD_MEMORABLE_INVALIDATED", function(_, guid, all)
    if opened and (all or (guid and ns.Memorable.Involves(opened, guid))) then
        Close()
    else
        EntryLink.Validate()
    end
end)
ns.On("SD_MEMORABLE_JOURNAL_TURNED", function(_, view)
    if view ~= "journey" then Close() end
end)

Pad.RegisterScope("memorableEntry", {
    layer = 35,
    host = function() return focus end,
    active = function() return opened ~= nil and Pad.Owns(focus) end,
    build = function(f)
        f:Group("entry", { mode = "list" })
        f:Add("entry", { key = "close", frame = focus.close, words = focus.close.label })
    end,
    back = function() Close(); return true end,
    legend = function() return { { "PAD2", L["Close"] } } end,
})
