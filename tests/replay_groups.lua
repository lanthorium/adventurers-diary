local T = ...
local mock, F, Eq, Check = T.mock, T.F, T.Eq, T.Check
local Trace = dofile("Dev/Replay/Trace.lua")
local Replay = dofile("Dev/Replay/Replay.lua")

local epoch, started = 1800000000, 1000
mock.now, mock.monotonic = epoch, started
mock.SetUnit("player", F.SELF)
mock.mapID, mock.zone = 1436, "Westfall"
mock.subZone = "Moonbrook"
mock.world = { x = -10750, y = 1520, inst = 0 }
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
dofile("Dev/Replay/Collector/AdventurersDiaryRecorder/Recorder.lua")
local command = SlashCmdList.ADVENTURERSDIARYRECORDER
command("start")
local tick = mock.tickers[1].fn

local function At(ms, event)
    mock.monotonic = started + ms / 1000
    if event then mock.fire(event) else tick() end
end

T.Section("a party forms, enters a dungeon, and loses access to one member")
mock.groupSize = 3
mock.SetUnit("party1", F.Like(F.STRANGER, { inGuild = true }))
mock.SetUnit("party2", F.GARRICK)
At(12000, "GROUP_ROSTER_UPDATE")
At(13000)
At(18000, "PLAYER_LEAVING_WORLD")
mock.inInstance, mock.mapID, mock.zone, mock.subZone = true, 291, "The Deadmines", ""
mock.SetUnit("party2", F.Like(F.GARRICK, { guid = mock.secret(F.GARRICK.guid) }))
At(26000, "PLAYER_ENTERING_WORLD")
At(27000, "GROUP_ROSTER_UPDATE")
At(29000)

T.Section("the roster recovers, moves to raid tokens, and changes again")
At(35000, "PLAYER_LEAVING_WORLD")
mock.inInstance, mock.mapID, mock.zone, mock.subZone = false, 1436, "Westfall", "Moonbrook"
mock.SetUnit("party1", F.GARRICK)
mock.SetUnit("party2", F.Like(F.STRANGER, { inGuild = true, visible = false }))
At(42000, "PLAYER_ENTERING_WORLD")
At(46000, "GROUP_ROSTER_UPDATE")

mock.inRaid, mock.groupSize = true, 5
mock.SetUnit("party1", nil)
mock.SetUnit("party2", nil)
mock.SetUnit("raid1", F.GARRICK)
mock.SetUnit("raid2", F.SELF)
mock.SetUnit("raid3", F.STRANGER)
At(50000, "GROUP_ROSTER_UPDATE")
mock.SetUnit("raid5", F.STRANGER2)
mock.monotonic = started + 50 + mock.timers[1].delay
mock.RunTimers() -- Read the settled roster between one-second samples.
mock.SetUnit("raid4", F.PUG)
At(52000) -- The GUID resolves without another roster event.
At(54000)

mock.inRaid, mock.groupSize = false, 3
mock.SetUnit("party1", F.PUG)
mock.SetUnit("party2", F.STRANGER)
At(65000, "GROUP_ROSTER_UPDATE")
mock.groupSize = 4
mock.SetUnit("party3", F.GARRICK)
At(70000, "GROUP_ROSTER_UPDATE")
mock.groupSize = 0
mock.SetUnit("party1", nil)
mock.SetUnit("party2", nil)
mock.SetUnit("party3", nil)
At(79000, "GROUP_ROSTER_UPDATE")
At(81000)
command("stop")

local input = table.concat(AdventurersDiaryRecorderTrace, "\n")
local trace = Trace.Parse(input)
Eq(trace.version, "SDR5", "the current recorder carries the trace's starting context")
Eq(trace.enteredWorld, false, "manual start preserves the already-settled baseline")
Check(trace.complete, "the scenario reaches a normal stop")
for _, unit in ipairs({ F.SELF, F.STRANGER, F.GARRICK, F.PUG, F.STRANGER2 }) do
    Check(not input:find(unit.guid, 1, true) and not input:find(unit.name[1], 1, true),
        "the recording contains neither the original GUID nor the original name")
end
local groups = {}
for _, frame in ipairs(trace.frames) do
    if frame.group then groups[frame.at] = frame.group end
end
Eq(groups[12000].size, 3, "the native count includes the player")
Eq(#groups[26000].members, 1, "a restricted GUID makes a partial roster")
Eq(groups[26000].size, 3, "partial read preserves the larger expected count")
Eq(groups[42000].members[1].id, 2, "the recovered member keeps the alias after changing slots")
Eq(groups[42000].members[2].visible, false, "out of range is separate from group membership")
Eq(groups[50000].members[2].id, 0, "a raid token for the player has a distinct identity")
Eq(groups[50500].members[4].id, 3, "the delayed read captures a raid member who resolved during the burst")
Eq(groups[52000].members[4].id, 4, "the ticker captures a raid member who resolved later")
Check(not groups[13000] and not groups[54000], "unchanged rosters take no extra trace rows")
local v2 = input:gsub("^SDR5", "SDR2"):gsub("(META|[^\n]+)|0|1\n", "%1\n", 1)
    :gsub("REG|[^\n]*\n", ""):gsub("(END|%d+)|manual|ok", "%1")
Eq(Trace.Parse(v2).version, "SDR2", "an older group recording is still playable")
Check(not pcall(Trace.Parse, (v2:gsub("^SDR2", "SDR1"))), "v1 cannot silently consume group snapshots")
Check(not pcall(Trace.Parse, (input:gsub("M|2|2|", "M|1|2|", 1))), "a duplicate group slot is malformed input")

T.Section("production group capture retains only supported joins and leaves")
local result = Replay.Run(trace, ".", ".", mock)
local observed = {}
for _, row in ipairs(result.groups) do
    observed[#observed + 1] = ("%d %d %s"):format(row.time - epoch, row.member, row.kind)
end
Eq(table.concat(observed, "\n"), table.concat({
    "12 1 group_join", "12 2 group_join", "50 3 group_join", "57 4 group_join",
    "65 2 group_leave", "65 3 group_leave", "70 2 group_join",
    "79 1 group_leave", "79 2 group_leave", "79 4 group_leave",
}, "\n"), "loading, a restricted member, and token reassignment cause no false join or leave")
Eq(result.groups[1].guild, true, "production preserves the guild member's join context")
Eq(result.groups[1].level, F.STRANGER.level, "production reads the companion's reported level")
Eq(result.groups[3].raid, true, "the settled scan records the first late join as a raid interaction")
Eq(result.groups[4].raid, true, "the periodic scan records the other late join as a raid interaction")
Eq(result.groups[4].map, 1436, "the raid interaction stays in the current zone")
Check(Replay.Groups(result):find("\t4\tgroup_join\t10\t1436\tyes\t\n", 1, true),
    "the report exposes retained production evidence for comparing builds")
