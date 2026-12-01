-- The dated visits lie on a loose leaf over the map. Reading it leaves
-- the route, its zoom and the controller's selected mark where they were.
local _, ns = ...
local G, Style, L, Fmt = ns.Gathering, ns.Style, ns.L, ns.Fmt
local J, Pad, Format = ns.UI.Journal, ns.UI.Pad, ns.UI.Format
local FONT = Style.FONT
local Written = ns.UI.JourneyText.Written
local Card = {}
G.Card = Card

-- Three complete visits fit together even with a long place name. More
-- visits are reached by turning the leaf, with the same controls in place.
local WIDTH, INSET, VISITS, BODY = 420, 24, 3, 350
local CHOICES = 6
local PICK = {
    mining = { saw = L["I saw who mined it"], change = L["Change who mined it"],
        node = L["Choose a vein"], person = L["Who did you see mining?"] },
    herbalism = { saw = L["I saw who picked it"], change = L["Change who picked it"],
        node = L["Choose a herb"], person = L["Who did you see gathering herbs?"] },
}
local view, paper
local scope, DrawChoices, EditVisit, Back, Choose

local function Close(quiet)
    if not view or not view:IsShown() then return false end
    view:Hide(quiet)
    view.records, view.pages, view.journey, view.choice = nil, nil, nil, nil
    Pad.Refresh()
    return true
end

local function SetLink(link, label)
    link.label:SetWidth(0)
    link.label:SetWordWrap(true)
    link:SetText(label)
    local width = math.min(link:GetWidth(), WIDTH - INSET * 2)
    link:SetWidth(width)
    link.label:SetWidth(width - 2)
    link:SetHeight(math.max(24, math.ceil(link.label:GetStringHeight() or 0) + 4))
end

local function Field(parent, font, lines)
    local field = Style.Text(parent, font)
    field:SetWidth(WIDTH - INSET * 2)
    field:SetWordWrap(true)
    if lines then field:SetMaxLines(lines) end
    return field
end

