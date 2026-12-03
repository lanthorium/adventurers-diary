-- The collector's SavedVariables is data. Accept only its flat ASCII string
-- array, or the same rows in a plain .sdr fixture. Never load a trace as Lua.
local Trace = {}
local MAX_ROWS, MAX_MS = 30000, 24 * 3600 * 1000
local ARCHIVE_ROWS, ARCHIVE_BYTES = 90000, 32 * 1024 * 1024
local META_WIDTH = { SDR1 = 4, SDR2 = 4, SDR3 = 5, SDR4 = 5 }
local widths = { S = 21, Q = 3, G = 6, E = 7, W = 8, C = 9, T = 11, P = 7, D = 3, END = 2 }

local event = {
    QUEST_ACCEPTED = 2, QUEST_LOG_UPDATE = 0, QUEST_REMOVED = 1, QUEST_TURNED_IN = 3,
    PLAYER_LEVEL_UP = 3, PLAYER_REGEN_DISABLED = 0, PLAYER_REGEN_ENABLED = 0,
    PLAYER_DEAD = 0, PLAYER_UNGHOST = 0, PLAYER_ALIVE = 0,
    ZONE_CHANGED = 0, ZONE_CHANGED_INDOORS = 0, ZONE_CHANGED_NEW_AREA = 0,
    PLAYER_ENTERING_WORLD = 0, PLAYER_LEAVING_WORLD = 0,
    GROUP_ROSTER_UPDATE = 0,
    UPDATE_TRADESKILL_CAST_STOPPED = 0, TRADE_SKILL_CLOSE = 0,
}
local tradeEvents = { TRADE_SHOW = true, TRADE_CLOSED = true, TRADE_PLAYER_ITEM_CHANGED = true,
    TRADE_TARGET_ITEM_CHANGED = true, TRADE_MONEY_CHANGED = true, TRADE_ACCEPT_UPDATE = true,
    UI_INFO_MESSAGE = true }
local damage = { SWING_DAMAGE = true, SPELL_DAMAGE = true, SPELL_PERIODIC_DAMAGE = true, RANGE_DAMAGE = true,
    DAMAGE_SHIELD = true, DAMAGE_SPLIT = true, ENVIRONMENTAL_DAMAGE = true }
local hazards = { DROWNING = true, FALLING = true, FATIGUE = true, FIRE = true, LAVA = true, SLIME = true }

