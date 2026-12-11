-- The journal's People list (JNL-1), on the left page: the search box, the
-- sort and filter menus, and the list itself, grouped under headings that
-- follow the sort.
--
-- The query lives in the journal's shared state (ns.UI.Journal, from
-- UI/Journal/Book.lua), so the box, the menus and the list read the one copy.

local addonName, ns = ...

local Format = ns.UI.Format
local L, Fmt = ns.L, ns.Fmt
local G = ns.Locale.grammar

local Style = ns.Style
local FONT = Style.FONT
local Width = ns.UI.Surface.Width
local J = ns.UI.Journal

local PAGE = J.CONTENT
local LEFT_X, LEFT_W = PAGE.LEFT_X, PAGE.LEFT_W
local PEOPLE_TOP = PAGE.TOP + 88
local PEOPLE_ROW_HEIGHT = Style.ROW_HEIGHT
local PEOPLE_ROWS = math.floor((PAGE.FOOT - PEOPLE_TOP) / PEOPLE_ROW_HEIGHT)
local NAME_INSET, END_INSET, COLUMN_GAP = 27, 4, 8
local LIST_LEFT_PAD, SCROLLBAR_SPACE = 2, ns.UI.SCROLLBAR_WIDTH + 2
local SORT_GAP, FILTER_GAP = 5, 8
local CONTROL_SIZES = { 13, 11 }
local REASON_LIMIT, REASON_PAD = 42, 5
local DETAIL_LINES = 2
local DAY = ns.DAY

--------------------------------------------------------------------------
-- The People list (JNL-1)
--------------------------------------------------------------------------

local function SortLabel()
    local sort = J.ByKey(ns.People.SORTS, J.query.sort)
    if not sort then return "?" end
    -- After "Sorted by", lower case; a locale whose nouns keep their
    -- capital says so (ns.Locale.grammar.PeopleSortLabel).
    if G.PeopleSortLabel then return G.PeopleSortLabel(sort.label) end
    return sort.label:lower()
end

-- The right-hand column follows the sort, so the list shows what it is
-- ordered by. Blank where the group heading already says it ("No Interactions yet").
local function PersonDetail(s)
    if J.query.sort == "timesMet" then
        return s.timesMet > 0 and ns.Plural(s.timesMet, L["%d time|%d times##plural"]) or ""
    elseif J.query.sort == "together" then
        return s.seconds > 0 and Format.Duration(s.seconds) or ""
    elseif J.query.sort == "lastSeen" then
        local seenAt = ns.People.SeenAt(s)
        return seenAt and Format.Ago(seenAt) or ""
    end
    return s.lastMet and Format.Ago(s.lastMet) or ""
end

-- The group heading a person falls under, for the current sort. Nil means
-- no heading: by name the list is one run, and by count or time together
-- only the never-met tail gets one.
local function Group(s, now)
    local sort = J.query.sort
    if sort == "name" then return nil end

    if sort == "lastSeen" then
        local at = ns.People.SeenAt(s)
        if not at then return L["Not seen yet"] end
        if now - at < 7 * DAY then return L["Seen this week"] end
        if now - at < 30 * DAY then return L["Seen this month"] end
        return L["Seen earlier"]
    end

    if not s.lastMet then return L["No Interactions yet"] end
    if sort ~= "lastMet" then return nil end
    if now - s.lastMet < 7 * DAY then return L["This week"] end
    if now - s.lastMet < 30 * DAY then return L["This month"] end
    return L["Earlier"]
end

