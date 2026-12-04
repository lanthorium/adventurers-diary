-- Capture calls Commit only after the live record and its evidence are stored.
-- The claim is durable; all presentation state lives in the UI for this login.
local _, ns = ...
local L = ns.L
local Memory = {}
ns.Memorable = Memory

local sources = ns.Registry.New({
    what = "Memorable.Register(source, { resolve, qualify })",
    check = function(_, spec)
        return type(spec.resolve) == "function" and type(spec.qualify) == "function"
    end,
})
local COALESCE = 2
local recentCauses, liveStarts, familyLimits = {}, {}, {}

function Memory.Register(source, spec)
    sources:Add(source, spec)
end

function Memory.Resolve(notice)
    if notice.preview then
        return { title = L["A chapter comes to a close"], context = L["Preview of a memorable entry"] }
    end
    local spec = sources:Get(notice.source)
    return spec and spec.resolve(notice.ownerGUID, notice.ref)
end

local function State(owner)
    local all = ns.db.memorable
    local state = all[owner]
    if not state then
        state = { claims = {}, causes = {}, intervals = {}, starts = {}, nextID = 1 }
        all[owner] = state
    end
    return state
end

-- Permanent claims keep their semantic key after a record is trimmed.
-- Per-return claims expire with their pair's cooldown.
function Memory.NewRecordID(owner)
    local state = State(owner)
    local id = state.nextRecordID or 1
    state.nextRecordID = id + 1
    return id
end

local function Prune(state, now, owner)
    for key, claim in pairs(state.claims) do
        if claim.untilAt and (claim.untilAt <= now or (owner and not Memory.Resolve({
            ownerGUID = owner, source = claim.source, ref = claim.ref,
        }))) then state.claims[key] = nil end
    end
    for key, cause in pairs(state.causes) do
        if now - cause.at >= 300 then state.causes[key] = nil end
    end
    for key, interval in pairs(state.intervals) do
        if interval.untilAt <= now or (interval.claim and not state.claims[interval.claim]) then
            state.intervals[key] = nil
        end
    end
end

local function Publish(event, ...)
    -- No presentation callback can interrupt the producer's remaining work.
    local ok, err = pcall(ns.Fire, event, ...)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

function Memory.Commit(source, context)
    local spec = sources:Get(source)
    local owner, occurredAt = context.ownerGUID, context.occurredAt
    if not spec or context.live ~= true or context.baseline or context.imported or context.preview
        or not owner or owner ~= ns.ownGUID or type(occurredAt) ~= "number"
        or type(context.record) ~= "table" or not context.ref then return false end
    local view = spec.resolve(owner, context.ref)
    if not view or view.record ~= context.record then return false end
    local decision = spec.qualify(owner, context.ref, view)
    if not decision then return false end
    local now = ns.Now()
    if occurredAt > now or now - occurredAt >= decision.ttl then return false end

    local state = State(owner)
    Prune(state, now)
    local key = source .. ":" .. decision.key
    if state.claims[key] then return false end
    local intervalKey = decision.intervalKey and (source .. ":" .. decision.intervalKey)
    local interval = intervalKey and state.intervals[intervalKey]
    local causeKey = context.causeKey
    local cause = causeKey and state.causes[causeKey]
    local liveCauses = ns.ListFor(recentCauses, owner)
    for key, readyAt in pairs(liveCauses) do
        if readyAt <= GetTime() then liveCauses[key] = nil end
    end

    local receipt = { noticeID = state.nextID, occurredAt = occurredAt }
    state.nextID = state.nextID + 1
    if decision.retainFor then
        receipt.untilAt = now + decision.retainFor
        receipt.people, receipt.source, receipt.ref = decision.people, source, context.ref
    end
    state.claims[key] = receipt
    -- Some firsts keep evidence that can only be read at the result. Take
    -- that observation once, before coalescing, pacing or presenting a notice.
    if spec.onClaim then spec.onClaim(owner, context.ref, view) end
    if interval then return true end
    -- Reasons that share a cause can compete during its original coalescing
    -- window. A later detector can consume its own claim but cannot replay it.
    if cause and not liveCauses[causeKey] then return true end
    if intervalKey then
        state.intervals[intervalKey] = { untilAt = now + decision.interval, claim = key }
    end
    local readyAt = cause and liveCauses[causeKey] or GetTime() + COALESCE
    if causeKey and not cause then
        liveCauses[causeKey] = readyAt
        state.causes[causeKey] = { at = now }
    end
    local notice = {
        version = 1, ownerGUID = owner, source = source, ref = context.ref, noticeID = receipt.noticeID,
        causeKey = causeKey, semanticKey = key, occurredAt = occurredAt, readyAt = readyAt,
        expiresAt = occurredAt + decision.ttl, expiresOn = GetTime() + decision.ttl - (now - occurredAt),
        priority = decision.family, people = decision.people,
        familyInterval = not intervalKey and decision.interval or nil,
    }
    Publish("SD_MEMORY_COMMITTED", notice)
    return true, notice
