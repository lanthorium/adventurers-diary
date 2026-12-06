-- ForeverChronicle's playback library does not expose its character journal.
-- v4 uses the version-1 account table and a separate, active-character
-- SavedVariables table. Read those shapes without acquiring or changing
-- any of the other addon's records. A different schema needs an adapter.
local _, ns = ...
local Bridge = {}
ns.ChronicleBridge = Bridge

local function PlainCall(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, value = pcall(fn, ...)
    if ok then return ns.Plain(value) end
end

local function Sources()
    if not (C_AddOns and PlainCall(C_AddOns.IsAddOnLoaded, "ForeverChronicle") == true) then return end
    local libStub = rawget(_G, "LibStub")
    if type(libStub) ~= "table" then return end
    local api = PlainCall(libStub.GetLibrary, libStub, "Chronicle-1.0", true)
    local account, character = rawget(_G, "ChronicleDB"), rawget(_G, "ChronicleCharDB")
    if type(api) ~= "table" or api.apiVersion ~= 4 or type(api.ChapterOf) ~= "function"
        or type(account) ~= "table" or account.version ~= 1 or type(account.quests) ~= "table"
        or type(character) ~= "table" or type(character.journal) ~= "table" or type(character.done) ~= "table" then
        return
    end
    return account, character, api
end

-- A local backfill belongs to the selected diary and to its recorded owner.
local function Archive(owner)
    local archives = ns.db and ns.db.chronicleArchive
    local archive = type(archives) == "table" and archives[owner]
    if type(archive) == "table" and archive.version == 1 and type(archive.journal) == "table" then return archive end
end

function Bridge.Available()
    return Sources() ~= nil or Archive(ns.ownGUID) ~= nil
end

local function Enabled(owner)
    return owner and owner == ns.ownGUID and ns.db and not ns.dbReadOnly
        and ns.Setting("useChronicle") == true and ns.Setting("keepRoute") == true
end

local function Text(value, limit)
    value = ns.Plain(value)
    if type(value) == "string" and #value <= limit then return ns.Diary.Clean(value, limit) end
end

local function PositiveInteger(value)
    value = ns.Plain(value)
    if type(value) == "number" and value > 0 and value < math.huge and value % 1 == 0 then return value end
end

local function Since()
    return PositiveInteger(ns.db.meta and ns.db.meta.chronicleAfter)
end

-- Work only with dated, character-owned evidence. A quest requirement
-- constrains its hand-in and what follows; an observed level constrains
-- both sides of its timestamp. Nothing here creates a route or level-up.
function Bridge.LevelEvidence(owner, history, now)
    if not Enabled(owner) or not history or #history.dated == 0 then return end
    local archive, route = Archive(owner), ns.Journey.For(owner)
    local cap, since = ns.Journey.MaxLevel(), Since()
    local first = route and PositiveInteger(route.startedAt)
    local points, byTime, requirements, dated = {}, {}, {}, {}
    local function Point(at)
        local point = byTime[at]
        if not point then
            point = { at = at }
            byTime[at] = point
            points[#points + 1] = point
        end
        return point
    end
    local function Observation(at, level)
        local point = Point(at)
        if point.level and point.level ~= level then return false end
        point.level = level
        return true
    end
    -- A v1 backfill can supply levelObservations as { t, level } points.
    -- The older shape leaves this field absent and is still readable.
    local observations = archive and ns.Plain(archive.levelObservations)
    for _, row in ipairs(type(observations) == "table" and observations or {}) do
        if type(row) == "table" then
            local at, level = PositiveInteger(row.t), PositiveInteger(row.level)
            if at and at <= now and (not since or at > since) and (not first or at <= first)
                and level and level <= cap and not Observation(at, level) then return end
        end
    end
    local initial = first and PositiveInteger(route.startLevel)
    local observedAt
    if initial and initial > 1 and initial <= cap and first <= now and (not since or first > since) then
        observedAt = first
    elseif first then
        -- Old routes used 1 when the real login level was unreadable.
        -- Prefer the first dated native level-up to that ambiguous default.
        for rawLevel, pin in pairs(route.levels or {}) do
            local level = PositiveInteger(rawLevel)
            local at = type(pin) == "table" and PositiveInteger(pin.at)
            if level and level <= cap and at and at >= first and at <= now and (not since or at > since)
                and (not observedAt or at < observedAt or at == observedAt and level < initial) then
                observedAt, initial = at, level
            end
        end
    end
    if observedAt and not Observation(observedAt, initial) then return end
    for _, fact in ipairs(history.dated) do
        if fact.t > now or (first and fact.t >= first) then break end
        dated[#dated + 1] = fact.t
        if fact.kind == "quest" and fact.state == "turnedIn" then
            local minimum = requirements[fact.questID]
            if minimum == nil then
                minimum = PositiveInteger(ns.QuestieBridge.QuestRequiredLevel(fact.questID))
                requirements[fact.questID] = minimum or false
            end
            if minimum and minimum > 1 and minimum <= cap then
                local point = Point(fact.t)
                point.minimum = math.max(point.minimum or 1, minimum)
            end
        end
    end
    if #dated == 0 or #points == 0 then return end
    table.sort(points, function(a, b) return a.at < b.at end)
    local low, source = 1, nil
    for _, point in ipairs(points) do
        if point.minimum and point.minimum > low then low, source = point.minimum, "quest" end
        -- Conflicting evidence cannot justify reconstructing this archive.
        if point.level then
            if point.level < low then return end
            low, source = point.level, "level"
        end
        point.low, point.source = low, source
    end
    local high
    for i = #points, 1, -1 do
        local point = points[i]
        high = point.level or high
        point.high = high
    end
    return { points = points, dated = dated, first = first, cap = cap }
end

local function LowerBound(rows, at, timeOf)
    local lo, hi = 1, #rows + 1
    while lo < hi do
        local mid = math.floor((lo + hi) / 2)
        if timeOf(rows[mid]) < at then lo = mid + 1 else hi = mid end
    end
    return lo
end

local function Timestamp(point) return point.at end
local function Identity(value) return value end

function Bridge.ReconstructedLevels(evidence, from, to)
    if not evidence or from >= to or (evidence.first and to > evidence.first) then return end
    local dated, points = evidence.dated, evidence.points
    local fact = dated[LowerBound(dated, from, Identity)]
    if not fact or fact >= to then return end
    -- Bound the whole reading. In particular a later quest cannot raise the
    -- earlier part's floor, even when both moments share the same date.
    local before = points[LowerBound(points, from + 1, Timestamp) - 1]
    local after = points[LowerBound(points, to - 1, Timestamp)]
    local low, high = before and before.low or 1, after and after.high
    if high == evidence.cap then high = nil end
    if low == 1 and not high then return end
    local observed = high ~= nil or before and before.source == "level"
    if low == evidence.cap then high = low end
    return { low = low, high = high, lowerOnly = not high, upperOnly = low == 1 and high ~= 1,
        quest = before and before.source == "quest", level = observed }
end

-- Estimates are private, dated annotations on an archive. The route and its
-- level-up records continue to carry only observations.
function Bridge.EstimateSpans(owner, from, to)
    if not Enabled(owner) then return end
    local archive = Archive(owner)
    if not archive or type(archive.levelEstimates) ~= "table" then return end
    local route = ns.Journey.For(owner)
    local first = route and PositiveInteger(route.startedAt)
    local cap = route and PositiveInteger(route.startLevel) or ns.Journey.MaxLevel()
    if first and to > first then return end
    local since = Since()
    local spans = {}
    for _, span in ipairs(archive.levelEstimates) do
        if type(span) == "table" then
            local start, finish = PositiveInteger(span.from), PositiveInteger(span.to)
            local floor, ceiling = PositiveInteger(span.low), PositiveInteger(span.high)
            if start and finish and start < finish and start < to and finish > from
                and (not since or start > since) and floor and ceiling and floor <= ceiling and ceiling <= cap then
                spans[#spans + 1] = { from = start, to = finish, low = floor, high = ceiling }
            end
        end
    end
    return spans
end

function Bridge.EstimatedLevels(owner, from, to)
    local low, high
    for _, span in ipairs(Bridge.EstimateSpans(owner, from, to) or {}) do
        low = math.min(low or span.low, span.low)
        high = math.max(high or span.high, span.high)
    end
    return low, high
end

local function QuestRow(account, id)
    local row = ns.Plain(account.quests[id])
    if type(row) == "table" and row.id == id then return row end
end

local function NPC(value)
    value = ns.Plain(value)
    if type(value) == "table" then return Text(value.name, 120) end
end

local function OwnDialogue(q, name)
    if not (name and q and not q.fromParty and not q.fromLog and Text(q.detail, 4096)
        and type(q.by) == "table" and type(q.by.detail) == "table") then return false end
    return q.by.detail.name == name
end

local function Title(row, id)
    return row and Text(row.title, 180)
        or Text(C_QuestLog and PlainCall(C_QuestLog.GetTitleForQuestID, id), 180)
end

local function DateAfter(value, since)
    local at = PositiveInteger(value)
    return at and (not since or at > since) and at or nil
end

local function ContextTitle(value, kind)
    local key = Text(value, 240)
    -- Keep numbered playback keys distinct even when they share a place label.
    if key and kind == "tale" then return Text((key:gsub(":%d+$", "")), 240), key end
    return key, key
end

local function HasDatedContext(rows, since, kind)
    if type(rows) ~= "table" then return false end
    for label, stamp in pairs(rows) do
        if DateAfter(stamp, since) then
            label = ContextTitle(label, kind)
            if label and (kind ~= "place" or label:match("^area:[^:]+:.+$")) then return true end
        end
    end
    return false
end

function Bridge.Quest(owner, id)
    if not Enabled(owner) then return end
    local account, character, api = Sources()
    id = PositiveInteger(id)
    if not account or not id then return end
    local q = QuestRow(account, id)
    local since = Since()
    if q and since and (PositiveInteger(q.seen) or 0) <= since then q = nil end
    local name = Text(PlainCall(UnitName, "player"), 120)
    local context = {
        title = Title(q, id),
        giver = q and NPC(q.giver),
        recipient = q and NPC(q.ender),
        objective = q and Text(q.objectives, 384),
        partyDialogue = q and type(q.fromParty) == "string" or nil,
        -- Who most recently supplied the text is independent of when the
        -- account first created the row.
        dialogue = OwnDialogue(q, name) or nil,
    }
    if character.done[id] == true or (type(character.active) == "table" and PositiveInteger(character.active[id])) then
        local ok, title, step, total, _, chapterID = pcall(api.ChapterOf, api, id)
        if ok then
            step, total = PositiveInteger(step), PositiveInteger(total)
            if step and total and step <= total then
                context.chapterID, context.chapterTitle = Text(chapterID, 160), Text(title, 180)
                context.step, context.total = step, total
            end
        end
    end
    if next(context) then return context end
end

local function AppendHistory(history, since, source, kind)
    if type(source) ~= "table" then return end
    for rawTitle, rawTime in pairs(source) do
        local at = DateAfter(rawTime, since)
        local title, key = ContextTitle(rawTitle, kind)
        if title and at then
            if kind == "place" then
                local zone, subZone = title:match("^area:([^:]+):(.+)$")
                if zone and subZone then
                    history[#history + 1] = {
                        kind = kind, id = "chronicle:" .. title, t = at, zone = zone, subZone = subZone, title = subZone,
                    }
                end
            else
                history[#history + 1] = { kind = kind, id = "chronicle:" .. kind .. ":" .. key, t = at, title = title }
            end
        end
    end
end

local function ArchivedQuest(saved, since)
    if type(saved) ~= "table" then return end
    local id, at, title = PositiveInteger(saved.id), DateAfter(saved.t, since), Text(saved.title, 180)
    if id and at and title then return id, at, title end
end

local function HasContext(source, since)
    return HasDatedContext(source.areaSeen, since, "place")
        or HasDatedContext(source.library, since, "book") or HasDatedContext(source.tales, since, "tale")
end

-- The dated reader needs at least one fillable day. A reset or an
-- undated-only journal must not displace its usual empty state.
function Bridge.HasHistory(owner)
    if not Enabled(owner) then return false end
    local account, character = Sources()
    local archive, since = Archive(owner), Since()
    if character then
        for _, row in ipairs(character.journal) do
            if type(row) == "table" and DateAfter(row.t, since) then
                local id = PositiveInteger(row.id)
                if id and character.done[id] == true and Title(QuestRow(account, id), id) then return true end
            end
        end
        if HasContext(character, since) then return true end
    end
    if not archive then return false end
    for _, row in ipairs(archive.journal) do
        if ArchivedQuest(row, since) then return true end
    end
    return HasContext(archive, since)
end

local function AppendContext(history, since, source)
    AppendHistory(history, since, source.areaSeen, "place")
    AppendHistory(history, since, source.library, "book")
    AppendHistory(history, since, source.tales, "tale")
end

local function AppendArchive(dated, since, archive, seenDated)
    local recovered = {}
    for _, row in ipairs(archive.journal) do
        local id, at, title = ArchivedQuest(row, since)
        if id then
            recovered[id] = true
            local key = "chronicle:quest:" .. id .. ":" .. at
            if not seenDated[key] then
                seenDated[key] = true
                dated[#dated + 1] = { kind = "quest", id = key, t = at, questID = id, title = title,
                    state = "turnedIn", zone = Text(row.zone, 120) }
            end
        end
    end
    local current, older = {}, {}
    for _, fact in ipairs(dated) do current[fact.id] = fact.t end
    AppendContext(older, since, archive)
    for _, fact in ipairs(older) do
        if current[fact.id] ~= fact.t then
            -- Keep the live reference stable if the place or title recurs.
            fact.id = "chronicle:archive:" .. fact.t .. ":" .. fact.id:sub(11)
            dated[#dated + 1] = fact
        end
    end
    return recovered
end

-- Return newly normalized scalar rows. AT belongs to the character's
-- turn-in, area or library/tale record, never the account's text metadata.
-- zoneSeen reflects the most recent stay and cannot date a first visit.
function Bridge.History(owner)
    if not Enabled(owner) then return end
    local account, character = Sources()
    local archive = Archive(owner)
    if not character and not archive then return end
    local dated, undated, seenDated, seenUndated = {}, {}, {}, {}
    local since = Since()
    for _, saved in ipairs(character and character.journal or {}) do
        if type(saved) == "table" then
            local id, at = PositiveInteger(saved.id), PositiveInteger(saved.t)
            if id and character.done[id] == true and (not since or at and at > since) then
                local title = Title(QuestRow(account, id), id)
                if title then
                    local key = "chronicle:quest:" .. id .. (at and ":" .. at or "")
                    local list, seen = at and dated or undated, at and seenDated or seenUndated
                    if not seen[key] and (at or saved.t == nil or saved.t == 0) then
                        seen[key] = true
                        list[#list + 1] = {
                            kind = "quest", id = key, t = at, questID = id, title = title,
                            state = at and "turnedIn" or "completed", zone = at and Text(saved.zone, 120) or nil,
                        }
                    end
                end
            end
        end
    end
    if character then AppendContext(dated, since, character) end
    if archive then
        local recovered = AppendArchive(dated, since, archive, seenDated)
        for i = #undated, 1, -1 do
            if recovered[undated[i].questID] then table.remove(undated, i) end
        end
    end
    if account and not since then
        local name = Text(PlainCall(UnitName, "player"), 120)
        for rawID in pairs(account.quests) do
            local id = PositiveInteger(rawID)
            local q = id and QuestRow(account, id)
            if OwnDialogue(q, name) then
                local title, giver, zone = Title(q, id), NPC(q.giver), Text(q.zone, 120)
                -- An account row may date from an earlier capture or from
                -- backfill. The speaker and place are context only.
                if title and giver and zone then
                    undated[#undated + 1] = {
                        kind = "dialogue", id = "chronicle:dialogue:" .. id, questID = id,
                        title = title, giver = giver, zone = zone, subZone = Text(q.subzone, 120),
                        objective = Text(q.objectives, 384),
                    }
                end
            end
        end
    end
    table.sort(undated, function(a, b) return a.id < b.id end)
    table.sort(dated, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return a.id < b.id
    end)
    return { dated = dated, undated = undated }
end
