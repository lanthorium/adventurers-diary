-- The open person's page (JNL-2), on the right (the person-page proposal,
-- variant A, "Clippings"): a list that scrolls by the pixel: their header
-- written on the page (UI/Journal/Header.lua: portrait, name, who they are,
-- tags), the plate, the facts' strips and your note in one tall line
-- (UI/Journal/Clippings.lua), then the timeline. Its tabs lay a
-- loose sheet over the book: the map, or a note for the timeline (DIA-11);
-- the page itself only ever shows what is written. In writing mode (the
-- edit tab) the entry form (UI/Windows/Entry.lua) takes its place, under the
-- header. A dungeon run opened
-- from its card is laid out on the table over the book (J.visit,
-- UI/Dungeon/Spread.lua); the page stays as it is under it.
--
-- The selection, the tab and writing mode live in the journal's shared
-- state (ns.UI.Journal, from UI/Journal/Book.lua). The timeline's rows are
-- UI/Journal/Timeline.lua's, which loads first.

local addonName, ns = ...

local L = ns.L
local Style = ns.Style
local FONT = Style.FONT
local J = ns.UI.Journal
local TimelineLines, FitTimelineLines, BuildTimelineRow, UpdateTimelineRow =
    J.TimelineLines, J.FitTimelineLines, J.BuildTimelineRow, J.UpdateTimelineRow

local PAGE = J.CONTENT
local RIGHT_X, PROFILE_W, PROFILE_TOP, PROFILE_H = PAGE.RIGHT_X, PAGE.RIGHT_W, PAGE.RIGHT_TOP, PAGE.RIGHT_H
local TIMELINE_ROW_HEIGHT = J.TIMELINE_ROW_HEIGHT
local SHEET = ns.UI.PersonHeader.SHEET
-- The list: from the upper margin (SHEET.listTop) to the page's foot,
-- scrolled by the pixel; as many rows built as the shortest lines could
-- fill, and two more for the ones cut off at its top and foot. Its
-- scrollbar starts under the header (SHEET.first), clear of its writing.
local LIST_TOP, LIST_H = SHEET.listTop, PROFILE_H - SHEET.listTop
local TIMELINE_MAX_ROWS = math.floor(LIST_H / TIMELINE_ROW_HEIGHT) + 2
-- Writing mode: the "added" line under the header, the form under it.
local WRITING = { metaX = 64, metaY = 58, formY = 77, tagRow = 20 }

--------------------------------------------------------------------------
-- The profile (JNL-2)
--------------------------------------------------------------------------

local function Who(s)
    return ns.UI.Format.WhoLine(s.record, s.entry.guildAtAdd, "always")
end

local linkedEntryProviders = {}

