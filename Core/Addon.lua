-- Namespace bootstrap. Every file in the TOC receives this table as its
-- second vararg, so nothing is exported into _G except what the TOC needs.

local addonName, ns = ...

ns.addonName = addonName
ns.version = C_AddOns and C_AddOns.GetAddOnMetadata(addonName, "Version") or "0.0.0"

-- Hooks for the smoke tests, which have no frames, menus or trade window to
-- drive. Nothing in the addon reads from here; keeping them in one place
-- means a test-only function never passes for part of the API.
ns._test = {}

local CHAT_PREFIX = "|cff7db8ffAdventurers Diary|r "

function ns.Print(msg, ...)
    if select("#", ...) > 0 then
        msg = msg:format(...)
    end
    DEFAULT_CHAT_FRAME:AddMessage(CHAT_PREFIX .. msg)
end

-- Whether debug output is on (/sd debug). It also decides whether /sd help
-- lists the development commands.
function ns.DebugOn()
    return (ns.db and ns.db.settings.debug) and true or false
end

function ns.Debug(msg, ...)
    if not ns.DebugOn() then return end
    if select("#", ...) > 0 then
        msg = msg:format(...)
    end
    DEFAULT_CHAT_FRAME:AddMessage(CHAT_PREFIX .. "|cff808080" .. msg .. "|r")
end

-- Secret-value safety (NFR-4, INT-5).
--
-- A secret must never be compared, boolean-tested, used as a table key or
-- written to SavedVariables. Every read of a value that the API can guard
-- goes through one of these two helpers first: IsSecret answers the question
-- without touching the value, Plain hands back a usable substitute.

local issecretvalue = issecretvalue

function ns.IsSecret(value)
    if not issecretvalue then return false end
    return issecretvalue(value)
end

-- Returns `value` when it is safe to use, otherwise `fallback` (nil by default).
function ns.Plain(value, fallback)
    if issecretvalue and issecretvalue(value) then
        return fallback
    end
    return value
end

-- A hunter's Feign Death fires PLAYER_DEAD (and UNIT_DIED for a group
-- member) like a real death (issue #33): every death handler asks this
-- first. `unit` is a unit token, or a GUID for one that UNIT_DIED gives
-- (no token for it: not feigning, as far as can be told).
function ns.Feigning(unit)
    if type(unit) == "string" and unit:find("-", 1, true) then
        unit = UnitTokenFromGUID and ns.Plain(UnitTokenFromGUID(unit)) or nil
    end
    if not unit or not UnitIsFeignDeath then return false end
    return ns.Plain(UnitIsFeignDeath(unit)) == true
end

-- `text` in at most `limit` bytes, never through the middle of a UTF-8
-- character: a cut that lands on a continuation byte steps back to its start.
function ns.CutBytes(text, limit)
    if #text <= limit then return text end
    local stop = limit
    while stop > 0 do
        local byte = text:byte(stop + 1)
        if byte < 0x80 or byte >= 0xC0 then break end
        stop = stop - 1
    end
    return text:sub(1, stop)
end

-- DAT-4: one clock for everything that gets stored.
function ns.Now()
    return GetServerTime()
end

ns.DAY = 24 * 60 * 60

-- Convert the local calendar date back to a timestamp so midnight uses its
-- own UTC offset, including on days with 23 or 25 hours.
function ns.DayStart(t, days)
    local d = date("*t", t)
    days = days or 0
    local midnight = (time or os.time)({ year = d.year, month = d.month, day = d.day + days, hour = 0 })
    -- Some runtimes cannot construct the local midnight around the Unix epoch.
    return midnight or t - (d.hour * 3600 + d.min * 60 + d.sec) + days * ns.DAY
end

-- The data version: a counter that moves on every write the derived views
-- read (diary edits, sessions, a diary entry's rows, a rename). Whatever is
-- built from the stores -- People's index today -- keeps the version it was
-- built at and rebuilds when that differs, so no write has to know who caches
-- what, and a read after no write rebuilds nothing. In memory only: a fresh
-- load has no cache to be stale.
--
-- Here rather than in Events.lua because the stores that call it load first.
ns.dataVersion = 0

function ns.Touch()
    ns.dataVersion = ns.dataVersion + 1
end

-- Live relationship facts can change before they are retained in history.
-- Diary edits and unrelated capture do not invalidate that evidence.
ns.relationshipVersion = 0

function ns.TouchRelationshipEvidence()
    ns.relationshipVersion = ns.relationshipVersion + 1
    ns.Touch()
end

-- Moves when anyone at all is seen anew or dealt with, diary or not: what
-- can make a stranger matter (JRN-23). Kept apart from the data version so
-- the People index does not rebuild for every passer-by.
ns.seenVersion = 0

function ns.TouchSeen()
    ns.seenVersion = ns.seenVersion + 1
end

-- How many keys a table has. The stores are keyed by GUID or id, so `#`
-- says nothing about them.
function ns.CountKeys(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

-- The list a per-GUID store keeps under `key`, created empty on first use.
-- The buffer, the sightings and "seen around" are all { [guid] = { ... } },
-- and a GUID with nothing on record has no key at all.
function ns.ListFor(store, key)
    local list = store[key]
    if not list then
        list = {}
        store[key] = list
    end
    return list
end

-- PRV-3: every store that holds something about other players registers
-- how to forget one of them (`guid`) or everyone (nil). Characters.Forget
-- and WipeData both walk this one list, so a store added later is forgotten
-- by both or by neither -- never by one and not the other.
local stores = {}
local pending = setmetatable({}, { __mode = "k" })

function ns.RegisterStore(name, forget, prepareForget)
    stores[#stores + 1] = { name = name, forget = forget, prepareForget = prepareForget }
end

-- Capture context from the intact stores before any deletion. Deletion
-- runs in load order. Retrying a failed stage keeps both the original
-- context and the work already completed by its predecessors.
function ns.ForgetEverywhere(guid)
    local book = ns.history
    if not book or ns.dbReadOnly then return false end
    local plan = pending[book]
    if plan and (plan.guid ~= guid or plan.running) then return false, "pending" end
    if not plan then
        plan = { guid = guid, context = {}, next = 1 }
        pending[book] = plan
    end
    plan.running = true
    local function Interrupted(store)
        plan.running = false
        ns.Debug("forget interrupted in %s", store.name)
        return false
    end
    if not plan.prepared then
        if guid then
            for i, store in ipairs(stores) do
                if store.prepareForget then
                    local ok, context = pcall(store.prepareForget, guid)
                    if not ok then return Interrupted(store) end
                    plan.context[i] = context
                end
            end
        end
        plan.prepared = true
    end
    for i = plan.next, #stores do
        local store = stores[i]
        if not pcall(store.forget, guid, plan.context[i]) then return Interrupted(store) end
        plan.next = i + 1
    end
    pending[book] = nil
    return true
end

function ns.RetryForget(wipeOnly)
    local plan = pending[ns.history]
    if not plan or wipeOnly and plan.guid then return end
    local complete = ns.ForgetEverywhere(plan.guid)
    ns.Touch()
    return complete
end

function ns.ReportIncompleteForget(reason)
    if reason == "pending" then
        ns.Print(ns.L["finish the earlier deletion with /sd forget, then try this one again."])
    else
        ns.Print(ns.L["deletion is incomplete. Type /sd forget to retry before reloading."])
    end
end
