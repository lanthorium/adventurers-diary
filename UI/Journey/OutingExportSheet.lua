-- The choices last for this opening of this outing. Only text that has
-- already been shown in the preview may go into the local copy box.
local _, ns = ...
local UI, Style, L = ns.UI, ns.Style, ns.L
local Diary, Pad, FONT = UI.YourDiary, UI.Pad, Style.FONT
local W, H, M, OPTIONS = 650, 404, 24, 184
local PREVIEW_X, PREVIEW_Y, INSET = M + OPTIONS + 22, 76, 8
local PREVIEW_W, PREVIEW_H = W - PREVIEW_X - M - 16, H - PREVIEW_Y - 95
local TEXT_W = PREVIEW_W - 2 * INSET
local fields = {
    { "details", L["Activity details"] }, { "names", L["Player names"] },
    { "notes", L["My notes"] }, { "times", L["Exact times"] },
    { "locations", L["Precise locations"] },
}
local view, state

local function Close()
    if not state then return end
    state = nil
    Diary.ClearExportCopy()
    view.text:SetText("")
    view:EnableKeyboard(false)
    view:Hide()
    Pad.Refresh()
end

local function Paint(text, expires)
    -- A player's literal pipe is text even when followed by a WoW escape.
    view.text:SetText((text:gsub("|", "||")))
    local height = math.max(PREVIEW_H, math.ceil(view.text:GetStringHeight()) + 4)
    view.body:SetHeight(height)
    view.bar:SetMinMaxValues(0, height - PREVIEW_H)
    local offset = state.text and math.min(view.scroll:GetVerticalScroll(), height - PREVIEW_H) or 0
    view.bar:SetValue(offset)
    view.scroll:SetVerticalScroll(offset)
    view.bar:SetShown(height > PREVIEW_H)
    for _, field in ipairs(fields) do view.options[field[1]]:Refresh() end
    view.noteHint:SetShown(state.choices.notes == true)
    state.text = text
    state.data, state.route = ns.dataVersion, ns.Journey.version
    state.seen, state.revision = ns.seenVersion, ns.History.InvalidationRevision()
    state.retention, state.expires = ns.BufferDays(), expires
end

local function Refresh()
    if not state then return end
    local text, expires = Diary.OutingExport.Render(state.token, state.choices)
    if not text then Close(); return end
    if state.text ~= text then Diary.ClearExportCopy() end
    Paint(text, expires)
    Pad.Refresh()
    return text
end

local function Fresh()
    return state.data == ns.dataVersion and state.route == ns.Journey.version
        and state.seen == ns.seenVersion and state.revision == ns.History.InvalidationRevision()
        and state.retention == ns.BufferDays() and (not state.expires or ns.Now() <= state.expires)
end

local function Copy()
    if not state then return end
    local text, expires = Diary.OutingExport.Render(state.token, state.choices)
    if not text then Close(); return end
    if state.text ~= text then
        Diary.ClearExportCopy()
        Paint(text, expires)
        ns.Print(L["This outing changed. Read the updated preview before copying."])
        return
    end
    if not Fresh() then Paint(text, expires) end
    local selected = state
    Diary.ShowOutingCopy(L["Copy the selected text"], text, state.token.owner, nil, function(checkSource)
        if state ~= selected or not Diary.OutingExport.Current(selected.token) or not Fresh() then return false end
        if checkSource then
            local fresh, deadline = Diary.OutingExport.Render(selected.token, selected.choices)
            if not fresh then Close(); return false end
            if fresh ~= text then
                Paint(fresh, deadline)
                ns.Print(L["This outing changed. Read the updated preview before copying."])
                return false
            end
        end
        return true
    end)
end

local function CheckSelection()
    if not state then return end
    if not Diary.OutingExport.Current(state.token) then return Close() end
    if not Fresh() then Refresh() end
end

local function Scroll(delta)
    local _, limit = view.bar:GetMinMaxValues()
    view.bar:SetValue(math.max(0, math.min(limit, view.scroll:GetVerticalScroll() + delta)))
end

