-- luajit Dev/Replay/run.lua [trace] [--session n] [--addon path] [--details | --facts | --groups | --decisions | --diagnostics [--quest ID]]
local here = (arg[0] or ""):match("^(.*)[/\\]") or "."
local root = here .. "/../.."
local Trace, Replay = dofile(here .. "/Trace.lua"), dofile(here .. "/Replay.lua")
local path, addon, mode, session, quest
local i = 1
while i <= #arg do
    if arg[i] == "--addon" then
        i = i + 1
        addon = assert(arg[i], "missing --addon path")
    elseif arg[i] == "--session" then
        i = i + 1
        session = tonumber(arg[i])
        assert(session and session > 0 and session % 1 == 0, "--session needs a positive integer")
    elseif arg[i] == "--quest" then
        i = i + 1
        local value = arg[i]
        quest = value and value:match("^%d+$") and tonumber(value)
        assert(quest and quest > 0 and quest <= 2147483647, "--quest needs a positive quest ID")
    elseif arg[i] == "--details" or arg[i] == "--facts" or arg[i] == "--groups" or arg[i] == "--decisions"
        or arg[i] == "--diagnostics" then
        assert(not mode, "choose one of --details, --facts, --groups, --decisions and --diagnostics")
        mode = arg[i]
    elseif arg[i] == "--help" then
        print("luajit Dev/Replay/run.lua [trace.sdr or recorder SavedVariables] [--session n] "
            .. "[--addon checkout] [--details | --facts | --groups | --decisions | --diagnostics [--quest ID]]")
        return
    else
        assert(not path and arg[i]:sub(1, 1) ~= "-", "unexpected argument: " .. arg[i])
        path = arg[i]
    end
    i = i + 1
end
assert(not quest or mode == "--diagnostics", "--quest requires --diagnostics")
local trace = Trace.Read(path or (here .. "/Examples/QuestOuting.sdr"), session)
if mode == "--diagnostics" then
    io.stdout:write(Trace.Diagnostics(trace, quest))
    return
end
local result = Replay.Run(trace, addon or root, root, nil, nil, mode == "--decisions")
local output
if mode == "--facts" then output = Replay.Facts(result)
elseif mode == "--groups" then output = Replay.Groups(result)
elseif mode == "--decisions" then output = dofile(here .. "/Decisions.lua").Markdown(result)
else output = Replay.Markdown(result, mode == "--details") end
io.stdout:write(output)
io.stderr:write(("Session %d/%d | %s | Client build %s | %s | %d trace frames | %d quest records | %d group interactions | %d outings%s\n")
    :format(trace.session, trace.sessions, trace.version, trace.build or "unknown", trace.locale or "enUS",
        result.events, #result.quests, #result.groups, #result.outings,
        trace.complete and "" or " | incomplete trace"))
local status = Trace.Status(trace)
if status then io.stderr:write(status, "\n") end