-- Read by the space the written words actually need. Keep a name and
-- its ending together even when a full haul makes a longer visit.
local function Layout(selected)
    local page = {}
    local pages, used = { page }, 0
    local at = 1
    local now = ns.Now()
    for _, rec in ipairs(view.records) do
        local place = rec.subZone or (rec.mapID and ns.MapName(rec.mapID))
        local when = Format.At(rec.t, now)
        if place and place ~= "" then
            when = ns.Fmt(L["%1$s, %2$s##list"], when, ns.UI.JourneyText.Written(place))
        end
        local result, detail = G.Summary(rec, G.FightLink(view.journey, rec)), G.Details(rec)
        local contests = G.ContestEntries(rec)
        local words, witness = PICK[rec.skill]
        if words and #contests == 1 then
            witness = contests[1].guid and words.change or words.saw
        elseif words and #contests > 1 then
            witness = L["Who gathered here?"]
        end
        local measure = view.measure
        measure.when:SetText(when)
        measure.result:SetText(result)
        measure.detail:SetText(detail or "")
        local h = (measure.when:GetStringHeight() or 0) + (measure.result:GetStringHeight() or 0)
            + (measure.detail:GetStringHeight() or 0) + (detail and 17 or 15)
        if witness then
            SetLink(measure.witness, witness)
            h = h + measure.witness:GetHeight() + 7
        end
        if #page == VISITS or (#page > 0 and used + h > BODY) then
            page, used = {}, 0
            pages[#pages + 1] = page
        end
        page[#page + 1] = { rec = rec, when = when, result = result, detail = detail, witness = witness }
        used = used + h
        if (rec.customOf or rec) == selected then at = #pages end
    end
    view.pages, view.page = pages, at
end

local function SheetFlow()
    local y = INSET
    local function Put(field, words, gap)
        field:SetShown(words ~= nil)
        if not words then return end
        field:ClearAllPoints()
        field:SetPoint("TOPLEFT", view.sheet, "TOPLEFT", INSET, -y)
        field:SetText(words)
        y = y + math.ceil(field:GetStringHeight() or 0) + gap
    end
    local function Link(button, shown)
        button:SetShown(shown)
        if not shown then return end
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", view.sheet, "TOPLEFT", INSET, -y)
        y = y + button:GetHeight() + 7
    end

    local function Finish(seed)
        paper.Reshape(WIDTH, y + INSET - 7)
        paper.Fall("gathering:" .. tostring(seed))
        paper.Lay()
    end
    return Put, Link, Finish
end

local function Draw()
    local Put, Link, Finish = SheetFlow()
    local page = view.pages[view.page]
    for _, field in ipairs(view.choiceFields) do field:Hide() end
    for _, button in ipairs(view.choices) do button:Hide() end
    Put(view.title, view.titleText, 12)
    for i, row in ipairs(view.rows) do
        local visit = page[i]
        Put(row.when, visit and visit.when, 3)
        Put(row.result, visit and visit.result, visit and visit.detail and 2 or 12)
        Put(row.detail, visit and visit.detail, 12)
        if visit and visit.witness then SetLink(row.witness, visit.witness) end
        Link(row.witness, visit and visit.witness ~= nil or false)
    end
    Link(view.earlier, view.page > 1)
    Link(view.later, view.page < #view.pages)
    Link(view.back, true)
    Finish(view.records[1].t)
end

local function Turn(delta)
    if not (view.page and view.pages[view.page + delta]) then return end
    view.page = view.page + delta
    Draw()
    Pad.Refresh()
end

local function Focus(key)
    Pad.Refresh()
    if key and Pad.Top() == scope and scope.focus then scope.focus:Focus(key, "trips") end
end

local function Contest(rec, node)
    for _, entry in ipairs(G.ContestEntries(rec)) do
        if entry.node == node then return entry end
    end
end

local function NodeLabel(rec, entry)
    return Fmt(L["%1$s at %2$s##gathering node and time"],
        Written(entry.subject or rec.subject or G.Title(rec)), Format.Clock(entry.at))
end

local function NamedNodeLabel(label, entry)
    local name = entry.guid and ns.Characters.FullName(entry.guid)
    return name and Fmt(L["%1$s, %2$s##gathering node and person"], label, Written(name)) or label
end

local function NodeChoices(rec)
    local labels, counts, options = {}, {}, {}
    local entries = G.ContestEntries(rec)
    for i, entry in ipairs(entries) do
        local label = NodeLabel(rec, entry)
        labels[i], counts[label] = label, (counts[label] or 0) + 1
    end
    for i, entry in ipairs(entries) do
        local label = labels[i]
        if counts[label] > 1 then label = Fmt(L["%1$s (%2$d)##same gathering name and time"], label, i) end
        options[i] = { value = entry, label = NamedNodeLabel(label, entry) }
    end
    return options
end

local function VisitKey(rec)
    local selected = rec and (rec.customOf or rec)
    for i, visit in ipairs(view.pages[view.page]) do
        if (visit.rec.customOf or visit.rec) == selected then return "witness:" .. i end
    end
end

local function BeginChoice(choice, key)
    view.choice = choice
    DrawChoices()
    Focus(key or "choice:1")
end

function Back()
    local choice = view and view.choice
    if not choice then return Close() end
    if choice.parent then
        BeginChoice(choice.parent, choice.returnKey)
    elseif view.pages then
        view.choice = nil
        Draw()
        Focus(VisitKey(choice.rec) or choice.returnKey)
    else
        Close()
    end
    return true
end

function DrawChoices()
    local choice = view.choice
    local Put, Link, Finish = SheetFlow()
    for _, row in ipairs(view.rows) do
        row.when:Hide()
        row.result:Hide()
        row.detail:Hide()
        row.witness:Hide()
    end
    view.title:Hide()
    view.earlier:Hide()
    view.later:Hide()
    view.back:Hide()
    local rec, marker, skill = choice.rec, choice.marker, choice.skill
    local entry = choice.node and Contest(rec, choice.node)
    local title, context, options, empty
    if marker then
        context = Format.At(marker.at, ns.Now())
        local place = marker.subZone or marker.zone or (marker.mapID and ns.MapName(marker.mapID))
        if place and place ~= "" then context = Fmt(L["%1$s, %2$s##list"], context, Written(place)) end
    end
    if choice.kind == "skill" then
        title = L["What were they gathering?"]
        options = { { value = "mining", label = L["Mining"] }, { value = "herbalism", label = L["Herbalism"] } }
    elseif choice.kind == "nodes" then
        title, options = PICK[rec.skill].node, NodeChoices(rec)
    else
        title = PICK[skill or rec.skill].person
        if entry then context = NamedNodeLabel(NodeLabel(rec, entry), entry) end
        if not choice.people then
            local candidates = marker and G.ContestReportCandidates(marker)
                or entry and G.ContestCandidates(rec, choice.node) or {}
            choice.people = {}
            for _, person in ipairs(candidates) do
                choice.people[#choice.people + 1] = { label = Written(person.name), value = person.guid }
            end
        end
        options = choice.people
        empty = #options == 0 and L["No nearby players were recorded here."] or nil
    end

    local last = math.max(1, math.ceil(#options / CHOICES))
    choice.page = math.min(choice.page or 1, last)
    Put(view.choiceTitle, title, 12)
    Put(view.choiceContext, context, 12)
    Put(view.choiceEmpty, empty, 12)
    Put(view.choiceError, choice.failed and L["That choice could not be saved."] or nil, 12)
    for i, button in ipairs(view.choices) do
        local option = options[(choice.page - 1) * CHOICES + i]
        button.value = option and option.value
        if option then SetLink(button, option.label) end
        Link(button, option ~= nil)
    end
    Link(view.choiceEarlier, choice.page > 1)
    Link(view.choiceLater, choice.page < last)
    Link(view.choiceClear, entry and entry.guid ~= nil or false)
    Link(view.choiceBack, true)
    Finish(marker and marker.at or rec.t)
end

local function ChangeChoicePage(delta)
    local choice = view.choice
    choice.page = choice.page + delta
    DrawChoices()
    Focus("choice:1")
end

local function PickPlayer(rec, node, parent, key)
    BeginChoice({ kind = "people", rec = rec, node = node, parent = parent, returnKey = key })
end

function EditVisit(rec, key, node)
    local entries = G.ContestEntries(rec)
    if node and Contest(rec, node) then
        PickPlayer(rec, node, nil, key)
    elseif #entries == 1 then
        PickPlayer(rec, entries[1].node, nil, key)
    elseif #entries > 1 then
        BeginChoice({ kind = "nodes", rec = rec, returnKey = key })
    end
end

function Choose(value, key)
    local choice = view.choice
    if not choice then return end
    if choice.kind == "skill" then
        BeginChoice({ kind = "people", marker = choice.marker, skill = value, parent = choice, returnKey = key })
        return
    end
    if choice.kind == "nodes" then
        PickPlayer(choice.rec, value.node, choice, key)
        return
    end
    if choice.marker then
        local rec, node = G.ReportContest(choice.marker, choice.skill, value)
        if rec then
            if not Card.OpenContest(rec, node) then Close() end
            return
        end
    elseif G.SetContestPlayer(choice.rec, choice.node, value) then
        local selected = choice.rec.customOf or choice.rec
        if view.records then Layout(selected) end
        Back()
        return
    end
    choice.failed, choice.people = true, nil
    DrawChoices()
    Focus(key)
end

local function Build(page)
    view, paper = ns.UI.LooseSheet(page.parent, WIDTH, 220, { straight = true, level = 44 })
    local sheet = view.sheet
    view.title = Field(sheet, FONT.page, 2)
    view.rows = {}
    local function Row(i)
        return { when = Field(sheet, FONT.faded), result = Field(sheet, FONT.body), detail = Field(sheet, FONT.small),
            witness = Style.Link(sheet, FONT.body, i and function()
                local visit = view.pages[view.page][i]
                if visit then EditVisit(visit.rec, "witness:" .. i) end
            end) }
    end
    for i = 1, VISITS do view.rows[i] = Row(i) end
    view.measure = Row()
    for _, field in pairs(view.measure) do field:Hide() end
    view.earlier = Style.Link(sheet, FONT.body, function() Turn(-1) end)
    view.earlier:SetText(L["Earlier visits"])
    view.later = Style.Link(sheet, FONT.body, function() Turn(1) end)
    view.later:SetText(L["Later visits"])
    view.back = Style.Link(sheet, FONT.body, function() Close() end)
    view.back:SetText(L["Put the card away"])
    view.choiceTitle = Field(sheet, FONT.page)
    view.choiceContext = Field(sheet, FONT.faded)
    view.choiceEmpty = Field(sheet, FONT.body)
    view.choiceError = Field(sheet, FONT.body)
    view.choiceEarlier = Style.Link(sheet, FONT.body, function() ChangeChoicePage(-1) end)
    view.choiceEarlier:SetText(L["Earlier"])
    view.choiceLater = Style.Link(sheet, FONT.body, function() ChangeChoicePage(1) end)
    view.choiceLater:SetText(L["Later"])
    view.choiceClear = Style.Link(sheet, FONT.body, function() Choose(nil, "choice-clear") end)
    view.choiceClear:SetText(L["Clear this link"])
    view.choiceBack = Style.Link(sheet, FONT.body, Back)
    view.choiceBack:SetText(L["Back"])
    view.choiceFields = { view.choiceTitle, view.choiceContext, view.choiceEmpty, view.choiceError,
        view.choiceEarlier, view.choiceLater, view.choiceClear, view.choiceBack }
    view.choices = {}
    for i = 1, CHOICES do
        view.choices[i] = Style.Link(sheet, FONT.body, function(button) Choose(button.value, "choice:" .. i) end)
    end
    view.onPutAway = function(button) if button == "LeftButton" then Back() end end
    page.parent:HookScript("OnHide", function() Close(true) end)
    J.journal:HookScript("OnHide", function() Close(true) end)
    view:Hide(true)
end

function Card.Open(list)
    local page, journey = ns.UI.YourDiary.page, ns.Journey.Mine()
    if not (page and journey and ns.UI.JournalShowing("journey")) then return end
    local records, seen, selected, foundLoot = {}, {}, nil, false
    for _, moment in ipairs(list) do
        local rec = moment.gather
        if rec then
            foundLoot = foundLoot or rec.skill == "loot"
            selected = selected or rec.customOf or rec
            for _, other in ipairs(G.History(journey, rec)) do
                local source = other.customOf or other
                if not seen[source] then
                    seen[source], records[#records + 1] = true, other
                end
            end
        end
    end
    if #records == 0 then return end
    table.sort(records, function(a, b) return a.t < b.t end)
    if not view then Build(page) end
    GameTooltip:Hide()
    view.choice = nil
    view.records, view.journey = records, journey
    view.titleText = foundLoot and L["Finds along the way"] or L["Gathering trips"]
    Layout(selected)
    Draw()
    view:Show()
    Pad.Refresh()
    return true
end

local function OpenSelection(rec, node, edit)
    if not (rec and PICK[rec.skill] and Contest(rec, node) and Card.Open({ { gather = rec } })) then return end
    local key = VisitKey(rec)
    if edit then EditVisit(rec, key, node) else Focus(key) end
    return true
end

function Card.OpenContest(rec, node)
    return OpenSelection(rec, node, false)
end

function Card.EditContest(rec, node)
    return OpenSelection(rec, node, true)
end

function Card.OpenReport(marker)
    local page = ns.UI.YourDiary.page
    if not (marker and marker.marker and page and ns.UI.JournalShowing("journey")) then return end
    if not view then Build(page) end
    GameTooltip:Hide()
    view.records, view.pages, view.journey = nil, nil, nil
    view:Show()
    BeginChoice({ kind = "skill", marker = marker })
    return true
end

ns.On("SD_DIARY_CHANGED", function()
    if view and view:IsShown() then
        if view.choice and view.choice.marker then
            DrawChoices()
            Pad.Refresh()
            return
        end
        if view.journey ~= ns.Journey.Mine() then Close(true); return end
        local rec = view.pages[view.page][1].rec
        Layout(rec.customOf or rec)
        if view.choice then DrawChoices() else Draw() end
        Pad.Refresh()
    end
end)

function Card.Action(list)
    for _, moment in ipairs(list) do
        if moment.gather and moment.gather.skill == "loot" then
            return { label = L["Read the finds"], hint = L["Click to read the finds."], press = function() Card.Open(list) end }
        end
    end
    return {
        label = L["Read the gathering trips"], hint = L["Click to read the gathering trips."],
        press = function()
            local only = #list == 1 and list[1]
            if only and only.contestNode then return Card.OpenContest(only.gather, only.contestNode) end
            return Card.Open(list)
        end,
    }
end

function Card.View()
    return view
end

scope = {
    layer = 34,
    host = function() return J.journal end,
    active = function() return view and view:IsShown() and ns.UI.JournalShowing("journey") end,
}

function scope.build(focus)
    focus:Group("trips", { mode = "list" })
    local function Add(key, link)
        if link:IsShown() then focus:Add("trips", { key = key, frame = link, words = link.label }) end
    end
    if view.choice then
        for i, link in ipairs(view.choices) do Add("choice:" .. i, link) end
        Add("choice-earlier", view.choiceEarlier)
        Add("choice-later", view.choiceLater)
        Add("choice-clear", view.choiceClear)
        Add("choice-back", view.choiceBack)
    else
        for i, row in ipairs(view.rows) do Add("witness:" .. i, row.witness) end
        for _, key in ipairs({ "earlier", "later", "back" }) do Add(key, view[key]) end
    end
end

function scope.back()
    return Back()
end

function scope.legend()
    local at = scope.focus and scope.focus:Current()
    local back = { "PAD2", view.choice and L["Back"] or L["Put the card away"] }
    return at and { { "PAD1", at.frame:GetText(), main = true }, back } or { back }
end

Pad.RegisterScope("gathering-trips", scope)
