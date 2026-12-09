-- The journal window (JNL-1, JNL-2, JNL-4, JNL-6).
--
-- An open book with a leather binding and painted parchment. The
-- People list on the left page (search, sort, filters), the selected
-- person's page on the right (portrait, who they are, your note, the story
-- so far, then the timeline). An index tab on the right edge lays the map
-- on the book as a loose sheet (UI/Map/HeatSheet.lua). The brass tabs on
-- the binding switch between Your Diary, Map, People, Recently nearby,
-- and Settings. The lists are virtual
-- (ns.UI.VirtualList), so the frame count stays fixed no matter how big the
-- diary grows. The look lives in the Style files (UI/Style/Tokens.lua on).
--
-- This file keeps the book: its geometry, the state its pages share, the
-- ribbons and the entry points. The pages are files of their own: Your
-- Diary, the user's own road (UI/Journey/Page.lua, with its map plates
-- in UI/Journey/Plate.lua), the People list (UI/Journal/People.lua), the profile (UI/Journal/Profile.lua)
-- with its timeline (UI/Journal/Timeline.lua, in the words of
-- UI/Words/Timeline.lua), Recently nearby (UI/Journal/Nearby.lua) and the
-- settings (UI/Settings/Page.lua). The book opens on Your Diary (JRN-16),
-- with the introduction's tour laid on it as a loose sheet until it has been
-- seen (UI/Windows/Intro/Tour.lua); an empty diary's People page teaches
-- how someone gets in (UI/Journal/Empty.lua).
--
-- The journal only reads. Editing goes through the entry dialog, which already
-- routes every change through ns.Diary; the journal refreshes when it closes.
--
-- JNL-5 (load the archive on demand, with a loading indicator) waits on the
-- DAT-2 archive split, which does not exist yet and whose LoD behaviour is
-- untested (T-H2). When it lands, ShowJournal loads it before the first query.

local addonName, ns = ...

local Style = ns.Style
local FONT = Style.FONT

local WIDTH, BOOK_H = 928, 568
local COVER = 16  -- how far the cover reaches past the pages
local TAB_TOP, TAB_HEIGHT, TAB_GAP = 8, 28, 5
local COVER_TOP = TAB_TOP + TAB_HEIGHT + 4
local HEIGHT = COVER_TOP + BOOK_H + COVER
local BOOK_W = WIDTH - 2 * COVER
local LEFT_PAGE = 374
local LEFT_X, LEFT_W = 26, LEFT_PAGE - 50
local RIGHT_X = LEFT_PAGE + 30
local PROFILE_W = BOOK_W - RIGHT_X - 26
local PROFILE_TOP, PROFILE_BOTTOM = 20, 14
local PROFILE_H = BOOK_H - PROFILE_TOP - PROFILE_BOTTOM

-- Book geometry for artwork and layouts that span the leaves.
local BOOK = {
    BOOK_W = BOOK_W, BOOK_H = BOOK_H,
    LEFT_X = LEFT_X, LEFT_W = LEFT_W,
    RIGHT_X = RIGHT_X, RIGHT_W = PROFILE_W,
    TOP = PROFILE_TOP, RIGHT_H = PROFILE_H,
}

-- Safe reading margins inside the deckled edges, curl and binding. The
-- left text column leaves room for a scrollbar along its binding side.
local CONTENT_LEFT = 44
local CONTENT_TOP, CONTENT_RIGHT_TOP, CONTENT_FOOT = 30, 40, BOOK_H - 32
local CONTENT = {
    LEFT_X = CONTENT_LEFT, LEFT_W = LEFT_PAGE - 44 - CONTENT_LEFT,
    RIGHT_X = RIGHT_X, RIGHT_W = BOOK_W - RIGHT_X - 44,
    TOP = CONTENT_TOP, RIGHT_TOP = CONTENT_RIGHT_TOP,
    FOOT = CONTENT_FOOT, RIGHT_H = CONTENT_FOOT - CONTENT_RIGHT_TOP,
}

-- What the journal's files share (UI/Journal/People.lua,
-- UI/Journal/Profile.lua, UI/Journal/Timeline.lua): the state below, and the
-- functions one of them calls in another. Every file reads and writes the
-- state through this table; a local copy would go stale as soon as another
-- file changed it.
local J = {}
ns.UI.Journal = J
J.BOOK = BOOK
J.CONTENT = CONTENT

