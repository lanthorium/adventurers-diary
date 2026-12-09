-- Append-only knowledge intervals for material factual changes. A stable
-- source can leave the live index without erasing its old knowledge. An
-- explicit erasure instead removes the payload at every revision.
local _, ns = ...
local Revisions = {}
local Postings, Archive = ns.HistoryPostings, ns.HistoryArchive
ns.HistoryRevisions = Revisions

local FORMAT = 1
local memoryVersions = setmetatable({}, { __mode = "k" })
local relationshipVersions = setmetatable({}, { __mode = "k" })
local interactionVersions = setmetatable({}, { __mode = "k" })
local creatureStatisticsVersions = setmetatable({}, { __mode = "k" })
local RELATIONSHIP_DOMAINS = { sessions = true, visits = true, matches = true,
    chapterEvidence = true, questEpisodes = true, questObjectiveObservations = true }
local CREATURE_STATISTICS_DOMAINS = { questEpisodes = true, questObjectiveObservations = true,
    hunts = true, npcTraining = true, npcCommerce = true }
local MEMORY_DOMAINS = { interactions = true, sessions = true, visits = true, matches = true, creatures = true,
    chapterEvidence = true, questEpisodes = true, questObjectiveObservations = true, hunts = true, npcTraining = true,
    npcCommerce = true,
    levels = true, upgrades = true, workmanship = true,
    combatStories = true, resurrections = true }

local function TouchMemory(journal)
    memoryVersions[journal] = (memoryVersions[journal] or 0) + 1
end

local function TouchRelationships(journal)
    relationshipVersions[journal] = (relationshipVersions[journal] or 0) + 1
end

local function TouchCounterparts(journal, state)
    if not state then return end
    local versions = ns.ListFor(interactionVersions, journal)
    for guid in pairs(state.people) do versions[guid] = (versions[guid] or 0) + 1 end
end

local function TouchCreatureStatistics(journal)
    creatureStatisticsVersions[journal] = (creatureStatisticsVersions[journal] or 0) + 1
end

local function Number(value)
    return ns.JourneyID(value) ~= nil
end

local function Plain(value, depth, seen)
    local kind = type(value)
    if kind == "number" then return value > -math.huge and value < math.huge end
    if kind == "string" or kind == "boolean" then return true end
    if kind ~= "table" or depth == 0 or seen[value] then return false end
    seen[value] = true
    for key, field in pairs(value) do
        if (type(key) ~= "string" and (type(key) ~= "number" or not Plain(key, depth - 1, seen)))
            or not Plain(field, depth - 1, seen) then return false end
    end
    seen[value] = nil
    return true
end

function Revisions.PlainRecord(value)
    return type(value) == "table" and Plain(value, 15, {})
end

local function ArchiveHeader(version, state, legacy)
    local digest = version.archive
    if digest == nil then return true end
    if legacy or type(digest) ~= "string" or #digest ~= 16 or not digest:match("^%x+$")
        or type(state) ~= "table" or type(state.record) ~= "table" then return false end
    for key, member in pairs(state.record) do
        if state.precision ~= "visitSpans" or key ~= "spans" or type(member) ~= "table" then return false end
    end
    return true
end

