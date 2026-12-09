-- Owner-scoped views of retained facts. The selected book's graph owns
-- both live records and knowledge revisions. Subject indexes and query
-- continuations are rebuilt in memory from that graph.
local _, ns = ...
local Journey, Revisions = ns.Journey, ns.HistoryRevisions
local Postings, Archive = ns.HistoryPostings, ns.HistoryArchive
local History = {}
ns.History = History

local DEFAULT_LIMIT, MAX_LIMIT, MAX_EXAMINED = 100, 250, 1000
local RECENT_SCOPES = 3
local core = { route = "journey", levels = "journey", marks = "journey", deathHistory = "journey",
    sessions = "diary", visits = "diary", matches = "diary", interactions = "diary",
    notes = "diary", encounterNotes = "diary", creatures = "diary", gearHistory = "diary", sightings = "diary",
    dayMemories = "diary", outingMemories = "diary", itemNotes = "diary" }
local subjectIDs = {
    person = "player", place = "number", item = "number", itemCopy = "item",
    quest = "number", profession = "word", companion = "word", creature = "either",
    instance = "number", activity = "word", recipe = "number", faction = "number",
}
local authored = { notes = true, encounterNotes = true, dayMemories = true, outingMemories = true, itemNotes = true }

local function Time(value)
    return type(value) == "number" and value >= 0 and value < math.huge and value or nil
end

local function Word(value)
    return type(value) == "string" and #value <= 256 and value ~= "" and value or nil
end

local function ID(kind, value)
    local expected = subjectIDs[kind]
    if expected == "player" then return ns.SafeGUID(value) end
    if expected == "item" then return Word(value) and value:match("^Item%-%w[%w%-]*$") and value or nil end
    if expected == "number" then return ns.JourneyID(value) end
    if expected == "either" then
        return ns.JourneyID(value) or (Word(value) and value:match("^encounter:%d+:%d+$") and value or nil)
    end
    if expected == "word" then return Word(value) end
end

local function TypedKey(kind, id, cycle, subZone)
    local suffix = ""
    if cycle then suffix = (":%.0f"):format(cycle)
    elseif subZone then suffix = ":" .. #subZone .. ":" .. subZone end
    local value = type(id) == "number" and ("%.0f"):format(id) or id
    return kind .. ":" .. type(id) .. ":" .. value .. suffix
end

local function Key(subject, plain)
    if type(subject) ~= "table" then return end
    local kind, id = subject.kind, ID(subject.kind, subject.id)
    if not id then return end
    local cycle, subZone
    if not plain then
        if kind == "quest" and subject.cycle ~= nil then
            cycle = ns.JourneyID(subject.cycle)
            if not cycle then return end
        elseif kind == "place" and subject.subZone ~= nil then
            subZone = Word(subject.subZone)
            if not subZone then return end
        end
    end
    return TypedKey(kind, id, cycle, subZone)
end

function History.SubjectKey(subject, plain)
    return Key(subject, plain)
end

local function NumberRef(prefix, value)
    if ns.JourneyID(value) then return ("%s:%.0f"):format(prefix, value) end
end

-- Existing manuscript references remain valid. Only exact persisted IDs
-- become durable source references; a display order cannot identify a fact.
function History.Ref(record, domain, counterpart)
    if type(record) ~= "table" then return end
    local id = NumberRef("r", record.diaryRecordID)
    if id then return id end
    local graph = ns.history
    if not graph then return end
    if (not domain or domain == "visits") and record.id and graph.instances and graph.instances[record.id] == record then
        return NumberRef("v", record.id)
    end
    if (not domain or domain == "matches") and record.id and graph.matches and graph.matches[record.id] == record then
        return NumberRef("m", record.id)
    end
    if (not domain or domain == "sessions") and record.id and graph.sessions and graph.sessions[record.id] == record then
        return NumberRef("s", record.id)
    end
    if (not domain or domain == "notes") and record.id and graph.notes and graph.notes[record.id] == record then
        return NumberRef("n", record.id)
    end
    if domain == "deathHistory" then return NumberRef("d", record.id) end
    if domain == "encounterNotes" then return NumberRef("en", record.id) end
    if domain == "interactions" and record.type == "trade" and type(record.context) == "table" then
        return NumberRef("trade", record.context.tradeId)
    end
    local partyKill = domain == "interactions" and ns.Rows.Get(record.type).historyPartyKill
    local context = partyKill and partyKill(record)
    if context and ns.SafeGUID(counterpart) and ns.JourneyID(context.encounter) then
        -- Witness capture emits one aid row per companion and encounter.
        -- Use an opaque key because an erasure leaves its key behind.
        return "party-kill:" .. Archive.Signature({ record.me, context.encounter, counterpart })
    end
end

function History.TradeLineRef(record, direction, slot)
    if direction ~= "given" and direction ~= "received" then return end
    local context = type(record) == "table" and type(record.context) == "table" and record.context
    local trade = context and record.type == "trade" and NumberRef("trade", context.tradeId)
    if trade and ns.JourneyID(slot) then return ("%s:%s:%.0f"):format(trade, direction, slot) end
end

