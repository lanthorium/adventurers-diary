-- Passive, opt-in observations for the standalone recorder. The replay
-- reader treats these rows as diagnostics and never fires them in the diary.
local _, recorder = ...
local Print, Stamp, Append, Register = recorder.Print, recorder.Stamp, recorder.Append, recorder.Register
local MAX_WINDOWS, MAX_ATTEMPTS, SECONDS, FOLLOWUP = 4, 24, 120, 0.5
local MAX_ID, MAX_MS = 2147483647, 24 * 3600 * 1000
local isSecret = issecretvalue
local frame = CreateFrame("Frame")
local current, latest

local readinessEvents = { quest = "QUEST_DATA_LOAD_RESULT", item = "ITEM_DATA_LOAD_RESULT" }

local function Secret(value)
    return isSecret and isSecret(value)
end

local function Value(value, kind)
    if not isSecret then return "unavailable" end
    if Secret(value) then return "secret" end
    if value == nil then return "nil" end
    if kind == "flag" and type(value) == "boolean" then return value and "1" or "0" end
    if kind == "index" and type(value) == "number" and value >= 0 and value <= 65535
        and value % 1 == 0 then return tostring(value) end
    if kind == "title" and type(value) == "string" then
        if #value > 512 then return "truncated" end
        return #value > 0 and "1" or "0"
    end
    return "unreadable"
end

local function Read(api, name, kind, ...)
    if not isSecret then return "unavailable" end
    if Secret(api) then return "secret" end
    local fn = type(api) == "table" and api[name]
    if Secret(fn) then return "secret" end
    if type(fn) ~= "function" then return "unavailable" end
    local ok, value = pcall(fn, ...)
    if not ok then return "failed" end
    return Value(value, kind)
end

local function ID(value)
    if not Secret(value) and type(value) == "number" and value > 0 and value <= MAX_ID and value % 1 == 0 then
        return value
    end
end

-- Selection is limited to already retained game evidence or the first
-- readable quest ID in the armed window. No inputs are sent to the game.
local function Encountered(session, kind, id)
    local wanted = tostring(id)
    for i = #session.rows, session.first, -1 do
        local row = session.rows[i]
        if kind == "quest" then
            if row:match("^L|(%d+)|") == wanted then return true end
            local event, a, b = row:match("^E|%d+|(QUEST_[A-Z_]+)|([^|]+)|([^|]+)|")
            if event == "QUEST_ACCEPTED" and (b == wanted or (b == "~" and a == wanted)) then return true end
            if (event == "QUEST_REMOVED" or event == "QUEST_TURNED_IN") and a == wanted then return true end
        else
            if row:match("^P|%d+|%d+|(%d+)|") == wanted or row:match("^C|%d+|(%d+)|") == wanted
                or row:match("^I|[a-z]+|%d+|(%d+)|") == wanted then return true end
        end
    end
    return false
end

function recorder.FinishProbe(session, ms, reason)
    local probe = session.probe
    if not probe then return end
    session.probe, current = nil, nil
    pcall(frame.UnregisterEvent, frame, readinessEvents[probe.kind])
    probe.ending = reason
    return table.concat({ "PROBEEND", ms, probe.number, reason }, "|")
end

function recorder.StopProbe(session, ms, reason)
    local probe = session.probe
    if not probe then return end
    -- Keep it active until Append can commit the end. On a capture limit,
    -- Close writes the interrupted window with the reserved terminal space.
    local row = table.concat({ "PROBEEND", ms, probe.number, reason }, "|")
    if Append(session, { row }) then
        recorder.FinishProbe(session, ms, reason)
        Print(("Probe %d ended (%s)."):format(probe.number, reason))
    end
end

local function Time(session, probe)
    if session.probe ~= probe or not session.world then return end
    local ms, timed = Stamp(session)
    if ms - probe.started >= SECONDS * 1000 or ms > MAX_MS then
        recorder.StopProbe(session, ms, "time-limit")
        return
    end
    return ms, timed
end

local function Observe(session, probe, attempt, request, phase, timed)
    local index, completed, readiness, lockdown = "-", "-", "-", "-"
    probe.reading = true
    if phase ~= "timer-failed" then
        lockdown = Read(_G, "InCombatLockdown", "flag")
        if probe.kind == "quest" then
            index = Read(C_QuestLog, "GetLogIndexForQuestID", "index", probe.id)
            completed = Read(C_QuestLog, "IsQuestFlaggedCompleted", "flag", probe.id)
            readiness = Read(C_QuestLog, "GetTitleForQuestID", "title", probe.id)
        else
            readiness = Read(C_Item, "IsItemDataCachedByID", "flag", probe.id)
        end
    end
    probe.reading = false
    if session.probe ~= probe then return false end
    -- A getter can synchronously dispatch an event. Stamp after the read
    -- so the row follows any gameplay rows recorded during that dispatch.
    local at, endTimed = Stamp(session)
    local row = table.concat({ "OBS", at, probe.number, attempt, request.trigger, phase, probe.id,
        request.signal, index, completed, readiness, timed and endTimed and "1" or "0",
        lockdown, request.at or "~" }, "|")
    return Append(session, { row })