-- The heading of one of the journal's pages, on the left page, and the
-- count to its right ("3 in the diary", "2 days"). Returns the count, for
-- the page to fill, and the title, for the page's `title` (the pad boxes it
-- after a ribbon turn: UI/Journal/Pad.lua).
function J.PageHeading(book, text)
    local title = Style.Text(book, FONT.page)
    title:SetPoint("TOPLEFT", CONTENT.LEFT_X, -CONTENT.TOP)
    title:SetText(text)

    local count = Style.Text(book, FONT.small)
    count:SetPoint("BOTTOMRIGHT", book, "TOPLEFT", CONTENT.LEFT_X + CONTENT.LEFT_W, -CONTENT.TOP - 16)
    count:SetJustifyH("RIGHT")
    return count, title
end

-- The journal's frame, once built, and whose page is open.
J.journal = nil
J.selected = nil

-- A stranger's glimpse lying open on the People page's right page (the
-- stranger-glimpse proposal, 5 Nov 2026; UI/Journal/Glimpse.lua): their
-- GUID, or nil. The open page's state, never saved and not kept past
-- turning to another page, choosing someone from the list or closing the
-- book (as J.visit is not). It and J.selected are never both set: the
-- profile promotes a glimpse to the selection once they are in the diary
-- (UI/Journal/Profile.lua).
J.glimpse = nil

-- "map" while the map sheet lies on the book, else "timeline".
J.tab = "timeline"

-- The dungeon run laid out on the table over the book (UI/Dungeon/Spread.lua):
-- { id, guid } (the visit, and whose page it was opened from), or nil. Not
-- kept past putting it away, turning the book or closing it.
J.visit = nil

-- Writing mode: the right page shows the entry form (UI/Windows/Entry.lua) in
-- place of the note, story and timeline or map.
J.editing = false

-- The People list's query, kept across opens within a login. The sort is
-- saved too and read back when the page is built (UI/Journal/People.lua).
J.query = { search = "", sort = "lastMet" }

-- Which of the journal's pages is open: "journey", "people", "nearby" or
-- "settings". Each page registers itself (J.RegisterPage,
-- UI/Journal/Pages.lua) with its ribbon, and everything on a page lives in
-- that page's container. Its `leaf` is
-- where it lies in the book: Your Diary first (JRN-16), People next,
-- Recently nearby and the settings last (negative counts from the back).
J.view = "journey"

--------------------------------------------------------------------------
-- What the pages share in how they are built
--------------------------------------------------------------------------

-- Turns the book to the page `key` with the sound of a page turning: what
-- a link, a corner or a name does that leads to another page. (A ribbon
-- has its own, silent where its page is open already.)
function J.TurnTo(key)
    Style.PlaySound("pageTurn")
    ns.UI.SetJournalView(key)
end

-- A page's list (ns.UI.VirtualList) with the book's scrollbar colours
-- (Style.LIST_BAR): placed at the point `...` and `width` wide where given, in
-- that order, as each page did by hand before. A list that is placed by
-- its column (the settings) or its sheet (the link sheet) leaves them out.
function J.List(parent, rowHeight, numRows, build, update, width, ...)
    local list = ns.UI.VirtualList(parent, rowHeight, numRows, build, update)
    if select("#", ...) > 0 then list:SetPoint(...) end
    if width then list:SetWidth(width) end
    list:SetBarColors(Style.LIST_BAR[1], Style.LIST_BAR[2])
    return list
end

-- The entry of `list` ({ key, label } choices: a sort, a filter) whose key
-- is `key`, or nil.
function J.ByKey(list, key)
    for _, entry in ipairs(list) do
        if entry.key == key then return entry end
    end
end

