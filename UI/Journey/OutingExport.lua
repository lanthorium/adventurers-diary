-- A selective export is assembled from typed facts. A sealed paragraph, a
-- custom card title or a formatted link can mix every privacy choice in one
-- string, so those strings belong to ordinary Copy, never to this projection.
local _, ns = ...
local Diary, L, Format = ns.UI.YourDiary, ns.L, ns.UI.Format
local Export = {}
Diary.OutingExport = Export

local function Selected(page)
    if page ~= Diary.page or not page.ctx or ns.dbReadOnly or page.mode == "full"
        or page.ctx.me ~= ns.ownGUID or not page.days or page.days.owner ~= ns.ownGUID
        or page.days.book ~= ns.db or page.days.wipeGeneration ~= ns.wipeGeneration then return end
    local entry = page.recap and page.recap.entries[page.open]
    local outing = entry and entry.kind == "day" and entry.outings[page.piece]
    if outing and outing.ref and page.pieceOf == entry then return outing, entry end
end

function Export.Capture(page, entry)
    local outing, selected = Selected(page)
    if not outing or entry ~= selected then return end
    return { page = page, owner = ns.ownGUID, book = ns.db, graph = ns.history, generation = ns.wipeGeneration,
        ref = outing.ref, from = outing.from, day = entry.day, stage = entry.stageAt, mode = page.mode,
        history = page.history, shared = ns.diaryShared }
end

function Export.Current(token)
    if not token or token.owner ~= ns.ownGUID or token.book ~= ns.db or token.graph ~= ns.history
        or token.generation ~= ns.wipeGeneration or token.shared ~= ns.diaryShared then return end
    local page = token.page
    local outing, entry = Selected(page)
    if outing and token.ref == outing.ref and token.from == outing.from and token.day == entry.day
        and token.stage == entry.stageAt and token.mode == page.mode and token.history == page.history then
        return outing, entry
    end
end