function Revisions.Validate(value, legacy)
    if type(value) ~= "table" then return false end
    if not next(value) then return true end
    if value.format ~= FORMAT or type(value.owners) ~= "table" then return false end
    for owner, journal in pairs(value.owners) do
        if ns.SafeGUID(owner) ~= owner or type(journal) ~= "table" or not Number(journal.epoch)
            or not Number(journal.current) or type(journal.facts) ~= "table" then return false end
        for ref, fact in pairs(journal.facts) do
            if type(ref) ~= "string" or #ref > 128 or type(fact) ~= "table" then return false end
            if fact.erased ~= true and fact.redacted ~= true then
                local versions, prior = fact.versions, 0
                if type(versions) ~= "table" or #versions == 0 then return false end
                for _, version in ipairs(versions) do
                    if type(version) ~= "table" or not Number(version.knownFrom) or version.knownFrom <= prior
                        or version.knownFrom > journal.current then return false end
                    local state = version.state
                    if not ArchiveHeader(version, state, legacy) then return false end
                    if state ~= false and (type(state) ~= "table" or state.owner ~= owner or state.ref ~= ref
                        or type(state.domain) ~= "string" or type(state.kind) ~= "string" or type(state.at) ~= "number"
                        or (state.canonical ~= nil and type(state.canonical) ~= "string")
                        or (state.transaction ~= nil and type(state.transaction) ~= "string")
                        or type(state.record) ~= "table" or type(state.subjects) ~= "table"
                        or type(state.people) ~= "table" or not Plain(state, 16, {})) then return false end
                    if state then
                        for guid, present in pairs(state.people) do
                            if ns.SafeGUID(guid) ~= guid or present ~= true then return false end
                        end
                        for _, subject in ipairs(state.subjects) do
                            if type(subject) ~= "table" or not ns.History.SubjectKey(subject) then return false end
                        end
                    end
                    prior = version.knownFrom
                end
                if #versions ~= ns.CountKeys(versions) then return false end
            elseif ns.CountKeys(fact) ~= 1 then
                return false
            end
        end
    end
    return true
end

local function Copy(source)
    local copy = {}
    for key, value in pairs(source) do copy[key] = value end
    return copy
end

function Revisions.Prepare(root, legacy)
    assert(Revisions.Validate(root, legacy), "invalid history revision store")
    local prepared
    for owner, journal in pairs(root.owners or {}) do
        if legacy or not Postings.Validate(journal) then
            if not prepared then
                prepared = Copy(root)
                prepared.owners = Copy(root.owners)
            end
            local staged = Copy(journal)
            Postings.Build(staged)
            prepared.owners[owner] = staged
        end
    end
    return prepared or root
end

local function Root()
    local root = not ns.dbReadOnly and ns.history and ns.history.historyRevisions
    return type(root) == "table" and root or nil
end

local function Journal(owner, create)
    local root = Root()
    if not root or not ns.SafeGUID(owner) then return end
    if not root.owners then
        if not create then return end
        root.format, root.owners = FORMAT, {}
    end
    local journal = root.owners[owner]
    if not journal and create then
        local epoch = ns.NewJourneyID()
        if not epoch then return end
        journal = { epoch = epoch, current = 0, facts = {}, postings = Postings.New() }
        root.owners[owner] = journal
    end
    return journal
end

local function Token(owner, journal, number)
    return ("h1:%s:%s:%.0f:%.0f"):format(ns.diaryShared and "shared" or "private", owner, journal.epoch, number)
end

local function Equal(a, b)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    for key, value in pairs(a) do
        if not Equal(value, b[key]) then return false end
    end
    for key in pairs(b) do
        if a[key] == nil then return false end
    end
    return true
end

local function SameVersion(version, state)
    local previous = version and version.state
    if not (version and version.archive and state) then return Equal(previous, state) end
    -- The last version of an old fact can be archived as well. Its digest
    -- compares the payload without opening the companion during capture.
    for key, value in pairs(previous) do
        if key ~= "record" and not Equal(value, state[key]) then return false end
    end
    for key in pairs(state) do
        if key ~= "record" and previous[key] == nil then return false end
    end
    return Archive.Signature(state.record) == version.archive
end

local function TradeParent(ref)
    if ref:sub(1, 6) ~= "trade:" then return end
    return ref:match("^(trade:%d+):given:%d+$") or ref:match("^(trade:%d+):received:%d+$")
end

local function Erased(facts, ref, fact)
    if fact and (fact.erased or fact.redacted) then return true end
    local parentRef = TradeParent(ref)
    local parent = parentRef and facts[parentRef]
    return parent and (parent.erased or parent.redacted)