end

-- Use server-time receipts across reload, then a monotonic clock for this
-- login's pacing. A future receipt after a clock correction counts as new.
local function Starts(owner)
    if not liveStarts[owner] then
        local starts, wall, now = {}, ns.Now(), GetTime()
        for i, at in ipairs(State(owner).starts) do starts[i] = now - math.max(0, wall - at) end
        table.sort(starts)
        liveStarts[owner] = starts
    end
    return liveStarts[owner]
end

local function AddStart(starts, now)
    starts[#starts + 1] = now
    if #starts > 2 then table.remove(starts, 1) end
end

function Memory.Started(notice)
    local owner = notice.ownerGUID
    AddStart(Starts(owner), GetTime())
    local state = State(owner)
    AddStart(state.starts, ns.Now())
    if notice.familyInterval then
        local key = notice.source .. ":family"
        state.intervals[key] = { untilAt = ns.Now() + notice.familyInterval }
        ns.ListFor(familyLimits, owner)[key] = GetTime() + notice.familyInterval
    end
end

function Memory.FamilyLimited(notice)
    if not notice.familyInterval then return false end
    local owner, key = notice.ownerGUID, notice.source .. ":family"
    local limits = ns.ListFor(familyLimits, owner)
    if not limits[key] then
        local interval = State(owner).intervals[key]
        local remaining = interval and math.max(0, math.min(notice.familyInterval, interval.untilAt - ns.Now())) or 0
        limits[key] = GetTime() + remaining
    end
    return GetTime() < limits[key]
end

function Memory.PacingDelay(owner)
    local now = GetTime()
    local starts = Starts(owner)
    return math.max(0, starts[#starts] and starts[#starts] + 90 - now or 0,
        #starts == 2 and starts[1] + 600 - now or 0)
end

function Memory.Invalidate()
    for owner, state in pairs(ns.db.memorable) do Prune(state, ns.Now(), owner) end
    Publish("SD_MEMORABLE_INVALIDATED")
end

local function Names(record, guid)
    for _, person in ipairs(record.people or {}) do
        if person == guid then return true end
    end
    return false
end

function Memory.Involves(notice, guid)
    return notice.ownerGUID == guid or Names(notice, guid)
end

ns.RegisterStore("memorable entries", function(guid)
    if guid then
        ns.db.memorable[guid] = nil
        recentCauses[guid], liveStarts[guid], familyLimits[guid] = nil, nil, nil
        for owner, state in pairs(ns.db.memorable) do
            for key, record in pairs(state.claims) do
                if Names(record, guid) then state.claims[key] = nil end
            end
            Prune(state, ns.Now(), owner)
        end
    else
        recentCauses, liveStarts, familyLimits = {}, {}, {}
    end
    Publish("SD_MEMORABLE_INVALIDATED", guid, guid == nil)
end)

ns.On("PLAYER_LOGIN", function()
    for owner, state in pairs(ns.db.memorable) do Prune(state, ns.Now(), owner) end
end)