local function AddOnce(list, seen, text)
    if text and text ~= "" and not seen[text] then
        seen[text] = true
        list[#list + 1] = text
    end
end

-- Only domain labels and a few typed outcomes are used. Player-written
-- names of cards, quest titles, chat, source IDs and paths are never labels.
local function Detail(row, activity, choices)
    if row.domain == "interactions" and row.kind == "trade" then return L["Trade"] end
    if row.domain == "questEpisodes" then
        local rec = row.record
        if choices.names and choices.locations and not rec.custom and type(rec.title) == "string" then
            local label = Diary.PlainOutingText(rec.title)
            if row.kind == "accepted" then return ns.Fmt(L["I took on “%s”."], label) end
            if row.kind == "objectivesMet" then return ns.Fmt(L["I finished the objectives for “%s”."], label) end
            if row.kind == "turnedIn" then return ns.Fmt(L["I turned in “%s”."], label) end
        end
        if row.kind == "accepted" then return L["Quest accepted"] end
        if row.kind == "objectivesMet" then return L["Quest objectives completed"] end
        if row.kind == "turnedIn" then return L["Quest turned in"] end
    end
    if row.domain == "route" and row.kind == "stop" then return L["Stop"] end
    return activity
end

local OMIT = { dayMemories = true, outingMemories = true, itemNotes = true, custom = true,
    chapterEvidence = true, gearHistory = true }

local function Section(lines, label, rows)
    if #rows > 0 then lines[#lines + 1] = label .. "\n" .. table.concat(rows, "\n") end
end

function Export.Render(token, choices)
    local outing, entry = Export.Current(token)
    if not outing then return end
    local page = token.page
    -- Require the reader's index to reflect the same sources we query.
    -- A pending rebuild may have split or removed this chapter.
    if page.readVersion ~= ns.dataVersion or page.roadVersion ~= ns.Journey.version then return end
    local piece = entry.pieces and entry.pieces[page.piece]
    if not piece then return end
    local from, to = piece.from, math.min(piece.to, page.ctx.now + 1)
    if from >= to then return end
    choices = choices or {}
    local first = Format.ShortDate(from, true)
    if choices.times then first = ns.Fmt(L["%1$s, %2$s"], first, Format.Clock(from)) end
    local last = ns.DayStart(from) ~= ns.DayStart(to - 1) and Format.ShortDate(to - 1, true)
    local lines = { last and ns.Fmt(L["From %1$s to %2$s##days"], first, last) or first }
    local activities, people, places, details, notes = {}, {}, {}, {}, {}
    local seenActivity, seenPerson, seenPlace = {}, {}, {}
    local events, nativeTurnIns = {}, {}
    local function AddEvent(at, label)
        events[#events + 1] = { at = at, label = label, order = #events + 1 }
    end
    local function AddPerson(id)
        local name = ns.Characters.FullName(id)
        if name then AddOnce(people, seenPerson, Diary.PlainOutingText(name)) end
    end
    local function InOuting(at)
        if not at or at < from or at >= to then return false end
        local day, index = ns.JourneyDays.OutingAt(page.days, at)
        return day and day.outings[index] == outing
    end
    local function Members(row)
        if not choices.names or row.hidden or row.owner ~= token.owner then return end
        for _, subject in ipairs(row.subjects) do
            if subject.kind == "person" and (InOuting(subject.at) or InOuting(subject.to)) then
                AddPerson(subject.id)
            end
        end
    end
    local function Endpoint(row, at, mapID, label)
        if row.owner ~= token.owner or row.hidden or not InOuting(at) then return end
        AddOnce(activities, seenActivity, L["Travel"])
        if choices.details then AddEvent(at, label) end
        if choices.locations and mapID then
            local place = ns.MapName(mapID)
            if place then AddOnce(places, seenPlace, Diary.PlainOutingText(place)) end
        end
    end
    local function Collect(row, at)
        if row.owner ~= token.owner or row.hidden or OMIT[row.domain] then return end
        local rec = row.visible or row.record
        if row.domain == "notes" or row.domain == "encounterNotes" then
            if choices.notes then notes[#notes + 1] = rec.note or rec.text end
            return
        end
        local activity = Diary.SubjectHistory.ActivityLabel(row.domain)
        if not activity then return end
        AddOnce(activities, seenActivity, activity)
        if row.domain == "questEpisodes" and row.kind == "turnedIn" and rec.questID then
            nativeTurnIns[rec.questID] = row.at
        end
        if choices.details then
            AddEvent(at, Detail(row, activity, choices))
        end
        if rec.custom or rec.customOf or rec.inserted then return end
        if choices.locations then
            local name = rec.subZone
            if not name or name == "" then
                name = rec.mapID and ns.MapName(rec.mapID) or rec.zone
            end
            if type(name) == "string" then AddOnce(places, seenPlace, Diary.PlainOutingText(name)) end
        end
        if choices.names then
            for _, subject in ipairs(row.subjects) do
                -- Membership lists can cover an entire visit or match. Only
                -- a directly dated association identifies someone here.
                if subject.kind == "person" and row.domain ~= "matches" and row.domain ~= "visits"
                    and row.domain ~= "sessions" then
                    AddPerson(subject.id)
                end
            end
        end
    end
    -- A chapter can contain disjoint ranges interleaved with another outing.
    -- Test point observations against their owning range. For travel we may
    -- also include the portion of a segment inside that range.
    local ranges = outing.ranges or { outing }
    -- Include an arrival exactly on the lower bound of this outing. The
    -- history query normally excludes intervals that end at that boundary.
    local options = { from = from - 1, to = to, checkpoint = false }
    local index, expires = 1, nil
    repeat
        local result = ns.History.Query(token.owner, options)
        if result.status ~= "complete" and result.status ~= "pending" then return end
        expires = result.expires
        for _, row in ipairs(result.rows) do
            if row.domain == "visits" or row.domain == "sessions" then Members(row) end
            while ranges[index] and ranges[index].to <= row.at do index = index + 1 end
            local range = ranges[index]
            if row.domain == "route" and (row.kind == "flight" or row.kind == "boat") then
                local flight = row.kind == "flight"
                Endpoint(row, row.at, row.record.mapID1, flight and L["Flight departure"] or L["Boat departure"])
                Endpoint(row, row.to, row.record.mapID2, flight and L["Flight arrival"] or L["Boat arrival"])
            elseif range then
                local at = math.max(from, range.from, row.at)
                if at < math.min(to, range.to) and (at == row.at or row.domain == "route"
                    and row.kind == "stop" and row.to and row.to > at) then
                    Collect(row, at)
                end
            end
        end
        options.cursor = result.cursor
    until not options.cursor

    -- Older pages may consist entirely of dated quest, place or library
    -- observations. Read their owner again: a cached chapter can survive a
    -- change of setting, a correction, or the loss of the companion journal.
    if outing.chronicle and #outing.chronicle > 0 then
        local expected = {}
        for _, fact in ipairs(outing.chronicle) do expected[fact.id] = fact.t end
        local history = ns.ChronicleBridge.History(token.owner)
        for _, fact in ipairs(history and history.dated or {}) do
            if expected[fact.id] == fact.t and InOuting(fact.t) then
                local label, activity
                if fact.kind == "quest" and fact.state == "turnedIn" and nativeTurnIns[fact.questID] ~= fact.t then
                    activity = L["Quests"]
                    label = choices.names and choices.locations and fact.title
                        and ns.Fmt(L["I turned in “%s”."], Diary.PlainOutingText(fact.title)) or L["Quest turned in"]
                elseif fact.kind == "place" then
                    activity, label = L["Travel"], L["Place visited"]
                elseif fact.kind == "book" or fact.kind == "tale" then
                    activity = L["Reading"]
                    label = fact.kind == "book" and L["Book recorded"] or L["Tale recorded"]
                end
                if activity then
                    AddOnce(activities, seenActivity, activity)
                    if choices.details then AddEvent(fact.t, label) end
                    local place = choices.locations and (fact.subZone or fact.zone)
                    if place then AddOnce(places, seenPlace, Diary.PlainOutingText(place)) end
                end
            end
        end
    end

    table.sort(events, function(a, b)
        if a.at ~= b.at then return a.at < b.at end
        return a.order < b.order
    end)
    for _, event in ipairs(events) do
        local stamp = choices.times and Format.Clock(event.at)
        if stamp and ns.DayStart(event.at) ~= ns.DayStart(from) then
            stamp = ns.Fmt(L["%1$s, %2$s"], Format.ShortDate(event.at, true), stamp)
        end
        details[#details + 1] = stamp and ns.Fmt(L["%1$s, %2$s"], stamp, event.label) or event.label
    end

    -- Day and place notes can be shared by several outings. Only the
    -- attachments belonging to this chapter (and this slice) are eligible.
    if choices.notes then
        for _, attachment in ipairs(ns.JournalMemories.OutingAttachments(token.owner, entry, page.piece)) do
            if attachment.memory and attachment.ref >= from and attachment.ref < to then
                notes[#notes + 1] = attachment.memory.note
            end
        end
    end
    if #activities > 0 then lines[#lines + 1] = Format.List(activities) end
    if #activities == 0 and #notes == 0 and #people == 0 then
        lines[#lines + 1] = L["No activities are available to export with these choices."]
    end
    Section(lines, L["Details"], details)
    table.sort(people)
    Section(lines, L["People"], people)
    Section(lines, L["Places"], places)
    Section(lines, L["My notes"], notes)
    return table.concat(lines, "\n\n"), expires
end
