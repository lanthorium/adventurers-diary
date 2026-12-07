-- The "Remember this" picker (DIA-3, DIA-4).
--
-- Opened by the slash command. One click opens a page for a player or
-- creature; confirming on that page remembers them.
--
-- It must work in combat, so it does no work that combat forbids: no secure
-- frames, no protected calls, and every identity read goes through the same
-- gates the rest of the addon uses.

local addonName, ns = ...

local L = ns.L

local MAX_ROWS = 12
local ROW_HEIGHT = ns.Style.ROW_HEIGHT

local picker

local function BuildRow(panel, index)
    local row = CreateFrame("Button", nil, panel)
    row:SetSize(344, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 18, -52 - (index - 1) * ROW_HEIGHT)

    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.12)

    row.name = ns.UI.Chrome.Label(row, "", "GameFontNormal")
    row.name:SetPoint("LEFT", 2, 0)

    row.why = ns.UI.Chrome.Label(row, "", "GameFontDisableSmall")
    row.why:SetPoint("RIGHT", -2, 0)
    row.why:SetJustifyH("RIGHT")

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
    local height = 52 + MAX_ROWS * ROW_HEIGHT + 40
    local panel = ns.UI.Chrome.Panel("AdventurersDiaryPickerFrame", 380, height, L["Remember this"])
    ns.UI.Scale.Register(panel, 380, height)

    panel.rows = {}
    for i = 1, MAX_ROWS do
        panel.rows[i] = BuildRow(panel, i)
    end

    panel.empty = ns.UI.Chrome.Label(panel, "", "GameFontDisableSmall")
    panel.empty:SetPoint("TOPLEFT", 18, -56)

    panel.hint = ns.UI.Chrome.Label(panel,
        "|cff808080" .. L["Choose a player or creature to remember."] .. "|r",
        "GameFontDisableSmall")
    panel.hint:SetPoint("BOTTOMLEFT", 18, 18)
    panel.hint:SetPoint("RIGHT", -18, 0)

    return panel
end

local function Refresh()
    if not picker then return end

    local candidates = ns.Candidates()

    for i = 1, MAX_ROWS do
        local row = picker.rows[i]
        local candidate = candidates[i]

        if candidate then
            row.guid = candidate.guid
            row.unit = candidate.unit
            row.creature = candidate.creature
            row.key = candidate.guid or ("creature:" .. candidate.creature.npcID)

            local marker = candidate.inDiary and " |cffffd100*|r" or ""
            local name = candidate.name:gsub("|", "||")
            if candidate.guid then name = ns.UI.Format.ClassColor(candidate.guid) .. name .. "|r" end
            row.name:SetText(name .. marker)
            row.why:SetText(candidate.why)
            row:Show()
        else
            row.guid, row.unit, row.creature, row.key = nil, nil, nil, nil
            row:Hide()
        end
    end

    if #candidates == 0 then
        picker.empty:SetText(L["Target a player or creature to remember them."])
    else
        picker.empty:SetText("")
    end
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
