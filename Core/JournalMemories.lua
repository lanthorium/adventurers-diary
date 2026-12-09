-- The player's own day, place and outing notes, with optional keepsakes. A keepsake
-- keeps observed places, a level reached, and one activity: never a person's
-- name, a track, or the diary's old interpretation of a changing record.
local _, ns = ...
local Memories = { NOTE_BYTES = 280, PLACE_NAME_BYTES = 120 }
ns.JournalMemories = Memories

local DAY = 0
local MAPS_KEPT = 3
local LocalTime = time or os.time
local ACTIVITY = { fighting = ns.L["fighting"], questing = ns.L["questing"], resting = ns.L["resting"] }

local function DayKey(at)
    return type(at) == "number" and date("%Y-%m-%d", at) or nil
end

local function PositiveInteger(value)
    return type(value) == "number" and value > 0 and value % 1 == 0
end

local function Scope(mapID)
    if mapID == nil then return DAY end
    if PositiveInteger(mapID) then return mapID end
end

local function OutingKey(ref)
    if PositiveInteger(ref) then return ref end
end

local function EntryRef(ref)
    if type(ref) == "string" and (ref:match("^e:[1-9]%d*$")
        or (#ref <= 280 and ref:match("^chronicle:archive:%d+:%a+:.+$"))
        or (#ref <= 256 and ref:match("^chronicle:%a+:.+$"))) then return ref end
end

local function Home(me, at, create, outings, savedDay)
    me = ns.SafeGUID(me)
    local day = savedDay or DayKey(at)
    if not me or not day then return end
    local field = outings and "journalOutings" or "journalMemories"
    local book = ns.history[field]
    if book == nil and create then book = {}; ns.history[field] = book end
    if type(book) ~= "table" then return end
    local own = book[me]
    if own == nil and create then own = {}; book[me] = own end
    if type(own) ~= "table" then return end
    local row = own[day]
    if row == nil and create then row = {}; own[day] = row end
    if type(row) == "table" then return row, own, book, me, day end
end

function Memories.Get(me, at, mapID)
    local day = Home(me, at)
    local memory = day and day[Scope(mapID)]
    if type(memory) == "table" then return memory end
end

function Memories.Places(me, at)
    local out = {}
    for mapID in pairs(Home(me, at) or {}) do
        if type(mapID) == "number" and mapID ~= DAY then out[#out + 1] = mapID end
    end
    table.sort(out)
    return out
end

function Memories.OutingRef(entry, index)
    local outing = entry.outings and entry.outings[index]
    return outing and outing.from
end

-- A note retains its authored date. A relabelled outing can open the
-- same note through its durable reference, without moving or cloning it.
local outingLookup = {}
local function ByEntry(me, id)
    if not id then return end
    if outingLookup.db ~= ns.db or outingLookup.version ~= ns.dataVersion then
        outingLookup = { db = ns.db, version = ns.dataVersion, owners = {} }
    end
    me = ns.SafeGUID(me)
    if not me then return end
    local lookup = outingLookup.owners[me]
    if not lookup then
        lookup = {}
        outingLookup.owners[me] = lookup
        local store = ns.history.journalOutings
        local own = type(store) == "table" and store[me]
        for day, scopes in pairs(type(own) == "table" and own or {}) do
            if type(day) == "string" and type(scopes) == "table" then
                for key, memory in pairs(scopes) do
                    local ref = type(memory) == "table" and EntryRef(memory.entryRef)
                    if ref then
                        if lookup[ref] ~= nil then lookup[ref] = false
                        else lookup[ref] = { day = day, key = key, memory = memory } end
                    end
                end
            end
        end
    end
    return lookup[id]
end

local function OutingLocation(me, at, ref, id)
    ref, id = OutingKey(ref), EntryRef(id)
    if not ref then return end
    local match = ByEntry(me, id)
    if match == false then return end
    if match then return match.key, match.day, match.memory end
    local day = Home(me, at, false, true)
    local memory = day and day[ref]
    if id and type(memory) == "table" and memory.entryRef and memory.entryRef ~= id then
        -- A detached annotation at the same time has a different owner
        -- record. Leave it where it was written.
        return id, DayKey(at), nil
    end
    return ref, DayKey(at), type(memory) == "table" and memory or nil
end

function Memories.GetOuting(me, at, ref, id)
    local _, _, memory = OutingLocation(me, at, ref, id)
    return memory
end

function Memories.OutingAttachments(me, entry, index)
    local outing = entry.outings and entry.outings[index]
    if not outing then return {} end
    local ref, id = outing.from, outing.ref
    local memory = Memories.GetOuting(me, entry.day, ref, id)
    local attachments = {}
    if memory then attachments[1] = { ref = ref, id = id, memory = memory } end
    local function Attach(alias)
        local saved = alias ~= id and ByEntry(me, alias)
        if saved then
            local at = OutingKey(saved.key) or OutingKey(saved.memory.anchor)
            if at then attachments[#attachments + 1] = { ref = at, id = alias, memory = saved.memory } end
        end
    end
    local aliases = {}
    for serial in pairs(outing.aliases or {}) do aliases[#aliases + 1] = serial end
    table.sort(aliases)
    for _, serial in ipairs(aliases) do
        Attach(("e:%.0f"):format(serial))
    end
    for _, fact in ipairs(outing.chronicle or {}) do Attach(fact.id) end
    if #attachments == 0 then attachments[1] = { ref = ref, id = id } end
    return attachments
end

function Memories.OutingRowRef(at, id)
    return EntryRef(id) or at
end

function Memories.Outings(me, at)
    local out = {}
    for key, memory in pairs(Home(me, at, false, true) or {}) do
        local anchor = OutingKey(key) or (type(memory) == "table" and OutingKey(memory.anchor))
        if anchor and type(memory) == "table" then
            out[#out + 1] = { ref = anchor, entryRef = EntryRef(memory.entryRef), note = memory.note, writtenAt = memory.writtenAt,
                kept = type(memory.kept) == "table" and memory.kept or nil, card = memory.card == true or nil }
        end
    end
    table.sort(out, function(a, b)
        if a.ref ~= b.ref then return a.ref < b.ref end
        return (a.entryRef or "") < (b.entryRef or "")
    end)
    return out
end

function Memories.ItemRef(value)
    value = ns.Plain(value)
    if type(value) == "string" and value:match("^Item%-%w[%w%-]*$") then return value end
end

local function ItemNoteStore(me)
    local book = ns.history.journalItemNotes
    local notes = type(book) == "table" and book[ns.SafeGUID(me)]
    if type(notes) == "table" then return notes end
end

function Memories.GetItemNote(me, ref)
    local notes = ItemNoteStore(me)
    local memory = notes and notes[Memories.ItemRef(ref)]
    if type(memory) == "table" and type(memory.note) == "string" then return memory end
end

function Memories.ItemNotes(me, at)
    local key = at and DayKey(at)
    local result = {}
    for ref, memory in pairs(ItemNoteStore(me) or {}) do
        if Memories.ItemRef(ref) and type(memory) == "table" and type(memory.note) == "string"
            and (not key or memory.day == key) then
            result[#result + 1] = { ref = ref, note = memory.note, day = memory.day, writtenAt = memory.writtenAt }
        end
    end
    table.sort(result, function(a, b)
        local aTime, bTime = tonumber(a.writtenAt) or 0, tonumber(b.writtenAt) or 0
        if aTime ~= bTime then return aTime < bTime end
        return a.ref < b.ref
    end)
    return result
end

function Memories.SetItemNote(me, ref, at, text)
    me, ref, text = ns.SafeGUID(me), Memories.ItemRef(ref), ns.Plain(text)
    local day = DayKey(at)
    if not me or me ~= ns.ownGUID or not ref or not day or type(text) ~= "string" or ns.dbReadOnly then return false end
    text = ns.Diary.Clean(text, Memories.NOTE_BYTES)
    local existing = Memories.GetItemNote(me, ref)
    if (existing and existing.note) == text then return false end

    local book = ns.history.journalItemNotes
    if not book then book = {}; ns.history.journalItemNotes = book end
    if type(book) ~= "table" then return false end
    local notes = ItemNoteStore(me)
    if not notes then
        if book[me] ~= nil then return false end
        notes = {}
        book[me] = notes
    end
    notes[ref] = text and { note = text, day = existing and existing.day or day, writtenAt = ns.Now() } or nil
    if not next(notes) then book[me] = nil end
    ns.Touch()
    if ns.PublishedBook then ns.PublishedBook.InvalidateViews(me) end
    return true
end

local function EncounterNotes(me)
    local book = ns.history.journalEncounterNotes
    return book and book[ns.SafeGUID(me)]
end

function Memories.GetEncounterNote(me, ref)
    local notes = EncounterNotes(me)
    return notes and notes[ref]
end

function Memories.EncounterNotes(me, from, to)
    local result = {}
    for _, note in pairs(EncounterNotes(me) or {}) do
        if (not from or note.at >= from) and (not to or note.at < to) then
            result[#result + 1] = note
        end
    end
    table.sort(result, function(a, b)
        if a.at ~= b.at then return a.at < b.at end
        return a.ref < b.ref
    end)
    return result
end

local function PutEncounterNote(me, ref, record, erase)
    local book = ns.history.journalEncounterNotes or {}
    local notes = book[me] or {}
    local existing = notes[ref]
    notes[ref] = record
    book[me] = next(notes) and notes or nil
    ns.history.journalEncounterNotes = next(book) and book or nil
    ns.Touch()
    if ns.PublishedBook then
        local source = ns.History.Ref(existing, "encounterNotes")
        if source then
            ns.PublishedBook.InvalidateSource(me, source, erase)
        else
            ns.PublishedBook.InvalidateViews(me)
        end
    end
end

function Memories.QuestNotes(me, subject)
    local result = {}
    if type(subject) ~= "table" or subject.kind ~= "quest" or not ns.JourneyID(subject.id) then return result end
    for _, note in ipairs(Memories.EncounterNotes(me)) do
        if note.questID == subject.id and (subject.cycle == nil or note.cycle == subject.cycle) then
            result[#result + 1] = note
        end
    end
    return result
end

local function QuestNoteText(text)
    if type(text) == "string" and text:find("%S") then return ns.CutBytes(text, Memories.NOTE_BYTES) end
end

-- Quest reflections belong to the day they were written. A supplied attempt
-- identifies the subject without assigning the words to a recorded quest event.
function Memories.AddQuestNote(me, subject, title, text)
    me, title, text = ns.SafeGUID(me), ns.Plain(title), QuestNoteText(ns.Plain(text))
    if ns.dbReadOnly or not me or me ~= ns.ownGUID or not text or type(title) ~= "string" or not title:find("%S")
        or type(subject) ~= "table" or subject.kind ~= "quest" or not ns.JourneyID(subject.id)
        or (subject.cycle ~= nil and not ns.JourneyID(subject.cycle)) then return end
    local at = ns.Now()
    if not PositiveInteger(at) then return end
    local id = ns.NewJourneyID()
    if not id then return end
    local where = ns.Where()
    local ref = ("quest-note:%016.0f"):format(id)
    local note = { id = id, ref = ref, questID = subject.id, cycle = subject.cycle, title = title,
        at = at, writtenAt = at, note = text, mapID = where.mapID }
    PutEncounterNote(me, ref, note)
    return note
end

local function PlaceName(value)
    return ns.Diary.Clean(ns.Plain(value), Memories.PLACE_NAME_BYTES)
end

-- An authored mark can exist before it has words. It uses the same timed
-- reading and note editor as an encounter note, with its own permanent ID.
function Memories.MarkMoment(photo)
    local me = ns.ownGUID
    if not (me and ns.db) or ns.dbReadOnly then return end
    local journey = ns.Journey.Mine()
    if journey and journey.test then return end
    local at = ns.Now()
    if not PositiveInteger(at) then return end
    local id = ns.NewJourneyID()
    if not id then return end
    local where = ns.Where()
    local spot = ns.Journey.Spot(where, true)
    local mapID = spot.mapID or where.mapID
    local ref = ("moment:%.0f"):format(id)
    local record = { ref = ref, id = id, at = at, marker = true, photoMark = photo == true or nil,
        mapID = PositiveInteger(mapID) and mapID or nil, x = spot.x, y = spot.y,
        zone = where.zone, subZone = where.subZone }
    if journey and ns.Setting("keepRoute") then
        ns.Fire("SD_MARK_MOMENT_CONTEXT", journey, record)
        ns.Sittings.Note(journey, at)
    end
    PutEncounterNote(me, ref, record)
    return true
end

function Memories.NativePlaceName(mark)
    return PlaceName(mark.subZone) or PlaceName(mark.zone) or PlaceName(ns.MapName(mark.mapID))
end

function Memories.RenamePlace(me, mark, name)
    if ns.dbReadOnly or me ~= ns.ownGUID or not mark or not mark.marker or not mark.placeName
        or Memories.GetEncounterNote(me, mark.ref) ~= mark then return false end
    name = PlaceName(name) or Memories.NativePlaceName(mark)
    if not name or name == mark.placeName then return false end
    local record = {}
    for key, value in pairs(mark) do record[key] = value end
    record.placeName = name
    PutEncounterNote(me, mark.ref, record)
    return true
end

function Memories.RemoveMoment(me, marker)
    if ns.dbReadOnly or me ~= ns.ownGUID or not marker or not marker.marker
        or Memories.GetEncounterNote(me, marker.ref) ~= marker then return false end
    PutEncounterNote(me, marker.ref, nil, true)
    return true
end

function Memories.SetEncounterNote(me, encounter, text)
    me, text = ns.SafeGUID(me), ns.Plain(text)
    local ref = encounter and encounter.ref
    local at = encounter and encounter.at
    if ns.dbReadOnly or not me or me ~= ns.ownGUID or type(ref) ~= "string" or ref == "" or #ref > 256
        or type(at) ~= "number" or at <= 0 or at >= math.huge or type(text) ~= "string" then return false end
    local existing = Memories.GetEncounterNote(me, ref)
    if existing and existing.questID then
        text = QuestNoteText(text)
    else
        text = ns.Diary.Clean(text, Memories.NOTE_BYTES)
    end
    if (existing and existing.note) == text then return false end
    local mapID = PositiveInteger(encounter.mapID) and encounter.mapID or nil
    local marker = existing and existing.marker
    local record = (text or marker) and { ref = ref, id = existing and existing.id or ns.NewJourneyID(),
        at = existing and existing.at or at, mapID = existing and existing.mapID or mapID,
        note = text, writtenAt = text and (existing and existing.questID and existing.writtenAt or ns.Now()),
        questID = existing and existing.questID, cycle = existing and existing.cycle, title = existing and existing.title,
        death = encounter.death == true or nil, marker = marker,
        photoMark = marker and existing.photoMark, card = text and existing and existing.card,
        boss = existing and existing.boss or PlaceName(encounter.boss),
        x = marker and existing.x, y = marker and existing.y,
        subject = marker and existing.subject, zone = marker and existing.zone, subZone = marker and existing.subZone,
        placeName = marker and existing.placeName, placeID = marker and existing.placeID,
        calendarHolidays = marker and existing.calendarHolidays }
    PutEncounterNote(me, ref, record)
    return true
end

function Memories.SetEncounterCard(me, note, on)
    if ns.dbReadOnly or not me or me ~= ns.ownGUID or not (note and note.note)
        or Memories.GetEncounterNote(me, note.ref) ~= note or (not not note.card) == on then return false end
    local record = {}
    for key, value in pairs(note) do record[key] = value end
    record.card = on and true or nil
    PutEncounterNote(me, note.ref, record)
    return true
end

ns.RegisterStore("encounter notes", function(guid)
    if guid == nil then ns.history.journalEncounterNotes = nil; return end
    for _, notes in pairs(ns.history.journalEncounterNotes or {}) do
        local reassigned = {}
        for ref, note in pairs(notes) do
            if ref:find(guid, 1, true) then
                notes[ref] = nil
                note.id = note.id or ns.NewJourneyID()
                note.ref = "authored:" .. note.id
                reassigned[note.ref] = note
            end
        end
        for ref, note in pairs(reassigned) do notes[ref] = note end
    end
end)

function Memories.Dates(me)
    me = ns.SafeGUID(me)
    local dates, seen = {}, {}
    local function Add(key)
        if type(key) ~= "string" or seen[key] then return end
        local y, m, d = key:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
        if y then
            dates[#dates + 1] = LocalTime({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 0 })
            seen[key] = true
        end
    end
    for _, field in ipairs({ "journalMemories", "journalOutings" }) do
        local book = ns.history[field]
        local own = type(book) == "table" and book[me]
        for key in pairs(type(own) == "table" and own or {}) do Add(key) end
    end
    for ref, memory in pairs(ItemNoteStore(me) or {}) do
        if Memories.ItemRef(ref) and type(memory) == "table" and type(memory.note) == "string" then Add(memory.day) end
    end
    for _, kit in ipairs(ns.KitKeepsakes.List(me)) do
        Add(date("%Y-%m-%d", kit.day))
    end
    return dates
end

local function Set(me, at, key, field, value, outing)
    if not key or ns.dbReadOnly then return false end
    local day, own, book, guid, dateKey = Home(me, at, value ~= nil, outing ~= nil, outing and outing.day)
    if not day then return false end
    local memory = day[key] or {}
    if type(memory) ~= "table" then return false end
    if memory[field] == value then return false end
    memory[field] = value
    if field == "note" then
        memory.writtenAt = value and ns.Now() or nil
        if not value then memory.card = nil end
    end
    if outing then
        memory.entryRef = EntryRef(outing.id) or memory.entryRef
        if type(key) == "string" then memory.anchor = memory.anchor or outing.anchor end
        day[key] = (memory.note or memory.kept) and memory or nil
    else
        day[key] = next(memory) and memory or nil
    end
    if not next(day) then own[dateKey] = nil end
    if not next(own) then book[guid] = nil end
    ns.Touch()
    if field ~= "kept" and ns.PublishedBook then ns.PublishedBook.InvalidateViews(guid) end
    return true
end

function Memories.SetNote(me, at, mapID, text)
    text = ns.Plain(text)
    if type(text) ~= "string" then return false end
    return Set(me, at, Scope(mapID), "note", ns.Diary.Clean(text, Memories.NOTE_BYTES))
end

function Memories.SetNextNote(me, at, mapID, text)
    text = ns.Plain(text)
    if not mapID or type(text) ~= "string" then return false end
    return Set(me, at, mapID, "nextNote", ns.Diary.Clean(text, Memories.NOTE_BYTES))
end

local function PreviousPlace(me, at, mapID, nextNote)
    local key = DayKey(at)
    if not (mapID and key) then return end
    local previous, memory
    local book = ns.history.journalMemories
    for day, scopes in pairs(book and book[ns.SafeGUID(me)] or {}) do
        local place = type(scopes) == "table" and scopes[mapID]
        if type(day) == "string" and day < key and (not previous or day > previous)
            and type(place) == "table" and ((nextNote and type(place.nextNote) == "string")
                or (not nextNote and (type(place.note) == "string" or type(place.kept) == "table"))) then
            previous, memory = day, place
        end
    end
    if previous then
        local y, m, d = previous:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
        if y then return LocalTime({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 0 }), memory end
    end
end

function Memories.PreviousNextNote(me, at, mapID)
    local day, memory = PreviousPlace(me, at, mapID, true)
    return day, memory and memory.nextNote
end

function Memories.PreviousPlaceMemory(me, at, mapID)
    return PreviousPlace(me, at, mapID, false)
end

local function SetOuting(me, at, ref, id, field, value)
    local key, day = OutingLocation(me, at, ref, id)
    return Set(me, at, key, field, value, { day = day, anchor = ref, id = id })
end

function Memories.SetOutingNote(me, at, ref, text, id)
    text = ns.Plain(text)
    if type(text) ~= "string" then return false end
    return SetOuting(me, at, ref, id, "note", ns.Diary.Clean(text, Memories.NOTE_BYTES))
end

function Memories.SetMemoryCard(me, at, mapID, ref, id, note, on)
    if ns.dbReadOnly or not me or me ~= ns.ownGUID then return false end
    local memory
    if ref then memory = Memories.GetOuting(me, at, ref, id) else memory = Memories.Get(me, at, mapID) end
    if not (memory and memory.note and memory.note == note) or (memory.card == true) == on then return false end
    local value = on and true or nil
    if ref then return SetOuting(me, at, ref, id, "card", value) end
    return Set(me, at, Scope(mapID), "card", value)
end

function Memories.Snapshot(entry, mapID)
    local activity
    for _, stop in ipairs(entry.stops or {}) do
        if ACTIVITY[stop.main] and (not mapID or stop.seg.mapID == mapID) and (not activity or stop.seconds > activity.seconds) then
            activity = stop
        end
    end
    local kind = activity and activity.main or nil
    if mapID then
        if entry.observed and entry.observed[mapID] then return { maps = { mapID }, activity = kind } end
        return nil
    end
    local maps, seen = {}, {}
    for _, place in ipairs(entry.places or {}) do
        local id = place.mapID or (place.dungeon and place.dungeon.seg.mapID)
        if PositiveInteger(id) and not seen[id] then
            maps[#maps + 1], seen[id] = id, true
            if #maps >= MAPS_KEPT then break end
        end
    end
    local level = entry.reached and PositiveInteger(entry.level) and entry.level or nil
    if #maps == 0 and not level and not kind then return nil end
    return { maps = maps, level = level, activity = kind }
end

local function CurrentEntry(entry, me)
    return entry.owner == me and entry.book == ns.db and entry.wipeGeneration == ns.wipeGeneration
end

function Memories.Keep(me, entry, mapID)
    if entry.book and not CurrentEntry(entry, me) then return false end
    local existing = Memories.Get(me, entry.day, mapID)
    if existing and existing.kept then return false end
    local snapshot = Memories.Snapshot(entry, mapID)
    return snapshot and Set(me, entry.day, Scope(mapID), "kept", snapshot) or false
end

function Memories.Unkeep(me, at, mapID)
    return Set(me, at, Scope(mapID), "kept", nil)
end

function Memories.OutingSnapshot(entry, index)
    local piece = entry.pieces and entry.pieces[index]
    if not piece then return nil end
    local facts = ns.JourneyRecap.Excerpt(piece, 2)
    local snapshot = Memories.Snapshot(piece) or (facts and { maps = {} })
    if snapshot then snapshot.facts = facts end
    return snapshot
end

function Memories.KeepOuting(me, entry, index)
    if not CurrentEntry(entry, me) then return false end
    local attachments = Memories.OutingAttachments(me, entry, index)
    local target = attachments[1]
    if not target then return false end
    for _, scope in ipairs(attachments) do
        if scope.memory and scope.memory.kept then return false end
    end
    local snapshot = Memories.OutingSnapshot(entry, index)
    return snapshot and SetOuting(me, entry.day, target.ref, target.id, "kept", snapshot) or false
end

function Memories.UnkeepOuting(me, at, ref, id)
    return SetOuting(me, at, ref, id, "kept", nil)
end

-- Visit searchable labels with their owning observations. A person must
-- already be kept in the diary and present in this character's evidence.
function Memories.VisitSearchSubjects(index, me, visit, place, matches)
    if not me or (index.owner and me ~= index.owner) or (index.book and (index.book ~= ns.db
        or index.wipeGeneration ~= ns.wipeGeneration)) then return end
    local erased = ns.HistoryRevisions.LiveErasureCheck(me)
    for _, item in ipairs(index.chronicle and index.chronicle.dated or {}) do
        if not (item.id and erased(item.id)) then visit(item.t, item.title, nil, nil, item.id) end
        if place then
            visit(item.t, item.subZone)
            visit(item.t, item.zone)
        end
    end
    ns.JourneyRecap.VisitCards(ns.Journey.For(me), function(item, spec, _, at)
        if not spec or not (place or spec.searchItem or spec.searchTerms) then return end
        local ref = spec.list and ns.History.Ref(item, spec.list)
        if ref and erased(ref) then return end
        if place then place(at, item.mapID) end
        if spec.searchItem then
            local name = item.name or (item.link and item.link:match("|h%[(.-)%]|h"))
            visit(at, name, item, spec.searchItemAction, ref)
        end
        if spec.searchTerms then
            spec.searchTerms(item, function(label) visit(at, label, nil, nil, ref) end)
        end
    end)
    for guid in ns.Diary.Each() do
        local name = ns.Characters.FullName(guid)
        if name and (not matches or matches(name)) then
            for _, session in ipairs(ns.Sessions.For(guid)) do
                local person = session.me == me and session.participants[guid]
                local seen = person and ns.Sessions.NearStretches(session, person)
                if seen and seen[1] then
                    local ref = ns.History.Ref(session, "sessions")
                    if not (ref and erased(ref)) then visit(seen[1][1], name, nil, nil, nil, guid) end
                end
            end
            for _, row in ipairs(ns.Interactions.For(guid) or {}) do
                if row.me == me and ns.Rows.PastEncounter(row) then
                    local ref = ns.History.Ref(row, "interactions", guid)
                    if not (ref and erased(ref)) then visit(row.time, name, nil, nil, nil, guid) end
                end
            end
        end
    end
end

-- Search retained labels using case-insensitive literal text. Each outing
-- contributes its first matching clue. A note can also open its own date
-- when the route is gone.
function Memories.Find(index, me, query, now, marksOnly)
    local results, byDay, dayClues = {}, {}, {}
    me = ns.SafeGUID(me)
    if not me or (index.owner and index.owner ~= me)
        or (index.book and (index.book ~= ns.db or index.wipeGeneration ~= ns.wipeGeneration)) then return results end
    query = ns.Diary.Clean(ns.Plain(query), 100)
    if not query and not marksOnly then return results end
    local Format, Days = ns.UI.Format, ns.JourneyDays
    local lower = strlower or string.lower
    local needle = query and lower(query:gsub("%s+", " "))
    local function Matches(label)
        label = ns.Plain(label)
        return needle and type(label) == "string" and lower(label:gsub("%s+", " ")):find(needle, 1, true)
    end
    local function NoteClue(text)
        local note = type(text) == "string" and text:gsub("%s+", " ")
        local start = Matches(note)
        if not start then return end
        local from = note:sub(start)
        return (start > 1 and "…" or "") .. ns.CutBytes(from, 100) .. (#from > 100 and "…" or "")
    end
    local marksByDay = {}
    local marks = Memories.EncounterNotes(me)
    for i = #marks, 1, -1 do
        local mark = marks[i]
        if mark.marker and (not now or mark.at <= now) then
            local mapName = ns.MapName(mark.mapID)
            local locality = mark.subZone or mapName or mark.zone
            local place = mark.placeName or locality
            local placeContext
            if mark.placeName then
                placeContext = locality ~= place and locality or mapName or mark.zone
                if placeContext == place then placeContext = nil end
            end
            local day = Days.DateOf(index, mark.at)
            local clue = NoteClue(mark.note)
            if index.dates[day] and (not query or clue or Matches(place) or Matches(locality) or Matches(mapName) or Matches(mark.zone)
                or (mark.photoMark and Matches(ns.L["Photo mark"]))
                or Matches(mark.subject) or Matches(Format.Clock(mark.at)) or Matches(Format.DayLabel(mark.at, now))
                or Matches(Format.DayMonth(mark.at, now)) or Matches(Format.ShortDate(mark.at, true))
                or Matches(DayKey(mark.at))) then
                if not clue and mark.note then
                    local note = mark.note:gsub("%s+", " ")
                    clue = ns.CutBytes(note, 100) .. (#note > 100 and "…" or "")
                end
                local result = { day = day, at = mark.at, mark = mark.ref, clue = clue,
                    place = place, placeName = mark.placeName, placeContext = placeContext, photoMark = mark.photoMark }
                if marksOnly then
                    results[#results + 1] = result
                else
                    local sameDay = marksByDay[day] or {}
                    sameDay[#sameDay + 1] = result
                    marksByDay[day] = sameDay
                end
            end
        end
    end
    if marksOnly then return results end
    local itemClues = {}
    for _, memory in ipairs(Memories.ItemNotes(me)) do
        local clue = NoteClue(memory.note)
        if clue and type(memory.day) == "string" then
            local sameDay = itemClues[memory.day] or {}
            itemClues[memory.day] = sameDay
            sameDay[#sameDay + 1] = { itemNote = memory.ref, clue = clue }
        end
    end
    local hasItemClues = next(itemClues) ~= nil
    local function KeptClue(snapshot, clue)
        local function Check(label)
            if Matches(label) and (not clue or label < clue) then clue = label end
        end
        for _, id in ipairs(snapshot.maps or {}) do Check(ns.MapName(id)) end
        Check(ACTIVITY[snapshot.activity])
        for _, fact in ipairs(snapshot.facts or {}) do Check(fact.title) end
        return clue
    end
    local function At(day, outing, label, at)
        local found = byDay[day]
        if not found then found = {}; byDay[day] = found end
        local key = outing.ref or outing.from
        local previous = found[key]
        if not previous or (at and (not previous.at or at < previous.at))
            or (at == previous.at and label < previous.clue) then
            found[key] = { day = day, outing = outing.from, outingRef = outing.ref, at = at, clue = label }
        end
    end
    local directItems = {}
    local function OnVisit(at, label, item, itemAction)
        if type(at) ~= "number" or (now and at > now) or not Matches(label) then return end
        local entry, k = Days.OutingAt(index, at)
        if itemAction then
            local day = entry and entry.day or Days.DateOf(index, at)
            if not index.dates[day] then return end
            local outing = entry and entry.outings[k]
            local items = directItems[day] or {}
            directItems[day] = items
            items[#items + 1] = { day = day, at = at, clue = label, item = item, itemAction = itemAction,
                outing = outing and outing.from, outingRef = outing and outing.ref, itemIndex = #items + 1 }
        elseif entry then
            At(entry.day, entry.outings[k], label, at)
        else
            local day = Days.DateOf(index, at)
            if index.dates[day] and (not dayClues[day] or label < dayClues[day]) then dayClues[day] = label end
        end
    end
    local function Place(at, mapID)
        local zone = mapID and ns.ZoneOf(mapID)
        if zone then OnVisit(at, ns.MapName(zone)) end
    end
    local j = ns.Journey.For(me)
    local outingBook = ns.history.journalOutings
    local hasOutings = type(outingBook) == "table" and type(outingBook[me]) == "table"
    for _, segment in ipairs(ns.Journey.All(j)) do
        OnVisit(segment.from, segment.subZone or segment.name)
        Place(segment.from, segment.mapID or segment.mapID1)
        Place(segment.to, segment.mapID2)
        if segment.act then OnVisit(segment.from, ACTIVITY[ns.JourneyRecap.MainActivity(segment)]) end
    end
    for mapID, entries in pairs(index.maps) do
        local name = ns.MapName(mapID)
        if Matches(name) then
            for _, entry in ipairs(entries) do
                for _, outing in ipairs(entry.outings) do
                    local at = Days.PlaceAt(Days.ChapterDate(entry, outing), mapID)
                    if at then At(entry.day, outing, name, at) end
                end
            end
        end
    end

    Memories.VisitSearchSubjects(index, me, OnVisit, Place, Matches)
    for i = #index.entries, 1, -1 do
        local entry = index.entries[i]
        local day = entry.day
        for _, mark in ipairs(marksByDay[day] or {}) do results[#results + 1] = mark end
        local found = byDay[day]
        local items = directItems[day]
        if items then
            table.sort(items, function(a, b)
                if a.at ~= b.at then return a.at > b.at end
                if a.clue ~= b.clue then return a.clue < b.clue end
                return a.itemIndex < b.itemIndex
            end)
            for _, item in ipairs(items) do results[#results + 1] = item end
        end
        if found then
            for k = #entry.outings, 1, -1 do
                local outing = entry.outings[k]
                local result = found[outing.ref or outing.from]
                if result then results[#results + 1] = result end
            end
        end

        local scopes = Home(me, day)
        local dayClue = dayClues[day]
        if scopes then
            local notes = {}
            for mapID, memory in pairs(scopes) do
                if type(memory) == "table" and type(mapID) == "number" then
                    local clue = NoteClue(memory.note)
                    if clue then notes[#notes + 1] = { day = day, clue = clue, note = mapID } end
                    local nextClue = mapID > 0 and NoteClue(memory.nextNote)
                    if nextClue then notes[#notes + 1] = { day = day, clue = nextClue, nextNote = mapID } end
                    local kept = memory.kept
                    if type(kept) == "table" and not found then dayClue = KeptClue(kept, dayClue) end
                end
            end
            table.sort(notes, function(a, b)
                local aID, bID = a.note or a.nextNote, b.note or b.nextNote
                if aID ~= bID then return aID < bID end
                return a.note ~= nil and b.note == nil
            end)
            for _, note in ipairs(notes) do results[#results + 1] = note end
        end
        if hasOutings then
            for _, memory in ipairs(Memories.Outings(me, day)) do
                local note = NoteClue(memory.note)
                if note then results[#results + 1] = { day = day, clue = note, outingNote = memory.ref, outingRef = memory.entryRef } end
                local kept = memory.kept and not (found and found[memory.entryRef or memory.ref]) and KeptClue(memory.kept)
                if kept then results[#results + 1] = { day = day, clue = kept, keptOuting = memory.ref, outingRef = memory.entryRef } end
            end
        end
        if hasItemClues then
            for _, result in ipairs(itemClues[DayKey(day)] or {}) do
                result.day = day
                results[#results + 1] = result
            end
        end
        if dayClue then results[#results + 1] = { day = day, clue = dayClue } end
        if Matches(Format.DayLabel(day, now)) or Matches(Format.DayMonth(day, now))
            or Matches(Format.ShortDate(day, true)) or Matches(DayKey(day)) then
            results[#results + 1] = { day = day }
        end
    end
    return results
end
