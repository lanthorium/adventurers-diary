-- luajit Dev/Replay/run.lua [trace] [--session n] [--addon path] [--details | --facts | --groups]
local here = (arg[0] or ""):match("^(.*)[/\\]") or "."
local root = here .. "/../.."
local Trace, Replay = dofile(here .. "/Trace.lua"), dofile(here .. "/Replay.lua")
local path, addon, mode, session
local i = 1
while i <= #arg do
    if arg[i] == "--addon" then
        i = i + 1
        addon = assert(arg[i], "missing --addon path")
    elseif arg[i] == "--session" then
        i = i + 1
        session = tonumber(arg[i])
        assert(session and session > 0 and session % 1 == 0, "--session needs a positive integer")
    elseif arg[i] == "--details" or arg[i] == "--facts" or arg[i] == "--groups" then
        assert(not mode, "choose one of --details, --facts and --groups")
        mode = arg[i]
    elseif arg[i] == "--help" then
        print("luajit Dev/Replay/run.lua [trace.sdr or recorder SavedVariables] [--session n] "
            .. "[--addon checkout] [--details | --facts | --groups]")
        return
    else
        assert(not path and arg[i]:sub(1, 1) ~= "-", "unexpected argument: " .. arg[i])
        path = arg[i]
    end
    i = i + 1
end
local trace = Trace.Read(path or (here .. "/Examples/QuestOuting.sdr"), session)
local result = Replay.Run(trace, addon or root, root)
local output
if mode == "--facts" then output = Replay.Facts(result)
elseif mode == "--groups" then output = Replay.Groups(result)
else output = Replay.Markdown(result, mode == "--details") end
io.stdout:write(output)
io.stderr:write(("Session %d/%d | %s | Client build %s | %s | %d trace frames | %d quest records | %d group interactions | %d outings%s\n")
    :format(trace.session, trace.sessions, trace.version, trace.build or "unknown", trace.locale or "enUS",
        result.events, #result.quests, #result.groups, #result.outings,
        trace.complete and "" or " | incomplete trace"))
