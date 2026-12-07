-- The collector's SavedVariables is data. Accept only its flat ASCII string
-- array, or the same rows in a plain .sdr fixture. Never load a trace as Lua.
local Trace = {}
local MAX_ROWS, MAX_MS = 90000, 24 * 3600 * 1000
-- A SavedVariables file adds quoting and indices to the 72 MiB of row data.
local ARCHIVE_ROWS, ARCHIVE_BYTES = 270000, 96 * 1024 * 1024
local BLOCK_BYTES, CAPTURE_BYTES = 64 * 1024, 36 * 1024 * 1024 + MAX_ROWS
local META_WIDTH = { SDR1 = 4, SDR2 = 4, SDR3 = 5, SDR4 = 5, SDR5 = 6, SDR6 = 7 }
local widths = { S = 21, Q = 3, G = 6, E = 7, W = 8, C = 9, T = 11, P = 7, D = 3, END = 2 }
local diagnosticWidths = { REG = 4, PROBE = 6, OBS = 14, PROBEEND = 4 }

local event = {
    QUEST_ACCEPTED = 2, QUEST_LOG_UPDATE = 0, QUEST_REMOVED = 1, QUEST_TURNED_IN = 3,
    PLAYER_LEVEL_UP = 3, PLAYER_REGEN_DISABLED = 0, PLAYER_REGEN_ENABLED = 0,
    PLAYER_DEAD = 0, PLAYER_UNGHOST = 0, PLAYER_ALIVE = 0,
    ZONE_CHANGED = 0, ZONE_CHANGED_INDOORS = 0, ZONE_CHANGED_NEW_AREA = 0,
    PLAYER_ENTERING_WORLD = 0, PLAYER_LEAVING_WORLD = 0,
    GROUP_ROSTER_UPDATE = 0,
    UPDATE_TRADESKILL_CAST_STOPPED = 0, TRADE_SKILL_CLOSE = 0,
}
local questEvents = { "QUEST_ACCEPTED", "QUEST_LOG_UPDATE", "QUEST_REMOVED", "QUEST_TURNED_IN" }
local questTitleEvents = { QUEST_ACCEPTED = true, QUEST_REMOVED = true, QUEST_TURNED_IN = true }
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

-- SDR6 adds typed, fictional observations. Recorder formats keep their event allowlists.
local function required(read)
    return function(value) return assert(read(value), "missing scenario observation field") end
end
local function bounded(lo, hi)
    return function(value) return number(value, lo, hi, true) end
end
local function choice(...)
    local values = {}
    for _, value in ipairs({ ... }) do values[value] = true end
    return function(value)
        assert(values[value], "unexpected scenario observation value: " .. value)
        return value
    end
end
local actor, gameID, label = required(bounded(0, MAX_ROWS)), required(positive), required(public)
local scenarioFields = {
    identity = { label, choice("Alliance", "Horde"), label, gameID, label, gameID },
    difficulty = { bounded(1, 999), public },
    encounter = { positive, public, positive, required(bounded(2, 40)), choice("start", "success", "failure", "unknown") },
    reward = { gameID, gameID, label },
    ["craft-receipt"] = { gameID, label, gameID },
    ["quest-loot"] = { gameID, gameID, label, gameID, required(bounded(0, 1)), choice("gear", "stack") },
    kill = { actor, choice("npc", "player"), gameID, public, bounded(1, 60), bounded(1, MAX_ROWS) },
    gather = { actor, gameID, label, gameID, actor },
    ["loot-open"] = { gameID, actor, gameID, label, gameID, choice("node", "npc"), required(bounded(0, 8)) },
    ["loot-take"] = {},
    ["loot-close"] = {},
    ["match-active"] = {},
    ["match-complete"] = { bounded(0, 1), required(bounded(1, 86400)) },
    note = { label, label },
}

