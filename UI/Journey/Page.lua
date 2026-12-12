-- Your Diary's start page (JRN-11, JRN-13, JRN-15, JRN-16, JRN-21 to
-- JRN-23): the logged-in character's own road, the journal's first
-- section, in front of People.
--
-- The left page is the character's: their name in capitals like the
-- bookplate's (UI/Journal/Front.lua), who they are and their level, then
-- the recap, oldest first, one entry per level (one per week after the
-- cap). Each entry is rubricated like a day on the timeline ("LEVEL 12",
-- "so far" beside the one being played), with the faces of the people from
-- the diary crossed at it at the rubric's end: class circles, a rival's
-- ringed in rubric (JRN-22). One level is open at a time, the newest as
-- the diary falls open; the others are their rubric alone, a contents
-- line to open them by. The open one reads in three levels: the rubric,
-- then its prose in the diary's own words (UI/Journey/Text/Prose.lua),
-- each name a way to their page, the player's own note quoted in their
-- hand, any first sighting written in later, in hindsight, in the diary's
-- hand (JRN-23); then a ledger of the zones it was spent in, small, with dot
-- leaders out to their times and a dungeon's doorway in the margin
-- (JRN-15: the zone index's rows, now where they happened). An honest
-- line about where the diary began goes before them all (JRN-13).
--
-- The right page shows where the open level happened (JRN-21): up to three
-- close-up plates of map glued in (UI/Journey/Plate.lua), from any zone,
-- each captioned in a few words and with the people met there written in
-- the margin, a pencil leader from each name to their mark (JRN-22).
-- Clicking a plate or a zone row shows that zone's whole map as one plate
-- across the page (JRN-14), the open level only (other levels' roads and
-- marks are left off), with a line under it and the way back to the plates
-- it was opened from.
--
-- A late level spans many evenings, more than one right page holds
-- (.claude/sittings-plan.md). So a level is read by sitting: where it was
-- played in more than one, or has a run with a page, its sittings are
-- listed under its open rubric, each a piece of the level (Recap.Pieces),
-- and the right page shows one piece's plates (page.piece, an index into
-- the entry's pieces), never the whole level's, with no scrolling and no
-- turning on: the left page is the contents. A rubric opens its newest
-- sitting (OpenLevel), a sitting's line that one (OpenPiece). A run that
-- earned a page (a boss killed) is a page of the sitting it began in, its
-- line indented under that sitting's (UI/Journey/Run.lua, the keepsake
-- page; OpenRun). A level played in one sitting with no run page is
-- spliced: no list, its rubric opens it whole, as before. Past the cap,
-- weeks are read by sitting the same way. The zone's whole map stays the
-- level's (the user, 28 Oct), and its way back is to the sitting open.
--
-- The left page's list is virtual (ns.UI.VirtualList): an item per rubric,
-- paragraph and zone, each paragraph measured once to its own height, so
-- the frame count stays fixed however long the road grows. The right page
-- keeps three plates and hands them out to the slots each layout needs.
--
-- With nothing on the road yet, the page teaches what will be there, in
-- the style of the empty People page (UI/Journal/Empty.lua): a word on why
-- it is empty (the setting off, or nothing walked yet), a pencilled sample
-- entry, and a pencilled plate with notes in the margin. It is a recap,
-- never a tracker: nothing here counts quests, shows a bar or keeps a score.
--
-- The page is one module, ns.UI.YourDiary, in a file per question; this
-- file, the last of them, builds it, refreshes it and turns it to. The
-- others, their order and what they share: UI/Journey/Look.lua.

local addonName, ns = ...

local L = ns.L
local Days = ns.JourneyDays

local Style = ns.Style
local FONT = Style.FONT
local YourDiary = ns.UI.YourDiary

local BOOK, CONTENT = ns.UI.Journal.BOOK, ns.UI.Journal.CONTENT
local LEFT_X, LEFT_W = YourDiary.READER.x, YourDiary.READER.width
local RIGHT_W, BOOK_H = BOOK.RIGHT_W, BOOK.BOOK_H
local SCROLLBAR_WIDTH = ns.UI.SCROLLBAR_WIDTH

local HEAD, ENTRY, LEDGER, RIGHT_H = YourDiary.HEAD, YourDiary.ENTRY, YourDiary.LEDGER, YourDiary.RIGHT_H
local LAYOUT, SNAPSHOT, CAPTION, LEADER = YourDiary.LAYOUT, YourDiary.SNAPSHOT, YourDiary.CAPTION, YourDiary.LEADER
local LEADERS, FOOT, NOTHING, OFF = YourDiary.LEADERS, YourDiary.FOOT, YourDiary.NOTHING, YourDiary.OFF
local FillHeader, EntryItems = YourDiary.FillHeader, YourDiary.EntryItems
local PiecesOf, OpenPieceOf = YourDiary.PiecesOf, YourDiary.OpenPieceOf
local BuildEntryRow, UpdateEntryRow = YourDiary.BuildEntryRow, YourDiary.UpdateEntryRow
local LayoutFor, Handout = YourDiary.LayoutFor, YourDiary.Handout
local NewNote, EnsurePools, ROW, Shared = YourDiary.NewNote, YourDiary.EnsurePools, YourDiary.ROW, YourDiary.Shared
local DrawPlates, DrawFull = YourDiary.DrawPlates, YourDiary.DrawFull
local RouteMap = YourDiary.RouteMap
local FaceHistory = YourDiary.FaceHistory
local DrawRun, HideRun, RunsOf = YourDiary.DrawRun, YourDiary.HideRun, YourDiary.RunsOf
local DrawMatch, DrawEvening, HideMatch = YourDiary.DrawMatch, YourDiary.DrawEvening, YourDiary.HideMatch
local MatchOf, SessionOf, SessionsOf = YourDiary.MatchOf, YourDiary.SessionOf, YourDiary.SessionsOf
local PlatesOf = YourDiary.PlatesOf
local BuildEmpty, FillEmpty = YourDiary.BuildEmpty, YourDiary.FillEmpty
local EMPTY_LEVELS = { entries = {}, zones = {} }
local Format = ns.UI.Format
local HEADER_WIDTH = LEFT_W - SCROLLBAR_WIDTH - 2
local NAME_INSET = 6
local LINK_GAP = 10
local NAV_HEIGHT, ENTRIES_WIDTH = 22, 108
local REFRESH_TOP = HEAD.name + NAV_HEIGHT + 2
local THUMB_TABS = YourDiary.THUMB_TABS
local TURN_WIDTH = math.floor((HEADER_WIDTH - LINK_GAP) / 2)
local TURN_PADDING, FOOT_INSET, TURN_GAP = 16, BOOK_H - CONTENT.FOOT, 9
local PREVIEW_LINES, PREVIEW_HEIGHT = 2, 38

-- The piece of entry `e` holding time `t`: the index of the one it falls in,
-- else of the last begun by then (a sliver left out, Recap.Pieces, is no
-- piece), else the first. Nil where `e` is drawn whole.
local function PieceAt(e, t)
    local pieces = PiecesOf(e)
    if e.spliced or #pieces == 0 then return nil end
    local at = 1
    for k, p in ipairs(pieces) do
        if p.from <= t then at = k end
    end
    return at
end

-- Set below, and on the module for the files before this one.
local OpenLevel, OpenPiece, OpenFull, OpenRun, OpenMatch, OpenMatches, ToggleOrder, ReturnPlace, ToggleRouteMap
local ToggleHistory, ToggleRouteScope
local SaveReadingPosition, RefreshCue, DayIndex, LevelIndex, ReadingMoment, ResumeChapter

function YourDiary.ArchiveOpen(page)
    local history = page and page.readHistory
    return history ~= nil and not history.legacy and not history.manage
end

local function BookKey()
    return ns.diaryShared and "shared" or "separate"
end

local EMPTY_BOOK_READING = { chapters = {} }

local function BookReading(write)
    local reading, key = ns.DayReading(), BookKey()
    local generation = ns.JourneyReferenceGeneration()
    local books = reading.books
    local book = books and books[key]
    if book and (book.generation or 0) == generation then return book end
    if not write then return not books and generation == 0 and reading or EMPTY_BOOK_READING end
    -- The original bookmark did not record a book. Hand it over once, to
    -- the book open when the reader first uses the new bookmark format.
    book = { chapters = {}, generation = generation }
    if not books then
        if generation == 0 then
            book.day = reading.day
            book.position = reading.position
            for day, chapter in pairs(reading.chapters) do book.chapters[day] = chapter end
        end
        books = {}
        reading.books = books
    end
    books[key] = book
    return book
end

local function OwningIndex(index)
    return index and index.owner == ns.ownGUID and index.book == ns.db
        and index.wipeGeneration == ns.wipeGeneration
end

local function ReadingScope(position)
    return position and (not position.owner or position.owner == ns.ownGUID)
        and (not position.book or position.book == BookKey())
        and (not position.store or (position.store == ns.db and position.generation == ns.wipeGeneration))
end

local function ResolveReading(index, position)
    if not OwningIndex(index) or not ReadingScope(position) then return end
    if position.outingRef then
        local at = position.at
        local sourceAt = position.sourceAt or position.blockAt
        if sourceAt and (not at or Days.DateOf(index, sourceAt) == Days.DateOf(index, at)) then
            at = sourceAt
            if position.sourceRef then
                local entry, k = Days.ResolveOuting(index, position.sourceRef, at)
                if entry then return entry, k end
            end
        end
        return Days.ResolveOuting(index, position.outingRef, at)
    end
    if type(position.at) == "number" then
        -- Older bookmarks stored the opening time. Do not match an
        -- unrelated outing that happens to span that time today.
        local entry, k = Days.OutingAt(index, position.at)
        if entry and entry.outings[k].from == position.at then return entry, k end
        return
    end
    return index.dates[position.day], 0
end

function YourDiary.DateBookmarks(index)
    local book = BookReading()
    if not book.chapterRefs then return book.chapters end
    index = index or DayIndex(YourDiary.page)
    local anchors, original = {}, {}
    for day, at in pairs(book.chapters) do
        if not book.chapterRefs[day] then anchors[day] = at end
    end
    if OwningIndex(index) then
        for day, ref in pairs(book.chapterRefs) do
            local entry, k = Days.ResolveOuting(index, ref, book.chapters[day])
            if entry and (not original[entry.day] or day == entry.day
                or (original[entry.day] ~= entry.day and day > original[entry.day])) then
                anchors[entry.day], original[entry.day] = Days.ChapterDate(entry, entry.outings[k]).from, day
            end
        end
    end
    return anchors
end

local function ReadingKey(item)
    if not item then return nil end
    return item.readKey or item.chapterKey or item.outingLink or item.memoryKey
        or (item.title and "rubric") or (item.placeLink and "place-link")
end

local function SameEntry(e, original)
    return e ~= nil and original ~= nil and e.kind == original.kind and ((e.day and e.day == original.day and e.stageAt == original.stageAt)
        or (e.week and e.week == original.week) or (e.kind == "level" and e.level == original.level))
end

local function ReadingOffset(page)
    return page.entries.smooth and page.entries.pos or page.entries.offset
end

-- Level positions are kept within this session. The saved bookmark
-- belongs to the dated reader.
local function ReadingPosition(page, includeLevel)
    local e = page.recap and page.recap.entries[page.open]
    if not e or (e.kind ~= "day" and not includeLevel) then return nil end
    local piece = e.outings and e.outings[page.piece]
    local dated = piece and Days.ChapterDate(e, piece)
    local offset = page.entries.offset or 0
    local item = page.items and page.items[offset + 1]
    local blockAt = item and item.readAt
    local storyAt = item and (item.readSourceAt or item.readAt)
    local sourceAt, sourceRef
    if storyAt and piece and page.days then
        local entry, k = Days.OutingAt(page.days, storyAt)
        if entry and entry.day == e.day and entry.outings[k] == piece then
            sourceAt, sourceRef = storyAt, Days.ReferenceAt(page.days, storyAt)
        end
    end
    local clipped, fraction
    if page.entries.smooth then
        local top = 0
        for i = 1, offset do top = top + (page.items[i].height or ENTRY.unit) end
        clipped = page.entries.pos - top
        if item then fraction = clipped / (item.height or ENTRY.unit) end
    end
    local scope = ns.UI.Pad.Scope("yourdiary")
    local focus = scope and scope.focus and scope.focus:Current()
    if e.kind ~= "day" then
        local sitting = OpenPieceOf(e)
        local selected = page.readingEncounter
        local encounter = ReadingScope(selected) and SameEntry(selected.entry, e) and selected.piece == page.piece
            and selected.offset == ReadingOffset(page) and selected.encounter or nil
        return { encounter = encounter, levelEntry = { kind = e.kind, level = e.level, week = e.week },
            sittingAt = sitting and sitting.from,
            owner = ns.ownGUID, book = BookKey(), store = ns.db, generation = ns.wipeGeneration,
            offset = offset - ((page.rubrics[page.open] or 1) - 1), clipped = clipped, fraction = fraction,
            focusKey = focus and focus.key, focusGroup = focus and focus.group }
    end
    return { day = e.day, at = dated and dated.from, outingRef = piece and Days.OutingRef(piece),
        levelOrder = e.estimateLow ~= nil or nil, stageAt = e.stageAt,
        owner = ns.ownGUID, book = BookKey(), store = ns.db, generation = ns.wipeGeneration,
        offset = offset, key = ReadingKey(item), clipped = clipped, fraction = fraction,
        block = item and item.readBlock, blockAt = blockAt, passageRef = item and item.readPassage,
        sourceAt = sourceAt, sourceRef = sourceRef,
        focusKey = focus and focus.key, focusGroup = focus and focus.group }
end

local function PassageAt(chapter, j, ctx, at)
    if type(at) ~= "number" then return end
    for _, phase in ipairs(Days.Passages(chapter, j, ctx)) do
        if at >= phase.from and at < phase.to then return phase end
    end
end

local function RestoreReading(page, position)
    if not ReadingScope(position) then return end
    if position.history and position.history == page.readHistory and YourDiary.ArchiveOpen(page) then
        local scope = ns.UI.Pad.Scope("yourdiary")
        local focus = ns.UI.Pad.Input.Active() and scope and scope.focus
        if focus then
            if position.focusKey and focus:Focus(position.focusKey, position.focusGroup) then return end
            local key = page.archive and page.archive.selectedKey
            if key and focus:Focus(key, "archiveDates") then return end
            if not focus:EnterGroup("archiveDates") then focus:EnterGroup("archiveControls") end
        end
        return
    end
    local entry = page.recap.entries[page.open]
    local chapter = entry and entry.pieces and entry.pieces[page.piece]
    local ref = position.passageRef
    local unavailable
    if ref and chapter and not page.readHistory then
        local j = ns.Journey.For(page.ctx.me)
        local phase = Days.ResolvePassage(chapter, j, page.ctx, ref)
        if not phase and position.sourceRef and position.outingRef ~= chapter.outingRef
            and Days.ReferenceAt(DayIndex(page), position.sourceAt) == position.sourceRef then
            phase = PassageAt(chapter, j, page.ctx, position.sourceAt)
        end
        unavailable = not phase
        if phase then ref = Days.PassageRef(chapter, phase) or ref end
    end
    local exact, semantic, samePhase, nearest, distance
    for i, item in ipairs(page.items or {}) do
        local inPassage = not ref or item.readPassage == ref
        local sameBlock = position.block and position.block == item.readBlock
        if inPassage and position.key and ReadingKey(item) == position.key then exact = i; break end
        if ref and inPassage then
            samePhase = samePhase or i
            if sameBlock then semantic = semantic or i end
        end
        if not ref and sameBlock and position.blockAt and item.readAt then
            local delta = math.abs(item.readAt - position.blockAt)
            if not distance or delta < distance then nearest, distance = i, delta end
        end
    end
    local row = not unavailable and (exact or semantic or samePhase or nearest)
    local offset = row and row - 1 or position.offset or 0
    if position.levelEntry then
        if not SameEntry(entry, position.levelEntry) then return end
        offset = math.max(0, offset + (page.rubrics[page.open] or 1) - 1)
    end
    if unavailable or (not row and position.key and not page.readHistory) then
        offset = math.max(0, (page.rubrics[page.open] or 1) - 1)
    end
    page.entries:SetOffset(offset)
    if not unavailable and page.entries.smooth and (exact or semantic or nearest or not position.key) then
        local item = page.items[offset + 1]
        if item then
            local height = item.height or ENTRY.unit
            local clipped = position.fraction and position.fraction * height or position.clipped
            if clipped then page.entries:SetPosition(page.entries.pos + math.max(0, math.min(clipped, height - 1))) end
        end
    end
    if position.levelEntry and position.encounter then YourDiary.RememberReadingEncounter(position.encounter) end
    local scope = ns.UI.Pad.Scope("yourdiary")
    if ns.UI.Pad.Input.Active() and scope and scope.focus and position.focusKey then
        local focus = scope.focus
        if (unavailable or not focus:Focus(position.focusKey, position.focusGroup)) and not page.readHistory then
            local current = row and ReadingKey(page.items[row])
            if not current or not focus:Focus(current, "left") then focus:Focus("rubric", "left") end
        end
    end
