-- Sittings: the user's own play sessions, a character's evenings at the
-- game (.claude/sittings-plan.md). Not Core/Sessions.lua's together
-- sessions, which are time spent with someone from the diary.
--
-- A sitting is present time with no gap of an hour or more (GAP) in it.
-- Present means in the world and not AFK: dead, in a battleground or on a
-- loading screen is still at the game, so a long one never splits an
-- evening. A /reload, a relog or a disconnect inside the hour carries on.
-- An AFK night with the client open, or a logout, ends it.
--
-- The route capture's tick is the heartbeat (Capture/Journey.lua calls
-- Note after its AFK check), so sittings are kept while the route is.
--
-- db.journey[charGUID].sittings = { "from;to;id;entryID", ... }, oldest
-- first, one line a sitting like the route's segments (JRN-19's storage
-- reasoning). The last line is the one being played or the one that ended
-- last; a tick more than GAP after its `to` starts a new line, so there is
-- no open flag to settle. Diary schema 5 (Core/DB.lua) filled the list once
-- from the route's gaps for a road kept before (FromRoute); a route with no
-- list (/sd testdata's, an older test's) is read the same way.

local addonName, ns = ...

local Sittings = {}
ns.Sittings = Sittings

Sittings.GAP = 60 * 60

local function Pack(from, to, id, entryID, inferred)
    local time = ("%.0f;%.0f"):format(from, to)
    if not (id and entryID) then return time end
    return ("%s;%.0f;%.0f%s"):format(time, id, entryID, inferred and ";i" or "")
end

local function Unpack(line)
    if type(line) ~= "string" then return end
    local from, to, id, entryID, inferred = line:match("^(%d+);(%d+);(%d+);(%d+)(;?i?)$")
    if not from then from, to = line:match("^(%d+);(%d+)$") end
    from, to = tonumber(from), tonumber(to)
    if not from or not to or to < from or to == math.huge then return end
    return from, to, ns.JourneyID(tonumber(id)), ns.JourneyID(tonumber(entryID)), inferred == ";i"
end

-- Decoded once and kept (weakly, by record) while the saved list is
-- the same, as Journey.Segments keeps the segments.
local decoded = setmetatable({}, { __mode = "k" })

-- The sittings the route shows: segments no further than GAP apart are
-- one sitting. Pauses inside (AFK, death, a battleground) leave the same
-- gap as a logout, so a past sitting may split where a present one would
-- not; nothing better is known of the time before the list was kept.
function Sittings.FromRoute(j)
    local list = {}
    local segments = j and ns.Journey and ns.Journey.All(j) or {}
    local cur
    for _, seg in ipairs(segments) do
        local from = seg.from
        if type(from) == "number" and from >= 0 and from < math.huge then
            local to = math.max(type(seg.to) == "number" and seg.to or from, from)
            if cur and from - cur.to <= Sittings.GAP then
                if to > cur.to then cur.to = to end
            else
                cur = { from = from, to = to, inferred = true }
                list[#list + 1] = cur
            end
        end
    end
    return list
end

-- The lines FromRoute's list is saved as.
function Sittings.Lines(list)
    local lines = {}
    for i, s in ipairs(list) do lines[i] = Pack(s.from, s.to, s.id, s.entryID, s.inferred) end
    return lines
end

function Sittings.PrepareIDs(j)
    if j.sittings == nil then
        -- Preserve which intervals were inferred even in a partial migration.
        j.sittings = Sittings.Lines(Sittings.FromRoute(j))
        j.sittingsInferred = true
    end
end

function Sittings.VisitIDs(j, rewrite)
    if type(j.sittings) ~= "table" then return end
    for i, line in ipairs(j.sittings) do
        local from, to, id, entryID, inferred = Unpack(line)
        if from then
            local sid, eid = rewrite(id), rewrite(entryID)
            if sid ~= id or eid ~= entryID then
                j.sittings[i] = Pack(from, to, sid, eid, inferred or j.sittingsInferred)
                decoded[j] = nil
            end
        end
    end
end

-- Every recorded sitting, in order. Legacy previews carry an ordinal and
-- no durable reference until written into the owning diary's route.
function Sittings.List(j)
    if not j then return {} end
    local raw = j.sittings
    if type(raw) ~= "table" then
        local list = Sittings.FromRoute(j)
        for i, s in ipairs(list) do s.ordinal = i end
        return list
    end
    local hit = decoded[j]
    if hit and hit.raw == raw and hit.n == #raw and hit.last == raw[#raw] then return hit.list end
    local list = {}
    for i = 1, #raw do
        local from, to, id, entryID, inferred = Unpack(raw[i])
        if from then
            list[#list + 1] = { from = from, to = to, id = id, entryID = entryID,
                ordinal = #list + 1, inferred = inferred or j.sittingsInferred }
        end
    end
    decoded[j] = { raw = raw, n = #raw, last = raw[#raw], list = list }
    return list
end

-- The sitting holding `t`, or nil.
function Sittings.At(j, t)
    for _, s in ipairs(Sittings.List(j)) do
        if s.from <= t and t <= s.to then return s end
    end
    return nil
end

-- The heartbeat: the user is at the game at `now`. Extends the last
-- sitting, or starts one after the gap. A route without the list (kept
-- before it, if the migration has not met it) is filled from the route
-- first.
function Sittings.Note(j, now)
    if not j then return end
    if j.sittings == nil then
        local prior = Sittings.FromRoute(j)
        for _, sitting in ipairs(prior) do
            sitting.id, sitting.entryID = ns.Journey.NewID(j), ns.Journey.NewID(j)
        end
        j.sittings = Sittings.Lines(prior)
    end
    local raw = j.sittings
    if type(raw) ~= "table" then return end
    local from, to, id, entryID, inferred
    local i = #raw
    while i > 0 do
        from, to, id, entryID, inferred = Unpack(raw[i])
        if from then break end
        i = i - 1
    end
    if from and now >= to and now - to <= Sittings.GAP then
        raw[i] = Pack(from, now, id or ns.Journey.NewID(j), entryID or ns.Journey.NewID(j), inferred)
        decoded[j] = nil
        if not id or not entryID then ns.Journey.Touch() end
    elseif not from or now > to then
        raw[#raw + 1] = Pack(now, now, ns.Journey.NewID(j), ns.Journey.NewID(j))
        ns.Journey.Touch()
    end
end
