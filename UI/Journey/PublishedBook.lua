local _, ns = ...
local UI, L = ns.UI, ns.L
local Diary = UI.YourDiary
local REWRITE = "rewrite-chapter"
local WHOLE = "rewrite-book"
local RANGE = "rewrite-range"
local UNDO = "undo-rewrite"
local CANCEL = "cancel-rewrite"
local CHANGED = L["This chapter changed. Open a fresh preview."]
local BOOK_CHANGED = L["The diary changed. Open a fresh preview."]
local PREPARING = L["Preparing the diary preview…"]
local CROSS_DATES = L["Some wording crosses the selected dates and will stay as it is."]

local function Management(page)
    return page and page.readHistory and page.readHistory.manage
end

function Diary.BookRewritePreviewOpen(page)
    local manage = Management(page)
    return manage ~= nil and (manage.bookRewrite ~= nil or manage.bookRewritePending ~= nil)
end

local function Reveal(page, key)
    for i, item in ipairs(page.items) do
        if item.memoryKey == key then
            page.entries:Reveal(i)
            local scope = UI.Pad.Input.Active() and UI.Pad.Top()
            if scope and scope.key == "yourdiary" and scope.focus then scope.focus:Focus("memory:" .. key, "left") end
            return
        end
    end
end

local function Rebuild(page, key)
    Diary.Rebuild(false)
    Reveal(page, key)
end

local function Discard()
    local manage = Management(Diary.page)
    local preview = manage and (manage.bookRewrite or manage.bookRewritePending)
    if not preview then return end
    local action = preview.actionKey
    manage.bookRewrite, manage.bookRewritePending = nil, nil
    return manage, action
end

function Diary.CancelBookRewritePreview()
    local manage, action = Discard()
    if not manage then return end
    Rebuild(Diary.page, action or REWRITE)
    return true
end

local function Reading(add, heading, text, key)
    add({ text = heading, key = key, heading = true, preview = true })
    if text == "" then text = L["Nothing is written in this version."] end
    local index = 0
    for paragraph in (text .. "\n\n"):gmatch("(.-)\n\n") do
        if paragraph ~= "" then
            index = index + 1
            add({ text = paragraph:gsub("|", "||"), key = key .. ":" .. index, preview = true })
        end
    end
end

local function RangeStart(page)
    local range = page.bookRewriteRange
    if range and range.book == ns.db and range.owner == page.ctx.me and range.generation == ns.wipeGeneration then
        return range.day
    end
end

local function OfferBatch(page, entry, manage, add)
    if not Diary.BookRewriteBatchAvailable(page, entry) then return end
    local function Review(key, first, last)
        if Management(Diary.page) ~= manage then return end
        local pending = { actionKey = key }
        manage.bookRewritePending, manage.bookRewriteMessage = pending, nil
        local function Visible()
            return Management(Diary.page) == manage and manage.bookRewritePending == pending
        end
        Diary.StartBookRewriteBatchPreview(page, entry, first, last, Visible, function(preview, skipped, changed)
            if not Visible() then return end
            manage.bookRewritePending = nil
            if preview then
                preview.actionKey = key
                manage.bookRewrite = preview
                Rebuild(page, "rewrite-before")
            else
                manage.bookRewriteMessage = changed and BOOK_CHANGED or skipped and CROSS_DATES
                    or L["There are no new words to review for these dates."]
                Rebuild(page, key)
            end
        end)
        Rebuild(page, CANCEL)
    end
    local first = RangeStart(page)
    if not first then
        add({ text = L["Start a rewrite range here"], key = RANGE, action = function()
            if Management(Diary.page) ~= manage then return end
            page.bookRewriteRange = { day = entry.day, owner = page.ctx.me, generation = ns.wipeGeneration, book = ns.db }
            manage.bookRewriteMessage = L["Open the other date and choose Review this date range."]
            Rebuild(page, RANGE)
        end })
    else
        local from, to = math.min(first, entry.day), math.max(first, entry.day)
        local dates = ns.Fmt(L["%1$s to %2$s##rewrite dates"], UI.Format.ShortDate(from, true), UI.Format.ShortDate(to, true))
        add({ text = dates, key = "rewrite-range-dates", preview = true })
        add({ text = L["Review this date range"], key = RANGE, action = function() Review(RANGE, from, to) end })
        add({ text = L["Clear the selected date"], key = "clear-rewrite-range", action = function()
            if Management(Diary.page) ~= manage then return end
            page.bookRewriteRange = nil
            manage.bookRewriteMessage = nil
            Rebuild(page, RANGE)
        end })
    end
    add({ text = L["Review the whole diary"], key = WHOLE, action = function() Review(WHOLE) end })