local function WithGroups(list, panel)
    local now = ns.Now()
    local out, last = {}, nil
    local room = panel.people:GetWidth() - SCROLLBAR_SPACE - NAME_INSET - END_INSET
    local name, detail, reason = panel.nameMeasure, panel.detailMeasure, panel.reasonMeasure
    detail:SetWidth(room)
    reason:SetWidth(room)
    for _, item in ipairs(list) do
        local group = Group(item, now)
        if group and group ~= last then out[#out + 1] = { header = group } end
        last = group

        -- Reserve the wider name style so selecting the row leaves it in place.
        name:SetText(item.name)
        local nameWidth = math.ceil(Width(name)) + 2
        item.detail = item.match and not item.entry and L["Pencilled in"] or PersonDetail(item)
        detail:SetText(item.detail)
        local detailWidth = item.detail ~= "" and math.ceil(Width(detail)) + 2 or 0
        local reservation = detailWidth > 0 and detailWidth + COLUMN_GAP or 0
        item.stacked = detailWidth > 0 and nameWidth + reservation > room
        item.nameRoom = item.stacked and room or room - reservation
        item.detailWidth = item.stacked and room or detailWidth
        item.detailHeight = item.stacked and math.ceil(detail:GetStringHeight() or 0) or PEOPLE_ROW_HEIGHT
        item.nameClipped = nameWidth > item.nameRoom
        item.headerHeight = PEOPLE_ROW_HEIGHT + (item.stacked and item.detailHeight or 0)
        item.height = item.headerHeight
        if item.match then
            reason:SetText(Style.Inkify(item.match.text))
            item.reasonHeight = math.max(14, math.min(REASON_LIMIT, math.ceil(reason:GetStringHeight() or 0)))
            item.height = item.height + item.reasonHeight + REASON_PAD
        end
        out[#out + 1] = item
    end
    return out
end

-- A faction as the reader's client names it (the facet's key stays the
-- saved English).
local function FactionLabel(faction)
    if faction == "Horde" then return L["Horde"] end
    if faction == "Alliance" then return L["Alliance"] end
    return faction
end

local function ActiveFilters()
    local parts = {}
    if J.query.tag then parts[#parts + 1] = Fmt(L["tag: %s"], J.query.tag) end
    if J.query.relationship then parts[#parts + 1] = Fmt(L["relationship: %s"], J.query.relationship) end
    if J.query.faction then parts[#parts + 1] = FactionLabel(J.query.faction) end
    if J.query.zone then parts[#parts + 1] = Fmt(L["met %s##zone"], ns.ZoneIn(nil, J.query.zone)) end
    if J.query.withinDays then parts[#parts + 1] = ns.Plural(J.query.withinDays,
        L["met in the last %s day|met in the last %s days##plural"], tostring(J.query.withinDays)) end
    return parts
end

local function LabelControls(panel, sortLabel, filterLabel)
    local sortedBy, sort, filter = panel.sortedBy, panel.sortButton, panel.filterButton
    for _, size in ipairs(CONTROL_SIZES) do
        sortedBy:SetFontObject(Style.FontVariant(FONT.faded, size))
        sort.label:SetFontObject(Style.FontVariant(FONT.body, size))
        filter.label:SetFontObject(Style.FontVariant(FONT.body, size))
        sort:SetText(sortLabel)
        filter:SetText(filterLabel)
        local width = Width(sortedBy) + SORT_GAP + sort:GetWidth() + FILTER_GAP + filter:GetWidth()
        if width <= LEFT_W then break end
    end
end

local function RefreshList(keepScroll)
    if not J.journal then return end

    local list = ns.People.Query(J.query)
    J.journal.people:SetData(WithGroups(list, J.journal), keepScroll)

    local total = ns.Diary.Count()
    local searching = (J.query.search or ""):find("%S") ~= nil
    J.journal.count:SetText(searching and ns.Plural(#list, L["%d match|%d matches##plural"])
        or total == 0 and L["nobody yet"] or #list == total and Fmt(L["%d in the diary"], total)
        or Fmt(L["%1$d of %2$d"], #list, total))

    -- Until the first entry is inked, keep the welcome beneath the search.
    -- Typing switches that space to the results already in pencil.
    local empty = total == 0 and not searching
    local showSearch = not empty or ns.People.HasPencilled()
    for _, control in ipairs(J.journal.listControls) do control:SetShown(not empty) end
    J.journal.search.holder:SetShown(showSearch)
    J.RefreshWelcome(empty, showSearch)
    if not (J.selected or J.glimpse) then J.journal.emptyProfile:SetShown(not empty and #list > 0) end

    if empty then
        J.journal.emptyList:SetText("")
    elseif #list == 0 then
        J.journal.emptyList:SetText(L["Nobody matches."])
    else
        J.journal.emptyList:SetText("")
    end

    local filters = ActiveFilters()
    LabelControls(J.journal, SortLabel(),
        #filters == 0 and L["All people"] or ns.Plural(#filters, L["%d filter|%d filters##plural"]))
    J.journal.filters:SetText(#filters > 0 and table.concat(filters, ", ") or "")
    -- The pad's rows were handed round (UI/Journal/PeoplePad.lua); with
    -- the pad down this does nothing.
    ns.UI.Pad.Refresh()
end

local function OpenResult(item)
    if not (item and item.guid) then return end
    GameTooltip:Hide()
    local match = item.match
    if match and (match.row or match.visit) then J.tab = "timeline" end
    local route = ns.UI.SelectPerson(item.guid, match)
    if route and match and match.visit then ns.UI.OpenVisit(match.visit.id, item.guid) end
    return route
end
J.OpenPeopleResult = OpenResult

local function BuildPersonRow(list)
    local row = Style.GroupedRow(list, function(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(16, 16)
        row.icon:SetPoint("TOPLEFT", 4, -(PEOPLE_ROW_HEIGHT - 16) / 2)

        row.name = Style.Text(row, FONT.body)
        row.name:SetPoint("TOPLEFT", NAME_INSET, 0)
        row.name:SetHeight(PEOPLE_ROW_HEIGHT)
        row.name:SetWordWrap(false)

        row.detail = Style.Text(row, FONT.secondary)
        row.detail:SetWordWrap(true)
        row.detail:SetNonSpaceWrap(true)
        row.detail:SetMaxLines(DETAIL_LINES)

        row.reason = Style.Text(row, FONT.secondary)
        row.reason:SetWordWrap(true)
        row.reason:SetNonSpaceWrap(true)
        row.reason:SetMaxLines(3)
        return { row.icon, row.name, row.detail, row.reason }
    end)

    row:SetScript("OnClick", function(self)
        OpenResult(self.item)
    end)
    Style.Tooltip(row, function(self)
        local item = self.item
        if item and (item.match or item.nameClipped or item.stacked) then
            local lines = {}
            if item.match then lines[#lines + 1] = item.match.text end
            if item.detail ~= "" then lines[#lines + 1] = item.detail end
            return Style.TipList(item.name, lines)
        end
    end)

    return row
end

local function UpdatePersonRow(row, item)
    if row:SetHeading(item) then return end

    local isSelected = item.guid == J.selected or item.guid == J.glimpse
    row.name:SetText(item.name)
    row.name:SetFontObject(isSelected and FONT.strong or FONT.body)
    row.name:SetWidth(item.nameRoom)

    row.detail:SetText(item.detail)
    row.detail:SetShown(item.detailWidth > 0)
    if item.detailWidth > 0 then
        row.detail:ClearAllPoints()
        if item.stacked then
            row.detail:SetPoint("TOPLEFT", NAME_INSET, -PEOPLE_ROW_HEIGHT)
        else
            row.detail:SetPoint("TOPRIGHT", -END_INSET, 0)
        end
        row.detail:SetJustifyH(item.stacked and "LEFT" or "RIGHT")
        row.detail:SetSize(item.detailWidth, item.detailHeight)
    end
    row.reason:SetShown(item.match ~= nil)
    if item.match then
        row.reason:ClearAllPoints()
        row.reason:SetPoint("TOPLEFT", NAME_INSET, -item.headerHeight)
        row.reason:SetPoint("TOPRIGHT", -END_INSET, -item.headerHeight)
        row.reason:SetHeight(item.reasonHeight)
        row.reason:SetText(Style.Inkify(item.match.text))
    end
    row.selected:SetShown(isSelected)

    Style.ClassIconOrInk(row.icon, item.record and item.record.class)
end

--------------------------------------------------------------------------
-- Menus
--------------------------------------------------------------------------

-- Choices on one field of the query; picking one re-queries the list.
local function Field(menu, field, choices)
    Style.Choices(menu, choices, function() return J.query[field] end, function(key)
        J.query[field] = key
        RefreshList()
    end)
end

-- One submenu per facet, "any" first. Values come from the data, so a menu
-- never offers a tag nobody has.
local function FacetMenu(root, title, field, values, label)
    local choices = { { label = L["Any"] } }
    for _, value in ipairs(values) do choices[#choices + 1] = { label = label and label(value) or value, key = value } end
    Field(root:CreateButton(title), field, choices)
end

-- The sort is a preference, so it is saved and outlives the login; the
-- search and filters are not.
local function SetSort(key)
    J.query.sort = key
    ns.SetSetting("peopleSort", key)
    RefreshList()
end

-- The sort's menu as MenuUtil's generator, for the mouse's menu and the
-- pad's (UI/Pad/Menu.lua runs the same one), so the two never differ.
local function SortMenu(_, root)
    root:CreateTitle(L["Sort by"])
    Style.Choices(root, ns.People.SORTS, function() return J.query.sort end, SetSort)
end

local function ShowSortMenu(owner)
    MenuUtil.CreateContextMenu(owner, SortMenu)
end

-- The saved sort, if it is still one the list knows (a hand-edited file or
-- a sort since removed falls back on the default).
local function SavedSort()
    local saved = ns.Setting("peopleSort")
    if J.ByKey(ns.People.SORTS, saved) then return saved end
    return ns.SettingDefault("peopleSort")
end

-- The filter's menu's generator (the facets as they are now), for the
-- mouse's menu and the pad's alike.
local function FilterMenu()
    local facets = ns.People.Facets(J.query.search)

    return function(_, root)
        root:CreateButton(L["Clear filters"], function()
            J.query.tag, J.query.relationship, J.query.faction, J.query.zone, J.query.withinDays =
                nil, nil, nil, nil, nil
            RefreshList()
        end)
        root:CreateDivider()

        FacetMenu(root, L["Tag"], "tag", facets.tags, ns.Diary.TagLabel)
        FacetMenu(root, L["Relationship"], "relationship", facets.relationships)
        FacetMenu(root, L["Faction"], "faction", facets.factions, FactionLabel)
        FacetMenu(root, L["Met in zone"], "zone", facets.zones)

        local within = { { label = L["Any time"] } }
        for _, option in ipairs(ns.People.WITHIN) do
            within[#within + 1] = { label = option.label, key = option.days }
        end
        Field(root:CreateButton(L["Last met"]), "withinDays", within)
    end
end

local function ShowFilterMenu(owner)
    MenuUtil.CreateContextMenu(owner, FilterMenu())
end

--------------------------------------------------------------------------
-- Construction
--------------------------------------------------------------------------

local function BuildLeftPage(panel, book)
    J.query.sort = SavedSort()

    panel.count, panel.peopleTitle = J.PageHeading(book, L["People"])
    panel.outingBack = Style.Link(book, FONT.small, function() ns.UI.YourDiary.ReturnFromPerson() end)
    panel.outingBack:SetPoint("BOTTOMRIGHT", panel.count, "BOTTOMRIGHT")
    panel.outingBack:SetText(L["Back to chapter"])
    panel.outingBack:Hide()
    local function LeaveOutingLink()
        J.outingReturn = nil
        panel.outingBack:Hide()
        panel.count:Show()
    end
    book:HookScript("OnHide", LeaveOutingLink)
    panel:HookScript("OnHide", LeaveOutingLink)

    panel.search = Style.PageSearch(book, LEFT_X, -PAGE.TOP - 26, LEFT_W, L["Search names, items, places…"],
        Style.SearchInto(J.query, RefreshList), Style.STATIONERY.field)

    local sortedBy = Style.Text(book, FONT.faded)
    panel.sortedBy = sortedBy
    sortedBy:SetPoint("LEFT", book, "TOPLEFT", LEFT_X, -PAGE.TOP - 62)
    sortedBy:SetText(L["Sorted by"])

    panel.sortButton = Style.Link(book, FONT.body, function(self) ShowSortMenu(self) end)
    panel.sortButton:SetPoint("LEFT", sortedBy, "RIGHT", SORT_GAP, 0)

    panel.filterButton = Style.Link(book, FONT.body, function(self) ShowFilterMenu(self) end)
    panel.filterButton:SetPoint("RIGHT", book, "TOPLEFT", LEFT_X + LEFT_W, -PAGE.TOP - 62)

    panel.filters = Style.Text(book, FONT.small)
    panel.filters:SetPoint("TOPLEFT", LEFT_X, -PAGE.TOP - 75)
    panel.filters:SetWidth(LEFT_W)
    panel.filters:SetWordWrap(false)

    panel.people = J.List(book, PEOPLE_ROW_HEIGHT, PEOPLE_ROWS, BuildPersonRow, UpdatePersonRow,
        LEFT_W + LIST_LEFT_PAD + END_INSET + SCROLLBAR_SPACE, "TOPLEFT", LEFT_X - LIST_LEFT_PAD, -PEOPLE_TOP)
    panel.nameMeasure = Style.Text(panel.people, FONT.strong)
    panel.nameMeasure:SetWordWrap(false)
    panel.nameMeasure:Hide()
    panel.detailMeasure = Style.Text(panel.people, FONT.secondary)
    panel.reasonMeasure = Style.Text(panel.people, FONT.secondary)
    for _, measure in ipairs({ panel.detailMeasure, panel.reasonMeasure }) do
        measure:SetWordWrap(true)
        measure:SetNonSpaceWrap(true)
        measure:Hide()
    end
    panel.detailMeasure:SetMaxLines(DETAIL_LINES)
    panel.reasonMeasure:SetMaxLines(3)

    panel.emptyList = Style.Text(book, FONT.faded)
    panel.emptyList:SetPoint("TOPLEFT", LEFT_X, -PEOPLE_TOP - 6)
    panel.emptyList:SetWidth(LEFT_W)

    -- What an empty diary hides.
    panel.listControls = { panel.sortedBy, panel.sortButton, panel.filterButton,
        panel.filters, panel.people }
end

-- For the book, which refreshes it (UI/Journal/Book.lua); the sort as its
-- menu sets it, for the pad's left and right on it (UI/Journal/PeoplePad.lua).
J.RefreshList, J.SetSort = RefreshList, SetSort
-- (the menus' generators, for the pad's menu: UI/Journal/PeoplePad.lua)
J.SortMenu, J.FilterMenu = SortMenu, FilterMenu

ns.UI.Scale.OnChange(function()
    if ns.UI.JournalShowing("people") then RefreshList(true) end
end)

-- The red ribbon's page, second in the book (UI/Journal/Pages.lua): the
-- list on the left page, the selected person's page on the right
-- (UI/Journal/Profile.lua), and an empty diary's welcome over both
-- (UI/Journal/Empty.lua). It opens on the selected person's own leaf, and
-- is built before every other page. The book refreshes it itself
-- (ns.UI.SetJournalView), so it has no `refresh`. A stranger's glimpse
-- (J.glimpse) takes no leaf of its own: the stack stays People's own while
-- it lies open, and adding them gives them the next leaf as any page read
-- for the first time is given (the user's decision 1 on the stranger-glimpse
-- proposal, 5 Nov 2026: whatever is simplest and breaks nothing).
J.RegisterPage("people", {
    order = 20, ribbon = { colour = "red", label = L["People"] }, leaf = 3, buildOrder = 10,
    leaves = function() return J.EntryLeaf(J.selected) end,
    title = function() return J.journal and J.journal.peopleTitle end,
    build = function(people, panel)
        BuildLeftPage(panel, people)
        panel.profile = J.BuildProfile(panel, people)

        panel.emptyProfile = Style.Text(people, FONT.faded)
        panel.emptyProfile:SetPoint("TOPLEFT", PAGE.RIGHT_X, -PAGE.TOP)
        panel.emptyProfile:SetWidth(PAGE.RIGHT_W)
        panel.emptyProfile:SetText(L["Choose someone from the list to read their page."])

        -- An empty diary's People page: how someone gets in, and what their
        -- page will be (UI/Journal/Empty.lua).
        J.BuildWelcome(panel, people)

        -- A stranger's glimpse, their page pencilled in, in place of
        -- "Choose someone" (UI/Journal/Glimpse.lua). Over the welcome's
        -- right page, whose strip gives way to it.
        J.BuildGlimpse(panel, people)
    end,
})