end

function Revisions.SaveArchive()
    local root = Root()
    if root then Archive.Save(root, Equal) end
end

-- All paths compare payloads, not just IDs. Duplicate deliveries and warmed
-- reads cannot move the watermark. Missing retained sources may withdraw
-- from the new view while remaining reproducible at an older watermark.
function Revisions.Commit(owner, states, reconcile, project)
    local journal = Journal(owner, true)
    if not journal then return end
    local pending = {}
    for ref, value in pairs(states) do
        local fact = journal.facts[ref]
        local versions = fact and fact.versions
        if not Erased(journal.facts, ref, fact) then
            local state = value
            local latest = versions and versions[#versions]
            local previous = latest and latest.state
            if project then state = project(ref, value, latest and not latest.archive and previous or nil) end
            if state ~= nil and not SameVersion(latest, state) then
                pending[ref] = state
            elseif state == nil and reconcile and previous then
                pending[ref] = false
            end
        end
    end
    if reconcile then
        for ref, fact in pairs(journal.facts) do
            local versions = fact.versions
            if versions and versions[#versions].state and states[ref] == nil then pending[ref] = false end
        end
    end
    if (journal.current == 0 or next(pending)) and Number(journal.current + 1) then
        journal.current = journal.current + 1
        local memoryChanged, creatureStatisticsChanged, relationshipsChanged
        for ref, state in pairs(pending) do
            local fact = journal.facts[ref] or { versions = {} }
            local previous = fact.versions[#fact.versions]
            local domain = state and state.domain or previous and previous.state and previous.state.domain
            memoryChanged = memoryChanged or MEMORY_DOMAINS[domain]
            relationshipsChanged = relationshipsChanged or RELATIONSHIP_DOMAINS[domain]
            if domain == "interactions" then
                TouchCounterparts(journal, previous and previous.state)
                TouchCounterparts(journal, state)
            end
            creatureStatisticsChanged = creatureStatisticsChanged or CREATURE_STATISTICS_DOMAINS[domain]
            journal.facts[ref] = fact
            fact.versions[#fact.versions + 1] = { knownFrom = journal.current, state = state }
            Postings.Add(journal, ref, state)
        end
        if memoryChanged then TouchMemory(journal) end
        if relationshipsChanged then TouchRelationships(journal) end
        if creatureStatisticsChanged then TouchCreatureStatistics(journal) end
    end
    return Token(owner, journal, journal.current)
end

function Revisions.Current(owner)
    local journal = Journal(owner)
    if journal then return Token(owner, journal, journal.current) end
end

function Revisions.MemoryRevision(owner, kind, id)
    local journal = Journal(owner)
    if not journal then return 0 end
    if kind == "person" then
        local scoped = interactionVersions[journal]
        return (relationshipVersions[journal] or 0) + (scoped and scoped[id] or 0)
    end
    return memoryVersions[journal] or 0
end

function Revisions.CreatureStatisticsRevision(owner)
    local journal = Journal(owner)
    return journal and creatureStatisticsVersions[journal] or 0
end

function Revisions.Snapshot(owner, token)
    local journal = Journal(owner)
    if not journal or type(token) ~= "string" then return end
    local seq = tonumber(token:match(":(%d+)$"))
    if not Number(seq) or seq > journal.current or token ~= Token(owner, journal, seq) then return end
    return journal, seq
end

function Revisions.IntervalAt(journal, ref, seq, fact)
    if type(ref) ~= "string" then return end
    fact = fact or journal.facts[ref]
    if not fact or not fact.versions or Erased(journal.facts, ref, fact) then return end
    local versions = fact.versions
    local latest = versions[#versions]
    if latest.knownFrom <= seq then
        if latest.state then return latest.state, latest.knownFrom, nil, latest end
        return
    end
    if #versions == 1 then return end
    local first, last = 1, #versions
    while first <= last do
        local middle = math.floor((first + last) / 2)
        if versions[middle].knownFrom <= seq then first = middle + 1 else last = middle - 1 end
    end
    local found = versions[last]
    if found and found.state then
        local after = versions[last + 1]
        return found.state, found.knownFrom, after and after.knownFrom, found
    end
end

function Revisions.ReadRecord(owner, journal, ref, version, request)
    if version.archive then return Archive.Read(owner, journal, ref, version, Revisions.PlainRecord) end
    if request then Archive.Request(version.state.at) end
    return version.state.record
end

function Revisions.KnowledgeToken(owner, journal, seq)
    return seq and Token(owner, journal, seq)
end

function Revisions.Status(owner, ref)
    local journal = Journal(owner)
    local fact = journal and journal.facts[ref]
    if journal and type(ref) == "string" and Erased(journal.facts, ref, fact) then
        local parent = journal.facts[TradeParent(ref)]
        return (fact and fact.erased or parent and parent.erased) and "erased" or "redacted"
    end
    if not fact then return end
    if fact.versions[#fact.versions].state == false then return "withdrawn" end
    return "known"
end

-- A rebuild checks many references for the same owner. Capture the exact
-- journal once; a privacy redaction still permits the surviving live row.
function Revisions.LiveErasureCheck(owner)
    local journal = Journal(owner)
    local facts = journal and journal.facts
    return function(ref)
        if not facts then return false end
        local fact, parent = facts[ref], facts[TradeParent(ref)]
        return fact and fact.erased or parent and parent.erased
    end
end

function Revisions.Erase(owner, ref, privacyOnly, deferArchive)
    local journal = Journal(owner, true)
    if not journal or type(ref) ~= "string" or ref == "" or #ref > 128 then return false end
    local fact = journal.facts[ref]
    if fact and (fact.erased or privacyOnly and fact.redacted) then return false end
    local versions = fact and fact.versions or {}
    for i = #versions, 1, -1 do
        local state = versions[i].state
        if state then
            if CREATURE_STATISTICS_DOMAINS[state.domain] then TouchCreatureStatistics(journal) end
            break
        end
    end
    local marker = privacyOnly and "redacted" or "erased"
    Postings.Remove(journal, ref)
    journal.facts[ref] = { [marker] = true }
    if ref:match("^trade:%d+$") then
        for child in pairs(journal.facts) do
            local sibling = journal.facts[child]
            if TradeParent(child) == ref and (not privacyOnly or not sibling.erased) then
                Postings.Remove(journal, child)
                journal.facts[child] = { [marker] = true }
            end
        end
    end
    if Number(journal.current + 1) then journal.current = journal.current + 1 end
    TouchMemory(journal)
    TouchRelationships(journal)
    if not deferArchive then Archive.Forget(Root()) end
    return true
end

local function EraseWhere(owner, journal, filter, privacyOnly)
    for ref, fact in pairs(journal.facts) do
        for _, version in ipairs(fact.versions or {}) do
            if version.state and filter(version.state) then
                Revisions.Erase(owner, ref, privacyOnly, true)
                break
            end
        end
    end
end

function Revisions.EraseRoute(owner)
    local journal = Journal(owner)
    if journal then
        EraseWhere(owner, journal, function(state) return state.route end)
        Archive.Forget(Root())
    end
end

ns.RegisterStore("history revisions", function(guid)
    local root = Root()
    if not root then return end
    if not guid then
        root.format, root.owners = nil, nil
        Archive.Forget(root)
        return
    end
    if not root.owners then return end
    local forgotten = root.owners[guid]
    if forgotten then Archive.ForgetOwner(forgotten.epoch) end
    root.owners[guid] = nil
    for owner, journal in pairs(root.owners) do
        EraseWhere(owner, journal, function(state) return state.people[guid] end, true)
    end
    Archive.Forget(root)
end)
