-- Contextual links are selected from retained Diary evidence when read.
-- The only saved state is which suggestions the owner has hidden.
local _, ns = ...
local Days, Memories = ns.JourneyDays, ns.JournalMemories
local Recall = {}
ns.DiaryRecall = Recall

local LIMIT = 80

local function Owned(index, owner)
    return index and owner and owner == ns.ownGUID and index.owner == owner
        and index.book == ns.db and index.wipeGeneration == ns.wipeGeneration
end

local function Suggestions(owner)
    local store = ns.db and ns.db.meta.recallHidden
    return type(store) == "table" and store[owner] or nil
end

local function Offer(candidate, owner)
    if not candidate then return end
    local hidden = Suggestions(owner)
    if type(hidden) == "table" and hidden[candidate.key] then return end
    candidate.owner, candidate.book, candidate.generation = owner, ns.db, ns.wipeGeneration
    return candidate
end

local function Current(candidate)
    return candidate and candidate.owner == ns.ownGUID and candidate.book == ns.db
        and candidate.generation == ns.wipeGeneration
end

function Recall.Same(candidate, fresh)
    return Current(candidate) and Current(fresh) and candidate.key == fresh.key
        and candidate.ref == fresh.ref and candidate.day == fresh.day and candidate.at == fresh.at
end

function Recall.Hide(candidate)
    if not Current(candidate) or ns.dbReadOnly then return false end
    local store = ns.db.meta.recallHidden
    if type(store) ~= "table" then store = {}; ns.db.meta.recallHidden = store end
    local hidden = ns.ListFor(store, candidate.owner)
    hidden[candidate.key] = candidate.guid or true
    return true
end

function Recall.HasHidden()
    local hidden = Suggestions(ns.ownGUID)
    return type(hidden) == "table" and next(hidden) ~= nil
end

function Recall.Restore()
    if ns.dbReadOnly or not Recall.HasHidden() then return false end
    ns.db.meta.recallHidden[ns.ownGUID] = nil
    return true
end

ns.RegisterStore("hidden diary suggestions", function(guid)
    local store = ns.db.meta.recallHidden
    if type(store) ~= "table" then return end
    if not guid then ns.db.meta.recallHidden = nil; return end
    for owner, hidden in pairs(store) do
        for key, subject in pairs(hidden) do
            if subject == guid then hidden[key] = nil end
        end
        if not next(hidden) then store[owner] = nil end
    end
end)

local function Earlier(index, at, before)
    if type(at) ~= "number" or at >= before then return end
    local entry, k = Days.OutingAt(index, at)
    local outing = entry and entry.outings[k]
    if outing and Days.OutingRef(outing) then return entry, outing, k end
end

local function Better(best, candidate)
    if not best or candidate.rank > best.rank then return candidate end
    if candidate.rank < best.rank then return best end
    if candidate.day ~= best.day then return candidate.day > best.day and candidate or best end
    local at, previous = candidate.at or candidate.day, best.at or best.day
    if at ~= previous then return at > previous and candidate or best end
    return candidate.key < best.key and candidate or best
end

