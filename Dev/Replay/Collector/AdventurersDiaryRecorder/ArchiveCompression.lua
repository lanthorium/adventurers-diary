-- Only inactive captures are packed. Keep the headers and capture IDs in
-- plain rows so recording and eviction never need to inflate old evidence.
local _, recorder = ...
local BLOCK_BYTES = 64 * 1024
local MIN_BYTES = 1024

local function PackBlock(api, method, level, rows, first, last, originalBytes)
    local plain = table.concat(rows, "\n", first, last)
    local zipped = api.CompressString(plain, method, level)
    if type(zipped) ~= "string" then return end
    local encoded = api.EncodeBase64(zipped)
    if type(encoded) ~= "string" or not encoded:match("^[A-Za-z0-9+/]+=?=?$") or #encoded % 4 ~= 0 then return end
    local block = ("Z1|%d|%s"):format(#plain, encoded)
    if #block < originalBytes and api.DecompressString(api.DecodeBase64(encoded), method) == plain then
        return block
    end
end

function recorder.PackArchive(rows, archiveBytes, headers)
    local api = C_EncodingUtil
    local method = Enum and Enum.CompressionMethod and Enum.CompressionMethod.Zlib
    local level = Enum and Enum.CompressionLevel and Enum.CompressionLevel.OptimizeForSpeed
    if not method or not api or type(api.CompressString) ~= "function" or type(api.EncodeBase64) ~= "function"
        or type(api.DecodeBase64) ~= "function" or type(api.DecompressString) ~= "function" then return end

    local packed, first, bytes = nil, 1, 0
    local function Flush(last)
        local block
        if bytes >= MIN_BYTES and bytes + last - first <= BLOCK_BYTES then
            local ok, result = pcall(PackBlock, api, method, level, rows, first, last, bytes)
            if ok then block = result end
        end
        if block then
            if not packed then
                packed = {}
                for i = 1, first - 1 do packed[i] = rows[i] end
            end
            packed[#packed + 1] = block
            archiveBytes = archiveBytes + #block - bytes
        elseif packed then
            for i = first, last do packed[#packed + 1] = rows[i] end
        end
        first, bytes = last + 1, 0
    end

    for index, row in ipairs(rows) do
        if headers[row] or row:sub(1, 5) == "META|" or row:sub(1, 3) == "Z1|" then
            Flush(index - 1)
            if packed then packed[#packed + 1] = row end
            first = index + 1
        else
            if bytes + #row + index - first > BLOCK_BYTES then Flush(index - 1) end
            bytes = bytes + #row
        end
    end
    Flush(#rows)
    return packed, archiveBytes
end
