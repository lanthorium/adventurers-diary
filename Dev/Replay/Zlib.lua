-- Offline replay only. Inflate into a buffer limited to the block's declared
-- size and require zlib to consume the entire input and verify its checksum.
local ffi = require("ffi")
ffi.cdef[[
int uncompress2(unsigned char *dest, unsigned long *destLen,
    const unsigned char *source, unsigned long *sourceLen);
]]

local function LoadZlib()
    local names = {}
    local override = os.getenv("DIARY_REPLAY_ZLIB")
    if override and override ~= "" then names[#names + 1] = override end
    if ffi.os == "Windows" then
        local programFiles = os.getenv("ProgramFiles")
        if programFiles then names[#names + 1] = programFiles .. "/Git/mingw64/bin/zlib1.dll" end
        names[#names + 1] = "zlib1"
    else
        names[#names + 1] = ffi.os == "OSX" and "libz.dylib" or "libz.so.1"
        names[#names + 1] = "z"
    end
    for _, name in ipairs(names) do
        local ok, library = pcall(ffi.load, name)
        if ok and pcall(function() return library.uncompress2 end) then return library end
    end
    error("reading compressed recordings requires zlib 1.2.9 or later; set DIARY_REPLAY_ZLIB to its library path")
end

local zlib = LoadZlib()
local digits = {}
local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
for i = 1, #alphabet do digits[alphabet:byte(i)] = i - 1 end
digits[61] = 0 -- "=" padding

return function(payload, bytes)
    assert(#payload % 4 == 0 and payload:match("^[A-Za-z0-9+/]+=?=?$"), "invalid recorder Base64")
    local padding = payload:sub(-2) == "==" and 2 or (payload:sub(-1) == "=" and 1 or 0)
    local capacity = #payload / 4 * 3
    local source = ffi.new("unsigned char[?]", capacity)
    local index = 0
    for i = 1, #payload, 4 do
        local a, b, c, d = payload:byte(i, i + 3)
        source[index] = digits[a] * 4 + math.floor(digits[b] / 16)
        source[index + 1] = (digits[b] % 16) * 16 + math.floor(digits[c] / 4)
        source[index + 2] = (digits[c] % 4) * 64 + digits[d]
        index = index + 3
    end

    local size = capacity - padding
    local inputBytes, outputBytes = ffi.new("unsigned long[1]", size), ffi.new("unsigned long[1]", bytes)
    local output = ffi.new("unsigned char[?]", bytes)
    assert(zlib.uncompress2(output, outputBytes, source, inputBytes) == 0
        and inputBytes[0] == size and outputBytes[0] == bytes, "invalid recorder compressed block")
    return ffi.string(output, bytes)
end
