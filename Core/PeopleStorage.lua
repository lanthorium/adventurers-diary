-- The SavedVariables representation of characters and sightings. The live
-- diary always uses the original GUID maps.
local _, ns = ...
local Store = ns.HistoryStore
local Storage = {}
ns.PeopleStorage = Storage

local FORMAT = 1 -- CBOR, Zlib (with its checksum), standard Base64
local FIELDS = { "characters", "sightings" }
local MAX_ROWS = 128
local MAX_BYTES = 64 * 1024 -- uncompressed CBOR per block
local MAX_BASE64 = 4 * math.ceil(MAX_BYTES / 3)
local MAX_DEPTH = 24
local loadState = setmetatable({}, { __mode = "k" })

local function Reader()
    local api = C_EncodingUtil
    local method = Enum and Enum.CompressionMethod and Enum.CompressionMethod.Zlib
    if method and api and type(api.DecodeBase64) == "function"
        and type(api.DecompressString) == "function" and type(api.DeserializeCBOR) == "function" then
        return api, method
    end
end

local function PositiveInteger(value, max)
    return type(value) == "number" and value >= 1 and value <= max and value % 1 == 0
end

local function DecodeBlock(block, api, method)
    if type(block) ~= "string" or #block > MAX_BASE64 + 6 then return end
    local size, payload = block:match("^(%d+):([A-Za-z0-9+/=]+)$")
    size = tonumber(size)
    if not PositiveInteger(size, MAX_BYTES) or #payload % 4 ~= 0 then return end
    local zipped = api.DecodeBase64(payload)
    if type(zipped) ~= "string" then return end
    local bytes = api.DecompressString(zipped, method)
    if type(bytes) ~= "string" or #bytes ~= size then return end
    local rows = api.DeserializeCBOR(bytes)
    if type(rows) == "table" then return rows end
end

local function ReadSection(section, api, method)
    if type(section) ~= "table" or type(section.blocks) ~= "table" or next(section.blocks) == nil then return end
    for key in pairs(section) do
        if key ~= "count" and key ~= "blocks" then return end
    end

    local blockCount = #section.blocks
    if not PositiveInteger(section.count, blockCount * MAX_ROWS) then return end

    local result, total, seen = {}, 0, 0
    for index, block in pairs(section.blocks) do
        if not PositiveInteger(index, blockCount) then return end
        seen = seen + 1
        local rows = DecodeBlock(block, api, method)
        if not rows then return end
        local count = 0
        for guid, row in pairs(rows) do
            if type(guid) ~= "string" or type(row) ~= "table" or result[guid] ~= nil then return end
            result[guid] = row
            count = count + 1
        end
        if count < 1 or count > MAX_ROWS then return end
        total = total + count
        if total > section.count then return end
    end
    if total == section.count and seen == blockCount then return result end
end

local function Read(packed)
    if type(packed) ~= "table" or packed.format ~= FORMAT then return end
    for key in pairs(packed) do
        if key ~= "format" and key ~= "characters" and key ~= "sightings" then return end
    end
    local api, method = Reader()
    if not api then return end

    local restored = {}
    for _, field in ipairs(FIELDS) do
        if packed[field] ~= nil then
            restored[field] = ReadSection(packed[field], api, method)
            if not restored[field] then return end
        end
    end
    if next(restored) then return restored end
end

-- A conservative CBOR byte budget also keeps cycles, deep tables, and
-- values outside the supported types away from the native serializer.
local function Measure(value, limit, depth)
    if limit < 1 or depth > MAX_DEPTH or ns.IsSecret(value) then return end
    local kind = type(value)
    if kind == "string" then
        local bytes = #value + 9
        if bytes <= limit then return bytes end
    elseif kind == "boolean" then
        return 1
    elseif kind == "number" then
        if value > -math.huge and value < math.huge and limit >= 9 then return 9 end
    elseif kind == "table" and getmetatable(value) == nil then
        local bytes = 9
        for key, inner in pairs(value) do
            if ns.IsSecret(key) or (type(key) ~= "string" and type(key) ~= "number") then return end
            local keyBytes = Measure(key, limit - bytes, depth + 1)
            if not keyBytes then return end
            local innerBytes = Measure(inner, limit - bytes - keyBytes, depth + 1)
            if not innerBytes then return end
            bytes = bytes + keyBytes + innerBytes
        end
        if bytes <= limit then return bytes end
    end
end