local function Keyboard(_, key)
    if not state or (InCombatLockdown and InCombatLockdown()) then return end
    local active = not Pad.Input.Active() and Pad.Top() == Pad.Scope("outingExport")
        and not IsControlKeyDown() and not IsAltKeyDown()
    local direction = key == "UP" and -1 or key == "DOWN" and 1
        or key == "TAB" and (IsShiftKeyDown() and -1 or 1)
    local press = key == "ENTER" or key == "NUMPADENTER" or key == "SPACE"
    local page = key == "PAGEUP" and -1 or key == "PAGEDOWN" and 1
    view:SetPropagateKeyboardInput(not (active and (direction or press or page or key == "ESCAPE")))
    if not active then return end
    if key == "ESCAPE" then return Close() end
    if page then return Scroll(page * (PREVIEW_H - 20)) end
    if direction then
        local index = state.keyboard or (direction == 1 and 0 or 1)
        state.keyboard = (index - 1 + direction) % #view.controls + 1
        view.marker:ClearAllPoints()
        view.marker:SetPoint("RIGHT", view.controls[state.keyboard], "LEFT", -3, 0)
        view.marker:Show()
    elseif press and state.keyboard then
        view.controls[state.keyboard]:Click()
    end
end

local function EnableKeyboard()
    if not view then return end
    local enabled = state ~= nil and not (InCombatLockdown and InCombatLockdown())
    view:EnableKeyboard(enabled)
    if enabled then view:SetPropagateKeyboardInput(true) end
end

