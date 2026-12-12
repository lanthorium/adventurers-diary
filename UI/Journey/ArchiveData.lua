-- The dated chapters are the table of contents. Only the day being
-- previewed needs prepared chapters or the diary's narrative writers.
local _, ns = ...
local Diary, Format = ns.UI.YourDiary, ns.UI.Format
local Days, Memories = ns.JourneyDays, ns.JournalMemories
local Text, Style = ns.UI.JourneyText, ns.Style
local ArchiveData = {}
Diary.ArchiveData = ArchiveData

local lower = strlower or string.lower

local function SearchText(text)
    text = ns.Plain(text)
    return type(text) == "string" and lower(text:gsub("%s+", " ")) or nil
end

local function Nonempty(label)
    return type(label) == "string" and label ~= "" and label or nil
end

local function InstancePlaces(index, owner, now)
    local visits = {}
    for _, visit in ipairs(ns.Instances.For(owner)) do
        local at, name = visit.startedAt, Nonempty(visit.name)
        if visit.me == owner and name and type(at) == "number" and at <= now
            and (visit.instanceType == "party" or visit.instanceType == "raid") then
            local day = Days.DateOf(index, at)
            local places = visits[day]
            if not places then places = { names = {} }; visits[day] = places end
            places.names[name] = true
            local latest = places.latest
            if not latest or at > latest.startedAt or at == latest.startedAt and name < latest.name then
                places.latest = visit
            end
        end
    end
    return visits
end

-- A chapter can use the zone as its displayed focus while retaining a
-- more precise visit. One unambiguous named scene can illustrate that day.
local function ObservedScene(dated, mapID)
    local visit = dated.observed[mapID]
    local name, art
    for subZone in pairs(visit and visit.subZones or {}) do
        local candidate = Style.NamedChapterPlace(mapID, subZone)
        if candidate then
            if art and art ~= candidate then return end
            name, art = name or subZone, candidate
        end
    end
    return name
end

local function MainPlace(index, entry, instances, mark, mapName)
    for i = #entry.outings, 1, -1 do
        local outing = entry.outings[i]
        local mapID = outing.focusZone
        local dated = mapID and Days.ChapterDate(entry, outing)
        if dated and Days.PlaceAt(dated, mapID) then
            local zone = mapName(mapID)
            local name = Nonempty(outing.focusName) or zone
            if name then return name, mapID, name == zone and ObservedScene(dated, mapID) or nil end
        elseif instances and instances.names[outing.focusName] then
            return outing.focusName
        end
    end
    local preview = entry.preview
    local link = not preview and entry.continuations and entry.continuations[1]
    local opening = link and index.dates[link.day]
    preview = preview or (opening and opening.preview)
    if preview then
        local place = Nonempty(preview.subZone) or mapName(preview.mapID)
        if place then return place, preview.mapID end
    end
    if instances then return instances.latest.name end
    if mark then
        local place = Nonempty(mark.subZone) or mapName(mark.mapID) or Nonempty(mark.zone)
        if place then return place, mark.mapID end
    end
end

