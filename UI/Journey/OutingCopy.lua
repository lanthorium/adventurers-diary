-- Select the same text the reader uses, including any sealed passages.
local _, ns = ...
local Diary, L = ns.UI.YourDiary, ns.L
local COPY = "ADVENTURERS_DIARY_COPY_OUTING"
local openCopy

local function EditBox(dialog) return dialog.EditBox or dialog.editBox end

local function Plain(text)
    return (text:gsub("||", "\001"):gsub("|H.-|h(.-)|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", "")
        :gsub("|cn[%w_]+:", ""):gsub("|r", ""):gsub("|[TA].-|[ta]", ""):gsub("\001", "|"))
end
Diary.PlainOutingText = Plain

local observed = setmetatable({}, { __mode = "k" })
local function CopyShortcut(box, key)
    if key ~= "C" and key ~= "INSERT" and key ~= "X" and key ~= "DELETE" then return end
    local copy = openCopy
    if copy and copy.box == box and copy.guard and not copy.guard(true) and openCopy == copy then
        Diary.ClearOutingCopy()
    end
end

-- Both readers use the same local selection box. The export sheet retains
-- its guard only until this particular copy is dismissed or invalidated.
function Diary.ShowOutingCopy(label, text, owner, refs, guard)
    if openCopy and openCopy.guard then Diary.ClearOutingCopy() end
    local dialog = StaticPopup_Show(COPY, label)
    local box = dialog and EditBox(dialog)
    if not box then return end
    openCopy = { owner = owner, refs = refs or {}, box = box, dialog = dialog,
        guard = guard, reviewed = guard and text }
    -- The StaticPopup definition has a text-change callback, but no
    -- key-down callback. Observe the shared box once. Other popups and
    -- ordinary editable drafts never acquire an export guard.
    if guard and not observed[box] then
        observed[box] = true
        box:HookScript("OnKeyDown", CopyShortcut)
    end
    box:SetMultiLine(true)
    box:SetText(text)
    box:SetFocus()
    box:HighlightText()
end

function Diary.ClearExportCopy()
    if openCopy and openCopy.guard then Diary.ClearOutingCopy() end
end

function Diary.ClearOutingCopy()
    local copy = openCopy
    openCopy = nil
    if copy then copy.box:SetText("") end
    if StaticPopup_Hide then StaticPopup_Hide(COPY) end
end

StaticPopupDialogs[COPY] = {
    text = "%s",
    button1 = L["Close"],
    hasEditBox = true,
    maxLetters = 0,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    OnShow = function(self) ns.UI.Pad.Aside(self, true) end,
    OnUpdate = function(self)
        if openCopy and openCopy.dialog == self and openCopy.guard and not openCopy.guard() then
            Diary.ClearOutingCopy()
        end
    end,
    EditBoxOnTextChanged = function(box)
        local copy = openCopy
        if not copy or copy.box ~= box or not copy.guard then return end
        if not copy.guard() then return Diary.ClearOutingCopy() end
        if copy.reviewed ~= box:GetText() then
            box:SetText(copy.reviewed)
            box:HighlightText()
        end
    end,
    OnHide = function(self)
        if openCopy and openCopy.dialog == self then openCopy = nil end
        local box = EditBox(self)
        if box then
            box:SetText("")
            box:SetMultiLine(false)
        end
        ns.UI.Pad.Aside(self, nil)
    end,
}

local function LetterDateline(outing, date, refs)
    local stop = outing.stops and outing.stops[1]
    local segment = stop and stop.seg
    local place = outing.places and outing.places[1]
    local location = segment and segment.subZone
    if not location or location == "" then
        segment = place and place.record
        location = place and (place.name or ns.MapName(place.mapID))
    end
    if location and location ~= "" then
        local ref = ns.History.Ref(segment)
        if ref then refs[ref] = true end
        return ns.Fmt(L["%1$s, %2$s##letter dateline"], date, Plain(location))
    end
    return date
end

-- Keep the complete chapter's composition and sealed paragraphs. Copy
-- selects the rows displayed for this date without composing them again.
function Diary.OutingCopyDateFilter(entry, outing)
    if not outing or not outing.multiDate then return end
    local slice = ns.JourneyDays.ChapterDate(entry, outing)
    local ranges = slice.ranges or { slice }
    local function Contains(at)
        if type(at) ~= "number" then return end
        for _, range in ipairs(ranges) do
            if range.from <= at and at < range.to then return true end
        end
    end
    return function(item)
        if item.readBlock == "chapter-date" then return end
        if item.publishedHeading then return Contains(outing.from) end
        return Contains(item.detailAt or item.readAt or item.copyAt or item.encounter and item.encounter.at)
    end, Contains
end