local function Equal(original, decoded)
    if type(original) ~= type(decoded) then return false end
    if type(original) == "number" and original == 0 then
        return decoded == 0 and 1 / original == 1 / decoded
    end
    if type(original) ~= "table" then return original == decoded end
    if getmetatable(decoded) ~= nil then return false end
    for key, value in pairs(original) do
        if not Equal(value, decoded[key]) then return false end
    end
    for key in pairs(decoded) do
        if original[key] == nil then return false end
    end
    return true
end

local function ConfirmTrial(diary, trial)
    local restored = Read(trial)
    if not restored then return end
    for field, rows in pairs(restored) do
        if not Equal(Store.Home(diary, field)[field], rows) then return end
    end
    return restored
end

function Storage.Restore(diary, current)
    if type(diary) ~= "table" then return true end
    local restored = {}
    if diary.peopleStorage ~= nil then
        if not current then return false end
        local ok
        ok, restored = pcall(Read, diary.peopleStorage)
        if not ok or not restored then return false end
    end
    for _, field in ipairs(FIELDS) do
        if restored[field] then
            if Store.Home(diary, field)[field] ~= nil then return false end
        elseif current and type(Store.Home(diary, field)[field]) ~= "table" then
            return false
        end
    end

    local state = {}
    if diary.peopleStorageTrial ~= nil then
        -- The plain tables are still authoritative. Certify a trial only
        -- after the client hands it back with exactly the same data.
        local ok, trial = pcall(ConfirmTrial, diary, diary.peopleStorageTrial)
        if ok and trial then
            for field in pairs(trial) do state[field] = true end
        else
            state.deferTrial = true
        end
        diary.peopleStorageTrial = nil
    end
    for field, rows in pairs(restored) do
        Store.Home(diary, field)[field], state[field] = rows, true
    end
    diary.peopleStorage = nil
    loadState[diary] = state
    return true
end

local function PackSection(records, api, method, level)
    if type(records) ~= "table" or getmetatable(records) ~= nil or not next(records) then return end
    local section = { count = 0, blocks = {} }
    local chunk, rows, budget = {}, 0, MAX_BYTES - 9
    local packedBytes, rawBytes = 48, 0 -- allow for the section's Lua wrapper

    local function Flush()
        local bytes = api.SerializeCBOR(chunk)
        if type(bytes) ~= "string" or #bytes > MAX_BYTES then return false end
        local zipped = api.CompressString(bytes, method, level)
        if type(zipped) ~= "string" then return false end
        local encoded = api.EncodeBase64(zipped)
        if type(encoded) ~= "string" then return false end
        local block = #bytes .. ":" .. encoded
        if not Equal(chunk, DecodeBlock(block, api, method)) then return false end

        section.blocks[#section.blocks + 1] = block
        section.count = section.count + rows
        packedBytes, rawBytes = packedBytes + #block + 12, rawBytes + #bytes
        chunk, rows, budget = {}, 0, MAX_BYTES - 9
        return true
    end

    for guid, record in pairs(records) do
        if ns.IsSecret(guid) or type(guid) ~= "string" or type(record) ~= "table" then return end
        local keyBytes = #guid + 9
        local bytes = Measure(record, MAX_BYTES - 9 - keyBytes, 1)
        if not bytes then return end
        bytes = bytes + keyBytes
        if (rows == MAX_ROWS or bytes > budget) and not Flush() then return end
        chunk[guid] = record
        rows, budget = rows + 1, budget - bytes
    end
    if Flush() and packedBytes < rawBytes then return section end
end

function Storage.Snapshot(diary)
    local api, method = Reader()
    local level = Enum and Enum.CompressionLevel and Enum.CompressionLevel.OptimizeForSpeed
    if not api or not level or type(api.EncodeBase64) ~= "function" or type(api.CompressString) ~= "function"
        or type(api.SerializeCBOR) ~= "function" then return diary end

    local state = loadState[diary] or {}
    local packed, trial = { format = FORMAT }, { format = FORMAT }
    for _, field in ipairs(FIELDS) do
        if state[field] or not state.deferTrial then
            local ok, section = pcall(PackSection, Store.Home(diary, field)[field], api, method, level)
            if ok then
                local target = state[field] and packed or trial
                target[field] = section
            end
        end
    end
    local hasPacked = packed.characters or packed.sightings
    local hasTrial = trial.characters or trial.sightings
    if not hasPacked and not hasTrial then return diary end

    local snapshot = {}
    for field, value in pairs(diary) do snapshot[field] = value end
    if hasPacked then
        if snapshot.graph then Store.Stage(snapshot) end
        for _, field in ipairs(FIELDS) do
            if packed[field] then Store.Home(snapshot, field)[field] = nil end
        end
        snapshot.peopleStorage = packed
    end
    if hasTrial then snapshot.peopleStorageTrial = trial end
    return snapshot
end