function ArchiveData.Build(index, owner, now, previous, checkpoint)
    if previous and previous.index == index and previous.owner == owner
        and previous.locale == ns.Locale.id and ArchiveData.Current(previous)
        and date("%Y-%m-%d", previous.now) == date("%Y-%m-%d", now) then return previous end
    local data = { index = index, owner = owner, now = now, dataVersion = ns.dataVersion, locale = ns.Locale.id,
        history = ns.history, roadVersion = ns.Journey.version, generation = ns.wipeGeneration,
        readingRevision = ns.PublishedBook.ViewRevision(), historyRevision = ns.History.InvalidationRevision(),
        rows = {}, byDay = {} }
    local mapNames = {}
    local function MapName(id)
        if not id then return end
        if mapNames[id] == nil then mapNames[id] = Nonempty(ns.MapName(id)) or false end
        return mapNames[id] or nil
    end
    local savedDays, markedPlaces, encounterWords = {}, {}, {}
    data.savedDates = Memories.Dates(owner)
    for _, day in ipairs(data.savedDates) do savedDays[day] = true end
    for _, note in ipairs(Memories.EncounterNotes(owner)) do
        if checkpoint then checkpoint() end
        if (note.marker or note.note) and note.at <= now then
            local day = Days.DateOf(index, note.at)
            savedDays[day], markedPlaces[day] = true, note
            if note.note then encounterWords[day] = note.note end
        end
    end
    local visits = InstancePlaces(index, owner, now)
    for i = #index.entries, 1, -1 do
        if checkpoint then checkpoint() end
        local entry = index.entries[i]
        local day = entry.day
        local clock = date("*t", day)
        local instances = visits[day]
        local place, mapID, scene = MainPlace(index, entry, instances, markedPlaces[day], MapName)
        local memoryPlaces
        if savedDays[day] then
            memoryPlaces = Memories.Places(owner, day)
            if not place and memoryPlaces[1] then
                mapID, place = memoryPlaces[1], MapName(memoryPlaces[1])
            end
        end
        local zone = MapName(mapID)
        local dungeon = instances and instances.names[place]
        local capital = not dungeon and mapID and ns.CapitalMap(mapID, place, zone) or nil
        local art, stamp
        if not dungeon and mapID then art, stamp = Style.ChapterPlaceArtwork(mapID, scene or place, capital) end
        local row = {
            entry = entry, day = day, index = i, year = clock.year, month = clock.month, dayOfMonth = clock.day,
            place = place, mapID = mapID, art = art, stamp = stamp, kind = dungeon and "dungeon" or capital and "capital" or "location",
            count = #entry.outings + #(entry.continuations or {}),
            saved = savedDays[day] == true,
            continuation = entry.continuations and entry.continuations[1], note = encounterWords[day],
        }
        local labels = {}
        local function Add(label)
            label = SearchText(label)
            if label then labels[#labels + 1] = label end
        end
        Add(place)
        Add(zone)
        Add(Format.DayLabel(day, now))
        Add(Format.DayMonth(day))
        Add(Format.ShortDate(day))
        Add(Format.ShortDate(day, true))
        Add(ns.Fmt(ns.L["%1$s %2$s %3$s##date"], Format.Day(clock.day), Format.Month(day), tostring(clock.year)))
        Add(date("%Y-%m-%d", day))
        for id in pairs(entry.observed) do Add(MapName(id)) end
        for _, id in ipairs(memoryPlaces or {}) do Add(MapName(id)) end
        for _, fact in ipairs(entry.chronicle or {}) do Add(fact.zone); Add(fact.subZone) end
        for _, outing in ipairs(entry.outings) do
            local dated = Days.ChapterDate(entry, outing)
            for id, visit in pairs(dated.observed) do
                Add(MapName(id))
                if id == outing.focusZone then Add(outing.focusName) end
                for name in pairs(visit.subZones or {}) do Add(name) end
            end
        end
        for name in pairs(instances and instances.names or {}) do Add(name) end
        row.search = table.concat(labels, "\0")
        data.rows[#data.rows + 1], data.byDay[day] = row, row
    end
    return data
end

-- Index recorded labels and authored notes once for this catalogue. Typing
-- another query only filters these postings and never reads generated prose.
local function BuildSearch(catalog)
    local index, owner = catalog.index, catalog.owner
    local postings, seen = {}, {}
    local function Add(day, label, hit)
        local search = SearchText(label)
        if not search or search == "" or not catalog.byDay[day] then return end
        hit.day, hit.search, hit.label = day, search, label
        local key = hit.key or (tostring(hit.at) .. ":" .. (hit.source or hit.person or "") .. ":" .. search)
        local keys = ns.ListFor(seen, day)
        if keys[key] then return end
        keys[key], hit.key = true, key
        local hits = ns.ListFor(postings, day)
        hits[#hits + 1] = hit
    end
    local function Visit(at, label, _record, _action, source, person)
        if type(at) ~= "number" or at > catalog.now then return end
        local entry, k = Days.OutingAt(index, at)
        if not entry then return end
        local outing = entry.outings[k]
        Add(entry.day, label, { at = at, source = source, person = person,
            outing = outing.from, outingRef = Days.OutingRef(outing) })
    end
    Memories.VisitSearchSubjects(index, owner, Visit)
    for _, note in ipairs(Memories.EncounterNotes(owner)) do
        if note.at <= catalog.now then
            local entry = Days.OutingAt(index, note.at)
            local day = entry and entry.day or Days.DateOf(index, note.at)
            Add(day, note.note, { at = note.at, authored = true, encounter = note.ref, key = "encounter:" .. note.ref })
        end
    end

    local savedDates = {}
    for _, day in ipairs(catalog.savedDates) do
        savedDates[date("%Y-%m-%d", day)] = day
        local memory = Memories.Get(owner, day)
        Add(day, memory and memory.note, { authored = true, note = 0, key = "note:day" })
        for _, mapID in ipairs(Memories.Places(owner, day)) do
            local place = Memories.Get(owner, day, mapID)
            if place then
                Add(day, place.note, { authored = true, note = mapID, key = "note:place:" .. mapID })
                Add(day, place.nextNote, { authored = true, nextNote = mapID, key = "note:next:" .. mapID })
            end
        end
        for _, outing in ipairs(Memories.Outings(owner, day)) do
            Add(day, outing.note, { at = outing.ref, authored = true, outingNote = outing.ref, outingRef = outing.entryRef,
                key = "note:outing:" .. Memories.OutingRowRef(outing.ref, outing.entryRef) })
        end
    end
    for _, item in ipairs(Memories.ItemNotes(owner)) do
        local day = savedDates[item.day]
        if day then Add(day, item.note, { authored = true, itemNote = item.ref, key = "item:" .. item.ref }) end
    end
    for _, hits in pairs(postings) do
        table.sort(hits, function(a, b)
            if a.authored ~= b.authored then return a.authored == true end
            if a.at ~= b.at then return (a.at or 0) > (b.at or 0) end
            return a.key < b.key
        end)
    end
    return postings
end

function ArchiveData.Current(catalog)
    return catalog.history == ns.history and catalog.owner == ns.ownGUID and catalog.dataVersion == ns.dataVersion
        and catalog.roadVersion == ns.Journey.version and catalog.generation == ns.wipeGeneration
        and catalog.readingRevision == ns.PublishedBook.ViewRevision()
        and catalog.historyRevision == ns.History.InvalidationRevision()
end

function ArchiveData.Filter(catalog, query, savedOnly)
    local needle = SearchText(ns.Diary.Clean(ns.Plain(query), 100))
    local postings
    if needle and not ns.dbReadOnly and ArchiveData.Current(catalog) then
        catalog.postings = catalog.postings or BuildSearch(catalog)
        postings = catalog.postings
    end
    local filtered = { rows = {}, byDay = {}, matches = {}, years = {}, months = {} }
    for _, row in ipairs(catalog.rows) do
        local hits
        if not savedOnly or row.saved then
            for _, hit in ipairs(postings and postings[row.day] or {}) do
                local start = hit.search:find(needle, 1, true)
                if start then
                    if not hits then hits = {}; filtered.matches[row.day] = hits end
                    hits[#hits + 1] = { target = hit, start = start }
                end
            end
        end
        if (not savedOnly or row.saved) and (not needle or hits or row.search:find(needle, 1, true)) then
            filtered.rows[#filtered.rows + 1], filtered.byDay[row.day] = row, row
            local months = filtered.months[row.year]
            if not months then
                months = {}
                filtered.months[row.year] = months
                filtered.years[#filtered.years + 1] = row.year
            end
            months[row.month] = (months[row.month] or 0) + 1
        end
    end
    return filtered
end

function ArchiveData.MatchLabel(match, limit)
    local hit = match.target
    local words = hit.label:gsub("%s+", " ")
    local start = match.start > limit / 2 and match.start or 1
    local excerpt = words:sub(start)
    return Text.Written((start > 1 and "…" or "") .. ns.CutBytes(excerpt, limit)
        .. (#excerpt > limit and "…" or ""))
end

function ArchiveData.MatchDestination(catalog, hit)
    if not hit.source then return end
    if hit.destination == nil then
        -- The posting's exact reference and time came from the admitted
        -- source. The diary resolves that reference against its dated index.
        hit.destination = Diary.SourceDestination(catalog.owner, hit.source, hit) or false
    end
    return hit.destination or nil
end

local function Excerpt(text, authored)
    if type(text) ~= "string" or text == "" then return end
    text = (authored and text or Diary.PlainOutingText(text)):gsub("%s+", " ")
    local clipped = ns.CutBytes(text, 240)
    if #clipped < #text then clipped = clipped:gsub("%s+%S*$", "") .. "…" end
    return Text.Written(clipped)
end

local function ChapterExcerpt(page, entry, outing, chapter, checkpoint)
    local book = Diary.BookText
    local dated = book.DateScope(entry, outing)
    local reading = book.Chapter(page, chapter, true, nil, checkpoint)
    for _, phase in ipairs(reading.phases) do
        local story = book.Passage(page, reading, phase, dated)
        if story then
            for _, line in ipairs(story.lines) do
                local excerpt = Excerpt(line)
                if excerpt then return excerpt end
            end
        end
    end
end

local function AuthoredExcerpt(catalog, row)
    local owner, day = catalog.owner, row.day
    local memory = Memories.Get(owner, day)
    if memory and memory.note then return Excerpt(memory.note, true) end
    if row.note then return Excerpt(row.note, true) end
    for _, mapID in ipairs(Memories.Places(owner, day)) do
        local place = Memories.Get(owner, day, mapID)
        if place and (place.note or place.nextNote) then return Excerpt(place.note or place.nextNote, true) end
    end
    for _, outing in ipairs(Memories.Outings(owner, day)) do
        if outing.note then return Excerpt(outing.note, true) end
    end
    for _, item in ipairs(Memories.ItemNotes(owner, day)) do
        if item.note then return Excerpt(item.note, true) end
    end
end

function ArchiveData.Details(page, catalog, row, preferredChapter, checkpoint, ctx)
    if not row then return { chapters = {}, preferred = 0 } end
    local entry = row.entry
    local preferred = (preferredChapter == 0 or entry.outings[preferredChapter]) and preferredChapter or #entry.outings
    row.details = row.details or {}
    local previous = row.details[preferred]
    local revision = ns.PublishedBook.ViewRevision()
    if previous and previous.revision == revision then return previous end
    local journey = ns.Journey.For(catalog.owner)
    local details = { place = row.place, chapters = {}, preferred = preferred, revision = revision }
    if #entry.outings > 0 then
        if checkpoint then checkpoint(true) end
        local pieces = Days.Prepare(catalog.index, entry, journey, ctx or page.ctx).pieces
        for i, piece in ipairs(pieces) do
            local outing = entry.outings[i]
            local from = Days.ChapterDate(entry, outing).from
            local heading = entry.chapterHeadings and entry.chapterHeadings[i]
            details.chapters[i] = { index = i, title = Diary.ChapterLabel(piece, true, heading), from = from,
                key = "chapter:" .. (Days.OutingRef(outing) or from) }
        end
        local i = preferred > 0 and preferred or #pieces
        if checkpoint then checkpoint(true) end
        details.excerpt = ChapterExcerpt(page, entry, entry.outings[i], pieces[i], checkpoint)
            or (not pieces[i].multiDate and Excerpt(Text.DayPassage(pieces[i], page.now, page.fights)))
    end
    for _, link in ipairs(entry.continuations or {}) do
        if checkpoint then checkpoint() end
        local origin, i = Days.OutingAt(catalog.index, link.from)
        if origin and origin.day == link.day and (not link.ref or Days.OutingRef(origin.outings[i]) == link.ref) then
            local piece = Days.Prepare(catalog.index, origin, journey, ctx or page.ctx).pieces[i]
            local heading = origin.chapterHeadings and origin.chapterHeadings[i]
            details.chapters[#details.chapters + 1] = {
                key = "continued:" .. (Days.OutingRef(origin.outings[i]) or link.from), title = Diary.ChapterLabel(piece, true, heading),
                from = link.from, continuation = link }
            if not details.continuation then
                details.continuation = link
                if #entry.outings == 0 then details.excerpt = ChapterExcerpt(page, origin, origin.outings[i], piece, checkpoint) end
            end
        end
    end
    table.sort(details.chapters, function(a, b) return a.from < b.from end)
    if not details.excerpt and row.saved then details.excerpt = AuthoredExcerpt(catalog, row) end
    row.details[preferred] = details
    return details
end
