-- texluajit --luaonly Dev/WriterProof/run.lua [shape] [addonRoot]
local here = (arg[0] or ""):match("^(.*)[/\\]") or "."
local root = here .. "/../.."
local Corpus = dofile(here .. "/Corpus.lua")
local Report = dofile(here .. "/Report.lua")

if arg[1] == "--help" then
    print("texluajit --luaonly Dev/WriterProof/run.lua [main|thin|no-notes|low-novelty] [addonRoot]")
    return
end
assert(not arg[3], "invalid corpus arguments; use --help")
Report.Evidence(Corpus.Build(root, arg[1], arg[2]))
