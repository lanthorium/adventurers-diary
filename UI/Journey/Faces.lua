-- The people listed beside a zone's map and the visits already recorded
-- with each. Reading here keeps the map and the contents open at their
-- former places and needs no change to a person's diary entry.
local _, ns = ...
local L, Fmt = ns.L, ns.Fmt
local Style = ns.Style
local Font, Format = Style.FONT, ns.UI.Format
local YourDiary = ns.UI.YourDiary
local Faces = {}
YourDiary.FaceHistory = Faces

local RIGHT_W = ns.UI.Journal.BOOK.RIGHT_W
local INSET, TOP, NAME_W, NAME_H = 12, 108, 150, 62
local VISITS_X = INSET + NAME_W + 16
local VISITS_W = RIGHT_W - VISITS_X - INSET
local VISITS_H = YourDiary.RIGHT_H - TOP - INSET
local TEXT_W = VISITS_W - ns.UI.SCROLLBAR_WIDTH - 8
local MIN_ROW = 46

local function VisitRow(list)
    local row = CreateFrame("Frame", nil, list)
    row.when = Style.Text(row, Font.faded)
    row.when:SetPoint("TOPLEFT", 4, -3)
    row.words = Style.Text(row, Font.body)
    row.words:SetPoint("TOPLEFT", row.when, "BOTTOMLEFT", 0, -3)
    for _, field in ipairs({ row.when, row.words }) do
        field:SetWidth(TEXT_W)
        field:SetWordWrap(true)
    end
    return row
end

local function Measure(parent, font)
    local text = Style.Text(parent, font)
    text:SetWidth(TEXT_W)
    text:SetWordWrap(true)
    text:Hide()
    return text
end

local function WriteVisits(view, face, place, zone)
    local items = {}
    local now = ns.Now()
    for i, visit in ipairs(face.meetings) do
        local when = Format.At(visit.time, now)
        if visit.subZone and visit.subZone ~= zone and visit.subZone ~= place then
            when = Fmt(L["%1$s, %2$s##list"], when, visit.subZone)
        end
        local words = L["Seen around"]
        if visit.row then
            local _, written = ns.UI.DescribeItem({ kind = "row", time = visit.time, row = visit.row }, face.guid)
            words = Style.Inkify(written)
        end
        view.measureWhen:SetText(when)
        view.measureWords:SetText(words)
        local height = view.measureWhen:GetStringHeight() + view.measureWords:GetStringHeight() + 13
        items[i] = { when = when, words = words, time = visit.time, height = math.max(MIN_ROW, math.ceil(height)) }
    end
    view.visits:SetData(items, view.shownGUID == face.guid)
    view.shownGUID = face.guid
end

local function Select(page, guid)
    local state, view = page.faceReading, page.faces
    for _, row in ipairs(view.people) do
        local on = row.face and row.face.guid == guid
        row.selected:SetShown(on == true)
        if on then
            state.guid = guid
            WriteVisits(view, row.face, state.place, state.zone)
        end
    end
end

local function NewView(page)
    local frame = CreateFrame("Frame", nil, page.right)
    frame:SetAllPoints(page.right)
    local view = { frame = frame, people = {} }
    view.back = Style.Link(frame, Font.body, function() Faces.Close() end)
    view.back:SetPoint("TOPRIGHT", -INSET, -8)
    view.back:SetText(L["Back to the map"])
    view.heading = Style.Text(frame, Font.page)
    view.heading:SetPoint("TOPLEFT", INSET, -30)
    view.heading:SetText(Style.Upper(L["Familiar faces"]))
    view.place = Style.Text(frame, Font.noteWritten)
    view.place:SetPoint("TOPLEFT", view.heading, "BOTTOMLEFT", 0, -5)
    view.place:SetWidth(RIGHT_W - 2 * INSET)
    view.place:SetWordWrap(true)
    view.place:SetMaxLines(2)

    local function UpdateVisit(row, item)
        row.when:SetText(item.when)
        row.words:SetText(item.words)
    end
    view.visits = ns.UI.Journal.List(frame, MIN_ROW, math.ceil(VISITS_H / MIN_ROW) + 1,
        VisitRow, UpdateVisit, VISITS_W, "TOPLEFT", frame, "TOPLEFT", VISITS_X, -TOP)
    view.visits:SetSmooth(VISITS_H)
    view.measureWhen = Measure(frame, Font.faded)
    view.measureWords = Measure(frame, Font.body)
    return view
end

local function NameRow(page, view, i)
    local row = Style.GroupedRow(view.frame, function(button)
        button.name = Style.Text(button, Font.strong)
        button.name:SetPoint("TOPLEFT", 7, -6)
        button.name:SetWidth(NAME_W - 14)
        button.name:SetWordWrap(true)
        button.name:SetMaxLines(2)
        button.count = Style.Text(button, Font.small)
        button.count:SetPoint("TOPLEFT", button.name, "BOTTOMLEFT", 0, -4)
        return { button.name, button.count }
    end)
    row:SetPoint("TOPLEFT", INSET, -TOP - (i - 1) * NAME_H)
    row:SetSize(NAME_W, NAME_H)
    row:SetScript("OnClick", function(self)
        if not page.faceReading or not self.face or self.face.guid == page.faceReading.guid then return end
        Select(page, self.face.guid)
        ns.UI.Pad.Refresh()
    end)
    return row
end

function Faces.Draw(page, people)
    page.faces = page.faces or NewView(page)
    local view, state = page.faces, page.faceReading
    view.place:SetText(state.place or state.zone)
    local guid
    for i, face in ipairs(people) do
        local row = view.people[i] or NameRow(page, view, i)
        view.people[i] = row
        row.face = face
        row.name:SetText(face.name)
        row.count:SetText(ns.Plural(#face.meetings, L["%d visit|%d visits##plural"]))
        row:Show()
        if face.guid == state.guid then guid = face.guid end
    end
    for i = #people + 1, #view.people do
        view.people[i].face = nil
        view.people[i]:Hide()
    end
    Select(page, guid or people[1].guid)
    view.frame:Show()
end

function Faces.Hide(page)
    if page.faces then page.faces.frame:Hide() end
    if page.foot.faces then page.foot.faces:Hide() end
end

function Faces.Close()
    local page = YourDiary.page
    local state = page and page.faceReading
    if not state then return false end
    page.faceReading, page.fullView = nil, state.view
    Style.PlaySound("pageTurn")
    ns.UI.RedrawJourneyPage()
    local scope = ns.UI.Pad.Scope("yourdiary")
    if scope and scope.focus then
        if not scope.focus:Focus("familiar-faces", "mapFoot") then scope.focus:EnterGroup("full") end
    end
    return true
end

function Faces.Link(page, mapID, zone, place)
    local foot = page.foot
    if not foot.faces then
        foot.faces = Style.Link(page.right, Font.body, function()
            local where = page.facePlace
            local goal = page.plates[1].look.goal
            if page.faces then page.faces.shownGUID = nil end
            GameTooltip:Hide()
            page.faceReading = { place = where.place, zone = where.zone, mapID = where.mapID,
                view = { f = goal.f, cx = goal.cx, cy = goal.cy } }
            Style.PlaySound("pageTurn")
            ns.UI.RedrawJourneyPage()
        end)
        foot.faces:SetText(L["Familiar faces"])
    end
    page.facePlace = { place = place, zone = zone, mapID = mapID }
    foot.faces:Show()
end