-- Feature links belong on the person's date, with the source opened by the
-- feature. Providers append { key, time, text, open } to the supplied list.
function J.RegisterPersonEntries(provider)
    linkedEntryProviders[#linkedEntryProviders + 1] = provider
end

function J.PersonEntries(guid)
    local entries = {}
    for _, provider in ipairs(linkedEntryProviders) do provider(guid, entries) end
    table.sort(entries, function(a, b)
        return a.time > b.time or (a.time == b.time and a.key < b.key)
    end)
    return entries
end

local function AddRecall(lines, guid)
    if not ns.UI.JournalShowing("people") then return end
    local diary = ns.UI.YourDiary
    local history = diary.MemoryHistory
    local context = J.reunionRecall
    local function Recompute()
        if J.selected ~= guid or J.reunionRecall ~= context then return end
        return ns.DiaryRecall.Person(diary.RecallIndex(), { owner = ns.ownGUID, guid = guid,
            before = context and context.guid == guid and context.before or nil })
    end
    local candidate = Recompute()
    if not candidate then return end

    local item = { key = "person-recall:" .. candidate.key, time = candidate.at,
        open = function() return history.OpenRecall(candidate, Recompute) end }
    lines[#lines + 1] = { item = item, actionKey = "recall-open", text = history.RecallWords(candidate),
        font = FONT.body, uncut = true, actionPrompt = L["Read earlier entry"], action = function()
            if ns.DiaryRecall.Same(candidate, Recompute()) then
                if J.FollowPersonEntry(item) then return end
            else
                ns.Print(L["This diary entry is no longer available."])
            end
            ns.UI.RefreshTimeline()
        end }
    if not ns.dbReadOnly then
        lines[#lines + 1] = { item = item, actionKey = "recall-hide", text = L["Hide suggestion"],
            font = FONT.small, uncut = true, depth = 1, action = function()
                history.HideRecall(candidate, Recompute)
                ns.UI.RefreshTimeline()
            end }
    end
end

local function AddRelationshipDetails(lines, p, s)
    local details = ns.UI.PersonText.RelationshipDetails(s)
    if #details == 0 then return end
    local guid = s.guid
    local open = p.relationshipDetails == guid
    local item = { key = "relationship:" .. guid }
    lines[#lines + 1] = { item = item, actionKey = "relationship-details",
        text = open and L["Hide details"] or L["Show details"], font = FONT.small, uncut = true,
        action = function()
            p.relationshipDetails = not open and guid or nil
            ns.UI.RefreshTimeline()
        end }
    if open then
        for _, text in ipairs(details) do
            lines[#lines + 1] = { text = text, depth = 1, font = FONT.small, uncut = true }
        end
    end
end

-- The list: the page's own line (the plate, the facts, your note), then
-- the timeline, each sized to fit. `keep` holds where it scrolled to (an
-- episode opened or folded).
local function FillTimeline(p, s, keep)
    local list = p.timeline
    local preserve = keep and p.readingGuid == s.guid
    local position = list.pos
    local oldEnd = p.timelineIntroHeight or 0
    local lines = { { clippings = p.clippings, height = p.clippings:Fill(s) } }
    AddRelationshipDetails(lines, p, s)
    AddRecall(lines, s.guid)
    local history = ns.GearHistory.ForPerson(s.guid)
    if history and not p.gear then p.gear = J.NewGearClipping(p.timeline, J.RefreshTimelineList) end
    if p.gear then
        local height = p.gear:Fill(s.guid, history)
        if height then lines[#lines + 1] = { clippings = p.gear, height = height } end
    end
    local firstDate = #lines + 1
    for _, line in ipairs(TimelineLines(ns.Timeline.For(s.guid), s.guid, J.PersonEntries(s.guid))) do
        lines[#lines + 1] = line
    end
    list:SetData(FitTimelineLines(lines, list), preserve)
    -- The profile can change height while the reader is in the story below.
    p.timelineIntroHeight = 0
    for i = 1, firstDate - 1 do
        p.timelineIntroHeight = p.timelineIntroHeight + (lines[i].height or TIMELINE_ROW_HEIGHT)
    end
    local shift = p.timelineIntroHeight - oldEnd
    if preserve and position >= oldEnd and shift ~= 0 then list:SetPosition(position + shift) end
    p.readingGuid = s.guid
end

-- The list alone (ns.UI.RefreshTimeline, UI/Journal/Book.lua).
function J.RefreshTimelineList()
    local s = J.journal and J.selected and ns.People.Stats(J.selected)
    if s then FillTimeline(J.journal.profile, s, true) end
    -- (its lines handed round: the pad finds its line again by key,
    -- UI/Journal/PeoplePad.lua; with the pad down this does nothing)
    ns.UI.Pad.Refresh()
end

ns.On("SD_GEAR_CHANGED", function(_, guid)
    if J.selected == guid and ns.UI.JournalShowing("people") then ns.UI.RefreshTimeline() end
end)

local partyRefreshQueued
local function RefreshPartyActivity(guid)
    if partyRefreshQueued or J.selected ~= guid or not ns.UI.JournalShowing("people") then return end
    partyRefreshQueued = true
    ns.After(0, function()
        partyRefreshQueued = nil
        if ns.UI.JournalShowing("people") then ns.UI.RefreshTimeline() end
    end)
end
ns.On("SD_PARTY_ACTIVITY_CHANGED", function(_, guid) RefreshPartyActivity(guid) end)
ns.On("SD_CONFIRMED_ENCOUNTER", function(_, visit)
    for _, member in ipairs(visit.members or {}) do RefreshPartyActivity(member.guid) end
end)

local function RevealPersonEntry(key, position)
    if J.glimpse then
        if J.FocusGlimpseEntry then J.FocusGlimpseEntry() end
        return
    end
    local list = J.journal.profile.timeline
    for index, line in ipairs(list.data or {}) do
        if line.item and line.item.key == key then
            if position then list:SetPosition(position) end
            if not list:RowOf(index) then list:Reveal(index) end
            if J.FocusTimelineLine then J.FocusTimelineLine(line) end
            return
        end
    end
end

function J.FollowPersonEntry(item)
    if not item then return end
    return ns.UI.YourDiary.FromPersonStory(item.time, item.key, {
        open = item.open,
        reveal = function(position) RevealPersonEntry(item.key, position) end,
    })
end

function J.RevealSharedStory(anchor, position, specialist, actionKey)
    local p = J.journal and J.journal.profile
    local guid = J.selected
    if not (p and guid and anchor) then return false end
    local function Find()
        local first, details
        for index, line in ipairs(p.timeline.data or {}) do
            if line.item and ns.Timeline.SameAnchor(ns.Timeline.Anchor(line.item), anchor) then
                if specialist and (line.visit or line.match) then return index end
                if actionKey and line.actionKey == actionKey then return index end
                if line.actionKey == "details" then
                    if not actionKey then return index end
                    details = details or index
                end
                if not first and (line.storyHead or line.when or line.visit or line.match) then first = index end
            end
        end
        return details or first
    end
    local index = Find()
    if not index and J.OpenSharedStoryBranch(ns.Timeline.For(guid), anchor) then
        J.RefreshTimelineList()
        index = Find()
    end
    if not index then return false end
    if position then p.timeline:SetPosition(position) end
    if not position or (actionKey and not p.timeline:RowOf(index)) then p.timeline:Reveal(index) end
    if J.FocusTimelineLine then J.FocusTimelineLine(p.timeline.data[index]) end
    return true
end

--------------------------------------------------------------------------
-- Writing a note (DIA-11)
--------------------------------------------------------------------------
--
-- On a loose sheet over the book (UI/Paper/NoteSheet.lua), like the map: from
-- the "Add a note" tab for a new one, or a note clicked on the timeline to
-- change it. The page stays as it is under it.

local RefreshProfile

local function OpenNote(note, anchor)
    local p = J.journal and J.journal.profile
    if not p or not J.selected then return end
    J.EndEdit()
    J.tab = "note"
    p.noteSheet:Open(J.selected, note, anchor)
    RefreshProfile()
end

function J.WriteSharedNote(anchor)
    if anchor then OpenNote(nil, anchor) end
end

-- A note clicked on the timeline (UI/Journal/Timeline.lua).
function J.EditNote(note)
    if note then OpenNote(note) end
end

-- A stranger's glimpse (the stranger-glimpse proposal, 5 Nov 2026;
-- UI/Journal/Glimpse.lua) where nobody's page is open: shown for J.glimpse
-- while ns.Glimpse.Of still has one (read afresh every time: the buffer
-- may have forgotten them), else put away and J.glimpse cleared, so the
-- page is "Choose someone" as before. Says whether it shows.
local function ShowGlimpse()
    local glimpse = J.journal.glimpse
    local g = J.glimpse and ns.Glimpse.Of(J.glimpse)
    if not g then J.glimpse = nil end
    if g then glimpse:Fill(g) elseif glimpse then glimpse:Hide() end
    -- The welcome's right strip gives way to it (UI/Journal/Empty.lua).
    J.RefreshWelcomeRight()
    return g ~= nil
end

-- A search can lead to a single exchange, even before someone is inked in
-- or when the exchange is folded inside a run. Read the same stored row
-- the result matched. Their usual page is one turn away.
local function BuildMeeting()
    local page = CreateFrame("Frame", nil, J.journal.profile:GetParent())
    page:SetSize(PROFILE_W, PROFILE_H)
    page:SetPoint("TOPLEFT", RIGHT_X, -PROFILE_TOP)
    page.name = Style.Text(page, FONT.titleSmall)
    page.name:SetPoint("TOPLEFT", 8, -8)
    page.name:SetWidth(PROFILE_W - 16)
    page.when = Style.Text(page, FONT.headingRubric)
    page.when:SetPoint("TOPLEFT", page.name, "BOTTOMLEFT", 0, -18)
    page.summary = Style.Text(page, FONT.noteWritten)
    page.summary:SetPoint("TOPLEFT", page.when, "BOTTOMLEFT", 0, -6)
    page.summary:SetWidth(PROFILE_W - 24)
    page.summary:SetWordWrap(true)
    page.summary:SetNonSpaceWrap(true)
    page.whole = Style.Text(page, FONT.reading)
    page.whole:SetPoint("TOPLEFT", page.summary, "BOTTOMLEFT", 0, -12)
    page.whole:SetWidth(PROFILE_W - 24)
    page.whole:SetWordWrap(true)
    page.whole:SetNonSpaceWrap(true)
    page.whole:SetSpacing(3)
    page.story = Style.Link(page, FONT.body, function() ns.UI.SelectPerson(J.selected or J.glimpse) end)
    page.story:SetPoint("TOPLEFT", page.whole, "BOTTOMLEFT", 0, -18)
    page.story:SetText(ns.L["See their story"])
    return page
end

local function ShowMeeting(guid)
    local book, match = J.journal, J.meeting
    if match and guid and not J.editing then
        for _, row in ipairs(ns.Interactions.For(guid) or {}) do
            if row == match.row then
                local page = book.meeting or BuildMeeting()
                book.meeting = page
                page.name:SetText(Style.Upper(ns.Characters.FullName(guid) or ns.Characters.Name(guid) or ""))
                page.when:SetText(Style.Upper(ns.UI.Format.At(row.time)))
                page.summary:SetText(Style.Inkify(match.text))
                local _, words = ns.UI.DescribeItem({ kind = "row", time = row.time, row = row }, guid)
                page.whole:SetText(words ~= match.text and Style.Inkify(words) or "")
                book.profile:Hide()
                book.profile.map:Hide()
                book.profile.noteSheet:Hide()
                book.glimpse:Hide()
                book.emptyProfile:Hide()
                if book.welcome:IsShown() then book.welcome.strip:Hide() end
                page:Show()
                return true
            end
        end
    end
    J.meeting = nil
    if book.meeting then book.meeting:Hide() end
    return false
end

local function Draw()
    local p = J.journal.profile

    -- A glimpse whose stranger is in the diary now (its own link, the entry
    -- sheet's Done, the key, the menu, /sd add: every way in while the book
    -- is open ends here) is their page: selected, the list marking them,
    -- the stack turned to their leaf. Nothing else moves.
    if J.glimpse and ns.Diary.Get(J.glimpse) then
        J.selected, J.glimpse = J.glimpse, nil
        J.journal.people:Refresh()
        J.TurnStack()
    end
    local from = J.outingReturn
    if from and from.guid ~= (J.selected or J.glimpse) then J.outingReturn, from = nil, nil end
    local back = from ~= nil and not J.editing and J.tab ~= "map" and J.tab ~= "note"
    J.journal.outingBack:SetShown(back)
    J.journal.count:SetShown(not back)

    local s = J.selected and ns.People.Stats(J.selected)
    -- A run out on the table is someone's: nobody's page, anyone else's or
    -- writing puts it away.
    -- (One opened from Your Diary is the diary's, not a person's.)
    if J.visit and J.visit.from ~= "journey" and (J.visit.guid ~= (s and s.guid or J.glimpse) or J.editing) then
        ns.UI.DungeonPage.Close(true)
    end
    if ShowMeeting(J.selected or J.glimpse) then return end
    if not s then
        -- Someone taken out of the diary with their history kept falls
        -- back to their glimpse: they are a stranger again until the
        -- buffer forgets them, and the page is its own undo (the user's
        -- decision 3, 5 Nov 2026). Deleted outright, there is none.
        if J.selected then J.glimpse = J.selected end
        J.selected, J.reunionRecall = nil, nil
        p:Hide()
        p.map:Hide()
        local glimpsed = ShowGlimpse()
        -- An empty diary's right page is the page drawn in pencil
        -- (UI/Journal/Empty.lua).
        J.journal.emptyProfile:SetShown(not glimpsed and not J.journal.welcome:IsShown() and #J.journal.people.data > 0)
        return
    end
    J.glimpse = nil
    ShowGlimpse()
    J.journal.emptyProfile:Hide()
    p:Show()

    p.header:Set(s.record, s.name, Who(s), s.entry, J.editing)
    p.meta:SetShown(J.editing)
    p.form:SetShown(J.editing)

    if J.editing then
        for _, piece in ipairs({ p.timeline, p.map, p.noteSheet }) do piece:Hide() end
        p.meta:SetText(ns.UI.Entry.Meta(s.guid))
        p.form:SetPerson(s.guid)
        p.tabStory:SetSelected(false)
        p.tabMap:SetSelected(false)
        p.tabNote:SetSelected(false)
        p.tabEdit:SetSelected(true)
        return
    end

    -- The map lies on the book as a loose sheet: the page stays under it.
    local onMap = J.tab == "map"
    -- A note's sheet is for the person it was opened on; anyone else's page
    -- opens on their story, and the sheet keeps its draft.
    if J.tab == "note" and p.noteSheet.guid ~= s.guid then J.tab = "timeline" end
    local onNote = J.tab == "note"
    p.timeline:Show()
    if not onNote then p.noteSheet:Hide() end
    p.map:SetShown(onMap)
    p.tabStory:SetSelected(not onMap and not onNote)
    p.tabMap:SetSelected(onMap)
    p.tabNote:SetSelected(onNote)
    p.tabEdit:SetSelected(false)

    FillTimeline(p, s, true)
    if onMap then p.map:SetPerson(s.guid) end
end

-- The page drawn, then the pad's things on it found again (UI/Journal/
-- PeoplePad.lua: a person opened, the map sheet laid on or put away); with
-- the pad down the second does nothing.
function RefreshProfile()
    if not J.journal then return end
    Draw()
    ns.UI.Pad.Refresh()
end

ns.UI.Scale.OnChange(function()
    if not ns.UI.JournalShowing("people") or not J.selected then return end
    local p = J.journal.profile
    if not p:IsShown() then return end
    local stats = ns.People.Stats(J.selected)
    if not stats then return end
    p.header:Set(stats.record, stats.name, Who(stats), stats.entry, J.editing)
    if p.timeline:IsShown() then FillTimeline(p, stats, true) end
end)

--------------------------------------------------------------------------
-- Construction
--------------------------------------------------------------------------

local function BuildProfile(panel, book)
    local p = CreateFrame("Frame", nil, book)
    p:SetPoint("TOPLEFT", RIGHT_X, -PROFILE_TOP)
    p:SetSize(PROFILE_W, PROFILE_H)

    -- The header, the plate, the facts, your note and the timeline, scrolled
    -- together by the pixel, within the right leaf's margins.
    p.timeline = J.List(p, TIMELINE_ROW_HEIGHT, TIMELINE_MAX_ROWS, BuildTimelineRow, UpdateTimelineRow,
        PROFILE_W, "TOPLEFT", p, "TOPLEFT", 0, -LIST_TOP)
    p.timeline:SetSmooth(LIST_H)
    p.timeline.bar:ClearAllPoints()
    p.timeline.bar:SetPoint("TOPRIGHT", p.timeline, "TOPRIGHT", 0, -(SHEET.first - LIST_TOP))
    p.timeline.bar:SetPoint("BOTTOMRIGHT", p.timeline, "BOTTOMRIGHT", 0, 0)

    -- The list's first line: the plate (a click opens the map sheet, as
    -- its tab does), the facts and your note.
    p.clippings = ns.UI.Clippings.New(p.timeline, function()
        J.tab = "map"
        J.EndEdit()
        RefreshProfile()
    end)

    -- The header, on that same line (or on the page, in writing mode); its
    -- pieces where the page has always kept them.
    p.header = ns.UI.PersonHeader.New(p, p.timeline)
    p.clippings.header = p.header
    p.name, p.who, p.chips, p.relationship = p.header.name, p.header.who, p.header.chips, p.header.relationship

    -- Writing mode: the form below the header, the "added" line over it.
    p.meta = Style.Text(p, FONT.secondary)
    p.meta:SetPoint("TOPLEFT", WRITING.metaX, -WRITING.metaY)
    p.meta:Hide()

    p.form = ns.UI.Entry.Form(p, PROFILE_W, PROFILE_H - WRITING.formY, WRITING.tagRow)
    p.form:SetPoint("TOPLEFT", 0, -WRITING.formY)
    p.form:Hide()
    p.form.onDone = function() J.EndEdit() end

    -- The map: a loose sheet across both pages (UI/Map/HeatSheet.lua). A click
    -- on the book beside it puts it away.
    p.map = ns.UI.MapSheet.New(book, panel.book.atmosphere)
    p.map.onPutAway = function()
        J.tab = "timeline"
        RefreshProfile()
    end

    -- Index tabs out of the book's right edge.
    p.tabStory = Style.SideTab(p, "book", ns.L["Their story"], function()
        J.tab = "timeline"
        J.EndEdit()
        RefreshProfile()
    end)
    p.tabStory:SetPoint("TOPLEFT", panel, "TOPRIGHT", -3, -72)

    -- Open, its tab puts the sheet away again.
    p.tabMap = Style.SideTab(p, "map", ns.L["Where you saw them"], function()
        J.tab = J.tab == "map" and "timeline" or "map"
        J.EndEdit()
        RefreshProfile()
    end)
    p.tabMap:SetPoint("TOPLEFT", p.tabStory, "BOTTOMLEFT", 0, -6)

    -- DIA-11: a note for the timeline, on a loose sheet like the map's.
    p.noteSheet = ns.UI.NoteSheet.New(book)
    p.noteSheet.onDone = function()
        J.tab = "timeline"
        RefreshProfile()
    end
    p.tabNote = Style.SideTab(p, "note", ns.L["Add a note"], function() OpenNote(nil) end)
    p.tabNote:SetPoint("TOPLEFT", p.tabMap, "BOTTOMLEFT", 0, -6)

    -- Writing mode is a page of its own, so this tab is lit while it shows,
    -- and puts it away again as the map's does. Going there leaves any loose
    -- sheet, so the tabs still say what is open when it is done.
    p.tabEdit = Style.SideTab(p, "added", ns.L["edit"], function()
        if J.editing then
            J.EndEdit()
        elseif J.selected then
            J.tab = "timeline"
            ns.UI.ShowEntry(J.selected)
        end
    end)
    p.tabEdit:SetPoint("TOPLEFT", p.tabNote, "BOTTOMLEFT", 0, -6)

    return p
end

-- For the book, which builds the page and refreshes it (UI/Journal/Book.lua).
J.RefreshProfile, J.BuildProfile = RefreshProfile, BuildProfile