end

local READ_FOCUS = {
    rubric = true, ["day-history"] = true, ["reading-date"] = true, ["reading-order"] = true, ["chapter-contents"] = true,
    ["next-chapter"] = true, ["previous-chapter"] = true, ["route-map"] = true, ["chapter-route"] = true,
    ["outing-details"] = true,
}

-- Persist positions and structural keys only. A return in this session
-- may name a person or map mark, but a bookmark must not retain that name.
local function BookmarkKey(key)
    if type(key) ~= "string" then return nil end
    if READ_FOCUS[key] or key == "chapter-heading" or key == "chapter-time" or key == "quote"
        or key:match("^chapter:%d+$") or key:match("^chapter%-date:%d+$")
        or key:match("^passage%-route:%d+$") or key:match("^passage%-item:%d+$")
        or key:match("^passage:%d+:[%a_%-]+$") or key:match("^passage:%d+:visit:%d+$") then return key end
end

local function InTour()
    local tour = ns.UI.Tour
    return not ns.Setting("introSeen") or tour and (tour.step or tour.example) ~= nil
end

SaveReadingPosition = function()
    local page = YourDiary.page
    if not (page and page.daily) or page.tourReading or InTour() or ns.dbReadOnly then return end
    local from = page.routeMap or page.readHistory or page.history
    local position = from and from.readerPosition or ReadingPosition(page)
    if not position then return end
    local focusKey = position.focusGroup == "left" and BookmarkKey(position.focusKey)
    local key = BookmarkKey(position.key)
    if not key and position.key and position.key:match("^detail:") then key = "outing-details" end
    local exactBlock = key and key == position.key
    BookReading(true).position = { day = position.day, at = position.at, outingRef = position.outingRef,
        owner = position.owner, book = position.book, offset = exactBlock and position.offset or 0,
        clipped = exactBlock and position.clipped or nil, fraction = exactBlock and position.fraction or nil,
        key = key, block = exactBlock and position.block or nil,
        passageRef = exactBlock and position.passageRef or nil,
        blockAt = exactBlock and position.blockAt or nil, sourceAt = exactBlock and position.sourceAt or nil,
        sourceRef = exactBlock and position.sourceRef or nil,
        focusKey = focusKey, focusGroup = focusKey and "left" or nil }
end
function YourDiary.FollowPerson(guid)
    local journal = ns.UI.Journal
    if not (guid and journal.Route(guid)) then return end
    local page = YourDiary.page
    local position = page and ns.UI.JournalShowing("journey") and ReadingPosition(page)
    GameTooltip:Hide()
    if position then SaveReadingPosition() end
    journal.TurnTo("people")
    journal.outingReturn = position and { guid = guid, book = BookKey(), position = position } or nil
    ns.UI.SelectPerson(guid)
end

function YourDiary.ReturnFromPerson()
    local journal = ns.UI.Journal
    local from = journal.outingReturn
    if not from or from.book ~= BookKey() or not ReadingScope(from.position) then return false end
    journal.outingReturn = nil
    YourDiary.page.fromPerson = from.position
    journal.TurnTo("journey")
    return true
end

RefreshCue = function(page)
    local changed = page.daily and page.recap and not (page.readHistory or page.routeMap or page.calendarStatus:IsShown())
        and (page.readVersion ~= ns.dataVersion or page.roadVersion ~= ns.Journey.version
            or page.seenVersion ~= ns.seenVersion or page.day ~= ns.DayStart(ns.Now()))
    if page.refreshLink:IsShown() ~= not not changed then
        page.refreshLink:SetShown(not not changed)
        ns.UI.Pad.Refresh()
    end
end

local function LimitLink(link, width)
    link.shortened = width and link:GetWidth() > width or nil
    if link.shortened then
        link.label:SetWidth(width - (link.textPadding or 2))
        link:SetWidth(width)
    end
end

local function FitLink(link, label, width, font)
    link.label:SetFontObject(font)
    link.label:SetWordWrap(false)
    link.label:SetMaxLines(1)
    link.label:SetWidth(0)
    link:SetText(label)
    local textWidth = link.label:GetUnboundedStringWidth() or 0
    link:SetWidth(math.max(8, textWidth) + (link.textPadding or 2))
    LimitLink(link, width)
end

local function LinkTip(link, hint)
    local enter, leave = link:GetScript("OnEnter"), link:GetScript("OnLeave")
    Style.Tooltip(link, function(self)
        if self.target then return { { self:GetText() }, { self.target, nil, nil, nil, true } } end
        if type(hint) == "function" then return hint() end
        if hint then return hint end
        if self.shortened then return self:GetText() end
    end, "ANCHOR_TOP", function(self, over)
        if over then enter(self) else leave(self) end
    end)
end

