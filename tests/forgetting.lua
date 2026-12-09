local T = ...
local Check, Eq = T.Check, T.Eq
local ns = T.Boot()

T.Section("interrupted forgetting resumes in order with the original context")
local guid = "Player-1-0000AD45"
ns.Characters.Observe(guid, { first = "Mira", surname = "Reed" })
ns.Diary.Add(guid, { quiet = true })
local prepared, first, failing, last = 0, 0, 0, 0
ns.RegisterStore("first fixture", function(who, name)
    Eq(who, guid, "the plan keeps its original subject")
    Eq(name, "Mira", "identity is resolved while the original record still exists")
    first = first + 1
end, function(who)
    prepared = prepared + 1
    return ns.Characters.Name(who)
end)
ns.RegisterStore("interrupted fixture", function()
    failing = failing + 1
    if failing == 1 then error("interrupted fixture") end
end)
ns.RegisterStore("dependent fixture", function() last = last + 1 end)

local ok, _, complete = pcall(ns.Characters.Forget, guid)
Check(ok, "an interrupted erasure returns a status to its caller")
Eq(complete, false, "the interrupted erasure is incomplete")
Eq(first, 1, "completed work was applied")
Eq(last, 0, "dependent work waits for the failed step")
Eq(ns.Characters.Get(guid), nil, "earlier deletion removed the character record")
local other = "Player-1-0000AD46"
ns.Characters.Observe(other, { first = "Iris" })
local _, deletedOther, reason = ns.Characters.Forget(other)
Eq(deletedOther, false, "a second operation cannot overtake the interrupted plan")
Eq(reason, "pending", "the caller can distinguish the operation that has not begun")
Check(ns.Characters.Get(other), "no stages ran against the second character")
SlashCmdList.ADVENTURERSDIARY("forget")
Eq(prepared, 1, "retry reuses the context even after its source was deleted")
Eq(first, 1, "retry keeps completed stages complete")
Eq(failing, 2, "retry resumes the step that failed")
Eq(last, 1, "dependent work runs when its prerequisite succeeds")
Check(ns.Characters.Get(other), "retry applies only to the original character")
SlashCmdList.ADVENTURERSDIARY("forget")
Eq(last, 1, "a successful plan is retired")
