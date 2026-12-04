local _, ns = ...
local UI, L, Fmt = ns.UI, ns.L, ns.Fmt
local Diary, Pad, Format = UI.YourDiary, UI.Pad, UI.Format
local History, Store, Days = Diary.MemoryHistory, ns.ReadingSources, ns.JourneyDays
local Sources = {}
Diary.Sources = Sources

local function Viewer(page)
    return page and page.ctx and page.ctx.me
end

local function Title(source)
    if source.kind == "page" then return source.title or L["Untitled document"] end
    return source.speaker or L["Saved conversation"]
end

local function Place(source)
    local where = source.where
    return where.subZone or where.zone or (where.mapID and ns.MapName(where.mapID)) or L["Unrecorded place"]
end

local function Dateline(source)
    local day = Format.ShortDate(source.at, true)
    local when = Fmt(L["%1$s at %2$s##entry time"], day, Format.Clock(source.at))
    return Fmt(L["%1$s, %2$s##entry time and place"], when, Place(source))
end

local function FragmentLabel(source, ending)
    if source.page then
        return ending and Fmt(L["Page %1$d of %2$d"], source.page, ending) or Fmt(L["Page %d"], source.page)
    end
    return Fmt(L["Saved line %d"], source.order)
end

local function VisiblePage(page, viewer, book, generation)
    return UI.JournalShowing("journey") and Diary.page == page and Viewer(page) == viewer
        and viewer == ns.ownGUID and book == ns.db and generation == ns.wipeGeneration
end

local function Outing(page, entry)
    if not (entry and entry.kind == "day" and not page.readHistory and not page.routeMap) then return end
    local piece = entry.outings[page.piece]
    return piece and Days.ChapterDate(entry, piece)
end

local function Origin(page, outing)
    local viewer, book, generation = Viewer(page), ns.db, ns.wipeGeneration
    local archive = page.readHistory and page.readHistory.archiveState
    local mode, run, match, session, map = page.mode, page.runVisit, page.matchId, page.session, page.fullMap
    return function()
        if not VisiblePage(page, viewer, book, generation) then return end
        if not outing then return Diary.ArchiveOpen(page) and page.readHistory.archiveState == archive and viewer or nil end
        if page.mode ~= mode or page.runVisit ~= run or page.matchId ~= match or page.session ~= session or page.fullMap ~= map then return end
        local entry = page.recap and page.recap.entries[page.open]
        local current = Outing(page, entry)
        if current and current.ref == outing.ref and current.from == outing.from then return viewer, current end
    end
end

local function OpenOrigin(resolve, key, group)
    return History.Open(resolve, nil, function()
        History.Close()
        local scope = Pad.Scope("yourdiary")
        if scope and scope.focus then scope.focus:Focus(key, group) end
        return true
    end)
end

local function FindNote(context, id)
    local viewer, outing = context()
    if not outing then return end
    for _, note in ipairs(Store.NotesForOuting(viewer, outing)) do
        if note.id == id then return note, viewer end
    end
end

local function OpenEditor(context, id, noteID, key, child)
    local note = noteID and FindNote(context, noteID)
    if noteID and not note then return end
    local initial = note and note.text
    local edit = { text = initial, maxBytes = Store.MAX_NOTE_BYTES }
    function edit.save(text)
        local viewer, outing = context()
        if not outing then return end
        local saved
        if noteID then
            local current = FindNote(context, noteID)
            if current and current.text == initial then saved = Store.EditNote(viewer, noteID, text) end
        else
            saved = Store.AddNote(viewer, outing, id, text)
        end
        return saved
    end
    if noteID then
        function edit.remove()
            local current, viewer = FindNote(context, noteID)
            if current and current.text == initial then
                History.Back()
                Store.DeleteNote(viewer, noteID)
            end
        end
    end
    local function Resolve()
        local viewer, outing = context()
        if not outing or (noteID and not FindNote(context, noteID)) then return end
        local source = Store.Read(viewer, id, note and note.at, noteID)
        return { sourceView = true, name = L["Note for this outing"], rows = {}, editor = edit,
            rubric = source and Fmt(L["%1$s, %2$s"], Title(source.selected), FragmentLabel(source.selected)) or "" }
    end
    if child then return History.OpenChild(key, Resolve) end
    return OpenOrigin(Resolve, key, "left")
