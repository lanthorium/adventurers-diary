-- A reading index over observations already kept by the diary. Providers
-- supply wording and category, while the index applies visibility and order.
local _, ns = ...
local Journey, History, L, Fmt = ns.Journey, ns.History, ns.L, ns.Fmt
local Milestones, providers = {}, {}
ns.Milestones = Milestones

-- A provider calls add(record, category, describe, key, at). Describe receives
-- the visible record and may return a more specific category with its label.
-- The key identifies older records that predate stable source IDs. At
-- defaults to the record's observed time.
function Milestones.Register(domain, gather)
    providers[domain] = gather
end

function Milestones.RegisterList(domain, category, describe)
    Milestones.Register(domain, function(journey, add)
        for i, record in pairs(Journey.List(journey, domain)) do
            add(record, category, describe, i)
        end
    end)
end

function Milestones.Entries(owner)
    local entries = {}
    if not ns.history or ns.dbReadOnly or not ns.SafeGUID(owner) then return entries end
    local journey = Journey.For(owner)
    for domain, gather in pairs(providers) do
        gather(journey, function(record, category, describe, key, at)
            if type(record) ~= "table" or record.hidden or record.inserted or record.customOf then return end
            local ref = History.Ref(record, domain)
            if ref and History.IsErased(owner, ref) then return end
            if record.custom and type(record.custom) ~= "table" then return end
            local visible = ns.Custom.Read(record)
            if not visible then return end
            at = at or visible.t
            if type(at) ~= "number" or not (at >= 0 and at < math.huge) then return end
            local words, specificCategory = describe(visible, key, owner)
            words = ns.Diary.Clean(words, 240)
            if not words then return end
            entries[#entries + 1] = { key = domain .. ":" .. (ref or tostring(key)), ref = ref, at = at, words = words,
                category = specificCategory or category }
        end, owner)
    end
    table.sort(entries, function(a, b)
        if a.at ~= b.at then return a.at > b.at end
        return a.key < b.key
    end)
    return entries
end

local function Level(_, level)
    return Fmt(L["Reached level %d"], level)
end

Milestones.Register("levels", function(journey, add)
    for level, pin in pairs(journey and journey.levels or {}) do
        if type(level) == "number" and level >= 2 and level % 1 == 0 and type(pin) == "table" then
            add(pin, L["Character"], Level, level, pin.at)
        end
    end
end)

local function Clear(record)
    local wing = record.wing and ns.Dungeons.Name(record.instanceID, record.wing)
    local name = ns.Diary.Clean(wing or record.name, 160)
    if name then return Fmt(L["First recorded clear of %s"], name) end
end

local function ConfirmedClear(visit)
    local dungeons, id = ns.Dungeons, visit.instanceID
    local killed, total = {}, 0
    for _, boss in ipairs(dungeons.Killed(visit)) do
        if not (visit.inferred and visit.inferred[boss.name]) then killed[boss.name] = true end
    end
    for _, boss in ipairs(dungeons.Bosses(id, visit.difficultyID, visit.wing)) do
        if dungeons.Counts(id, boss) then
            if not killed[boss.name] then return false end
            total = total + 1
        end
    end
    return total > 0 and total >= (visit.bossTotal or 0)
end

-- A full counted boss roster establishes a clear. Merely leaving the
-- dungeon or inferred progress does not qualify.
Milestones.Register("visits", function(_, add, owner)
    local first = {}
    for _, visit in ipairs(ns.Instances.All()) do
        local id, ended = visit.instanceID, visit.endedAt
        local key = tostring(id) .. ":" .. tostring(visit.wing or "")
        local prior = first[key]
        if visit.me == owner and (visit.instanceType == "party" or visit.instanceType == "raid") and ns.JourneyID(id)
            and type(visit.startedAt) == "number" and type(ended) == "number" and ended >= visit.startedAt
            and ended < math.huge and ns.JourneyID(visit.id)
            and (not prior or ended < prior.endedAt or (ended == prior.endedAt and visit.id < prior.id)) then
            if ConfirmedClear(visit) then first[key] = visit end
        end
    end
    for id, visit in pairs(first) do
        add(visit, L["Dungeons and raids"], Clear, id, visit.endedAt)
    end
end)

local function Victory(record)
    local name = ns.Diary.Clean(record.mapName, 160)
    if name then return Fmt(L["First recorded victory in %s"], name) end
end

Milestones.Register("matches", function(_, add, owner)
    local first = {}
    for _, match in ipairs(ns.Matches.All(owner)) do
        local at = match.completeAt or match.endedAt
        local map, prior = match.map, first[match.map]
        if (match.state == "complete" or match.state == "noboard") and ns.JourneyID(map)
            and (match.winner == 0 or match.winner == 1) and ns.Matches.Won(match)
            and type(at) == "number" and type(match.startedAt) == "number" and at >= match.startedAt and at < math.huge
            and (not prior or at < prior.at) then
            first[map] = { match = match, at = at }
        end
    end
    for map, win in pairs(first) do add(win.match, L["PvP"], Victory, map, win.at) end
end)

-- Watch a shared collection from an observed empty state. read() returns
-- the number owned (2 can stand for several), or nil if unreadable. With
-- exactly one owned it also returns that entry's ID and readable metadata.
-- The feature supplies its record because a collection event gives no actor
-- or place. Confirmations are discarded across world and recording gaps.
function Milestones.WatchCollection(event, spec)
    if C_EventUtils and C_EventUtils.IsEventValid and not C_EventUtils.IsEventValid(event) then return end
    local settled, baseline
    local function Live()
        return settled and not ns.dbReadOnly and Journey.Kept() or nil
    end
    local function Reset()
        local journey = Live()
        baseline = journey and not spec.recorded(journey) and spec.read() == 0 and { journey = journey } or nil
    end
    local function Leave() settled, baseline = nil, nil end
    local function Confirm(snapshot, ticket, retries)
        if baseline ~= snapshot or ticket ~= snapshot.addition or snapshot.journey ~= Live() then return end
        local count, id, data = spec.read()
        if (count and count > 1) or (id and id ~= ticket.id) then
            baseline = nil
        elseif id and data then
            Journey.Append(snapshot.journey, spec.list, spec.record(id, data, ticket.at), {})
            baseline = nil
        elseif retries > 0 then
            ns.After(0.5, function() Confirm(snapshot, ticket, retries - 1) end)
        else
            baseline = nil
        end
    end
    ns.On(event, function(_, value)
        local id = spec.id(value)
        if not id or not baseline or baseline.journey ~= Live() then return end
        local pending = baseline.addition
        if pending then
            if pending.id ~= id then baseline = nil end
            return
        end
        local ticket = { at = ns.Now(), id = id }
        baseline.addition = ticket
        Confirm(baseline, ticket, 3)
    end)
    ns.On("PLAYER_ENTERING_WORLD", Leave)
    ns.On("PLAYER_LEAVING_WORLD", Leave)
    ns.On("PLAYER_LOGOUT", Leave)
    ns.On("SD_WORLD_SETTLED", function() settled = true; Reset() end)
    ns.On("SD_ROUTE_RESUMED", function() if not baseline then Reset() end end)
    ns.On("SD_SETTING_CHANGED", function(_, key) if key == "keepRoute" then Reset() end end)
end
