local _, ns = ...
local Chapters = {}
ns.StoryChapters = Chapters

function Chapters.Key(outing)
    local ref = outing.outingRef or outing.ref
    local id = tonumber(ref and ref:match("^e:(%d+)$"))
    for alias in pairs(outing.outingAliases or {}) do
        if not id or alias < id then id = alias end
    end
    local key = id and ("e:%.0f"):format(id) or ref
    if Chapters.Preferences(ns.ownGUID, key) then return key end
    for _, fact in ipairs(outing.chronicle or {}) do
        if Chapters.Preferences(ns.ownGUID, fact.id) then return fact.id end
    end
    return key
end

function Chapters.Preferences(owner, key)
    local all = ns.db and ns.db.storyChoices
    local owned = all and all[owner]
    return owned and owned[key]
end

-- The same story choices can still be read from the sitting where they
-- were made. Keep their original keys so editing one changes that choice.
function Chapters.ReadingPreferences(owner, chapter, key)
    local refs = { [key] = true }
    for alias in pairs(chapter.outingAliases or {}) do refs[("e:%.0f"):format(alias)] = true end
    for _, range in ipairs(chapter.chapterRanges or {}) do
        if range.ref then refs[range.ref] = true end
    end
    for _, fact in ipairs(chapter.chronicle or {}) do refs[fact.id] = true end
    refs[key] = nil
    local keys = {}
    for ref in pairs(refs) do keys[#keys + 1] = ref end
    table.sort(keys)
    table.insert(keys, 1, key)
    local reading, sources = {}, {}
    for _, ref in ipairs(keys) do
        for field, entries in pairs(Chapters.Preferences(owner, ref) or {}) do
            local values = reading[field] or {}
            reading[field] = values
            local origins = sources[field] or {}
            sources[field] = origins
            for id, value in pairs(entries) do
                if values[id] == nil then values[id], origins[id] = value, ref end
            end
        end
    end
    if next(reading) then
        reading.sources = sources
        return reading
    end
end

function Chapters.ChoiceSource(preferences, action, id, passage)
    local fields = preferences and preferences.sources
    if not fields then return end
    if action == "select" or action == "automatic" then return fields.selected and fields.selected[passage] end
    if action == "restore" then return fields.hidden and fields.hidden[id] end
    if action == "clearInference" then return fields.inferences and fields.inferences[id] end
end

function Chapters.Set(owner, key, action, id, passage)
    if ns.dbReadOnly or not owner or owner ~= ns.ownGUID or type(key) ~= "string"
        or type(id) ~= "string" then return false end
    local field, index, value
    if (action == "select" or action == "automatic") and type(passage) == "string" then
        field, index = "selected", passage
        if action == "select" then value = id end
    elseif action == "hide" or action == "restore" then
        field, index = "hidden", id
        if action == "hide" then value = true end
    elseif action == "confirm" or action == "dismiss" or action == "clearInference" then
        field, index = "inferences", id
        if action ~= "clearInference" then value = action end
    else
        return false
    end

    local previous = Chapters.Preferences(owner, key)
    local entries = previous and previous[field]
    if (entries and entries[index]) == value then return false end
    local all = ns.db.storyChoices
    if not all then all = {}; ns.db.storyChoices = all end
    local owned = all[owner]
    if not owned then owned = {}; all[owner] = owned end
    local choices = previous or {}
    if not entries then entries = {}; choices[field] = entries end
    if field == "selected" then
        local ranks = choices.ranks or {}
        if value then
            local latest = 0
            for _, rank in pairs(ranks) do latest = math.max(latest, rank) end
            for other, existing in pairs(entries) do
                if other ~= index and existing == value then
                    entries[other], ranks[other] = nil, nil
                end
            end
            ranks[index] = latest + 1
        else
            ranks[index] = nil
        end
        choices.ranks = next(ranks) and ranks or nil
    end
    entries[index] = value
    if not next(entries) then choices[field] = nil end
    owned[key] = next(choices) and choices or nil
    if not next(owned) then all[owner] = nil end
    ns.Touch()
    return true
end

ns.RegisterStore("story choices", function(guid)
    if not guid then
        ns.db.storyChoices = {}
        return
    end
    -- An inference can name a companion. Drop its decision when that
    -- identity is forgotten. Other choices carry only source references.
    local suffix = ":" .. guid
    for _, owned in pairs(ns.db.storyChoices or {}) do
        for _, choices in pairs(owned) do
            for field, entries in pairs(choices) do
                for key, value in pairs(entries) do
                    local id = field == "selected" and value or key
                    if id:sub(-#suffix) == suffix then
                        entries[key] = nil
                        if field == "selected" and choices.ranks then choices.ranks[key] = nil end
                    end
                end
                if not next(entries) then choices[field] = nil end
            end
            if choices.ranks and not next(choices.ranks) then choices.ranks = nil end
        end
    end
end)
