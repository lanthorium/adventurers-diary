-- Earlier pages and subject histories share the same book inset. Every
-- action resolves the current owner and source before opening or copying.
local _, ns = ...
local UI, Style, L, Fmt = ns.UI, ns.Style, ns.L, ns.Fmt
local Diary, Format, Pad = UI.YourDiary, UI.Format, UI.Pad
local ItemLinks = UI.JourneyText.ItemLinks
local Memories = ns.JournalMemories
local Font = Style.FONT
local History = {}
Diary.MemoryHistory = History

local WIDTH, INSET, LIST_HEIGHT, KIT_LIST_HEIGHT = 356, 22, 226, 318
local ROW, LIMIT = 24, 8
local SHEET_TOP, HEADER_TOP, RULE_GAP, LIST_GAP, FOOTER = 66, 16, 8, 7, 38
local CONTENT = WIDTH - 2 * INSET
local TEXT_WIDTH = CONTENT - UI.SCROLLBAR_WIDTH - 4
local ITEM_ICON, ITEM_INSET = 18, 24
local view, state, copy
local COPY = "ADVENTURERS_DIARY_COPY_SUBJECT"

local function ClearFields()
    view.searchSpec, view.editorSpec = nil, nil
    if view.search then
        view.search:ClearFocus()
        view.search:SetText("")
        view.search:Hide()
        view.search.holder:Hide()
    end
    if view.editor then
        view.editor:ClearFocus()
        view.editor:SetValue("")
        view.form:Hide()
        view.save:Hide()
        view.remove:Hide()
        view.back:SetColor(unpack(Style.INK_STRONG))
        view.back.line:SetHeight(1)
    end
end

local function ClearCopy()
    local opened = copy
    copy = nil
    if opened then opened.box:SetText("") end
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
    OnShow = function(self) Pad.Aside(self, true) end,
    OnHide = function(self)
        if copy and copy.dialog == self then copy = nil end
        local box = self.EditBox or self.editBox
        if box then box:SetText(""); box:SetMultiLine(false) end
        Pad.Aside(self, nil)
    end,
}

local function Close()
    if not state then return false end
    state = nil
    ClearCopy()
    ClearFields()
    view:EnableKeyboard(false)
    view:Hide()
    view.heading:SetText("")
    view.rubric:SetText("")
    view.dateMeasure:SetText("")
    view.wordsMeasure:SetText("")
    view.rows:SetData({}, false)
    for _, row in ipairs(view.rows.rows) do
        row.date:SetText("")
        row.words:SetText("")
    end
    Pad.Refresh()
    return true
end

local function Back()
    if ItemLinks.ClosePad() then return true end
    if state and state.back then return state.back() end
    return Close()
end

local function Current()
    if state and state.book == ns.db and state.owner == ns.ownGUID and state.generation == ns.wipeGeneration
        and UI.JournalShowing("journey") then
        return state.resolve()
    end
end

local function MarkKeyboardRow(key)
    state.keyboardKey = key
    for _, row in ipairs(view.rows.rows) do
        row.selected:SetShown(key ~= nil and row.item ~= nil and row.item.key == key)
    end
end

local function RestoreRow(key, position, keyboardKey)
    view.rows:SetPosition(position or 0)
    if keyboardKey then MarkKeyboardRow(keyboardKey) end
    local scope = Pad.Input.Active() and Pad.Scope("memoryHistory")
    if scope and scope.focus then scope.focus:Focus(key, "pages") end
end

local function Follow(key)
    local data = Current()
    if not data then History.Refresh(); return end
    for _, row in ipairs(History.Rows(data)) do
        if row.key == key then
            if row.action then return row.action() end
            if not row.open then return end
            local resolve, beforeOpen = state.resolve, state.beforeOpen
            local back, position, questExpanded = state.back, view.rows.pos, state.questExpanded
            local keyboardKey = state.keyboardKey
            Close()
            if beforeOpen then beforeOpen() end
            local label = data.returnLabel or (data.kit and L["Back to my kit"]
                or (data.subject or data.index) and L["Back to history"] or L["Back to earlier pages"])
            local function Resume()
                if History.Open(resolve, beforeOpen, back, questExpanded) then RestoreRow(key, position, keyboardKey) end
            end
            local opened = Diary.FollowOutingLink(row.open, label, Resume)
            if opened == false then
                Resume()
                ns.Print(L["This diary entry is no longer available."])
            end
            return
        end
    end
    History.Refresh()
    ns.Print(L["This diary entry is no longer available."])
end

local function MarkEditor(button)
    state.editorButton = button
    for _, control in ipairs({ view.save, view.remove, view.back }) do
        control:SetColor(unpack(control == button and Style.RUBRIC or Style.INK_STRONG))
        control.line:SetHeight(control == button and 2 or 1)
    end
end