-- How long the pencil keeps a stranger, in words: "7 days" (the
-- introduction's tour, UI/Windows/Intro/Tour.lua, and the empty People page).
function J.PencilDays()
    return ns.Plural(ns.BufferDays(), ns.L["%d day|%d days##plural"])
end

local TAB_MAX_WIDTH = 138

-- The book grows with the diary: a page for each of its own (the ribbon
-- pages) and
-- one per entry between People and the back, up to BOOK_PAGES, with
-- FLYLEAVES blank ones at the back. Your Diary's own page is the first:
-- nothing lies under the left page there. The entries' pages are leafed
-- through in the order they are read: the first person opened lies on the
-- page after People's, the next on the one after that, and someone read
-- again turns back to their page. So the book moves forward a page at a
-- time instead of jumping between front and back. A closed book starts
-- over; once every page has been read, the rest share the last.
local BOOK_PAGES, FLYLEAVES = 25, 2

-- With the setting off (bookStack), a full even stack whatever is open.
local STILL_STACK = 6

-- Which page each entry read since the book opened lies on, the first
-- being 1, and how many have been given one.
local leaves, leafCount = {}, 0

-- The page `guid`'s entry lies on, given the next one the first time it is
-- read; nil for someone not in the diary.
-- People's `leaves` (UI/Journal/People.lua).
function J.EntryLeaf(guid)
    if not (guid and ns.Diary.Get(guid)) then return nil end
    if not leaves[guid] then
        leafCount = leafCount + 1
        leaves[guid] = leafCount
    end
    return leaves[guid]
end

-- Lays the stack beneath the open pages out for the page that is open:
-- what lies before it under the left page, what follows under the right.
-- A page with `leaves` opens on the leaf inside it it names: People on the
-- selected person's page, or on its own with nobody selected.
local function TurnStack()
    if not ns.Setting("bookStack") then
        J.journal:FitPages(J.journal.book:SetStack(STILL_STACK, STILL_STACK))
        return
    end
    local stacked = J.StackCounts()
    local entries = ns.Diary.Count()
    local pages = math.min(BOOK_PAGES, stacked + entries)
    local open = J.Page(J.view)
    local at = open.leaf > 0 and open.leaf or pages + 1 + open.leaf
    local leaf = open.leaves and open.leaves()
    if leaf then
        at = at + math.min(leaf, pages - stacked)
    end
    J.journal:FitPages(J.journal.book:SetStack(at - 1, FLYLEAVES + pages - at))
end

-- Shows one of the journal's pages, marks its ribbon and turns the stack
-- beneath to it. The pages that are not People read live data, so they are
-- brought up to date as they open.
local function ShowView()
    local workspace = J.view == "settings"
    J.journal.settingsBinding:SetShown(workspace)
    J.journal.book:SetWorkspace(workspace)
    for _, spec in ipairs(J.PagesByKey()) do
        local key = spec.key
        J.journal.views[key]:SetShown(key == J.view)
        if J.journal.ribbons[key] then J.journal.ribbons[key]:SetActive(key == J.view, workspace) end
    end
    TurnStack()
    -- A run out on the table lies over a person's page (or Your Diary's,
    -- opened from its run page): another page puts it away.
    if J.visit and J.view ~= (J.visit.from == "journey" and "journey" or "people") then
        ns.UI.DungeonPage.Close(true)
    end
    local open = J.Page(J.view)
    if open.refresh then open.refresh() end
    -- The introduction's sheet lies on Your Diary, its example on Thex's
    -- page: either goes once its page is turned away from
    -- (UI/Windows/Intro/Tour.lua).
    ns.UI.Tour.Turned()
    ns.Fire("SD_MEMORABLE_JOURNAL_TURNED", J.view)
    -- The pad's scopes follow the page (UI/Pad/Catcher.lua).
    ns.UI.Pad.Refresh()
end