function Recall.Place(index, context)
    local owner, mapID, day, at = context.owner, context.mapID, context.day, context.at
    if not Owned(index, owner) or not (mapID and type(day) == "number" and type(at) == "number") then return end
    local current, currentK = Days.OutingAt(index, at)
    local currentRef = current and Days.OutingRef(current.outings[currentK])
    local mapKey = "place:" .. mapID .. ":"
    local noteDay = Memories.PreviousNextNote(owner, day, mapID)
    if noteDay and index.dates[noteDay] then
        return Offer({ kind = "place", key = mapKey .. "next:" .. noteDay, scope = "zone", reason = "nextNote",
            day = noteDay, mapID = mapID }, owner)
    end

    local best
    local memoryDay, memory = Memories.PreviousPlaceMemory(owner, day, mapID)
    if memory and index.dates[memoryDay] then
        local reason = memory.note and "placeNote" or "placeKept"
        best = { kind = "place", key = mapKey .. reason .. ":" .. memoryDay,
            day = memoryDay, reason = reason, rank = 3, scope = "zone", mapID = mapID }
    end
    local function Keep(entry, outing, observed, reason, rank, scope, attachment, work)
        local ref = Days.OutingRef(outing)
        if not ref or ref == currentRef or ref == context.excludeRef or entry.day >= day then return end
        local key = mapKey .. ref .. ":" .. entry.day .. ":" .. (attachment or reason)
        if work then key = key .. ":" .. work.source .. ":" .. work.index end
        best = Better(best, { kind = "place", key = key, day = entry.day, at = observed, ref = ref,
            reason = reason, rank = rank, scope = scope, mapID = mapID, work = work,
            subZone = scope == "landmark" and context.subZone or nil, attachment = attachment })
    end

    local journey = ns.Journey.For(owner)
    local landmarks = {}
    if context.placeID and journey then
        for _, visit in ipairs(ns.Journey.List(journey, "memorablePlaceVisits")) do
            if visit.placeID == context.placeID and ns.ZoneOf(visit.mapID) == mapID and ns.Custom.Read(visit) then
                local entry, outing = Earlier(index, visit.t, at)
                if entry and entry.day < day then
                    local prior = landmarks[outing]
                    if not prior or visit.t > prior then landmarks[outing] = visit.t end
                    Keep(entry, outing, visit.t, "visit", 2, "landmark")
                end
            end
        end
    end

    local workAt = context.visit and journey and Recall.ReadPlaceWork and Recall.ReadPlaceWork(journey)
    local dates = index.maps[mapID] or {}
    for i = #dates, math.max(1, #dates - LIMIT + 1), -1 do
        local entry = dates[i]
        if entry.day < day then
            for k, outing in ipairs(entry.outings) do
                local slice = Days.ChapterDate(entry, outing)
                local seen = Days.PlaceAt(slice, mapID)
                local landmark = landmarks[outing]
                if landmark and (landmark < slice.from or landmark >= slice.to) then landmark = nil end
                if seen then
                    for _, attached in ipairs(Memories.OutingAttachments(owner, entry, k)) do
                        local saved = attached.memory
                        if saved and (saved.note or saved.kept) then
                            local reason = saved.note and "outingNote" or "outingKept"
                            local attachment = Memories.OutingRowRef(attached.ref, attached.id)
                            Keep(entry, outing, landmark or seen, reason, landmark and 4 or 3,
                                landmark and "landmark" or "zone", attachment)
                        end
                    end
                    if workAt then
                        local work = workAt(mapID, slice.from, slice.to)
                        if work then
                            local prior, piece = Days.OutingAt(index, work.at)
                            if prior == entry and prior.outings[piece] == outing then
                                Keep(entry, outing, work.at, "unfinishedQuest", 5, "zone", nil, work)
                            end
                        end
                    end
                    local settled = Days.SettledPlaceAt(slice, mapID)
                    if settled then Keep(entry, outing, settled, "visit", 1, "zone") end
                end
            end
        end
    end
    return Offer(best, owner)
end