function Diary.OutingCopyItem(page, entry, letter, trace)
    local outing = entry.kind == "day" and entry.outings[page.piece]
    if not outing or page.mode == "full" then return end
    local owner, book, day, at = page.ctx.me, ns.db, entry.day, outing.from
    local ref = ns.JourneyDays.OutingRef(outing)
    local generation = ns.wipeGeneration
    local label = letter and L["Draft a letter from this outing"] or L["Copy this outing"]
    return { text = label, key = letter and "copy-outing-letter" or "copy-outing", action = function()
        if ns.db ~= book or ns.wipeGeneration ~= generation then return end
        ns.UI.RefreshJourneyPage(false)
        local current = page.recap and page.recap.entries[page.open]
        local selected = current and current.kind == "day" and current.outings[page.piece]
        if not selected or page.ctx.me ~= owner or current.day ~= day or selected.from ~= at
            or (ref and ns.JourneyDays.OutingRef(selected) ~= ref) then return end
        local Format = ns.UI.Format
        local lines = {}
        local refs = {}
        local include, contains
        if not letter then include, contains = Diary.OutingCopyDateFilter(current, selected) end
        if trace then
            trace.contains = contains
            trace.dateRange = contains and ns.JourneyDays.ChapterDate(current, selected)
        end
        local account = Diary.EntryItems(page.recap, page.now, page.fights, contains, trace)
        local heading, details, detailDate, precedingPassage
        for _, item in ipairs(account) do
            local copied = (item.note or item.copyContext or item.readBlock and not item.action or item.publishedHeading)
                and type(item.text) == "string" and (not include or include(item))
            if trace and type(item.text) == "string" and (copied or not item.action
                and (item.decisionSources or item.expandedDetail and item.encounter) and (not include or include(item))) then
                trace:Row(item, copied)
            end
            if copied then
                if item.expandedDetail then
                    if not details then
                        lines[#lines + 1] = L["Details"]
                        details = true
                    end
                    if not include and item.detailDate and item.detailDate ~= detailDate then
                        lines[#lines + 1] = Plain(item.detailDate)
                        detailDate = item.detailDate
                    end
                end
                local study = item.studyContext
                if study then
                    local name = study.name
                    local anchored = precedingPassage and (precedingPassage:find(ns.Fmt(L["I stopped at %s."], name), 1, true)
                        or precedingPassage:find(ns.Fmt(L["I was at %s."], name), 1, true)
                        or precedingPassage:find(ns.Fmt(L["I came back to %s."], name), 1, true))
                    if not anchored then
                        lines[#lines + 1] = Plain(item.studyLabel)
                    end
                    for _, record in ipairs(study.sources) do
                        local source = ns.History.RefFor(owner, record)
                        if source then refs[source] = true end
                    end
                end
                local text = Plain(item.text)
                if item.publishedHeading then heading = text else lines[#lines + 1] = text end
                precedingPassage = item.readBlock and not item.note and text
                local support = item.titleSupport or item.publishedBlock and item.publishedBlock.support
                    or item.detailEvidence and item.detailEvidence.support
                for source in pairs(support or {}) do refs[source] = true end
                if item.copySource then refs[item.copySource] = true end
            end
        end
        if #lines == 0 then return end
        local date = Format.ShortDate(day, true)
        local reading
        local dated = not letter and ns.JourneyDays.ChapterDate(current, selected)
        if dated and not details then
            -- The same paragraphs can be read together under a single date.
            local first = dated.ranges and dated.ranges[1]
            local last = dated.ranges and dated.ranges[#dated.ranges]
            reading = { day = day, date = date, heading = heading, text = table.concat(lines, "\n\n"),
                firstSitting = first and first.sitting and first.sitting.from,
                lastSitting = last and last.sitting and last.sitting.from }
        end
        if heading then table.insert(lines, 1, heading) end
        if letter then
            table.insert(lines, 1, L["Dear …,"])
            table.insert(lines, 1, LetterDateline(Diary.OpenPieceOf(current) or selected, date, refs))
            lines[#lines + 1] = L["Until next time,"]
        else
            if details then
                date = ns.Fmt(L["%1$s, %2$s"], date, Format.Clock(dated.from))
            end
            table.insert(lines, 1, date)
        end
        Diary.ShowOutingCopy(label, table.concat(lines, "\n\n"), owner, refs)
        return reading
    end }
end

ns.On("SD_DIARY_FACTS_CHANGED", function(_, owner, sources)
    if not openCopy or openCopy.owner ~= owner then return end
    for ref in pairs(sources) do
        if openCopy.refs[ref] then Diary.ClearOutingCopy(); return end
    end
end)

-- A source can change while the edit box is open, including through an
-- erasure. A fresh request always gets fresh prose.
ns.RegisterStore("copy outing", Diary.ClearOutingCopy)