end

local function Gaps(reading, add)
    local nextPage = 1
    for _, fragment in ipairs(reading.fragments) do
        local page = fragment.page
        if page > nextPage then
            local words = page == nextPage + 1 and Fmt(L["Missing page %d"], nextPage)
                or Fmt(L["Missing pages %1$d–%2$d"], nextPage, page - 1)
            add("gap:" .. nextPage, words)
        end
        nextPage = page + 1
    end
    if not reading.ending then add("ending", L["Last page unknown."]) end
end

local function OpenReading(context, originKey, id, bounds, child)
    local selected = id
    local function Read()
        local viewer, outing = context()
        if not viewer then return end
        if bounds.noteID then
            local note = FindNote(context, bounds.noteID)
            if not (note and note.sourceID == id) then return end
            return Store.Read(viewer, selected, note.at, note.id), viewer, outing
        end
        if bounds.outing then
            if not outing then return end
            return Store.Read(viewer, selected, outing.to - 1), viewer, outing
        end
        return Store.Read(viewer, selected), viewer, outing
    end
    local function Resolve()
        local reading, viewer = Read()
        if not reading then return end
        local source, rows = reading.selected, {}
        local function Text(key, words, section)
            rows[#rows + 1] = { key = key, words = words, section = section, readOnly = true }
        end
        local function Link(key, words, action)
            rows[#rows + 1] = { key = key, words = words, tool = true, action = action }
        end
        local function Turn(key, sibling, words)
            if not sibling then return end
            Link(key, words, function()
                selected = sibling.id
                History.Refresh()
                local view = History.View()
                if view then view.rows:SetPosition(0) end
            end)
        end
        local before, after
        for i, fragment in ipairs(reading.fragments) do
            if fragment.id == source.id then before, after = reading.fragments[i - 1], reading.fragments[i + 1]; break end
        end

        Text("source-text", source.text, Dateline(source))
        if source.creator then Text("source-author", Fmt(L["Written by %s"], source.creator)) end
        if source.choice then Text("source-choice", source.choice, L["Selected reply"]) end
        if source.page then Gaps(reading, Text) end
        Turn("source-previous", before, before and (source.page and Fmt(L["Read page %d"], before.page) or L["Earlier saved line"]))
        Turn("source-next", after, after and (source.page and Fmt(L["Read page %d"], after.page) or L["Next saved line"]))

        local copyLabel = source.page and L["Copy this page"] or L["Copy this line"]
        Link("source-copy", copyLabel, function()
            History.Copy(copyLabel, function(data) return data.sourceText end)
        end)
        if bounds.attach then
            Link("source-note-write", L["Write a note with this source"], function()
                return OpenEditor(context, source.id, nil, "source-note-write", true)
            end)
        end
        if bounds.archive and not ns.dbReadOnly then
            local prompt = source.page
                and L["Delete this document and remove its links from your notes? This cannot be undone."]
                or L["Delete this conversation and remove its links from your notes? This cannot be undone."]
            Link("source-remove", source.page and L["Delete this document"] or L["Delete this conversation"], function()
                ns.UI.Dialog.Confirm(prompt, function()
                    local current = Read()
                    if current and current.selected.id == source.id then Store.DeleteSource(viewer, source.id) end
                end)
            end)
        end
        local rubric = Fmt(L["%1$s, %2$s"], source.page and L["Document"] or L["Testimony"], FragmentLabel(source, reading.ending))
        return { sourceView = true, name = Title(source), rubric = rubric, rows = rows, sourceText = source.text }
    end
    if child then return History.OpenChild(originKey, Resolve) end
    return OpenOrigin(Resolve, originKey, "left")
end

local function Collection(page, outing, attach)
    local context = Origin(page, outing)
    local key = not outing and "archive-sources" or attach and "outing-source-note" or "outing-sources"
    local bounds = { archive = not outing, outing = outing and not attach, attach = attach }
    local search = { query = "" }
    function search.change(text)
        search.query = text
        History.RefreshSources()
        local view = History.View()
        if view then view.rows:SetPosition(0) end
    end
    local function Resolve()
        local viewer, current = context()
        if not viewer then return end
        local fragments = bounds.outing and Store.ForOuting(viewer, current) or Store.Search(viewer, search.query)
        local seen, rows = {}, {}
        for _, fragment in ipairs(fragments) do
            if not seen[fragment.group] then
                seen[fragment.group] = true
                local id, rowKey = fragment.id, "source:" .. fragment.group
                rows[#rows + 1] = { key = rowKey, words = Title(fragment), section = Dateline(fragment), tool = true,
                    action = function()
                        local exact = id
                        if not search.query:find("%S") then
                            local reading = Store.Read(viewer, id, bounds.outing and current.to - 1 or nil)
                            exact = reading and reading.fragments[1].id or id
                        end
                        return OpenReading(context, rowKey, exact, bounds, true)
                    end }
            end
        end
        if #rows == 0 then rows[1] = { key = "source-empty", readOnly = true,
            words = search.query:find("%S") and L["No documents or conversations match."]
                or L["No documents or conversations recorded yet."] } end
        local name = attach and L["Choose a source for your note"]
            or outing and L["Sources from this outing"] or L["Documents and conversations"]
        return { sourceView = true, name = name, rubric = "", rows = rows, search = not bounds.outing and search or nil }
    end
    return OpenOrigin(Resolve, key, outing and "left" or "archiveFooter")
end

function Sources.OpenArchive(page) return Collection(page) end

function Sources.OutingItems(page, entry)
    local viewer, outing = Viewer(page), Outing(page, entry)
    if viewer ~= ns.ownGUID or not outing then return {} end
    local rows, context = {}, Origin(page, outing)
    local function Add(key, text, action, authored)
        rows[#rows + 1] = { key = key, text = text, action = action, authored = authored }
    end
    local trail = page.outingTrail
    local recall = trail and trail[#trail] and trail[#trail].placeSource
    if recall and recall.ref == outing.ref and recall.day == entry.day and recall.owner == viewer
        and recall.book == ns.db and recall.generation == ns.wipeGeneration
        and ns.DiaryRecall.ReadPlaceWorkSource then
        local title, change = ns.DiaryRecall.ReadPlaceWorkSource(ns.Journey.For(viewer), recall.work)
        if title then
            Add("recall-quest-source", Fmt(L["I marked “%1$s” at %2$d/%3$d in my log for “%4$s”, up from %5$d/%3$d."],
                change.key, change.to, change.need, title, change.from))
        end
    end
    if #Store.ForOuting(viewer, outing) > 0 then
        Add("outing-sources", L["Sources from this outing"], function() return Collection(page, outing) end)
    end
    for _, note in ipairs(Store.NotesForOuting(viewer, outing)) do
        local source = note.sourceID and Store.Read(viewer, note.sourceID, note.at, note.id)
        local stamp = Fmt(L["Note dated %s"], Format.ShortDate(note.at, true))
        if note.editedAt then
            stamp = Fmt(L["%1$s, %2$s"], stamp, Fmt(L["Edited %s"], Format.ShortDate(note.editedAt, true)))
        end
        Add("source-note:" .. note.id, stamp .. "\n" .. note.text, nil, true)
        if source then
            local key = "source-note-link:" .. note.id
            Add(key, Fmt(L["Read the attached source (%s)"], Title(source.selected)), function()
                return OpenReading(context, key, note.sourceID, { noteID = note.id })
            end)
        end
        if not ns.dbReadOnly then
            local key = "source-note-edit:" .. note.id
            Add(key, L["Edit note"], function() return OpenEditor(context, note.sourceID, note.id, key) end)
        end
    end
    if outing.ref and not ns.dbReadOnly then
        Add("outing-source-note", L["Write a note with a source"], function() return Collection(page, outing, true) end)
    end
    return rows
end

ns.On("SD_READING_SOURCES_CHANGED", function()
    History.RefreshSources()
    if UI.JournalShowing("journey") then UI.RefreshJourneyPage(false) end
end)
