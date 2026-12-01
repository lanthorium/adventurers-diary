-- The gear clipping on a person's page. Item art and tooltips are the
-- game's, taken from the inspected items saved with each dated outfit.

local _, ns = ...
local J, Style = ns.UI.Journal, ns.Style
local ItemBox, Format = ns.UI.ItemBox, ns.UI.Format
local History = ns.GearHistory
local L, Fmt = ns.L, ns.Fmt

local SLOT_SIZE, GAP, COLUMNS = 36, 6, 10
local MARGIN = 16
local QUESTION_MARK = "Interface\\Icons\\INV_Misc_QuestionMark"
local tooltipOwner

local function HideTooltip(slot)
    if tooltipOwner ~= slot then return end
    tooltipOwner = nil
    if not GameTooltip.GetOwner or GameTooltip:GetOwner() == slot then GameTooltip:Hide() end
end

local function ShowTooltip(slot)
    local link = slot.link
    if not link then return end
    GameTooltip:SetOwner(slot, "ANCHOR_TOPLEFT")
    local shown = type(GameTooltip.SetHyperlink) == "function" and pcall(GameTooltip.SetHyperlink, GameTooltip, link)
    if not shown then GameTooltip:SetText(link:match("|h(.-)|h") or link) end
    tooltipOwner = slot
    GameTooltip:Show()
end

local function ScrollThrough(frame, list)
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", list.Wheel)
end

function J.NewGearClipping(list, onChange)
    local width = list:GetWidth() - ns.UI.SCROLLBAR_WIDTH - 2
    local frame = CreateFrame("Frame", nil, list)
    frame:Hide()
    local gear = { frame = frame, visibleSlots = {} }
    local font = Style.FONT
    gear.heading = Style.Text(frame, font.headingRubricLarge)
    gear.heading:SetPoint("TOPLEFT", MARGIN, -6)
    gear.heading:SetText(Style.Upper(L["What they wore"]))
    local date = Style.Text(frame, font.secondary)
    date:SetPoint("TOPLEFT", frame, "TOPLEFT", MARGIN, -25)
    date:SetWidth(width - 2 * MARGIN)
    date:SetWordWrap(true)
    date:SetNonSpaceWrap(true)
    gear.date = date

    local function Move(step)
        local wanted = gear.index and gear.index + step
        if not wanted or wanted < 1 or wanted > gear.latest then return end
        gear.index = wanted
        onChange()
    end
    gear.earlier = Style.Link(frame, font.body, function() Move(-1) end)
    gear.later = Style.Link(frame, font.body, function() Move(1) end)
    gear.earlier:SetText(L["See earlier gear"])
    gear.later:SetText(L["See later gear"])
    ScrollThrough(gear.earlier, list)
    ScrollThrough(gear.later, list)

    local slots = {}
    local function NewSlot()
        local slot = CreateFrame("Frame", nil, frame)
        slot:SetSize(SLOT_SIZE, SLOT_SIZE)
        slot:EnableMouse(true)
        ScrollThrough(slot, list)
        slot.edge = slot:CreateTexture(nil, "BACKGROUND")
        slot.edge:SetAllPoints()
        slot.icon = slot:CreateTexture(nil, "ARTWORK")
        slot.icon:SetPoint("TOPLEFT", 1, -1)
        slot.icon:SetPoint("BOTTOMRIGHT", -1, 1)
        slot.icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)
        local hover = slot:CreateTexture(nil, "OVERLAY")
        hover:SetAllPoints(slot.icon)
        hover:SetColorTexture(1, 0.95, 0.8, 0.2)
        hover:Hide()
        slot:SetScript("OnEnter", function(self) hover:Show(); ShowTooltip(self) end)
        slot:SetScript("OnLeave", function(self) hover:Hide(); HideTooltip(self) end)
        slot:SetScript("OnHide", function(self) hover:Hide(); HideTooltip(self) end)
        return slot
    end

    function gear:Fill(guid, history)
        local newest = history and #history or 0
        if self.guid ~= guid or not self.index or self.index == self.latest or self.index > newest then
            self.index = newest > 0 and newest or nil
        end
        self.guid, self.latest = guid, newest
        local snapshot = self.index and history and history[self.index]
        if not snapshot then
            frame:Hide()
            return nil
        end

        date:SetText(Fmt(L["Seen wearing this %s"], Format.At(snapshot.lastSeen)))
        local top = 25 + math.ceil(date:GetStringHeight()) + 6
        self.earlier:SetShown(self.index > 1)
        self.later:SetShown(self.index < newest)
        if newest > 1 then
            self.earlier:ClearAllPoints()
            self.earlier:SetPoint("TOPLEFT", MARGIN, -top)
            self.later:ClearAllPoints()
            local stack = self.earlier:GetWidth() + self.later:GetWidth() + GAP > width - 2 * MARGIN
            local laterY = stack and top + self.earlier:GetHeight() + GAP or top
            self.later:SetPoint("TOPRIGHT", -MARGIN, -laterY)
            self.earlier.x, self.earlier.y = MARGIN, top
            self.later.x, self.later.y = width - MARGIN - self.later:GetWidth(), laterY
            top = laterY + self.later:GetHeight() + 8
        end
        wipe(self.visibleSlots)
        local count = 0
        for id = History.FIRST_SLOT, History.LAST_SLOT do
            local item = snapshot.items[id]
            if item then
                count = count + 1
                local slot = slots[id] or NewSlot()
                slots[id] = slot
                self.visibleSlots[count] = slot
                local x = MARGIN + (count - 1) % COLUMNS * (SLOT_SIZE + GAP)
                local y = top + math.floor((count - 1) / COLUMNS) * (SLOT_SIZE + GAP)
                slot.slotID, slot.x, slot.y = id, x, y
                slot:ClearAllPoints()
                slot:SetPoint("TOPLEFT", x, -y)
                local changed = slot.link ~= item.link
                slot.link = item.link
                slot.icon:SetTexture(item.icon or ItemBox.Icon(item.link) or QUESTION_MARK)
                local rgb = ItemBox.Edge(ItemBox.Quality(item.link))
                slot.edge:SetColorTexture(rgb[1], rgb[2], rgb[3], 0.95)
                slot:Show()
                if changed and tooltipOwner == slot then ShowTooltip(slot) end
            elseif slots[id] then
                slots[id]:Hide()
            end
        end

        local rows = math.ceil(count / COLUMNS)
        local bottom = top + rows * (SLOT_SIZE + GAP) - GAP
        local height = math.ceil(bottom + 12)
        frame:SetSize(width, height)
        return height
    end

    function gear:Hold(row)
        self.row = row
        frame:SetParent(row)
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", row)
        frame:Show()
    end

    function gear:Let(row)
        if self.row == row then
            self.row = nil
            frame:Hide()
        end
    end

    return gear
end