local function Build()
    local book = UI.JournalFrame().book
    local sheet, paper = UI.LooseSheet(book, W, H, { formHeader = 47, straight = true, level = 85, scrim = book })
    local surface = sheet.sheet
    local function Words(font, value, x, y, width)
        local words = Style.Text(surface, font)
        words:SetWidth(width)
        words:SetWordWrap(true)
        words:SetPoint("TOPLEFT", surface, "TOPLEFT", x, -y)
        words:SetText(value)
        words:Show()
        return words
    end
    Words(FONT.page, L["Export this outing"], M, 16, W - M * 2)
    Words(FONT.headingRubric, L["Include"], M, 53, OPTIONS)
    Words(FONT.headingRubric, L["Preview"], PREVIEW_X, 53, PREVIEW_W)
    sheet.controls, sheet.options = {}, {}
    local y = PREVIEW_Y
    for _, field in ipairs(fields) do
        local key = field[1]
        local box = Style.Checkbox(surface, OPTIONS, field[2],
            function() return state and state.choices[key] end, function(on)
                if state then state.choices[key] = on; Refresh() end
            end)
        box:SetPoint("TOPLEFT", surface, "TOPLEFT", M, -y)
        box:SetHeight(math.max(22, box.height))
        box:Show()
        sheet.options[key] = box
        sheet.controls[#sheet.controls + 1] = box
        y = y + box:GetHeight() + 6
    end
    sheet.noteHint = Words(FONT.small, L["Your notes are copied as written, including any names or places you mention."],
        M, y + 2, OPTIONS)

    local scroll = CreateFrame("ScrollFrame", nil, surface)
    scroll:SetSize(TEXT_W, PREVIEW_H)
    scroll:SetPoint("TOPLEFT", surface, "TOPLEFT", PREVIEW_X + INSET, -PREVIEW_Y)
    local body = CreateFrame("Frame", nil, scroll)
    body:SetSize(TEXT_W, PREVIEW_H)
    local text = Style.Text(body, FONT.reading)
    text:SetWidth(TEXT_W)
    text:SetWordWrap(true)
    text:SetNonSpaceWrap(true)
    text:SetPoint("TOPLEFT")
    scroll:SetScrollChild(body)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta) Scroll(-delta * 42) end)
    body:Show()
    text:Show()
    scroll:Show()
    local bar = CreateFrame("Slider", nil, surface)
    bar:SetSize(UI.SCROLLBAR_WIDTH, PREVIEW_H)
    bar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 3, 0)
    bar:SetOrientation("VERTICAL")
    UI.BookScrollbar(bar)
    bar:SetScript("OnValueChanged", function(_, value) scroll:SetVerticalScroll(value) end)
    sheet.scroll, sheet.body, sheet.text, sheet.bar = scroll, body, text, bar

    local field = surface:CreateTexture(nil, "BACKGROUND")
    field:SetPoint("TOPLEFT", scroll, "TOPLEFT", -INSET, INSET)
    field:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", INSET / 2, -INSET)
    field:SetColorTexture(unpack(Style.STATIONERY.field))
    Style.Hairline(surface, "BORDER", nil, 0.26, field)

    Words(FONT.small, L["To add a screenshot, copy the text and open Tools/OutingExport.html in the addon folder."],
        M, H - 76, W - M * 2)
    sheet.copy = Style.Link(surface, FONT.strong, Copy)
    Style.JournalAction(sheet.copy, true)
    sheet.copy:SetText(L["Copy text"])
    sheet.copy:SetPoint("BOTTOMRIGHT", surface, "BOTTOMRIGHT", -M, 16)
    sheet.close = Style.Link(surface, FONT.body, Close)
    sheet.close:SetText(L["Close"])
    sheet.close:SetPoint("BOTTOMLEFT", surface, "BOTTOMLEFT", M, 16)
    for _, button in ipairs({ sheet.copy, sheet.close }) do
        button:Show()
        sheet.controls[#sheet.controls + 1] = button
    end
    sheet.marker = surface:CreateTexture(nil, "OVERLAY")
    sheet.marker:SetSize(3, 16)
    sheet.marker:SetColorTexture(unpack(Style.RUBRIC))
    sheet:SetScript("OnKeyDown", Keyboard)
    sheet:SetScript("OnUpdate", CheckSelection)
    paper.Fall(nil, 0, { dx = 0, dy = 0 })
    paper.Lay()
    sheet:Hide()
    return sheet
end

function Diary.OutingExportItem(page, entry)
    local token = Diary.OutingExport.Capture(page, entry)
    if not token then return end
    return { key = "export-outing", text = L["Export this outing"], action = function()
        if not Diary.OutingExport.Current(token) then return end
        Close()
        state = { token = token, choices = {} }
        view = view or Build()
        view.marker:Hide()
        if not Refresh() then return end
        view:Show()
        EnableKeyboard()
        Pad.Opened(view)
    end }
end

Pad.RegisterScope("outingExport", {
    layer = 42, host = function() return view end,
    active = function() return state and Pad.Owns(view) end,
    build = function(f)
        f:Group("export", { mode = "list" })
        for _, field in ipairs(fields) do
            local key = field[1]
            local box = view.options[key]
            f:Add("export", { key = key, frame = box, words = box.label, encloses = box.tick })
        end
        if view.bar:IsShown() then
            f:Add("export", { key = "preview", frame = view.scroll, plain = true,
                step = function(dir) Scroll((dir == "LEFT" and -1 or 1) * (PREVIEW_H - 20)); return true end,
                press = function() Scroll(PREVIEW_H - 20) end })
        end
        for _, key in ipairs({ "copy", "close" }) do
            f:Add("export", { key = key, frame = view[key], words = view[key].label })
        end
    end,
    back = function() Close(); return true end,
    legend = function(scope)
        local item = scope.focus and scope.focus:Current()
        if item and item.key == "preview" then
            return { { { "PADDLEFT", "PADDRIGHT" }, L["Scroll preview"], main = true }, { "PAD2", L["Close"] } }
        end
        local box = item and view.options[item.key]
        local label = box and (box:GetChecked() and L["Untick"] or L["Tick"]) or
            (item and item.key == "copy" and L["Copy text"] or L["Close"])
        return { { "PAD1", label, main = true }, { "PAD2", L["Close"] } }
    end,
})

ns.On("SD_JOURNAL_BUILT", function(_, journal) journal:HookScript("OnHide", Close) end)
ns.On("SD_MEMORABLE_JOURNAL_TURNED", function(_, tab) if tab ~= "journey" then Close() end end)
ns.On("SD_DIARY_FACTS_CHANGED", function(_, owner)
    if state and owner == state.token.owner then Refresh() end
end)
ns.On("SD_DIARY_VIEW_INVALIDATED", function(_, owner)
    if state and (not owner or owner == state.token.owner) then Close() end
end)
ns.On("PLAYER_REGEN_DISABLED", EnableKeyboard)
ns.On("PLAYER_REGEN_ENABLED", EnableKeyboard)
Pad.Input.OnChange(function()
    if state then state.keyboard = nil; view.marker:Hide() end
end)
ns.RegisterStore("outing export preview", Close)
