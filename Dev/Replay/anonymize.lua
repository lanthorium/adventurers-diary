-- Writes a single review trace to stdout. Inventory mode is private input for review.
local here = (arg[0] or ""):match("^(.*)[/\\]") or "."
local Trace = dofile(here .. "/Trace.lua")
local path, session, labels = arg[1], tonumber(arg[2]), arg[3]
if path == "--help" then
    print("luajit Dev/Replay/anonymize.lua <recording> <session> [--inventory | approved-labels.txt]")
    return
end
assert(path and session and session >= 1 and session % 1 == 0 and not arg[4],
    "expected <recording> <session> [--inventory | approved-labels.txt]")

local approved = {}
if labels and labels ~= "--inventory" then
    local file = assert(io.open(labels, "r"))
    for line in file:lines() do
        if line ~= "" then
            assert(line:match("^[a-z-]+|[A-Za-z0-9._%%%-]*$"), "invalid approved label row")
            approved[line] = true
        end
    end
    file:close()
end
local recording, inventory = Trace.ReadReview(path, session, approved)
io.stdout:write(labels == "--inventory" and inventory or recording)
