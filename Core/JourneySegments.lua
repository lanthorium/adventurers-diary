-- The journey's saved segments and road coordinates. Capture and recap
-- work with tables; the codecs and their weak caches live here.
local _, ns = ...
local Segments = {}
ns.JourneySegments = Segments

--------------------------------------------------------------------------
-- How segments are saved (JRN-19)
--------------------------------------------------------------------------
--
-- In memory a segment is the table prd.md section 7 describes, and every
-- reader gets it that way (Segments.Read). Saved, each is one line of
-- text: SavedVariables writes a table one field a line, about twenty bytes
-- a value, and a levelling run's thirteen hundred segments came to well
-- over the budget that way. As a line, a stop is about sixty characters:
--
--   s;from;duration;mapID;levelFrom;levelTo;x;y;r;seconds;act;subZone
--   S;from;duration;mapID;levelFrom;levelTo;x;y;r;seconds;sdx;sdy;rho;act;subZone
--   r;from;duration;mapID;levelFrom;levelTo;pts
--   f;from;duration;mapID;levelFrom;levelTo;mapID1;x1;y1;mapID2;x2;y2
--   b;from;duration;mapID;levelFrom;levelTo;mapID1;x1;y1;mapID2;x2;y2;pts1;pts2
--   d;from;duration;mapID;levelFrom;levelTo;instanceID;instanceType;x;y;seconds;name
--
-- A saved source with a diary identity prefixes that line with "id|".
-- `S` is a stop with its shape (since 9 Oct 2026): sdx and sdy, how far
-- the time spent there spread across and down the zone map (one standard
-- deviation, in hundred-thousandths of the map), and rho, how the two lean
-- together (hundredths, -100 to 100). The sheet draws it as an ellipse.
-- Times are epoch seconds, positions thousandths of the map, `act` a
-- letter and a number for each thing done ("c300o2": 300 s fighting, two
-- quests turned in). An empty field is nil; levelTo is empty when it is
-- levelFrom, and a stop's seconds when they are its duration. Text comes
-- last, so a name can hold anything. A road or a dungeon with something done
-- on it is an R or a D: its act comes before its last field, and an r or a d
-- has none (nothing was saved of it before these two). A segment saved as a
-- table (an older build, a test) is read as it is.

local KIND = { stop = "s", road = "r", flight = "f", boat = "b", dungeon = "d" }
local KIND_OF = { s = "stop", S = "stop", r = "road", R = "road", f = "flight", b = "boat", d = "dungeon", D = "dungeon" }
local ACT = { { "combat", "c" }, { "questsIn", "i" }, { "questsOut", "o" }, { "deaths", "d" }, { "resting", "r" } }
local ACT_OF = {}
for _, a in ipairs(ACT) do ACT_OF[a[2]] = a[1] end

local function Int(v)
    return type(v) == "number" and tostring(math.floor(v + 0.5)) or ""
end

local function Milli(v)
    return type(v) == "number" and tostring(math.floor(v * 1000 + 0.5)) or ""
end

