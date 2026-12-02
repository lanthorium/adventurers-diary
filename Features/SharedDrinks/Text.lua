local _, ns = ...
local Drinks, Text = ns.SharedDrinks, ns.UI.JourneyText
local L, Fmt = ns.L, ns.Fmt
local FIELDS = { "guid", "t", "confirmedAt", "gathering", "mapID", "zone", "subZone" }

local function Place(record)
    if record.subZone and record.subZone ~= record.zone then return ns.ZoneIn(nil, record.subZone) end
    local zone = record.zone or ns.MapName(record.mapID)
    return zone and ns.ZoneIn(record.mapID, zone)
end

local function Story(people, record)
    local place = Place(record)
    return place and Fmt(L["I had a drink with %1$s %2$s.##zone"], people, place)
        or Fmt(L["I had a drink with %s."], people)
end

local function Reference(id)
    return id and ("shared_drink:" .. id)
end

Drinks.history.historyLabel = L["Shared drinks"]
Drinks.history.historyWords = function(record, row)
    local name = Text.Who(record.guid)
    if not name then return end
    local words = Story(Text.Written(name), record)
    local claim = Text.Narrative.Claim("social.drank-together", "recorded-shared-drink", row.at, words,
        { { ref = row.ref, fields = FIELDS } },
        { counterpart = record.guid })
    return words, record.guid, { claim }
end

ns.Rows.Register(Drinks.row, {
    proximity = true,
    icon = "together",
    moment = function() return true end,
    anchorID = function(row) return row.context and row.context.id end,
    reason = L["had a drink together"],
    text = function(row, guid, unplaced)
        local name = Text.Who(guid)
        local place = not unplaced and Place(row)
        if not name then return ns.UI.Format.You(row.me, L["{You} had a drink in company"]) end
        return ns.UI.Format.You(row.me, place and Fmt(L["{You} had a drink with %1$s %2$s##zone"], name, place)
            or Fmt(L["{You} had a drink with %s"], name))
    end,
})

local function Gather(entry)
    local groups, ordered = {}, {}
    for _, record in ipairs(entry[Drinks.list] or {}) do
        local name = Text.Who(record.guid)
        if name then
            local id = record.gathering or record.diaryRecordID
            local key = id or record
            local group = groups[key]
            if not group then
                group = { records = {}, names = {}, actors = {}, at = record.t, id = Reference(id) }
                groups[key], ordered[#ordered + 1] = group, group
            end
            group.records[#group.records + 1] = record
            group.names[#group.names + 1] = name
            group.actors[record.guid] = true
        end
    end
    for _, group in ipairs(ordered) do table.sort(group.names) end
    return ordered
end

local function Passage(group)
    local words = Story(Text.List(group.names), group.records[1])
    local sources = {}
    for _, record in ipairs(group.records) do sources[#sources + 1] = { record = record, fields = FIELDS } end
    return words, Text.Narrative.Claim("social.drank-together", "recorded-shared-drink", group.at, words, sources)
end

local TITLE = L["A drink together"]
Text.RegisterLines(Drinks.row, {
    at = 71,
    lines = function(entry)
        local lines, claims = {}, {}
        for _, group in ipairs(Gather(entry)) do
            local line, claim = Passage(group)
            lines[#lines + 1], claims[#claims + 1] = line, claim
        end
        return #lines > 0 and table.concat(lines, " ") or nil, nil, claims
    end,
    episodes = function(entry, _, add)
        for _, group in ipairs(Gather(entry)) do
            local line, claim = Passage(group)
            add(Text.Story({ text = line, claims = { claim }, title = TITLE, at = group.at, priority = 86,
                actors = group.actors, records = group.records, id = group.id }))
        end
    end,
})

ns.SharedStories.Register(function(item, guid, owner, add)
    local function Row(row)
        if not row or row.type ~= Drinks.row or row.me ~= owner then return end
        local name = Text.Who(guid)
        if not name then return end
        local context = row.context or {}
        add({ kind = Drinks.row, source = row, at = row.time, title = TITLE, priority = 86,
            encounterRef = Reference(context.gathering or context.id), encounterAt = row.time,
            words = function() return Story(name, row) end })
    end
    Row(item.row)
    for _, child in ipairs(item.all or {}) do Row(child.row) end
end)