local function rows(input)
    input = input:gsub("^\239\187\191", "")
    local out, wrapped, closed = {}, false, false
    for line in (input .. "\n"):gmatch("(.-)\r?\n") do
        local body = line:match("^%s*(.-)%s*$")
        if body ~= "" and not body:match("^%-%-") then
            local variable = body:match("^(%w+)%s*=%s*{%s*$")
            if #out == 0 and not wrapped
                and (variable == "AdventurersDiaryRecorderTrace" or variable == "SocialDiaryRecorderTrace") then
                wrapped = true
            elseif wrapped then
                assert(not closed, "unexpected content after recorder SavedVariables")
                if body:match("^}%s*;?$") then
                    closed = true
                else
                    local index, data = body:match('^%[(%d+)%]%s*=%s*"([^"]*)"%s*,%s*$')
                    if not data then
                        index, data = body:match('^%[(%d+)%]%s*=%s*"([^"]*)"%s*,%s*%-%- %[%d+%]$')
                    end
                    data = data or body:match('^"([^"]*)"%s*,%s*$')
                        or body:match('^"([^"]*)"%s*,%s*%-%- %[%d+%]$')
                    assert(data and (not index or tonumber(index) == #out + 1),
                        "invalid recorder SavedVariables row " .. (#out + 1))
                    out[#out + 1] = data
                end
            else
                out[#out + 1] = body
            end
            assert(#out <= ARCHIVE_ROWS, "recording file row limit exceeded")
        end
    end
    assert(not wrapped or closed, "unterminated recorder SavedVariables table")
    return out
end

local function fieldsOf(line)
    local fields = {}
    for word in (line .. "|"):gmatch("([^|]*)|") do fields[#fields + 1] = word end
    return fields
end

local function split(line, size, index)
    assert(line, "missing trace row " .. index)
    assert(not line:find("[^A-Za-z0-9._~%%|+%-]"), "invalid characters in trace row " .. index)
    local fields = fieldsOf(line)
    assert(#fields == size, "wrong field count in trace row " .. index)
    return fields
end

local function number(value, min, max, integer)
    if value == "~" then return nil end
    local n = tonumber(value)
    assert(n and n >= min and n <= max and (not integer or n % 1 == 0), "invalid number: " .. value)
    return n
end

local function text(value)
    if value == "~" then return nil end
    assert(#value <= 1800 and not value:gsub("%%%x%x", ""):find("[^A-Za-z0-9._-]"), "invalid encoded text")
    return (value:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end))
end

local function flag(value)
    local n = number(value, 0, 1, true)
    if n ~= nil then return n == 1 end
end

local function id(value) return number(value, 0, 2 ^ 53 - 1, true) end
local function positive(value) return number(value, 1, 2 ^ 53 - 1, true) end

local function public(value)
    local decoded = text(value)
    assert(not decoded or (not decoded:find("Player-", 1, true) and not decoded:find("Item-", 1, true)
        and not decoded:find("[%c|]")), "invalid public evidence text")
    return decoded
end

local function state(f)
    local instance = text(f[16])
    return {
        mapID = id(f[3]), x = number(f[4], -2, 2), y = number(f[5], -2, 2),
        worldX = number(f[6], -10000000, 10000000), worldY = number(f[7], -10000000, 10000000),
        worldInstance = id(f[8]), zone = text(f[9]), subZone = text(f[10]), level = id(f[11]),
        resting = flag(f[12]), dead = flag(f[13]), ghost = flag(f[14]), combat = flag(f[15]),
        instanceType = instance, instanceID = id(f[17]), instanceName = text(f[18]),
        afk = flag(f[19]), taxi = flag(f[20]), feign = flag(f[21]),
    }
end

local function readFile(path)
    local file = assert(io.open(path, "rb"))
    local input = file:read(ARCHIVE_BYTES + 1) or ""
    file:close()
    return input
end

local function parse(input, session)
    assert(#input <= ARCHIVE_BYTES, "recording file size limit exceeded")
    local lines = rows(input)
    assert(META_WIDTH[lines[1]], "expected an SDR1, SDR2, SDR3 or SDR4 trace")
    local starts = {}
    for index, line in ipairs(lines) do
        if META_WIDTH[line] then starts[#starts + 1] = index end
    end
    session = session or #starts
    local first = assert(starts[session], "session must be between 1 and " .. #starts)
    local finish = (starts[session + 1] or (#lines + 1)) - 1
    assert(finish - first + 1 <= MAX_ROWS, "trace row limit exceeded")
    local version = lines[first]
    local meta = split(lines[first + 1], META_WIDTH[version], first + 1)
    assert(meta[1] == "META", "expected trace metadata")
    local enteredWorld = false
    if META_WIDTH[version] == 5 then
        enteredWorld = flag(meta[5])
        assert(enteredWorld ~= nil, "missing world-entry flag")
    end
    local trace = { version = version, epoch = assert(number(meta[2], 946684800, 4102444799, true)),
        build = text(meta[3]), locale = text(meta[4]), enteredWorld = enteredWorld,
        frames = {}, session = session, sessions = #starts }
    local i, last, tradeOwner = first + 2, 0, nil
    while i <= finish do
        local kind = lines[i]:match("^([A-Z]+)|")
        local f = split(lines[i], assert(widths[kind], "unknown trace row " .. i), i)
        local at = assert(number(f[2], last, MAX_MS, true), "missing trace timestamp")
        last = at
        local entry = { at = at, kind = kind }
        if kind == "S" then
            entry.state = state(f)
        elseif kind == "Q" then
            local count = number(f[3], 0, 128, true)
            if count then
                entry.log = {}
                for _ = 1, count do
                    i = i + 1
                    local q = split(lines[i], 4, i)
                    assert(q[1] == "L", "expected quest log row " .. i)
                    local quest = { questID = assert(id(q[2]), "missing quest ID"), title = text(q[3]) }
                    entry.log[#entry.log + 1] = quest
                    local n = number(q[4], 0, 8, true)
                    if n then
                        quest.objectives = {}
                        for _ = 1, n do
                            i = i + 1
                            local o = split(lines[i], 6, i)
                            assert(o[1] == "O", "expected objective row " .. i)
                            quest.objectives[#quest.objectives + 1] = {
                                type = text(o[2]), text = text(o[3]), numFulfilled = id(o[4]),
                                numRequired = id(o[5]), finished = flag(o[6]),
                            }
                        end
                    end
                end
            end
        elseif kind == "G" then
            assert(version ~= "SDR1", "group snapshots require SDR2 or later")
            local group = { grouped = flag(f[3]), raid = flag(f[4]), size = number(f[5], 0, 40, true), members = {} }
            local maxSlots = group.raid and 40 or 4
            local count = assert(number(f[6], 0, maxSlots, true), "missing group member count")
            assert(group.grouped ~= false or count == 0, "solo group snapshot contains members")
            local lastSlot = 0
            for _ = 1, count do
                i = i + 1
                local m = split(lines[i], 9, i)
                assert(m[1] == "M", "expected group member row " .. i)
                local slot = assert(number(m[2], lastSlot + 1, maxSlots, true), "missing group slot")
                lastSlot = slot
                group.members[#group.members + 1] = {
                    slot = slot, id = assert(number(m[3], group.raid and 0 or 1, MAX_ROWS, true), "missing member ID"),
                    visible = flag(m[4]), guild = flag(m[5]), level = id(m[6]), class = text(m[7]),
                    classID = id(m[8]), dead = flag(m[9]),
                }
            end
            entry.group = group
        elseif kind == "W" then
            assert(version == "SDR4", "craft snapshots require SDR4")
            entry.recipe = { id = assert(positive(f[3]), "missing recipe ID"), name = public(f[4]),
                learned = flag(f[5]), itemID = positive(f[6]), profession = public(f[7]), skill = positive(f[8]) }
        elseif kind == "C" then
            assert(version == "SDR4", "craft results require SDR4")
            entry.craft = { itemID = assert(positive(f[3]), "missing crafted item ID"), name = public(f[4]),
                quantity = positive(f[5]), copy = number(f[6], 1, MAX_ROWS, true), operationID = positive(f[7]),
                maximum = positive(f[8]), equippable = flag(f[9]) }
        elseif kind == "P" then
            assert(version == "SDR4", "loot receipts require SDR4")
            entry.loot = { member = assert(number(f[3], 0, MAX_ROWS, true), "missing loot owner"),
                itemID = assert(positive(f[4]), "missing loot item ID"), name = assert(public(f[5]), "missing loot item name"),
                quantity = assert(positive(f[6]), "missing loot quantity"), quality = number(f[7], 0, 8, true) }
        elseif kind == "D" then
            assert(version == "SDR4", "death recaps require SDR4")
            local hits = {}
            local n = assert(number(f[3], 0, 32, true), "missing recap hit count")
            for _ = 1, n do
                i = i + 1
                local hit = split(lines[i], 11, i)
                assert(hit[1] == "H" and damage[hit[3]], "invalid recap event")
                local source, npc, actor = public(hit[4]), positive(hit[5]), number(hit[6], 0, MAX_ROWS, true)
                assert((not source and not npc and not actor) or (source == "npc" and npc and actor and actor > 0)
                    or (source == "player" and not npc and actor), "invalid recap actor")
                local name, available
                if source == "player" then available = flag(hit[7]) else name = public(hit[7]) end
                local hazard = public(hit[9])
                assert((not name or npc) and (not hazard or hazards[hazard]), "invalid recap source evidence")
                hits[#hits + 1] = { timestamp = assert(number(hit[2], trace.epoch - 30, trace.epoch + MAX_MS / 1000 + 30)),
                    event = hit[3], source = source, npc = npc, actor = actor, sourceName = name, hasPlayerName = available,
                    spellName = public(hit[8]),
                    environmentalType = hazard, causedDeath = flag(hit[10]), overkill = number(hit[11], -1e15, 1e15) }
            end
            entry.recap = hits
        elseif kind == "T" then
            assert(version == "SDR4" and tradeEvents[f[3]], "invalid trade event")
            local trade = { event = f[3], partner = assert(number(f[4], 1, MAX_ROWS, true), "missing trade actor"),
                moneyGiven = id(f[5]), moneyReceived = id(f[6]), accepted = flag(f[7]), otherAccepted = flag(f[8]),
                slot = number(f[9], 1, 6, true), outcome = number(f[10], 0, 1, true), given = {}, received = {} }
            if trade.event == "TRADE_SHOW" then tradeOwner = trade.partner
            else assert(tradeOwner == trade.partner, "trade snapshot changed partner") end
            assert((trade.event == "UI_INFO_MESSAGE") == (trade.outcome ~= nil), "invalid trade outcome")
            if trade.event == "UI_INFO_MESSAGE" then tradeOwner = nil end
            local n = assert(number(f[11], 0, 12, true), "missing trade item count")
            assert(n == 0 or (trade.event ~= "UI_INFO_MESSAGE" and trade.event ~= "TRADE_CLOSED"), "trade items after close")
            for _ = 1, n do
                i = i + 1
                local item = split(lines[i], 7, i)
                assert(item[1] == "I" and (item[2] == "given" or item[2] == "received"), "invalid trade direction")
                local slot = assert(number(item[3], 1, 6, true), "missing trade slot")
                assert(not trade[item[2]][slot], "duplicate trade slot")
                local copy = number(item[7], 1, MAX_ROWS, true)
                assert(not copy or (trade.event == "TRADE_PLAYER_ITEM_CHANGED" and item[2] == "given" and trade.slot == slot
                    and item[5] == "1"), "trade copy lacks an exact slot observation")
                trade[item[2]][slot] = { id = assert(positive(item[4]), "missing traded item ID"), copy = copy,
                    quantity = assert(positive(item[5]), "missing traded item quantity"),
                    name = assert(public(item[6]), "missing traded item name") }
            end
            entry.trade = trade
        elseif kind == "E" then
            if f[3] == "PLAYER_LEAVING_WORLD" then tradeOwner = nil end
            assert(version ~= "SDR1" or f[3] ~= "GROUP_ROSTER_UPDATE", "group events require SDR2 or later")
            local n = assert(event[f[3]], "unsupported event: " .. f[3])
            entry.event, entry.title, entry.args, entry.n = f[3], text(f[7]), {}, 0
            for arg = 1, 3 do
                local lower = f[3] == "PLAYER_LEVEL_UP" and arg > 1 and -(2 ^ 53 - 1) or 0
                local value = number(f[arg + 3], lower, 2 ^ 53 - 1, true)
                assert(not value or arg <= n, "unexpected event argument for " .. f[3])
                entry.args[arg] = value
                if value then entry.n = arg end
            end
        else
            assert(i == finish, "content after trace end")
            trace.complete = true
        end
        trace.frames[#trace.frames + 1] = entry
        i = i + 1
    end
    assert(trace.frames[1] and trace.frames[1].kind == "S" and trace.frames[1].at == 0, "trace needs initial player state")
    trace.duration = last
    return trace, lines, first, finish
end

function Trace.Parse(input, session)
    local trace = parse(input, session)
    return trace
end

function Trace.Read(path, session)
    return Trace.Parse(readFile(path), session)
end

-- Only explicitly reviewed public labels survive. IDs and typed flags carry
-- the evidence; original calendar time and guild relationships are removed.
local reviewLabels = {
    META = { [3] = "build", [4] = "locale" },
    S = { [9] = "zone", [10] = "landmark", [16] = "instance-type", [18] = "instance" },
    L = { [3] = "quest" },
    O = { [2] = "objective-type", [3] = "objective" },
    M = { [7] = "class" },
    W = { [4] = "recipe", [7] = "profession" },
    C = { [4] = "item" },
    P = { [5] = "item" },
    I = { [6] = "item" },
    H = { [8] = "spell" },
}
local questTitleEvents = { QUEST_ACCEPTED = true, QUEST_REMOVED = true, QUEST_TURNED_IN = true }
local REVIEW_EPOCH = 1736942400

function Trace.Review(input, session, approved)
    local trace, lines, first, finish = parse(input, session)
    local out, candidates = { trace.version }, {}
    approved = approved or {}
    local function keep(value, label)
        if value == "~" then return value end
        local key = label .. "|" .. value
        candidates[key] = true
        if approved[key] then return value end
        return "~"
    end

    for i = first + 1, finish do
        local f = fieldsOf(lines[i])
        local kind = f[1]
        for column, label in pairs(reviewLabels[kind] or {}) do
            f[column] = keep(f[column], label)
        end
        if kind == "META" then
            f[2] = tostring(REVIEW_EPOCH)
        elseif kind == "E" then
            f[7] = questTitleEvents[f[3]] and keep(f[7], "quest") or "~"
        elseif kind == "M" then
            f[5] = "~"
        elseif kind == "H" then
            f[2] = ("%.8f"):format(REVIEW_EPOCH + (tonumber(f[2]) - trace.epoch))
            if text(f[4]) == "npc" then f[7] = keep(f[7], "npc") end
        elseif kind == "P" and f[5] == "~" then
            f[5] = "Item%20" .. f[4]
        elseif kind == "I" and f[6] == "~" then
            f[6] = "Item%20" .. f[4]
        end
        out[#out + 1] = table.concat(f, "|")
    end

    local inventory = {}
    for key in pairs(candidates) do inventory[#inventory + 1] = key end
    table.sort(inventory)
    return table.concat(out, "\n") .. "\n", table.concat(inventory, "\n") .. "\n"
end

function Trace.ReadReview(path, session, approved)
    return Trace.Review(readFile(path), session, approved)
end

return Trace
