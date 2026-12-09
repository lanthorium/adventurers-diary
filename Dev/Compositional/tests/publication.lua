local root, baseline, bookPath = arg[1] or ".", arg[2] or "../baseline", arg[3]
local H = assert(loadfile(root .. "/tests/fixtures/CompositionalHarness.lua"))()
local ns = H.New(root, baseline)
local sources, erased, stores = {}, {}, {}
ns.db = { publishedBook = { owners = {} } }
ns.Touch = function() end
ns.Fire = function() end
ns.RegisterStore = function(name, fn) stores[name] = fn end
ns.History = {
    Resolver = function(owner) assert(owner == ns.ownGUID); return function(ref) return sources[ref] end end,
    Version = function(_, ref) if sources[ref] then return "v1", "k1" end end,
    ResolveAt = function(_, ref) return sources[ref] end,
    IsErased = function(_, ref) return erased[ref] == true end,
    EraseRevision = function(_, ref) erased[ref], sources[ref] = true, nil end,
}
ns.Load(bookPath or root .. "/Core/PublishedBook.lua")
local B = ns.PublishedBook
local j, phase, stop = H.Environment()
local beats = { H.Beat(ns, "herbalism", 20000, "Silverleaf"), H.Beat(ns, "craft", 20020, "Linen Bandage"), (H.Beat(ns, "level", 20040, "12")) }
for _, beat in ipairs(beats) do
    for _, r in ipairs(beat.records) do sources[r.diaryRecordID] = { record = r, level = beat.levelMilestone and beat.levelMilestone.level } end
end
sources[stop.diaryRecordID] = { record = stop }
local function Certify(paragraph)
    local refs, seen = {}, {}
    for _, claim in ipairs(paragraph.claims or {}) do
        for _, s in ipairs(claim.sources) do
            local ref = s.ref or s.record.diaryRecordID
            if not seen[ref] then refs[#refs + 1], seen[ref] = ref, true end
        end
    end
    local support, people = B.Dependencies(ns.ownGUID, refs)
    local claims, complete = B.Claims(ns.ownGUID, paragraph.text, paragraph.claims, support,
        function(r) return r.diaryRecordID end, nil, phase.to)
    assert(complete, "every output byte must be claimed")
    return { key = "fixture", text = paragraph.text, at = paragraph.startAt,
        support = support, people = people, stories = {}, claims = claims, claimsComplete = complete }
end
local paragraphs = ns.UI.JourneyText.Narrative.Compose(beats, ns.ownGUID, nil, j, nil, phase)
-- Prose.lua can prepend separately claimed route context after composition.
-- Certify against the final output, not stale pre-context byte positions.
local originalParagraph = paragraphs[1]
local prefix = "I stopped at Sentinel Hill."
local prefixed = { text = prefix .. " " .. originalParagraph.text, startAt = originalParagraph.startAt,
    claims = { ns.UI.JourneyText.Narrative.Claim("route.stopped", "test-context", stop.from, prefix,
        { { record = stop, fields = { "kind", "from", "to", "mapID", "subZone" } } }) } }
for _, c in ipairs(originalParagraph.claims) do prefixed.claims[#prefixed.claims + 1] = c end
local framed = Certify(prefixed)
assert(#framed.claims == 4 and framed.claims[2].first == #prefix + 2)
local block = Certify(originalParagraph)
local edition = { title = "Fictional test day", through = phase.to,
    parts = { { from = phase.from, to = phase.to, blocks = { block } } } }
assert(B.Write(ns.ownGUID, "day", edition))
assert(B.Get(ns.ownGUID, "day") == edition)
print("PUBLISHED: " .. block.text)
-- Correction is an explicit rebuild through the actual upstream repair API.
local craft = beats[2].records[1]
craft.name = "Heavy Linen Bandage"
local repairedParagraph = ns.UI.JourneyText.Narrative.Compose(beats, ns.ownGUID, nil, j, nil, phase)[1]
local corrected = B.RepairEdition(edition, B.SourceSignature(ns.ownGUID), nil,
    function() return { Certify(repairedParagraph) } end)
assert(#corrected.parts[1].blocks == 1)
assert(corrected.parts[1].blocks[1].text:find("Heavy Linen Bandage", 1, true))
assert(corrected.parts[1].blocks[1].text:find("Silverleaf", 1, true))
assert(corrected.parts[1].blocks[1].text:find("level 12", 1, true))
assert(B.Write(ns.ownGUID, "day", corrected, "repair"))
print("CORRECTED: " .. corrected.parts[1].blocks[1].text)
local home = ns.db.publishedBook.owners[ns.ownGUID]
home.undo = { key = "day", edition = corrected }
home.rewriteUndo = { scopes = { day = { edition = corrected, through = phase.to } } }
home.subjects = { subject = corrected }
assert(B.SaveDraft(ns.ownGUID, "day", corrected))
local token = B.Preview(ns.ownGUID, "day", corrected)
assert(token and B.Valid(token))
local old = corrected.parts[1].blocks[1].text
B.InvalidateSource(ns.ownGUID, craft.diaryRecordID, true)
assert(not B.Valid(token), "in-flight preview must be invalidated")
assert(not B.Draft(ns.ownGUID, "day"), "draft must be invalidated")
local remaining = B.Get(ns.ownGUID, "day").parts[1].blocks
if #remaining == 0 then
    print("ERASURE RESULT: entire fused block removed")
    os.exit(2)
end
assert(#remaining == 1)
print("AFTER ERASURE: " .. remaining[1].text)
assert(not remaining[1].text:find("Bandage", 1, true))
assert(remaining[1].text:find("Silverleaf", 1, true) and remaining[1].text:find("level 12", 1, true))
assert(corrected.parts[1].blocks[1].text == old, "repair must not mutate old edition objects")
for _, saved in ipairs({ home.undo.edition, home.rewriteUndo.scopes.day.edition, home.subjects.subject }) do
    assert(#saved.parts[1].blocks == 1 and not saved.parts[1].blocks[1].text:find("Bandage", 1, true), "dormant copies scrubbed")
end
-- All metadata, including the derived capsule, must forget the erased name/ref.
local function Contains(v, needle, visited)
    if type(v) == "string" then return v:find(needle, 1, true) ~= nil end
    if type(v) ~= "table" then return false end
    visited = visited or {}; if visited[v] then return false end; visited[v] = true
    for k, item in pairs(v) do if Contains(k, needle, visited) or Contains(item, needle, visited) then return true end end
    return false
end
assert(not Contains(home, "Heavy Linen Bandage"))
assert(not Contains(home, craft.diaryRecordID))
B.InvalidateSource(ns.ownGUID, stop.diaryRecordID, true)
assert(#B.Get(ns.ownGUID, "day").parts[1].blocks == 0, "erasing shared context removes dependent account")
stores["published book"](nil)
assert(next(ns.db.publishedBook.owners) == nil)
print("PASS publication / correction / selective erasure / undo / subject editions / drafts / preview fencing / full wipe")