local function Keyboard(_, key)
    if InCombatLockdown and InCombatLockdown() then return end
    local active = state and state.keyboard and not Pad.Input.Active() and Pad.Top() == Pad.Scope("memoryHistory")
        and not (IsControlKeyDown() or IsAltKeyDown())
    local pressed = active and (key == "ENTER" or key == "NUMPADENTER" or key == "SPACE")
    local moved = active and (key == "TAB" or key == "UP" or key == "DOWN")
    local back = active and key == "ESCAPE"
    view:SetPropagateKeyboardInput(not (pressed or moved or back))
    if back then return Back() end
    if not (pressed or moved) then return end
    if view.editorSpec then
        if pressed and state.editorButton then return state.editorButton:Click() end
        if moved then
            local controls = { view.save, view.back }
            if view.remove:IsShown() then table.insert(controls, 2, view.remove) end
            local reverse = key == "UP" or (key == "TAB" and IsShiftKeyDown())
            for i, control in ipairs(controls) do
                if control == state.editorButton then
                    local nextButton = controls[i + (reverse and -1 or 1)]
                    if nextButton then return MarkEditor(nextButton) end
                    break
                end
            end
            MarkEditor(nil)
            return view.editor:SetFocus()
        end
        return
    end
    local rows, index = view.rows.data, nil
    for i, row in ipairs(rows) do if row.key == state.keyboardKey then index = i; break end end
    if pressed then
        if index and not rows[index].readOnly then return Follow(rows[index].key) end
        return
    end
    local reverse = key == "UP" or (key == "TAB" and IsShiftKeyDown())
    if key == "TAB" and view.searchSpec and (not index or reverse and index == 1) then
        return view.search:SetFocus()
    end
    local step = reverse and -1 or 1
    local first = index and index + step or (reverse and #rows or 1)
    for i = first, reverse and 1 or #rows, step do
        if key ~= "TAB" or not rows[i].readOnly then
            view.rows:Reveal(i)
            MarkKeyboardRow(rows[i].key)
            return
        end
    end
end

local function EnableKeyboard()
    if not view then return end
    local enabled = state and state.keyboard and not (InCombatLockdown and InCombatLockdown())
    view:EnableKeyboard(not not enabled)
    if enabled then view:SetPropagateKeyboardInput(true) end
end

local function Words(parent, font, width)
    local text = Style.Text(parent, font)
    text:SetWidth(width)
    text:SetWordWrap(true)
    return text
end

local function MakeRow(list)
    local row = Style.GroupedRow(list, function(button)
        button.date = Words(button, Font.heading, TEXT_WIDTH)
        button.date:SetPoint("TOPLEFT", 0, -5)
        button.words = Words(button, Font.reading, TEXT_WIDTH)
        button.icon = button:CreateTexture(nil, "ARTWORK")
        button.icon:SetSize(ITEM_ICON, ITEM_ICON)
        return { button.date, button.words }
    end)
    -- The same fine underline as the book's links, on the existing row
    -- hit area so it keeps one mouse and controller target.
    row.underline = row:CreateTexture(nil, "ARTWORK")
    row.underline:SetPoint("TOPLEFT", row.words, "BOTTOMLEFT", 0, -1)
    row.underline:SetHeight(1)
    row.underline:SetColorTexture(Style.INK[1], Style.INK[2], Style.INK[3], Style.HAIRLINE)
    row:SetScript("OnClick", function(self)
        if self.item and not self.item.readOnly then Follow(self.item.key) end
    end)
    if row.SetHyperlinksEnabled then row:SetHyperlinksEnabled(true) end
    local function ShowItem(self, link)
        if type(link) ~= "string" then return end
        for _, item in ipairs(self.item and self.item.itemLinks or {}) do
            if link == "sditem:" .. item.payload then return ItemLinks.Show(self, item) end
        end
    end
    row:SetScript("OnHyperlinkEnter", ShowItem)
    row:SetScript("OnHyperlinkClick", ShowItem)
    row:SetScript("OnHyperlinkLeave", ItemLinks.Hide)
    row:HookScript("OnLeave", ItemLinks.Hide)
    row:HookScript("OnHide", ItemLinks.Hide)
    return row
end

local function RowText(row, item)
    row:SetHeading(item)
    if item.readOnly then row.highlight:SetAlpha(0) end
    row.selected:SetShown(state ~= nil and state.keyboardKey == item.key)
    row.date:SetText(item.date)
    row.date:SetShown(item.date ~= "")
    row.words:ClearAllPoints()
    local inset = item.icon and ITEM_INSET or 0
    row.words:SetWidth(TEXT_WIDTH - inset)
    if item.date ~= "" then row.words:SetPoint("TOPLEFT", row.date, "BOTTOMLEFT", inset, -3)
    else row.words:SetPoint("TOPLEFT", row, "TOPLEFT", inset, -4) end
    row.icon:ClearAllPoints()
    row.icon:SetPoint("TOPRIGHT", row.words, "TOPLEFT", -6, 0)
    row.icon:SetTexture(item.icon)
    row.icon:SetShown(item.icon ~= nil)
    row.words:SetFontObject(item.font)
    if row.itemWords ~= item.linked then ItemLinks.Hide(row) end
    row.itemWords = item.linked
    row.words:SetText(item.linked or item.words)
    local link = item.tool or item.sourceLink
    if link then row.underline:SetWidth(math.min(TEXT_WIDTH, row.words:GetStringWidth())) end
    row.underline:SetShown(link == true)
end

local function Build(journal)
    local book = UI.Journal.CONTENT
    local sheet, paper = UI.LooseSheet(journal.book, WIDTH, 270,
        { glued = true, straight = true, quiet = true, level = 82, paper = Style.PAPER, painted = true })
    local surface = sheet.sheet
    sheet.paper = paper
    sheet.rubric = Words(surface, Font.headingRubric, CONTENT)
    sheet.rubric:SetPoint("TOPLEFT", INSET, -HEADER_TOP)
    sheet.heading = Words(surface, Font.readingTitle, CONTENT)
    sheet.heading:Show()
    local rule = Style.Rule(surface, CONTENT)
    rule:SetPoint("TOPLEFT", sheet.heading, "BOTTOMLEFT", 0, -RULE_GAP)
    sheet.rule = rule
    sheet.dateMeasure = Words(surface, Font.heading, TEXT_WIDTH)
    sheet.wordsMeasure = Words(surface, Font.reading, TEXT_WIDTH)
    sheet.dateMeasure:Hide()
    sheet.wordsMeasure:Hide()
    sheet.rows = UI.Journal.List(surface, ROW, math.ceil(KIT_LIST_HEIGHT / ROW) + 1, MakeRow, RowText,
        CONTENT, "TOPLEFT", rule, "BOTTOMLEFT", 0, -LIST_GAP)
    sheet.rows:SetSmooth(LIST_HEIGHT)
    sheet.rows:Show()
    sheet.back = Style.Link(surface, Font.strong, Back)
    sheet.back:SetHeight(24)
    sheet.back:SetPoint("BOTTOMLEFT", INSET, 7)
    sheet.back:SetText(L["Close"])
    sheet.back:Show()
    sheet:EnableMouse(true)
    sheet:SetScript("OnKeyDown", Keyboard)
    sheet:SetScript("OnMouseDown", function(_, button) if button == "LeftButton" then Close() end end)
    sheet.left = book.RIGHT_X + (book.RIGHT_W - WIDTH) / 2
    sheet:Hide()
    return sheet
end

local function AddRow(rows, source, day, words, font, key, minimumWordsHeight)
    view.dateMeasure:SetText(day)
    view.wordsMeasure:SetFontObject(font)
    view.wordsMeasure:SetWidth(TEXT_WIDTH - (source.icon and ITEM_INSET or 0))
    view.wordsMeasure:SetText(words)
    local headingHeight = day ~= "" and view.dateMeasure:GetStringHeight() + 4 or 0
    local height = headingHeight + math.max(view.wordsMeasure:GetStringHeight(), minimumWordsHeight or 0,
        source.icon and ITEM_ICON or 0) + 9
    rows[#rows + 1] = { key = key or source.key, date = day, words = words, linked = source.linked,
        itemLinks = source.itemLinks, open = source.open, readOnly = source.readOnly,
        tool = source.tool, sourceLink = source.sourceLink, icon = source.icon, font = font,
        height = math.max(ROW, math.ceil(height)) }
end

-- Controller reading moves a row at a time. Keep every piece of a long
-- description within the same viewport used by the existing scroll list.
local function AddReadingText(rows, source, day, words, font, listHeight)
    if words == "" then return AddRow(rows, source, day, words, font) end
    view.wordsMeasure:SetFontObject(font)
    view.wordsMeasure:SetText("Ag")
    local lineHeight = math.ceil(view.wordsMeasure:GetStringHeight())
    local limit = math.max(1, math.floor((listHeight - ROW) / (lineHeight + 4)))
    local lines = Style.WrapLines(view.wordsMeasure, words, TEXT_WIDTH - (source.icon and ITEM_INSET or 0))
    for i = 1, #lines, limit do
        local last = math.min(i + limit - 1, #lines)
        local key = i == 1 and source.key or (source.key .. ":" .. i)
        AddRow(rows, source, i == 1 and day or "", table.concat(lines, "\n", i, last), font, key, (last - i + 1) * lineHeight)
    end
end

local function AddAuthoredText(rows, source, day, words, font, listHeight)
    AddRow(rows, source, day, words, font)
    if rows[#rows].height <= listHeight then return end
    rows[#rows] = nil
    local part, number = nil, 1
    local height = listHeight - 9 - (day ~= "" and view.dateMeasure:GetStringHeight() + 4 or 0)
    local function AddPart(text)
        local first = number == 1
        AddRow(rows, source, first and day or "", text, font, first and source.key or (source.key .. ":" .. number))
        if not first then rows[#rows].readOnly = true end
        number = number + 1
    end
    for line in (words .. "\n"):gmatch("([^\n]*)\n") do
        local candidate = part and (part .. "\n" .. line) or line
        view.wordsMeasure:SetText(candidate)
        if part and view.wordsMeasure:GetStringHeight() > height then
            AddPart(part)
            part = line
        else
            part = candidate
        end
    end
    AddPart(part)
end

local function DrawSearch(spec)
    if not spec and not view.search then return end
    if not view.search then
        view.search = Style.PageSearch(view.sheet, 0, 0, CONTENT, L["Search documents and conversations"], function(text)
            if view.searchSpec then view.searchSpec.change(text) end
        end, Style.STATIONERY.field)
        view.search:SetMaxLetters(80)
        view.search:SetScript("OnTabPressed", function(self)
            self:ClearFocus()
            local first = view.rows.data[1]
            if first and not first.readOnly then
                view.rows:Reveal(1)
                MarkKeyboardRow(first.key)
            end
        end)
        view.search.holder:ClearAllPoints()
        view.search.holder:SetPoint("TOPLEFT", view.rule, "BOTTOMLEFT", 0, -LIST_GAP)
    end
    if spec ~= view.searchSpec then
        view.searchSpec = nil
        view.search:ClearFocus()
        view.search:SetText(spec and spec.query or "")
        view.search:UpdateHint()
        view.searchSpec = spec
    end
    view.search:SetShown(spec ~= nil)
    view.search.holder:SetShown(spec ~= nil)
end

local function DrawEditor(spec)
    if not spec and not view.editor then return end
    if not view.editor then
        local form = CreateFrame("Frame", nil, view.sheet)
        form:SetSize(CONTENT, 166)
        form:SetPoint("TOPLEFT", view.rule, "BOTTOMLEFT", 0, -12)
        form.width = CONTENT
        form.count = Words(form, Font.small, CONTENT)
        form.count:SetPoint("BOTTOMRIGHT")
        form.count:SetJustifyH("RIGHT")
        form.feedback = Words(form, Font.faded, CONTENT)
        form.feedback:SetPoint("TOPLEFT", 0, -166)
        view.editor = UI.Entry.NoteField(form, nil, L["What did you learn or wonder about?"])
        view.editor:SetScript("OnTabPressed", function(self)
            self:ClearFocus()
            MarkEditor(IsShiftKeyDown() and view.back or view.save)
        end)
        form.noteField:SetPoint("TOPLEFT")
        form.noteField:SetSize(CONTENT, 146)
        view.form = form
        view.save = Style.Link(view.sheet, Font.strong, function()
            local edit = view.editorSpec
            if not edit then return end
            local text = view.editor:GetText()
            if not text:find("%S") then
                form.feedback:SetText(L["Write a note before saving."])
            elseif edit.maxBytes and #text > edit.maxBytes then
                form.feedback:SetText(L["This note is too long. Shorten it before saving."])
            elseif edit.save(text) then
                Back()
                if edit.changed then edit.changed() end
            else
                form.feedback:SetText(L["Your note could not be saved."])
            end
        end)
        Style.JournalAction(view.save, true)
        view.save:SetPoint("BOTTOMRIGHT", -INSET, 4)
        view.save:SetText(L["Save"])
        view.remove = Style.Link(form, Font.secondary, function()
            local edit = view.editorSpec
            if edit and edit.remove then
                UI.Dialog.Confirm(L["Delete this note? This cannot be undone."], function()
                    if view.editorSpec == edit then edit.remove() end
                end)
            end
        end)
        view.remove:SetHeight(24)
        view.remove:SetPoint("TOPLEFT", form.feedback, "BOTTOMLEFT", 0, -4)
        view.remove:SetText(L["Delete this note"])
    end
    if spec ~= view.editorSpec then
        view.editorSpec = spec
        view.form.noteByteLimit = spec and spec.maxBytes
        MarkEditor(nil)
        view.editor:ClearFocus()
        view.editor:SetValue(spec and spec.text or "")
        view.form.noteScroll:SetVerticalScroll(0)
        view.form.feedback:SetText("")
    end
    view.form:SetShown(spec ~= nil)
    view.save:SetShown(spec ~= nil)
    view.remove:SetShown(spec ~= nil and spec.remove ~= nil)
end

local function Draw(data, keep)
    view.heading:SetText(data.name:gsub("|", "||"))
    view.heading:SetMaxLines(data.sourceView and 2 or 0)
    local rubric = data.rubric or (data.subject and L["History"] or data.index and "" or L["Earlier pages"])
    view.rubric:SetText(Style.Upper(rubric))
    view.rubric:SetMaxLines(data.sourceView and 2 or 0)
    view.rubric:SetShown(rubric ~= "")
    local titleTop = HEADER_TOP + (rubric ~= "" and view.rubric:GetStringHeight() + 4 or 0)
    view.heading:ClearAllPoints()
    view.heading:SetPoint("TOPLEFT", view.sheet, "TOPLEFT", INSET, -titleTop)
    view.back:SetText(data.editor and L["Cancel"] or state.back and L["Back"] or L["Close"])
    DrawSearch(data.search)
    DrawEditor(data.editor)
    local searchHeight = data.search and view.search.holder:GetHeight() + 6 or 0
    view.rows:ClearAllPoints()
    view.rows:SetPoint("TOPLEFT", view.rule, "BOTTOMLEFT", 0, -LIST_GAP - searchHeight)
    view.rows:SetShown(data.editor == nil)
    local rows, now, previousDay = {}, ns.Now(), nil
    local reading = not data.index and Style.FontVariant(Font.reading, ns.Setting("largeStoryText") and 18 or 16) or Font.body
    local sourceRows = History.Rows(data)
    local first = (data.subject or data.index or data.kit or data.sourceView) and 1 or math.max(1, #sourceRows - LIMIT + 1)
    local listHeight = (data.kit or data.sourceView) and KIT_LIST_HEIGHT - searchHeight or LIST_HEIGHT
    for i = first, #sourceRows do
        local source = sourceRows[i]
        local dated = source.at and date("%Y-%m-%d", source.at)
        local day = source.section or (dated and dated ~= previousDay and Format.DayMonth(source.at, now)) or ""
        previousDay = not source.section and dated or nil
        local words = source.words:gsub("|", "||")
        local font = (source.authored or source.questNote) and Font.noteWritten or source.tool and Font.strong or reading
        if source.questNote then AddAuthoredText(rows, source, day, words, font, listHeight)
        elseif source.readOnly then AddReadingText(rows, source, day, words, font, listHeight)
        else AddRow(rows, source, day, words, font) end
    end
    local contentHeight = 0
    for _, row in ipairs(rows) do contentHeight = contentHeight + row.height end
    local viewport = data.editor and 225 or math.min(listHeight, math.max(ROW, contentHeight))
    view.rows:SetSmooth(viewport)
    view.rows:SetData(rows, keep)
    local height = math.ceil(titleTop + view.heading:GetStringHeight() + RULE_GAP + 1 + LIST_GAP
        + searchHeight + viewport + FOOTER)
    view.paper.Mount(view.left, SHEET_TOP, WIDTH, height)
    view.paper.Lay()
end

function History.Open(resolve, beforeOpen, back, questExpanded)
    if not UI.JournalShowing("journey") then return false end
    local data = resolve()
    if not (data and data.name and (#data.rows > 0 or data.subject or data.index or data.sourceView)) then return false end
    local journal = UI.JournalFrame()
    view = view or Build(journal)
    GameTooltip:Hide()
    if copy then ClearCopy() end
    local questID = data.subject and data.subject.kind == "quest" and data.subject.id or nil
    state = { resolve = resolve, beforeOpen = beforeOpen, back = back, questExpanded = questExpanded, questID = questID,
        owner = ns.ownGUID, book = ns.db, generation = ns.wipeGeneration,
        keyboard = data.kit or data.sourceView or questID ~= nil, sourceView = data.sourceView }
    Draw(data)
    view:Show()
    if data.editor and not Pad.Input.Active() then view.editor:SetFocus() end
    EnableKeyboard()
    Pad.Refresh()
    return true
end

function History.Refresh()
    if not state then return end
    local data = Current()
    if not (data and data.name and (#data.rows > 0 or data.subject or data.index or data.sourceView)) then
        if state.sourceView and state.back then return Back() end
        return Close()
    end
    if copy and copy.text ~= copy.current(data) then ClearCopy() end
    Draw(data, true)
    Pad.Refresh()
end

function History.View() return state and view end
function History.RefreshSources() if state and state.sourceView then History.Refresh() end end

-- Nested readings use the same inset and restore the row that opened them.
function History.OpenChild(key, resolve)
    local previous, position = state, state and view.rows.pos
    local function Return()
        if not History.Open(previous.resolve, previous.beforeOpen, previous.back, previous.questExpanded) then
            return Close()
        end
        RestoreRow(key, position, previous.keyboardKey)
        return true
    end
    return History.Open(resolve, nil, previous and Return or nil)
end

function History.Back() return Back() end
History.Close = Close

local function SubjectOwner()
    return Diary.page and Diary.page.ctx and Diary.page.ctx.me or ns.ownGUID
end

local function OpenKeptOuting(page, day, saved)
    if saved.entryRef and Diary.OpenOutingDestination({ outingRef = saved.entryRef }) then return true end
    -- When the original chapter is gone, the dated page still holds the excerpt.
    local entry = page.recap.dates[day]
    if not entry then return false end
    Diary.OpenLevel(entry.index)
    local key = "outing:" .. ns.JournalMemories.OutingRowRef(saved.ref, saved.entryRef) .. ":heading"
    for i, item in ipairs(page.items) do
        if item.memoryKey == key then page.entries:Reveal(i); return true end
    end
    return false
end

local function KeptOuting(owner)
    local page, memories = Diary.page, ns.JournalMemories
    if not (page and page.daily and page.recap) then return end
    local dates = memories.Dates(owner)
    table.sort(dates, function(a, b) return a > b end)
    for _, day in ipairs(dates) do
        if page.recap.dates[day] then
            local outings = memories.Outings(owner, day)
            for i = #outings, 1, -1 do
                local saved = outings[i]
                if saved.kept then
                    return { key = "kept-story", words = L["Read a kept outing"],
                        open = function() return OpenKeptOuting(page, day, saved) end }
                end
            end
        end
    end
end

function History.OpenIndex()
    local owner = SubjectOwner()
    return History.Open(function()
        if SubjectOwner() == owner then
            local data = Diary.SubjectHistory.Index(owner)
            data.index = true
            data.owner = owner
            data.kept = KeptOuting(owner)
            return data
        end
    end)
end

function History.OpenSubject(subject, cursor, back)
    local owner = SubjectOwner()
    return History.Open(function()
        if SubjectOwner() ~= owner then return end
        local data = Diary.SubjectHistory.Reading(owner, subject, cursor)
        if not data and cursor then data = Diary.SubjectHistory.Reading(owner, subject) end
        return data
    end, nil, back)
end

function History.OpenMemoir()
    return History.OpenSubject({ kind = "memoir", id = SubjectOwner() })
end

function History.OpenMilestones()
    local owner, selected = SubjectOwner(), nil
    local filter = "milestone-filter"
    local function Entries()
        if SubjectOwner() == owner then return ns.Milestones.Entries(owner) end
    end

    local function Filter()
        local function Choose(category)
            selected = category
            History.Back()
        end
        return History.OpenChild(filter, function()
            local entries = Entries()
            if not entries then return end
            local choices = { { key = "category:all", tool = true, words = L["All milestones"],
                action = function() Choose(nil) end } }
            local categories, seen = {}, {}
            for _, entry in ipairs(entries) do
                if not seen[entry.category] then
                    categories[#categories + 1], seen[entry.category] = entry.category, true
                end
            end
            table.sort(categories)
            for _, category in ipairs(categories) do
                choices[#choices + 1] = { key = "category:" .. category, tool = true, words = category,
                    action = function() Choose(category) end }
            end
            return { name = L["Filter milestones"], rubric = selected or "", rows = choices, sourceView = true }
        end)
    end

    return History.Open(function()
        local entries = Entries()
        if not entries then return end
        local rows = {}
        local resolve = ns.History.Resolver(owner)
        local firstCategory, multiple = nil, false
        for _, entry in ipairs(entries) do
            firstCategory = firstCategory or entry.category
            multiple = multiple or firstCategory ~= entry.category
            if not selected or entry.category == selected then
                local ref = entry.ref
                local source = ref and resolve(ref)
                local destination = source and not source.hidden and Diary.SourceDestination(owner, ref, source, true)
                rows[#rows + 1] = { key = entry.key, at = entry.at, words = entry.words, readOnly = not destination,
                    sourceLink = destination ~= nil,
                    open = destination and function()
                        local current = resolve(ref)
                        local target = current and not current.hidden and Diary.SourceDestination(owner, ref, current)
                        return target and Diary.OpenOutingDestination(target, true) or false
                    end or nil }
            end
        end
        if #rows == 0 then
            rows[1] = { key = "empty", words = selected and L["No milestones in this category."]
                or L["Milestones will appear here as you reach them."], readOnly = true }
        end
        if multiple or selected then
            table.insert(rows, 1, { key = filter, tool = true, words = L["Filter milestones"], action = Filter })
        end
        return { name = L["Milestones"], rubric = selected or "", rows = rows, sourceView = true,
            returnLabel = L["Back to milestones"] }
    end)
end

function History.Copy(title, current)
    local data = Current()
    local text = data and current(data)
    if not text then return end
    local dialog = StaticPopup_Show(COPY, title)
    local box = dialog and (dialog.EditBox or dialog.editBox)
    if box then
        copy = { box = box, dialog = dialog, text = text, current = current }
        box:SetMultiLine(true)
        box:SetText(text)
        box:SetFocus()
        box:HighlightText()
    end
end

local function Copy()
    return History.Copy(L["Copy this history"], Diary.SubjectHistory.Copy)
end

local function EditQuestNote(data, key, note)
    local owner, subject = data.owner, data.subject
    local function Active()
        return owner == ns.ownGUID and SubjectOwner() == owner and not ns.dbReadOnly
            and (not note or Memories.GetEncounterNote(owner, note.ref) == note)
    end
    local edit = { text = note and note.note, maxBytes = Memories.NOTE_BYTES,
        changed = function() UI.RefreshJourneyPage(false) end }
    function edit.save(text)
        if not Active() then return end
        if note then return text == note.note or Memories.SetEncounterNote(owner, note, text) end
        return Memories.AddQuestNote(owner, subject, subject.label or data.name, text)
    end
    if note then
        function edit.remove()
            if not Active() or not Memories.SetEncounterNote(owner, note, "") then return end
            if History.Back() and state then RestoreRow("quest-note:add", view.rows.pos, state.keyboardKey and "quest-note:add") end
            edit.changed()
        end
    end
    return History.OpenChild(key, function()
        if not Active() then return end
        return { sourceView = true, name = data.name, rows = {}, editor = edit,
            rubric = note and L["Your note"] or L["A new note"] }
    end)
end

local function QuestDetails(rows, data)
    if data.subject.kind ~= "quest" then return end
    local brief = data.questBrief
    local writable = data.owner == ns.ownGUID and not ns.dbReadOnly
    local notes = Memories.QuestNotes(data.owner, data.subject)
    if not (brief or writable or #notes > 0) then return end
    local expanded = state and state.questExpanded
    rows[#rows + 1] = { key = "quest-details", tool = true, words = expanded and L["Hide quest details"] or L["Quest details"],
        action = function()
            state.questExpanded = not state.questExpanded
            History.Refresh()
        end }
    local shown = {}
    for _, note in ipairs(notes) do
        local ref = ns.History.Ref(note, "encounterNotes")
        if ref then shown[ref] = true end
    end
    if not expanded then return shown end
    local noteHeading = #notes > 0 and L["Your notes"] or nil
    if writable then
        local key = "quest-note:add"
        rows[#rows + 1] = { key = key, section = noteHeading, tool = true, words = L["Add a note"],
            action = function() return EditQuestNote(data, key) end }
        noteHeading = nil
    end
    for _, note in ipairs(notes) do
        local key = "quest-note:" .. note.ref
        rows[#rows + 1] = { key = key, section = noteHeading, words = note.note, at = note.at, questNote = true,
            readOnly = not writable, action = writable and function() return EditQuestNote(data, key, note) end or nil }
        noteHeading = nil
    end
    if not brief then return shown end
    local heading = L["Objectives"]
    if brief.summary then
        rows[#rows + 1] = { key = "quest-details:summary", section = heading, words = brief.summary, readOnly = true }
        heading = nil
    end
    for i, objective in ipairs(brief.objectives or {}) do
        local words = objective.required and objective.required > 1
            and Fmt(L["%1$s (%2$d required)"], objective.text, objective.required) or objective.text
        rows[#rows + 1] = { key = "quest-details:objective:" .. i, section = heading, words = words, readOnly = true }
        heading = nil
    end
    if brief.description then
        rows[#rows + 1] = { key = "quest-details:description", section = L["Description"], words = brief.description, readOnly = true }
    end
    return shown
end

-- The view and Copy consume the same immutable written paragraphs. The
-- supporting live memories remain available as links below the reading.
function History.Rows(data)
    if data.index then
        local rows, previous = {}, nil
        for _, row in ipairs(data.rows) do
            local subject, key = row.subject, row.key
            local group = row.section ~= previous and row.section or nil
            if row.detail then group = group and ns.Fmt(L["%1$s, %2$s"], group, row.detail) or row.detail end
            local words = row.memory and row.words .. "\n" .. row.memory or row.words
            rows[#rows + 1] = { key = row.key, words = words, section = group,
                action = function()
                    local position = view.rows.pos
                    History.OpenSubject(subject, nil, function()
                        if not History.OpenIndex() then return false end
                        RestoreRow(key, position)
                        return true
                    end)
                end }
            previous = row.section
        end
        if data.kept then table.insert(rows, 1, data.kept) end
        if data.owner == ns.ownGUID then
            table.insert(rows, 1, { key = "kits", words = L["My kit then"], tool = true,
                action = function() return Diary.KitPages.OpenIndex("kits") end })
        end
        if #rows == 0 then rows[1] = { key = "empty", words = L["No histories yet."] } end
        return rows
    end
    if not data.subject then return data.rows end
    local rows, shown = {}, {}
    local resolve = ns.History.Resolver(data.owner)
    local function Open(ref)
        return function() return Diary.SubjectHistory.OpenSource(data.owner, ref, data.subject) end
    end
    if data.edition then
        rows[#rows + 1] = { key = "copy", tool = true, words = L["Copy this history"], action = Copy }
    end
    if state and state.writing then
        rows[#rows + 1] = { key = "write", words = L["Writing history…"] }
    elseif data.writable then
        local function Write()
            local reading, current = Current(), state
            if not (reading and reading.writable and current and not current.writing) then return end
            current.writing = true
            History.Refresh()
            local function Active() return state == current end
            local function Done(success)
                if not Active() then return end
                current.writing = nil
                if not success then ns.Print(L["This history changed. Try writing it again."]) end
                History.Refresh()
            end
            if not Diary.SubjectHistory.Write(reading.owner, reading.subject, Active, Done)
                and current.writing then Done(false) end
        end
        local label = data.edition and L["Continue this history"] or L["Write this history"]
        rows[#rows + 1] = { key = "write", tool = true, words = label, action = Write }
    end
    local questNotes = QuestDetails(rows, data)
    for _, line in ipairs(Diary.SubjectHistory.Lines(data)) do
        if not (questNotes and questNotes[line.source]) then
            local source = line.block and ItemLinks.FromBlock(data.owner, line.block, resolve)
            local linked, items = ItemLinks.Render(line.words:gsub("|", "||"), source)
            rows[#rows + 1] = { key = "reading:" .. line.key, section = line.section, words = line.words,
                linked = linked, itemLinks = items, open = line.source and Open(line.source) or nil }
        end
        if line.source then shown[line.source] = true end
    end
    for _, row in ipairs(data.rows) do
        if not shown[row.key] then
            local source = not row.authored and row.source and resolve(row.source)
            local linked, items
            if source and not source.hidden then
                linked, items = ItemLinks.Render(row.words:gsub("|", "||"), { [source.record] = true })
            end
            rows[#rows + 1] = { key = "memory:" .. row.key, at = row.at, words = row.words,
                linked = linked, itemLinks = items, open = row.source and Open(row.source) or nil }
        end
    end
    if data.cursor then
        rows[#rows + 1] = { key = "more", tool = true, words = L["More memories"], action = function()
            local back = state.back
            return History.OpenSubject(data.subject, data.cursor, back)
        end }
    end
    if #rows == 0 then rows[1] = { key = "empty", words = L["No memories here yet."] } end
    return rows
end

local function Ordered(rows)
    table.sort(rows, function(a, b)
        if a.at ~= b.at then return a.at < b.at end
        return a.key < b.key
    end)
    return rows
end

local function At(key, at, words, mapID, subZone)
    local destination = words and Diary.OutingDestination(at)
    if not destination then return end
    destination.mapID, destination.subZone = mapID, subZone
    return { key = key, at = at, words = words, open = function() return Diary.OpenOutingDestination(destination) end }
end

function History.Person(guid, before)
    local name = ns.Diary.IsDiary(guid) and ns.Characters.FullName(guid)
    if not name then return end
    local owner, rows, seen = ns.ownGUID, {}, {}
    local function Keep(at, words)
        if type(at) ~= "number" then return end
        local entry, k = Diary.OutingAt(at)
        if not entry then return end
        local outing = entry.outings[k]
        local ref = ns.JourneyDays.OutingRef(outing) or outing.from
        if outing.from < before and not seen[ref] then
            local link = At("person:" .. ref, at, words)
            if link then rows[#rows + 1], seen[ref] = link, true end
        end
    end
    local encounters = ns.Interactions.For(guid) or {}
    for i = #encounters, 1, -1 do
        local row = encounters[i]
        local kind = row.me == owner and ns.Rows.PastEncounter(row)
        if kind then
            local words = kind.activity == "trade" and L["Traded together"] or kind.text(row, guid)
            Keep(row.time, words)
        end
        if #rows >= LIMIT then return { name = name, rows = Ordered(rows) } end
    end
    for _, item in ipairs(ns.Timeline.For(guid)) do
        local visit, match = item.visit, item.match
        local session = item.session
        local at, words
        if visit and visit.me == owner and visit.name then
            at, words = visit.startedAt, Fmt(L["Grouped in %s"], visit.name)
        elseif match and match.me == owner and match.mapName then
            if item.side == "with" then at, words = match.startedAt, Fmt(L["On the same side in %s"], match.mapName) end
            if item.side == "against" then at, words = match.startedAt, Fmt(L["On opposing sides in %s"], match.mapName) end
        elseif session and session.me == owner and item.participant then
            local spans = ns.Sessions.NearStretches(session, item.participant)
            if spans and spans[1] then at, words = spans[1][1], L["Spent time together"] end
        end
        Keep(at, words)
        if #rows >= LIMIT then break end
    end
    return { name = name, rows = Ordered(rows) }
end

function History.Place(mapID, before, subZone)
    local page = Diary.page
    local map = ns.MapName(mapID)
    local name = subZone or map
    if not (name and page and page.daily and page.days) then return end
    local rows, notes = {}, {}
    local owner = page.ctx.me
    for i = #page.days.entries, 1, -1 do
        local entry = page.days.entries[i]
        if entry.day < before then
            for k = #entry.outings, 1, -1 do
                local outing = entry.outings[k]
                local dated = ns.JourneyDays.ChapterDate(entry, outing)
                local at = ns.JourneyDays.PlaceAt(dated, mapID, subZone)
                if at then
                    local ref = ns.JourneyDays.OutingRef(outing) or outing.from
                    local key = "place:" .. ref
                    if dated.from ~= outing.from then key = key .. ":" .. entry.day end
                    local link = At(key, at, Fmt(L["Visited %s."], name), mapID, subZone)
                    if link then rows[#rows + 1] = link end
                end
            end
            local memory = not subZone and ns.JournalMemories.Get(owner, entry.day, mapID)
            if memory and (memory.note or memory.nextNote) then
                local day = entry.day
                local nextTime = not memory.note
                notes[#notes + 1] = { key = "note:" .. day, at = day, words = nextTime and L["Note for next time"] or L["Your note"],
                    open = function()
                        local current = page.recap.dates[day]
                        if not current then return false end
                        Diary.OpenLevel(current.index)
                        local key = tostring(mapID) .. (nextTime and ":next-note" or ":note")
                        for row, item in ipairs(page.items) do
                            if item.memoryKey == key then page.entries:Reveal(row); break end
                        end
                        return true
                    end }
            end
            if #rows + #notes >= LIMIT then break end
        end
    end
    for _, row in ipairs(notes) do rows[#rows + 1] = row end
    return { name = name, rows = Ordered(rows) }
end

-- Item providers already know whether these endpoints refer to the same
-- copy. The inset never joins item names or type IDs on its own.
function History.Item(name, checkpoints)
    local rows = {}
    for _, point in ipairs(checkpoints) do
        local link = At(point.key, point.at, point.words)
        if link then rows[#rows + 1] = link end
    end
    return { name = name, rows = Ordered(rows) }
end

local RECALL_WORDS = {
    nextNote = L["Read your note for next time (%1$s, %2$s)"],
    placeNote = L["Read your place note (%1$s, %2$s)"],
    placeKept = L["Read your keepsake (%1$s, %2$s)"],
    outingNote = L["Read your outing note (%1$s, %2$s)"],
    outingKept = L["Read your kept outing (%1$s, %2$s)"],
    visit = L["Read an earlier visit (%1$s, %2$s)"],
    grouped = L["Read when you grouped, %s"],
    together = L["Read when you were together, %s"],
    traded = L["Read when you traded, %s"],
    itemNote = L["Read your item note, %s"],
    found = L["Read when you found this item, %s"],
    had = L["Read when you had this item, %s"],
    received = L["Read when you received this item, %s"],
    worn = L["Read when you wore this item, %s"],
    made = L["Read when you made this item, %s"],
}
local TYPE_WORDS = {
    found = L["Read when you found an item of this type, %s"],
    had = L["Read when you had an item of this type, %s"],
    received = L["Read when you received an item of this type, %s"],
    worn = L["Read when you wore an item of this type, %s"],
    made = L["Read when you made an item of this type, %s"],
}

function History.RecallWords(candidate)
    local key = candidate.reason
    local day = Format.DayMonth(candidate.day, ns.Now())
    if candidate.work then
        local work = candidate.work
        return Fmt(L["I worked on “%1$s” here on %2$s. My log showed %3$d/%4$d for “%5$s” then and shows %6$d/%4$d now."],
            work.title:gsub("|", "||"), day, work.thenHave, work.need, work.label:gsub("|", "||"), work.nowHave)
    end
    if candidate.kind == "place" then
        local place = candidate.scope == "landmark" and candidate.subZone or ns.MapName(candidate.mapID)
        return place and Fmt(RECALL_WORDS[key], place:gsub("|", "||"), day)
    end
    return Fmt(candidate.scope == "type" and TYPE_WORDS[key] or RECALL_WORDS[key], day)
end

local function RevealMemory(key)
    if not key then return end
    local page = Diary.page
    for i, item in ipairs(page.items or {}) do
        if item.memoryKey == key then
            page.entries:Reveal(i)
            local scope = Pad.Input.Active() and Pad.Scope("yourdiary")
            if scope and scope.focus then scope.focus:Focus("memory:" .. key, "left") end
            return
        end
    end
end

function History.OpenRecall(candidate, recompute)
    local fresh = recompute()
    if not ns.DiaryRecall.Same(candidate, fresh) then
        ns.Print(L["This diary entry is no longer available."])
        return false
    end
    local key, opened
    if fresh.ref then
        local destination = Diary.OutingDestination(fresh.at)
        local trail = Diary.page.outingTrail
        if fresh.work and trail and trail[#trail] then trail[#trail].placeSource = fresh end
        opened = destination and destination.outingRef == fresh.ref and Diary.OpenOutingDestination(destination, true)
        if fresh.attachment then
            key = "outing:" .. fresh.attachment .. (fresh.reason == "outingNote" and ":note" or ":kept:1")
        end
    else
        opened = Diary.OpenRecallDay(fresh.day)
        if fresh.reason == "itemNote" then key = "item:" .. fresh.itemGUID .. ":note"
        elseif fresh.reason == "nextNote" then key = fresh.mapID .. ":next-note"
        elseif fresh.reason == "placeNote" then key = fresh.mapID .. ":note"
        elseif fresh.reason == "placeKept" then key = fresh.mapID .. ":kept:1" end
    end
    if opened then RevealMemory(key); return true end
    ns.Print(L["This diary entry is no longer available."])
    return false
end

function History.FollowRecall(candidate, recompute, returnLabel, resume)
    return Diary.FollowOutingLink(function() return History.OpenRecall(candidate, recompute) end, returnLabel, resume)
end

function History.HideRecall(candidate, recompute)
    local fresh = recompute()
    return ns.DiaryRecall.Same(candidate, fresh) and ns.DiaryRecall.Hide(fresh) or false
end

local function Reveal(item)
    if not item.index then return end
    view.rows:Reveal(item.index)
    local row = view.rows:RowOf(item.index)
    ItemLinks.PadFocus(row)
    item.frame, item.words = row, row and row.words
end

Pad.RegisterScope("memoryHistory", {
    layer = 36,
    host = function() return UI.Journal.journal end,
    active = function() return state ~= nil end,
    build = function(f)
        f:Group("pages", { mode = "list", reveal = Reveal })
        if view.searchSpec then
            f:Add("pages", { key = "search", frame = view.search.holder, search = view.search,
                press = function() view.search:SetFocus() end,
                prompt = { "PAD1", L["Search"], main = true } })
        end
        if view.editorSpec then
            f:Add("pages", { key = "editor", frame = view.form.noteScroll, editbox = view.editor,
                press = function() view.editor:SetFocus() end,
                prompt = { "PAD1", L["Write"], main = true } })
            f:Add("pages", { key = "save", frame = view.save, words = view.save.label,
                prompt = { "PAD1", L["Save"], main = true } })
            if view.remove:IsShown() then
                f:Add("pages", { key = "remove", frame = view.remove, words = view.remove.label,
                    prompt = { "PAD1", L["Delete this note"], main = true } })
            end
        end
        for i, item in ipairs(view.rows.data) do
            local key = item.key
            f:Add("pages", { key = key, index = i, readOnly = item.readOnly, press = function()
                if view.searchSpec and view.search:HasFocus() then view.search:ClearFocus() end
                if item.readOnly then return end
                if not item.itemLinks then return Follow(key) end
                local actions = item.open and { { label = L["Read the source"], press = function()
                    Pad.Menu.Close()
                    Follow(key)
                end } }
                return ItemLinks.Choose(view.rows:RowOf(i), item.itemLinks, actions)
            end })
        end
        f:Add("pages", { key = "close", frame = view.back, words = view.back.label })
    end,
    back = function()
        local box = view.editorSpec and view.editor or view.searchSpec and view.search
        if box and box:HasFocus() then box:ClearFocus(); return true end
        return Back()
    end,
    legend = function(scope)
        local item = scope.focus and scope.focus:Current()
        local back = view.editorSpec and L["Cancel"] or state and state.back and L["Back"] or L["Close"]
        if item and item.readOnly then return { { "PAD2", back } } end
        local action = item and item.key == "close" and back or L["Open"]
        return { item and item.prompt or { "PAD1", action, main = true }, { "PAD2", back } }
    end,
})

ns.On("SD_JOURNAL_BUILT", function(_, journal) journal:HookScript("OnHide", Close) end)
ns.On("SD_MEMORABLE_JOURNAL_TURNED", function(_, page) if page ~= "journey" then Close() end end)
ns.On("SD_DIARY_CHANGED", History.Refresh)
ns.On("SD_MEMORABLE_INVALIDATED", History.Refresh)
ns.On("PLAYER_REGEN_DISABLED", EnableKeyboard)
ns.On("PLAYER_REGEN_ENABLED", EnableKeyboard)
Pad.Input.OnChange(function(active)
    if active and state and state.keyboardKey then MarkKeyboardRow(nil) end
end)
ns.On("SD_QUEST_BRIEF_CHANGED", function(_, id)
    if state and state.questID == id then History.Refresh() end
end)
ns.On("SD_DIARY_VIEW_INVALIDATED", function(_, owner)
    if owner and owner ~= SubjectOwner() then return end
    ClearCopy()
    local current = state
    if current then ns.After(0, function() if state == current then History.Refresh() end end) end
end)
ns.RegisterStore("copy subject history", ClearCopy)
