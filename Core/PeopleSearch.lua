-- People search reads the same records its links open. Identity words can
-- qualify an encounter, but words from two different encounters never mix.
local _, ns = ...
local People, L, Fmt = ns.People, ns.L, ns.Fmt
local Lower = strlower or string.lower

local function Searchable(guid, record)
    return guid ~= ns.ownGUID and not record.isSelf and not ns.OwnCharacters()[guid]
        and record.names and record.names[#record.names] ~= nil
end

function People.HasPencilled()
    for guid, record in pairs(ns.history.characters) do
        if not ns.history.diary[guid] and Searchable(guid, record) then return true end
    end
    return false
end

local function Profile(guid, record, words)
    local missing, reasons = {}, {}
    for i = 1, #words do missing[i] = words[i] end
    -- Collect only the fields that explain at least one word. The current
    -- name wins over an older spelling when either one explains the query.
    local function Field(value, label)
        if not value or value == "" or #missing == 0 then return end
        local hay, used = Lower(value), false
        for i = #missing, 1, -1 do
            if hay:find(missing[i], 1, true) then table.remove(missing, i); used = true end
        end
        if used then reasons[#reasons + 1] = label or value end
    end
    People.ProfileFields(record, nil, Field)
    local beyondName = {}
    for i = 1, #missing do beyondName[i] = missing[i] end
    People.ProfileFields(nil, ns.history.diary[guid], Field)
    return missing, reasons, beyondName
end

-- Prefer the class recorded in a particular roster when it is available.
local function WithoutClass(words, class)
    if not class then return words end
    local rest, name = {}, Lower(class)
    for _, word in ipairs(words) do
        if not name:find(word, 1, true) then rest[#rest + 1] = word end
    end
    return rest
end

local function Contains(text, words)
    for i = 1, #words do
        if not text:find(words[i], 1, true) then return false end
    end
    return true
end

-- Searchable item lines are immutable once a trade completes. A weak cache
-- saves stripping links and formatting quantities on each keystroke. We
-- still walk the live rows, so forgetting a person or pruning a single
-- trade takes effect immediately.
local rowClues = setmetatable({}, { __mode = "k" })
local function Clues(row, describe)
    local clues = rowClues[row]
    if clues then return clues end
    clues = {}
    local zone = row.zone or ns.MapName(row.mapID)
    local place = zone and ns.ZoneIn(row.mapID, zone)
    for _, line in ipairs(describe(row)) do
        local text = place and Fmt(L["%1$s %2$s##encounter and place"], line, place) or line
        clues[#clues + 1] = { text = text, zone = zone, search = Lower(text .. " " .. (zone or "")) }
    end
    rowClues[row] = clues
    return clues
end

function People.Search(query)
    local words = {}
    for word in Lower(query):gmatch("%S+") do words[#words + 1] = word end
    local hits, needed = {}, {}
    local function Read(guid, record)
        local missing, reasons, beyondName = Profile(guid, record, words)
        local class = record and ns.UI.Format.ClassName(record)
        local other = WithoutClass(missing, class)
        if #other == 0 then
            if #missing > 0 then reasons[#reasons + 1] = class end
            hits[guid] = { kind = "profile", text = ns.UI.TimelineText.Join(reasons) }
            -- A note can mention the same item as a trade. Offer the trade
            -- when it explains the query; leave plain name/class hits alone.
            missing = beyondName
            other = WithoutClass(missing, class)
        end
        if #other > 0 then
            needed[guid] = { words = missing, other = other, class = class }
        end
    end
    for guid, record in pairs(ns.history.characters) do
        if ns.history.diary[guid] or Searchable(guid, record) then Read(guid, record) end
    end
    for guid in ns.Diary.Each() do
        if not ns.history.characters[guid] then Read(guid) end
    end

    for guid, terms in pairs(needed) do
        local rows = ns.history.interactions[guid]
        for i = rows and #rows or 0, 1, -1 do
            local row = rows[i]
            local describe = ns.Rows.Get(row.type).searchClues
            if describe then
                for _, clue in ipairs(Clues(row, describe)) do
                    if Contains(clue.search, terms.other) then
                        hits[guid] = { kind = "row", row = row, time = row.time, text = clue.text, zone = clue.zone }
                        break
                    end
                end
            end
            if hits[guid] and hits[guid].row then break end
        end
    end

    -- Read each roster once, including members still in pencil. A retained
    -- visit alone cannot bring a character back after their record is gone.
    for _, visit in pairs(ns.history.instances) do
        if visit.name and visit.startedAt then
            local place = Lower(visit.name)
            for _, member in ipairs(visit.members or {}) do
                local guid = member.guid
                local terms = needed[guid]
                if terms then
                    local class = ns.UI.Format.ClassName(member) or terms.class
                    local hay = class and (place .. " " .. Lower(class)) or place
                    local last = hits[guid]
                    if Contains(hay, terms.words) and (not last or not last.time or visit.startedAt > last.time
                        or (visit.startedAt == last.time and last.visit and visit.id > last.visit.id)) then
                        local text = Fmt(L["Ran %s together"], visit.name)
                        if class then text = Fmt(L["%1$s in %2$s##class and dungeon"], class, visit.name) end
                        hits[guid] = { kind = "visit", visit = visit, time = visit.startedAt,
                            text = text, zone = visit.name }
                    end
                end
            end
        end
    end
    return hits
end
