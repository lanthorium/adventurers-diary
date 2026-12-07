-- The selected book owns one graph. Its typed partitions keep the original
-- record keys and edges (owners, subjects, memberships and source refs).
-- History builds query indexes over these records; capture edits them in place.
local _, ns = ...
local Store = {}
ns.HistoryStore = Store

local FORMAT = 1
local PARTITIONS = {
    entities = { characters = true },
    relationships = {
        diary = true, persons = true, interactions = true, sightings = true, around = true, gearHistory = true,
    },
    occurrences = {
        sessions = true, instances = true, matches = true, journey = true, journeyParked = false, creatureHistory = true,
    },
    annotations = {
        notes = true, journalMemories = true, journalOutings = true,
        journalEncounterNotes = false, journalItemNotes = false, kitKeepsakes = false,
    },
    revisions = { historyRevisions = true },
}
local homes = {}
for partition, fields in pairs(PARTITIONS) do
    for field in pairs(fields) do homes[field] = partition end
end

local function Copy(source)
    local copy = {}
    for key, value in pairs(source) do copy[key] = value end
    return copy
end

local function StageCreatures(occurrences)
    local creatures = Copy(occurrences.creatureHistory)
    assert(creatures.remembered == nil or type(creatures.remembered) == "table", "invalid remembered creatures")
    for _, key in ipairs({ "profiles", "bossNPC" }) do
        assert(creatures[key] == nil or type(creatures[key]) == "table", "invalid creature collection")
        creatures[key] = creatures[key] or {}
    end
    occurrences.creatureHistory = creatures
end

-- Move the original domain roots on the staged book. Keep record keys,
-- sharing scope, exact IDs and all existing checkpoint tokens intact.
function Store.Migrate(book)
    assert(book.graph == nil, "legacy diary already contains a history graph")
    local graph = { format = FORMAT }
    for name, fields in pairs(PARTITIONS) do
        local partition = {}
        for key, default in pairs(fields) do
            local value = book[key]
            assert(value == nil or type(value) == "table", "invalid history data")
            if value == nil and default then
                value = {}
            end
            partition[key], book[key] = value, nil
        end
        graph[name] = partition
    end
    StageCreatures(graph.occurrences)
    book.graph = graph
end

-- Validate the active layout before decoding packed records or handing it
-- to capture. Only the collection wrappers are written during restore.
function Store.Stage(book)
    local saved = book.graph
    assert(type(saved) == "table" and saved.format == FORMAT, "invalid history graph")
    local graph = Copy(saved)
    for name, fields in pairs(PARTITIONS) do
        local partition = saved[name]
        assert(type(partition) == "table", "missing history partition")
        for key, required in pairs(fields) do
            assert(book[key] == nil, "conflicting legacy history data")
            -- The codec validates these, including when plain rows are omitted.
            if key ~= "characters" and key ~= "sightings" then
                local value = partition[key]
                assert(type(value) == "table" or (not required and value == nil), "invalid history collection")
            end
        end
        graph[name] = Copy(partition)
    end
    StageCreatures(graph.occurrences)
    book.graph = graph
end

-- The packing codec also reads pre-graph books before their migration.
function Store.Home(book, key)
    if book.graph then return book.graph[homes[key]] end
    return book
end

function Store.View(book)
    return setmetatable({}, {
        __index = function(_, key)
            local home = homes[key]
            return home and book.graph[home][key]
        end,
        __newindex = function(_, key, value)
            local home = assert(homes[key], "unknown history collection")
            book.graph[home][key] = value
        end,
    })
end
