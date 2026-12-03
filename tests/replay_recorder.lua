local T = ...
local mock, Eq, Check = T.mock, T.Eq, T.Check
local Trace = dofile("Dev/Replay/Trace.lua")

mock.now, mock.monotonic = 1800000000, 1000
mock.zone, mock.subZone, mock.mapID = "The Barrens", "Thorn Hill", 1413
mock.position, mock.world = { x = 0.42, y = 0.62 }, { x = 30, y = 15, inst = 1 }
mock.SetUnit("player", T.F.SELF)

-- Include UTF-8 and characters special to both the row format and its
-- SavedVariables container.
local title = "A " .. string.char(195, 186) .. ' "Rope"|%'
C_QuestLog = setmetatable({}, { __index = C_QuestLog })
C_QuestLog.GetTitleForQuestID = function(id) if id == 54321 then return title end end
local function Objective(have)
    return { type = "item", text = "Collect the cord", numFulfilled = have, numRequired = 2, finished = have == 2 }
end
mock.quests = { { questID = 54321, title = title, objectives = { Objective(0) } } }

local printed
local chat = DEFAULT_CHAT_FRAME.AddMessage
DEFAULT_CHAT_FRAME = { AddMessage = function(frame, line)
    printed = line
    return chat(frame, line)
end }
dofile("Dev/Replay/Collector/AdventurersDiaryRecorder/Recorder.lua")
local command = SlashCmdList.ADVENTURERSDIARYRECORDER

T.Section("collect a roundtrippable trace")
command("status")
Eq(AdventurersDiaryRecorderTrace, nil, "reading status does not create a trace")
command("start")
local rows = AdventurersDiaryRecorderTrace
command("clear")
Eq(AdventurersDiaryRecorderTrace, rows, "clear refuses during capture")
mock.monotonic = 1001.234
mock.fire("QUEST_ACCEPTED", 3, 54321)
mock.monotonic = 1002
mock.fire("QUEST_LOG_UPDATE")
mock.quests[1].objectives = { Objective(2) }
mock.monotonic = 1002.15
mock.RunTimers()

