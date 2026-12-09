local root, baseline = arg[1] or ".", arg[2] or "../baseline"
local H = assert(loadfile(root .. "/tests/fixtures/CompositionalHarness.lua"))()
local ns = H.New(root, baseline)
local beats = { H.Beat(ns, "herbalism", 20000, "Silverleaf"), H.Beat(ns, "craft", 20020, "Linen Bandage"), (H.Beat(ns, "level", 20040, "12")) }
local j, phase = H.Environment()
local before = ns.CompositionalMeaning.OriginalCompose(H.Copy(beats), ns.ownGUID, nil, j, nil, phase)
local after = ns.UI.JourneyText.Narrative.Compose(H.Copy(beats), ns.ownGUID, nil, j, nil, phase)
print("BASELINE\n" .. H.Text(before) .. "\n\nCANDIDATE\n" .. H.Text(after))
assert(#before == 3, "baseline must expose independent paragraphs")
assert(#after == 1, "candidate must compose same-stop facts")
assert(#after[1].claims == 3, "claim count")