function History.Domains()
    local domains = {}
    for key, source in pairs(core) do domains[#domains + 1] = { key = key, source = source, coverage = "unknown" } end
    for key in pairs(Journey.LISTS) do
        domains[#domains + 1] = { key = key, source = "journey", coverage = "unknown" }
    end
    table.sort(domains, function(a, b) return a.key < b.key end)
    return domains
end

local function Selected(owner)
    return ns.history and not ns.dbReadOnly and ns.SafeGUID(owner) or nil
end

local function Owned(source, owner)
    local rows = {}
    for _, record in pairs(source or {}) do
        if type(record) == "table" and record.me == owner then rows[#rows + 1] = record end
    end
    return rows
end

function History.ContextRecords(owner)
    local selected = Selected(owner)
    local graph = selected and ns.history
    if not graph then return { sessions = {}, visits = {}, notes = {} } end
    local function Sort(rows, field)
        table.sort(rows, function(a, b)
            local at, bt = Time(a[field]) or 0, Time(b[field]) or 0
            if at ~= bt then return at < bt end
            return (ns.JourneyID(a.id) or 0) < (ns.JourneyID(b.id) or 0)
        end)
        return rows
    end
    return { sessions = Sort(Owned(graph.sessions, owner), "startedAt"),
        visits = Sort(Owned(graph.instances, owner), "startedAt"), notes = Sort(Owned(graph.notes, owner), "time") }
end

-- Use typed relationships already in the source. A subject here means
-- recorded association, not cooperation, motive, or time spent together.
local function SubjectRoleKey(subject)
    return TypedKey(subject.kind, subject.id, subject.cycle, subject.subZone) .. "\0" .. (subject.role or "")
end

local function FirstSubject(subjects, seen, kind, id, cycle, subZone, role)
    if seen then
        local key = TypedKey(kind, id, cycle, subZone) .. "\0" .. (role or "")
        if seen[key] then return false end
        seen[key] = true
    else
        for _, existing in ipairs(subjects) do
            if existing.kind == kind and existing.id == id and existing.cycle == cycle and existing.subZone == subZone
                and (existing.role or "") == (role or "") then return false end
        end
    end
    return true
end

local function AddSubject(subjects, kind, id, label, qualifier, role, at, to)
    if id == nil then return end
    id = ID(kind, id)
    if not id then return end
    local subZone = kind == "place" and Word(qualifier) or nil
    local cycle = kind == "quest" and ns.JourneyID(qualifier) or nil
    local seen = subjects.seen
    -- Most facts have a few typed relations. Only large membership or
    -- inventory lists pay for strings and a hash table.
    if #subjects == 8 and not seen then
        seen = {}
        for _, existing in ipairs(subjects) do seen[SubjectRoleKey(existing)] = true end
        subjects.seen = seen
    end
    if FirstSubject(subjects, seen, kind, id, cycle, subZone, role) then
        subjects[#subjects + 1] = { kind = kind, id = id, label = Word(label), role = role,
            at = Time(at), to = Time(to), cycle = cycle, subZone = subZone }
    end
end

local function AddPerson(subjects, owner, guid, role, at, to)
    if guid and guid ~= owner then AddSubject(subjects, "person", guid, nil, nil, role or "associated", at, to) end
end

local function AddItem(subjects, item, role)
    if type(item) ~= "table" or not (item.link or item.item or item.itemID or item.itemGUID) then return end
    local link = Word(item.link) or Word(item.item)
    local itemID = ns.JourneyID(item.itemID) or link and tonumber(link:match("item:(%d+)"))
    local name = link and link:match("|h%[(.-)%]|h") or item.itemName
    AddSubject(subjects, "item", itemID, name, nil, role)
    AddSubject(subjects, "itemCopy", item.itemGUID, name, nil, role)
end

local function AddItems(subjects, items, role)
    if type(items) ~= "table" then return end
    for _, item in pairs(items) do AddItem(subjects, item, role) end
end

local function AddMembers(subjects, owner, members, role, since, last)
    if type(members) ~= "table" then return end
    for key, value in pairs(members) do
        if type(value) == "table" then AddPerson(subjects, owner, value.guid or key, role, value[since], value[last])
        elseif value then AddPerson(subjects, owner, key, role) end
    end
end

local function Subjects(row, record, counterpart, scope)
    local subjects = {}
    AddSubject(subjects, "place", record.mapID, record.zone, record.subZone)
    AddSubject(subjects, "instance", record.instanceID, row.domain == "visits" and record.name or nil)
    AddSubject(subjects, "quest", record.questID, record.title, record.cycle)
    AddSubject(subjects, "recipe", record.recipeID, record.recipe)
    AddSubject(subjects, "faction", record.factionID, record.faction or record.title)
    local profession = Word(record.profession) or (type(record.skill) == "string" and record.skill ~= "loot" and record.skill)
    AddSubject(subjects, "profession", profession, profession)
    AddSubject(subjects, "profession", NumberRef("skillLine", record.skillLine), record.name)
    AddSubject(subjects, "creature", record.npcID, record.beast or record.name)
    AddItem(subjects, record)
    if counterpart then
        local observed = row.domain == "gearHistory" or row.domain == "sightings"
        AddPerson(subjects, row.owner, counterpart, observed and "observed" or "counterpart")
    end
    if record.guid then AddPerson(subjects, row.owner, record.guid) end
    if record.killerGUID then AddPerson(subjects, row.owner, record.killerGUID, "opponent") end
    if record.actor then AddPerson(subjects, row.owner, record.actor, "actor") end
    if record.recipient then AddPerson(subjects, row.owner, record.recipient, "recipient") end
    if record.patient then AddPerson(subjects, row.owner, record.patient, "recipient") end
    if row.domain == "route" then
        AddSubject(subjects, "place", record.mapID1)
        AddSubject(subjects, "place", record.mapID2)
    elseif row.domain == "tames" then
        AddSubject(subjects, "companion", Word(record.petIdentity) or NumberRef("tame", record.diaryRecordID),
            record.name or record.beast or record.family)
    elseif row.domain == "questEpisodes" and record.state == "turnedIn" then
        AddSubject(subjects, "creature", record.handInNpcID, record.handInNpcName, nil, "recipient")
    elseif row.domain == "questEpisodes" and record.state == "accepted" then
        AddSubject(subjects, "creature", record.giverNPCID, record.giverName, nil, "giver")
    elseif row.domain == "sessions" then
        AddMembers(subjects, row.owner, record.participants, record.source == "group" and "member_in_scope" or "observed", "since", "last")
    elseif row.domain == "visits" then
        AddMembers(subjects, row.owner, record.members, "member_in_scope", "joined")
        AddItems(subjects, record.loot)
        for _, pull in ipairs(record.pulls or {}) do
            if ns.JourneyID(pull.id) and ns.JourneyID(record.instanceID) then
                AddSubject(subjects, "creature", ("encounter:%.0f:%.0f"):format(record.instanceID, pull.id), pull.name)
            end
        end
    elseif row.domain == "matches" then
        AddSubject(subjects, "place", record.mapID or record.map, record.mapName)
        for _, player in ipairs(ns.Matches.Players(record)) do AddPerson(subjects, row.owner, player.guid, "listed") end
        for guid, side in pairs(ns.Matches.ExactSides(record)) do
            if side then AddPerson(subjects, row.owner, guid, side) end
        end
    elseif row.domain == "notes" then
        AddMembers(subjects, row.owner, record.about, "authored_subject")
    elseif row.domain == "creatures" and scope then
        AddSubject(subjects, "creature", scope.npcID or scope.key, scope.name)
        AddItems(subjects, record.loot)
    elseif row.domain == "dayMemories" then
        AddSubject(subjects, "place", scope)
    elseif row.domain == "itemNotes" then
        AddSubject(subjects, "itemCopy", scope)
    elseif row.domain == "gearHistory" then
        AddItems(subjects, record.items, "observed")
    elseif row.domain == "interactions" and record.type == "trade" then
        local context = record.context or {}
        AddItems(subjects, context.given, "given")
        AddItems(subjects, context.received, "received")
    elseif row.domain == "gathering" then
        AddItems(subjects, record.yield)
    end
    local list = Journey.LISTS[row.domain]
    if list and list.historyCreatures then
        list.historyCreatures(record, function(npcID, name)
            AddSubject(subjects, "creature", npcID, name)
        end)
    end
    AddSubject(subjects, "activity", row.domain)
    if subjects.seen then subjects.seen = nil end
    return subjects
end

local function Before(a, b)
    if a.at ~= b.at then return a.at < b.at end
    if a.domain ~= b.domain then return a.domain < b.domain end
    if (not a.ref) ~= (not b.ref) then return a.ref ~= nil end
    if a.ref and b.ref and a.ref ~= b.ref then return a.ref < b.ref end
    return a.order < b.order
end

local function SubjectRow(row, subject)
    local originOnly = subject.kind == "place" and row.domain == "sightings" and row.to
    local membership = subject.kind == "person" and (subject.role == "member_in_scope" or subject.role == "observed")
        and (row.domain == "visits" or row.domain == "sessions")
    if not originOnly and not membership then return row end
    local projected = {}
    for key, value in pairs(row) do projected[key] = value end
    if originOnly then
        -- The zone belongs to the first sighting. Reconfirmation may have
        -- happened beyond its boundary.
        projected.to = nil
    elseif subject.at then
        projected.at, projected.to, projected.precision = subject.at, nil, "sightings"
        if subject.to and subject.to > subject.at then projected.to = subject.to end
    else
        projected.to, projected.precision = nil, "membership"
    end
    return projected
end

function History.SubjectRow(row, subject, role)
    local key = Key(subject)
    if not key or type(row) ~= "table" then return end
    for _, member in ipairs(row.subjects or {}) do
        if (not role or member.role == role) and (key == Key(member) or key == Key(member, true)) then
            return SubjectRow(row, member)
        end
    end
end

local function SortedKeys(values)
    local keys = {}
    local inOrder = true
    for key in pairs(type(values) == "table" and values or {}) do
        if type(key) == "number" or type(key) == "string" then
            keys[#keys + 1] = key
            if key ~= #keys then inOrder = false end
        end
    end
    if inOrder then return keys end
    table.sort(keys, function(a, b)
        if type(a) ~= type(b) then return type(a) < type(b) end
        return a < b
    end)
    return keys
end

local function Hidden(record)
    return record.hidden == true or (type(record.custom) == "table" and record.custom.hidden == true)
end

local function DateBounds(day)
    if type(day) ~= "string" then return end
    local year, month, number = day:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    if not year or tonumber(year) < 1970 then return end
    local clock = time or os.time
    local ok, from = pcall(clock, { year = tonumber(year), month = tonumber(month), day = tonumber(number), hour = 0 })
    if not ok or not Time(from) or date("%Y-%m-%d", from) ~= day then return end
    local nextOK, to = pcall(clock, { year = tonumber(year), month = tonumber(month), day = tonumber(number) + 1, hour = 0 })
    return from, nextOK and Time(to) or nil
end

-- A visit's lifetime can span exits and missing observations. Only its
-- observed inside segments may establish overlap with a dated range.
local function VisitBounds(row)
    local spans = row.record.spans
    row.to, row.precision = nil, "visitStart"
    if type(spans) ~= "table" then return end
    for _, span in ipairs(spans) do
        local first = type(span) == "table" and Time(span.from)
        if first and first >= row.at then
            local last = Time(span.to) or Time(span.observedAt) or first
            row.to = math.max(row.to or row.at, first, last)
            row.precision = "visitSpans"
        end
    end
end

-- Saved snapshots keep decoded gameplay fields, never authored overlays,
-- chat, or copied player names. Unknown text fields are deliberately absent.
local label = {}
for key in ("type kind state outcome title name itemName recipeName zone subZone mapName profession skill giverName"
    .. " beast family link item source directContact quest questTitle ability spellName faction"
    .. " signal result boss spell status rank direction winner payment subject environment worldEvent"):gmatch("%S+") do
    label[key] = true
end
local omit = { custom = true, customOf = true, notes = true, note = true, nextNote = true, text = true,
    excerpt = true, chat = true, raw = true, first = true, surname = true, realm = true, playerName = true,
    label = true, display = true, about = true, players = true, pool = true, killers = true }
local nameScopes = { members = true, participants = true, players = true, roster = true, deathLog = true }
local duelLast = { won = true, lost = true, fled = true, they_fled = true }
local encounterConfirmation = { ENCOUNTER_END = true, BOSS_KILL = true }
local observedReasons = { busy = true, depleted = true, witnessed = true }
local combatActions = { heal = true, absorb = true, dispel = true, kill = true }

local function SnapshotScalar(value, kind, key, suppressName)
    if kind == "number" then return value > -math.huge and value < math.huge and value or nil end
    if kind == "boolean" then return value end
    if kind ~= "string" then return end
    if (key == "last" and duelLast[value]) or (key == "confirmation" and encounterConfirmation[value]) then return value end
    if key == "encounter" and value:match("^%d+:%d+$") then return Word(value) end
    if key == "from" and value == "trade" then return value end
    if key == "reason" and observedReasons[value] then return value end
    if key == "action" and combatActions[value] then return value end
    if (label[key] and not (suppressName and key == "name")) or key == "itemGUID" or key == "petIdentity" then
        return Word(value)
    end
end

local function SnapshotValue(value, key, owner, people, depth, suppressName)
    local kind = type(value)
    if kind == "string" then
        value = ns.Plain(value)
        if not value then return end
        if value:find("Player-", 1, true) then
            local guid = ns.SafeGUID(value)
            if guid and guid == owner then return guid end
            if guid and ns.Diary.IsDiary(guid) then people[guid] = true; return guid end
            return nil
        end
    end
    if kind ~= "table" then return SnapshotScalar(value, kind, key, suppressName) end
    if depth == 0 then return nil end
    local guid = ns.SafeGUID(value.guid or value.playerGUID)
    if guid and guid ~= owner and not ns.Diary.IsDiary(guid) and suppressName then return nil end
    local out = {}
    for field, child in pairs(value) do
        local typed = type(field)
        if (typed == "number" and field > -math.huge and field < math.huge)
            or (typed == "string" and #field <= 256 and not omit[field]) then
            local playerKey = typed == "string" and field:find("Player-", 1, true)
            local actor = playerKey and ns.SafeGUID(field)
            if actor and actor ~= owner and ns.Diary.IsDiary(actor) then people[actor] = true end
            if not playerKey or actor == owner or actor and people[actor] then
                out[field] = SnapshotValue(child, field, owner, people, depth - 1, suppressName or nameScopes[field])
            end
        end
    end
    return out
end

-- Compare common flat payloads to the saved projection without allocating
-- another record. Nested values and player identities use the full scrubber.
local function SameFlatRecord(raw, saved, suppressName, handInNpcName)
    local count = 0
    for field, value in pairs(raw) do
        local kind = type(value)
        if type(field) ~= "string" or field:find("Player-", 1, true) or kind == "table" then return false end
        if kind == "string" then
            value = ns.Plain(value)
            if not value or value:find("Player-", 1, true) then return false end
        end
        local member
        if field == "handInNpcName" then
            member = handInNpcName
        elseif #field <= 256 and not omit[field] then
            member = SnapshotScalar(value, kind, field, suppressName or nameScopes[field])
        end
        if member ~= saved[field] then return false end
        if member ~= nil then count = count + 1 end
    end
    for _ in pairs(saved) do count = count - 1 end
    return count == 0
end

local function DurableSubjectBefore(a, b)
    if a.kind ~= b.kind then return a.kind < b.kind end
    local ka, kb = Key(a), Key(b)
    if ka ~= kb then return ka < kb end
    return (a.role or "") < (b.role or "")
end

local function SamePublicSubjects(live, saved)
    if not live then return not next(saved) end
    if #live ~= #saved or #live > 8 then return false end
    for _, subject in ipairs(live) do
        if subject.kind == "person" then return false end
        local match
        for _, previous in ipairs(saved) do
            if previous.kind == subject.kind and previous.id == subject.id and previous.role == subject.role
                and previous.cycle == subject.cycle and previous.subZone == subject.subZone then
                match = previous
                break
            end
        end
        if not match then return false end
        local fields = 2 + (subject.label ~= nil and 1 or 0) + (subject.role ~= nil and 1 or 0)
            + (subject.cycle ~= nil and 1 or 0) + (subject.subZone ~= nil and 1 or 0)
            + (subject.at ~= nil and 1 or 0) + (subject.to ~= nil and 1 or 0)
        for key, value in pairs(match) do
            if value ~= subject[key] then return false end
            fields = fields - 1
        end
        if fields ~= 0 then return false end
    end
    -- SavedVariables validation accepts arrays with extra named fields.
    -- Rebuild such a projection instead of carrying those fields forward.
    local count = 0
    for _ in pairs(saved) do count = count + 1 end
    for i = 2, #saved do
        if DurableSubjectBefore(saved[i], saved[i - 1]) then return false end
    end
    return count == #live
end

local durableFields = {
    owner = true, domain = true, ref = true, kind = true, at = true, to = true, precision = true, level = true,
    hidden = true, counterpart = true, transaction = true, canonical = true, listed = true, route = true,
    record = true, subjects = true, people = true,
}

local function SameDurableHeader(row, ref, listed, route, previous)
    if previous.owner ~= row.owner or previous.domain ~= row.domain or previous.ref ~= ref or previous.kind ~= row.kind
        or previous.at ~= row.at or previous.to ~= row.to or previous.precision ~= row.precision or previous.level ~= row.level
        or previous.hidden ~= row.hidden or previous.counterpart ~= row.counterpart or previous.transaction ~= row.transaction
        or previous.canonical ~= row.ref or previous.listed ~= listed or previous.route ~= route then return false end
    for field in pairs(previous) do
        if not durableFields[field] then return false end
    end
    return true
end

-- Party history suppresses player names. The name on a confirmed creature
-- kill is a public label, tied to the creature ID and recorded actor role.
local function KeepSessionCreatureLabels(raw, record)
    if type(record.participants) ~= "table" then return end
    for guid, participant in pairs(record.participants) do
        local rares = type(participant) == "table" and participant.rares
        for i, saved in ipairs(type(rares) == "table" and rares or {}) do
            local rare = raw.participants[guid].rares[i]
            if type(saved) == "table" and rare.confirmation == "PARTY_KILL"
                and (rare.kind == "rare" or rare.kind == "rareelite")
                and type(rare.npcID) == "number" and rare.npcID > 0
                and (rare.role == "actor" or rare.role == "nearby") then
                local name = Word(ns.Plain(rare.name))
                if name and not name:find("Player-", 1, true) then
                    saved.name, saved.confirmation, saved.role = name, rare.confirmation, rare.role
                end
            end
        end
    end
end

local function KeepTradeHistoryCredits(raw, saved)
    if not (type(raw.itemHistory) == "table" and type(saved.itemHistory) == "table") then return end
    for i, chapter in ipairs(saved.itemHistory) do
        local original = raw.itemHistory[i]
        local author = type(original) == "table" and Word(ns.Plain(original.author))
        if type(chapter) == "table" and author and #author <= 100 and not author:find("[%c|]")
            and not author:find("Player-", 1, true) then
            chapter.author = author
        end
    end
end

local function Durable(row, ref, listed, previous)
    local domain = row.domain
    if authored[domain] or domain == "custom" or domain == "sightings" or row.test or row.record.test then return end
    if (domain == "interactions" or domain == "gearHistory") and not ns.Diary.IsDiary(row.counterpart) then return end
    local raw = row.record
    local unnamed = domain == "matches" or domain == "sessions" or domain == "duels" or domain == "interactions"
    local route = core[domain] == "journey" or Journey.LISTS[domain] ~= nil or nil
    listed = listed or nil
    local handInNpcName
    if domain == "questEpisodes" and raw.state == "turnedIn" and type(raw.handInNpcID) == "number"
        and raw.handInNpcID > 0 and raw.handInNpcID < math.huge then
        local name = Word(ns.Plain(raw.handInNpcName))
        if name and not name:find("Player-", 1, true) then handInNpcName = name end
    end
    local oldRecord = previous and previous.record
    if oldRecord and not row.counterpart and not next(previous.people)
        and SameDurableHeader(row, ref, listed, route, previous)
        and SameFlatRecord(raw, oldRecord, unnamed, handInNpcName) and SamePublicSubjects(row.subjects, previous.subjects) then
        return previous
    end
    local people, subjects = {}, {}
    local record = SnapshotValue(raw, nil, row.owner, people, 10, unnamed)
    -- Shared trade chapters explicitly carry a credit. The general
    -- projection continues to omit other arbitrary player-name fields.
    if domain == "interactions" and record then
        if row.kind == "received" then
            KeepTradeHistoryCredits(raw, record)
        elseif row.kind == "trade" and type(record.context) == "table" and type(record.context.received) == "table" then
            for i, leg in ipairs(record.context.received) do
                if type(leg) == "table" and type(raw.context.received[i]) == "table" then
                    KeepTradeHistoryCredits(raw.context.received[i], leg)
                end
            end
        elseif record.context then
            local partyKill = ns.Rows.Get(row.kind).historyPartyKill
            local context = partyKill and partyKill(raw, true)
            if context and type(context.npcID) == "number" and context.npcID > 0 then
                -- A confirmed creature label is public. Character names
                -- remain omitted from durable interaction records.
                local creature = Word(ns.Plain(context.name))
                if creature and not creature:find("Player-", 1, true) then record.context.name = creature end
                record.context.method = context.method
            end
        end
    end
    if domain == "questEpisodes" and record then record.handInNpcName = handInNpcName end
    if domain == "sessions" and record then KeepSessionCreatureLabels(raw, record) end
    if domain == "upgrades" and type(record.was) == "table" then
        -- This tracked copy is an item GUID, not authored story text.
        record.was.story = ID("itemCopy", ns.Plain(raw.was.story))
    end
    if domain == "gathering" and type(record.encounter) == "table" then
        -- Gathering capture takes this label from a verified hostile creature.
        local creature = Word(ns.Plain(raw.encounter.attacker))
        if creature and not creature:find("Player-", 1, true) then record.encounter.attacker = creature end
    end
    -- Matching item and monster objectives use "key" for the client's label.
    -- Keep it here so other tables' untyped keys stay out of the archive.
    if domain == "questObjectiveObservations" and type(record.changes) == "table" then
        for i, change in ipairs(record.changes) do
            if type(change) == "table" and (change.kind == "item" or change.kind == "monster")
                and type(raw.changes[i].key) == "string" then
                change.key = SnapshotValue(raw.changes[i].key, change.kind == "item" and "item" or "name", row.owner, people, 1, unnamed)
            end
        end
    end
    for _, subject in ipairs(row.subjects or {}) do
        if subject.kind ~= "person" or ns.Diary.IsDiary(subject.id) then
            if subject.kind == "person" then people[subject.id] = true end
            local copy = { kind = subject.kind, id = subject.id, role = subject.role, at = subject.at,
                to = subject.to, cycle = subject.cycle, subZone = subject.subZone }
            -- Party names are always resolved by the current identity owner.
            if subject.kind ~= "person" then copy.label = subject.label end
            subjects[#subjects + 1] = copy
        end
    end
    table.sort(subjects, DurableSubjectBefore)
    if row.counterpart then people[row.counterpart] = true end
    return { owner = row.owner, domain = domain, ref = ref, kind = row.kind, at = row.at, to = row.to,
        precision = row.precision, level = row.level, hidden = row.hidden, counterpart = row.counterpart,
        transaction = row.transaction, canonical = row.ref, listed = listed, route = route,
        record = record, subjects = subjects, people = people }
end

local tradeDirections = { "given", "received" }

local function CaptureStates(row, ref, listed, states)
    local state = Durable(row, ref, listed)
    if not state then return end
    states[ref] = state
    if row.domain == "interactions" and row.kind == "trade" then
        for _, direction in ipairs(tradeDirections) do
            for _, item in ipairs(row.record.context and row.record.context[direction] or {}) do
                local line = History.TradeLineRef(row.record, direction, item.slot)
                if line then
                    states[line] = Durable({ owner = row.owner, domain = row.domain, kind = direction,
                        at = row.at, counterpart = row.counterpart, record = item, transaction = ref,
                        ref = line, hidden = row.hidden }, line)
                end
            end
        end
    end
end

-- Native reducers call this after committing one exact source. It does not
-- need the live history index or make a new copy of unrelated records.
local IndexListChange
function History.RecordRevision(owner, record, domain, details)
    owner = Selected(owner)
    if not owner or type(record) ~= "table" or type(domain) ~= "string" or (record.me and record.me ~= owner)
        or (not core[domain] and not Journey.LISTS[domain]) or authored[domain] or domain == "custom" then return end
    details = details or {}
    local ref = History.Ref(record, domain, details.counterpart)
    if not ref then return end
    local at = Time(details.at or record.t or record.startedAt or record.from or record.time or record.at or record.firstSeen)
    if not at then return end
    local to = Time(details.to or record.endedAt or record.to or record.lastSeen)
    local kind = details.kind or (domain == "visits" and record.instanceType) or (domain == "matches" and "battleground")
        or (domain == "sessions" and record.source) or (domain == "levels" and "level")
        or (domain == "gearHistory" and "observedGear") or (domain == "deathHistory" and "death")
        or record.kind or record.state or record.type
    local route = (core[domain] == "journey" or Journey.LISTS[domain]) and Journey.For(owner)
    local row = { owner = owner, domain = domain, ref = ref, kind = Word(kind) or domain, at = at,
        to = to and to > at and to or nil, record = record, level = details.level, hidden = Hidden(record) or nil,
        counterpart = ns.SafeGUID(details.counterpart), test = route and route.test }
    if domain == "visits" then VisitBounds(row) end
    if domain == "gearHistory" then row.precision = "sightings" end
    row.subjects = Subjects(row, record, row.counterpart, details.scope)
    local states = {}
    CaptureStates(row, ref, true, states)
    if not next(states) then return end
    local previous = Revisions.Current(owner)
    local version = Revisions.Commit(owner, states)
    if details.listChange then IndexListChange(row, previous, version, details.listChange) end
    if previous and version ~= previous then ns.Fire("SD_DIARY_FACTS_CHANGED", owner, states) end
    return version
end

function History.EraseRevision(owner, ref)
    if not Selected(owner) or type(ref) ~= "string" then return end
    if Revisions.Erase(owner, ref) then
        History.Invalidate()
        return true
    end
end

function History.WithdrawRevision(owner, ref)
    if not Selected(owner) or not ref or Revisions.Status(owner, ref) ~= "known" then return end
    local change = { [ref] = false }
    Revisions.Commit(owner, change)
    History.Invalidate()
    ns.Fire("SD_DIARY_FACTS_CHANGED", owner, change)
end

function History.IsErased(owner, ref)
    return Selected(owner) and Revisions.Status(owner, ref) == "erased"
end

function History.EraseRouteRevisions(owner)
    if Selected(owner) then
        Revisions.EraseRoute(owner)
        History.Invalidate()
    end
end

local function AppendPosting(posting, row)
    local previous = posting[#posting]
    if not previous or previous.order ~= row.order then posting[#posting + 1] = row end
end

local function PostSubject(index, key, subject, projected, at)
    local entry = index.subjects[key]
    if not entry then
        entry = { subject = subject, rows = {}, roles = {} }
        index.subjects[key] = entry
    end
    AppendPosting(entry.rows, projected)
    if subject.role then AppendPosting(ns.ListFor(entry.roles, subject.role), projected) end
    if projected.at ~= at then entry.reordered = true end
end

local function OrderedRows(rows)
    local split
    for i = 2, #rows do
        if Before(rows[i], rows[i - 1]) then
            if split then
                table.sort(rows, Before)
                return rows
            end
            split = i
        end
    end
    if not split then return rows end
    -- Capture stores often supply chronological runs. Merge two intact runs
    -- linearly, and use the general sort for more fragmented input.
    local merged, left, right = {}, 1, split
    while left < split and right <= #rows do
        if Before(rows[right], rows[left]) then
            merged[#merged + 1], right = rows[right], right + 1
        else
            merged[#merged + 1], left = rows[left], left + 1
        end
    end
    for i = left, split - 1 do merged[#merged + 1] = rows[i] end
    for i = right, #rows do merged[#merged + 1] = rows[i] end
    return merged
end

local function SortRows(index)
    if index.sorted then return end
    index.rows = OrderedRows(index.rows)
    for i, row in ipairs(index.rows) do row.key = row.ref or ("view:%d"):format(i) end
    index.sorted = true
end

local function PostDomains(index)
    if index.grouped then return end
    for _, row in ipairs(index.rows) do
        local domain = ns.ListFor(index.domains, row.domain)
        domain[#domain + 1] = row
        if authored[row.domain] then index.authored[#index.authored + 1] = row end
    end
    index.grouped = true
end

local function PostRows(index, rows)
    index.rows, index.posted = rows, true
    SortRows(index)
    PostDomains(index)
    for _, row in ipairs(index.rows) do
        for _, subject in ipairs(row.subjects) do
            local key = Key(subject)
            local projected = SubjectRow(row, subject)
            PostSubject(index, key, subject, projected, row.at)
            if subject.cycle or subject.subZone then PostSubject(index, Key(subject, true), subject, projected, row.at) end
        end
    end
    for _, entry in pairs(index.subjects) do
        if entry.reordered then
            table.sort(entry.rows, Before)
            for _, posting in pairs(entry.roles) do table.sort(posting, Before) end
        end
    end
end

local function InScope(scope, domain, record, at, to)
    if not scope then return true end
    if (scope.domain and domain ~= scope.domain) or (scope.authored and not authored[domain])
        or (domain == "sightings" and scope.domain ~= domain) then return false end
    if scope.questID and type(record.custom) ~= "table" and record.questID ~= scope.questID then return false end
    -- Visits have individually observed spans. Subject membership can use
    -- its own clock, so defer those time checks until after projection.
    if domain == "visits" or scope.subject and domain == "sessions" then return true end
    return at < scope.to and (at >= scope.from or to and to >= scope.from)
end

local function Build(owner, now, days, scope, checkpoint)
    local index = { rows = {}, refs = {}, byRecord = {}, domains = {}, subjects = {}, invalid = {}, authored = {} }
    local rawRefs = scope and {} or nil
    local linkedTrades = (not scope or scope.memoir) and {}
    local graph, route, sequence = ns.history, Journey.For(owner), 0
    local erased = Revisions.LiveErasureCheck(owner)
    local cutoff = ns.Cutoff(now, days)
    local function Temporary(at)
        if at < cutoff then return false end
        local expires = at + days * ns.DAY
        index.expires = math.min(index.expires or expires, expires)
        return true
    end
    local hiddenDeaths = {}
    local function Bound(ref)
        if rawRefs then return rawRefs[ref] end
        local row = index.refs[ref]
        return row and row.record
    end
    local function Bind(ref, record, row, old)
        if old and old ~= record then index.invalid[ref] = true end
        if rawRefs then rawRefs[ref] = record
        elseif row then index.refs[ref] = row end
    end
    local function BindAlias(ref, record, row)
        if ref and not erased(ref) then Bind(ref, record, row, Bound(ref)) end
    end
    local function Add(domain, kind, record, at, to, counterpart, sourceScope, hidden, linkedOnly)
        if checkpoint then checkpoint() end
        at = Time(at)
        if not at or type(record) ~= "table" then return end
        if record.me ~= nil and record.me ~= owner then return end
        local ref = History.Ref(record, domain, counterpart)
        if ref and erased(ref) then return end
        local old = ref and Bound(ref)
        if old == record then return end
        to = Time(to) and to > at and to or nil
        local row
        if InScope(scope, domain, record, at, to) then
            sequence = sequence + 1
            row = { owner = owner, domain = domain, kind = Word(kind) or domain, at = at, to = to,
                ref = ref, key = ref, record = record, order = sequence, counterpart = counterpart,
                hidden = hidden or Hidden(record) or nil, linkedOnly = linkedOnly,
                test = (core[domain] == "journey" or Journey.LISTS[domain]) and route and route.test }
            if not rawRefs then index.byRecord[record] = row end
        end
        if ref then Bind(ref, record, row, old) end
        if domain == "visits" then
            BindAlias(NumberRef("v", record.id), record, row)
            if row then VisitBounds(row) end
        end
        if domain == "matches" then BindAlias(NumberRef("m", record.id), record, row) end
        if domain == "creatures" and record.me == owner and type(record.mergedRecordIDs) == "table" then
            for _, id in ipairs(record.mergedRecordIDs) do BindAlias(NumberRef("r", id), record, row) end
        end
        if row and not row.hidden and (not linkedOnly or scope and scope.memoir) then
            local visible = type(record.custom) == "table" and ns.Custom and ns.Custom.Read(record)
            row.visible = visible ~= record and visible or nil
            row.subjects = Subjects(row, visible or record, counterpart, sourceScope)
            index.rows[#index.rows + 1] = row
        end
        return row, true
    end
    local function BindTradeLines(row, record, slots)
        local transaction = NumberRef("trade", record.context.tradeId)
        BindAlias(transaction, record, row)
        for _, direction in ipairs({ "given", "received" }) do
            local items = record.context[direction]
            for _, item in ipairs(type(items) == "table" and items or {}) do
                local ref = type(item) == "table" and History.TradeLineRef(record, direction, item.slot)
                if ref and (not slots or direction == "given" and slots[item.slot]) then
                    local line = row and { owner = row.owner, domain = row.domain, kind = direction, at = row.at, ref = ref,
                        counterpart = row.counterpart, record = item, transaction = transaction, hidden = row.hidden,
                        linkedList = direction == "given" and row.linkedSlots and row.linkedSlots[item.slot] or nil }
                    if not rawRefs then index.byRecord[item] = line end
                    BindAlias(ref, item, line)
                end
            end
        end
    end
    if route then
        for _, domain in ipairs(SortedKeys(Journey.LISTS)) do
            local records = Journey.List(route, domain)
            local historyTrade = linkedTrades and Journey.LISTS[domain].historyTrade
            for _, key in ipairs(SortedKeys(records)) do
                local record = records[key]
                if type(record) == "table" then
                    -- A bounded route death card linked to a retained death
                    -- already has a display source. Prefer the durable row for
                    -- counts and exploration while keeping the card resolvable.
                    local at = Time(record.t)
                    local invite = domain == "chapterEvidence" and record.kind == "invite" and record.guid
                    if at and (not invite or ns.Diary.IsDiary(record.guid) or Temporary(at)) then
                        local row, admitted = Add(domain, record.kind or record.state, record, at, record.endedAt)
                        if admitted and historyTrade then
                            local trade, slot = historyTrade(route, record, owner)
                            if trade then
                                ns.ListFor(linkedTrades, trade)[slot] = domain
                                if row then row.linksTrade = true end
                            end
                        end
                        if admitted and domain == "deaths" and ns.JourneyID(record.deathID) then
                            if row then row.deathAlias = record.deathID end
                            if Hidden(record) then hiddenDeaths[record.deathID] = true end
                        end
                    end
                end
            end
        end
        for _, segment in ipairs(Journey.All(route)) do
            Add("route", segment.kind, segment, segment.from, segment.to)
        end
        for _, level in ipairs(SortedKeys(route.levels)) do
            local record = route.levels[level]
            if ns.JourneyID(level) and type(record) == "table" then
                local row = Add("levels", "level", record, record.at)
                if row then row.level = level end
            end
        end
        for _, mark in ipairs(route.marks or {}) do Add("marks", mark.kind, mark, mark.t) end
    end
    local context = History.ContextRecords(owner)
    for _, session in ipairs(context.sessions) do Add("sessions", session.source, session, session.startedAt, session.endedAt) end
    for _, visit in ipairs(context.visits) do Add("visits", visit.instanceType, visit, visit.startedAt, visit.endedAt) end
    for _, match in ipairs(Owned(graph.matches, owner)) do Add("matches", "battleground", match, match.startedAt, match.endedAt) end
    for _, note in ipairs(context.notes) do Add("notes", "note", note, note.time) end
    local notes = graph.journalEncounterNotes and graph.journalEncounterNotes[owner] or {}
    for _, key in ipairs(SortedKeys(notes)) do
        local note = notes[key]
        if type(note) == "table" then Add("encounterNotes", "note", note, note.at) end
    end
    local function Memories(book, domain)
        local days = type(book) == "table" and book[owner]
        for _, day in ipairs(SortedKeys(days)) do
            local from, to = DateBounds(day)
            if from then
                for _, key in ipairs(SortedKeys(days[day])) do
                    local memory = days[day][key]
                    if type(memory) == "table" and (type(memory.note) == "string"
                        or type(memory.nextNote) == "string" or type(memory.kept) == "table") then
                        if domain == "outingMemories" then
                            Add(domain, "outingMemory", memory, Time(memory.anchor) or Time(key))
                        elseif key == 0 or ns.JourneyID(key) then
                            local row = Add(domain, key == 0 and "dayMemory" or "placeMemory", memory, from, to, nil, key)
                            if row then row.precision = "day" end
                        end
                    end
                end
            end
        end
    end
    Memories(graph.journalMemories, "dayMemories")
    Memories(graph.journalOutings, "outingMemories")
    local itemNotes = type(graph.journalItemNotes) == "table" and graph.journalItemNotes[owner]
    for _, key in ipairs(SortedKeys(itemNotes)) do
        local note = itemNotes[key]
        if ID("itemCopy", key) and type(note) == "table" and type(note.note) == "string" then
            local from, to = DateBounds(note.day)
            local row = Add("itemNotes", "itemNote", note, from, to, nil, key)
            if row then row.precision = "day" end
        end
    end

    local deathIDs = {}
    for _, key in ipairs(SortedKeys(route and route.deathHistory)) do
        local rows = route.deathHistory[key]
        for _, death in ipairs(type(rows) == "table" and rows or {}) do
            if type(death) == "table" then
                if death.id then deathIDs[death.id] = true end
                Add("deathHistory", "death", death, death.t, nil, nil, nil, hiddenDeaths[death.id])
            end
        end
    end
    for _, guid in ipairs(SortedKeys(graph.interactions)) do
        if checkpoint then checkpoint() end
        local person = ns.SafeGUID(guid)
        if person and person ~= owner then
            local kept = ns.Diary.IsDiary(person)
            local rows = graph.interactions[person]
            for _, record in ipairs(type(rows) == "table" and rows or {}) do
                local at = type(record) == "table" and Time(record.time)
                if at and record.me == owner and Word(record.type) then
                    local spec = ns.Rows.Get(record.type)
                    local admitted = record.directContact == "in" or record.directContact == "out"
                        or record.type == "trade"
                    local slots = linkedTrades and linkedTrades[record]
                    local listed = not spec.structural and not spec.hidden and (kept or (admitted and Temporary(at)))
                    local storySource = not scope and spec.storySource and record.diaryRecordID
                        and (kept or Temporary(at))
                    if listed or slots or storySource then
                        local row, admitted = Add("interactions", record.type, record, at, nil, person,
                            nil, nil, not listed or nil)
                        if admitted and record.type == "trade" and type(record.context) == "table" then
                            if row then row.linkedSlots = slots end
                            BindTradeLines(row, record, not listed and slots or nil)
                        end
                    end
                end
            end
        end
    end
    for _, guid in ipairs(SortedKeys(graph.gearHistory)) do
        if checkpoint then checkpoint() end
        if ns.SafeGUID(guid) and ns.Diary.IsDiary(guid) then
            local snapshots = graph.gearHistory[guid]
            for _, snapshot in ipairs(type(snapshots) == "table" and snapshots or {}) do
                if type(snapshot) == "table" and snapshot.me == owner then
                    local row = Add("gearHistory", "observedGear", snapshot, snapshot.firstSeen, snapshot.lastSeen, guid)
                    if row then row.precision = "sightings" end
                end
            end
        end
    end
    for _, guid in ipairs(SortedKeys(graph.sightings)) do
        if checkpoint then checkpoint() end
        if ns.SafeGUID(guid) and ns.Diary.IsDiary(guid) then
            local sightings = graph.sightings[guid]
            for _, sighting in ipairs(type(sightings) == "table" and sightings or {}) do
                local at = type(sighting) == "table" and Time(sighting.time)
                if at and sighting.me == owner and Temporary(at) then
                    local row = Add("sightings", "sighted", sighting, at, sighting.last, guid)
                    if row then row.precision = "sightings" end
                end
            end
        end
    end
    local profiles = graph.creatureHistory and graph.creatureHistory.profiles
    for _, key in ipairs(SortedKeys(profiles)) do
        if checkpoint then checkpoint() end
        local profile = profiles[key]
        if type(profile) == "table" then
            for _, event in ipairs(type(profile.encounters) == "table" and profile.encounters or {}) do
                if checkpoint then checkpoint() end
                if type(event) == "table" then
                    local visit = event.visitID and graph.instances[event.visitID]
                    -- Older account-wide outdoor records don't identify their
                    -- observer. Keep them in Creatures without assigning an owner.
                    if event.me == owner or (event.me == nil and visit and visit.me == owner) then
                        Add("creatures", event.kind, event, event.time, nil, nil, profile)
                    end
                end
            end
        end
    end

    local rows, listed = index.rows, not rawRefs and {} or nil
    if next(index.invalid) or next(deathIDs) then
        local kept = 0
        for _, row in ipairs(rows) do
            if checkpoint then checkpoint() end
            -- Cloned IDs and aliases that disagree are ambiguous everywhere.
            if row.ref and index.invalid[row.ref] then row.ref, row.key = nil, nil end
            if not deathIDs[row.deathAlias] then
                kept = kept + 1
                rows[kept] = row
            end
        end
        for i = #rows, kept + 1, -1 do rows[i] = nil end
        if not rawRefs then
            for ref in pairs(index.invalid) do index.refs[ref] = nil end
            for ref, row in pairs(index.refs) do
                if row.transaction and index.invalid[row.transaction] then index.refs[ref] = nil end
            end
        end
    end
    if listed then
        for _, row in ipairs(rows) do listed[row] = true end
    end
    index.listed = listed
    index.lastOrder = sequence
    return index
end

local book, dataVersion, routeVersion, seenVersion, generation, retentionDays, indexes, scopedIndexes, historic
local continuations = setmetatable({}, { __mode = "k" })
local archiveGeneration, liveGeneration = 0, 0

function History.Invalidate()
    indexes, scopedIndexes, historic = {}, {}, {}
    archiveGeneration = archiveGeneration + 1
    liveGeneration = liveGeneration + 1
end

function History.InvalidationRevision()
    return archiveGeneration
end

ns.On("SD_CREATURE_HISTORY_CHANGED", History.Invalidate)
ns.On("SD_GEAR_CHANGED", History.Invalidate)

local function SameScope(a, b)
    if not a or not b then return a == b end
    return a.domain == b.domain and a.subject == b.subject and a.role == b.role and a.from == b.from and a.to == b.to
        and a.catalog == b.catalog
        and a.authored == b.authored and a.memoir == b.memoir
end

local function SameStores(days)
    return book == ns.history and dataVersion == ns.dataVersion and seenVersion == ns.seenVersion
        and generation == ns.wipeGeneration and retentionDays == days
end

local PostedScope
local function Index(owner, scope, resumed, checkpoint)
    owner = Selected(owner)
    if not owner then return end
    local now, days = ns.Now(), ns.BufferDays()
    if not SameStores(days) or routeVersion ~= Journey.version then
        book, dataVersion, routeVersion, seenVersion, generation, retentionDays =
            ns.history, ns.dataVersion, Journey.version, ns.seenVersion, ns.wipeGeneration, days
        indexes, scopedIndexes, historic = {}, {}, {}
        liveGeneration = liveGeneration + 1
    end
    if scope then
        local function Valid(cached)
            return cached.owner == owner and cached.liveGeneration == liveGeneration and SameScope(cached.scope, scope)
                and (not cached.expires or now <= cached.expires)
        end
        if resumed then return Valid(resumed) and resumed or nil end
        local recent = ns.ListFor(scopedIndexes, owner)
        for i, cached in ipairs(recent) do
            if Valid(cached) then
                if i > 1 then table.remove(recent, i); table.insert(recent, 1, cached) end
                return cached
            end
        end
        local full = indexes[owner]
        local index
        if full and full.posted and not scope.memoir and (not full.expires or now <= full.expires) then
            index = PostedScope(full, scope)
        else
            index = Build(owner, now, days, scope)
        end
        index.owner, index.scope, index.liveGeneration = owner, scope, liveGeneration
        table.insert(recent, 1, index)
        recent[RECENT_SCOPES + 1] = nil
        return index
    end
    local index = indexes[owner]
    if not index or (index.expires and now > index.expires) then
        local cache, previous = indexes, index
        index = Build(owner, now, days, nil, checkpoint)
        if checkpoint then
            if cache ~= indexes or not SameStores(ns.BufferDays()) or routeVersion ~= Journey.version then return end
            local current = cache[owner]
            if current and current ~= previous then return current end
        end
        indexes[owner] = index
    end
    return index
end

function History.PrepareIndex(owner, checkpoint)
    return Index(owner, nil, nil, checkpoint) ~= nil
end

-- These receipts come from canonical list writes that change only one
-- source. Never use a receipt to cross a broad Touch, an expired admission,
-- or a journal write that did not advance the last reconciled watermark.
IndexListChange = function(row, previous, version, change)
    local owner, domain, ref, record = row.owner, row.domain, row.ref, row.record
    local index = indexes and indexes[owner]
    if not index or not previous or index.checkpoint ~= previous or not version or version == previous
        or not SameStores(ns.BufferDays()) or routeVersion + 1 ~= Journey.version
        or (index.expires and ns.Now() > index.expires) then return end
    -- These lists can alter another source's admission or visible identity.
    local ended = Time(record.endedAt)
    ended = ended and ended > row.at and ended or nil
    local list = Journey.LISTS[domain]
    if not list or domain == "deaths" or domain == "chapterEvidence"
        or row.test or row.hidden or type(record.custom) == "table" or index.invalid[ref]
        or row.at ~= Time(record.t) or row.to ~= ended
        or row.kind ~= (Word(record.kind or record.state) or domain) then return end

    local old = index.refs[ref]
    if list.historyTrade and (old and old.linksTrade or list.historyTrade(Journey.For(owner), record, owner)) then return end
    if change == "append" then
        if old or index.byRecord[record] then return end
        index.lastOrder = index.lastOrder + 1
        row.order, row.key = index.lastOrder, ref
        local rows, first = index.rows, #index.rows + 1
        if index.sorted and rows[first - 1] and Before(row, rows[first - 1]) then
            local last = first
            first = 1
            while first < last do
                local middle = math.floor((first + last) / 2)
                if Before(rows[middle], row) then first = middle + 1 else last = middle end
            end
        end
        table.insert(rows, first, row)
        index.refs[ref], index.byRecord[record], index.listed[row] = row, row, true
    elseif change == "revise" then
        if not old or old.record ~= record or old.domain ~= domain or old.visible
            or not index.listed[old] or old.at ~= row.at or old.to ~= row.to then return end
        old.kind, old.subjects = row.kind, row.subjects
    else
        return
    end
    index.domains, index.subjects, index.authored = {}, {}, {}
    index.grouped, index.posted, index.bounds = nil, nil, nil
    index.checkpoint, routeVersion = version, Journey.version
    scopedIndexes = {}
    liveGeneration = liveGeneration + 1
end

local function Unedited(row)
    if not row.visible then return row end
    local base = {}
    for key, value in pairs(row) do base[key] = value end
    base.subjects = Subjects(row, row.record, row.counterpart)
    return base
end

local function Checkpoint(owner, index)
    local current = Revisions.Current(owner)
    if index.checkpoint and index.checkpoint == current then return current end
    -- Compare one projected state at a time. The journal stages changes
    -- atomically without materializing another full copy of unchanged facts.
    index.checkpoint = Revisions.Commit(owner, index.refs, true, function(ref, row, previous)
        return Durable(Unedited(row), ref, index.listed[row] and row.ref == ref, previous)
    end)
    return index.checkpoint
end

local function Clone(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for key, member in pairs(value) do copy[key] = Clone(member) end
    return copy
end

local function MayRead(owner, state)
    if not state or state.owner ~= owner then return false end
    -- A record cannot re-admit named company through an older revision
    -- after the person stops being kept in this book.
    for guid in pairs(state.people) do
        if not ns.Diary.IsDiary(guid) then return false end
    end
    return true
end

local function Restore(state, knownFrom, knownUntil, order, detached, record)
    record = record or state.record
    -- The index owns a lightweight projection of an immutable saved state.
    -- Callers get detached records at the public boundary below.
    return { owner = state.owner, domain = state.domain, kind = state.kind, at = state.at, to = state.to,
        ref = state.ref, key = state.ref, record = detached and Clone(record) or record,
        subjects = detached and Clone(state.subjects) or state.subjects,
        hidden = state.hidden, counterpart = state.counterpart, level = state.level, precision = state.precision,
        transaction = state.transaction, knownFrom = knownFrom, knownUntil = knownUntil, order = order }
end

local function Within(row, from, to)
    if row.precision == "sightings" then
        return (row.at >= from and row.at < to) or (row.to and row.to >= from and row.to < to)
    end
    if row.precision == "visitSpans" then
        for _, span in ipairs(type(row.record.spans) == "table" and row.record.spans or {}) do
            local first = type(span) == "table" and Time(span.from)
            if first and first >= row.at and first < to then
                local last = Time(span.to)
                if first >= from or (last and last > from) or (not last and (Time(span.observedAt) or first) >= from) then
                    return true
                end
            end
        end
        return false
    end
    return row.at < to and (row.at >= from or (row.to and row.to > from))
end

-- Histories and whole-book review can read many projections after opening
-- the owner index. Reuse its sorted postings and still apply the exact
-- scope, including the projected membership time and visit spans.
PostedScope = function(index, scope)
    local source
    if scope.subject then
        local posting = index.subjects[scope.subject]
        if posting then
            if scope.role then source = posting.roles[scope.role] else source = posting.rows end
        end
    elseif scope.authored then source = index.authored
    elseif scope.domain then source = index.domains[scope.domain]
    else source = index.rows end
    local rows = {}
    for _, row in ipairs(source or {}) do
        if row.at >= scope.to then break end
        if (not scope.domain or row.domain == scope.domain) and (not scope.authored or authored[row.domain])
            and (row.domain ~= "sightings" or scope.domain == "sightings") and Within(row, scope.from, scope.to) then
            local selected = row
            if not row.ref then
                selected = {}
                for field, value in pairs(row) do selected[field] = value end
                selected.key = ("view:%d"):format(#rows + 1)
            end
            rows[#rows + 1] = selected
        end
    end
    return { rows = rows, posted = true, expires = index.expires }
end

function History.ResolveAt(owner, ref, cutoff)
    owner = Selected(owner)
    if not owner then return end
    local journal, number = Revisions.Snapshot(owner, cutoff)
    if not journal then return end
    local state, first, last, version = Revisions.IntervalAt(journal, ref, number)
    if not MayRead(owner, state) then return end
    local record = Revisions.ReadRecord(owner, journal, ref, version, last ~= nil)
    if not record then return nil, "historyArchiveUnavailable" end
    return Restore(state, Revisions.KnowledgeToken(owner, journal, first),
        Revisions.KnowledgeToken(owner, journal, last), nil, true, record)
end

function History.HasRetainedSubject(owner, subject)
    owner = Selected(owner)
    local key = Key(subject)
    if not owner or not key then return false end
    local journal = Revisions.Snapshot(owner, Revisions.Current(owner))
    local refs = journal and Postings.Candidates(journal, { subject = key })
    return refs and next(refs) ~= nil or false
end

-- Recollection reads the current assertions from the existing subject
-- posting. A withdrawn or erased fact never re-enters through an old
-- revision. A missing companion payload leaves other evidence usable.
local function Retained(owner, subject, domain, options)
    owner = Selected(owner)
    local key = subject and Key(subject)
    local rows = {}
    if not owner or (not key and not domain) then return rows, false end
    local journal, seq = Revisions.Snapshot(owner, Revisions.Current(owner))
    if not journal then return rows, true end
    options = options or {}
    local scope = { subject = key, domain = domain, from = options.from or -math.huge, to = options.to or math.huge }
    local complete = true
    local excluded, domains = options.skip or {}, options.domains
    local candidates = Postings.Candidates(journal, scope)
    if not candidates then return rows, false end
    for ref in pairs(candidates) do
        if options.checkpoint then options.checkpoint() end
        if not excluded[ref] and (not options.hasLive or not options.hasLive(ref)) then
            local state, _, _, version = Revisions.IntervalAt(journal, ref, seq)
            local selected = state and state.listed and not state.hidden and (not domains or domains[state.domain])
                and (not domain or state.domain == domain) and MayRead(owner, state)
                and (not subject and state or History.SubjectRow(state, subject))
            if selected and Within(selected, scope.from, scope.to) then
                local record = Revisions.ReadRecord(owner, journal, ref, version)
                if record then
                    rows[#rows + 1] = Restore(selected, nil, nil, #rows + 1, true, record)
                else
                    complete = false
                end
            end
        end
    end
    table.sort(rows, Before)
    return rows, complete
end

function History.RetainedSubject(owner, subject, options)
    return Retained(owner, subject, nil, options)
end

function History.RetainedDomain(owner, domain, options)
    if not domain or not (core[domain] or Journey.LISTS[domain]) then return {}, false end
    return Retained(owner, nil, domain, options)
end

local function ScopedSubject(row, scope)
    if not scope.subject then return row end
    for _, candidate in ipairs(row.subjects) do
        if (not scope.role or scope.role == candidate.role)
            and (scope.subject == Key(candidate) or scope.subject == Key(candidate, true)) then
            return SubjectRow(row, candidate)
        end
    end
end

local function PostScoped(index, scope)
    if scope.subject or scope.from ~= -math.huge or scope.to ~= math.huge then
        local rows = {}
        for _, row in ipairs(index.rows) do
            local selected = ScopedSubject(row, scope)
            if selected and Within(selected, scope.from, scope.to) then rows[#rows + 1] = selected end
        end
        index.rows = rows
    end
    SortRows(index)
    -- A browsing projection never supplies a resolver or a checkpoint.
    index.refs, index.byRecord, index.invalid, index.listed = nil, nil, nil, nil
    index.posted = true
end

local function Historical(owner, cutoff, scope, resumed)
    owner = Selected(owner)
    if not owner then return end
    local journal, number = Revisions.Snapshot(owner, cutoff)
    if not journal then return end
    historic = historic or {}
    local function Valid(cached)
        return cached and cached.revision == cutoff and cached.serial == journal.current and cached.book == ns.history
            and cached.journal == journal and cached.data == ns.dataVersion and cached.generation == ns.wipeGeneration
            and cached.archiveGeneration == archiveGeneration and SameScope(cached.scope, scope)
    end
    if resumed then return Valid(resumed) and resumed or nil end
    if Valid(historic[owner]) then return historic[owner] end
    local index = { domains = {}, subjects = {}, authored = {}, revision = cutoff, scope = scope,
        serial = journal.current, journal = journal, book = ns.history, data = ns.dataVersion, generation = ns.wipeGeneration,
        archiveGeneration = archiveGeneration }
    local rows = {}
    local candidates = Postings.Candidates(journal, scope)
    for ref in pairs(candidates or journal.facts) do
        local state, first, last, version = Revisions.IntervalAt(journal, ref, number, journal.facts[ref])
        if state and state.listed and not state.hidden and (not scope or not scope.domain or state.domain == scope.domain) then
            local selected = scope and ScopedSubject(state, scope) or not scope and state
            local catalog = scope and scope.catalog
            if selected and (not scope or catalog or Within(selected, scope.from, scope.to)) and MayRead(owner, state) then
                local record = catalog and state.record or Revisions.ReadRecord(owner, journal, ref, version, true)
                if not record then return nil, "historyArchiveUnavailable" end
                rows[#rows + 1] = Restore(selected, first, last, #rows + 1, false, record)
            end
        end
    end
    if scope then
        table.sort(rows, Before)
        index.rows = rows
    else
        PostRows(index, rows)
    end
    historic[owner] = index
    return index
end

function History.Version(owner, ref)
    if not Selected(owner) or History.IsErased(owner, ref) then return end
    local index = Index(owner)
    local row = index and index.refs[ref]
    if not row or row.hidden or row.visible then return end
    local state = Durable(row, ref, index.listed[row] and row.ref == ref)
    if not state then return end
    local cutoff = Revisions.Commit(owner, { [ref] = state })
    local journal, number = Revisions.Snapshot(owner, cutoff)
    if not journal then return end
    local saved, first = Revisions.IntervalAt(journal, ref, number)
    if saved then return Revisions.KnowledgeToken(owner, journal, first), cutoff end
end

function History.Resolver(owner)
    local selected, diary, fork = Selected(owner), ns.history, ns.wipeGeneration
    return function(ref)
        if not selected or diary ~= ns.history or fork ~= ns.wipeGeneration or not Selected(owner) then return end
        local current = Index(owner)
        return current and current.refs[ref]
    end
end

function History.Resolve(owner, ref)
    local index = Index(owner)
    return index and index.refs[ref]
end

function History.RefFor(owner, record)
    local index = Index(owner)
    local row = index and index.byRecord[record]
    return row and row.ref and index.refs[row.ref] == row and row.ref or nil
end

-- A prefix maximum of the upper time bounds handles overlapping intervals
-- without turning a missing end into uninterrupted observation.
local function StartAt(index, rows, from)
    if from == -math.huge or #rows == 0 then return 1 end
    index.bounds = index.bounds or setmetatable({}, { __mode = "k" })
    local bounds = index.bounds[rows]
    if not bounds then
        bounds = {}
        local latest = -math.huge
        for i, row in ipairs(rows) do
            latest = math.max(latest, row.to or row.at)
            bounds[i] = latest
        end
        index.bounds[rows] = bounds
    end
    local low, high = 1, #bounds + 1
    while low < high do
        local mid = math.floor((low + high) / 2)
        if bounds[mid] < from then low = mid + 1 else high = mid end
    end
    return low
end

local function Result(status)
    -- Complete means enumeration of the retained rows, never complete game
    -- observation. An empty result supplies no evidence of an absence.
    return { rows = {}, status = status, coverage = "unknown" }
end

function History.Query(owner, options)
    options = options or {}
    if not Selected(owner) or type(options) ~= "table" then return Result("unavailable") end
    local domain, subject = options.domain, options.subject and Key(options.subject)
    local role, onlyAuthored = options.role, options.authored == true
    local from, to = options.from or -math.huge, options.to or math.huge
    if (domain and not core[domain] and not Journey.LISTS[domain])
        or (options.subject and not subject) or (role and (not subject or not Word(role)))
        or type(from) ~= "number" or type(to) ~= "number" or not (from < to) then
        return Result("unavailable")
    end
    local limit = tonumber(options.limit) or DEFAULT_LIMIT
    if limit ~= limit then limit = DEFAULT_LIMIT end
    limit = math.max(1, math.min(MAX_LIMIT, math.floor(limit)))
    local historical = options.asKnownAt ~= nil
    local interactive = not historical and options.checkpoint == false
    local index, start, reason
    local prior = options.cursor and continuations[options.cursor]
    if options.cursor and not prior then return Result("stale") end
    if historical then
        if not onlyAuthored and not authored[domain] and domain ~= "sightings" and domain ~= "custom" then
            index, reason = Historical(owner, options.asKnownAt, { domain = domain, subject = subject, role = role, from = from, to = to },
                prior and prior.index)
        end
    elseif interactive then
        local scope = { domain = domain, subject = subject, role = role, from = from, to = to, authored = onlyAuthored }
        scope.memoir = options.memoir == true and not (domain or subject or onlyAuthored)
        if subject and options.subject.kind == "quest" then scope.questID = options.subject.id end
        index = Index(owner, scope, prior and prior.index)
        if index and not index.posted then PostScoped(index, scope) end
    else
        index = Index(owner)
        if index then
            -- The owner-wide archive uses exact references, not the chooser's
            -- subject postings. Build only what this result page needs.
            if subject and not index.posted then PostRows(index, index.rows)
            else
                SortRows(index)
                if domain or onlyAuthored then PostDomains(index) end
            end
        end
    end
    if not index then
        if prior then return Result("stale") end
        local result = Result("unavailable")
        result.reason = reason or "knowledgeRevisionUnavailable"
        return result
    end
    if options.cursor then
        if not prior or prior.index ~= index or prior.domain ~= domain or prior.subject ~= subject
            or prior.role ~= role or prior.authored ~= onlyAuthored
            or (not historical and prior.generation ~= liveGeneration)
            or prior.from ~= from or prior.to ~= to then return Result("stale") end
        start = prior.start
    end
    local rows
    if historical or interactive then
        rows = index.rows
    elseif subject then
        local slice = index.subjects[subject]
        if slice then rows = role and (slice.roles[role] or {}) or slice.rows end
        rows = rows or {}
    else
        rows = domain and (index.domains[domain] or {}) or (onlyAuthored and index.authored or index.rows)
    end
    local result = Result("complete")
    -- Already observed assertions are still archived by capture. A live
    -- browse does not pretend it reconciled the complete diary watermark.
    if historical then result.revision = index.revision
    elseif not interactive then result.revision = Checkpoint(owner, index) end
    result.scope = historical and "durable" or "live"
    if interactive then result.expires = index.expires end
    start = start or ((historical or interactive) and 1 or StartAt(index, rows, from))
    for i = start, #rows do
        local row = rows[i]
        if row.at >= to then break end
        -- Pinned legacy sightings remain accessible in the observations
        -- view. They do not establish an admitted narrative subject.
        local withinBudget = i - start < MAX_EXAMINED
        local matches = withinBudget and (interactive or (not domain or row.domain == domain)
            and (row.domain ~= "sightings" or domain == "sightings")
            and (not onlyAuthored or authored[row.domain]) and Within(row, from, to))
        if not withinBudget or (matches and #result.rows == limit) then
            local token = {}
            continuations[token] = { index = index, domain = domain, subject = subject, role = role,
                authored = onlyAuthored, from = from, to = to, start = i,
                generation = not historical and liveGeneration or nil }
            result.cursor, result.status = token, "pending"
            break
        end
        if matches then
            if historical then
                if type(row.knownFrom) == "number" then
                    row.knownFrom = Revisions.KnowledgeToken(owner, index.journal, row.knownFrom)
                    row.knownUntil = Revisions.KnowledgeToken(owner, index.journal, row.knownUntil)
                end
                result.rows[#result.rows + 1] = Restore(row, row.knownFrom, row.knownUntil, row.order, true)
            else
                if interactive and subject then Archive.Request(row.at) end
                result.rows[#result.rows + 1] = row
            end
        end
    end
    return result
end

function History.Subjects(owner, options)
    options = options or {}
    if type(options) ~= "table" then return {} end
    local from, to = options.from or -math.huge, options.to or math.huge
    if type(from) ~= "number" or type(to) ~= "number" or not (from < to) then return {} end
    local index
    if options.asKnownAt ~= nil then
        -- Listing subjects only needs the headers and their observed times.
        index = Historical(owner, options.asKnownAt, { domain = options.domain, from = from, to = to, catalog = true })
    else
        index = Index(owner)
    end
    if not index then return {} end
    if not index.posted then PostRows(index, index.rows) end
    -- A catalogue can read the already admitted source without querying every subject again.
    local results, firstSources = {}, options.firstSource and {}
    for key, posting in pairs(index.subjects) do
        local subject = posting.subject
        if (not options.kind or options.kind == subject.kind) and (not options.domain or index.domains[options.domain]) then
            for i = StartAt(index, posting.rows, from), #posting.rows do
                local row = posting.rows[i]
                if row.at >= to then break end
                if (not options.domain or row.domain == options.domain)
                    and (row.domain ~= "sightings" or options.domain == "sightings")
                    and Within(row, from, to) then
                    local visible = {}
                    for field, value in pairs(subject) do visible[field] = value end
                    visible.firstAt = row.at
                    if key == Key(subject, true) then visible.subZone, visible.cycle = nil, nil end
                    results[#results + 1] = visible
                    if firstSources then firstSources[visible] = row end
                    break
                end
            end
        end
    end
    table.sort(results, function(a, b) return Key(a) < Key(b) end)
    return results, firstSources
end