local function Build()
    local panel = ns.UI.Chrome.Panel("AdventurersDiaryJournalFrame", WIDTH, HEIGHT, nil, { bare = true, closeOutset = -4 })
    Style.JournalClose(panel.close)
    -- Below the entry dialog, which opens on top of it from the Edit button.
    panel:SetFrameStrata("HIGH")
    -- As large as the player chose (Settings > Interface, UI/Kit/Scale.lua).
    ns.UI.Scale.Register(panel, WIDTH, HEIGHT)
    Style.Cover(panel, COVER, COVER_TOP)
    panel.settingsBinding = panel:CreateTexture(nil, "BACKGROUND", nil, -4)
    panel.settingsBinding:SetAllPoints()
    panel.settingsBinding:SetColorTexture(unpack(Style.WORKSPACE.slate))
    panel.settingsBinding:Hide()

    -- UnitLevel can lag behind PLAYER_LEVEL_UP by a sample. Keep using the
    -- event's level until the unit reading reaches it.
    local pendingLevel
    function panel:RefreshBackingBoard(earned)
        earned = ns.Plain(earned)
        if type(earned) == "number" and earned >= 1 then
            pendingLevel = math.max(pendingLevel or 0, earned)
        end
        local level = UnitLevel and ns.Plain(UnitLevel("player"))
        if type(level) ~= "number" or not (level >= 1) then level = nil end
        if pendingLevel then
            if level and level >= pendingLevel then pendingLevel = nil else level = pendingLevel end
        end
        local faction = UnitFactionGroup and ns.Plain((UnitFactionGroup("player")))
        self:SetBackingBoard(faction, level)
    end
    panel:RefreshBackingBoard()
    ns.On("PLAYER_LEVEL_UP", function(_, level) panel:RefreshBackingBoard(level) end)
    ns.On("PLAYER_ENTERING_WORLD", function() panel:RefreshBackingBoard() end)
    ns.On("UNIT_FACTION", function(_, unit)
        if ns.Plain(unit) == "player" then panel:RefreshBackingBoard() end
    end)

    panel.book = Style.Book(panel, LEFT_PAGE, BOOK_W, BOOK_H)
    panel.book:SetPoint("TOPLEFT", COVER, -COVER_TOP)
    panel.book:SetPoint("BOTTOMRIGHT", -COVER, COVER)
    local atmosphere = Style.JournalAtmosphere(panel.book, BOOK_H, COVER, COVER_TOP)
    panel:HookScript("OnShow", function() atmosphere:Open() end)
    -- Closing the book ends writing mode; what was typed is kept. The
    -- introduction's sheet, or its example, goes with it.
    panel:HookScript("OnHide", function()
        atmosphere:Close()
        J.EndEdit()
        ns.UI.Tour.Closed()
        -- A glimpse is the open page's, not the book's: a book opened
        -- again opens as it would have before.
        J.glimpse, J.meeting, J.reunionRecall = nil, nil, nil
    end)

    ns.On("SD_PAPER_CHANGED", function()
        panel.book:ApplyPaper()
        panel.book:ApplyGrain()
        atmosphere:ApplyGrain()
    end)

    -- One container per page of the journal, each covering the whole book,
    -- made by key (UI/Journal/Pages.lua says why).
    panel.views = {}
    for _, spec in ipairs(J.PagesByKey()) do
        local container = CreateFrame("Frame", nil, panel.book)
        container:SetAllPoints(panel.book)
        panel.views[spec.key] = container
    end

    -- Each page builds itself into its container, in the book's build
    -- order (People's pieces first), which is not the ribbons'.
    for _, spec in ipairs(J.BuildOrder()) do
        spec.build(panel.views[spec.key], panel)
    end

    -- The tabs follow the same section order as a controller page turn.
    panel.ribbons = {}
    local ribbons = J.Ribbons()
    local gaps = (#ribbons - 1) * TAB_GAP
    local width = math.min(TAB_MAX_WIDTH, math.floor((WIDTH - 120 - gaps) / #ribbons))
    local x = (WIDTH - #ribbons * width - gaps) / 2
    for i, r in ipairs(ribbons) do
        local tab = Style.JournalTab(panel, width, TAB_HEIGHT, r, i % 2 == 0, function()
            if J.view ~= r.key then Style.PlaySound("pageTurn") end
            ns.UI.SetJournalView(r.key)
        end)
        tab:SetPoint("TOPLEFT", panel, "TOPLEFT", x, -TAB_TOP)
        atmosphere:RegisterSnowTab(tab, i)
        panel.ribbons[r.key] = tab
        x = x + width + TAB_GAP
    end

    -- Built: for what hangs on the book's chrome from a file of its own.
    ns.Fire("SD_JOURNAL_BUILT", panel)
    return panel
end

--------------------------------------------------------------------------
-- Entry points (JNL-4)
--------------------------------------------------------------------------

-- Turns the right page to writing mode on `guid`. False when the journal is
-- closed, so the caller opens the loose sheet instead.
function J.Edit(guid, focusNote)
    if not J.journal or not J.journal:IsShown() then return false end
    J.selected = ns.SafeGUID(guid)
    J.glimpse, J.meeting, J.reunionRecall = nil, nil, nil
    J.editing = true
    J.view = "people"
    ShowView()
    J.journal.people:Refresh()
    J.RefreshProfile()
    if focusNote then J.journal.profile.form.note:SetFocus() end
    return true
end

-- Back from writing mode to the page.
function J.EndEdit()
    if not J.editing then return end
    J.journal.profile.form:Commit()
    J.editing = false
    J.RefreshProfile()
end

-- What a name opens (the stranger-glimpse proposal, 5 Nov 2026): "page"
-- for a diary entry, "glimpse" for someone the diary has pencilled in
-- (ns.Glimpse.Of: a record, not one of the user's own), else nil, and
-- nothing to turn to. Asked before a page is turned (Your Diary's
-- ToPerson), so a stale name never turns the book to an empty People page.
function J.Route(guid)
    guid = ns.SafeGUID(guid)
    if not guid then return nil end
    if ns.Diary.Get(guid) then return "page" end
    if ns.Glimpse.Of(guid) then return "glimpse" end
    return nil
end

-- Sets whose page the People page shows for `guid`, as J.Route says: their
-- page (the glimpse put away), their glimpse (nobody selected), or nobody.
-- Returns which.
local function Choose(guid, before)
    J.meeting, J.reunionRecall = nil, nil
    local route = J.Route(guid)
    guid = ns.SafeGUID(guid)
    if route == "page" then
        J.selected, J.glimpse = guid, nil
        if before then J.reunionRecall = { guid = guid, before = before } end
    elseif route == "glimpse" then
        J.selected, J.glimpse = nil, guid
    else
        J.selected, J.glimpse = nil, nil
    end
    return route
end

-- Opens `guid` on the People page's right page: their page, or their
-- glimpse, or nobody (returns "page", "glimpse" or nil).
function ns.UI.SelectPerson(guid, match)
    if J.editing then J.EndEdit() end
    local route = Choose(guid)
    if route and match and match.row then J.meeting = match end
    if not J.journal then return route end
    TurnStack()
    J.journal.people:Refresh()
    J.RefreshProfile()
    return route
end

-- Turns to one of the journal's pages: "journey", "people", "nearby" or
-- "settings".
function ns.UI.SetJournalView(key)
    if not J.Page(key) then return end
    if key ~= "people" and J.editing then J.EndEdit() end
    -- A glimpse is put away with its page.
    if key ~= "people" then J.glimpse, J.meeting = nil, nil end
    if key ~= "journey" then J.matchStoryReturn = nil end
    J.view = key
    if not J.journal then return end
    ShowView()

    -- The Recently nearby page adds people; the list has to know. Diary.Add
    -- moved the data version, so the list's query sees them.
    if key == "people" then
        J.RefreshList(true)
        J.RefreshProfile()
    end
end

-- After the bookStack setting changed.
function J.TurnStack()
    if J.journal then TurnStack() end
end

function ns.UI.JournalView()
    return J.view
end

-- Whether the journal is open, and with `key`, on that page. Every refresh
-- below asks this first: a closed book is brought up to date when it opens
-- (ShowJournal), so repainting it in the meantime is wasted work.
function ns.UI.JournalShowing(key)
    if not J.journal or not J.journal:IsShown() then return false end
    return key == nil or J.view == key
end

-- After anything that may have changed what the journal shows: on
-- SD_DIARY_CHANGED, or called directly. It re-queries the People index, which
-- has already noticed the write (ns.Touch), so it is for edits, not for
-- keystrokes.
--
-- The loose entry sheet follows the same edits, journal open or not: an
-- entry edited on the journal's page, or deleted by /sd testdata remove,
-- would otherwise stay on the sheet as it was.
function ns.UI.RefreshJournal()
    ns.UI.Entry.Refresh()
    if not ns.UI.JournalShowing() then return end
    TurnStack()
    J.RefreshList(true)
    J.RefreshProfile()
end
ns.On("SD_DIARY_CHANGED", function() ns.UI.RefreshJournal() end)

-- The timeline alone, where it scrolled to: an episode opened or folded.
function ns.UI.RefreshTimeline()
    if not ns.UI.JournalShowing() or not J.selected or J.editing or J.tab ~= "timeline" then return end
    J.RefreshTimelineList()
end

-- A repair can invalidate several sources. Refresh the current reading
-- once after the transaction, using the normal position-preserving path.
local repairQueued, erasedSelection
ns.On("SD_DIARY_VIEW_INVALIDATED", function(_, owner, ref, guid)
    if not (ns.UI.JournalShowing("people") or ns.UI.JournalShowing("journey")) then return end
    local selected = J.selected or J.glimpse
    if selected and ((not owner and not ref and not guid) or guid == selected) then
        erasedSelection = selected
    end
    if repairQueued then return end
    local book = ns.db
    repairQueued = true
    ns.After(0, function()
        local erased = erasedSelection
        erasedSelection = nil
        repairQueued = nil
        if ns.db ~= book then return end
        if ns.UI.JournalShowing("people") then
            if erased and erased == (J.selected or J.glimpse) then
                J.editing = false
                Choose(nil)
                ns.UI.RefreshJournal()
            else
                ns.UI.RefreshTimeline()
            end
        elseif ns.UI.JournalShowing("journey") then
            ns.UI.RefreshJourneyPage(false)
        end
    end)
end)

-- Opened on nobody in particular before the introduction has been seen
-- (PRV-4), it opens on Your Diary with the introduction's sheet laid on it
-- (UI/Windows/Intro/Tour.lua); after, on whichever page was open last, Your
-- Diary to begin with (JRN-16). Opened on someone, it opens on them, and
-- the parcel keeps offering the introduction until it has been seen.
function ns.UI.ShowJournal(guid, view, reunionAt)
    if ns.DiaryUnavailable() then return end
    J.journal = J.journal or Build()
    -- A book opened afresh is leafed through from the start again, and
    -- counts as an opening for the hints (Core/Hints.lua).
    if not J.journal:IsShown() then
        leaves, leafCount = {}, 0
        ns.Hints.Opened()
    end
    local unseen = false
    if guid then
        -- Their page, or their glimpse (SelectPerson's routing).
        Choose(guid, reunionAt)
        J.view = "people"
    elseif view and J.Page(view) then
        if view ~= "people" then
            J.EndEdit()
            J.glimpse, J.meeting = nil, nil
        end
        J.view = view
    elseif not ns.Setting("introSeen") then
        J.view = "journey"
        unseen = true
    end

    -- Shown before the page is chosen: the Recently nearby page only
    -- refreshes into an open book.
    J.journal:RefreshBackingBoard()
    J.journal:Show()
    if J.journal:IsVisible() then J.journal.book.atmosphere:Open() end
    J.journal:Raise()
    ShowView()

    -- People.Index rebuilds by itself when the data moved on (ns.Touch), so
    -- opening an unchanged diary twice builds it once.
    J.RefreshList()
    J.RefreshProfile()
    if unseen then ns.UI.Tour.Offer() end
end

-- The book, built if it was not yet, without opening it: for the settings
-- page's accessor (UI/Settings/Page.lua), which tests reach for closed.
function ns.UI.JournalFrame()
    J.journal = J.journal or Build()
    return J.journal
end

function ns.UI.CloseJournal()
    if J.journal then J.journal:Hide() end
end

-- The diary as the player opens it (the key, the minimap button, the Social
-- tab, /sd). Inside a dungeon or raid it opens on the run going on: its map
-- out on the table over Your Diary, the run's page under it where Your Diary
-- has one, so putting the map away lands there (UI/Dungeon/Spread.lua).
-- Not with "openOnRun" off, and not before the introduction has been seen:
-- that comes first.
function ns.UI.OpenJournal()
    local inside, visit = ns.Instances.Inside()
    if not (inside and ns.Setting("openOnRun") and ns.Setting("introSeen")) then
        return ns.UI.ShowJournal()
    end
    ns.UI.SetJournalView("journey")
    ns.UI.ShowJournal()
    ns.UI.YourDiary.OpenRun(visit.id)
    if not (J.visit and J.visit.id == visit.id) then ns.UI.OpenVisit(visit.id, "journey") end
end

function ns.UI.ToggleJournal()
    if J.journal and J.journal:IsShown() then
        ns.UI.CloseJournal()
    else
        ns.UI.OpenJournal()
    end
end
