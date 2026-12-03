local T = ...
local root = ((arg[0] or ""):match("^(.*)[/\\]") or "tests") .. "/.."
local Trace = dofile(root .. "/Dev/Replay/Trace.lua")
local Replay = dofile(root .. "/Dev/Replay/Replay.lua")
local Check, Eq = T.Check, T.Eq

T.Section("review export keeps selected evidence with an artificial clock")
local source = assert(io.open(root .. "/Dev/Replay/Examples/QuestOuting.sdr", "rb"))
local example = source:read("*a"):gsub("\r\n", "\n")
source:close()
local private = example:gsub("|Thorn%%20Hill|", "|Private%%20landmark|", 1)
local rows = { "AdventurersDiaryRecorderTrace = {" }
for row in (example .. "\n" .. private):gmatch("[^\n]+") do
    rows[#rows + 1] = ('[%d] = "%s",'):format(#rows, row)
end
rows[#rows + 1] = "}"
local archive = table.concat(rows, "\n")
local reviewed, inventory = Trace.Review(archive, 2, {
    ["zone|The%20Barrens"] = true,
    ["landmark|The%20Crossroads"] = true,
    ["landmark|Thorn%20Hill"] = true,
    ["quest|Surveying%20the%20Ridge"] = true,
    ["objective-type|item"] = true,
    ["objective|Dry%20Rope%3A%200%2F2"] = true,
    ["objective|Dry%20Rope%3A%201%2F2"] = true,
    ["objective|Dry%20Rope%3A%202%2F2"] = true,
    ["instance-type|none"] = true,
})
local original, sanitized = Trace.Parse(archive, 2), Trace.Parse(reviewed)
Eq(sanitized.sessions, 1, "only the selected session is exported")
Check(original.epoch ~= sanitized.epoch, "the source calendar time is removed")
Check(original.build and not sanitized.build, "unapproved metadata is omitted")
Eq(sanitized.duration, original.duration, "elapsed timing is preserved")
Eq(#sanitized.frames, #original.frames, "all event frames survive")
Check(sanitized.complete, "the completed session stays complete")
Check(inventory:find("landmark|Private%20landmark", 1, true), "private inventory includes candidates for review")
Check(not reviewed:find("Private%20landmark", 1, true), "unapproved text is removed")
local result = Replay.Run(sanitized, root, root)
Eq(#result.quests, 4, "the normal capture sees the same quest transitions")
local passage = Replay.Markdown(result)
Check(passage:find("I collected the last Dry Rope I needed for “Surveying the Ridge”", 1, true)
    and passage:find("At The Crossroads, I turned in “Surveying the Ridge”. A little later, I reached level 11.", 1, true),
    "the normal Copy action uses approved names for both the item and the hand-in")
Check(not pcall(Trace.Review, archive .. "\nreturn true", 2), "export never accepts executable SavedVariables")

T.Section("SDR4 preserves trace-local links and death timing while removing private fields")
local mixed = table.concat({
    "SDR4",
    "META|1794398400|PrivateBuild|enUS|1",
    "S|0|1413|0.51|0.31|-3100|-1100|1|PrivatePlace|~|10|0|0|0|0|none|~|~|0|0|0",
    "G|1000|1|0|2|1",
    "M|1|2|1|1|20|MAGE|8|0",
    "P|1000|2|123|PrivateItem|2|3",
    "D|1000|2",
    "H|1794398400.75|SWING_DAMAGE|n%70c|30|1|PrivateCreature|PrivateSpell|~|0|0",
    "H|1794398401|SWING_DAMAGE|player|~|2|1|~|~|1|1",
}, "\n")
local exported = Trace.Review(mixed, 1, { ["locale|enUS"] = true, ["class|MAGE"] = true })
local replay = Trace.Parse(exported)
Check(replay.enteredWorld and not replay.complete, "world entry and incomplete ending remain observable")
Eq(replay.locale, "enUS", "approved locale is retained")
local member, loot, recap = replay.frames[2].group.members[1], replay.frames[3].loot, replay.frames[4].recap
Eq(member.class, "MAGE", "approved class is retained")
Eq(member.guild, nil, "guild relationship is removed")
Eq(member.id, loot.member, "loot owner still refers to the same member alias")
Eq(loot.name, "Item 123", "required unapproved labels become item aliases")
Eq(recap[1].timestamp - replay.epoch, 0.75, "death hit retains subsecond alignment")
Eq(recap[2].actor, member.id, "death actor still refers to the same member alias")
Check(recap[2].hasPlayerName, "readability of the player name is preserved as a flag")
Check(not exported:find("Private", 1, true), "private labels are absent across SDR4 fields")