mock.monotonic = 1003
mock.fire("QUEST_ACCEPTED", 3, mock.secret(98765))
mock.position = mock.secret({ x = 0.42, y = 0.62 })
mock.quests[1].questID = mock.secret(54321)
mock.monotonic = 1004
mock.fire("QUEST_LOG_UPDATE")
mock.monotonic = 1004.1
mock.fire("PLAYER_LEAVING_WORLD")
local size = #rows
mock.RunTimers()
mock.tickers[1].fn()
Eq(#rows, size, "old-world timers cannot append during a world transition")
mock.monotonic = 1004.2
mock.fire("PLAYER_ENTERING_WORLD", false, false)
mock.monotonic = 1004.3
mock.fire("PLAYER_LEVEL_UP", 11, -2, -3, 4)
mock.monotonic = 1005
command("stop")
mock.fire("QUEST_REMOVED", 54321)
Eq(rows[#rows], "END|5000", "normal stop is final")

local function SavedVariables(recordings)
    local save = { "AdventurersDiaryRecorderTrace = {" }
    for i, row in ipairs(recordings) do save[#save + 1] = ("%q, -- [%d]"):format(row, i) end
    save[#save + 1] = "}"
    return table.concat(save, "\n")
end
local trace = Trace.Parse(SavedVariables(rows))
Eq(trace.epoch, 1800000000, "recording starts on the native server clock")
Eq(trace.duration, 5000, "recording keeps elapsed milliseconds")
Check(trace.complete, "normal stop produces a complete trace")
Eq(trace.frames[1].state.worldX, 30, "native y,x reads preserve the recorded x axis")
Eq(trace.frames[2].log[1].title, title, "literal quest title survives both formats")

local eventOf, logAt, stateAt, logCount = {}, {}, {}, 0
for _, frame in ipairs(trace.frames) do
    if frame.event then eventOf[frame.at] = frame end
    if frame.kind == "S" then stateAt[frame.at] = frame.state end
    if frame.kind == "Q" then logAt[frame.at] = frame; logCount = logCount + 1 end
end
Eq(eventOf[1234].args[1], 3, "legacy acceptance keeps the first argument")
Eq(eventOf[1234].args[2], 54321, "legacy acceptance keeps the quest ID in its original slot")
Eq(eventOf[1234].title, title, "an event can supply its own title")
Eq(eventOf[3000].n, 0, "an unreadable quest ID cannot become a false acceptance from the log index")
Check(stateAt[4000] and stateAt[4000].x == nil, "a restricted map position remains unreadable")
Check(logAt[4000] and logAt[4000].log == nil, "a restricted quest ID leaves the log incomplete")
Eq(logAt[2150].log[1].objectives[1].numFulfilled, 2, "captures an objective read after the event")
Eq(logCount, 3, "unchanged quest snapshots are omitted")
Eq(eventOf[4300].args[3], -3, "level-up stats retain their signed numeric slots")
Eq(eventOf[4300].n, 3, "uses the supported level-up argument width")

T.Section("bound the capture and keep the existing rows")
command("clear")
command("start")
local capped = AdventurersDiaryRecorderTrace
local tick = mock.tickers[#mock.tickers].fn
for _ = 1, 30010 do
    mock.monotonic = mock.monotonic + 1
    tick()
end
Eq(#capped, 29999, "stop before the row bound without dropping earlier history")
Eq(capped[2], rows[2], "retain the original recording metadata at capacity")
Check(capped[#capped]:match("^S|") ~= nil, "capacity leaves a whole last row and no completion marker")
Check(printed and printed:find("Capacity reached", 1, true), "capacity is reported")
command("clear")
command("start")
mock.monotonic = mock.monotonic + 5
mock.fire("PLAYER_LOGOUT")
local loggedOut = Trace.Parse(table.concat(AdventurersDiaryRecorderTrace, "\n"))
Check(loggedOut.complete and loggedOut.duration == 5000, "logout finalizes the recording for SavedVariables")

T.Section("recorder output enters the actual addon")
local Replay = dofile("Dev/Replay/Replay.lua")
-- The opening snapshot can show rest without proving a character login.
trace.frames[1].state.resting = true
local result = Replay.Run(trace, ".", ".", mock)
Check(#result.outings > 0, "the replay produces a readable outing")
for _, outing in ipairs(result.outings) do
    Check(not (outing.main or ""):find("when I picked up again", 1, true),
        "an ambiguous opening snapshot cannot invent a rested login")
end
Eq(#result.quests, 2, "the readable acceptance and completion survive replay")
Eq(result.quests[1].state, "accepted", "the recorder feeds the production quest capture")
Eq(result.quests[2].state, "objectivesMet", "the recorder's deferred read feeds the production timer")
Check(result.quests[1].questID == 54321 and result.quests[2].questID == 54321,
    "the restricted second acceptance cannot become a false quest")

T.Section("an enabled recorder starts at login and reload")
local archive = {}
for line in io.lines("Dev/Replay/Examples/QuestOuting.sdr") do archive[#archive + 1] = line end
local legacy = table.concat(archive, "\n")
local legacySize = #archive
local function EnterWorld(epoch, isLogin, isReload)
    mock.Reset()
    AdventurersDiaryRecorderTrace = archive
    mock.now, mock.monotonic = epoch, 1000
    mock.SetUnit("player", T.F.SELF)
    DEFAULT_CHAT_FRAME = { AddMessage = function(_, line) printed = line end }
    dofile("Dev/Replay/Collector/AdventurersDiaryRecorder/Recorder.lua")
    local slash = SlashCmdList.ADVENTURERSDIARYRECORDER
    mock.fire("PLAYER_ENTERING_WORLD", isLogin, isReload)
    return slash
end

local slash = EnterWorld(1800000100, true, false)
Eq(archive[legacySize + 1], "SDR4", "login starts a fresh trace after the older saved one")
mock.monotonic, mock.groupSize = 1001, 2
mock.SetUnit("party1", T.F.STRANGER)
mock.fire("GROUP_ROSTER_UPDATE")
mock.monotonic, mock.groupSize = 1002, 0
mock.SetUnit("party1", nil)
mock.fire("GROUP_ROSTER_UPDATE")
mock.monotonic, mock.groupSize = 1004, 2
mock.SetUnit("party1", T.F.STRANGER)
mock.fire("GROUP_ROSTER_UPDATE")
mock.monotonic = 1005
mock.fire("PLAYER_LOGOUT")
Eq(archive[#archive], "END|5000", "the automatically started trace is finalized when leaving")

slash = EnterWorld(1800000200, false, true)
mock.monotonic = 1003
mock.fire("PLAYER_LOGOUT")
local afterReload = table.concat(archive, "\n")
local latest = Trace.Parse(SavedVariables(archive))
Eq(latest.session, 3, "replay defaults to the most recent recording")
Eq(latest.sessions, 3, "both recordings and the legacy trace are present")
Eq(latest.epoch, 1800000200, "a reload starts a new clock")
Eq(latest.duration, 3000, "a reload keeps elapsed time local to its new trace")
Check(latest.complete, "the latest recording is complete")
Check(latest.enteredWorld, "an automatically started trace marks the world-entry boundary")
local firstAuto = Trace.Parse(afterReload, 2)
Eq(firstAuto.duration, 5000, "an earlier recording is independently selectable")
Eq(Trace.Parse(afterReload, 1).epoch, Trace.Parse(legacy).epoch, "the legacy trace is still playable")
Check(afterReload:sub(1, #legacy + 1) == legacy .. "\n", "the older trace was preserved byte for byte")
Check(not pcall(Trace.Parse, afterReload, 4), "an out-of-range recording is rejected")

local retained = #archive
mock.fire("PLAYER_ENTERING_WORLD", false, false)
Eq(#archive, retained, "ordinary world transitions do not start another recording")
slash("clear")
Eq(#archive, retained, "clearing multiple recordings requires the explicit command")
slash("start")
mock.monotonic = 1004
slash("stop")
Eq(Trace.Parse(table.concat(archive, "\n")).duration, 1000, "manual restart also appends a new recording")
retained = #archive
mock.fire("PLAYER_ENTERING_WORLD", false, false)
Eq(#archive, retained, "a manual stop holds until login or reload")

T.Section("a full archive preserves every recording")
-- Fill the archive with valid synthetic traces so the cap can be exercised
-- without running nearly 90,000 collector ticks.
local state = archive[3]
archive = {}
for session = 1, 3 do
    archive[#archive + 1] = "SDR1"
    archive[#archive + 1] = "META|1800000000|71139|enUS"
    for _ = 1, 29994 do archive[#archive + 1] = state end
    archive[#archive + 1] = "END|0"
end
slash = EnterWorld(1800000300, false, true)
retained = #archive
mock.monotonic = 1001
mock.tickers[1].fn()
Check(#archive > retained, "the newest recording still uses the remaining space")
mock.monotonic = 1002
mock.tickers[1].fn()
mock.monotonic = 1003
mock.tickers[1].fn()
mock.monotonic = 1004
mock.tickers[1].fn()
Check(printed:find("Recording stopped because there is no more room", 1, true) ~= nil, "capture reports a full archive")
retained = #archive
slash = EnterWorld(1800000400, false, true)
Eq(#archive, retained, "automatic start stops appending at the archive limit")
local full = table.concat(archive, "\n")
Eq(Trace.Parse(full).sessions, 4, "every existing recording is retained")
Check(not Trace.Parse(full).complete and Trace.Parse(full, 1).complete,
    "the capped recording and older completed trace are still readable")
Check(printed:find("Recording could not start", 1, true) ~= nil, "capacity reports why no recording began")
slash("clear all")
Eq(AdventurersDiaryRecorderTrace, nil, "the explicit command clears the archive")

T.Section("automatic replay allows the world to settle")
local settled = Replay.Run(firstAuto, ".", ".", mock)
Eq(#settled.groups, 1, "a short-lived startup roster produces no false join or leave")
Eq(settled.groups[1].time, firstAuto.epoch + 4, "the real roster join is captured after the settle delay")
