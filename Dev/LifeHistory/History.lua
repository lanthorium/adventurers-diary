-- Development-only projection of retained facts. Sources keep owning their
-- saved data. A lens only selects from this snapshot; it never runs recipes.
local _, ns = ...
local History = {}
ns.LifeHistory = History

local sources, kinds = {}, {}

function History.RegisterSource(read)
    assert(type(read) == "function", "life history source must be callable")
    sources[#sources + 1] = read
end

function History.RegisterKind(kind, words)
    assert(type(kind) == "string" and type(words) == "function" and not kinds[kind],
        "invalid or duplicate life history kind")
    kinds[kind] = words
end

local function Text(value)
    value = ns.Plain(value)
    return type(value) == "string" and value ~= "" and value or nil
end

local function Number(value)
    value = ns.Plain(value)
    return type(value) == "number" and value >= 0 and value < math.huge and value or nil
end

function History.Place(mapID)
    local id = ns.JourneyID(ns.Plain(mapID))
    local map = id and (ns.ZoneOf(id) or id)
    local name = map and Text(ns.MapName(map))
    return name and { [map] = ns.UI.JourneyText.Written(name) } or {}, name
end

local function Data(value, ancestors)
    value = ns.Plain(value)
    local kind = type(value)
    if kind == "boolean" or kind == "string" then return value end
    if kind == "number" and value == value and math.abs(value) < math.huge then return value end
    if kind ~= "table" or ancestors[value] or getmetatable(value) then return end
    local copy = {}
    ancestors[value] = true
    for key, child in pairs(value) do
        key = Text(key) or Number(key)
        local saved = Data(child, ancestors)
        if not key or saved == nil then
            ancestors[value] = nil
            return
        end
        copy[key] = saved
    end
    ancestors[value] = nil
    return copy
end

local function Labels(value, keyOf)
    local result = {}
    value = ns.Plain(value)
    if type(value) == "table" then
        for key, name in pairs(value) do
            key, name = keyOf(key), Text(name)
            if key and name then result[key] = name end
        end
    end
    return result
end

local function ReadFact(raw, owner)
    raw = ns.Plain(raw)
    if type(raw) ~= "table" or ns.SafeGUID(raw.owner) ~= owner then return end
    local id, basis, kind = Text(raw.id), Text(raw.source), Text(raw.kind)
    local experience, scene, title, at = Text(raw.experience), Text(raw.scene), Text(raw.title), Number(raw.at)
    if not (id and basis and kind and kinds[kind] and experience and scene and title and at) then return end
    local validDay, day = pcall(ns.DayStart, at)
    day = validDay and Number(day)
    if not day or ns.IsSecret(raw.data) then return end
    local data = Data(raw.data or {}, {})
    if type(data) ~= "table" then return end
    return {
        id = id, source = basis, kind = kind, owner = owner, experience = experience,
        title = title, scene = scene, heading = Text(raw.heading), at = at, day = day,
        sequence = Number(raw.sequence), data = data, attachTo = Text(raw.attachTo),
        people = Labels(raw.people, ns.SafeGUID), places = Labels(raw.places, Number),
        items = Labels(raw.items, Number),
    }
end

local function Equal(a, b)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    for key, value in pairs(a) do if not Equal(value, b[key]) then return false end end
    for key in pairs(b) do if a[key] == nil then return false end end
    return true
end

local function Earlier(a, b)
    if a.at ~= b.at then return a.at < b.at end
    local first, next = a.sequence or 0, b.sequence or 0
    if first ~= next then return first < next end
    return a.id < b.id
end

local function IndexLabels(index, names)
    for key, name in pairs(names) do
        index[key] = name
    end
end

local function Publish(owner, key, facts)
    table.sort(facts, Earlier)
    local first, last = facts[1], facts[#facts]
    local doc = { id = owner .. "/" .. key, owner = owner, from = first.at, to = last.at,
        title = first.title, blocks = {}, coverage = {}, dates = {}, people = {}, places = {}, items = {},
        scope = "complete", facts = facts }
    local scene
    for _, fact in ipairs(facts) do
        local ok, result = pcall(kinds[fact.kind], fact)
        local words = ok and Text(result)
        -- An empty recipe must not publish a supposedly complete account.
        if not words then return end
        local heading = scene ~= fact.scene and fact.heading or nil
        if not scene and heading == doc.title then heading = nil end
        local block = { id = "occurrence/" .. fact.id, at = fact.at, text = words,
            heading = heading, supports = { fact.id }, scene = fact.scene }
        doc.blocks[#doc.blocks + 1] = block
        doc.coverage[fact.id] = { mode = "main", blockID = block.id, source = fact.source }
        doc.dates[fact.day] = true
        IndexLabels(doc.people, fact.people)
        IndexLabels(doc.places, fact.places)
        IndexLabels(doc.items, fact.items)
        scene = fact.scene
    end
    return doc
end

function History.Build(owner)
    owner = ns.SafeGUID(owner)
    local book = { owner = owner, documents = {}, rejected = 0 }
    if not owner then return book end

    local facts, conflicts, tainted = {}, {}, {}
    local function Reject(raw)
        book.rejected = book.rejected + 1
        raw = ns.Plain(raw)
        if type(raw) == "table" and ns.SafeGUID(raw.owner) == owner then
            local key = Text(raw.experience)
            if key then tainted[key] = true end
        end
    end
    local function Emit(value)
        local fact = ReadFact(value, owner)
        if not fact then
            Reject(value)
        elseif conflicts[fact.id] then
            tainted[fact.experience] = true
        else
            local prior = facts[fact.id]
            if not prior then facts[fact.id] = fact
            elseif not Equal(prior, fact) then
                facts[fact.id], conflicts[fact.id] = nil, true
                tainted[prior.experience] = true
                Reject(fact)
            end
        end
    end
    for _, read in ipairs(sources) do
        local batch = {}
        local ok = pcall(read, owner, function(fact) batch[#batch + 1] = fact end)
        if ok then
            for _, fact in ipairs(batch) do Emit(fact) end
        else
            book.rejected = book.rejected + 1
            for _, fact in ipairs(batch) do Reject(fact) end
        end
    end

    local experiences, attachments, originals = {}, {}, {}
    for _, fact in pairs(facts) do
        if fact.attachTo then
            attachments[#attachments + 1] = fact
        else
            local list = ns.ListFor(experiences, fact.experience)
            list[#list + 1] = fact
        end
    end
    -- The parent must be explicitly referenced and still readable. If
    -- it has gone, the author's writing still has its own document.
    for _, note in ipairs(attachments) do
        local target = not tainted[note.attachTo] and experiences[note.attachTo]
        if target then
            local first = target[1]
            for i = 2, #target do if Earlier(target[i], first) then first = target[i] end end
            originals[note] = { experience = note.experience, title = note.title }
            note.experience, note.title = note.attachTo, first.title
        end
        local list = ns.ListFor(experiences, note.experience)
        list[#list + 1] = note
    end
    for key, list in pairs(experiences) do
        local doc = not tainted[key] and Publish(owner, key, list)
        if doc then
            book.documents[#book.documents + 1] = doc
        else
            for _, fact in ipairs(list) do
                local original = originals[fact]
                local standalone
                if original and not tainted[original.experience] then
                    fact.experience, fact.title = original.experience, original.title
                    standalone = Publish(owner, fact.experience, { fact })
                end
                if standalone then book.documents[#book.documents + 1] = standalone
                else book.rejected = book.rejected + 1 end
            end
        end
    end
    table.sort(book.documents, function(a, b)
        if a.from ~= b.from then return a.from < b.from end
        return a.id < b.id
    end)
    return book
end

local INDEX = { date = "dates", person = "people", place = "places", keepsake = "items" }

function History.Select(book, kind, key)
    local result, field = {}, INDEX[kind]
    for _, doc in ipairs(book.documents) do
        if not kind or (kind == "adventure" and doc.id == key) or (field and doc[field][key]) then
            result[#result + 1] = doc
        end
    end
    return result
end

function History.Keys(book, kind)
    local labels, out = {}, {}
    local field = INDEX[kind]
    for _, doc in ipairs(book.documents) do
        if kind == "adventure" then labels[doc.id] = doc.title
        elseif field then IndexLabels(labels, doc[field]) end
    end
    for key, name in pairs(labels) do
        local label = kind == "date" and ns.UI.Format.DayLabel(key, ns.Now()) or name
        out[#out + 1] = { key = key, label = label }
    end
    table.sort(out, function(a, b)
        if kind == "date" then return a.key > b.key end
        if a.label ~= b.label then return a.label < b.label end
        return a.key < b.key
    end)
    return out
end
