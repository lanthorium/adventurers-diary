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
Eq(rows[#rows], "END|5000|manual|ok", "normal stop is final")

local function SavedVariables(recordings)
    local save = { "AdventurersDiaryRecorderTrace = {" }
    for i, row in ipairs(recordings) do save[#save + 1] = ("%q, -- [%d]"):format(row, i) end
    save[#save + 1] = "}"
    return table.concat(save, "\n")
end
local trace = Trace.Parse(SavedVariables(rows))
Eq(trace.version, "SDR5", "gameplay capture writes typed diagnostics")
Eq(trace.capture, 1, "the capture reference is persisted")
Eq(trace.registration.QUEST_TURNED_IN, "accepted", "nil-returning client registration is accepted")
Eq(trace.ending.reason, "manual", "a manual end is explicit")
Eq(trace.ending.integrity, "ok", "the recorder retained the in-scope observations")
Eq(trace.questCoverage.QUEST_TURNED_IN.status, "unknown", "a loading gap cannot establish absence")
local withoutEnd = Trace.Parse(table.concat(rows, "\n", 1, #rows - 1))
Eq(withoutEnd.questCoverage.QUEST_TURNED_IN.status, "unknown", "a missing end cannot establish absence")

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
for _ = #capped + 1, 89996 do
    mock.monotonic = mock.monotonic + 0.5
    tick()
end
-- The level's two-row batch fits. A nested hand-in's changed quest log
-- needs an extra row and rotates while the outer state read is in progress.
local map = C_Map
local nested = false
C_Map = setmetatable({ GetBestMapForUnit = function(...)
    if not nested then
        nested = true
        mock.quests = {}
        mock.fire("QUEST_TURNED_IN", 54321, 100, 25)
        mock.monotonic = mock.monotonic + 0.125
    end
    return map.GetBestMapForUnit(...)
end }, { __index = map })
mock.fire("PLAYER_LEVEL_UP", 12)
C_Map = map
command("status")
Check(printed and printed:find("Recording capture #2", 1, true), "the row limit starts a new capture")
local sizeAfterRotation = #capped
tick()
Eq(#capped, sizeAfterRotation, "the previous capture's ticker cannot append after rotation")
Check(capped[89997]:match("^END|%d+|row%-limit|ok$") ~= nil, "the old capture ends before the row bound")
Eq(capped[2], rows[2], "keep the starting metadata at capacity")
command("stop")
local captureText = table.concat(capped, "\n")
local cappedTrace = Trace.Parse(captureText, 1)
Eq(cappedTrace.ending.reason, "row-limit", "capacity reserves an explicit end reason")
Check(not cappedTrace.complete, "a capacity end is incomplete")
Eq(cappedTrace.questCoverage.QUEST_TURNED_IN.status, "unknown", "truncation cannot establish absence")
local rotatedTrace = Trace.Parse(captureText, 2)
Check(not rotatedTrace.enteredWorld, "rotation in the open world is not a world entry")
Eq(rotatedTrace.questCoverage.QUEST_TURNED_IN.matches, 1, "the event at the boundary is captured once")
local levels = {}
for _, frame in ipairs(rotatedTrace.frames) do
    if frame.event == "PLAYER_LEVEL_UP" then levels[#levels + 1] = frame.at end
end
Eq(#levels, 1, "the interrupted outer event is captured once")
Eq(levels[1], 125, "the outer event uses the successor's clock")
Eq(rotatedTrace.ending.reason, "manual", "explicit stop stops the new capture")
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
local function EnterWorld(epoch, isLogin, isReload, prepare)
    mock.Reset()
    AdventurersDiaryRecorderTrace = archive
    mock.now, mock.monotonic = epoch, 1000
    mock.SetUnit("player", T.F.SELF)
    DEFAULT_CHAT_FRAME = { AddMessage = function(_, line) printed = line end }
    local ns = {}
    local collector = "Dev/Replay/Collector/AdventurersDiaryRecorder/"
    assert(loadfile(collector .. "Recorder.lua"))("AdventurersDiaryRecorder", ns)
    assert(loadfile(collector .. "Probes.lua"))("AdventurersDiaryRecorder", ns)
    local slash = SlashCmdList.ADVENTURERSDIARYRECORDER
    if prepare then prepare() end
    mock.fire("PLAYER_ENTERING_WORLD", isLogin, isReload)
    return slash
end

local slash = EnterWorld(1800000100, true, false)
Eq(archive[legacySize + 1], "SDR5", "login starts a fresh trace after the older saved one")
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
Eq(archive[#archive], "END|5000|logout|ok", "the automatically started trace is finalized when leaving")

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

T.Section("archive row rotation keeps whole recordings")
local state = archive[3]
local function FillArchive(count, sessionRows, sample)
    archive = {}
    for session = 1, count do
        archive[#archive + 1] = "SDR1"
        archive[#archive + 1] = "META|" .. (1800000000 + session) .. "|71139|enUS"
        for _ = 1, sessionRows - 3 do archive[#archive + 1] = sample end
        archive[#archive + 1] = "END|0"
    end
end

FillArchive(9, 30000, state)
local beforeFailedStart = table.concat(archive, "\n")
EnterWorld(1800000250, false, true, function()
    C_Timer = setmetatable({ NewTicker = function() error("sampler unavailable") end }, { __index = C_Timer })
end)
Check(table.concat(archive, "\n") == beforeFailedStart, "a failed sampler does not evict prior recordings")
local survivors = table.concat(archive, "\n", 30001)
slash = EnterWorld(1800000300, false, true)
mock.monotonic = 1001
mock.fire("PLAYER_LOGOUT")
local rotated = Trace.Parse(SavedVariables(archive))
Eq(rotated.epoch, 1800000300, "automatic start works from a full archive")
Eq(rotated.ending.reason, "logout", "the new recording stays active after rotation")
Eq(rotated.capture, 10, "retiring a recording does not renumber the new capture")
Eq(rotated.sessions, 9, "the oldest whole recording makes room for the new one")
Check(table.concat(archive, "\n", 1, 240000) == survivors, "retained recordings are unchanged")
slash = EnterWorld(1800000400, false, true)
slash("stop")
Eq(Trace.Parse(SavedVariables(archive)).capture, 11, "capture numbers advance after saving and reloading")

FillArchive(9, 29993, state)
slash = EnterWorld(1800000500, false, true)
Eq(archive[2], "META|1800000001|71139|enUS", "start keeps older recordings when there is room")
slash("probes start quest")
mock.monotonic = 1001
mock.fire("QUEST_ACCEPTED", 54321)
for time = 1002, 1040 do
    mock.monotonic = time
    mock.tickers[1].fn()
end
slash("probes stop")
slash("probes start quest 54321")
mock.fire("PLAYER_LOGOUT")
local continued = Trace.Parse(SavedVariables(archive))
Eq(continued.sessions, 9, "ongoing capture retires the oldest recording when it needs space")
Eq(continued.duration, 40000, "sampling continues through archive rotation")
Eq(continued.ending.reason, "logout", "rotation does not end the active capture")
Eq(continued.probes[1] and continued.probes[1].ending, "manual", "rotation keeps an active probe")
Eq(continued.probes[2] and continued.probes[2].id, 54321, "probes can still find earlier rows from the same capture")
Eq(Trace.Parse(SavedVariables(archive), 1).epoch, 1800000002, "the next oldest recording remains playable")
slash("clear all")
Eq(AdventurersDiaryRecorderTrace, nil, "the explicit command clears the archive")

T.Section("archive byte rotation below the row limit")
do
    local longName = string.rep("%3F", 512)
    local wideState = ("S|0|1413|0.51|0.31|-3100|-1100|1|%s|%s|10|0|0|0|0|party|36|%s|0|0|0")
        :format(longName, longName, longName)
    FillArchive(6, math.floor((12 * 1024 * 1024 - 100) / #wideState) + 3, wideState)
    slash = EnterWorld(1800000600, false, true)
    mock.zone, mock.subZone = string.rep("?", 512), string.rep("?", 512)
    mock.inInstance, mock.instanceType, mock.instanceID, mock.instanceName = true, "party", 36, mock.zone
    for time = 1001, 1012 do
        mock.monotonic = time
        mock.tickers[1].fn()
    end
    mock.fire("PLAYER_LOGOUT")
    local bytes = SavedVariables(archive)
    local newest = Trace.Parse(bytes)
    Eq(newest.sessions, 6, "byte pressure retires the oldest recording below the row cap")
    Eq(newest.duration, 12000, "capture continues through byte rotation")
    Eq(Trace.Parse(bytes, 1).epoch, 1800000002, "byte rotation keeps the next oldest recording")
end

T.Section("automatic replay allows the world to settle")
local settled = Replay.Run(firstAuto, ".", ".", mock)
Eq(#settled.groups, 1, "a short-lived startup roster produces no false join or leave")
Eq(settled.groups[1].time, firstAuto.epoch + 4, "the real roster join is captured after the settle delay")


local collector = "Dev/Replay/Collector/AdventurersDiaryRecorder/"
local function LoadCollector(prepare, saved)
    mock.Reset()
    mock.now, mock.monotonic = 1800000400, 1000
    mock.mapID, mock.zone, mock.subZone = 1413, "The Barrens", "The Crossroads"
    mock.position = { x = 0.5, y = 0.5 }
    mock.world = { x = 100, y = 200, inst = 1 }
    mock.SetUnit("player", T.F.SELF)
    AdventurersDiaryRecorderTrace = saved
    DEFAULT_CHAT_FRAME = { AddMessage = function(_, line) printed = line end }
    if prepare then prepare() end
    local ns = {}
    for line in io.lines(collector .. "AdventurersDiaryRecorder.toc") do
        if line:match("^%w+%.lua$") then assert(loadfile(collector .. line))("AdventurersDiaryRecorder", ns) end
    end
    return SlashCmdList.ADVENTURERSDIARYRECORDER
end

local function Fire(at, event, ...)
    mock.monotonic = 1000 + at / 1000
    mock.fire(event, ...)
end

local function RunDelay(delay)
    for index, timer in ipairs(mock.timers) do
        if timer.delay == delay then
            table.remove(mock.timers, index)
            timer.fn()
            return
        end
    end
    error("no timer for " .. delay)
end

T.Section("controlled gossip callback trials")
do
    local oldBuild, oldFrame, oldGuid, oldQuest = GetBuildInfo, GossipFrame, UnitGUID, GetQuestID
    local oldGossip, oldHook, oldAvailable, oldActive = C_GossipInfo, hooksecurefunc, SelectAvailableQuest, SelectActiveQuest
    local build, npc, quest = "71139", "Creature-0-1-2-3-444-000001", 4141
    local failHook, hooks = true, 0
    local function Row(kind)
        local data = { buttonType = kind }
        return { GetElementData = function() return data end, IsVisible = function() return true end,
            GetText = function() return "Public synthetic row" end,
            HookScript = function(self, script, fn) self[script] = fn end }
    end
    local option, offer = Row(3), Row(5)
    slash = LoadCollector(function()
        GetBuildInfo = function() return "1.60.1", build end
        UnitGUID = function(unit) if unit == "npc" then return npc end end
        GetQuestID = function() return quest end
        C_GossipInfo = {
            SelectAvailableQuest = function() Fire(62, "QUEST_DETAIL") end,
            SelectActiveQuest = function() end,
            SelectOptionByIndex = function() Fire(67, "QUEST_DETAIL") end,
        }
        SelectAvailableQuest, SelectActiveQuest = function() end, function() end
        hooksecurefunc = function(owner, name, fn)
            if name == "SelectActiveQuest" and failHook then error("synthetic hook failure") end
            Check(name == "SelectActiveQuest" or name == "SelectAvailableQuest",
                "gossip trial only hooks quest selection APIs")
            local original = assert(owner[name])
            owner[name] = function(...) original(...); fn(...) end
            hooks = hooks + 1
        end
        GossipFrame = { GreetingPanel = { ScrollBox = { GetFrames = function() return { offer, option } end } } }
    end)
    local gossipAPI = C_GossipInfo
    C_GossipInfo = nil
    slash("gossip")
    Check(printed:find("quest selection observation unavailable", 1, true) and hooks == 0,
        "missing gossip API cannot fall back to the greeting globals")
    C_GossipInfo = gossipAPI
    slash("gossip")
    Check(printed:find("quest selection observation unavailable", 1, true) and not mock.registered.QUEST_DETAIL,
        "a partial hook install leaves the trial inactive")
    failHook = false
    slash("gossip")
    Check(option.OnClick and not offer.OnClick, "trial observes only a rendered gossip option")
    if option.OnClick then option:OnClick() end
    Fire(50, "QUEST_DETAIL")
    Fire(60, "QUEST_ACCEPTED", 2, quest)
    slash("gossip stop")
    Check(printed:find("option callback > detail: same NPC > acceptance: matching ID", 1, true),
        "trial reports callback and identity checks in delivery order")
    Eq(AdventurersDiaryRecorderTrace, nil, "standalone trial produces no gameplay archive")
    slash("gossip")
    option:OnClick()
    C_GossipInfo.SelectAvailableQuest(quest) -- Detail can arrive before the secure post-hook.
    Fire(63, "QUEST_ACCEPTED", quest)
    slash("gossip stop")
    Check(printed:find("option callback > detail: same NPC > gossip available quest dispatch returned > acceptance: matching ID", 1, true),
        "a same-NPC ordinary quest button still leaves a marker when detail fires synchronously")
    slash("gossip")
    C_GossipInfo.SelectActiveQuest(quest)
    SelectAvailableQuest(quest)
    SelectActiveQuest(quest)
    slash("gossip stop")
    Check(printed:find("gossip active quest dispatch returned > greeting available quest dispatch returned > greeting active quest dispatch returned", 1, true),
        "active and legacy quest-row dispatches are distinguishable")
    Eq(hooks, 4, "failed and repeated starts do not accumulate duplicate post-hooks")
    slash("gossip")
    C_GossipInfo.SelectOptionByIndex(quest) -- Same API path as automatic lone-option dispatch.
    Fire(68, "QUEST_ACCEPTED", quest)
    slash("gossip stop")
    Check(printed:find("(stopped): detail: same NPC > acceptance: matching ID", 1, true),
        "an option API call without a rendered row callback supplies no player-choice marker")
    slash("gossip")
    option:OnClick()
    Fire(70, "GOSSIP_CONFIRM_CANCEL")
    npc = "Creature-0-1-2-3-444-000002"
    Fire(80, "QUEST_DETAIL")
    Fire(90, "QUEST_ACCEPTED", 2, mock.secret(quest))
    slash("gossip stop")
    Check(printed:find("option callback > GOSSIP_CONFIRM_CANCEL > detail: different NPC > acceptance: unknown ID", 1, true),
        "cancellation is visible even after an observed option callback")
    slash("gossip")
    local getData = option.GetElementData
    option.GetElementData = function() return { buttonType = 3 } end
    option:OnClick()
    option.GetElementData = getData
    Fire(95, "QUEST_DETAIL")
    Fire(96, "QUEST_ACCEPTED", quest + 1)
    slash("gossip stop")
    Check(printed:find("row callback: unverified > detail: same NPC > acceptance: different ID", 1, true),
        "a recycled button and a different accepted quest stay unverified")
    local label = option.GetText
    option.GetText = function() return mock.secret("synthetic private canary") end
    slash("gossip")
    Check(printed:find("readable visible option", 1, true), "a restricted rendered label cannot arm the trial")
    option.GetText = label
    slash("gossip")
    Fire(97, "GOSSIP_OPTIONS_REFRESHED")
    option:OnClick()
    mock.timers[#mock.timers].fn()
    Check(printed:find("(timeout): GOSSIP_OPTIONS_REFRESHED > row callback: unverified", 1, true),
        "a refresh invalidates the observed menu and timeout reports the trial")
    Check(not mock.registered.GOSSIP_CONFIRM, "timeout removes trial event subscriptions")
    local oldEvents = C_EventUtils
    C_EventUtils = { IsEventValid = function(event) return event ~= "QUEST_GREETING" end }
    slash("gossip")
    Check(printed:find("registration failed: QUEST_GREETING", 1, true) and not mock.registered.QUEST_DETAIL,
        "an unavailable event closes the partial subscription and reports its name")
    C_EventUtils = oldEvents
    slash("gossip")
    C_GossipInfo.SelectAvailableQuest = function() end
    slash("gossip stop")
    Check(printed:find("quest selection observation lost", 1, true),
        "replacing a quest selector during a trial marks its coverage incomplete")
    slash("gossip")
    Check(printed:find("quest selection observation unavailable", 1, true) and hooks == 4,
        "a later trial cannot claim stale hook coverage")
    build = "71140"
    slash("gossip")
    Check(printed:find("71139", 1, true), "another build cannot arm the trial")
    GetBuildInfo, GossipFrame, UnitGUID, GetQuestID = oldBuild, oldFrame, oldGuid, oldQuest
    C_GossipInfo, hooksecurefunc, SelectAvailableQuest, SelectActiveQuest = oldGossip, oldHook, oldAvailable, oldActive
end
T.Section("registration and capture-window status")
slash = LoadCollector(function()
    local create = CreateFrame
    CreateFrame = function(...)
        local frame = create(...)
        local register = frame.RegisterEvent
        function frame:RegisterEvent(event)
            if event == "QUEST_TURNED_IN" then return false end
            if event == "QUEST_REMOVED" then error("private error detail") end
            register(self, event)
            if event == "QUEST_ACCEPTED" then return true end
        end
        return frame
    end
end)
slash("start")
slash("stop")
local denied = Trace.Parse(SavedVariables(AdventurersDiaryRecorderTrace))
Eq(denied.registration.QUEST_ACCEPTED, "accepted", "accept explicit true")
Eq(denied.registration.QUEST_LOG_UPDATE, "accepted", "accept a void return")
Eq(denied.registration.QUEST_TURNED_IN, "rejected", "record explicit false")
Eq(denied.registration.QUEST_REMOVED, "failed", "record a throw by type")
Eq(denied.questCoverage.QUEST_TURNED_IN.status, "unavailable", "flag an unavailable event")
Eq(denied.questCoverage.QUEST_ACCEPTED.status, "empty", "identify a clean empty window")
Check(not Trace.Diagnostics(denied):find("private error detail", 1, true), "registration errors carry no raw text")

slash = LoadCollector()
slash("start")
mock.monotonic = 1000 + 24 * 3600 - 1
slash("probes start quest")
mock.monotonic = mock.monotonic + 2
mock.tickers[1].fn()
slash("status")
Check(printed:find("Recording capture #2", 1, true), "the time limit starts a new capture")
local outOfTime = Trace.Parse(SavedVariables(AdventurersDiaryRecorderTrace), 1)
Eq(outOfTime.ending.reason, "time-limit", "persist the time limit")
Eq(outOfTime.ending.at, 86400000, "terminal time stays within the trace bounds")
Eq(outOfTime.duration, 0, "a limit marker cannot extend gameplay replay")
Eq(outOfTime.questCoverage.QUEST_REMOVED.status, "unknown", "timeout cannot establish absence")
Eq(outOfTime.probes[1].ending, "capture-time-limit", "the old capture closes its active probe")
slash("stop")
local afterTimeLimit = Trace.Parse(SavedVariables(AdventurersDiaryRecorderTrace), 2)
Eq(#afterTimeLimit.probes, 0, "the fresh capture starts without the old probe")

slash = LoadCollector()
slash("start")
local oldTicker = mock.tickers[1].fn
C_Timer = setmetatable({ NewTicker = function() error("sampler unavailable") end }, { __index = C_Timer })
mock.monotonic = 1000 + 24 * 3600 + 1
oldTicker()
slash("status")
Check(printed:find("Idle.", 1, true), "a failed replacement sampler stops the recorder")
local failedRotation = SavedVariables(AdventurersDiaryRecorderTrace)
Eq(Trace.Parse(failedRotation, 1).ending.reason, "time-limit", "a failed replacement preserves the previous capture")
Eq(Trace.Parse(failedRotation, 2).ending.reason, "sampler-failed", "the failed replacement has an explicit reason")
oldTicker()
Eq(SavedVariables(AdventurersDiaryRecorderTrace), failedRotation, "a stale ticker cannot restart repeatedly")

slash = LoadCollector()
slash("start")
mock.monotonic = 1000 + 24 * 3600 + 1
mock.fire("PLAYER_LEAVING_WORLD")
local loadingRows = #AdventurersDiaryRecorderTrace
mock.tickers[1].fn()
Eq(#AdventurersDiaryRecorderTrace, loadingRows, "rotation waits for the world to be available")
mock.monotonic = mock.monotonic + 1
mock.fire("PLAYER_ENTERING_WORLD", false, false)
slash("status")
Check(printed:find("Recording capture #2", 1, true), "recording resumes on world entry after a limit")
slash("stop")
local reentered = Trace.Parse(SavedVariables(AdventurersDiaryRecorderTrace))
Check(reentered.enteredWorld, "the rotated capture records the actual world entry")

T.Section("named quest attempts survive overlap and keep typed values")
slash = LoadCollector()
local index, flag, titleValue = nil, false, mock.secret("Player-SECRET-DIAGNOSTIC")
C_QuestLog = setmetatable({
    GetLogIndexForQuestID = function() return index end,
    IsQuestFlaggedCompleted = function() return flag end,
    GetTitleForQuestID = function(id)
        if id == 90100 then return titleValue else return "Find the Camp" end
    end,
}, { __index = C_QuestLog })
slash("start")
Check(not mock.registered.QUEST_DATA_LOAD_RESULT, "normal gameplay recording leaves readiness probes inactive")
slash("probes start quest 999")
Check(printed:find("no retained evidence", 1, true) ~= nil, "refuse an ID outside the captured context")
slash("probes start quest")
slash("probes start quest")
Check(printed:find("Stop the active probe", 1, true) ~= nil, "a second start preserves the active window")
Fire(10000, "QUEST_ACCEPTED", 4, mock.secret(90100))
Fire(10100, "QUEST_ACCEPTED", 4, 90100)
index, flag, titleValue = 0, mock.secret(false), string.rep("x", 513)
Fire(10200, "QUEST_LOG_UPDATE")
mock.monotonic = 1010.9
index, flag, titleValue = 1, false, "Surveying the Ridge"
RunDelay(0.5)
mock.monotonic = 1011.1
RunDelay(0.5)
Fire(11200, "QUEST_DATA_LOAD_RESULT", 90100, false)
mock.monotonic = 1012
RunDelay(0.5)
Fire(40000, "QUEST_REMOVED", 90100, false)
flag = true
Fire(40100, "QUEST_TURNED_IN", 90100, 50, 0)
slash("probes status")
Check(printed:find("5 attempts", 1, true) ~= nil, "status shows independently triggered attempts")
slash("probes stop")
mock.monotonic = 1041
mock.RunTimers()
-- A deferred gameplay log refresh may still run. The old probe must stay closed.
local stopped = Trace.Parse(SavedVariables(AdventurersDiaryRecorderTrace))
Eq(#stopped.probes[1].observations, 8, "stopped callbacks cannot add follow-ups")
Fire(50000, "QUEST_ACCEPTED", 90101)
Fire(60000, "QUEST_REMOVED", 90101, false)
Fire(70000, "PLAYER_LEVEL_UP", 11)
mock.monotonic = 1080
slash("stop")
local probeInput = SavedVariables(AdventurersDiaryRecorderTrace)
local probed = Trace.Parse(probeInput)
local questProbe = probed.probes[1]
Eq(questProbe.id, 90100, "an unreadable ID cannot bind an armed probe to the log index")
Eq(questProbe.ending, "manual", "explicitly stopping a probe leaves gameplay recording active")
Eq(questProbe.attempts[1].immediate.index, "nil", "nil log index stays distinct")
Eq(questProbe.attempts[1].immediate.completed, "0", "readable false stays distinct")
Eq(questProbe.attempts[1].immediate.readiness, "secret", "a restricted title becomes a marker")
Eq(questProbe.attempts[2].immediate.index, "0", "numeric zero remains a log result")
Eq(questProbe.attempts[2].immediate.completed, "secret", "restricted false stays unreadable")
Eq(questProbe.attempts[2].immediate.readiness, "truncated", "an oversized title produces only a marker")
Eq(questProbe.attempts[1].followup.at, 10900, "record actual follow-up time")
Eq(questProbe.attempts[2].followup.at, 11100, "overlapping callbacks retain their independent times")
Eq(questProbe.attempts[3].immediate.signal, "0", "an unsuccessful load signal is retained")
Check(not questProbe.attempts[4].followup and not questProbe.attempts[5].followup,
    "stopping records an interruption instead of a fabricated follow-up")
Eq(Trace.QuestCoverage(probed, 90100).QUEST_TURNED_IN.status, "observed", "the known quest has a retained hand-in")
Eq(Trace.QuestCoverage(probed, 90101).QUEST_TURNED_IN.status, "empty", "another quest's hand-in is not a match")
Check(not probeInput:find("Player-SECRET-DIAGNOSTIC", 1, true), "restricted values cannot enter the archive")
local diagnosticReport = Trace.Diagnostics(probed, 90101)
Check(diagnosticReport:find("Quest removal alone leaves the hand-in unresolved", 1, true)
    and diagnosticReport:find("Attempt 5 follow-up missing (manual)", 1, true), "report explains the missing evidence")

T.Section("diagnostics have no input to diary Copy")
local inputRows = table.concat(AdventurersDiaryRecorderTrace, "\n")
local gameplayOnly = inputRows:gsub("^SDR5", "SDR4"):gsub("(META|[^\n]+)|1\n", "%1\n", 1)
    :gsub("REG|[^\n]*\n", ""):gsub("PROBE|[^\n]*\n", "")
    :gsub("OBS|[^\n]*\n", ""):gsub("PROBEEND|[^\n]*\n", ""):gsub("(END|%d+)|manual|ok", "%1")
local plainReplay = Replay.Run(Trace.Parse(gameplayOnly), ".", ".", mock)
local probedReplay = Replay.Run(probed, ".", ".", mock)
local details = Replay.Markdown(probedReplay, true)
Eq(details, Replay.Markdown(plainReplay, true), "detail Copy is identical with the diagnostics stripped")
Eq(Replay.Markdown(probedReplay), Replay.Markdown(plainReplay), "outing Copy is identical with the diagnostics stripped")
Eq(Replay.Facts(probedReplay), Replay.Facts(plainReplay), "facts are identical with the diagnostics stripped")
Check(details:find("turned in", 1, true) ~= nil, "actual Copy includes the retained hand-in")
local states = {}
for _, row in ipairs(probedReplay.quests) do states[row.questID] = row.state end
Eq(states[90100], "turnedIn", "known hand-in reaches the quest lifecycle")
Eq(states[90101], "unknown", "removal alone leaves an unresolved outcome")
Check(not details:find("turned in “Find the Camp”", 1, true), "Copy makes no hand-in claim for the removed quest")

local reviewed = Trace.Review(probeInput, 1)
local reviewedTrace = Trace.Parse(reviewed)
Eq(reviewedTrace.capture, probed.capture, "review keeps the capture reference")
Eq(reviewedTrace.epoch, 1736942400, "review replaces the absolute date")
Eq(reviewedTrace.build, probed.build, "the validated client build survives review")
Eq(reviewedTrace.probes[1].attempts[2].immediate.index, "0", "typed diagnostics survive review")
Check(not reviewed:find("Surveying", 1, true) and not reviewed:find("Player%-SECRET"), "review keeps only safe metadata")
Check(not pcall(Trace.Parse, (inputRows:gsub("REG|0|QUEST_TURNED_IN|accepted",
    "REG|0|QUEST_TURNED_IN|Player-Private", 1))), "reject arbitrary registration status text")
Check(not pcall(Trace.Parse, (inputRows:gsub("|followup|", "|immediate|", 1))), "reject a duplicate attempt")
Check(not pcall(Trace.Review, (inputRows:gsub("META|1800000400|69893", "META|1800000400|Player-Private", 1))),
    "review rejects arbitrary client metadata")

T.Section("item readiness, window interruption, and reload")
slash = LoadCollector()
LOOT_ITEM_SELF = "You receive loot: %s."
local cache = false
C_Item = setmetatable({ IsItemDataCachedByID = function(id)
    assert(id == 4242, "wrong item")
    if cache == "fail" then error("Item-Private") end
    return cache
end }, { __index = C_Item })
slash("start")
Fire(1000, "CHAT_MSG_LOOT", "You receive loot: |Hitem:4242|h[Compass]|h.")
slash("probes start item 4242")
cache = true
Fire(1100, "ITEM_DATA_LOAD_RESULT", 1111, true)
Fire(1200, "ITEM_DATA_LOAD_RESULT", 4242, true)
mock.monotonic = 1001.8
RunDelay(0.5)
cache = "fail"
mock.monotonic = 1001.9
RunDelay(0.5)
C_Item = {}
slash("probes sample")
Fire(2000, "PLAYER_LEAVING_WORLD")
Fire(2100, "PLAYER_LOGOUT")
local saved = AdventurersDiaryRecorderTrace
local itemRun = Trace.Parse(SavedVariables(saved))
local itemProbe = itemRun.probes[1]
Eq(itemProbe.attempts[1].immediate.readiness, "0", "uncached is distinct from failure")
Eq(itemProbe.attempts[1].followup.readiness, "1", "later data can become ready")
Eq(itemProbe.attempts[2].immediate.trigger, "ITEM_DATA_LOAD_RESULT", "the load event triggers a separate attempt")
Eq(itemProbe.attempts[2].followup.readiness, "failed", "a throwing getter leaves a type marker")
Eq(itemProbe.attempts[3].immediate.readiness, "unavailable", "a missing getter is distinct")
Eq(itemProbe.ending, "world-transition", "leaving the world interrupts the window")
Eq(itemRun.ending.reason, "logout", "logout separately ends gameplay")
Check(not mock.registered.ITEM_DATA_LOAD_RESULT and not itemProbe.attempts[3].followup,
    "interruption drops the subscription and invalidates pending work")
local endedSize = #saved
mock.RunTimers()
Eq(#saved, endedSize, "interrupted timers cannot append after closing")
slash = LoadCollector(nil, saved)
Fire(0, "PLAYER_ENTERING_WORLD", false, true)
local afterProbeReload = Trace.Parse(SavedVariables(saved))
Eq(afterProbeReload.capture, 2, "reloading starts a separate capture")
Eq(#afterProbeReload.probes, 0, "reloading leaves probes inactive")
Eq(Trace.Parse(SavedVariables(saved), 1).probes[1].ending, "world-transition", "prior probes survive SavedVariables")


T.Section("lost timers, clock readings and probe bounds")
slash = LoadCollector()
slash("start")
slash("probes start quest")
local timers = C_Timer
C_Timer = setmetatable({ After = function(delay, fn)
    if delay == 0.5 then error("timer unready") end
    timers.After(delay, fn)
end }, { __index = timers })
Fire(1000, "QUEST_ACCEPTED", 90100)
C_Timer = timers
local noTimer = Trace.Parse(SavedVariables(AdventurersDiaryRecorderTrace))
Eq(noTimer.probes[1].attempts[1].followup.phase, "timer-failed", "record a scheduling failure explicitly")
Eq(noTimer.probes[1].attempts[1].followup.index, "-", "failed scheduling does not imply a read ran")
slash("probes sample")
local clock = GetTime
GetTime = function() return mock.secret(1001.8) end
RunDelay(0.5)
GetTime = clock
for n = 3, 25 do
    mock.monotonic = 1001 + n / 1000
    slash("probes sample")
end
local bounded = Trace.Parse(SavedVariables(AdventurersDiaryRecorderTrace))
Eq(#bounded.probes[1].attempts, 24, "bound independent attempts per window")
Eq(bounded.probes[1].ending, "attempt-limit", "persist the probe attempt cap")
Check(not bounded.probes[1].attempts[2].followup.timed, "a lost clock does not pretend to time the sample")

slash("probes start quest 90100")
mock.monotonic = 1122
RunDelay(120)
RunDelay(120)
local expired = Trace.Parse(SavedVariables(AdventurersDiaryRecorderTrace))
Eq(expired.probes[2].ending, "time-limit", "end quiet probe windows by timer")
slash("probes start quest")
slash("probes stop")
slash("probes start quest")
Fire(123000, "PLAYER_LOGOUT")
local ended = Trace.Parse(SavedVariables(AdventurersDiaryRecorderTrace))
Eq(ended.ending.integrity, "clock-gap", "capture remembers a lost clock even after recovery")
Eq(ended.probes[4].ending, "capture-logout", "logout reserves a terminal row for the active probe")
Eq(ended.questCoverage.QUEST_TURNED_IN.status, "unknown", "a lost clock makes the window inconclusive")
slash("clear")
slash("probes status")
Check(printed:find("No probes started", 1, true) ~= nil, "clearing a recording removes its live probe status")


T.Section("world entry covers a missing departure subscription")
slash = LoadCollector(function()
    local create = CreateFrame
    CreateFrame = function(...)
        local frame = create(...)
        local register = frame.RegisterEvent
        function frame:RegisterEvent(event)
            if event == "PLAYER_LEAVING_WORLD" then return false end
            return register(self, event)
        end
        return frame
    end
end)
slash("start")
slash("probes start quest")
Fire(1000, "QUEST_ACCEPTED", 90100)
Fire(1100, "PLAYER_LEAVING_WORLD")
Fire(1300, "PLAYER_ENTERING_WORLD")
mock.monotonic = 1001.8
RunDelay(0.5)
slash("stop")
local missedDeparture = Trace.Parse(SavedVariables(AdventurersDiaryRecorderTrace))
Eq(missedDeparture.worldGaps, 1, "an entry without a departure still shows a transition")
Eq(missedDeparture.probes[1].ending, "world-transition", "re-entry stops a probe after a missed departure")
Check(not missedDeparture.probes[1].attempts[1].followup, "a prior-world follow-up cannot sample after re-entry")
Eq(missedDeparture.questCoverage.QUEST_TURNED_IN.status, "unknown", "a lost boundary is an evidence gap")


T.Section("synchronous readiness signals retain their trigger order")
slash = LoadCollector()
slash("start")
slash("probes start quest")
Fire(1000, "QUEST_ACCEPTED", 90100)
local reentered = false
C_QuestLog = setmetatable({ GetTitleForQuestID = function(id)
    if not reentered then
        reentered = true
        Fire(1210, "QUEST_DATA_LOAD_RESULT", id, true)
        mock.monotonic = 1001.220
    end
    return "Surveying the Ridge"
end }, { __index = C_QuestLog })
mock.monotonic = 1001.200
slash("probes sample")
mock.monotonic = 1002
slash("stop")
local reentrant = Trace.Parse(SavedVariables(AdventurersDiaryRecorderTrace)).probes[1]
Eq(reentrant.attempts[2].immediate.trigger, "sample", "the current read commits before the nested attempt")
Eq(reentrant.attempts[2].immediate.triggerAt, 1200, "the current attempt retains the manual trigger time")
Eq(reentrant.attempts[3].immediate.trigger, "QUEST_DATA_LOAD_RESULT", "the nested signal still gets an attempt")
Eq(reentrant.attempts[3].immediate.triggerAt, 1210, "the queued signal retains its own trigger time")
Eq(reentrant.attempts[3].immediate.at, 1220, "the queued read records actual execution time")


T.Section("byte capacity and sampler failure retain an end marker")
slash = LoadCollector()
mock.zone = string.rep("?", 512)
mock.subZone = mock.zone
mock.inInstance, mock.instanceType, mock.instanceID, mock.instanceName = true, "party", 36, mock.zone
slash("start")
local byteTick = mock.tickers[1].fn
for n = 1, 9000 do
    mock.monotonic = 1000 + n
    byteTick()
end
slash("status")
Check(printed:find("Recording capture #2", 1, true), "the byte limit starts a new capture")
mock.monotonic = mock.monotonic + 1
mock.tickers[2].fn()
slash("stop")
local byteArchive = AdventurersDiaryRecorderTrace
local byteText = table.concat(byteArchive, "\n")
local byteLimited = Trace.Parse(byteText, 1)
local byteContinued = Trace.Parse(byteText, 2)
Check(byteContinued.duration > 0 and byteContinued.complete, "samples continue after byte rotation")
local captureBytes = 0
for i, row in ipairs(byteArchive) do
    if i > 1 and row == "SDR5" then break end
    captureBytes = captureBytes + #row
end
Check(captureBytes > 35 * 1024 * 1024 and captureBytes <= 36 * 1024 * 1024,
    "one capture keeps up to 36 MiB of row data")
Eq(byteLimited.ending.reason, "byte-limit", "the byte limit leaves a readable terminal row")
Check(not byteLimited.complete and byteLimited.duration < byteLimited.ending.at,
    "only gameplay rows accepted before the byte cap are replayed")

slash = LoadCollector()
C_Timer = setmetatable({ NewTicker = function() error("private sampler failure") end }, { __index = C_Timer })
slash("start")
local noSampler = Trace.Parse(SavedVariables(AdventurersDiaryRecorderTrace))
Eq(noSampler.ending.reason, "sampler-failed", "a failed sampler closes the recording explicitly")
Eq(noSampler.questCoverage.QUEST_TURNED_IN.status, "unknown", "a sampler failure cannot establish absence")

do
    T.Section("standalone friend confirmation qualification")
    local old = { guid = "Player-1-A100", name = "Mallow Reed" }
    local new = { guid = "Player-1-B100", name = "Tansy Moss" }
    local rows, reads, messages = {old}, 0, {}
    slash = LoadCollector(function()
        ERR_FRIEND_ADDED_S = "%s added to friends."
        C_FriendList = {
            GetNumFriends = function() reads = reads + 1; return #rows end,
            GetFriendInfoByIndex = function(i) return rows[i] end,
        }
        DEFAULT_CHAT_FRAME = { AddMessage = function(_, line) messages[#messages+1] = line end }
    end)
    local function last() return messages[#messages] or "" end
    mock.fire("FRIENDLIST_UPDATE")
    Eq(reads, 0, "ordinary recording never reads friends")
    slash("friends start")
    Check(last():find("baseline ready", 1, true), "a complete list arms one manual trial")
    mock.fire("CHAT_MSG_SYSTEM", old.name .. " is online.")
    mock.fire("CHAT_MSG_SYSTEM", mock.secret("private"))
    rows = {new, old}
    mock.fire("FRIENDLIST_UPDATE")
    Check(not last():find("correlated", 1, true), "generic updates cannot confirm an add")
    mock.fire("CHAT_MSG_SYSTEM", new.name .. " added to friends.")
    Check(last():find("correlated", 1, true), "named confirmation matches the single new GUID")
    rows = {old}
    slash("friends start")
    mock.fire("CHAT_MSG_SYSTEM", new.name .. " added to friends.")
    rows = {old, new}
    mock.fire("FRIENDLIST_UPDATE")
    Check(last():find("correlated", 1, true), "confirmation can precede list update")
    rows = {old}
    slash("friends start")
    rows = {new, false}
    mock.fire("FRIENDLIST_UPDATE")
    Check(last():find("incomplete", 1, true), "a partial read ends the trial")
    local count = reads
    mock.fire("CHAT_MSG_SYSTEM", new.name .. " added to friends.")
    Eq(reads, count, "a closed trial cannot read again")
    rows = {old}
    slash("friends start")
    rows = {new}
    mock.fire("FRIENDLIST_UPDATE")
    Check(last():find("baseline changed", 1, true), "a replacement cannot be a new friend confirmation")
    rows = {old}
    slash("friends start")
    rows = {old, {guid = new.guid, name = old.name}}
    mock.fire("FRIENDLIST_UPDATE")
    mock.fire("CHAT_MSG_SYSTEM", old.name .. " added to friends.")
    Check(last():find("ambiguity", 1, true), "the success name must identify a unique row")
    Check(not table.concat(messages):find("Player-", 1, true) and not table.concat(messages):find("Tansy", 1, true),
        "the report contains no character identifiers")
    Eq(AdventurersDiaryRecorderTrace, nil, "the diagnostic never starts a gameplay trace")
end
T.Section("standalone personal parcel qualification")
local afterSend, reads, messages = nil, 0, {}
local cod, attachment, restricted = false, true, false
local successDuringRead = false
local itemID = 123
local recipientReads = 0
slash = LoadCollector(function()
    hooksecurefunc = function(name, callback)
        assert(name == "SendMailFrame_SendMail")
        afterSend = callback
    end
    SendMailFrame_SendMail = function() end
    SendMailCODButton = { GetChecked = function() return cod end }
    SendMailNameEditBox = { GetText = function()
        recipientReads = recipientReads + 1
        return "Fictional-Example"
    end }
    SendMailSubjectEditBox = { GetText = function() error("private") end }
    SendMailBodyEditBox = SendMailSubjectEditBox
    GetSendMailItem = function(i)
        reads = reads + 1
        if successDuringRead and i == 1 then mock.fire("MAIL_SEND_SUCCESS") end
        if attachment and i == 2 then
            return "Synthetic", restricted and mock.secret(itemID) or itemID, 44, 3
        end
    end
    DEFAULT_CHAT_FRAME = { AddMessage = function(_, line) messages[#messages + 1] = line end }
end)
local function last() return messages[#messages] or "" end
Eq(afterSend, nil, "no hook at recorder startup")
slash("parcels start")
Check(type(afterSend) == "function", "arming installs the zero-argument stock wrapper observer")
if afterSend then
    afterSend()
    Eq(reads, 0, "ignore sends outside the armed visit")
    mock.fire("MAIL_SHOW")
    afterSend()
    Check(last():find("123x3", 1, true), "wrapper return observes a bounded slot snapshot")
    Eq(reads, 12, "one scan of stock attachment slots")
    mock.fire("MAIL_SUCCESS")
    mock.fire("MAIL_INBOX_UPDATE")
    Eq(reads, 12, "inbox activity does not sample the composer")
    mock.fire("MAIL_SEND_SUCCESS")
    Check(last():find("success signal", 1, true), "success consumes the observed attempt")
    itemID = 456
    afterSend()
    Check(last():find("return 2: 456x3", 1, true), "an immediate second return has its own snapshot")
    mock.fire("MAIL_SEND_SUCCESS")
    Check(last():find("return 2 followed by success signal", 1, true), "the second signal follows the second return")
    itemID = 123
    afterSend()
    mock.fire("MAIL_FAILED", 99)
    Check(last():find("failure signal", 1, true), "failure ends the ambiguous visit")
    local count = reads
    afterSend()
    Eq(reads, count, "generic failure cannot make room for a different parcel")
    slash("parcels start")
    mock.fire("MAIL_SHOW")
    mock.fire("SECURE_TRANSFER_CONFIRM_SEND_MAIL")
    Check(last():find("secure mail confirmation", 1, true), "confirmation before wrapper return is visible")
    afterSend()
    mock.fire("SECURE_TRANSFER_CANCEL")
    Check(last():find("secure transfer cancellation", 1, true), "cancellation ends the ambiguous visit")
    count = reads
    afterSend()
    Eq(reads, count, "cancellation cannot make room for a different parcel")
    slash("parcels start")
    mock.fire("MAIL_SHOW")
    local before = #messages
    mock.fire("SECURE_TRANSFER_CANCEL")
    Eq(#messages, before, "ignore a generic cancellation without an outgoing signal")
    cod = true
    afterSend()
    mock.fire("MAIL_SEND_SUCCESS")
    Eq(reads, count, "COD excluded before scanning items")
    cod, attachment = false, false
    afterSend()
    Check(last():find("no eligible snapshot", 1, true), "text-only attempt reveals no compose fields")
    mock.fire("MAIL_SEND_SUCCESS")
    attachment, restricted = true, true
    afterSend()
    Check(not last():find("123x3", 1, true), "restricted attachment is inconclusive")
    restricted = false
    -- A confirmation cancelled without a terminal event makes another send ambiguous.
    afterSend()
    afterSend()
    Check(last():find("overlap", 1, true), "ambiguous overlap ends the window")
    mock.fire("MAIL_CLOSED")
    slash("parcels start")
    mock.fire("MAIL_SHOW")
    afterSend()
    mock.fire("MAIL_CLOSED")
    count = #messages
    mock.fire("MAIL_SEND_SUCCESS")
    Eq(#messages, count, "late success cannot cross visits")
    slash("parcels start")
    mock.fire("MAIL_SHOW")
    mock.fire("MAIL_SEND_SUCCESS")
    Check(last():find("without outstanding return", 1, true), "surface a success delivered before wrapper return")
    count = reads
    afterSend()
    Eq(reads, count, "an early or duplicate success disarms the visit")
    slash("parcels start")
    mock.fire("MAIL_SHOW")
    successDuringRead = true
    local priorReads, priorRecipientReads = reads, recipientReads
    afterSend()
    successDuringRead = false
    Check(last():find("before snapshot report", 1, true), "success during a read cannot follow a reported snapshot")
    Eq(reads, priorReads + 1, "stop scanning slots after a terminating event")
    Eq(recipientReads, priorRecipientReads, "do not read the recipient after termination")
    count = reads
    afterSend()
    Eq(reads, count, "success during sampling disarms the visit")
    slash("parcels start")
    mock.fire("MAIL_SHOW")
    mock.fire("MAIL_FAILED")
    Check(last():find("failure signal", 1, true), "a synchronous failure before wrapper return is inconclusive")
    before = #messages
    afterSend()
    mock.fire("MAIL_SEND_SUCCESS")
    Eq(reads, count, "ignore the wrapper return after a synchronous failure")
    Eq(#messages, before, "later success cannot complete the failed window")
    Check(not table.concat(messages):find("Fictional", 1, true), "local report omits recipient text")
    Eq(AdventurersDiaryRecorderTrace, nil, "standalone probe never started gameplay capture")
end

slash = LoadCollector(function()
    hooksecurefunc = function(_, callback) afterSend = callback end
    SendMailFrame_SendMail = function() end
    local create = CreateFrame
    CreateFrame = function(...)
        local frame = create(...)
        local register, unregister = frame.RegisterEvent, frame.UnregisterEvent
        function frame:RegisterEvent(event)
            if event == "MAIL_SEND_SUCCESS" then error("unsupported") end
            return register(self, event)
        end
        function frame:UnregisterEvent(event)
            if event == "MAIL_SEND_SUCCESS" then error("unsupported") end
            return unregister(self, event)
        end
        return frame
    end
end)
slash("parcels start")
Check(printed:find("event registration unavailable", 1, true), "registration failure disarms cleanly")
Check(not mock.registered.MAIL_SHOW, "partial registration is released")

T.Section("archive compression preserves earlier capture evidence")
do
    local body = (state .. "\n"):rep(40) .. "END|0"
    local old = { "SDR1", "META|1800000001|71139|enUS" }
    for line in body:gmatch("[^\n]+") do old[#old + 1] = line end
    local original = SavedVariables(old)
    local base64 = "eJztzDsKgDAURNHefVga3jO6AT+tTdxAwIBVAkk7ZO0i6h4shoGB2xwHgQ5qIWZUiLGKzqoIOr1fsZ+h7WXyOYdY3ppzKiUnfxSo4FtMMaCiPtk4ypQpU6ZMmTJlypQpU6b8Y3ndFsgFWFKS0A=="
    local beforeAPI, beforeEnum = C_EncodingUtil, Enum
    local function PrepareCodec()
        Enum = setmetatable({ CompressionMethod = { Zlib = 1 }, CompressionLevel = { OptimizeForSpeed = 1 } },
            { __index = beforeEnum })
        C_EncodingUtil = {
            CompressString = function(input, method)
                if input == body and method == 1 then return "fixture bytes" end
            end,
            EncodeBase64 = function(input) if input == "fixture bytes" then return base64 end end,
            DecodeBase64 = function(input) if input == base64 then return "fixture bytes" end end,
            DecompressString = function(input, method)
                if input == "fixture bytes" and method == 1 then return body end
            end,
        }
    end
    local record = LoadCollector(PrepareCodec, old)
    mock.fire("PLAYER_ENTERING_WORLD", true, false)
    local packed = AdventurersDiaryRecorderTrace
    Eq(packed[3], "Z1|" .. #body .. "|" .. base64, "starting a new capture compresses the older capture")
    Eq(SavedVariables(old), original, "archive packing preserves the original rows")
    mock.fire("PLAYER_LOGOUT")
    local saved = SavedVariables(packed)
    local restored = Trace.Parse(saved, 1)
    Eq(restored.sessions, 2, "compressed and plain captures share the original archive order")
    Eq(Trace.Review(saved, 1), Trace.Review(original, 1), "compressed capture restores the same reviewed evidence")
    Eq(Trace.Parse(saved).capture, 2, "the current capture still records and has its original archive position")

    local corrupted = saved:gsub("Z1|3605|", "Z1|10|")
    Check(not pcall(Trace.Parse, corrupted, 1), "a compressed block cannot exceed its declared size")
    Eq(Trace.Parse(corrupted).capture, 2, "a damaged older block still allows reading the newer capture")
    local badZlib = saved:gsub("eJztz", "fJztz", 1)
    Check(not pcall(Trace.Parse, badZlib, 1), "corrupted zlib data is rejected")

    record = LoadCollector(function() C_EncodingUtil = nil end, packed)
    record("start")
    record("stop")
    local reopened = SavedVariables(AdventurersDiaryRecorderTrace)
    Eq(Trace.Review(reopened, 1), Trace.Review(original, 1), "compressed evidence survives an older client API")
    Eq(Trace.Parse(reopened).capture, 3, "recording continues without the compression API")

    record = LoadCollector(function()
        PrepareCodec()
        C_EncodingUtil.DecompressString = function() error("decoder unavailable") end
    end, old)
    record("start")
    record("stop")
    Check(AdventurersDiaryRecorderTrace[3] == state, "a failed codec preserves the original plain rows")
    C_EncodingUtil, Enum = beforeAPI, beforeEnum
end
