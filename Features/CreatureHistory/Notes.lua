-- The same note opens from a remembered target, the picker, or its profile.
local _, ns = ...
local UI, Style, L = ns.UI, ns.Style, ns.L
local Creatures = UI.Journal.Creatures
local FONT, Pad = Style.FONT, UI.Pad
local PANEL, WIDTH, HEIGHT, MARGIN = "AdventurersDiaryCreatureNoteFrame", 440, 350, 28
local sheet

local function Current(context)
    return context and ns.db == context.book and ns.ownGUID == context.owner
        and ns.wipeGeneration == context.generation and ns.CreatureHistory.Note(context.key) == context.text
end

local function Build()
    local panel = UI.Chrome.Panel(PANEL, WIDTH, HEIGHT, nil, { bare = true, closeOutset = -10 })
    UI.Scale.Register(panel, WIDTH, HEIGHT)
    Style.JournalSheet(panel)
    Style.JournalClose(panel.close)
    panel.close:SetFrameLevel(panel:GetFrameLevel() + 3)
    ns.On("SD_PAPER_CHANGED", function() panel:ApplyGrain() end)

    panel.width = WIDTH - 2 * MARGIN
    panel.title = Style.Text(panel, FONT.titleSmall)
    panel.title:SetWidth(panel.width - 22)
    panel.title:SetWordWrap(true)
    panel.title:SetNonSpaceWrap(true)
    panel.title:SetMaxLines(3)
    panel.title:SetPoint("TOPLEFT", MARGIN, -MARGIN)

    panel.count = Style.Text(panel, FONT.small)
    panel.count:SetPoint("BOTTOMRIGHT", -MARGIN, 55)
    panel.feedback = Style.Text(panel, FONT.body)
    panel.feedback:SetWidth(panel.width - 80)
    panel.feedback:SetWordWrap(true)
    panel.feedback:SetPoint("BOTTOMLEFT", MARGIN, 55)
    panel.box = UI.Entry.NoteField(panel, nil, L["What would you like to remember?"])
    panel.noteField:SetPoint("TOPLEFT", panel.title, "BOTTOMLEFT", 0, -16)
    panel.noteField:SetPoint("BOTTOMRIGHT", -MARGIN, 94)
    panel.noteScroll:Show()
    panel.box:Show()

    panel.save = Style.Link(panel, FONT.strong, function()
        local context = panel.context
        if Current(context) and ns.CreatureHistory.Remember(context.creature, panel.box:GetText()) then
            Style.PlaySound("write")
            panel:Hide()
        else
            panel.feedback:SetText(L["Couldn’t save the note. Copy your text, then reopen it."])
        end
    end)
    Style.JournalAction(panel.save, true)
    panel.save:SetPoint("RIGHT", panel, "BOTTOMRIGHT", -MARGIN, 36)
    panel.save:Show()

    panel.cancel = Style.Link(panel, FONT.body, function() panel:Hide() end)
    panel.cancel:SetText(L["Cancel"])
    panel.cancel:SetHeight(24)
    panel.cancel:SetPoint("RIGHT", panel.save, "LEFT", -16, 0)
    panel.cancel:Show()

    panel.forget = Style.Link(panel, FONT.body, function()
        local context = panel.context
        if not (Current(context) and context.text) then return end
        local function Forget()
            if panel.context == context and Current(context) and ns.CreatureHistory.ForgetNote(context.key) then
                panel:Hide()
            end
        end
        if context.text == "" then
            Forget()
        else
            UI.Dialog.Confirm(L["Stop remembering this creature and delete its note?\n\nThis cannot be undone."], Forget)
        end
    end)
    panel.forget:SetText(L["Forget this creature"])
    panel.forget:SetHeight(24)
    panel.forget:SetPoint("LEFT", panel, "BOTTOMLEFT", MARGIN, 36)

    panel:HookScript("OnHide", function()
        panel.box:ClearFocus()
        panel.context = nil
    end)
    return panel
end

function Creatures.OpenNote(creature)
    if not ns.ownGUID or ns.dbReadOnly then return end
    sheet = sheet or Build()
    local history = ns.CreatureHistory
    local key = history.Key(creature.npcID or creature.key)
    local context = sheet.context
    local same = Current(context) and history.Key(context.key) == key
    if not same and context and sheet.box:GetText() ~= (context.text or "") then
        sheet.feedback:SetText(L["Save or cancel this note before opening another."])
    elseif not same then
        local text = history.Note(key)
        local known = history.Get(key)
        sheet.context = { creature = creature, key = key, text = text,
            book = ns.db, owner = ns.ownGUID, generation = ns.wipeGeneration }
        local name = (known and known.name) or creature.name or L["Unknown creature"]
        sheet.title:SetText(name:gsub("|", "||"))
        sheet.box:SetNoteLimit(text and #text)
        sheet.box:SetValue(text)
        sheet.noteScroll:SetVerticalScroll(0)
        sheet.feedback:SetText("")
        sheet.save:SetText(text and L["Save"] or L["Remember this"])
        sheet.forget:SetShown(text ~= nil)
        sheet:Show()
    else
        sheet.feedback:SetText("")
    end
    sheet:Raise()
    if not Pad.Input.Active() then sheet.box:SetFocus() end
    Pad.Opened(sheet)
end

local scope = {
    layer = 50,
    host = function() return sheet end,
    active = function() return Pad.Owns(sheet) end,
}

function scope.build(f)
    f:Group("note", { mode = "list" })
    local controls = Pad.Controls
    scope.set = controls.Add(f, "note", controls.Find(sheet), { level = sheet:GetFrameLevel() + 30 })
    local opening = Pad.Opening(sheet)
    if opening == scope.opening then return end
    scope.opening = opening
    f:Within("note")
    for _, item in ipairs(scope.set.items) do
        if item.control == sheet.box then
            f:Remember("note", item.key)
            break
        end
    end
end

function scope.back()
    if scope.set and scope.set.Writing() then scope.set.LetGo() else sheet:Hide() end
    return true
end

function scope.legend()
    local item = scope.focus and scope.focus:Current()
    if not item then return {} end
    local back = scope.set and scope.set.Writing() and L["Stop writing"] or L["Cancel"]
    return { Pad.Controls.Prompt(item), { "PAD2", back } }
end

Pad.RegisterScope("creature-note", scope)