function Recall.Person(index, context)
    local owner, guid = context.owner, ns.SafeGUID(context.guid)
    local before = context.before or ns.Now()
    if not Owned(index, owner) or not guid or guid == owner or not ns.Diary.IsDiary(guid)
        or type(before) ~= "number" then return end
    local current, k = Days.OutingAt(index, before)
    local present = current and current.outings[k]
    local best
    local function Keep(at, reason, id)
        local entry, outing = Earlier(index, at, before)
        if not outing or outing == present or Days.ChapterDate(entry, outing).to > before then return end
        local ref = Days.OutingRef(outing)
        local key = "person:" .. guid .. ":" .. ref .. ":" .. reason .. ":" .. tostring(id or at)
        best = Better(best, { kind = "person", key = key, guid = guid, day = entry.day, at = at,
            ref = ref, reason = reason, rank = 1 })
    end

    local rows = ns.Interactions.For(guid) or {}
    local item = ns.SharedStories.PersonRecollectionItem(owner, rows, nil, ns.Instances.For(guid), { linkedOnly = true })
    for _, candidate in ipairs(ns.SharedStories.RecollectionCandidates(item, guid)) do
        local fact = candidate.fact
        local link = fact.recollectionLink
        local source = ns.History.Ref(fact.source, link.domain)
        local support = link.support and ns.History.Ref(link.support)
        if candidate.lead and source and not ns.History.IsErased(owner, source)
            and (not link.confirmedAt or link.confirmedAt < before)
            and (not link.support or (support and link.supportAt < before and not ns.History.IsErased(owner, support))) then
            local id = fact.source.id
            if not link.legacyInteractionKey then id = source .. ":" .. (link.part or fact.at) end
            Keep(fact.at, link.reason, id)
        end
    end
    if best then return Offer(best, owner) end
    for i = #rows, math.max(1, #rows - LIMIT + 1), -1 do
        local row = rows[i]
        if row.me == owner then
            if row.type == "group_join" then Keep(row.time, "grouped", row.id)
            elseif row.type == "trade" then Keep(row.time, "traded", row.id) end
        end
    end
    local sessions = ns.Sessions.For(guid)
    for i = 1, math.min(#sessions, LIMIT) do
        local session = sessions[i]
        if session.me == owner then
            -- Only directly observed spans can support the presence wording.
            local participant = session.participants[guid]
            local spans = ns.Sessions.NearStretches(session, participant, rows) or {}
            for s = #spans, math.max(1, #spans - LIMIT + 1), -1 do
                Keep(spans[s][1], "together", session.id)
            end
        end
    end
    return Offer(best, owner)
end

-- The confirmed return remembers the exact time of the last shared adventure.
-- Only an identified deed for that person and time can supply a reminder.
function Recall.Reunion(index, outing, context)
    local owner = context.me
    local readDeed = Recall.ReadReunionDeed
    local confirmed = Recall.ConfirmedReunion
    if not confirmed or not Owned(index, owner) then return end
    local best, fallback
    local function EarlierReturn(reunion, guid, current)
        return not current or reunion.time < current.at or reunion.time == current.at and guid < current.guid
    end
    for _, session in ipairs(context.sessions or {}) do
        if session.startedAt >= outing.to then break end
        if context.checkpoint then context.checkpoint() end
        if session.me == owner and session.source == "group" then
            for guid, participant in pairs(session.participants or {}) do
                local reunion = participant.reunion
                if reunion and type(reunion.time) == "number" and type(reunion.joinedAt) == "number"
                    and reunion.time < outing.to and reunion.joinedAt >= outing.from and reunion.joinedAt <= reunion.time
                    and reunion.time <= context.now
                    and EarlierReturn(reunion, guid, best) and ns.Diary.IsDiary(guid)
                    and confirmed(owner, session, guid, reunion) then
                    local date, k = Days.OutingAt(index, reunion.time)
                    if date and date.outings[k] == outing then
                        local scene = { at = reunion.time, guid = guid, session = session }
                        if EarlierReturn(reunion, guid, fallback) then fallback = scene end
                        local _, earlier = Earlier(index, reunion.priorAt, reunion.joinedAt)
                        if readDeed and earlier and earlier ~= outing then
                            local deed, source = readDeed(owner, guid, reunion, context.checkpoint)
                            if deed then
                                scene.deed, scene.priorSession = deed, source
                                best = scene
                            end
                        end
                    end
                end
            end
        end
    end
    return best or fallback
end

local ITEM_REASON = { found = true, had = true, received = true, worn = true, made = true }

function Recall.Item(index, context)
    local owner, at = context.owner, context.at
    local itemID, copy = context.itemID, Memories.ItemRef(context.itemGUID)
    if not Owned(index, owner) or type(at) ~= "number" or type(itemID) ~= "number" then return end
    local current, currentK = Days.OutingAt(index, at)
    local currentOuting = current and current.outings[currentK]
    local mapKey = "item:" .. (copy or itemID) .. ":"
    local note = copy and Memories.GetItemNote(owner, copy)
    if note and type(note.day) == "string" then
        local y, m, d = note.day:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
        local noteDay = y and (time or os.time)({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 0 })
        if noteDay and index.dates[noteDay] and noteDay < (current and current.day or ns.DayStart(at)) then
            return Offer({ kind = "item", key = mapKey .. "note:" .. noteDay, day = noteDay, itemGUID = copy,
                reason = "itemNote", scope = "copy" }, owner)
        end
    end

    local best
    for _, point in ipairs(context.checkpoints or {}) do
        local evidence = point.ref and ns.History.Resolve(owner, point.ref)
        if point.itemID == itemID and ITEM_REASON[point.reason]
            and (not point.ref or (evidence and not evidence.hidden and not evidence.test)) then
            local entry, outing = Earlier(index, point.at, at)
            if outing and outing ~= currentOuting then
                local exact = copy and copy == Memories.ItemRef(point.itemGUID)
                local ref = Days.OutingRef(outing)
                local key = mapKey .. ref .. ":" .. point.reason .. ":" .. tostring(point.key or point.at)
                best = Better(best, { kind = "item", key = key, day = entry.day, at = point.at, ref = ref,
                    reason = point.reason, rank = exact and 2 or 1, scope = exact and "copy" or "type" })
            end
        end
    end
    return Offer(best, owner)
end
