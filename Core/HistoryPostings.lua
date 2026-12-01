-- Persistent postings over every retained revision. These are candidate
-- sets; History still applies the selected version and its exact bounds.
local _, ns = ...
local Postings = {}
ns.HistoryPostings = Postings

local FORMAT = 1
local DAY = 86400
local MAX_COVERED_DAYS = 31
local EMPTY = {}

function Postings.New()
    return { format = FORMAT, domains = {}, subjects = {}, roles = {}, days = {}, long = {} }
end

local families = { "domains", "subjects", "roles", "days", "long" }

local function Ready(index)
    if type(index) ~= "table" or index.format ~= FORMAT then return false end
    for _, family in ipairs(families) do
        if type(index[family]) ~= "table" then return false end
    end
    return true
end

local function Role(subject, role)
    return #subject .. ":" .. subject .. role
end

local function Days(at, to, emit)
    if type(at) ~= "number" or at < 0 or at >= math.huge or at ~= at then return end
    local first = math.floor(at / DAY)
    local last = type(to) == "number" and to > at and to < math.huge and math.floor(to / DAY) or first
    if last - first >= MAX_COVERED_DAYS then
        emit("long", "overlap")
    else
        for offset = 0, last - first do emit("days", first + offset) end
    end
end

local function Project(state, emit)
    if not state or not state.listed or state.hidden then return end
    emit("domains", state.domain)
    Days(state.at, state.to, emit)
    for _, subject in ipairs(state.subjects) do
        local exact = ns.History.SubjectKey(subject)
        local plain = ns.History.SubjectKey(subject, true)
        if exact then
            emit("subjects", exact)
            if type(subject.role) == "string" then emit("roles", Role(exact, subject.role)) end
        end
        if plain and plain ~= exact then
            emit("subjects", plain)
            if type(subject.role) == "string" then emit("roles", Role(plain, subject.role)) end
        end
        -- A membership can use its own time, including a reconfirmation
        -- beyond the occurrence's bounds. Index it independently.
        Days(subject.at, subject.to, emit)
    end
end

function Postings.Add(journal, ref, state)
    local index = journal.postings
    Project(state, function(family, key)
        local map = index[family]
        local bucket = map[key]
        if not bucket then
            bucket = { count = 0, refs = {} }
            map[key] = bucket
        end
        if not bucket.refs[ref] then
            bucket.refs[ref] = true
            bucket.count = bucket.count + 1
        end
    end)
end

function Postings.Build(journal)
    journal.postings = Postings.New()
    for ref, fact in pairs(journal.facts) do
        for _, version in ipairs(fact.versions or EMPTY) do
            Postings.Add(journal, ref, version.state)
        end
    end
    return journal.postings
end

-- Erase before replacing the source with its tombstone. Removing old
-- postings also removes subject keys held only by the deleted fact.
function Postings.Remove(journal, ref)
    local index = journal.postings
    local fact = journal.facts[ref]
    if not fact or not Ready(index) then return end
    local function Remove(family, key)
        local map = index[family]
        local bucket = map[key]
        if bucket and bucket.refs[ref] then
            bucket.refs[ref] = nil
            bucket.count = bucket.count - 1
            if bucket.count == 0 then map[key] = nil end
        end
    end
    for _, version in ipairs(fact.versions or EMPTY) do Project(version.state, Remove) end
end

-- Postings are derived data. A bad or incomplete index can be rebuilt
-- from the version headers without consulting the archive.
function Postings.Validate(journal)
    local index = journal.postings
    if not Ready(index) then return false end
    local entries = 0
    for _, family in ipairs(families) do
        for key, bucket in pairs(index[family]) do
            if (family == "days" and type(key) ~= "number") or (family ~= "days" and type(key) ~= "string")
                or type(bucket) ~= "table" or type(bucket.refs) ~= "table" then return false end
            local count = 0
            for ref, present in pairs(bucket.refs) do
                local fact = journal.facts[ref]
                if present ~= true or not fact or not fact.versions then return false end
                count = count + 1
            end
            if count == 0 or count ~= bucket.count then return false end
            entries = entries + count
        end
    end
    local seen, currentRef, valid = {}, nil, true
    local function Check(family, key)
        local bucket = index[family][key]
        if not bucket or not bucket.refs[currentRef] then valid = false
        elseif not seen[bucket] then
            seen[bucket] = true
            entries = entries - 1
        end
    end
    for ref, fact in pairs(journal.facts) do
        currentRef = ref
        for _, version in ipairs(fact.versions or EMPTY) do Project(version.state, Check) end
        if not valid then return false end
        for bucket in pairs(seen) do seen[bucket] = nil end
    end
    return entries == 0
end

local function Dates(index, first, last)
    local buckets, total = {}, 0
    local function Include(bucket)
        if bucket then
            buckets[#buckets + 1] = bucket.refs
            total = total + bucket.count
        end
    end
    Include(index.long.overlap)
    if last - first < MAX_COVERED_DAYS then
        for offset = 0, last - first do Include(index.days[first + offset]) end
    else
        -- One-sided, very wide and sparse windows are bounded by the stored
        -- day keys even when the caller passed an infinite endpoint.
        for day, bucket in pairs(index.days) do
            if day >= first and day <= last then Include(bucket) end
        end
    end
    return buckets, total
end

function Postings.Candidates(journal, scope)
    local index = journal.postings
    if not scope or not Ready(index) then return end
    local domain = scope.domain and index.domains[scope.domain]
    local subject
    if scope.subject then
        if scope.role then subject = index.roles[Role(scope.subject, scope.role)]
        else subject = index.subjects[scope.subject] end
    end
    if (scope.domain and not domain) or (scope.subject and not subject) then return EMPTY end
    local selectBy = domain
    if subject and (not domain or subject.count < domain.count) then selectBy = subject end
    local first, last = math.floor((scope.from or -math.huge) / DAY), math.floor((scope.to or math.huge) / DAY)
    local dates, count
    if first > -math.huge or last < math.huge then dates, count = Dates(index, first, last) end
    if dates and (not selectBy or count < selectBy.count) then
        local result = {}
        for _, refs in ipairs(dates) do
            for ref in pairs(refs) do
                if (not domain or domain.refs[ref]) and (not subject or subject.refs[ref]) then result[ref] = true end
            end
        end
        return result
    end
    if not selectBy then return end

    local other = domain and subject and (selectBy == domain and subject or domain)
    -- Checking a handful of date buckets against a small subject posting
    -- is cheaper than constructing a large date union.
    if dates and #dates > MAX_COVERED_DAYS then dates = nil end
    if not other and not dates then return selectBy.refs end
    local result = {}
    for ref in pairs(selectBy.refs) do
        if not other or other.refs[ref] then
            if not dates then result[ref] = true
            else
                for _, refs in ipairs(dates) do
                    if refs[ref] then result[ref] = true; break end
                end
            end
        end
    end
    return result
end
