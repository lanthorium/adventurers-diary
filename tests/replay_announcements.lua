local T = ...
local mock, Check, Eq = T.mock, T.Check, T.Eq
local root = "Dev/Replay/Collector/AdventurersDiaryRecorder/"
local ns = {}
for line in io.lines(root .. "AdventurersDiaryRecorder.toc") do
    local file = line:match("^([%w_]+%.lua)%s*$")
    if file then assert(loadfile(root .. file))("AdventurersDiaryRecorder", ns) end
end
local command = SlashCmdList.ADVENTURERSDIARYRECORDER
local copied
ns.ShowAnnouncementCopy = function(report) copied = report; return true end

mock.now, mock.monotonic = 1800000000, 1000
mock.zone, mock.subZone, mock.mapID = "Stranglethorn Vale", "Booty Bay", 1413
local guid = "Creature-0-1-1-1-15077-ABCDEF"
mock.SetUnit("target", { guid = guid, isPlayer = false, name = { "Riggle Bassbait" } })
local opening = "Let the Fishing Tournament... BEGIN!"
local function Fire(event, line, sender, guidValue)
    mock.fire(event, line, sender, "", "", "", "", 0, 0, "", 0, 41, guidValue)
end

T.Section("announcement capture is armed separately and accepts unfamiliar game wording")
local previous = { "SDR3", "existing private replay rows" }
AdventurersDiaryRecorderTrace = previous
Fire("CHAT_MSG_MONSTER_YELL", opening, "Riggle Bassbait", guid)
Eq(AdventurersDiaryRecorderAnnouncements, nil, "idle diagnostics do not collect text")
command("announcements start")
local runs = AdventurersDiaryRecorderAnnouncements or {}
Eq(#runs, 1, "the explicit test command starts an announcement capture")
local run = runs[1]
mock.monotonic = 1003.125
Fire("CHAT_MSG_MONSTER_YELL", opening, "Riggle Bassbait", guid)
Fire("CHAT_MSG_YELL", "Player chat outside the probe", "Bram", T.F.STRANGER.guid)
Fire("CHAT_MSG_RAID_BOSS_EMOTE", mock.secret("restricted message"), mock.secret("restricted sender"), mock.secret(guid))
Fire("CHAT_MSG_SYSTEM", "Fresh wording from Forever |cffffffffin chat|r", "", "")
Fire("CHAT_MSG_SYSTEM", "Second system payload", "A player", T.F.STRANGER.guid)
Eq(#run.rows, 4, "typed NPC, system and boss events are captured while ordinary player chat stays outside the probe")
Eq(AdventurersDiaryRecorderTrace, previous, "the gameplay recorder keeps the same archive")
Eq(#previous, 2, "diagnostics do not add text to the normal trace")

command("announcements stop")
Fire("CHAT_MSG_SYSTEM", "A line after stop", "", "")
Eq(#run.rows, 4, "stop stops delivery")
command("announcements copy")
Check(copied and copied:find('text="' .. opening .. '"', 1, true), "the original public language reaches the report")
Check(copied and copied:find("+3.125s CHAT_MSG_MONSTER_YELL", 1, true), "the report keeps elapsed time and exact event name")
Check(copied:find('sender="Riggle Bassbait"', 1, true) and copied:find("npc=15077", 1, true)
    and copied:find("unit=target:visible", 1, true), "the report keeps NPC source and nearby evidence")
Check(copied:find('subzone="Booty Bay"', 1, true) and copied:find("line=41", 1, true)
    and copied:find('locale="enUS"', 1, true), "the report supplies listener context and locale")
Check(copied:find("text=<restricted>", 1, true) and copied:find("guid=restricted", 1, true),
    "a protected field is reported as protected")
Check(copied:find("\\124cffffffffin chat\\124r", 1, true), "display codes survive as escaped payload bytes")
Check(copied:find("guid=empty", 1, true), "an empty system sender GUID differs from a restricted one")
Check(not copied:find(guid, 1, true) and not copied:find(T.F.STRANGER.guid, 1, true)
    and not copied:find("A player", 1, true) and not copied:find("restricted message", 1, true),
    "private or restricted sender fields and full GUIDs never reach the report")

T.Section("a later capture is separable, and its event or time allowance is bounded")
command("announcements start")
mock.monotonic, mock.zone, mock.subZone = 1004, "", ""
for _ = 1, 130 do Fire("CHAT_MSG_SYSTEM", "Another event", "", "") end
Eq(#runs[2].rows, 120, "keep a bounded number of events and stop")
command("announcements copy 2")
Check(copied:find(opening, 1, true) and not copied:find("Another event", 1, true), "copy can select the earlier capture by index")
command("announcements start")
mock.monotonic = 1904
mock.RunTimers()
Fire("CHAT_MSG_SYSTEM", "After timeout", "", "")
Eq(#runs[3].rows, 0, "a capture closes at its deadline and stale timers do not restart it")
command("announcements copy")
Check(copied:find('end="time limit"', 1, true), "an empty test can still report its completion reason")

command("announcements start")
local long = string.rep("X", 1200)
for _ = 1, 120 do Fire("CHAT_MSG_SYSTEM", long, "", "") end
Check(#runs[4].rows > 0 and #runs[4].rows < 120, "large payloads also respect the report size limit")
command("announcements copy")
Check(copied:find('end="size limit"', 1, true) and #copied <= 24 * 1024 and copied:find(long, 1, true),
    "the capped report preserves full retained lines")
command("announcements clear")
Eq(AdventurersDiaryRecorderAnnouncements, nil, "explicit clearing removes the diagnostic captures")
Eq(AdventurersDiaryRecorderTrace, previous, "clearing diagnostics preserves normal gameplay recordings")