local function scenarioObservation(line, index)
    local fields = fieldsOf(line)
    local schema = assert(scenarioFields[fields[3]], "unknown scenario observation: " .. tostring(fields[3]))
    split(line, #schema + 3, index)
    local args = {}
    for i, read in ipairs(schema) do args[i] = read(fields[i + 3]) end
    return { name = fields[3], args = args, n = #schema }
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

local registrations = { accepted = true, rejected = true, failed = true, unreadable = true }
local extraEvents = { PLAYER_LOGOUT = true, CHAT_MSG_LOOT = true,
    TRADE_SKILL_CRAFT_BEGIN = true, TRADE_SKILL_ITEM_CRAFTED_RESULT = true }
local watchedEvents = {}
for _, category in ipairs({ event, tradeEvents, extraEvents }) do
    for name in pairs(category) do watchedEvents[#watchedEvents + 1] = name end
end
table.sort(watchedEvents)
local endings = { manual = true, logout = true, ["archive-limit"] = true, ["row-limit"] = true,
    ["byte-limit"] = true, ["time-limit"] = true, ["sampler-failed"] = true }
local probeEnds = { manual = true, ["time-limit"] = true, ["attempt-limit"] = true,
    ["world-transition"] = true, ["timer-failed"] = true }
local valueMarkers = { ["nil"] = true, secret = true, unreadable = true, unavailable = true, failed = true }
local readyEvents = { quest = "QUEST_DATA_LOAD_RESULT", item = "ITEM_DATA_LOAD_RESULT" }

local function diagnosticNumber(value, min, max)
    assert(value:match("^%d+$") and #value <= 10, "invalid diagnostic number")
    return assert(number(value, min, max, true))
end

local function flagToken(value)
    return value == "0" or value == "1" or valueMarkers[value]
end

local function questID(frame)
    if frame.event == "QUEST_ACCEPTED" then return frame.args[frame.n] end
    return frame.args[1]
end

-- This only describes the retained event stream in the capture window.
-- A registered event establishes neither delivery outside that window
-- nor the underlying quest outcome.
function Trace.QuestCoverage(trace, target)
    local counts = {}
    for _, name in ipairs(questEvents) do counts[name] = { matches = 0, unreadable = 0 } end
    for _, frame in ipairs(trace.frames) do
        local count = counts[frame.event]
        if count then
            local id = questID(frame)
            if frame.event == "QUEST_LOG_UPDATE" or (id and id > 0 and (not target or id == target)) then
                count.matches = count.matches + 1
            elseif not id or id == 0 then
                count.unreadable = count.unreadable + 1
            end
        end
    end
    local registered = trace.registration or {}
    local watchesWorld = registered.PLAYER_ENTERING_WORLD == "accepted" and registered.PLAYER_LEAVING_WORLD == "accepted"
    for name, count in pairs(counts) do
        local registration = registered[name]
        if count.matches > 0 then count.status = "observed"
        elseif registration and registration ~= "accepted" and registration ~= "unreadable" then
            count.status = "unavailable"
        elseif not trace.complete or not registration or registration ~= "accepted"
            or trace.ending.integrity ~= "ok" or not watchesWorld or trace.worldGaps > 0 or count.unreadable > 0 then
            count.status = "unknown"
        else count.status = "empty" end
    end
    return counts
end

local function ParseProbe(trace, active, kind, f, at)
    local window = diagnosticNumber(f[3], 1, 4)
    if kind == "PROBE" then
        assert(not active and window == #trace.probes + 1 and readyEvents[f[4]] and registrations[f[6]],
            "invalid probe start")
        local id = f[5] ~= "~" and diagnosticNumber(f[5], 1, 2147483647) or nil
        assert(id or f[4] == "quest", "item probe needs an ID")
        local probe = { number = window, kind = f[4], id = id, started = at, registration = f[6],
            attempts = {}, observations = {} }
        trace.probes[window] = probe
        return probe
    end
    assert(active and window == active.number, "diagnostic row has no active probe")
    if kind == "PROBEEND" then
        local captureReason = f[4]:match("^capture%-(.+)$")
        assert(probeEnds[f[4]] or endings[captureReason], "invalid probe end")
        active.ending, active.finished = f[4], at
        return nil
    end

    local attempt = diagnosticNumber(f[4], 1, 24)
    local trigger, phase = f[5], f[6]
    local id = diagnosticNumber(f[7], 1, 2147483647)
    local load = trigger == readyEvents[active.kind]
    assert(trigger == "start" or trigger == "sample" or load
        or (active.kind == "quest" and (questTitleEvents[trigger] or trigger == "QUEST_LOG_UPDATE")),
        "invalid probe trigger")
    assert((load and flagToken(f[8])) or (not load and f[8] == "-"), "invalid probe load result")
    assert(f[12] == "0" or f[12] == "1", "invalid probe clock marker")
    if phase == "timer-failed" then
        assert(f[9] == "-" and f[10] == "-" and f[11] == "-" and f[13] == "-", "values on failed timer")
    else
        assert(flagToken(f[13]), "invalid probe lockdown result")
        if active.kind == "quest" then
            if not valueMarkers[f[9]] then diagnosticNumber(f[9], 0, 65535) end
            assert(flagToken(f[10]) and (flagToken(f[11]) or f[11] == "truncated"), "invalid quest observation")
        else
            assert(f[9] == "-" and f[10] == "-" and flagToken(f[11]), "invalid item observation")
        end
    end
    assert(active.id == id or (not active.id and questTitleEvents[trigger]), "probe ID changed")
    active.id = id
    local triggerAt = f[14] ~= "~" and diagnosticNumber(f[14], active.started, at) or nil
    local observation = { at = at, attempt = attempt, trigger = trigger, triggerAt = triggerAt, phase = phase, signal = f[8],
        index = f[9], completed = f[10], readiness = f[11], timed = f[12] == "1", lockdown = f[13] }
    if phase == "immediate" then
        assert(attempt == #active.attempts + 1, "invalid probe attempt order")
        active.attempts[attempt] = { immediate = observation }
    else
        local prior = active.attempts[attempt]
        assert((phase == "followup" or phase == "timer-failed") and prior and not prior.followup
            and prior.immediate.trigger == trigger and prior.immediate.signal == f[8]
            and prior.immediate.triggerAt == triggerAt, "unmatched probe follow-up")
        prior.followup = observation
    end
    active.observations[#active.observations + 1] = observation
    return active
end

local function readFile(path)
    local file = assert(io.open(path, "rb"))
    local input = file:read(ARCHIVE_BYTES + 1) or ""
    file:close()
    return input
end

local decompress
local function CaptureRows(lines, first, finish)
    local selected, total = {}, 0
    local compressed
    local function add(line)
        assert(#selected < MAX_ROWS, "trace row limit exceeded")
        selected[#selected + 1] = line
    end
    for i = first, finish do
        local line = lines[i]
        if i > first + 1 and line:sub(1, 3) == "Z1|" then
            assert(#line <= BLOCK_BYTES, "invalid recorder block size")
            local size, payload = line:match("^Z1|(%d+)|(.+)$")
            size = tonumber(size)
            assert(size and size >= 1 and size <= BLOCK_BYTES and #payload < size, "invalid recorder block size")
            total, compressed = total + size + 1, true
            assert(total <= CAPTURE_BYTES, "inflated recording size limit exceeded")
            if not decompress then
                local here = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")
                decompress = dofile(here .. "Zlib.lua")
            end
            local plain = decompress(payload, size)
            for row in (plain .. "\n"):gmatch("([^\n]*)\n") do
                local kind = row:match("^([A-Z]+)|")
                assert(kind and kind ~= "META", "invalid compressed recorder row")
                add(row)
            end
        else
            total = total + #line + 1
            if compressed then assert(total <= CAPTURE_BYTES, "inflated recording size limit exceeded") end
            add(line)
        end
    end
    return selected
end

local function parse(input, session)
    assert(#input <= ARCHIVE_BYTES, "recording file size limit exceeded")
    local lines = rows(input)
    assert(META_WIDTH[lines[1]], "expected an SDR1 through SDR6 trace")
    local starts = {}
    for index, line in ipairs(lines) do
        if META_WIDTH[line] then starts[#starts + 1] = index end
    end
    session = session or #starts
    local first = assert(starts[session], "session must be between 1 and " .. #starts)
    local finish = (starts[session + 1] or (#lines + 1)) - 1
    lines = CaptureRows(lines, first, finish)
    first, finish = 1, #lines
    local version = lines[first]
    local meta = split(lines[first + 1], META_WIDTH[version], first + 1)
    assert(meta[1] == "META", "expected trace metadata")
    local enteredWorld = false
    if META_WIDTH[version] >= 5 then
        enteredWorld = flag(meta[5])
        assert(enteredWorld ~= nil, "missing world-entry flag")
    end
    local trace = { version = version, epoch = assert(number(meta[2], 946684800, 4102444799, true)),
        build = text(meta[3]), locale = text(meta[4]), enteredWorld = enteredWorld,
        frames = {}, session = session, sessions = #starts }
    local scenario = version == "SDR6"
    local diagnostics = version == "SDR5" or scenario
    local mixed = diagnostics or version == "SDR4"
    if scenario then trace.utcOffset = assert(number(meta[7], -720, 840, true), "missing scenario UTC offset") end
    if diagnostics then
        assert(meta[3] == "~" or (meta[3]:match("^%d+$") and #meta[3] <= 10), "invalid diagnostic build")
        assert(meta[4] == "~" or meta[4]:match("^[a-z][a-z][A-Z][A-Z]$"), "invalid diagnostic locale")
        trace.capture = diagnosticNumber(meta[6], 1, ARCHIVE_ROWS)
        trace.registration, trace.probes = {}, {}
    end
    trace.ending = { reason = "unknown", integrity = "unknown" }
    trace.worldGaps = 0
    local i, last, tradeOwner, activeProbe = first + 2, 0, nil, nil
    local replayAt, loading = 0, false
    while i <= finish do
        local kind = lines[i]:match("^([A-Z]+)|")
        local diagnosticWidth = diagnostics and diagnosticWidths[kind]
        local width = (scenario and kind == "X" and #fieldsOf(lines[i])) or diagnosticWidth or (diagnostics and kind == "END" and 4) or widths[kind]
        local f = split(lines[i], assert(width, "unknown trace row " .. i), i)
        local at = assert(number(f[2], last, MAX_MS, true), "missing trace timestamp")
        last = at
        local entry = { at = at, kind = kind }
        if diagnosticWidth then
            entry = nil
            if kind == "REG" then
                assert(at == 0 and #trace.frames == 0 and #trace.probes == 0
                    and (event[f[3]] or tradeEvents[f[3]] or extraEvents[f[3]])
                    and registrations[f[4]] and not trace.registration[f[3]], "invalid event registration record")
                trace.registration[f[3]] = f[4]
            else
                assert(#trace.frames > 0, "probe before initial state")
                activeProbe = ParseProbe(trace, activeProbe, kind, f, at)
            end
        elseif kind == "X" then
            local observation = scenarioObservation(lines[i], i)
            if observation.name == "identity" then
                assert(at == 0 and not trace.identity, "scenario identity must appear once at time zero")
                trace.identity = observation.args
            end
            entry.observation = observation
        elseif kind == "S" then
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
            assert(mixed, "craft snapshots require SDR4 or later")
            entry.recipe = { id = assert(positive(f[3]), "missing recipe ID"), name = public(f[4]),
                learned = flag(f[5]), itemID = positive(f[6]), profession = public(f[7]), skill = positive(f[8]) }
        elseif kind == "C" then
            assert(mixed, "craft results require SDR4 or later")
            entry.craft = { itemID = assert(positive(f[3]), "missing crafted item ID"), name = public(f[4]),
                quantity = positive(f[5]), copy = number(f[6], 1, MAX_ROWS, true), operationID = positive(f[7]),
                maximum = positive(f[8]), equippable = flag(f[9]) }
        elseif kind == "P" then
            assert(mixed, "loot receipts require SDR4 or later")
            entry.loot = { member = assert(number(f[3], 0, MAX_ROWS, true), "missing loot owner"),
                itemID = assert(positive(f[4]), "missing loot item ID"), name = assert(public(f[5]), "missing loot item name"),
                quantity = assert(positive(f[6]), "missing loot quantity"), quality = number(f[7], 0, 8, true) }
        elseif kind == "D" then
            assert(mixed, "death recaps require SDR4 or later")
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
            assert(mixed and tradeEvents[f[3]], "invalid trade event")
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
            if f[3] == "PLAYER_LEAVING_WORLD" then
                tradeOwner = nil
                if not loading then trace.worldGaps = trace.worldGaps + 1 end
                loading = true
            elseif f[3] == "PLAYER_ENTERING_WORLD" then
                if not loading and not (trace.enteredWorld and at == 0) then trace.worldGaps = trace.worldGaps + 1 end
                loading = false
            end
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
            if diagnostics then
                assert(endings[f[3]] and (f[4] == "ok" or f[4] == "clock-gap"), "invalid capture end")
                trace.ending = { reason = f[3], integrity = f[4], at = at }
                trace.complete = f[3] == "manual" or f[3] == "logout"
                -- A limit marker records when the recorder stopped. Replaying
                -- timers past the last gameplay row would invent extra time.
                if not trace.complete then entry = nil end
            else
                trace.complete = true
                trace.ending = { reason = "legacy-end", integrity = "unknown", at = at }
            end
        end
        if entry then
            trace.frames[#trace.frames + 1] = entry
            replayAt = at
        end
        i = i + 1
    end
    assert(trace.frames[1] and trace.frames[1].kind == "S" and trace.frames[1].at == 0, "trace needs initial player state")
    assert(not scenario or trace.identity, "missing scenario identity")
    trace.duration = replayAt
    trace.questCoverage = Trace.QuestCoverage(trace)
    return trace, lines, first, finish
end

function Trace.Parse(input, session)
    local trace = parse(input, session)
    return trace
end

function Trace.Read(path, session)
    return Trace.Parse(readFile(path), session)
end

function Trace.Status(trace)
    if not trace.capture then return end
    local accepted = 0
    for _, result in pairs(trace.registration) do
        if result == "accepted" then accepted = accepted + 1 end
    end
    return ("Capture #%d | End %s | Integrity %s | %d/%d registrations accepted | %d world transitions | %d probe windows")
        :format(trace.capture, trace.ending.reason, trace.ending.integrity, accepted, #watchedEvents,
            trace.worldGaps, #trace.probes)
end

local function shown(value)
    if value == "1" then return "true" end
    if value == "0" then return "false" end
    return value
end

function Trace.Diagnostics(trace, target)
    local lines = {
        ("Session %d/%d | %s | Client build %s | Locale %s | Start epoch %d")
            :format(trace.session, trace.sessions, trace.version, trace.build or "unknown", trace.locale or "unknown", trace.epoch),
        Trace.Status(trace) or ("End " .. trace.ending.reason .. " | Registration and probe metadata unavailable"),
        ("Last gameplay replay time %d ms%s"):format(trace.duration,
            trace.ending.at and (" | End recorded at %d ms"):format(trace.ending.at) or ""),
    }
    local function Coverage(id)
        lines[#lines + 1] = id and ("Retained quest events for quest #" .. id) or "Retained quest events"
        local coverage = id and Trace.QuestCoverage(trace, id) or trace.questCoverage
        for _, name in ipairs(questEvents) do
            local value = coverage[name]
            if name == "QUEST_LOG_UPDATE" then
                lines[#lines + 1] = ("  %s  %s (%d global log updates)"):format(name, value.status, value.matches)
            else
                lines[#lines + 1] = ("  %s  %s (%d matching, %d unreadable IDs)")
                    :format(name, value.status, value.matches, value.unreadable)
            end
        end
    end
    Coverage(target)
    lines[#lines + 1] = "Quest removal alone leaves the hand-in unresolved."
    if trace.registration then
        lines[#lines + 1] = "Gameplay registrations"
        for _, name in ipairs(watchedEvents) do
            lines[#lines + 1] = "  " .. name .. "  " .. (trace.registration[name] or "unknown")
        end
    end
    for _, probe in ipairs(trace.probes or {}) do
        lines[#lines + 1] = ("Probe %d | %s %s | %d ms | %s%s | %s %s")
            :format(probe.number, probe.kind, probe.id or "awaiting ID", probe.started, probe.ending or "unknown end",
                probe.finished and (" at %d ms"):format(probe.finished) or "",
                readyEvents[probe.kind], probe.registration)
        for _, sample in ipairs(probe.observations) do
            local values = probe.kind == "quest"
                and ("log-index=%s flagged-completed=%s title-present=%s")
                    :format(sample.index, shown(sample.completed), shown(sample.readiness))
                or ("item-cached=%s"):format(shown(sample.readiness))
            lines[#lines + 1] = ("  %d ms%s | attempt %d %s | %s at %s | load-result=%s %s lockdown=%s")
                :format(sample.at, sample.timed and "" or " (clock unavailable)", sample.attempt, sample.phase,
                    sample.trigger, sample.triggerAt and (sample.triggerAt .. " ms") or "unknown time",
                    shown(sample.signal), values, shown(sample.lockdown))
        end
        for n, attempt in ipairs(probe.attempts) do
            if not attempt.followup then
                lines[#lines + 1] = ("  Attempt %d follow-up missing (%s)"):format(n, probe.ending or "unknown end")
            end
        end
        if probe.kind == "quest" and probe.id and target ~= probe.id then Coverage(probe.id) end
    end
    return table.concat(lines, "\n") .. "\n"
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
local REVIEW_EPOCH = 1736942400

function Trace.Review(input, session, approved)
    local trace, lines, first, finish = parse(input, session)
    assert(trace.version ~= "SDR6", "SDR6 is reserved for generated fictional input")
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
        if kind ~= "META" or trace.version ~= "SDR5" then
            for column, label in pairs(reviewLabels[kind] or {}) do f[column] = keep(f[column], label) end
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