local function ChapterTarget(page, step)
    local entries = page.recap.entries
    local entry = entries[page.open]
    if not (entry and not page.readHistory and not page.routeMap) then return end
    if entry.estimateLow then
        local k = (page.piece or 0) + step
        if entry.outings[k] then return page.open, k end
        local i = page.open + step
        local target = entries[i]
        if target then return i, (step < 0 and target.outings and #target.outings) or 1 end
        return
    end
    if not page.daily then return end
    local current = entry.outings[page.piece]
    local index, k = page.open, (page.piece or 0) + step
    while entries[index] do
        local target = entries[index]
        local chapter = target.outings[k]
        if chapter and chapter ~= current then
            -- A distinct chapter opens at its beginning, even when
            -- the nearest date holds a later part of it.
            local opening, first = Days.OutingAt(page.recap, chapter.from)
            if opening and opening.outings[first] == chapter then return opening.index, first end
            return index, k
        elseif chapter then
            k = k + step
        else
            index = index + step
            local adjacent = entries[index]
            k = adjacent and (step < 0 and #adjacent.outings or 1)
        end
    end
end


local function ReaderLink(parent, onClick, hint)
    local link = Style.Link(parent, FONT.strong, onClick)
    link:SetHeight(NAV_HEIGHT)
    LinkTip(link, hint)
    link:Hide()
    return link
end

local function ThumbTab(parent, onClick, hint)
    local tab = ReaderLink(parent, onClick, hint)
    tab.textPadding = THUMB_TABS.padding
    tab:SetHeight(THUMB_TABS.height)
    tab.label:ClearAllPoints()
    tab.label:SetPoint("CENTER", 0, -10)
    tab.label:SetJustifyH("CENTER")

    tab.icon = tab:CreateTexture(nil, "ARTWORK")
    tab.icon:SetSize(23, 23)
    tab.icon:SetPoint("CENTER", 0, 9)

    local stock = tab:CreateTexture(nil, "BACKGROUND")
    stock:SetAllPoints()
    local hasArt = stock:SetTexture(Style.JOURNAL_ART.indexTab) ~= false
    if hasArt then
        -- Turn the stock sideways, keeping its cut edge on the outside.
        stock:SetTexCoord(1, 0, 0.5, 0, 1, 1, 0.5, 1)
    end
    local hover = tab:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(0.99, 0.91, 0.74, 0.22)

    tab.selection = tab:CreateTexture(nil, "ARTWORK")
    tab.selection:SetPoint("TOPLEFT", tab.label, "BOTTOMLEFT", 0, -2)
    tab.selection:SetPoint("TOPRIGHT", tab.label, "BOTTOMRIGHT", 0, -2)
    tab.selection:SetHeight(2)
    tab.selection:SetColorTexture(unpack(Style.RUBRIC))
    function tab:SetSelected(selected, actionable)
        self:SetCurrent(selected)
        self.line:Hide()
        self.selection:SetShown(selected)
        hover:SetShown(actionable)
        if hasArt then
            if selected then stock:SetVertexColor(1, 1, 1, 1)
            else stock:SetVertexColor(0.82, 0.72, 0.59, 1) end
        else
            local paper, shade = Style.PAPER, selected and 1 or 0.82
            stock:SetColorTexture(paper[1] * shade, paper[2] * shade, paper[3] * shade, 1)
        end
    end
    return tab
end

local function PlaceThumbTab(page, tab, label, art, slot, selected, actionable)
    tab:SetSelected(selected, actionable)
    tab.icon:SetTexture(art)
    local width = THUMB_TABS.width - (selected and 0 or THUMB_TABS.overlap)
    FitLink(tab, label, width, FONT.strong)
    if tab.shortened then
        FitLink(tab, label, width, Style.FontVariant(FONT.strong, 12))
    end
    if tab.shortened then
        FitLink(tab, label, width, Style.FontVariant(FONT.reading, 11))
    end
    tab:SetWidth(width)
    tab:ClearAllPoints()
    local top = THUMB_TABS.top + slot * (THUMB_TABS.height + THUMB_TABS.gap)
    tab:SetPoint("TOPLEFT", page.parent, "TOPLEFT", THUMB_TABS.left, -top)
end

local function PlaceReadingTabs(page, show, reading, route, archive)
    local alternate = show and (#LevelIndex(page).entries > 0 or not page.daily)
    for _, tab in ipairs({ page.dateTab, page.orderCurrent, page.routeLink }) do tab:SetShown(show) end
    page.order:SetShown(alternate)
    if not show then return end
    local art = Style.JOURNAL_ART
    PlaceThumbTab(page, page.dateTab, L["Date"], art.dateTab, 0, archive, not archive)
    local chapter = page.daily and page.orderCurrent or page.order
    local level = page.daily and page.order or page.orderCurrent
    PlaceThumbTab(page, chapter, L["Chapter"], art.chapterTab, 1, reading and page.daily, chapter == page.order or not reading)
    PlaceThumbTab(page, level, L["Level"], art.levelTab, 2, reading and not page.daily, level == page.order or not reading)
    PlaceThumbTab(page, page.routeLink, L["Map"], art.mapTab, 3, route ~= nil, true)
end

local function LayoutHeader(page)
    local nameBottom = HEAD.name + math.ceil(page.name:GetStringHeight())
    local navTop = math.max(HEAD.navigation, nameBottom + 7)
    local contextual = page.readHistory or page.routeMap
    local listTop = contextual and (navTop + NAV_HEIGHT + 10)
        or math.max(HEAD.list, nameBottom + 8, REFRESH_TOP + page.refreshLink:GetHeight() + 6)
    if navTop == page.navTop and listTop == page.listTop then return false end
    page.navTop, page.listTop = navTop, listTop

    page.rule:SetPoint("TOPLEFT", LEFT_X, -navTop)
    for _, link in ipairs({ page.routeScope, page.historySearch }) do
        link:SetPoint("TOPRIGHT", page.parent, "TOPLEFT", LEFT_X + HEADER_WIDTH, -navTop)
    end
    page.entriesHeight = BOOK_H - listTop - HEAD.bottom
    page.entries:SetPoint("TOPLEFT", LEFT_X, -listTop)
    return true
end

local function PlaceRightPage(page)
    local top = CONTENT.TOP
    -- Scale the composition as one piece so its cropped maps, captions and
    -- focus positions continue to share their local coordinates.
    local scale = math.min(CONTENT.RIGHT_W / RIGHT_W, (CONTENT.FOOT - top) / RIGHT_H)
    local inset = (CONTENT.RIGHT_W - RIGHT_W * scale) / 2
    page.rightOrigin:SetPoint("TOPLEFT", page.parent, "TOPLEFT", CONTENT.RIGHT_X + inset, -top)
    page.right:SetScale(scale)
end

local function RouteReviewBack(page, reading)
    local trail = page.outingTrail
    local active = reading and trail and trail[#trail].routeReview
    local back = page.routeReviewBack
    if active and not back then
        back = CreateFrame("Frame", nil, page.parent)
        page.routeReviewBack = back
        local function Enable()
            local enabled = back:IsVisible() and not (InCombatLockdown and InCombatLockdown())
            back:EnableKeyboard(enabled)
            if enabled then back:SetPropagateKeyboardInput(true) end
        end
        back:SetScript("OnShow", Enable)
        back:SetScript("OnKeyDown", function(_, key)
            if InCombatLockdown and InCombatLockdown() then return end
            local pad, current = ns.UI.Pad, page.outingTrail
            local take = (key == "BACKSPACE" or key == "ESCAPE") and not page.routeMap and not page.readHistory
                and current and current[#current].routeReview and not pad.Input.Active() and pad.Top() == pad.Scope("yourdiary")
                and not (GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus())
                and not (IsControlKeyDown() or IsAltKeyDown() or IsShiftKeyDown())
            back:SetPropagateKeyboardInput(not take)
            if take then YourDiary.ReturnToOuting() end
        end)
        ns.On("PLAYER_REGEN_DISABLED", Enable)
        ns.On("PLAYER_REGEN_ENABLED", Enable)
        Enable()
    end
    if back then back:SetShown(not not active) end
end

local function SyncReadingControls(page, items)
    local e = page.recap.entries[page.open]
    local history, route = page.readHistory, page.routeMap
    local daily = page.daily and e ~= nil

    local reading = e ~= nil and not history and not route
    RouteReviewBack(page, reading)
    local showTabs = reading or route ~= nil
    local back = daily and L["Back to chapter"] or L["Back to the diary"]
    local historyLabel = history and (history.manage and L["Entries"] or back) or L["Entries"]

    FitLink(page.dayHistory, historyLabel, reading and ENTRIES_WIDTH or TURN_WIDTH, FONT.strong)
    page.dayHistory:SetShown(reading or history ~= nil)
    page.routeBack:SetShown(route ~= nil)
    page.historySearch:SetShown(daily and history ~= nil and not history.manage)
    page.routeScope:SetShown(route ~= nil and route.canScope == true)
    page.rule:SetShown(not (reading or history or route))
    page.right:SetShown(not history)
    PlaceReadingTabs(page, showTabs, reading, route, false)
    if reading then
        page.dayHistory:ClearAllPoints()
        page.dayHistory:SetPoint("TOPRIGHT", page.parent, "TOPLEFT", LEFT_X + HEADER_WIDTH, -HEAD.name)
    elseif history then
        page.dayHistory:ClearAllPoints()
        page.dayHistory:SetPoint("TOPLEFT", page.parent, "TOPLEFT", LEFT_X, -page.navTop)
    elseif route then
        FitLink(page.routeBack, back, TURN_WIDTH, FONT.strong)
        page.routeBack:ClearAllPoints()
        page.routeBack:SetPoint("TOPLEFT", page.parent, "TOPLEFT", LEFT_X, -page.navTop)
        if route.canScope then
            local toChapter = (route.phase and route.chapterOnly) or (not route.phase and not route.chapterOnly)
            FitLink(page.routeScope, toChapter and L["This chapter"] or L["Whole day"], TURN_WIDTH, FONT.small)
        end
    end
    RefreshCue(page)

    local footer = 0
    for step, button in pairs(page.chapterTurns) do
        local i, k = ChapterTarget(page, step)
        local target = i and page.recap.entries[i]
        button:SetShown(target ~= nil)
        button.targetText:SetShown(target ~= nil)
        if target then
            local chapter, current = target.outings and target.outings[k], e.outings[page.piece]
            local isChapter = chapter and (i == page.open or chapter.multiDate or chapter.focusZone or chapter.focusName
                or (current and (current.multiDate or current.focusZone or current.focusName)))
            if target.stageAt and i ~= page.open then
                isChapter = target.day == e.day
            elseif target.estimateLow and target.day ~= e.day then
                isChapter = false
            end
            local label = not chapter and L["Next level"] or step < 0 and (isChapter and L["Previous chapter"] or L["Previous day"])
                or (isChapter and L["Next chapter"] or L["Next day"])
            FitLink(button, label, nil, FONT.small)
            button.label:SetWordWrap(true)
            button.label:SetMaxLines(0)
            button.label:SetWidth(TURN_WIDTH - TURN_PADDING - 4)
            button:SetWidth(TURN_WIDTH)
            button:SetHeight(math.max(18, math.ceil(button.label:GetStringHeight()) + 2))
            local targetPiece = isChapter and YourDiary.PiecesOf(target)[k]
            local heading = target.chapterHeadings and target.chapterHeadings[k]
            button.target = not chapter and ns.UI.JourneyText.Title(target, page.now)
                or targetPiece and YourDiary.ChapterLabel(targetPiece, true, heading) or Format.DayLabel(target.day, page.now)
            if target.stageAt and i ~= page.open then
                button.target = ns.Fmt(L["%1$s, %2$s"], Format.DayMonth(target.day, page.now), Format.Clock(target.from))
            end
            button.targetText:SetText(button.target)
            local destinationHeight = math.min(PREVIEW_HEIGHT, math.ceil(button.targetText:GetStringHeight()))
            button:SetHitRectInsets(0, 0, 0, -destinationHeight)
            footer = math.max(footer, button:GetHeight() + destinationHeight + 2)
        end
    end
    local extra = math.max(0, footer + FOOT_INSET + TURN_GAP - HEAD.bottom)
    local edge = BOOK_H - HEAD.bottom - extra
    local top = edge + TURN_GAP
    page.turnRule:SetShown(footer > 0)
    if footer > 0 then
        page.turnRule:SetPoint("TOPLEFT", page.parent, "TOPLEFT", LEFT_X, -edge - 2)
    end
    for step, button in pairs(page.chapterTurns) do
        local x = LEFT_X + (step < 0 and 0 or TURN_WIDTH + LINK_GAP)
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", page.parent, "TOPLEFT", x, -top)
    end
    local viewport = page.entriesHeight - extra
    page.entries:SetNumRows(math.floor(viewport / ENTRY.unit))
    local smooth = daily and viewport or nil
    if not smooth then
        local rowRoom = page.entries.numRows * ENTRY.unit
        for _, item in ipairs(items) do
            if item.height and item.height > rowRoom then smooth = viewport; break end
        end
    end
    if page.entries.smooth ~= smooth then page.entries:SetSmooth(smooth) end
end

--------------------------------------------------------------------------
-- The right page
--------------------------------------------------------------------------

-- The setting off with a road kept: said under the plates, with the way
-- back.
local function PlaceOff(full)
    local page = YourDiary.page
    page.off:ClearAllPoints()
    page.keep:ClearAllPoints()
    if full then
        page.keep:SetPoint("BOTTOMRIGHT", page.right, "BOTTOMRIGHT", -FOOT.inset, OFF.bottom)
        page.off:SetPoint("BOTTOMLEFT", page.right, "BOTTOMLEFT", OFF.fullX, OFF.bottom)
        page.off:SetWidth(RIGHT_W - OFF.fullX - FOOT.inset - FOOT.gap - page.keep:GetWidth())
    else
        local aboveLink = OFF.bottom + page.keep:GetHeight() + OFF.gap
        page.keep:SetPoint("BOTTOMLEFT", page.right, "BOTTOMLEFT", OFF.x, OFF.bottom)
        page.off:SetPoint("BOTTOMLEFT", page.right, "BOTTOMLEFT", OFF.x, aboveLink)
        page.off:SetWidth(RIGHT_W - OFF.x - FOOT.inset)
        page.pauseFoot = RIGHT_H - aboveLink - math.ceil(page.off:GetStringHeight()) - OFF.captionGap
    end
end

-- The run `id` of `e` (an entry or a piece), or nil where it is not one
-- of its runs with a page.
local function RunOf(e, id)
    for _, visit in ipairs(RunsOf(e)) do
        if visit.id == id then return visit end
    end
end

-- What the right page shows of entry `e`: its open piece, or the entry
-- whole where it is spliced.
local function Shown(e)
    return e and (OpenPieceOf(e) or e)
end

local function FinishRight(page, shown)
    for i = shown + 1, #page.plates do page.plates[i]:Hide() end
    for _, pool in ipairs(page.rightPools) do pool:Finish() end
    -- DrawFull and DrawRouteMap reserved and placed the notice with their footer.
    if page.off:IsShown() and not page.foot.name:IsShown() and (page.routeMap or page.mode == "full") then PlaceOff(true) end
    ns.UI.EntryLink.PageDrawn(page)
    ns.UI.Pad.Refresh()
end

-- The right page for the open entry: the open piece's plates or one of its
-- runs (UI/Journey/Run.lua), or one zone's full page. An outing passage or
-- an earlier visit opens the zone at that outing's scope.
-- Drawn as it opens or turns, from pools; never per frame.
local function DrawRight()
    local page = YourDiary.page
    if YourDiary.ArchiveOpen(page) then return end
    page.pauseFoot = nil
    if page.off:IsShown() then PlaceOff(false) end
    local recap = page.recap
    local e = recap and recap.entries[page.open]
    local piece = Shown(e)
    for _, pool in ipairs(page.rightPools) do pool:Begin() end
    page.links = {}
    page.nothing:Hide()
    if page.adventure then page.adventure:Hide() end
    if page.routeReview then page.routeReview:Hide() end
    if page.outingFit then
        page.outingFit:Hide()
        page.outingWorld:Hide()
        page.outingTerrain:Hide()
        page.outingOverviewTerrain:Hide()
    end
    FaceHistory.Hide(page)
    if not e or page.mode ~= "full" then page.faceReading = nil end
    for _, part in pairs({ page.foot.name, page.foot.meta, page.foot.hint }) do part:Hide() end
    if page.routeMap then
        HideRun()
        HideMatch()
        return FinishRight(page, YourDiary.DrawRouteMap())
    end
    local shown = 0
    local visit
    if e and page.mode == "run" then
        -- Keep the contents on the outing we opened from. A retained run
        -- has a roster even when it earned no contents entry of its own.
        local source = page.runTrail and RunOf(piece, page.runTrail[1].id)
        if source then
            visit = ns.history.instances[page.runVisit]
            if not visit then
                page.runVisit, page.runTrail, visit = source.id, nil, source
            end
        else
            page.runTrail = nil
            visit = RunOf(piece, page.runVisit)
        end
    else
        page.runTrail = nil
    end
    if not visit then HideRun() end
    -- A battleground's pages (UI/Journey/Match.lua): one match, or the
    -- evening's overview; the match's way back where its session has one.
    local match, session = nil, nil
    if page.mode == "match" then
        local _, of
        match, of = MatchOf(piece, page.matchId)
        if not match then
            local standalone = ns.Matches.Get(page.matchId)
            if ns.Arathi.Has(standalone) and standalone.me == ns.ownGUID then match = standalone end
        end
        page.matchBack = of and ns.Matches.HasOverview(of) and of.key or nil
    elseif e and page.mode == "matches" then
        session = SessionOf(piece, page.session)
    end
    if not (match or session) then HideMatch() end
    if e or match then
        if visit then
            shown = DrawRun(piece, visit)
        elseif match then
            shown = DrawMatch(piece, match, page.matchBack)
        elseif session then
            shown = DrawEvening(piece, session)
        elseif page.mode == "full" and page.fullMap then
            shown = DrawFull((page.passageMap or page.history) and piece or e)
        else
            page.mode = "plates"
            shown = DrawPlates(piece)
        end
    end
    FinishRight(page, shown)
end

--------------------------------------------------------------------------
-- Construction and refresh
--------------------------------------------------------------------------

local function BuildPage(parent, panel)
    local page = { parent = parent, plates = {}, sheets = {}, moments = {}, mode = "plates", links = {} }
    YourDiary.page = page
    local store = ns.Cartography.Store
    local preferred = store.Preferred()
    store.Subscribe(page, function()
        local current = store.Preferred()
        if preferred == current then return end
        preferred = current
        if ns.UI.JournalShowing("journey") then
            local plate = page.plates[1]
            if not page.routeMap and page.mode == "full" and plate and plate.look then
                page.fullView = plate.look.goal
            end
            ns.UI.RedrawJourneyPage()
        end
    end)
    local INK = Style.INK

    -- The character.
    page.name = Style.Text(parent, FONT.readingName)
    page.name:SetPoint("TOPLEFT", LEFT_X + NAME_INSET, -HEAD.name)
    page.name:SetWidth(HEADER_WIDTH - NAME_INSET - ENTRIES_WIDTH - LINK_GAP)
    page.name:SetWordWrap(true)
    page.name:SetNonSpaceWrap(true)
    page.name:SetMaxLines(2)

    page.rule = parent:CreateTexture(nil, "ARTWORK")
    page.rule:SetSize(HEAD.ruleW, 1)
    page.rule:SetPoint("TOPLEFT", LEFT_X, -HEAD.navigation)
    Style.Shade(page.rule, "HORIZONTAL", INK[1], INK[2], INK[3], Style.HAIRLINE, 0)
    page.dateTab = ThumbTab(parent, function() YourDiary.OpenDateTab() end)
    page.order = ThumbTab(parent, function()
        if YourDiary.ArchiveOpen(page) then ToggleHistory() end
        YourDiary.RequestReadingOrder()
    end)
    page.orderCurrent = ThumbTab(parent, function()
        if YourDiary.ArchiveOpen(page) then ToggleHistory()
        elseif page.routeMap then ToggleRouteMap() end
    end)
    page.routeLink = ThumbTab(parent, function()
        if YourDiary.ArchiveOpen(page) then ToggleHistory() end
        ToggleRouteMap()
    end,
        function() return page.routeMap and page.routeBack:GetText() or L["Open map"] end)
    page.routeBack = ReaderLink(parent, function() ToggleRouteMap() end)
    page.routeScope = Style.Link(parent, FONT.small, function() ToggleRouteScope() end)
    page.routeScope:SetPoint("TOPRIGHT", parent, "TOPLEFT", LEFT_X + HEADER_WIDTH, -HEAD.navigation)
    LinkTip(page.routeScope)
    page.routeScope:Hide()
    page.dayHistory = ReaderLink(parent, function() YourDiary.RequestHistory() end)
    page.historySearch = Style.Link(parent, FONT.small, function() YourDiary.EditMemorySearch(page) end)
    page.historySearch:SetPoint("TOPRIGHT", parent, "TOPLEFT", LEFT_X + HEADER_WIDTH, -HEAD.navigation)
    FitLink(page.historySearch, L["Find a memory"], TURN_WIDTH, FONT.small)
    LinkTip(page.historySearch)
    page.historySearch:Hide()
    page.refreshLink = Style.Link(parent, FONT.small, function() ns.UI.RefreshJourneyPage(false) end)
    page.refreshLink:SetPoint("TOPRIGHT", parent, "TOPLEFT", LEFT_X + HEADER_WIDTH, -REFRESH_TOP)
    FitLink(page.refreshLink, L["Refresh this page"], ENTRIES_WIDTH, FONT.small)
    LinkTip(page.refreshLink)
    page.refreshLink:Hide()
    page.calendarStatus = Style.Text(parent, FONT.faded)
    page.calendarStatus:SetPoint("TOPRIGHT", parent, "TOPLEFT", LEFT_X + HEADER_WIDTH, -REFRESH_TOP)
    page.calendarStatus:Hide()
    parent:HookScript("OnHide", function()
        YourDiary.CancelHistoryRequest()
        SaveReadingPosition()
        local search = page.archive and page.archive.search
        if search and search:HasFocus() then search:ClearFocus() end
    end)
    panel:HookScript("OnHide", function()
        YourDiary.CancelHistoryRequest()
        if ns.UI.JournalView() == "journey" then SaveReadingPosition() end
        if YourDiary.ArchiveOpen(page) then
            YourDiary.Archive.Hide(page)
            page.readHistory = nil
        end
    end)
    parent:HookScript("OnUpdate", function(_, elapsed)
        if not page.daily or not page.recap then return end
        page.refreshElapsed = (page.refreshElapsed or 0) + elapsed
        if page.refreshElapsed < 1 then return end
        page.refreshElapsed = 0
        RefreshCue(page)
    end)

    page.measure = Style.Text(parent, FONT.reading)
    page.measure:SetWidth(YourDiary.STORY_WIDTH)
    page.measure:SetWordWrap(true)
    page.measure:SetNonSpaceWrap(true)
    page.measure:SetSpacing(ENTRY.leading)
    page.measure:Hide()

    -- The entries.
    local listH = BOOK_H - HEAD.list - HEAD.bottom
    page.entriesHeight = listH
    page.entries = ns.UI.Journal.List(parent, ENTRY.unit, ENTRY.rows, BuildEntryRow, UpdateEntryRow,
        LEFT_W, "TOPLEFT", LEFT_X, -HEAD.list)

    -- A short ink rule separates the page turns from the scrolling story.
    local ink = Style.RUBRIC
    page.turnRule = parent:CreateTexture(nil, "ARTWORK")
    page.turnRule:SetSize(HEADER_WIDTH, 1)
    Style.Shade(page.turnRule, "HORIZONTAL", INK[1], INK[2], INK[3], 0.5, 0.25)
    page.turnRule:Hide()
    page.chapterTurns = {}
    for _, step in ipairs({ -1, 1 }) do
        local direction = step
        local button = Style.Link(parent, FONT.small, function() YourDiary.TurnChapter(direction) end)
        local side = step < 0 and "LEFT" or "RIGHT"
        local inset = -step * TURN_PADDING
        button.label:ClearAllPoints()
        button.label:SetPoint(side, inset, 0)
        button.label:SetJustifyH(side)
        button:SetColor(unpack(ink))
        button.line:Hide()
        local startX = step < 0 and 9 or TURN_WIDTH - 9
        local tipX = startX + step * 5
        Style.Stroke(button, "ARTWORK", startX, 5, tipX, 9, ink, 1, 1.6)
        Style.Stroke(button, "ARTWORK", tipX, 9, startX, 13, ink, 1, 1.6)
        button.label:SetWordWrap(false)
        button.label:SetMaxLines(1)
        local target = Style.Text(button, FONT.small)
        target:SetPoint("TOP" .. side, button, "BOTTOM" .. side, inset, 0)
        target:SetJustifyH(side)
        target:SetWidth(TURN_WIDTH - TURN_PADDING - 4)
        target:SetTextColor(unpack(Style.INK_SECONDARY))
        target:SetWordWrap(true)
        target:SetNonSpaceWrap(true)
        target:SetMaxLines(PREVIEW_LINES)
        button.targetText = target
        LinkTip(button)
        button:HookScript("OnEnter", function(self) self.line:Show() end)
        button:HookScript("OnLeave", function(self) self.line:Hide() end)
        button:Hide()
        target:Hide()
        page.chapterTurns[step] = button
    end

    -- The right page: the plates, their captions and notes, the leaders
    -- over the plates, and the full page's line.
    -- Position the scaled album against a separate unscaled point so its
    -- header and foot are measured in the book's coordinates.
    page.rightOrigin = CreateFrame("Frame", nil, parent)
    page.rightOrigin:SetSize(1, 1)
    page.right = CreateFrame("Frame", nil, parent)
    page.right:SetPoint("TOPLEFT", page.rightOrigin, "TOPLEFT", 0, 0)
    page.right:SetSize(RIGHT_W, RIGHT_H)
    PlaceRightPage(page)
    page.leaders = CreateFrame("Frame", nil, page.right)
    page.leaders:SetAllPoints(page.right)
    page.leaders:SetFrameLevel(page.right:GetFrameLevel() + LEADERS.level)
    page.leaderPool = Handout(function()
        local stroke = page.leaders:CreateTexture(nil, "OVERLAY")
        if stroke.SetSnapToPixelGrid then
            stroke:SetSnapToPixelGrid(false)
            stroke:SetTexelSnappingBias(0)
        end
        return stroke
    end)
    page.dotPool = Handout(function()
        local dot = page.leaders:CreateTexture(nil, "OVERLAY")
        if dot.SetSnapToPixelGrid then
            dot:SetSnapToPixelGrid(false)
            dot:SetTexelSnappingBias(0)
        end
        return dot
    end)
    page.headingPool = Handout(function()
        local text = Style.Text(page.right, FONT.noteWritten)
        text:SetWordWrap(true)
        return text
    end)
    page.captionPool = Handout(function()
        local text = Style.Text(page.right, FONT.body)
        text:SetWordWrap(true)
        text:SetSpacing(2)
        return text
    end)
    page.notePool = Handout(NewNote)
    -- Every registered kind's notes (JourneyMargin.Register): the cards
    -- and slips, each kind's pool made here (page[spec.pool]), and the
    -- lists of pools the page draws and the margin rolls back.
    EnsurePools()

    page.nothing = Style.Text(page.right, FONT.faded)
    page.nothing:SetPoint("TOPLEFT", NOTHING.x, -NOTHING.y)
    page.nothing:SetWidth(NOTHING.w)
    page.nothing:Hide()

    local foot = {}
    page.foot = foot
    foot.name = Style.Text(page.right, FONT.page)
    foot.name:SetWordWrap(true)
    foot.meta = Style.Text(page.right, FONT.small)
    foot.meta:SetWordWrap(true)
    -- No way back but the map itself: a click on it (FULLZOOM's DRAG), so
    -- the hint says so.
    foot.hint = Style.Text(page.right, FONT.small)
    foot.hint:SetText(FOOT.words)
    for _, part in pairs(foot) do part:Hide() end

    -- The setting off with a road already kept: said under the plates.
    page.off = Style.Text(page.right, FONT.small)
    page.off:SetWordWrap(true)
    page.off:SetText(L["Your road is not being kept just now."])
    page.keep = Style.Link(page.right, FONT.body, function()
        ns.JourneyCapture.SetEnabled(true)
        ns.UI.RefreshJourneyPage()
    end)
    page.keep:SetText(L["Keep it again"])
    PlaceOff(false)

    return page
end

-- What the page shows: "entries" (a road to recap: anything kept, the
-- stop or road still open included, or a level reached), or "on" or "off"
-- for the empty page, by the setting.
local function State()
    local j = ns.Journey.Mine()
    local page = YourDiary.page
    if ns.Arathi.Live() or (page.mode == "match" and ns.Arathi.Has(ns.Matches.Get(page.matchId))) then return "entries" end
    if ns.Journey.Any(j) or Days.HasCards(j) then return "entries" end
    if ns.ReadingSources.HasEntries(ns.ownGUID) then return "entries" end
    if ns.Journey.DeathHistoryDays and next(ns.Journey.DeathHistoryDays(ns.ownGUID)) then return "entries" end
    if ns.JournalMemories and #ns.JournalMemories.EncounterNotes(ns.ownGUID) > 0 then return "entries" end
    if ns.ChronicleBridge.HasHistory(ns.ownGUID) then return "entries" end
    if ns.JournalMemories and #ns.JournalMemories.Dates(ns.ownGUID) > 0 then return "entries" end
    local ctx = ns.JourneyRecap.Context(ns.ownGUID)
    if #ctx.visits > 0 or #ctx.sessions > 0 or #ctx.notes > 0 then return "entries", ctx end
    return ns.JourneyCapture.On() and "on" or "off"
end

local function ShowRoad(shown)
    local page = YourDiary.page
    page.entries:SetShown(shown and not YourDiary.ArchiveOpen(page))
    if not shown then
        if page.archive then YourDiary.Archive.Hide(page) end
        page.name:Show()
        page.dateTab:Hide()
        page.order:Hide()
        page.orderCurrent:Hide()
        page.turnRule:Hide()
        page.routeLink:Hide()
        page.routeBack:Hide()
        page.routeScope:Hide()
        page.dayHistory:Hide()
        page.historySearch:Hide()
        for _, button in pairs(page.chapterTurns) do button:Hide(); button.targetText:Hide() end
        page.rule:Show()
    end
    page.right:SetShown(shown and not page.readHistory)
    if not shown and not page.empty then page.empty = BuildEmpty(page.parent) end
    if page.empty then page.empty:SetShown(not shown) end
end

local function CurrentMapView(page)
    local plate = page.plates[1]
    local goal = plate and plate.look and plate.look.goal
    if goal then return { f = goal.f, cx = goal.cx, cy = goal.cy } end
end

local function BuildRoute(scope)
    return scope and RouteMap.ScopeVisits(ns.Journey.Mine(), scope, YourDiary.page.ctx) or {}
end

local function PhaseRoute(page, phase)
    local visits = page.phaseRoutes[phase]
    if not visits then
        visits = BuildRoute(phase)
        page.phaseRoutes[phase] = visits
    end
    return visits
end

local function HasMapReview(visits)
    return #visits > 0 or #RouteMap.ReviewSteps(visits, 1) > 0
end

function YourDiary.PassageHasRoute(phase)
    return HasMapReview(PhaseRoute(YourDiary.page, phase))
end

local function ChapterRoute(page, chapter)
    local cached = page.chapterRoute
    if cached and cached.chapter == chapter then return cached.visits end
    local visits = BuildRoute(chapter)
    page.chapterRoute = { chapter = chapter, visits = visits }
    return visits
end

local function SyncRoute(page)
    local route = page.routeMap
    local e = page.recap.entries[page.open]
    local day = e and e.kind == "day" and not e.stageAt and e or nil
    local chapter = day and OpenPieceOf(day)
    local sameDay = day and route.day and route.day.day == day.day
    if route.day ~= day or route.version ~= page.readVersion or route.roadVersion ~= page.roadVersion then
        route.day, route.dayVisits = day, day and RouteMap.DayVisits(ns.Journey.Mine(), day, page.ctx) or nil
    end
    route.canScope = chapter ~= nil and (route.phase ~= nil or chapter.multiDate or #day.outings > 1)
        and (#ChapterRoute(page, chapter) > 0 or route.chapterOnly and HasMapReview(ChapterRoute(page, chapter)))
    -- Keep the whole-day atlas available from an unmapped chapter. Its
    -- review still starts in the chapter the reader actually opened.
    if route.scope == nil and day and chapter and not RouteMap.VisitForChapter(route.dayVisits, chapter) then
        route.reviewFromChapter = true
    end
    if not route.canScope then route.chapterOnly = nil end
    local scope = route.phase or (route.chapterOnly and chapter) or day or Shown(e)
    if route.scope == scope and route.visits and route.version == page.readVersion
        and route.roadVersion == page.roadVersion then return end
    local prior = route.visits and route.visits[route.index]
    if route.scope and scope and route.scope.from ~= scope.from then route.detail = nil end
    local selected = route.moment
    local view = prior and route.drawn == prior and CurrentMapView(page)
    route.scope, route.index, route.moment, route.drawn, route.view = scope, 1, nil, nil, nil
    route.version, route.roadVersion = page.readVersion, page.roadVersion
    route.visits = route.phase and PhaseRoute(page, scope) or route.chapterOnly and ChapterRoute(page, chapter)
        or route.dayVisits or BuildRoute(scope)
    if prior then
        local sameStart, overlap
        for i, visit in ipairs(route.visits) do
            if visit.mapID == prior.mapID then
                local moment = RouteMap.MatchMoment(visit, selected)
                if moment then
                    route.index, route.view, route.moment = i, view, moment
                    return
                end
                if visit.from <= prior.from and visit.to > prior.from then
                    sameStart = sameStart or i
                elseif sameDay and visit.from < prior.to and visit.to > prior.from then
                    overlap = overlap or i
                end
            end
        end
        local index = sameStart or overlap
        if index then
            route.index, route.view = index, view
            return
        end
    end
    if chapter then route.index = RouteMap.VisitForChapter(route.visits, chapter) or 1 end
end

-- Keep the reader's place when the entries or route itinerary are rebuilt.
-- With the pad in hand, a different level opens at its top.
local archiveCallbacks = {
    open = function(i, chapter) return YourDiary.OpenArchiveChapter(i, chapter) end,
    back = function() return ToggleHistory() end,
    preferred = function(entry) return ResumeChapter(entry) end,
}
local datedArchiveCallbacks = {
    open = archiveCallbacks.open, back = archiveCallbacks.back,
    preferred = archiveCallbacks.preferred,
    tools = function() return YourDiary.OpenArchiveTools() end,
}

local function ShowArchive(page)
    for _, control in ipairs({ page.name, page.entries, page.right, page.rule, page.turnRule,
        page.dayHistory, page.historySearch, page.routeBack,
        page.routeScope, page.refreshLink }) do
        control:Hide()
    end
    for _, turn in pairs(page.chapterTurns) do turn:Hide(); turn.targetText:Hide() end
    PlaceReadingTabs(page, true, false, nil, true)
    YourDiary.Archive.Show(page, DayIndex(page), page.readHistory.seedDay,
        page.daily and datedArchiveCallbacks or archiveCallbacks)
end

local function Rebuild(keep, steady)
    local page = YourDiary.page
    if not page.calendarRequest then page.calendarStatus:Hide() end
    if YourDiary.ArchiveOpen(page) then
        ShowArchive(page)
        YourDiary.MemoryHistory.RefreshSources()
        return
    end
    if page.archive then YourDiary.Archive.Hide(page) end
    page.name:Show()
    page.entries:Show()
    local solo = YourDiary.Solo()
    if solo and page.soloOf ~= page.open then keep, steady = false, nil end
    page.soloOf = solo and page.open or nil
    local before = steady and page.rubrics and page.rubrics[steady]
    local offset = page.entries.offset or 0
    local items, rubrics
    if page.routeMap then
        SyncRoute(page)
        page.measure:SetWidth(YourDiary.STORY_WIDTH)
        items, rubrics = RouteMap.Items(page), {}
    elseif page.readHistory then
        local entry = page.recap.entries[page.open]
        if page.readHistory.manage and entry then
            items, rubrics = YourDiary.ManagementItems(page, entry), {}
        else
            local index = DayIndex(page)
            local current, k = entry, page.piece
            if not page.daily and entry then
                local sitting = OpenPieceOf(entry) or entry
                local at = sitting.from or sitting.at
                if at then
                    current, k = Days.OutingAt(index, at)
                    current = current or index.dates[Days.DateOf(index, at)]
                end
            end
            items, rubrics = YourDiary.HistoryItems(page, index, current, k), {}
        end
    else
        items, rubrics = EntryItems(page.recap, page.now, page.fights)
    end
    local wasSmooth = not not page.entries.smooth
    LayoutHeader(page)
    SyncReadingControls(page, items)
    local changedScroll = not not page.entries.smooth ~= wasSmooth
    page.items, page.rubrics = items, rubrics
    page.newest = rubrics[#page.recap.entries]
    page.entries:SetData(items, keep and not changedScroll)
    if keep and changedScroll then page.entries:SetOffset(offset) end
    if before and rubrics[steady] then
        page.entries:SetOffset(math.max(0, rubrics[steady] - (before - offset)))
    end
    YourDiary.MemoryHistory.RefreshSources()
    -- (the rows were handed round: the pad's box finds its words again;
    -- with the pad down this does nothing)
    ns.UI.Pad.Refresh()
end
YourDiary.Rebuild = Rebuild

ToggleRouteMap = function()
    local page = YourDiary.page
    local entry = page and page.recap and page.recap.entries[page.open]
    if not entry or page.readHistory then return false end
    GameTooltip:Hide()
    local route = page.routeMap
    if route then
        page.routeMap, page.fullView = nil, route.returnView
    else
        page.routeMap = {
            offset = page.entries.offset, scroll = page.entries.smooth and page.entries.pos, index = 1,
            readerPosition = ReadingPosition(page, true),
            readingAt = not page.daily and ReadingMoment(page, entry, OpenPieceOf(entry)) or nil,
            returnView = page.mode == "full" and not page.faceReading and CurrentMapView(page) or nil,
        }
    end
    Rebuild(false)
    if route then page.entries:SetOffset(route.offset) end
    DrawRight()
    if route then RestoreReading(page, route.readerPosition) end
    return true
end
YourDiary.ToggleRouteMap = ToggleRouteMap

ToggleRouteScope = function()
    local page = YourDiary.page
    local route = page and page.routeMap
    if not (route and route.canScope) then return false end
    route.reviewFromChapter, route.reviewKey = nil, nil
    GameTooltip:Hide()
    local back = route.phase and route.beforePassage
    local at = route.phase and route.phase.from
    if route.phase then
        route.phase, route.phaseRef = nil, nil
        route.beforePassage = nil
    else
        route.chapterOnly = not route.chapterOnly
    end
    route.detail = nil
    Rebuild(false)
    if back then
        page.entries:SetPosition(back)
        for i, item in ipairs(page.items) do
            if item.chapterKey == "passage-route:" .. at then page.entries:Reveal(i); break end
        end
    end
    DrawRight()
    if page.adventure and page.adventure:IsShown() then page.adventure:Fit() end
    return true
end
YourDiary.ToggleRouteScope = ToggleRouteScope

function YourDiary.SelectRoutePassage(phase)
    local page = YourDiary.page
    local route = page and page.routeMap
    if not (route and not route.phase) then return false end
    route.reviewFromChapter, route.reviewKey = nil, nil
    route.beforePassage = page.entries.pos
    route.phase, route.phaseRef = phase, phase.passageRef
    route.detail = nil
    Rebuild(false)
    DrawRight()
    if page.adventure and page.adventure:IsShown() then page.adventure:Fit() end
    return true
end

local function RevealCurrentDate(page)
    for i, item in ipairs(page.items) do
        if item.current then
            page.entries:Reveal(i)
            local nextItem = page.items[i + 1]
            if nextItem and nextItem.memoryKey == "manage-page" then page.entries:Reveal(i + 1) end
            break
        end
    end
end

ToggleHistory = function(prepared)
    local page = YourDiary.page
    local entry = page and page.recap and page.recap.entries[page.open]
    local route = page and page.routeMap
    if not entry or route and not prepared then return false end
    GameTooltip:Hide()
    local from = page.readHistory
    if from and from.manage then
        if YourDiary.CancelBookRewritePreview() then return true end
        local offset = from.manage.offset
        from.manage, page.storyPicker = nil, nil
        Rebuild(false)
        page.entries:SetOffset(offset)
        return true
    end
    if from and from.legacy then
        from.legacy = nil
        Rebuild(false)
        return true
    end
    if from then
        page.readHistory = nil
    else
        local seed, position = prepared and prepared.seedDay, ReadingPosition(page, true)
        if not prepared then
            local at = not page.daily and ReadingMoment(page, entry, OpenPieceOf(entry))
            seed = page.daily and entry.day or at and Days.DateOf(DayIndex(page), at)
        end
        local offset, scroll = page.entries.offset, page.entries.smooth and page.entries.pos
        if route then
            -- The calendar replaces the map directly. Return to the same
            -- reading the map opened from, with focus on the opening control.
            if route.readerPosition then
                local reading = {}
                for key, value in pairs(route.readerPosition) do reading[key] = value end
                reading.focusKey, reading.focusGroup = position and position.focusKey, position and position.focusGroup
                position = reading
            end
            offset, scroll = route.offset, route.scroll
            page.routeMap, page.fullView = nil, route.returnView
        end
        page.readHistory = { offset = offset, scroll = scroll, readerPosition = position, seedDay = seed }
    end
    Rebuild(false)
    if from then
        DrawRight()
        if page.entries.smooth and from.scroll then page.entries:SetPosition(from.scroll)
        else page.entries:SetOffset(from.offset) end
        RestoreReading(page, from.readerPosition)
    end
    return true
end
YourDiary.ToggleHistory = ToggleHistory

local CALENDAR_SLICE_MS = 3

function YourDiary.CancelHistoryRequest()
    local page = YourDiary.page
    if not (page and page.calendarStatus) then return false end
    local pending = page.calendarRequest ~= nil
    page.calendarRequest = nil
    if page.calendarStatus:IsShown() then
        page.calendarStatus:Hide()
        if page.parent:IsVisible() then RefreshCue(page) end
    end
    return pending
end

function YourDiary.OpenDateTab(opened)
    local page = YourDiary.page
    if not page or YourDiary.ArchiveOpen(page) then return false end
    return YourDiary.RequestHistory(opened)
end

local function OrderDestination(days, at)
    local day, chapter
    if at then day, chapter = Days.OutingAt(days, at) end
    if not day then
        day = (at and days.dates[Days.DateOf(days, at)]) or days.dates[BookReading().day] or days.entries[#days.entries]
        if day then chapter = ResumeChapter(day, days) end
    end
    return day, chapter
end

-- Keep the open reading interactive until the next dated view is ready.
local function RequestDates(archive, opened, retried)
    local page = YourDiary.page
    local entry = page and page.recap and page.recap.entries[page.open]
    local route = page and page.routeMap
    if not entry or route and not archive then return false end
    if page.calendarRequest then
        if page.calendarRequest.archive == archive then
            if opened then page.calendarRequest.opened = opened end
            return true
        end
        YourDiary.CancelHistoryRequest()
    end
    GameTooltip:Hide()
    local job = { archive = archive, opened = opened }
    page.calendarRequest = job
    page.calendarStatus:SetText(L["Preparing the diary…"])
    local diary, owner, wipe = ns.db, ns.ownGUID, ns.wipeGeneration
    local readVersion, routeVersion, seenVersion = ns.dataVersion, ns.Journey.version, ns.seenVersion
    local revisions, editions = ns.History.InvalidationRevision(), ns.PublishedBook.ViewRevision()
    local retention = ns.BufferDays()
    local day = ns.DayStart(ns.Now())
    local index, recap, ctx, piece = page.days, page.recap, page.ctx, page.piece
    local journey = ns.Journey.Mine()
    local padScope = ns.UI.Pad.Scope("yourdiary")
    local focus = padScope and padScope.focus and padScope.focus:Current()
    local focusKey, focusGroup = focus and focus.key, focus and focus.group
    local at, encounter
    if not page.daily then
        if route then at = route.readingAt
        else at, encounter = ReadingMoment(page, entry, OpenPieceOf(entry)) end
    end
    local function SameView()
        return page.calendarRequest == job and ns.UI.JournalShowing("journey") and page.routeMap == route
            and not page.readHistory and page.recap == recap and recap.entries[page.open] == entry and page.piece == piece
            and page.ctx == ctx and page.days == index and journey == ns.Journey.Mine()
            and not ns.dbReadOnly and ns.db == diary and ns.ownGUID == owner and ns.wipeGeneration == wipe
    end
    local function Current()
        return SameView() and ns.dataVersion == readVersion and ns.Journey.version == routeVersion and ns.seenVersion == seenVersion
            and ns.History.InvalidationRevision() == revisions and ns.PublishedBook.ViewRevision() == editions
            and ns.BufferDays() == retention and ns.DayStart(ns.Now()) == day
    end
    local function Discard()
        if page.calendarRequest ~= job then return end
        local sameView = SameView()
        YourDiary.CancelHistoryRequest()
        if sameView then
            if not retried and not index then
                RequestDates(archive, job.opened, true)
            else
                page.calendarStatus:SetText(L["The diary changed. Try again."])
                page.calendarStatus:Show()
                RefreshCue(page)
            end
        end
    end
    local function Prepare(checkpoint)
        local dates, input = index
        if not dates then
            -- A new date index is private to this job. Only this copy may
            -- prepare chapters across yields, before a reader can see them.
            input = {}
            for key, value in pairs(ctx) do input[key] = value end
            input.checkpoint = checkpoint
            dates = Days.Build(journey, input, page.levelRecap)
        end
        if checkpoint then checkpoint(true) end
        ns.History.PrepareIndex(owner, checkpoint)
        if checkpoint then checkpoint(true) end
        if archive then
            job.seedDay = page.daily and entry.day or at and Days.DateOf(dates, at)
            YourDiary.Archive.Prepare(page, dates, job.seedDay, function(entry)
                return ResumeChapter(entry, dates)
            end, checkpoint, input)
        elseif input then
            local day, chapter = OrderDestination(dates, at)
            if day and chapter and chapter > 0 then
                local reading = Days.Prepare(dates, day, journey, input).pieces[chapter]
                if checkpoint then checkpoint(true) end
                if reading then YourDiary.BookText.WarmChapterPlan(page, reading, input) end
            end
        end
        if input then input.checkpoint = nil end
        return dates
    end
    local function Publish(dates)
        if page.calendarRequest ~= job then return end
        if not Current() then Discard(); return end
        YourDiary.CancelHistoryRequest()
        page.days = dates
        if archive then
            if ToggleHistory(job) and job.opened then job.opened(focusKey, focusGroup) end
        else
            ToggleOrder({ at = at, encounter = encounter })
        end
    end
    local after = C_Timer and C_Timer.After
    if not after then
        Publish(Prepare())
        return true
    end
    local clock = debugprofilestop
    local deadline, checks, waited
    local function Checkpoint(force)
        checks = checks + 1
        if clock then
            if (force or checks % 8 == 0) and clock() >= deadline then coroutine.yield() end
        elseif checks >= 128 then
            coroutine.yield()
        end
    end
    local worker = coroutine.create(function() return Prepare(Checkpoint) end)
    local function Step()
        if page.calendarRequest ~= job then return end
        if not Current() then Discard(); return end
        deadline, checks = clock and clock() + CALENDAR_SLICE_MS, 0
        local ok, dates = coroutine.resume(worker)
        if not ok then
            YourDiary.CancelHistoryRequest()
            if geterrorhandler then geterrorhandler()(dates) else error(dates, 0) end
        elseif coroutine.status(worker) == "dead" then
            if waited then after(0, function() Publish(dates) end) else Publish(dates) end
        else
            waited = true
            page.calendarStatus:Show()
            RefreshCue(page)
            after(0, Step)
        end
    end
    Step()
    return true
end

function YourDiary.RequestHistory(opened)
    local page = YourDiary.page
    if page and page.readHistory then return ToggleHistory() end
    return RequestDates(true, opened)
end

function YourDiary.RequestReadingOrder()
    local page = YourDiary.page
    if not page then return false end
    if page.days or page.routeMap or page.daily then return ToggleOrder() end
    return RequestDates(false)
end

function YourDiary.OpenArchiveTools()
    local page = YourDiary.page
    if not (page and page.daily and YourDiary.ArchiveOpen(page)) then return false end
    page.readHistory.legacy = true
    Rebuild(false)
    return true
end

function YourDiary.ManageReadingPage()
    local page = YourDiary.page
    local from = page and page.readHistory
    if not from or from.manage then return false end
    from.manage = { offset = page.entries.offset }
    page.storyPicker = nil
    Rebuild(false)
    return true
end

function YourDiary.ToggleChapters()
    local page = YourDiary.page
    page.showChapters = not page.showChapters
    Rebuild(true)
end

function YourDiary.ToggleLevelFightGroup(key)
    local page = YourDiary.page
    page.levelFightGroup = page.levelFightGroup ~= key and key or nil
    Rebuild(true)
    SaveReadingPosition()
end

function YourDiary.ToggleOutingDetails(scope)
    local page = YourDiary.page
    page.outingDetails = page.outingDetails ~= scope and scope or nil
    Rebuild(true)
    SaveReadingPosition()
end

function YourDiary.SelectRouteVisit(index, moment)
    local page = YourDiary.page
    local route = page and page.routeMap
    if not (route and route.visits[index]) then return false end
    GameTooltip:Hide()
    local view = route.drawn and index == route.index and moment and CurrentMapView(page) or nil
    route.detail = true
    route.index, route.moment, route.centre = index, moment, moment ~= nil
    route.reviewFromChapter = nil
    route.reviewKey = moment and RouteMap.ReviewKeyForMoment(page, moment)
    route.drawn, route.view = nil, view
    Rebuild(true)
    DrawRight()
    return true
end

function YourDiary.SelectRouteStep(step)
    local page = YourDiary.page
    local route = page and page.routeMap
    if not (route and step) then return false end
    GameTooltip:Hide()
    local index = step.visitIndex or route.index
    route.view = route.drawn and route.index == index and CurrentMapView(page) or nil
    route.drawn, route.reviewKey = nil, step.key
    route.index, route.detail = index, true
    route.moment, route.centre = step.x and step.moment or nil, step.x ~= nil
    Rebuild(true)
    DrawRight()
    return true
end

function YourDiary.FitOuting(keepView)
    local page = YourDiary.page
    local route = page.routeMap
    if not route then return end
    route.reviewKey = nil
    if not page.outingFit or not page.outingFit.separate then route.detail, route.moment = nil, nil end
    route.drawn, route.view, route.centre = nil, nil, nil
    Rebuild(true)
    DrawRight()
    if not keepView and page.adventure and page.adventure:IsShown() then page.adventure:Fit() end
end
YourDiary.RefreshMemoryItems = function()
    local page = YourDiary.page
    if not (page and page.recap) then return end
    local history = page.readHistory
    Rebuild(not history or history.manage ~= nil)
    if history and history.legacy and not history.manage and not page.memorySearch then RevealCurrentDate(page) end
end

-- What piece `k` of entry `i` opens on: its plates; where it has none (a
-- sitting spent inside a dungeon: a run's door alone is no plate,
-- Recap.DOOR_ONLY) and has a run with a page, its first run, rather than a
-- page saying nothing was kept. "plates" for an entry drawn whole.
local function ViewOf(piece)
    if piece and piece.runs and piece.runs[1] and #PlatesOf(piece) == 0 then return "run", piece.runs[1].id end
    -- (no plates and no run, but battlegrounds (a capped week spent in
    -- them): the first session's overview, else its first match)
    local s = piece and #PlatesOf(piece) == 0 and SessionsOf(piece)[1]
    if s then
        if ns.Matches.HasOverview(s) then return "matches", nil, s.key end
        return "match", nil, nil, s.matches[1].id
    end
    return "plates", nil
end

-- The page's mode and what it shows, set as ViewOf says.
local function SetView(page, piece)
    page.runTrail = nil
    page.mode, page.runVisit, page.session, page.matchId = ViewOf(piece)
end

DayIndex = function(page)
    if not page.days then
        page.days = Days.Build(ns.Journey.Mine(), page.ctx, page.levelRecap)
    end
    return page.days
end

local recallIndex
function YourDiary.RecallIndex()
    local page = YourDiary.page
    local version, road, day = ns.dataVersion, ns.Journey.version, ns.DayStart(ns.Now())
    if page and page.ctx and page.levelRecap and page.readVersion == version
        and page.roadVersion == road and page.day == day then
        local index = DayIndex(page)
        if OwningIndex(index) then return index end
    end
    if not recallIndex or not OwningIndex(recallIndex.index) or recallIndex.version ~= version
        or recallIndex.road ~= road or recallIndex.day ~= day then
        local recap, ctx = ns.JourneyRecap.For(ns.ownGUID)
        recallIndex = { version = version, road = road, day = day,
            index = Days.Build(ns.Journey.Mine(), ctx or ns.JourneyRecap.Context(ns.ownGUID), recap) }
    end
    return recallIndex.index
end

local function EstimatedStages(page, day, spans, route, finish, opening)
    local singleLevels = true
    for _, span in ipairs(spans) do
        if span.low ~= span.high then singleLevels = false; break end
    end
    if not singleLevels and (not opening or #spans < 2) then return end
    table.sort(spans, function(a, b) return a.from < b.from end)
    if spans[1].from > day.from or spans[#spans].to < finish then return end
    for i = 2, #spans do
        if spans[i - 1].to ~= spans[i].from then return end
    end
    local stages = {}
    for _, span in ipairs(spans) do
        local clipped = { from = span.from, to = math.min(span.to, finish), low = span.low, high = span.high }
        local stage = Days.EstimatedStage(DayIndex(page), day, clipped, route, page.ctx)
        if stage then stages[#stages + 1] = stage end
    end
    if #stages > 1 or (singleLevels and #stages == 1) then return stages end
end

-- Reuse the dated chapters, including a separate older outing on the
-- date recording began. The native outing already has a place in Level.
local function ReconstructedDate(index, day, bridge)
    local evidence = index.levelEvidence
    local bounds = bridge.ReconstructedLevels(evidence, day.from, day.to)
    local reading = {}
    if not bounds then
        local first = evidence and evidence.first
        if not (first and day.from < first and first < day.to) then return end
        local outings, dates, from, to = {}, {}
        for _, outing in ipairs(day.outings) do
            local slice = Days.ChapterDate(day, outing)
            if slice.to <= first then
                outings[#outings + 1], dates[outing] = outing, slice
                from, to = math.min(from or slice.from, slice.from), math.max(to or slice.to, slice.to)
            end
        end
        bounds = from and bridge.ReconstructedLevels(evidence, from, to)
        if not bounds then return end
        reading.from, reading.to, reading.outings, reading.chapterDates = from, to, outings, dates
        reading.pieces = false
    end
    reading.estimateLow, reading.estimateHigh, reading.levelBounds = bounds.low, bounds.high, bounds
    return setmetatable(reading, { __index = day })
end

LevelIndex = function(page)
    if page.levelOrder then return page.levelOrder end
    local levels, route = page.levelRecap, ns.Journey.Mine()
    local bridge, owner = ns.ChronicleBridge, page.ctx.me
    if not page.days and not bridge.HasHistory(owner) then return levels end
    local observed = route and route.startedAt or page.now
    local index = DayIndex(page)
    if not index.levelEvidence and not bridge.EstimatedLevels(owner, 0, observed) then return levels end
    local entries, estimatedDates = {}, {}
    for _, day in ipairs(index.entries) do
        local finish = math.min(day.to, observed)
        local spans = day.from < finish and #day.outings > 0 and bridge.EstimateSpans(owner, day.from, finish)
        local readings
        if spans and #spans > 0 then
            readings = EstimatedStages(page, day, spans, route, finish, #entries == 0)
            if not readings and finish == day.to then
                local low, high = bridge.EstimatedLevels(owner, day.from, finish)
                readings = { setmetatable({ estimateLow = low, estimateHigh = high }, { __index = day }) }
            end
        elseif #day.outings > 0 then
            local reading = ReconstructedDate(index, day, bridge)
            if reading then readings = { reading } end
        end
        if readings then
            estimatedDates[day.day] = readings
            for _, entry in ipairs(readings) do
                entry.index = #entries + 1
                entries[entry.index] = entry
            end
        end
    end
    if #entries == 0 then return levels end
    for _, entry in ipairs(levels.entries) do entries[#entries + 1] = entry end
    page.levelOrder = setmetatable({ entries = entries, estimatedDates = estimatedDates }, { __index = levels })
    return page.levelOrder
end

-- Locate the original dated chapter inside its Level projection. A shared
-- chapter can have a different position in each estimated level.
local function EstimatedReading(page, day, k, at, stageAt)
    local dates = LevelIndex(page).estimatedDates
    local source = day.outings[k]
    local first, firstPiece
    for _, entry in ipairs(dates and dates[day.day] or {}) do
        for i, outing in ipairs(entry.outings) do
            if not source or outing == source then
                if not first and (not entry.stageAt or not (at or stageAt)) then first, firstPiece = entry, i end
                local span = Days.ChapterDate(entry, outing)
                if (stageAt and entry.stageAt == stageAt) or (not stageAt and at and at >= span.from and at < span.to) then
                    return entry, i
                end
            end
        end
    end
    return first, firstPiece
end

local function SetOrder(page, daily)
    page.daily = daily or nil
    page.recap = daily and DayIndex(page) or LevelIndex(page)
end

ResumeChapter = function(entry, index)
    return YourDiary.ChapterIndex(entry, YourDiary.DateBookmarks(index)[entry.day]) or (entry.outings[1] and 1 or 0)
end

local function RememberChapter(entry, k)
    if entry.kind ~= "day" or InTour() or ns.dbReadOnly then return end
    local bookmark = BookReading(true)
    bookmark.day = entry.day
    local outing = entry.outings[k]
    if outing then
        bookmark.chapters[entry.day] = Days.ChapterDate(entry, outing).from
        bookmark.chapterRefs = bookmark.chapterRefs or {}
        bookmark.chapterRefs[entry.day] = Days.OutingRef(outing)
    end
end

function YourDiary.OutingAt(at)
    local page = YourDiary.page
    if page and page.ctx and page.levelRecap and type(at) == "number" then
        local index = DayIndex(page)
        if OwningIndex(index) then return Days.OutingAt(index, at) end
    end
end

function YourDiary.OutingByRef(ref, at)
    local page = YourDiary.page
    if page and page.ctx and page.levelRecap and type(ref) == "string" then
        local index = DayIndex(page)
        if OwningIndex(index) then return Days.ResolveOuting(index, ref, at) end
    end
end

local function RevealDatePassage(entry, k)
    local outing = entry.outings[k]
    local dated = outing and Days.ChapterDate(entry, outing)
    if dated and dated.from > outing.from then YourDiary.RevealPassageAt(entry, k, dated.from, true) end
end

local function RememberLevelMoment(page, at)
    local entry = page.recap.entries[page.open]
    local stages = entry and page.levelOrder and page.levelOrder.estimatedDates[entry.day]
    if stages and #stages > 1 then
        page.levelMoment = { entry = entry, piece = page.piece, offset = ReadingOffset(page), at = at }
    end
end

local function OpenOuting(e, k, at, top, selectionAt, receiptBlock)
    local page = YourDiary.page
    local current = page.recap and page.recap.entries[page.open]
    local estimate, piece
    if current and current.estimateLow then estimate, piece = EstimatedReading(page, e, k, selectionAt or at) end
    SetOrder(page, not estimate)
    e, k = estimate or e, piece or k
    OpenPiece(e.index, k)
    if top or e.stageAt then page.entries:SetOffset(estimate and (page.rubrics[e.index] or 1) - 1 or 0) end
    if receiptBlock then
        local found
        for i, row in ipairs(page.items) do
            if row.readAt == receiptBlock.from and row.readBlock == receiptBlock.key and not row.expandedDetail then
                page.entries:Reveal(i)
                local pad = ns.UI.Pad
                local scope = pad.Input.Active() and pad.Scope("yourdiary")
                if scope and scope.focus then scope.focus:Focus(ReadingKey(row), "left") end
                found = true
                break
            end
        end
        if not found then return false end
    elseif at and not e.stageAt then
        YourDiary.RevealPassageAt(e, k, at)
    else
        RevealDatePassage(e, k)
    end
    if selectionAt or at then RememberLevelMoment(page, selectionAt or at) end
    SaveReadingPosition()
    Style.PlaySound("pageTurn")
    return true
end

function YourDiary.OpenRecallDay(day)
    local page = YourDiary.page
    if not (page and page.recap) then return false end
    if page.readVersion ~= ns.dataVersion or page.roadVersion ~= ns.Journey.version then
        ns.UI.RefreshJourneyPage(false)
    end
    local index = page.recap and DayIndex(page)
    local entry = OwningIndex(index) and index.dates[day]
    if not entry then return false end
    SetOrder(page, true)
    return OpenOuting(entry, 0, nil, true)
end

function YourDiary.OpenOutingAt(at)
    local e, k = YourDiary.OutingAt(at)
    return not not e and OpenOuting(e, k, e.outings[k].multiDate and at, nil, at)
end

function YourDiary.OpenOutingMapAt(at, mapID, x, y)
    if not YourDiary.OpenOutingAt(at) then return false end
    if mapID then
        local page = YourDiary.page
        YourDiary.OpenFull(mapID, page.open)
        if x and y and page.plates[1] then page.plates[1]:PanTo(x, y) end
    end
    return true
end

local function RevealPersonStory(journal, origin)
    journal.TurnTo("people")
    if journal.selected ~= origin.guid and journal.glimpse ~= origin.guid then ns.UI.SelectPerson(origin.guid) end
    if origin.navigation then
        origin.navigation.reveal(origin.position)
    else
        journal.RevealSharedStory(origin.anchor, origin.position, false, "chapter")
    end
end

function YourDiary.FromPersonStory(at, anchor, navigation)
    local journal = ns.UI.Journal
    local profile = journal.journal and journal.journal.profile
    local guid = navigation and (journal.glimpse or journal.selected) or journal.selected
    if not profile or not guid or not anchor then return false end
    local origin = { guid = guid, anchor = anchor, position = profile.timeline.pos, generation = ns.wipeGeneration,
        book = ns.db, owner = ns.ownGUID, navigation = navigation }
    journal.TurnTo("journey")
    local opened
    if navigation then opened = navigation.open() else opened = YourDiary.OpenOutingAt(at) end
    if not opened then
        RevealPersonStory(journal, origin)
        return false
    end
    YourDiary.page.personStoryOrigin = origin
    Rebuild(true)
    return true
end

function YourDiary.PersonStoryOrigin()
    local page = YourDiary.page
    local origin = page and page.personStoryOrigin
    if origin and origin.generation == ns.wipeGeneration and origin.book == ns.db and origin.owner == ns.ownGUID
        and (ns.Diary.IsDiary(origin.guid) or (origin.navigation and ns.UI.Journal.Route(origin.guid))) then return origin end
end

function YourDiary.ReturnToPersonStory()
    local origin = YourDiary.PersonStoryOrigin()
    if not origin then return false end
    YourDiary.page.personStoryOrigin = nil
    RevealPersonStory(ns.UI.Journal, origin)
    return true
end

function YourDiary.FromSpecialist(at, kind, id)
    local destination = YourDiary.OutingDestination(at, true)
    if not destination then return false end
    return YourDiary.FollowOutingLink(function() return YourDiary.OpenOutingDestination(destination) end,
        kind == "run" and L["Back to the run"] or L["Back to the match"], function()
            if kind == "run" then OpenRun(id) else OpenMatch(id) end
        end)
end

function YourDiary.OutingDestination(at, withPassage)
    local entry, k = YourDiary.OutingAt(at)
    if not entry then return end
    local ref = Days.OutingRef(entry.outings[k])
    local page = YourDiary.page
    local index = DayIndex(page)
    local sourceRef = Days.ReferenceAt(index, at)
    local destination = { outingRef = ref, sourceRef = sourceRef ~= ref and sourceRef or nil,
        day = entry.day, at = at, start = entry.outings[k].from,
        owner = ns.ownGUID, book = BookKey(), store = ns.db, generation = ns.wipeGeneration }
    if withPassage then
        local j = ns.Journey.For(page.ctx.me)
        local piece = Days.Prepare(index, entry, j, page.ctx).pieces[k]
        local phase = PassageAt(piece, j, page.ctx, at)
        if phase then destination.passageRef = Days.PassageRef(piece, phase) end
    end
    return destination
end

local function LinkedReceipt(source)
    return source and source.domain == "interactions" and source.kind == "given" and source.linkedList
end

local function ReceiptBlock(page, index, entry, k, source)
    local journey = ns.Journey.For(page.ctx.me)
    local chapter = Days.Prepare(index, entry, journey, page.ctx).pieces[k]
    local reading = YourDiary.BookText
    return reading.ReceiptBlock(page, chapter, reading.DateScope(entry, entry.outings[k]), source.ref, source.at)
end

-- A history fact may have no dated representation. A time overlap alone
-- never makes a coincident outing the original occurrence.
function YourDiary.SourceDestination(owner, ref, source, skipPassage)
    local page = YourDiary.page
    if not (page and page.ctx and page.ctx.me == owner and source) then return end
    if page.readVersion ~= ns.dataVersion or page.roadVersion ~= ns.Journey.version then
        ns.UI.RefreshJourneyPage(false)
    end
    local index = DayIndex(page)
    if not OwningIndex(index) then return end
    if LinkedReceipt(source) then
        if source.owner ~= owner or source.ref ~= ref or source.hidden then return end
        local entry, k = Days.OutingAt(index, source.at)
        if not entry or not ReceiptBlock(page, index, entry, k, source) then return end
        local destination = YourDiary.OutingDestination(source.at)
        if destination then destination.receiptRef = ref end
        return destination
    end
    local observed = index.factTimes and index.factTimes[ref]
    if type(observed) == "number" then return YourDiary.OutingDestination(observed, not skipPassage) end
    local entry, k = Days.OutingAt(index, source.at)
    local key = entry and Days.OutingRef(entry.outings[k])
    local edition = key and ns.PublishedBook.Get(owner, key)
    for _, part in ipairs(edition and edition.parts or {}) do
        for _, block in ipairs(part.blocks) do
            if block.support[ref] then return YourDiary.OutingDestination(block.at, not skipPassage) end
        end
    end
end

function YourDiary.RouteReviewDestination(page, step)
    if not (page and page == YourDiary.page and page.routeMap and step and step.outing and type(step.source) == "table"
        and step.owner == ns.ownGUID and page.ctx and page.ctx.me == step.owner
        and page.readVersion == ns.dataVersion and page.roadVersion == ns.Journey.version) then return end
    local ref = ns.History.RefFor(step.owner, step.source)
    local source = ref and ns.History.Resolve(step.owner, ref)
    if not source or source.hidden then return end
    -- A crossing has one source but two observed ends. Its arrival can
    -- belong to another passage (or chapter) than its departure.
    local destination
    if source.domain == "route" and step.t == source.record.to then
        destination = YourDiary.OutingDestination(step.t, true)
    else
        destination = YourDiary.SourceDestination(step.owner, ref, source)
    end
    if not destination then return end
    local outingRef = step.outing.outingRef or Days.OutingRef(step.outing)
    if outingRef and outingRef ~= destination.outingRef then return end
    if not outingRef and (not step.outing.from or not step.outing.to
        or destination.at < step.outing.from or destination.at >= step.outing.to) then return end
    return destination
end

function YourDiary.OpenRouteReviewDestination(page, step)
    if page ~= YourDiary.page or not page or not page.routeMap then return false end
    local route = page.routeMap
    if page.readVersion ~= ns.dataVersion or page.roadVersion ~= ns.Journey.version then
        ns.UI.RefreshJourneyPage(false)
        if route ~= page.routeMap then return false end
    end
    local destination = YourDiary.RouteReviewDestination(page, step)
    if not destination then return false end
    local position = ReadingPosition(page, true)
    local scroll = ReadingOffset(page)
    local view = route.drawn and CurrentMapView(page)
    local chart = route.drawn and route.drawn.mapID
    local function Resume()
        if not ReadingScope(position) then return end
        if route.phase and (route.phaseRef or route.version ~= page.readVersion or route.roadVersion ~= page.roadVersion) then
            local entry = page.recap.entries[page.open]
            local piece = entry and OpenPieceOf(entry)
            route.phase = route.phaseRef and Days.ResolvePassage(piece, ns.Journey.Mine(), page.ctx, route.phaseRef)
        end
        route.drawn, route.centre = nil, nil
        page.routeMap = route
        Rebuild(false)
        local visit = route.visits[route.index]
        if visit and visit.mapID == chart then route.view = view end
        DrawRight()
        if page.entries.smooth then page.entries:SetPosition(scroll) else page.entries:SetOffset(scroll) end
        local scope = ns.UI.Pad.Scope("yourdiary")
        if ns.UI.Pad.Input.Active() and scope and scope.focus and position.focusKey then
            scope.focus:Focus(position.focusKey, position.focusGroup)
        end
    end
    return YourDiary.FollowOutingLink(function()
        return YourDiary.OpenOutingDestination(destination, true)
    end, L["Back to the map"], Resume)
end

function YourDiary.OpenOutingDestination(destination, dated)
    local page = YourDiary.page
    if not (page and page.recap and ReadingScope(destination)) then return false end
    if page.readVersion ~= ns.dataVersion or page.roadVersion ~= ns.Journey.version then
        ns.UI.RefreshJourneyPage(false)
    end
    local e, k
    local ref = destination.sourceRef or destination.outingRef
    if ref then
        e, k = YourDiary.OutingByRef(ref, destination.at)
    else
        local found, index = YourDiary.OutingAt(destination.at)
        if found and found.outings[index].from == destination.start then e, k = found, index end
    end
    if not e then return false end
    local at = destination.at
    if destination.mapID then
        at = Days.PlaceAt(Days.ChapterDate(e, e.outings[k]), destination.mapID, destination.subZone)
        if not at then return false end
    end
    local receiptBlock
    if destination.receiptRef then
        local source = ns.History.Resolve(page.ctx.me, destination.receiptRef)
        if not LinkedReceipt(source) or source.hidden or source.at ~= at then return false end
        receiptBlock = ReceiptBlock(page, DayIndex(page), e, k, source)
        if not receiptBlock then return false end
        dated = true
    elseif destination.passageRef then
        local j = ns.Journey.For(page.ctx.me)
        local index = DayIndex(page)
        local piece = Days.Prepare(index, e, j, page.ctx).pieces[k]
        local phase = Days.ResolvePassage(piece, j, page.ctx, destination.passageRef)
        if not phase and ref and destination.outingRef ~= piece.outingRef
            and Days.ReferenceAt(index, destination.at) == ref then
            phase = PassageAt(piece, j, page.ctx, destination.at)
        end
        if not phase then return false end
        if not at or at < phase.from or at >= phase.to then at = phase.from end
    elseif at then
        local observed, i = YourDiary.OutingAt(at)
        if observed ~= e or i ~= k then return false end
    end
    local previous = receiptBlock and { daily = page.daily, entry = page.open, piece = page.piece,
        position = ReadingPosition(page, true) }
    if dated then SetOrder(page, true) end
    local opened = OpenOuting(e, k, at, nil, nil, receiptBlock)
    if not opened and previous then
        SetOrder(page, previous.daily)
        OpenPiece(previous.entry, previous.piece)
        RestoreReading(page, previous.position)
    end
    return opened
end

local function ContinuationDestination(link, destination)
    destination = destination or YourDiary.OutingDestination(link.from)
    local ref = link.outingRef or link.ref
    if destination and (not ref or destination.outingRef == ref) then return destination end
end

function YourDiary.OpenContinuedOuting(link, destination)
    destination = ContinuationDestination(link, destination)
    if not destination then return false end
    return YourDiary.FollowOutingLink(function()
        return YourDiary.OpenOutingDestination(destination)
    end)
end

function YourDiary.FollowOutingLink(action, returnLabel, resume)
    local page = YourDiary.page
    local from = ReadingPosition(page, true)
    if not from then return action() end
    if YourDiary.ArchiveOpen(page) then
        -- Archive rows borrow neither the story's scroll position nor its
        -- prose. Keep the reading position from before it opened.
        for key, value in pairs(page.readHistory.readerPosition or {}) do
            if key ~= "focusKey" and key ~= "focusGroup" then from[key] = value end
        end
    end
    from.returnLabel, from.history, from.resume = returnLabel, page.readHistory, resume
    from.routeReview = page.routeMap ~= nil or nil
    if from.history and page.memorySearch then
        from.query, from.marksOnly = page.memorySearch.query, page.memorySearch.marksOnly
    end
    if page.mode == "full" then
        from.map, from.passageMap, from.mapView = page.fullMap, page.passageMap, CurrentMapView(page)
    end
    local trail = page.outingTrail or {}
    trail[#trail + 1] = from
    page.outingTrail = trail
    local opened = action()
    local here = ReadingPosition(page)
    local sameMap = not from.map or (page.mode == "full" and page.fullMap == from.map and page.passageMap == from.passageMap)
    local sameOuting = here and here.outingRef == from.outingRef and (from.outingRef or here.at == from.at)
    local staying = not here or opened == false or (not resume and sameMap and page.readHistory == from.history and here.day == from.day and sameOuting
        and here.key == from.key and here.offset == from.offset)
    if staying then
        trail[#trail] = nil
    elseif #trail > 16 then
        -- Preserve where reading began when discarding an intermediate hop.
        table.remove(trail, 2)
    end
    local redraw = staying or page.outingTrail ~= trail
    page.outingTrail = #trail > 0 and trail or nil
    if here and redraw then Rebuild(true) end
    return opened
end


local function ReturnToLevel(page, from)
    for i, entry in ipairs(LevelIndex(page).entries) do
        if SameEntry(entry, from.levelEntry) then
            SetOrder(page, false)
            OpenPiece(i, from.sittingAt and PieceAt(entry, from.sittingAt))
            if from.map then
                page.fullView = from.mapView
                OpenFull(from.map, i, from.passageMap)
            end
            if from.history then
                page.readHistory = from.history
                Rebuild(false)
            end
            RestoreReading(page, from)
            Style.PlaySound("pageTurn")
            if from.resume then from.resume() end
            return true
        end
    end
end

function YourDiary.ReturnToOuting()
    local page = YourDiary.page
    local trail = page.outingTrail
    if not trail then return false end
    local unavailable, fallback
    local index = DayIndex(page)
    repeat
        local from = table.remove(trail)
        page.outingTrail = #trail > 0 and trail or nil
        local inScope = ReadingScope(from)
        if inScope and from.levelEntry and ReturnToLevel(page, from) then return true end
        local fromArchive = from.history and from.history.archiveState
        if inScope and OwningIndex(index) and (not from.levelEntry or fromArchive) then
            local day, k
            if not from.levelEntry then day, k = ResolveReading(index, from) end
            if day then
                local estimate, piece
                if from.levelOrder then estimate, piece = EstimatedReading(page, day, k, from.at, from.stageAt) end
                SetOrder(page, not estimate)
                day, k = estimate or day, piece or k
                OpenPiece(day.index, k)
                if from.map and (not from.passageMap or (k > 0 and Days.PlaceAt(day.outings[k], from.map))) then
                    page.fullView = from.mapView
                    OpenFull(from.map, day.index, from.passageMap)
                end
            else
                unavailable = true
                fallback = fallback or (from.day and index.dates[from.day])
            end
            if from.history then
                local history = from.history
                if not day then
                    if not fromArchive then history = {} end
                    history.offset = page.entries.offset
                    history.scroll = page.entries.smooth and page.entries.pos
                    history.readerPosition = ReadingPosition(page)
                    history.seedDay = history.readerPosition and history.readerPosition.day
                end
                page.readHistory = history
                page.memorySearch = (from.query or from.marksOnly) and {
                    query = from.query, marksOnly = from.marksOnly, owner = ns.ownGUID, diary = ns.db,
                } or nil
                Rebuild(false)
            end
            if day or from.history then
                if unavailable then ns.Print(L["This diary entry is no longer available."]) end
                RestoreReading(page, from)
                SaveReadingPosition()
                Style.PlaySound("pageTurn")
                if day and from.resume then from.resume() end
                return true
            end
        elseif inScope and from.levelEntry then
            unavailable = true
        end
    until not page.outingTrail
    if fallback then OpenPiece(fallback.index, 0) end
    if unavailable then
        ns.Print(L["This diary entry is no longer available."])
        if not page.readHistory then ToggleHistory() end
    else
        Rebuild(true)
    end
    return true
end

local function PassageOn(piece, mapID)
    return piece and piece.passage and piece.passage.mapID == mapID
end

local function MatchEntry(recap, original)
    for i, e in ipairs(recap.entries) do
        if SameEntry(e, original) then return i end
    end
    return #recap.entries
end

function YourDiary.RememberReadingEncounter(encounter)
    local page = YourDiary.page
    page.readingEncounter = { encounter = encounter, entry = page.recap.entries[page.open], piece = page.piece,
        offset = ReadingOffset(page), store = ns.db, generation = ns.wipeGeneration, owner = ns.ownGUID }
end

function YourDiary.RevealReadingEncounter(encounter)
    local page = YourDiary.page
    if not (page and page.items and page.recap and ns.UI.JournalShowing("journey")) then return end
    local function Find()
        local found, details
        for i, row in ipairs(page.items) do
            if row.encounter and row.encounter.ref == encounter.ref then
                if row.action then return i end
                found = found or i
            end
            if row.fightGroup and row.fightGroup[encounter.ref] and page.levelFightGroup ~= row.chapterKey then
                return nil, details, row.chapterKey
            end
            for _, choice in ipairs(row.noteChoices or {}) do
                if choice.encounter.ref == encounter.ref then return nil, row.detailScope end
            end
            details = details or row.detailScope
        end
        return found, details
    end
    local oldDetails, oldGroup = page.outingDetails, page.levelFightGroup
    local index, details, group = Find()
    if not index and details and page.outingDetails ~= details then
        page.outingDetails = details
        Rebuild(true)
        index, details, group = Find()
    end
    if not index and group then
        page.levelFightGroup = group
        Rebuild(true)
        index = Find()
    end
    if not index then
        if page.outingDetails ~= oldDetails or page.levelFightGroup ~= oldGroup then
            page.outingDetails, page.levelFightGroup = oldDetails, oldGroup
            Rebuild(true)
        end
        return
    end
    page.entries:Reveal(index)
    local pad = ns.UI.Pad
    local scope = pad.Scope("yourdiary")
    local key = page.items[index].chapterKey
    if key and pad.Input.Active() and scope and scope.focus then scope.focus:Focus(key, "left") end
    YourDiary.RememberReadingEncounter(encounter)
    return true
end

ReadingMoment = function(page, entry, piece)
    local saved = page.readingEncounter
    if saved and ReadingScope(saved) and SameEntry(saved.entry, entry)
        and saved.piece == page.piece and saved.offset == ReadingOffset(page) then
        return saved.encounter.at, saved.encounter
    end
    local pad = ns.UI.Pad
    local scope = pad.Scope("yourdiary")
    local focus = pad.Input.Active() and scope and scope.focus and scope.focus:Current()
    local focused = focus and focus.group == "left" and focus.data
    local moment = page.levelMoment
    if not (focused and (focused.encounter or focused.readAt or focused.detailAt)) and moment
        and SameEntry(moment.entry, entry) and moment.piece == page.piece and moment.offset == ReadingOffset(page) then
        return moment.at
    end
    local row = focused and (focused.encounter or focused.readAt or focused.detailAt) and focused
        or page.items[(page.entries.offset or 0) + 1]
    local encounter = row and row.encounter
    if encounter then return encounter.at, encounter end
    local outing = entry.outings and entry.outings[page.piece]
    local dated = outing and Days.ChapterDate(entry, outing)
    local at = row and (row.detailAt or row.readSourceAt or row.readAt)
    if dated and (not at or at < dated.from or at >= dated.to) then return dated.from end
    return at or piece and piece.from or entry.at or entry.from
end

ToggleOrder = function(prepared)
    local page = YourDiary.page
    local old = page.recap and page.recap.entries[page.open]
    if not old or #LevelIndex(page).entries == 0 then return end
    local days = DayIndex(page)
    if #days.entries == 0 then return end
    if page.routeMap then ToggleRouteMap() end
    local piece = OpenPieceOf(old)
    local at, encounter
    if prepared then at, encounter = prepared.at, prepared.encounter
    else at, encounter = ReadingMoment(page, old, piece) end
    if page.daily then
        SetOrder(page, false)
        if not InTour() and not ns.dbReadOnly then ns.DayReading().byDate = false end
        local estimate, k = EstimatedReading(page, old, page.piece, at)
        if estimate then
            OpenPiece(estimate.index, k)
            if estimate.stageAt then
                page.entries:SetOffset((page.rubrics[estimate.index] or 1) - 1)
            elseif at then
                YourDiary.RevealPassageAt(estimate, k, at, true)
            end
        else
            local i = #page.recap.entries
            for k, entry in ipairs(page.recap.entries) do
                if at and at >= entry.from and at < entry.to then i = k; break end
            end
            OpenPiece(i, at and PieceAt(page.recap.entries[i], at))
        end
    else
        SetOrder(page, true)
        local reading = ns.DayReading()
        if not InTour() and not ns.dbReadOnly then reading.byDate = true end
        local day, k = OrderDestination(days, at)
        OpenPiece(day.index, k)
        page.entries:SetOffset(0)
        if at then YourDiary.RevealPassageAt(day, k, at, true) else RevealDatePassage(day, k) end
        if old.stageAt and at then RememberLevelMoment(page, at) end
    end
    if encounter and not YourDiary.RevealReadingEncounter(encounter) then YourDiary.RememberReadingEncounter(encounter) end
    SaveReadingPosition()
    Style.PlaySound("pageTurn")
end
YourDiary.ToggleOrder = function() ToggleOrder() end

-- Opens piece `k` of entry `i` (its newest when not given, or where `i`
-- is spliced: the entry whole): the piece's prose on the left, under the
-- level's dateline, and its plates on the right (ViewOf).
function OpenPiece(i, k, passage)
    local page = YourDiary.page
    if not (page and page.recap and page.recap.entries[i]) then return end
    page.readingEncounter, page.levelMoment = nil, nil
    page.tourReading = InTour()
    GameTooltip:Hide()
    page.history, page.faceReading, page.routeMap, page.readHistory = nil, nil, nil, nil
    if page.open ~= i or page.piece == 0 or k == 0 then page.showChapters = nil end
    local e = page.recap.entries[i]
    local pieces = PiecesOf(e)
    if k ~= 0 and not (k and pieces[k]) then k = #pieces > 0 and #pieces or nil end
    page.open, page.piece, page.pieceOf, page.fullMap, page.passageMap = i, k, e, nil, nil
    if k and k > 0 and not e.estimateLow then RememberChapter(e, k) end
    local piece = OpenPieceOf(e)
    local story = passage and piece and piece.passage
    local mapID = story and story.mapID
    if mapID and ns.UI.MapArt.For(mapID) then
        page.mode, page.fullMap, page.passageMap = "full", mapID, true
        page.runVisit, page.session, page.matchId = nil, nil, nil
    else
        SetView(page, piece)
    end
    Rebuild(true, i)
    DrawRight()
    SaveReadingPosition()
end

-- Opens entry `i` at its newest piece: a rubric clicked.
function OpenLevel(i)
    local page = YourDiary.page
    if not (page and page.recap) then return end
    local entry = page.recap.entries[i]
    if entry and entry.estimateLow then return YourDiary.OpenChapter(i, ResumeChapter(entry)) end
    OpenPiece(i, page.daily and 0 or nil)
end

function YourDiary.OpenChapter(i, k)
    local page = YourDiary.page
    local entry = page.recap and page.recap.entries[i]
    if not (entry and entry.kind == "day" and (entry.outings[k] or (k == 0 and #entry.outings == 0))) then return false end
    page.outingTrail = nil
    OpenPiece(i, k)
    if k == 0 then RememberChapter(entry, k) end
    page.entries:SetOffset(entry.estimateLow and (page.rubrics[i] or 1) - 1 or 0)
    RevealDatePassage(entry, k)
    SaveReadingPosition()
    Style.PlaySound("pageTurn")
    return true
end

function YourDiary.OpenDay(i)
    local page = YourDiary.page
    local entry = page.recap and page.recap.entries[i]
    if entry and entry.kind == "day" then return YourDiary.OpenChapter(i, ResumeChapter(entry)) end
    return false
end

function YourDiary.OpenHistoryDay(i)
    local page = YourDiary.page
    if page.daily then return YourDiary.OpenDay(i) end
    local entry = page.readHistory and DayIndex(page).entries[i]
    if not entry then return false end
    if page.readHistory.legacy then page.readHistory.legacy = nil end
    ToggleHistory()
    return YourDiary.FollowOutingLink(function() return OpenOuting(entry, ResumeChapter(entry)) end, L["Back to the diary"])
end

function YourDiary.OpenArchiveChapter(i, k)
    local page = YourDiary.page
    if not (page and YourDiary.ArchiveOpen(page)) then return false end
    local entry = DayIndex(page).entries[i]
    if not entry then return false end
    if type(k) == "table" then
        local ref = k.outingRef or k.ref
        for _, link in ipairs(entry.continuations or {}) do
            if link.day == k.day and link.from == k.from and (link.outingRef or link.ref) == ref then
                local destination = ContinuationDestination(link)
                if destination then
                    return YourDiary.FollowOutingLink(function()
                        return YourDiary.OpenOutingDestination(destination)
                    end, L["Back to entries"])
                end
            end
        end
        return false
    end
    if k == nil then k = ResumeChapter(entry) end
    if not (entry.outings[k] or (k == 0 and #entry.outings == 0)) then return false end
    return YourDiary.FollowOutingLink(function()
        if k == 0 then
            local link = entry.continuations and entry.continuations[1]
            local destination = link and ContinuationDestination(link)
            if destination and YourDiary.OpenOutingDestination(destination) then return true end
        end
        return OpenOuting(entry, k, nil, true)
    end, L["Back to entries"])
end

function YourDiary.TurnChapter(step)
    local page = YourDiary.page
    local i, k
    if page and page.recap then i, k = ChapterTarget(page, step) end
    if not i then return false end
    if page.recap.entries[i].kind ~= "day" then
        OpenPiece(i, k)
        Style.PlaySound("pageTurn")
        return true
    end
    return YourDiary.OpenChapter(i, k)
end

-- Where run `id` has its page: entry `i` and the index of its piece that
-- holds it (nil where `i` is spliced and the entry holds it whole). Looked
-- for in entry `i` first, then the others, newest first: a run begun in
-- the level before is a page of that level's sitting.
local function Holder(id, i)
    local page = YourDiary.page
    local entries = page.recap.entries
    local function In(n)
        local e = entries[n]
        if not e then return nil end
        local pieces = PiecesOf(e)
        if e.spliced then return RunOf(e, id) and true or nil end
        for k, p in ipairs(pieces) do
            if RunOf(p, id) then return k end
        end
    end
    local k = In(i)
    if k then return i, k ~= true and k or nil end
    for n = #entries, 1, -1 do
        if n ~= i then
            k = In(n)
            if k then return n, k ~= true and k or nil end
        end
    end
end

-- Shows run `id` across the right page, in the piece of entry `i` (the
-- open one when not given) that it began in: its line under that
-- sitting, or its ledger row, clicked.
function OpenRun(id, i)
    local page = YourDiary.page
    if not (page and page.recap and id) then return end
    local n, k = Holder(id, i or page.open)
    if not n then return end
    GameTooltip:Hide()
    page.runTrail, page.routeMap, page.readHistory = nil, nil, nil
    page.history, page.passageMap = nil, nil
    page.open, page.piece, page.pieceOf = n, k, page.recap.entries[n]
    page.mode, page.fullMap, page.runVisit = "run", nil, id
    Rebuild(true, n)
    DrawRight()
    return true
end

-- An entry link follows its saved time within the book's current order.
-- Unrepresented records are still readable in the entry's focus sheet.
function YourDiary.OpenMemorableAt(at, visitID)
    local page = YourDiary.page
    if not (page and page.recap and type(at) == "number") then return false end
    if visitID and OpenRun(visitID) then return true end
    if page.daily then
        local entry, piece = YourDiary.OutingAt(at)
        if not entry then return false end
        OpenPiece(entry.index, piece)
        if entry.outings[piece].multiDate then
            YourDiary.RevealPassageAt(entry, piece, at)
            SaveReadingPosition()
        end
        return true
    end
    for i, entry in ipairs(page.recap.entries) do
        if at >= entry.from and (at < entry.to or (entry.current and at == entry.to)) then
            OpenPiece(i, PieceAt(entry, at))
            return true
        end
    end
    return false
end

-- Follow a reference from this roster without moving the reader's place
-- in the contents. The linked page uses the normal run renderer and map.
function YourDiary.FollowPartyRun(id)
    local page = YourDiary.page
    if not (page and page.mode == "run") then return end
    local earlier = ns.Instances.EarlierParty(ns.history.instances[page.runVisit])
    if not earlier or earlier.id ~= id then return end
    local trail = page.runTrail or {}
    trail[#trail + 1] = { id = page.runVisit, partyPage = page.run.partyPage }
    page.runVisit, page.runTrail = id, trail
    GameTooltip:Hide()
    Style.PlaySound("pageTurn")
    DrawRight()
end

function YourDiary.ReturnPartyRun()
    local page = YourDiary.page
    local trail = page and page.mode == "run" and page.runTrail
    if not trail then return false end
    local back = table.remove(trail)
    page.runTrail = #trail > 0 and trail or nil
    page.runVisit = back.id
    page.run.partyOf, page.run.partyPage = back.id, back.partyPage
    GameTooltip:Hide()
    Style.PlaySound("pageTurn")
    DrawRight()
    return true
end

-- Where a battleground's page is: entry `i` and the index of its piece
-- whose sessions `has(piece)` finds one in (a session belongs to the piece
-- it began in, whole: Recap.Pieces). Entry `i` first, then the others,
-- newest first. A battleground is never on an entry drawn whole
-- (Recap.Pieces does not splice it).
local function SessionHolder(has, i)
    local page = YourDiary.page
    local entries = page.recap.entries
    local function In(n)
        local e = entries[n]
        if not e or e.spliced then return nil end
        for k, p in ipairs(PiecesOf(e)) do
            if has(p) then return k end
        end
    end
    local k = i and In(i)
    if k then return i, k end
    for n = #entries, 1, -1 do
        if n ~= i then
            k = In(n)
            if k then return n, k end
        end
    end
end

-- Shows match `id` across the right page (C, the board clipped), in the
-- piece of entry `i` (the open one when not given) its session began in:
-- its line under that sitting, or a ticket on the evening's overview,
-- clicked. Its way back is to the overview, where the session has one.
function OpenMatch(id, i)
    local page = YourDiary.page
    if not (page and page.recap and id) then return end
    local n, k = SessionHolder(function(p) return MatchOf(p, id) ~= nil end, i or page.open)
    local match = not n and ns.Matches.Get(id)
    if not n and not (ns.Arathi.Has(match) and match.me == ns.ownGUID) then return end
    GameTooltip:Hide()
    page.history, page.passageMap, page.routeMap, page.readHistory = nil, nil, nil, nil
    if n then page.open, page.piece, page.pieceOf = n, k, page.recap.entries[n] end
    page.mode, page.fullMap, page.runVisit, page.matchId, page.session = "match", nil, nil, id, nil
    -- (a Warsong told by time opens on its story, not the board view it
    -- was left on: UI/Journey/MatchStory.lua)
    page.matchBoard = nil
    Rebuild(true, n)
    DrawRight()
end

-- Shows the overview of the battleground session keyed `key` (its first
-- match's id), titled "Battlegrounds": its line under the sitting it began
-- in, or the way back from one of its matches, clicked.
function OpenMatches(key, i)
    local page = YourDiary.page
    if not (page and page.recap and key) then return end
    local n, k = SessionHolder(function(p) return SessionOf(p, key) ~= nil end, i or page.open)
    if not n then return end
    GameTooltip:Hide()
    page.history, page.passageMap, page.routeMap, page.readHistory = nil, nil, nil, nil
    page.open, page.piece, page.pieceOf = n, k, page.recap.entries[n]
    page.mode, page.fullMap, page.runVisit, page.matchId, page.session = "matches", nil, nil, nil, key
    Rebuild(true, n)
    DrawRight()
end

-- Shows `mapID`'s whole map across the right page, the entry `i` in ink
-- (the open one when not given). It shows the whole entry unless a bookmark
-- restores a passage's map. The piece open is kept, so Back can return to it.
function OpenFull(mapID, i, passageMap)
    local page = YourDiary.page
    if not (page and page.recap and mapID) then return end
    GameTooltip:Hide()
    i = i or page.open
    page.faceReading, page.routeMap, page.readHistory = nil, nil, nil
    if page.history and (i ~= page.open or mapID ~= page.fullMap) then page.history = nil end
    page.open, page.mode, page.fullMap, page.runVisit, page.passageMap = i, "full", mapID, nil, passageMap
    Rebuild(true, i)
    DrawRight()
end
YourDiary.OpenLevel, YourDiary.OpenPiece, YourDiary.OpenFull, YourDiary.OpenRun = OpenLevel, OpenPiece, OpenFull,
    OpenRun
YourDiary.OpenMatch, YourDiary.OpenMatches = OpenMatch, OpenMatches

function YourDiary.EarlierPlace()
    local page = YourDiary.page
    local e = page.recap and page.recap.entries[page.open]
    if not (e and page.mode == "full" and page.fullMap) or page.history then return nil end
    local days = DayIndex(page)
    local piece = OpenPieceOf(e)
    local day = e.day or Days.DateOf(days, piece and piece.at or e.at or e.from)
    local passage = page.passageMap and piece and piece.passage
    local named = passage and passage.kind == "stop" and passage.stopName
    if named == "" or named == ns.MapName(page.fullMap) then named = nil end
    local entry, k, fact, subZone, at = Days.Previous(days, page.fullMap, day, named or nil)
    if entry then
        return { entry = entry, k = k, fact = fact, subZone = subZone, at = at,
            outingRef = Days.OutingRef(entry.outings[k]), zoneFallback = named and not subZone }
    end
end

function YourDiary.FollowEarlierPlace()
    local page = YourDiary.page
    local source = page.recap and page.recap.entries[page.open]
    local map = page.fullMap
    local plate = page.plates[1]
    local look = plate and plate.look
    local view = look and look.goal
    local bookmark = view and { f = view.f, cx = view.cx, cy = view.cy }
    local offset, readerPosition = page.entries.offset, ReadingPosition(page)
    -- Run the lookup again against the current retained observations.
    ns.UI.RefreshJourneyPage(false)
    local visit = YourDiary.EarlierPlace()
    if not (visit and visit.at) then return end
    local earlier, k = Days.OutingAt(DayIndex(page), visit.at)
    if earlier ~= visit.entry or k ~= visit.k then return end
    local e = page.recap.entries[page.open]
    if page.fullMap ~= map or not SameEntry(e, source) then return end
    local piece = OpenPieceOf(e)
    local scope = ns.UI.Pad.Scope("yourdiary")
    local focus = scope and scope.focus and scope.focus:Current()
    page.history = { day = earlier.day, daily = page.daily,
        entry = { kind = e.kind, day = e.day, week = e.week, level = e.level, stageAt = e.stageAt },
        piece = piece and piece.from, visitAt = Days.ChapterDate(earlier, earlier.outings[k]).from,
        visitAnchor = visit.at, visitRef = Days.ReferenceAt(DayIndex(page), visit.at) or visit.outingRef, subZone = visit.subZone,
        offset = offset, map = map, view = bookmark, passageMap = page.passageMap, readerPosition = readerPosition,
        focus = focus and { key = focus.key, group = focus.group } }
    SetOrder(page, true)
    page.piece, page.pieceOf, page.open = k, earlier, earlier.index
    Style.PlaySound("pageTurn")
    OpenFull(page.fullMap, earlier.index)
    if page.rubrics[page.open] then page.entries:SetOffset(page.rubrics[page.open] - 1) end
end

ReturnPlace = function()
    local page = YourDiary.page
    local history = page.history
    if not history then return false end
    page.history = nil
    SetOrder(page, history.daily)
    local e, k
    if history.daily then
        e, k = ResolveReading(page.recap, history.readerPosition)
        if not e then
            local fallback = page.recap.dates[history.entry.day] or page.recap.entries[#page.recap.entries]
            if fallback then
                OpenPiece(fallback.index, 0)
                ToggleHistory()
            end
            ns.Print(L["This diary entry is no longer available."])
            return true
        end
    else
        e = page.recap.entries[MatchEntry(page.recap, history.entry)]
        k = e and history.piece and PieceAt(e, history.piece)
    end
    if not e then return false end
    local i = e.index or MatchEntry(page.recap, history.entry)
    page.piece, page.pieceOf = k, e
    Style.PlaySound("pageTurn")
    local piece = history.passageMap and OpenPieceOf(e)
    if history.passageMap and not PassageOn(piece, history.map) then
        OpenPiece(i, page.piece)
    else
        page.fullView, page.restoringPlace = history.view, true
        OpenFull(history.map, i, history.passageMap)
        page.restoringPlace = nil
    end
    if history.offset then page.entries:SetOffset(history.offset) end
    RestoreReading(page, history.readerPosition)
    if history.focus then
        local scope = ns.UI.Pad.Scope("yourdiary")
        if scope and scope.focus then scope.focus:Focus(history.focus.key, history.focus.group) end
    end
    return true
end
YourDiary.ReturnPlace = ReturnPlace

-- `opening`: the page is being turned to, so it falls open at the newest
-- entry and its plates. Otherwise (the diary changed while it lies open)
-- it stays where it was read. Cheap when nothing changed: the recap is
-- cached by version (JourneyRecap.For), and the page is only rebuilt when
-- it, or the day (relative dates), moved on, or as it opens.
function ns.UI.RefreshJourneyPage(opening)
    local page = YourDiary.page
    if not page then return end
    -- A ribbon keeps an open archive while the same book is on the table.
    -- A fresh opening has already put it away in the panel's OnHide.
    if opening == nil then
        opening = not (YourDiary.ArchiveOpen(page) and ReadingScope(page.readHistory.readerPosition))
    end
    if opening then page.tourReading = InTour() end
    local fromPerson = page.fromPerson
    page.fromPerson = nil
    if fromPerson then opening = false end
    FillHeader()
    local headerReflow = LayoutHeader(page)

    local state, context = State()
    page.state = state
    local route = state == "entries"
    ShowRoad(route)
    local on = ns.JourneyCapture.On()
    page.off:SetShown(route and not on)
    page.keep:SetShown(route and not on)
    if not route then
        FillEmpty(page.empty, state == "on")
        page.recap, page.levelRecap, page.levelOrder, page.days = nil, nil, nil, nil
        page.history, page.passageMap, page.routeMap = nil, nil, nil
        page.readHistory, page.outingTrail, page.memorySearch = nil, nil, nil
        YourDiary.MemoryHistory.RefreshSources()
        local books = ns.DayReading().books
        if books and not page.tourReading and not InTour() and not ns.dbReadOnly then books[BookKey()] = nil end
        page.refreshLink:Hide()
        return
    end

    local recap, ctx = ns.JourneyRecap.For(ns.ownGUID)
    if not recap then recap, ctx = EMPTY_LEVELS, context or ns.JourneyRecap.Context(ns.ownGUID) end
    local now = ns.Now()
    local day = ns.DayStart(now)
    local changed = recap ~= page.levelRecap or day ~= page.day or page.readVersion ~= ns.dataVersion
        or page.roadVersion ~= ns.Journey.version or page.seenVersion ~= ns.seenVersion
    local position = fromPerson or (opening and BookReading().position)
        or ((changed or headerReflow) and (YourDiary.ArchiveOpen(page) and page.readHistory.readerPosition
            or ReadingPosition(page)))
    if not ReadingScope(position) then position = nil end
    local missingPage
    if changed then
        local old = page.recap and page.recap.entries[page.open]
        local oldPiece = old and old.pieces and old.pieces[page.piece]
        local oldOuting = old and old.outings and old.outings[page.piece]
        local oldRef = oldOuting and Days.OutingRef(oldOuting)
        page.levelRecap, page.ctx, page.day, page.now, page.days, page.readVersion = recap, ctx, day, now, nil, ns.dataVersion
        page.levelOrder = nil
        page.roadVersion, page.seenVersion = ns.Journey.version, ns.seenVersion
        local daily = page.daily or (opening and ns.DayReading().byDate == true)
        SetOrder(page, (#recap.entries == 0 and #LevelIndex(page).entries == 0) or (daily and #DayIndex(page).entries > 0))
        page.fights = ns.Journey.FightIndex()
        page.witnesses = ns.Journey.WitnessIndex()
        page.chapterPlans = nil
        page.sheets, page.moments, page.chapterRoute, page.phaseRoutes = {}, {}, nil, {}
        if page.history then
            local history, index = page.history, DayIndex(page)
            local earlier, k
            if history.visitRef then
                earlier, k = Days.ResolveOuting(index, history.visitRef, history.visitAnchor or history.visitAt)
            else
                earlier = index.dates[history.day]
                k = earlier and Days.VisitAt(earlier, history.map, history.visitAt, history.subZone)
            end
            if k and Days.PlaceAt(Days.ChapterDate(earlier, earlier.outings[k]), history.map, history.subZone) then
                page.open, page.piece, page.pieceOf = earlier.index, k, earlier
            elseif ReturnPlace() then
                return
            end
        elseif page.daily and old and old.kind == "day" then
            local e, k = ResolveReading(page.recap, position)
            if not e then
                missingPage = position and (position.outingRef ~= nil or position.at ~= nil)
                e = page.recap.dates[old.day] or page.recap.entries[#page.recap.entries]
                k = 0
            end
            page.open, page.pieceOf, page.piece = e and e.index, e, k
        elseif not opening and not page.daily and old and (oldPiece or old.estimateLow) then
            page.open = MatchEntry(page.recap, old)
            local e = page.recap.entries[page.open]
            if e and e.estimateLow then
                local dated, k = ResolveReading(DayIndex(page), position)
                local estimate, piece
                if dated then estimate, piece = EstimatedReading(page, dated, k, position.at, position.stageAt) end
                page.piece, page.pieceOf = estimate == e and piece or ResumeChapter(e), e
            elseif e then
                page.piece, page.pieceOf = oldPiece and SameEntry(e, old) and PieceAt(e, oldPiece.from) or nil, e
            end
        end
        local route = page.routeMap
        if route and route.phase then
            local entry = page.recap.entries[page.open]
            local piece = entry and OpenPieceOf(entry)
            local replacement
            if piece and route.phaseRef then
                replacement = Days.ResolvePassage(piece, ns.Journey.Mine(), ctx, route.phaseRef)
            elseif piece then
                for _, phase in ipairs(Days.Passages(piece, ns.Journey.Mine(), ctx)) do
                    if phase.from == route.phase.from then replacement = phase; break end
                end
            end
            route.phase = replacement
            if not replacement then
                position = route.readerPosition
                page.routeMap = nil
            end
        end
        -- A card just changed (CardSheet.lua) asks to stay on this page: the
        -- new recap's entries are new tables, which a kept piece does not
        -- recognise (OpenPieceOf: it would fall back to the newest), and a
        -- piece's index may have moved, so it is found again by its time.
        local sourceRun = page.runTrail and ns.history.instances[page.runTrail[1].id]
        if sourceRun then page.holdAt = sourceRun.startedAt end
        if page.holdAt and not opening and not page.history and not page.routeMap and page.recap.entries[page.open] then
            local e = page.recap.entries[page.open]
            if page.daily then
                local dated, k = Days.OutingAt(page.recap, page.holdAt)
                if dated == e then page.piece, page.pieceOf = k, e end
            else
                page.piece, page.pieceOf = PieceAt(e, page.holdAt), e
            end
        end
        if not opening and page.mode == "full" and (page.passageMap or page.history) then
            local e = page.recap.entries[page.open]
            local piece = e and OpenPieceOf(e)
            local outing = e and e.outings and e.outings[page.piece]
            local sameOuting = oldRef and outing and oldRef == Days.OutingRef(outing)
                or (not oldRef and oldPiece and piece and SameEntry(e, old) and oldPiece.from == piece.from)
            if page.history or (page.daily and sameOuting and PassageOn(piece, page.fullMap)) then
                local look = page.plates[1] and page.plates[1].look
                local view = look and look.goal
                if view and not page.fullView then page.fullView = { f = view.f, cx = view.cx, cy = view.cy } end
            else
                page.fullMap, page.passageMap = nil, nil
                SetView(page, piece)
            end
        end
    end
    page.holdAt = nil
    local count = #page.recap.entries
    if opening or not page.open or page.open > count then
        local e, k
        if page.daily then
            e, k = ResolveReading(page.recap, position)
            missingPage = position and not e
            if not e then
                e = (position and page.recap.dates[position.day]) or page.recap.dates[BookReading().day] or page.recap.entries[count]
                if e then k = missingPage and 0 or ResumeChapter(e) end
            end
        end
        e = e or page.recap.entries[count]
        page.open, page.piece, page.pieceOf, page.fullMap = e and page.daily and e.index or count, k, e, nil
        page.history, page.passageMap, page.routeMap, page.readHistory, page.outingTrail = nil, nil, nil, nil, nil
        page.showChapters = nil
        SetView(page, OpenPieceOf(e))
    end
    if changed or opening or fromPerson or headerReflow then Rebuild(not opening) end
    if changed or opening or fromPerson then DrawRight() end
    page.fullView = nil
    local e = page.recap.entries[page.open]
    local resolved, k
    if page.daily then
        resolved, k = ResolveReading(page.recap, position)
    elseif e and e.estimateLow and position and position.levelOrder then
        local dated, piece = ResolveReading(DayIndex(page), position)
        if dated then resolved, k = EstimatedReading(page, dated, piece, position.at, position.stageAt) end
    end
    if not missingPage and position and resolved == e and k == page.piece
        and (fromPerson or not (page.routeMap or page.readHistory)) then
        RestoreReading(page, position)
    elseif opening and page.rubrics[page.open] then
        page.entries:SetOffset(page.rubrics[page.open] - 1)
        if not missingPage and page.daily then RevealDatePassage(e, page.piece) end
    end
    if missingPage and page.daily and e then
        if not page.readHistory then ToggleHistory() end
        SaveReadingPosition()
        ns.Print(L["This diary entry is no longer available."])
    end
end

-- Draws the right page again as it is (/sd pen, after the pen changed).
function ns.UI.RedrawJourneyPage()
    local page = YourDiary.page
    if page and page.recap and page.state == "entries" then DrawRight() end
end

-- Kept up to date while it lies open: a session, a note or a fight written
-- elsewhere changes what the entries say.
ns.On("SD_DIARY_CHANGED", function()
    if ns.UI.JournalShowing("journey") then ns.UI.RefreshJourneyPage(false) end
end)
ns.On("SD_MATCH_ARATHI_CHANGED", function(_, id)
    local page = YourDiary.page
    if page and page.mode == "match" and page.matchId == id and not page.matchBoard
        and ns.UI.JournalShowing("journey") then DrawRight() end
end)
local function RefreshArathiAccess()
    if not ns.UI.JournalShowing("journey") then return end
    YourDiary.page.readVersion = nil
    ns.UI.RefreshJourneyPage(false)
end
ns.On("SD_MATCH_ARATHI_ACCESS_CHANGED", RefreshArathiAccess)
ns.On("SD_MATCH_CLOSED", function(_, match)
    if ns.Arathi.Has(match) then RefreshArathiAccess() end
end)
ns.On("SD_SETTING_CHANGED", function(_, key)
    local page = YourDiary.page
    if key == "useChronicle" or key == "keepRoute" then
        ns.Touch()
        if page and ns.UI.JournalShowing("journey") then ns.UI.RefreshJourneyPage(false) end
    end
    if key == "largeStoryText" and page and page.recap and ns.UI.JournalShowing("journey") then
        local position = not (page.routeMap or page.readHistory) and ReadingPosition(page, true)
        Rebuild(true)
        RestoreReading(page, position)
    end
end)
ns.On("PLAYER_LOGOUT", function()
    if ns.UI.JournalShowing("journey") then SaveReadingPosition() end
end)

-- Test hook (tests, plate_dump.lua, /sd journey debug): the page's state.
function ns.UI.JourneyPage()
    return YourDiary.page
end
ns.UI.JourneyLook = { ENTRY = ENTRY, LEDGER = LEDGER, CAPTION = CAPTION, LEADER = LEADER, LAYOUT = LAYOUT, FOOT = FOOT,
    ROW = ROW, Shared = Shared, SNAPSHOT = SNAPSHOT, LayoutFor = LayoutFor }

-- A zone's whole map on the right page (JRN-14): at the open level when
-- it was there, else the latest level that was.
function ns.UI.OpenZoneSheet(mapID)
    local page = YourDiary.page
    if not (page and mapID) then return end
    ns.UI.RefreshJourneyPage(false)
    local recap = page.recap
    if not recap then return end
    local function Visited(e)
        if e and e.observed then return e.observed[mapID] end
        for _, place in ipairs(e and e.places or {}) do
            if place.mapID == mapID then return true end
        end
        return false
    end
    local i = page.open
    if not Visited(recap.entries[i]) then
        for k = #recap.entries, 1, -1 do
            if Visited(recap.entries[k]) then
                i = k
                break
            end
        end
    end
    OpenFull(mapID, i)
end

-- The green ribbon's page, the book's first (JRN-16; UI/Journal/Pages.lua).
-- Turned to, it falls open at the newest entry.
ns.UI.Journal.RegisterPage("journey", {
    order = 10, ribbon = { colour = "green", label = L["Your Diary"] }, leaf = 1, buildOrder = 40,
    build = BuildPage,
    refresh = function() ns.UI.RefreshJourneyPage() end,
    title = function()
        local page = YourDiary.page
        if YourDiary.ArchiveOpen(page) then
            local archive = page.archive
            return archive and (archive.selected and archive.date or archive.back.label)
        end
        return page and page.name
    end,
})
