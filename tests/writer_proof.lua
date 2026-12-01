local T = ...
local Check, Eq = T.Check, T.Eq

T.Section("The production writer seals and repairs a reading from the same recorded outing")
local proof = dofile("Dev/WriterProof/Published.lua").Run(".", T.mock)
Check(proof.changed > 0 and proof.preserved > 0, "the correction has its own supported block and independent passages")
Eq(proof.repaired, (proof.main:gsub("Dark Iron Lookout", "Dark Iron Sentry")),
    "the retained evidence label is the only change in repaired Copy")
Eq(proof.repairedExpanded, (proof.expanded:gsub("Dark Iron Lookout", "Dark Iron Sentry")),
    "expanded Copy keeps all independent details through repair")
Check(proof.main:find("I marked the bend in the road. | Remember this.", 1, true),
    "a literal note survives settlement and Copy")

T.Section("The evidence corpus keeps its original author and publication cases")
local corpus = dofile("Dev/WriterProof/Corpus.lua").Build(".", "main")
local tracked, receipts, note, otherOwner, correction, erasure = 0, 0
for _, command in ipairs(corpus.commands) do
    if command.op == "track" then tracked = tracked + 1 end
    local fact = command.fact
    if fact and fact.origin then receipts = receipts + 1 end
    if fact and fact.owner == "Wren" then otherOwner = true end
    if command.note and command.note.text:find("|", 1, true) then note = true end
    correction = correction or command.op == "correct"
    erasure = erasure or command.op == "delete"
end
Eq(tracked, 31, "the local 30-date corpus includes a second owner")
Check(receipts > 0 and note and otherOwner and correction and erasure,
    "the imported records and authored, correction, erasure, and owner cases still exist")
