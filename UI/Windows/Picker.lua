-- The "Remember this" picker (DIA-3, DIA-4).
--
-- Opened by the slash command. One click opens a page for a player or
-- creature; confirming on that page remembers them.
--
-- It must work in combat, so it does no work that combat forbids: no secure
-- frames, no protected calls, and every identity read goes through the same
-- gates the rest of the addon uses.

local addonName, ns = ...

local L, Style = ns.L, ns.Style
local FONT = Style.FONT

local MAX_ROWS = 12
local SHEET = { width = 400, margin = 24, header = 52, rowsTop = 64, footer = 36 }
local ROW_HEIGHT = Style.ROW_HEIGHT

local picker

local function BuildRow(panel, index)
    local row = CreateFrame("Button", nil, panel)
    row:SetSize(SHEET.width - 2 * SHEET.margin, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", SHEET.margin, -SHEET.rowsTop - (index - 1) * ROW_HEIGHT)

    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(Style.INK[1], Style.INK[2], Style.INK[3], Style.HOVER_ALPHA)

    row.name = Style.Text(row, FONT.strong)
    row.name:SetPoint("LEFT", 4, 0)
    row.name:SetPoint("RIGHT", -136, 0)
    row.name:SetWordWrap(false)

    row.why = Style.Text(row, FONT.secondary)
    row.why:SetPoint("RIGHT", -4, 0)
    row.why:SetWidth(124)
    row.why:SetWordWrap(false)
    row.why:SetJustifyH("RIGHT")
    Style.Tooltip(row, function(self)
        if self.key then return Style.TipList(self.name:GetText(), { self.why:GetText() }) end
    end)

    row:SetScript("OnClick", function(self)
        if not self.key then return end
        ns.UI.ClosePicker()

        if self.creature then
            ns.UI.Journal.Creatures.OpenNote(self.creature)
        elseif ns.Diary.IsDiary(self.guid) then
            ns.UI.ShowEntry(self.guid)
        else
            ns.UI.Remember(self.guid, { unit = self.unit, source = "picker" })
        end
    end)

    return row
end

local function Build()
    local width, margin = SHEET.width, SHEET.margin
    local height = SHEET.rowsTop + MAX_ROWS * ROW_HEIGHT + SHEET.footer
    local panel = ns.UI.Chrome.Panel("AdventurersDiaryPickerFrame", width, height, nil,
        { bare = true, closeOutset = -10 })
    ns.UI.Scale.Register(panel, width, height)
    Style.JournalSheet(panel, SHEET.header)
    Style.JournalClose(panel.close)
    panel.close:SetFrameLevel(panel:GetFrameLevel() + 3)
    ns.On("SD_PAPER_CHANGED", function() panel:ApplyGrain() end)

    panel.heading = Style.Text(panel, FONT.page)
    panel.heading:SetPoint("TOPLEFT", margin, -17)
    panel.heading:SetPoint("TOPRIGHT", panel.close, "TOPLEFT", -8, -7)
    panel.heading:SetWordWrap(false)
    panel.heading:SetText(L["Remember this"])

    panel.rows = {}
    for i = 1, MAX_ROWS do
        panel.rows[i] = BuildRow(panel, i)
    end

    panel.empty = Style.Text(panel, FONT.faded)
    panel.empty:SetPoint("TOPLEFT", margin, -SHEET.rowsTop)
    panel.empty:SetWidth(width - 2 * margin)
    panel.empty:SetText(L["Target a player or creature to remember them."])

    panel.hint = Style.Text(panel, FONT.small)
    panel.hint:SetText(L["Choose a player or creature to remember."])
    panel.hint:SetPoint("BOTTOMLEFT", margin, 14)
    panel.hint:SetWidth(width - 2 * margin)

    return panel
end

local function Refresh()
    if not picker then return end

    local candidates = ns.Candidates()
    local shown = math.min(MAX_ROWS, #candidates)
    picker:SetHeight(SHEET.rowsTop + math.max(2, shown) * ROW_HEIGHT + SHEET.footer)

    for i = 1, MAX_ROWS do
        local row = picker.rows[i]
        local candidate = candidates[i]

        if candidate then
            row.guid = candidate.guid
            row.unit = candidate.unit
            row.creature = candidate.creature
            row.key = candidate.guid or ("creature:" .. candidate.creature.npcID)

            local marker = candidate.inDiary and " *" or ""
            local name = candidate.name:gsub("|", "||")
            if candidate.guid then name = ns.UI.Format.ClassColor(candidate.guid) .. name .. "|r" end
            row.name:SetText(Style.Inkify(name) .. marker)
            row.why:SetText(candidate.why)
            row:Show()
        else
            row.guid, row.unit, row.creature, row.key = nil, nil, nil, nil
            row:Hide()
        end
    end

    picker.empty:SetShown(shown == 0)
    picker.hint:SetShown(shown > 0)
end

function ns.UI.ShowPicker()
    picker = picker or Build()
    Refresh()
    picker:Show()
    picker:Raise()
    -- (always the player's: /sd pick, /sd remember; the pad's, UI/Windows/Pad.lua)
    ns.UI.Pad.Opened(picker)
end

function ns.UI.ClosePicker()
    if picker then picker:Hide() end
end

function ns.UI.TogglePicker()
    if picker and picker:IsShown() then
        ns.UI.ClosePicker()
    else
        ns.UI.ShowPicker()
    end
end
