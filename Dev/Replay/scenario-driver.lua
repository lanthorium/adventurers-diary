local here = (arg[0] or ""):match("^(.*)[/\\]") or "."
local root = here .. "/../.."
local Trace = dofile(here .. "/Trace.lua")
local function write(path, content)
    local file = assert(io.open(path, "wb"))
    assert(file:write(content))
    assert(file:close())
end

local function quote(value)
    return '"' .. value:gsub('[%z\1-\31\\"]', function(byte)
        if byte == '"' or byte == "\\" then return "\\" .. byte end
        return ("\\u%04x"):format(byte:byte())
    end) .. '"'
end

local function json(value)
    local kind = type(value)
    if kind == "string" then return quote(value) end
    if kind == "number" or kind == "boolean" then return tostring(value) end
    if value == nil then return "null" end
    assert(kind == "table", "invalid value for diagnostic JSON")
    local parts, keys = {}, {}
    local array = true
    for key in pairs(value) do
        keys[#keys + 1] = key
        if type(key) ~= "number" or key < 1 or key > #value or key % 1 ~= 0 then array = false end
    end
    if array then
        for i = 1, #value do parts[i] = json(value[i]) end
        return "[" .. table.concat(parts, ",") .. "]"
    end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, key in ipairs(keys) do parts[#parts + 1] = quote(tostring(key)) .. ":" .. json(value[key]) end
    return "{" .. table.concat(parts, ",") .. "}"
end

local function dump(path, value) write(path, json(value) .. "\n") end

local function generate(out)
    local raw = {}
    for i = 3, #arg, 2 do raw[arg[i]] = arg[i + 1] end
    local Scenario = dofile(here .. "/Scenario.lua")
    local input, config = Scenario.Generate(raw, root)
    Trace.Parse(input)
    write(out .. "/trace.sdr", input)
    dump(out .. "/settings.json", config)
end

local function copyExports(out, result)
    local rows, main, details = {}, {}, {}
    for i, outing in ipairs(result.outings) do
        local prefix = ("outing-%02d"):format(i)
        write(out .. "/" .. prefix .. "-diary.txt", outing.main or "")
        write(out .. "/" .. prefix .. "-details.txt", outing.expanded or "")
        main[#main + 1], details[#details + 1] = outing.main, outing.expanded
        rows[#rows + 1] = { timestamp = outing.at, main = outing.main ~= nil, expanded = outing.expanded ~= nil,
            mainClaims = outing.mainEvidence, expandedClaims = outing.evidence, filePrefix = prefix }
    end
    write(out .. "/diary.txt", table.concat(main, "\n\n"))
    write(out .. "/details.txt", table.concat(details, "\n\n"))
    return rows
end

local function inputSummary(trace)
    local observed, unreadable, zones = {}, 0, {}
    local function add(name) observed[name] = (observed[name] or 0) + 1 end
    for _, frame in ipairs(trace.frames) do
        local observation = frame.observation
        if observation and observation.name == "kill" then
            add("kill:" .. observation.args[2])
        elseif observation and observation.name == "encounter" then
            add("encounter:" .. observation.args[5])
        elseif observation then
            add(observation.name)
        else
            add(frame.event or frame.kind)
        end
        if frame.kind == "Q" and not frame.log then unreadable = unreadable + 1 end
        if frame.kind == "S" and frame.state.zone then
            local name = frame.state.zone
            if zones[#zones] ~= name then zones[#zones + 1] = name end
        end
    end
    return { counts = observed, unreadableQuestLogs = unreadable, zones = zones, durationMs = trace.duration }
end

local function replay(out, path, addon)
    local trace = Trace.Read(path)
    assert(trace.version == "SDR6", "the scenario runner expects a fictional SDR6 trace; use Dev/Replay/run.lua for a recorder export")
    local Replay = dofile(here .. "/Replay.lua")
    local result = Replay.Run(trace, addon, root)
    local outings = copyExports(out, result)
    local evidence = result.scenarioEvidence
    evidence.quests, evidence.groups, evidence.instanceLoot = result.quests, result.groups, result.loot
    evidence.workmanship, evidence.deaths = result.workmanship, result.deaths
    evidence.route = {}
    for _, row in ipairs(result.route or {}) do
        evidence.route[#evidence.route + 1] = { mapID = row.mapID, kind = row.kind, from = row.from, to = row.to }
    end
    dump(out .. "/evidence.json", { input = inputSummary(trace), intended = result.scenarioNotes,
        retained = evidence, outings = outings, build = trace.build, locale = trace.locale, utcOffset = trace.utcOffset,
        coverage = {
            "Input counts record offered observations. Retained rows are read from production capture or history.",
            "Main and expanded claim rows come from the dated diary renderer. Some passages have no structured claim.",
            "Warsong scoreboard and flags, quest XP and money, and unreadable death recap sources have no modeled values.",
            "The harness simulates client APIs and timers, including lexical loot templates; native client delivery and restrictions are outside replay.",
        },
    })
end

local ok, failure = pcall(function()
    if arg[1] == "generate" then generate(arg[2])
    elseif arg[1] == "replay" then replay(arg[2], arg[3], arg[4])
    else error("invalid scenario driver command", 0) end
end)
if not ok then
    io.stderr:write(tostring(failure), "\n")
    os.exit(1)
end