end

function Diary.PublishedBookItems(page, entry, add, previewOnly)
    local manage = Management(page)
    if not manage then return end
    local proposal = manage.bookRewrite
    if previewOnly then
        if manage.bookRewritePending then
            add({ text = L["Cancel preview"], key = CANCEL, action = Diary.CancelBookRewritePreview })
            add({ text = PREPARING, key = "rewrite-status", preview = true })
            return true
        end
        if not proposal then return end
        if not Diary.BookRewriteValid(proposal) then
            manage.bookRewrite = nil
            manage.bookRewriteMessage = proposal.scopes and BOOK_CHANGED or CHANGED
            return
        end
        local action = proposal.actionKey or REWRITE
        local authored = proposal.authored or ""
        add({ text = L["Cancel preview"], key = CANCEL, action = Diary.CancelBookRewritePreview })
        if proposal.skipped then add({ text = CROSS_DATES, key = "rewrite-unchanged-dates", preview = true }) end
        if not proposal.initial then
            Reading(add, L["Current wording"], proposal.before .. authored, "rewrite-before")
        end
        Reading(add, L["Proposed wording"], proposal.after .. authored, "rewrite-after")
        local accept = proposal.initial and L["Publish this chapter"] or L["Keep the new wording"]
        add({ text = accept, key = "accept-rewrite", action = function()
            if Management(Diary.page) ~= manage or manage.bookRewrite ~= proposal then return end
            manage.bookRewrite = nil
            if Diary.BookRewriteAccept(proposal) then
                manage.bookRewriteMessage = proposal.initial and L["Chapter published."] or L["Wording updated."]
                if action == RANGE then page.bookRewriteRange = nil end
                UI.RefreshJourneyPage(false)
                Reveal(page, proposal.initial and action or UNDO)
            else
                manage.bookRewriteMessage = proposal.scopes and BOOK_CHANGED or CHANGED
                Rebuild(page, action)
            end
        end })
        return true
    end

    if manage.bookRewriteMessage then
        add({ text = manage.bookRewriteMessage, key = "rewrite-status", preview = true })
    end
    local available = Diary.BookRewriteAvailable(page, entry)
    if available then
        local review = available == "publish" and L["Preview first edition"] or L["Review a rewrite"]
        add({ text = review, key = REWRITE, action = function()
            if Management(Diary.page) ~= manage then return end
            local preview = Diary.BookRewritePreview(page, entry)
            if preview and (preview.initial or preview.before ~= preview.after) then
                manage.bookRewrite, manage.bookRewriteMessage = preview, nil
                Rebuild(page, preview.initial and "rewrite-after" or "rewrite-before")
            else
                manage.bookRewriteMessage = preview and L["This chapter already has the latest wording."] or CHANGED
                Rebuild(page, REWRITE)
            end
        end })
    end
    OfferBatch(page, entry, manage, add)
    local batchUndo = Diary.BookRewriteBatchCanUndo(page, entry)
    if batchUndo or Diary.BookRewriteCanUndo(page, entry) then
        add({ text = L["Undo the last rewrite"], key = UNDO, action = function()
            if Management(Diary.page) ~= manage then return end
            local undo = batchUndo and Diary.BookRewriteBatchUndo or Diary.BookRewriteUndo
            local action = batchUndo and WHOLE or REWRITE
            if undo(page, entry) then
                manage.bookRewriteMessage = L["Previous wording restored."]
                UI.RefreshJourneyPage(false)
                Reveal(page, action)
            else
                manage.bookRewriteMessage = L["The previous wording is no longer available."]
                Rebuild(page, action)
            end
        end })
    end
end

function Diary.ClearBookRewritePreview()
    local manage, action = Discard()
    if not manage then return end
    manage.bookRewriteMessage = action and BOOK_CHANGED or CHANGED
    local page = Diary.page
    page.items = {}
    page.entries:SetData(page.items, false)
    UI.Pad.Refresh()
    ns.After(0, function()
        if Diary.page == page and page.recap and Management(page) then Rebuild(page, action or REWRITE) end
    end)
    return true
end
