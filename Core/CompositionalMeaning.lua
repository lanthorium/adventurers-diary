-- SPDX-License-Identifier: GPL-3.0-or-later
-- Ephemeral, owner-scoped meanings. Retained history remains authoritative.
-- No prose, feature names, SavedVariables, timers or hidden reader state here.
local _, ns = ...
local M = { version = 1 }
ns.CompositionalMeaning = M
local projectors, names = {}, {}
M.limits = { beats = 256, assertions = 8, preparedAssertions = 16, providers = 16, sources = 24,
    candidates = 96, beam = 3, sentenceClauses = 3, sentenceBytes = 260 }

local function Finite(n)
    return type(n) == "number" and n == n and n > -math.huge and n < math.huge
end
M.Finite = Finite

local function Copy(t)
    local out = {}
    for k, v in pairs(t or {}) do out[k] = v end
    return out
end
M.Copy = Copy

function M.Register(name, project)
    assert(type(name) == "string" and name ~= "" and not names[name], "Duplicate meaning provider")
    assert(type(project) == "function" and #projectors < M.limits.providers, "Invalid meaning provider")
    names[name] = true
    projectors[#projectors + 1] = { name = name, project = project }
end

-- A provider accepts a complete beat, not a recognisable phrase inside it.
-- It returns nil when it cannot account for every narrated claim in that beat.
function M.Project(beat, scope)
    for _, provider in ipairs(projectors) do
        local facts = provider.project(beat, scope)
        if facts then
            if type(facts) ~= "table" or #facts < 1 or #facts > M.limits.assertions then return nil, "provider-size" end
            for _, fact in ipairs(facts) do
                local valid, why = M.Valid(fact, scope)
                if not valid then return nil, why end
                fact.beat, fact.provider = beat, provider.name
            end
            return facts
        end
    end
    return nil, "unsupported"
end

-- A source is an exact existing history record, or an upstream retained ref.
-- Field projections are left to PublishedBook.Claims, not copied into a new store.
function M.Valid(f, scope)
    if type(f) ~= "table" or type(f.id) ~= "string" or f.id == ""
        or type(f.predicate) ~= "string" or type(f.verb) ~= "string"
        or type(f.actor) ~= "string" or f.actor ~= scope.owner then return false, "identity" end
    if not (Finite(f.at) and Finite(f.startAt) and f.startAt <= f.at
        and f.startAt >= scope.from and f.at < scope.to) then return false, "time" end
    if f.knowledgeAt and (not Finite(f.knowledgeAt) or f.knowledgeAt > scope.knowledgeAt) then
        return false, "future-knowledge"
    end
    if type(f.sources) ~= "table" or #f.sources == 0 or #f.sources > M.limits.sources then return false, "sources" end
    for _, source in ipairs(f.sources) do
        if type(source) ~= "table" or not (type(source.record) == "table" or type(source.ref) == "string")
            or type(source.fields) ~= "table" or #source.fields == 0 then return false, "binding" end
        local r = source.record
        if r and (r.custom or r.customOf or r.inserted or r.me and r.me ~= scope.owner) then return false, "ownership-or-authorship" end
    end
    if type(f.object) ~= "table" or type(f.object.id) ~= "string"
        or type(f.object.label) ~= "string" or f.object.label == "" or #f.object.label > 180 then return false, "object" end
    local recipient = f.recipient
    if recipient ~= nil and (type(recipient) ~= "table" or type(recipient.id) ~= "string" or recipient.id == ""
        or type(recipient.label) ~= "string" or recipient.label == "" or #recipient.label > 180
        or recipient.label:find("[\r\n]")) then return false, "recipient" end
    local q = f.object.quantity
    if q ~= nil and not (Finite(q) and q >= 1 and q % 1 == 0 and q <= 1000000) then return false, "quantity" end
    if not f.location or not f.location.mapID or type(f.location.subZone) ~= "string"
        or f.location.subZone == "" then return false, "location" end
    return true
end

-- Fingerprint only the semantic contract, not pointer addresses or table order.
-- Conflicting projections of one assertion fence the entire local run.
function M.Fingerprint(f)
    local o, p = f.object, f.location
    return table.concat({ f.predicate, f.verb, f.actor, tostring(f.startAt), tostring(f.at),
        o.id, o.label, tostring(o.quantity or ""), tostring(o.mode or ""),
        tostring(p.mapID), p.subZone, tostring(f.aggregate or ""), tostring(f.role or ""),
        tostring(f.qualifier or ""), f.recipient and f.recipient.id or "",
        f.recipient and f.recipient.label or "" }, "\0")
end

function M.Deduplicate(facts)
    local out, seen = {}, {}
    for _, f in ipairs(facts) do
        local key, signature = f.actor .. "\0" .. f.id, M.Fingerprint(f)
        local previous = seen[key]
        if previous and previous ~= signature then return nil, "conflicting-identity" end
        if not previous then
            out[#out + 1], seen[key] = f, signature
        end
    end
    return out
end

local function Compatible(a, b)
    if a.verb ~= b.verb or a.actor ~= b.actor or a.aggregate ~= b.aggregate
        or a.aggregate == nil or a.salient or b.salient then return false end
    local ar, br = a.recipient, b.recipient
    local sameRecipient = not ar and not br or ar and br and ar.id == br.id and ar.label == br.label
    return sameRecipient and a.object.mode == b.object.mode and a.qualifier == b.qualifier
end

-- Aggregate adjacent compatible meanings, never cross an independent action.
-- Sets preserve kind identity; sums require the same exact product kind.
function M.Aggregate(facts, enabled)
    local units = {}
    for _, f in ipairs(facts) do
        local u = units[#units]
        local prior = u and u.facts[#u.facts]
        if enabled ~= false and prior and Compatible(prior, f) and #u.facts < M.limits.assertions then
            local o = u.objects[#u.objects]
            if f.aggregate == "sum" and o.id == f.object.id and o.label == f.object.label then
                o.quantity = o.quantity + f.object.quantity
                u.facts[#u.facts + 1] = f
                u.at = math.max(u.at, f.at)
            elseif f.aggregate == "set" then
                local found
                for _, object in ipairs(u.objects) do if object.id == f.object.id then found = object; break end end
                if found and found.label ~= f.object.label then return nil, "conflicting-label" end
                if not found then u.objects[#u.objects + 1] = Copy(f.object) end
                u.facts[#u.facts + 1], u.at = f, math.max(u.at, f.at)
            else
                u = nil
            end
        else
            u = nil
        end
        if not u then
            units[#units + 1] = { verb = f.verb, actor = f.actor, objects = { Copy(f.object) }, facts = { f },
                startAt = f.startAt, at = f.at, salience = f.salience or 0, role = f.role,
                recipient = f.recipient and Copy(f.recipient) or nil }
        end
    end
    return units
end

-- Relation licenses are separate from soft editorial preferences. Co-location
-- licenses a frame, not causation, collaboration, uninterrupted work or purpose.
function M.Licenses(units, stop)
    local licenses = { frame = stop ~= nil, coordinate = stop ~= nil }
    local same, ordered = true, true
    for i, unit in ipairs(units) do
        same = same and unit.actor == units[1].actor
        if i > 1 then ordered = ordered and units[i - 1].at < unit.startAt end
    end
    licenses.coordinate = licenses.coordinate and same
    licenses.after = licenses.frame and same and ordered and #units >= 2 and #units <= 3
    -- These relations deliberately have no automatic proximity-based inference.
    licenses.because, licenses.purpose, licenses["while"], licenses.we = false, false, false, false
    return licenses
end