local function PackAct(act)
    if not act then return "" end
    local parts = {}
    for _, a in ipairs(ACT) do
        local n = act[a[1]]
        if n and n >= 0.5 then parts[#parts + 1] = a[2] .. Int(n) end
    end
    return table.concat(parts)
end

local function Pack(seg)
    local duration = seg.to - seg.from
    local shaped = seg.kind == "stop" and seg.sdx ~= nil
    local kind = seg.kind
    local act = (kind == "road" or kind == "dungeon") and PackAct(seg.act) or ""
    local letter = shaped and "S" or KIND[kind]
    if act ~= "" then letter = letter:upper() end
    local fields = { letter, Int(seg.from), Int(duration), Int(seg.mapID),
        Int(seg.levelFrom), seg.levelTo ~= seg.levelFrom and Int(seg.levelTo) or "" }
    if kind == "stop" then
        fields[#fields + 1] = Milli(seg.x)
        fields[#fields + 1] = Milli(seg.y)
        fields[#fields + 1] = Int(seg.r)
        fields[#fields + 1] = seg.seconds ~= duration and Int(seg.seconds) or ""
        if shaped then
            fields[#fields + 1] = Int(seg.sdx * 100000)
            fields[#fields + 1] = Int(seg.sdy * 100000)
            fields[#fields + 1] = Int((seg.rho or 0) * 100)
        end
        fields[#fields + 1] = PackAct(seg.act)
        fields[#fields + 1] = seg.subZone or ""
    elseif kind == "road" then
        if act ~= "" then fields[#fields + 1] = act end
        fields[#fields + 1] = seg.pts or ""
    elseif kind == "flight" or kind == "boat" then
        fields[#fields + 1] = Int(seg.mapID1)
        fields[#fields + 1] = Milli(seg.x1)
        fields[#fields + 1] = Milli(seg.y1)
        fields[#fields + 1] = Int(seg.mapID2)
        fields[#fields + 1] = Milli(seg.x2)
        fields[#fields + 1] = Milli(seg.y2)
        if kind == "boat" then
            fields[#fields + 1] = seg.pts1 or ""
            fields[#fields + 1] = seg.pts2 or ""
        end
    else
        fields[#fields + 1] = Int(seg.instanceID)
        fields[#fields + 1] = seg.instanceType or ""
        fields[#fields + 1] = Milli(seg.x)
        fields[#fields + 1] = Milli(seg.y)
        fields[#fields + 1] = Int(seg.seconds)
        if act ~= "" then fields[#fields + 1] = act end
        fields[#fields + 1] = seg.name or ""
    end
    local line = table.concat(fields, ";")
    local id = ns.JourneyID(seg.diaryRecordID)
    return id and ("%.0f|%s"):format(id, line) or line
end
Segments.Pack = Pack

-- How many fields each kind has: the last takes the rest of the line.
local FIELDS = { s = 12, S = 15, r = 7, R = 8, f = 12, b = 14, d = 12, D = 13 }

local function UnpackAct(text)
    if not text or text == "" then return nil end
    local act = {}
    for letter, n in text:gmatch("(%a)(%d+)") do
        local key = ACT_OF[letter]
        if key then act[key] = tonumber(n) end
    end
    return act
end

local function Payload(line)
    local serial, start = line:match("^(%d+)|()")
    local id = ns.JourneyID(tonumber(serial))
    return start and line:sub(start) or line, id
end

local function Unpack(line)
    if type(line) ~= "string" then return end
    local id
    line, id = Payload(line)
    local letter = line:sub(1, 1)
    local kind = KIND_OF[letter]
    if not kind then return nil end
    local count = FIELDS[letter]
    local f, at = {}, 1
    for i = 1, count - 1 do
        local stop = line:find(";", at, true)
        if not stop then
            f[i] = line:sub(at)
            at = #line + 1
            break
        end
        f[i] = line:sub(at, stop - 1)
        at = stop + 1
    end
    if #f == count - 1 then f[count] = line:sub(at) end
    local function N(i) return tonumber(f[i] or "") end
    local function M(i) local n = N(i) return n and n / 1000 end
    local function S(i) return f[i] ~= "" and f[i] or nil end

    local from, duration = N(2), N(3)
    if not from or not duration or from < 0 or duration < 0 or from + duration >= math.huge then return end
    local seg = { kind = kind, from = from, to = from + duration, mapID = N(4), levelFrom = N(5), diaryRecordID = id }
    seg.levelTo = N(6) or seg.levelFrom
    if kind == "stop" then
        seg.x, seg.y, seg.r = M(7), M(8), N(9)
        seg.seconds = N(10) or (seg.to - seg.from)
        local at = 11
        if letter == "S" then
            local sdx, sdy, rho = N(11), N(12), N(13)
            if sdx and sdy then seg.sdx, seg.sdy, seg.rho = sdx / 100000, sdy / 100000, (rho or 0) / 100 end
            at = 14
        end
        seg.act = UnpackAct(f[at])
        seg.subZone = S(at + 1)
    elseif kind == "road" then
        if letter == "R" then
            seg.act = UnpackAct(f[7])
            seg.pts = f[8] or ""
        else
            seg.pts = f[7] or ""
        end
    elseif kind == "flight" or kind == "boat" then
        seg.mapID1, seg.x1, seg.y1 = N(7), M(8), M(9)
        seg.mapID2, seg.x2, seg.y2 = N(10), M(11), M(12)
        if kind == "boat" then seg.pts1, seg.pts2 = S(13), S(14) end
    else
        seg.instanceID, seg.instanceType = N(7), S(8)
        seg.x, seg.y, seg.seconds = M(9), M(10), N(11) or 0
        if letter == "D" then
            seg.act = UnpackAct(f[12])
            seg.name = S(13)
        else
            seg.name = S(12)
        end
    end
    return seg
end
Segments.Unpack = Unpack

-- A history block keeps the exact previous lines with one SavedVariables
-- table entry for the group. The newline delimiter is only used for lines
-- that cannot contain it. Old table records and unknown lines stay separate.
local BLOCK_ROWS, ROWS_PER_TURN = 128, 1024
local MUTABLE_TAIL = 2

local function ReadBlock(raw, list)
    local size, from = raw:match("^@(%d+)\n()")
    size = tonumber(size)
    if not size or size < 2 or size > BLOCK_ROWS then return end
    local first, count = #list + 1, 0
    for line in raw:sub(from):gmatch("[^\n]+") do
        count = count + 1
        if count > size then break end
        list[#list + 1] = Unpack(line)
    end
    if count ~= size then
        for i = #list, first, -1 do list[i] = nil end
    end
end

-- The segments as tables, oldest first, decoded once and kept in memory
-- (weakly, by record) while nothing else changes the saved list.
local decoded = setmetatable({}, { __mode = "k" })

local function ValidTable(item)
    return type(item) == "table" and KIND[item.kind] and type(item.from) == "number" and type(item.to) == "number"
        and item.from >= 0 and item.to >= item.from and item.to < math.huge
end

-- Add IDs without repacking old payloads; their original precision and
-- any trailing text remain intact. A malformed row stays saved but unread.
function Segments.VisitIDs(j, rewrite)
    if type(j.segments) ~= "table" then return end
    for i, item in ipairs(j.segments) do
        if ValidTable(item) then
            item.diaryRecordID = rewrite(item.diaryRecordID)
        elseif type(item) == "string" and Unpack(item) then
            local line, id = Payload(item)
            local assigned = rewrite(id)
            if assigned and assigned ~= id then
                j.segments[i] = ("%.0f|%s"):format(assigned, line)
                decoded[j] = nil
            end
        end
    end
end

function Segments.Read(j)
    if not j or type(j.segments) ~= "table" then return {} end
    local raw = j.segments
    local hit = decoded[j]
    if hit and hit.raw == raw and hit.n == #raw and hit.last == raw[#raw] then return hit.list end
    local list = {}
    for i = 1, #raw do
        local item = raw[i]
        if ValidTable(item) then
            list[#list + 1] = item
        elseif type(item) == "string" then
            if item:sub(1, 1) == "@" then
                ReadBlock(item, list)
            else
                list[#list + 1] = Unpack(item)
            end
        end
    end
    decoded[j] = { raw = raw, n = #raw, last = raw[#raw], list = list }
    return list
end

function Segments.Append(j, seg)
    local list = Segments.Read(j)
    local raw = j.segments
    raw[#raw + 1] = Pack(seg)
    list[#list + 1] = seg
    local hit = decoded[j]
    hit.n, hit.last = #raw, raw[#raw]
end

-- A tail may contain an unreadable record from an earlier save. Avoid
-- treating a decoded neighbour across that gap as a row capture can move.
function Segments.HasMutableTail(j, count)
    local raw = j.segments
    if type(raw) ~= "table" or #raw < count then return false end
    for i = #raw - count + 1, #raw do
        if not (ValidTable(raw[i]) or Unpack(raw[i])) then return false end
    end
    return true
end

-- Takes the newest segment back (Merge).
function Segments.RemoveLast(j)
    local list = Segments.Read(j)
    local raw = j.segments
    raw[#raw] = nil
    list[#list] = nil
    local hit = decoded[j]
    hit.n, hit.last = #raw, raw[#raw]
end

local function CanPack(line)
    if type(line) ~= "string" or line:find("\n", 1, true) then return false end
    local offset = line:match("^%d+|()") or 1
    local letter, from, span = line:match("^(%a);(%d+);(%d+);", offset)
    return KIND_OF[letter] ~= nil and tonumber(from) + tonumber(span) < math.huge
end

-- Stage a replacement list in bounded turns. The two newest rows are
-- written by live stop merging and must remain individual observations.
-- Each logical row keeps the same ordinal, bytes and identity on commit.
function Segments.PlanCompaction(j)
    local raw = type(j) == "table" and j.segments
    if type(raw) ~= "table" or #raw < MUTABLE_TAIL + 2 then return end
    local n, last = #raw, raw[#raw]
    local cursor, changed = 1, false
    local batch, replacement = {}, {}
    local function Flush()
        local size = #batch
        if size > 1 then
            replacement[#replacement + 1] = "@" .. size .. "\n" .. table.concat(batch, "\n")
            changed = true
        elseif size == 1 then
            replacement[#replacement + 1] = batch[1]
        end
        batch = {}
    end
    return function()
        if j.segments ~= raw or #raw ~= n or raw[n] ~= last then return "retry" end
        local cut = n - MUTABLE_TAIL
        local finish = math.min(cut, cursor + ROWS_PER_TURN - 1)
        for i = cursor, finish do
            local row = raw[i]
            if CanPack(row) then
                batch[#batch + 1] = row
                if #batch == BLOCK_ROWS then Flush() end
            else
                Flush()
                replacement[#replacement + 1] = row
            end
        end
        cursor = finish + 1
        if cursor <= cut then return "more" end
        Flush()
        if not changed then return "done" end
        for i = cut + 1, n do replacement[#replacement + 1] = raw[i] end
        j.segments = replacement
        -- Representation alone changes. Keep an already-decoded route and
        -- its live tail tables intact so an open reader sees the same facts.
        local hit = decoded[j]
        if hit and hit.raw == raw and hit.n == n and hit.last == last then
            hit.raw, hit.n, hit.last = replacement, #replacement, last
        end
        return "done"
    end
end

-- The loaded diary can contain several owners. Repacking is independent
-- of the current character's capture settings and never reaches another
-- book. Stop when the selected SavedVariables change or are wiped.
function Segments.CompactHistory(routes)
    if not (C_Timer and C_Timer.After) then return end
    local book, generation = ns.history, ns.wipeGeneration
    local owners = {}
    for owner, route in pairs(routes) do
        if type(route) == "table" and type(route.segments) == "table" and #route.segments >= MUTABLE_TAIL + 2 then
            owners[#owners + 1] = owner
        end
    end
    local index, route, compact = 0
    local function Step()
        if book ~= ns.history or generation ~= ns.wipeGeneration or book.journey ~= routes then return end
        if InCombatLockdown and ns.Plain(InCombatLockdown()) then ns.After(1, Step); return end
        if compact then
            local status = routes[owners[index]] == route and compact() or "done"
            if status == "retry" then compact = Segments.PlanCompaction(route) end
            if status == "done" then compact = nil end
        end
        if not compact then
            repeat
                index = index + 1
                if not owners[index] then return end
                route = routes[owners[index]]
                compact = Segments.PlanCompaction(route)
            until compact
        end
        ns.After(0, Step)
    end
    if #owners > 0 then ns.After(0, Step) end
end

-- A road's points as the record keeps them: one short string, two
-- characters a coordinate (its thousandths, 0 to 1000, in a 64-letter
-- alphabet that SavedVariables writes as it is). A table of numbers is
-- written one value a line, which over a levelling run came to five times
-- the storage budget (JRN-19); the string keeps the same three decimals.
local DIGITS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
local VALUE = {}
for i = 1, #DIGITS do VALUE[DIGITS:byte(i)] = i - 1 end

local function Encode(v)
    local n = math.floor(math.max(0, math.min(1, v)) * 1000 + 0.5)
    local hi, lo = math.floor(n / 64), n % 64
    return DIGITS:sub(hi + 1, hi + 1) .. DIGITS:sub(lo + 1, lo + 1)
end

function Segments.PackCrumbs(kept)
    local parts = {}
    for i = 1, #kept do
        parts[#parts + 1] = Encode(kept[i].x) .. Encode(kept[i].y)
    end
    return table.concat(parts)
end
function Segments.PackPoints(flat)
    local kept = {}
    for i = 1, #flat, 2 do kept[#kept + 1] = { x = flat[i], y = flat[i + 1] } end
    return Segments.PackCrumbs(kept)
end

-- A road's points, flat: { x1, y1, x2, y2, ... } on its zone map. The one
-- way the sheet and the recap read them, so how a road is stored stays this
-- file's business. Unpacked once per road and remembered (weakly).
local unpacked = setmetatable({}, { __mode = "k" })

function Segments.Points(seg)
    local pts = seg.pts
    if type(pts) ~= "string" then return pts or {} end
    local hit = unpacked[seg]
    if hit and hit.pts == pts then return hit.list end
    local list = {}
    for i = 1, #pts - 1, 2 do
        local hi, lo = VALUE[pts:byte(i)], VALUE[pts:byte(i + 1)]
        if hi and lo then list[#list + 1] = (hi * 64 + lo) / 1000 end
    end
    unpacked[seg] = { pts = pts, list = list }
    return list
end
