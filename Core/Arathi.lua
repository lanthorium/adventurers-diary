-- Arathi adds optional observations to the existing match record. A place
-- is a named base the client reported for the player, not a guessed route.
local _, ns = ...
local Matches = ns.Matches
local Arathi = { INSTANCE = 529, MAP = 1461 }
ns.Arathi = Arathi

-- The client's five adjacent POI states start one ID before each of these.
-- The coordinates arrange the five known bases on the diary's schematic.
Arathi.BASES = {
    { poi = 1610, x = 0.30, y = 0.18 }, -- Stables
    { poi = 1615, x = 0.52, y = 0.51 }, -- Blacksmith
    { poi = 1620, x = 0.34, y = 0.71 }, -- Lumber Mill
    { poi = 1625, x = 0.76, y = 0.24 }, -- Gold Mine
    { poi = 1630, x = 0.72, y = 0.82 }, -- Farm
}

function Arathi.POI(id)
    if type(id) ~= "number" then return end
    for i, base in ipairs(Arathi.BASES) do
        local state = id - base.poi + 1
        if state >= 0 and state <= 4 then return i, state end
    end
end

local function Data(match)
    if not match.arathi then match.arathi = { bases = {}, changes = {}, places = {} } end
    return match.arathi
end

function Arathi.Has(match)
    return match and match.map == Arathi.INSTANCE
end

function Arathi.Live()
    local match = Matches.Current()
    if Arathi.Has(match) and match.me == ns.ownGUID and not match.completeAt and ns.InBattleground() then return match end
end

function Arathi.Changed(match)
    if Arathi.Has(match) then ns.Fire("SD_MATCH_ARATHI_CHANGED", match.id) end
end

-- An initial reading is useful, but it does not establish a capture.
function Arathi.Base(match, now, index, state, name)
    local data = Data(match)
    local base = data.bases[index]
    if not base then base = {}; data.bases[index] = base end
    local changed = false
    if type(name) == "string" and name ~= "" and name ~= base.name then
        base.name, changed = name, true
    end
    if base.state == state then return changed end
    if #data.changes < 300 then
        data.changes[#data.changes + 1] = { t = Matches.Rel(match, now), base = index, state = state,
            initial = base.state == nil }
    end
    base.state = state
    return true
end

-- Join nearby reads of the same subzone, allowing a missed two-second poll.
-- A loading or reload gap leaves the location unknown until another read.
local PLACE_GAP = 5
function Arathi.Place(match, now, index)
    if not match.arathi and not index then return end
    local data = Data(match)
    local last = data.places[#data.places]
    index = index or 0
    local t = Matches.Rel(match, now)
    if not last and index == 0 then return end
    if last and index == last.base then
        if index == 0 then return end
        if t - (last.seen or last.t) <= PLACE_GAP then
            last.seen = t
            return
        end
    end
    if #data.places < 400 then
        data.places[#data.places + 1] = { t = t, base = index }
    elseif not data.placeCutoff then
        data.placeCutoff = t
    end
end

local function At(data, t)
    if data.placeCutoff and t >= data.placeCutoff then return end
    for i = #data.places, 1, -1 do
        local place = data.places[i]
        if place.t <= t then
            if place.base ~= 0 and t <= (place.seen or place.t) + PLACE_GAP then return place.base end
            return
        end
    end
end

-- Read both new and older matches. Existing fights and deaths still appear
-- on the page even if there is no evidence of where they happened.
function Arathi.View(match)
    local data = match.arathi or { bases = {}, changes = {}, places = {} }
    local view = { bases = {}, events = {} }
    local function Add(event)
        view.events[#view.events + 1] = event
        event.order = #view.events
    end
    for i in ipairs(Arathi.BASES) do
        local base = data.bases[i] or {}
        view.bases[i] = { name = base.name, state = base.state, fights = 0, deaths = 0 }
    end
    for _, change in ipairs(data.changes) do
        Add({ kind = "base", t = change.t, base = change.base, state = change.state, initial = change.initial })
    end
    for _, fight in ipairs(Matches.Fights(match)) do
        local base = At(data, fight.t)
        if base then view.bases[base].fights = view.bases[base].fights + 1 end
        Add({ kind = "fight", t = fight.t, base = base, duration = fight.dur })
    end
    for i, at in ipairs(match.deaths or {}) do
        local t = Matches.Rel(match, at)
        local base = At(data, t)
        if base then view.bases[base].deaths = view.bases[base].deaths + 1 end
        Add({ kind = "death", t = t, base = base, killer = match.killers and match.killers[i] })
    end
    table.sort(view.events, function(a, b)
        if a.t == b.t then return a.order < b.order end
        return a.t < b.t
    end)
    return view
end
