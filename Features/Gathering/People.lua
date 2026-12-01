-- A name at a node is an eyewitness note. Nearby people are suggestions
-- for the picker and never become the author of a gathering deed.
local _, ns = ...
local G, Journey = ns.Gathering, ns.Journey
local WINDOW, MAX_CHOICES = 30, 20
local SKILLS = { mining = true, herbalism = true }
local REASONS = { busy = true, depleted = true, witnessed = true }
local nearby = setmetatable({}, { __mode = "k" })

local function VisiblePeople(add)
    local seen = {}
    local function Read(unit)
        local guid = ns.PlayerGUIDFromUnit(unit, { visible = true })
        if guid and not seen[guid] then
            seen[guid] = true
            ns.Characters.ObserveUnit(unit)
            return add(guid)
        end
    end
    for _, unit in ipairs({ "target", "mouseover", "focus" }) do
        if Read(unit) then return end
    end
    ns.Units.Each(ns.Units.Plates, Read)
end

function G.CaptureNearby(source)
    if not ns.Setting("detectSightings") or ns.SightingCapture.State() ~= "active" then return end
    local guids = {}
    VisiblePeople(function(guid)
        guids[#guids + 1] = guid
        if #guids == MAX_CHOICES then return true end
    end)
    if #guids > 0 then nearby[source] = guids end
end

ns.On("SD_MARK_MOMENT_CONTEXT", function(_, _, marker) G.CaptureNearby(marker) end)
local function ClearNearby() wipe(nearby) end
ns.On("SD_SIGHTINGS_CLEARED", ClearNearby)
ns.On("SD_SETTING_CHANGED", function(_, key, value)
    if key == "detectSightings" and not value then ClearNearby() end
end)
ns.RegisterStore("gathering nearby choices", function(guid)
    if not guid then return ClearNearby() end
    for _, guids in pairs(nearby) do
        for i = #guids, 1, -1 do
            if guids[i] == guid then table.remove(guids, i) end
        end
    end
end)

local function Entry(rec, node, fact)
    return { node = node, at = fact.at, reason = fact.reason, guid = fact.guid,
        skill = rec.skill, rec = rec, subject = fact.subject or rec.subject,
        mapID = fact.mapID or rec.mapID, x = fact.x or rec.x, y = fact.y or rec.y,
        subZone = fact.subZone or rec.subZone }
end

local function Earlier(a, b)
    if a.at ~= b.at then return a.at < b.at end
    return a.node < b.node
end

function G.ContestEntries(rec)
    local entries = {}
    for node, fact in pairs(rec and rec.contests or {}) do
        if REASONS[fact.reason] and (fact.reason ~= "witnessed" or fact.guid) then
            entries[#entries + 1] = Entry(rec, node, fact)
        end
    end
    table.sort(entries, Earlier)
    return entries
end

local function SamePlace(place, where)
    if not place.mapID or place.mapID ~= where.mapID then return false end
    if place.subZone and where.subZone and place.subZone ~= where.subZone then return false end
    local width, height = Journey.MapYards(place.mapID)
    if width and height and place.x and place.y and where.x and where.y then
        local dx, dy = (place.x - where.x) * width, (place.y - where.y) * height
        return dx * dx + dy * dy <= 75 * 75
    end
    return place.subZone and place.subZone == where.subZone
end

local function Candidates(place, linked, source)
    local choices, seen = {}, {}
    local function Add(guid, delta)
        if seen[guid] or guid == ns.ownGUID then return end
        local name = ns.Characters.FullName(guid)
        if name and name ~= "" then
            seen[guid] = true
            choices[#choices + 1] = { guid = guid, name = name, delta = delta }
        end
    end
    if linked then Add(linked, -2) end
    if math.abs(ns.Now() - place.at) <= ns.Sittings.GAP then
        for _, guid in ipairs(nearby[source] or {}) do Add(guid, -1) end
    end
    if math.abs(ns.Now() - place.at) <= WINDOW and SamePlace(place, ns.Where()) then
        VisiblePeople(function(guid) Add(guid, 0) end)
    end
    for guid, rows in pairs(ns.history.sightings or {}) do
        local best
        for _, row in ipairs(rows) do
            if row.me == ns.ownGUID then
                -- The retained place belongs to the first sighting, even
                -- when the same row was extended elsewhere in the zone.
                local delta = math.abs(row.time - place.at)
                if delta <= WINDOW and (not best or delta < best) and SamePlace(place, row) then best = delta end
            end
        end
        if best then Add(guid, best) end
    end
    table.sort(choices, function(a, b)
        if a.delta ~= b.delta then return a.delta < b.delta end
        if a.name ~= b.name then return a.name < b.name end
        return a.guid < b.guid
    end)
    while #choices > MAX_CHOICES do table.remove(choices) end
    return choices
end

local function CurrentRecord(rec, reading)
    local j = Journey.Mine()
    rec = rec and (rec.customOf or rec)
    if (ns.dbReadOnly and not reading) or not j or j.test or not rec or (rec.custom and rec.custom.hidden) then return end
    for _, data in ipairs(G.List(j)) do
        if data == rec then return j, rec end
    end
end

function G.ContestAt(rec, node)
    local _, current = CurrentRecord(rec, true)
    for _, event in ipairs(G.ContestEntries(current)) do
        if event.node == node then return event end
    end
end

function G.ContestCandidates(rec, node)
    local _, current = CurrentRecord(rec)
    local fact = current and current.contests and current.contests[node]
    return fact and Candidates(Entry(current, node, fact), fact.guid, fact) or {}
end

local function CanChoose(guid, list)
    for _, choice in ipairs(list) do
        if choice.guid == guid then return true end
    end
    return false
end

local function Changed(j, rec)
    Journey.Revise(j, "gathering", rec)
    local ref = ns.History.Ref(rec)
    if ref then ns.PublishedBook.InvalidateSource(ns.ownGUID, ref) end
    ns.Touch()
    ns.Fire("SD_DIARY_CHANGED")
end

function G.SetContestPlayer(rec, node, guid)
    local j, current = CurrentRecord(rec)
    local fact = current and current.contests and current.contests[node]
    if not fact then return false end
    if guid ~= nil then
        guid = ns.SafeGUID(guid)
        if not guid or not CanChoose(guid, G.ContestCandidates(current, node)) then return false end
    end
    if fact.guid == guid then return true end
    fact.guid = guid
    Changed(j, current)
    return true
end

local function CurrentMarker(marker)
    local j = Journey.Mine()
    local current = marker and ns.JournalMemories.GetEncounterNote(ns.ownGUID, marker.ref)
    if not ns.dbReadOnly and j and not j.test and current and current == marker and current.marker and current.mapID then
        return j, current
    end
end

local function MarkedContest(j, marker)
    local node = "witnessed:" .. marker.ref
    for _, rec in ipairs(G.List(j)) do
        if rec.contests and rec.contests[node] then return rec, node end
    end
    return nil, node
end

function G.CanReportContest(marker)
    return CurrentMarker(marker) ~= nil
end

function G.ContestForMarker(marker)
    local j, current = CurrentMarker(marker)
    if j then
        local rec, node = MarkedContest(j, current)
        if rec and rec.contests[node].guid then return rec, node end
    end
end

function G.ContestReportCandidates(marker)
    local j, current = CurrentMarker(marker)
    if not j then return {} end
    local rec, node = MarkedContest(j, current)
    return Candidates(current, rec and rec.contests[node].guid, current)
end

function G.ReportContest(marker, skill, guid)
    local j, current = CurrentMarker(marker)
    guid = ns.SafeGUID(guid)
    if not j or not SKILLS[skill] or not guid or not CanChoose(guid, G.ContestReportCandidates(current)) then return end
    local rec, node = MarkedContest(j, current)
    if rec then
        if rec.skill == skill and rec.contests[node].guid == guid then return rec, node end
        rec.skill, rec.contests[node].guid = skill, guid
    else
        rec = Journey.Append(j, "gathering", { t = current.at, last = current.at, skill = skill,
            subZone = current.subZone, attempts = 0, taps = 0, outcome = "witnessed",
            contests = { [node] = { at = current.at, reason = "witnessed", guid = guid } },
        }, current)
    end
    nearby[rec.contests[node]] = nearby[current]
    Changed(j, rec)
    return rec, node
end

function G.EncountersWith(j, guid)
    guid = ns.SafeGUID(guid)
    local entries, nodes = {}, {}
    if not guid then return entries end
    for _, rec in ipairs(G.List(j)) do
        if not (rec.custom and rec.custom.hidden) then
            for node, fact in pairs(rec.contests or {}) do
                if fact.guid == guid and (not nodes[node] or fact.at < nodes[node].at) then
                    nodes[node] = Entry(rec, node, fact)
                end
            end
        end
    end
    for _, entry in pairs(nodes) do
        entries[#entries + 1] = { t = entry.at, at = entry.at, skill = entry.skill, rec = entry.rec,
            node = entry.node, mapID = entry.mapID, x = entry.x, y = entry.y, subject = entry.subject,
            subZone = entry.subZone }
    end
    table.sort(entries, Earlier)
    return entries
end

function G.ForgetContestPlayers(rec, forget)
    local changed
    for _, fact in pairs(rec.contests or {}) do
        if fact.guid and forget(fact.guid, fact.at) then
            fact.guid, changed = nil, true
        end
    end
    return changed
end