end

local function Drain(session, probe)
    if probe.reading or probe.draining then return end
    probe.draining = true
    while session.probe == probe and #probe.queue > 0 do
        local request = table.remove(probe.queue, 1)
        local ms, timed = Time(session, probe)
        if not ms then break end
        local attempt = probe.attempts + 1
        probe.attempts = attempt
        if not Observe(session, probe, attempt, request, "immediate", timed) then break end
        local ok = pcall(C_Timer.After, FOLLOWUP, function()
            local at, hasClock = Time(session, probe)
            if at and Observe(session, probe, attempt, request, "followup", hasClock) then Drain(session, probe) end
        end)
        if not ok and not Observe(session, probe, attempt, request, "timer-failed", timed) then break end
    end
    probe.draining = false
    if session.probe == probe and probe.attemptLimit then
        recorder.StopProbe(session, Stamp(session), "attempt-limit")
    end
end

local function Attempt(session, probe, trigger, signal)
    local ms, timed = Time(session, probe)
    if not ms then return end
    -- Readiness events may dispatch while an observation is being read.
    -- Retain the trigger in order, within the same attempt limit.
    if probe.attempts + #probe.queue >= MAX_ATTEMPTS then
        probe.attemptLimit = true
    else
        probe.queue[#probe.queue + 1] = { trigger = trigger, signal = signal, at = timed and ms or nil }
    end
    Drain(session, probe)
end

frame:SetScript("OnEvent", function(_, event, id, success)
    local session = current
    local probe = session and session.probe
    if probe and isSecret and event == readinessEvents[probe.kind] and probe.id and ID(id) == probe.id then
        Attempt(session, probe, event, Value(success, "flag"))
    end
end)

function recorder.ProbeQuestEvent(session, event, id)
    local probe = session.probe
    if not probe or probe.kind ~= "quest" then return end
    id = ID(id)
    if not probe.id then
        if not id then return end
        probe.id = id
    end
    if id == probe.id or event == "QUEST_LOG_UPDATE" then Attempt(session, probe, event, "-") end
end

local function Start(session, kind, id)
    if not session or not session.world then Print("Start a gameplay recording in the world first."); return end
    if session.probe then Print("Stop the active probe first."); return end
    if (session.probeCount or 0) >= MAX_WINDOWS then Print("This capture has reached its probe limit."); return end
    if id and not Encountered(session, kind, id) then
        Print("That ID has no retained evidence in this recording.")
        return
    end
    local ms = Stamp(session)
    local registration = Register(frame, readinessEvents[kind])
    local probe = { kind = kind, id = id, number = (session.probeCount or 0) + 1, started = ms,
        attempts = 0, queue = {}, capture = session.capture, registration = registration }
    if not Append(session, { table.concat({ "PROBE", ms, probe.number, kind, id or "~", registration }, "|") }) then
        pcall(frame.UnregisterEvent, frame, readinessEvents[kind])
        return
    end
    session.probe, session.probeCount, current, latest = probe, probe.number, session, probe
    Print(("Capture #%d probe %d started for %s. %s"):format(probe.capture, probe.number, kind,
        id and ("Watching ID " .. id .. ".") or "Waiting for a quest event with a readable ID."))
    local ok = pcall(C_Timer.After, SECONDS, function()
        if session.probe == probe then recorder.StopProbe(session, Stamp(session), "time-limit") end
    end)
    if not ok then recorder.StopProbe(session, Stamp(session), "timer-failed")
    elseif id then Attempt(session, probe, "start", "-") end
end

function recorder.ClearProbeStatus()
    latest = nil
end

function recorder.ProbeCommand(session, command)
    local kind, id = command:match("^start%s+(%a+)%s+(%d+)$")
    if kind then
        id = ID(tonumber(id))
        if id and (kind == "quest" or kind == "item") then Start(session, kind, id); return end
    elseif command == "start quest" then
        Start(session, "quest")
        return
    elseif command == "sample" or command == "stop" then
        local probe = session and session.probe
        if not probe then Print("No active probe.")
        elseif command == "stop" then recorder.StopProbe(session, Stamp(session), "manual")
        elseif probe.id then Attempt(session, probe, "sample", "-")
        else Print("Waiting for a quest event with a readable ID.") end
        return
    elseif command == "status" then
        if latest then
            Print(("Capture #%d probe %d (%s %s). %s. %d attempts. Load event registration %s.")
                :format(latest.capture, latest.number, latest.kind, latest.id or "awaiting ID",
                    latest.ending or "active", latest.attempts, latest.registration))
        else
            Print("No probes started since login. Use the offline diagnostics report to read saved probes.")
        end
        return
    end
    Print("Use /sdrecord probes start quest [questID], start item <itemID>, sample, stop, or status.")
end
