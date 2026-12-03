-- A short, explicitly armed diagnostic. Its account-level SavedVariable
-- is separate from the per-character replay input, which remains chat-free.
local _, recorder = ...
local Print, Read = recorder.Print, recorder.Read
local isSecret = issecretvalue
local MAX_CAPTURES, MAX_EVENTS, CAPTURE_SECONDS = 4, 120, 15 * 60
local MAX_BODY_BYTES = 24 * 1024 - 800
local EVENTS = {
    "CHAT_MSG_MONSTER_SAY", "CHAT_MSG_MONSTER_YELL", "CHAT_MSG_MONSTER_EMOTE",
    "CHAT_MSG_SYSTEM", "CHAT_MSG_RAID_BOSS_EMOTE",
}
local DIRECT_UNITS = { "target", "focus", "mouseover" }
local frame = CreateFrame("Frame")
local active

local function Secret(value)
    return isSecret and isSecret(value)
end

-- Escape chat markup as data so an edit box preserves it for diagnosis.
local function Text(value, limit)
    if Secret(value) then return "<restricted>" end
    if value == nil then return "<missing>" end
    if type(value) ~= "string" then return "<non-text>" end
    if #value > (limit or 128) then return "<too-long>" end
    return '"' .. value:gsub("[\\\"|%c]", function(ch) return ("\\%03d"):format(ch:byte()) end) .. '"'
end

local function Number(value)
    if Secret(value) then return "<restricted>" end
    if type(value) == "number" then return tostring(value) end
    return "<missing>"
end

local function GuidKind(guid)
    if Secret(guid) then return "restricted" end
    if guid == nil then return "missing" end
    if type(guid) ~= "string" then return "other" end
    if guid == "" then return "empty" end
    if guid:match("^0+$") then return "zero" end
    if guid:sub(1, 9) == "Creature-" then
        return "creature", guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)")
    end
    return guid:sub(1, 7) == "Player-" and "player" or "other"
end

local function MatchingUnit(guid)
    local fallback
    local function Match(unit)
        if Read(UnitGUID, unit) ~= guid then return end
        local visible = Read(UnitIsVisible, unit)
        if visible == true then return unit .. ":visible" end
        fallback = fallback or unit .. (visible == false and ":hidden" or ":unreadable")
    end
    for _, unit in ipairs(DIRECT_UNITS) do
        local match = Match(unit)
        if match then return match end
    end
    for i = 1, 40 do
        local match = Match("nameplate" .. i)
        if match then return match end
    end
    return fallback or "none"
end

local function Finish(reason, announce)
    local session = active
    if not session then return end
    active = nil
    for _, event in ipairs(session.capture.events) do frame:UnregisterEvent(event) end
    frame:UnregisterEvent("PLAYER_LOGOUT")
    session.capture.reason = reason
    if announce then
        Print(("Announcement capture ended (%s). %d events kept. Use /sdrecord announcements copy."):format(
            reason, #session.capture.rows))
    end
end

local function Log(event, message, sender, _, channel, _, flags, zoneChannel, channelIndex, base, _, lineID, guid)
    local session = active
    local elapsed = math.max(0, (Read(GetTime) or session.started) - session.started)
    if elapsed >= CAPTURE_SECONDS then Finish("time limit", true); return end
    local kind, npcID = GuidKind(guid)
    local unit = kind == "creature" and MatchingUnit(guid) or "none"
    local senderText
    if kind == "creature" and event ~= "CHAT_MSG_SYSTEM" then
        senderText = Text(sender)
    elseif not Secret(sender) and type(sender) == "string" and sender ~= "" then
        senderText = "<present>"
    else
        senderText = Text(sender)
    end
    local inside, instance = Read(IsInInstance)
    local map = C_Map and Read(C_Map.GetBestMapForUnit, "player")
    local row = ("+%.3fs %s line=%s map=%s zone=%s subzone=%s instance=%s channel=%s base=%s zoneChannel=%s index=%s guid=%s npc=%s sender=%s unit=%s text=%s")
        :format(elapsed, event, Number(lineID), Number(map), Text(Read(GetZoneText)), Text(Read(GetSubZoneText)),
            Text(inside == false and "none" or instance), Text(channel), Text(base), Number(zoneChannel), Number(channelIndex),
            kind, npcID or "-", senderText, unit, Text(message, 1200))
    if Secret(flags) or (type(flags) == "string" and flags ~= "") then row = row .. " flags=" .. Text(flags) end
    local bytes = session.bytes + #row + 1
    if bytes > MAX_BODY_BYTES then Finish("size limit", true); return end
    local rows = session.capture.rows
    rows[#rows + 1] = row
    session.bytes = bytes
    if #rows >= MAX_EVENTS then Finish("event limit", true) end
end

frame:SetScript("OnEvent", function(_, event, ...)
    if not active then return end
    if event == "PLAYER_LOGOUT" then Finish("logout"); return end
    Log(event, ...)
end)

local function Start()
    if active then Print("Announcement capture is already running."); return end
    local started = Read(GetTime)
    if type(started) ~= "number" or not (C_Timer and C_Timer.After) then
        Print("The client clock is unavailable. Announcement capture could not start.")
        return
    end
    local captures = AdventurersDiaryRecorderAnnouncements
    if captures ~= nil and type(captures) ~= "table" then
        Print("The saved announcement captures could not be read. Copy the saved file before clearing them.")
        return
    end
    captures = captures or {}
    local _, build = Read(GetBuildInfo)
    local capture = {
        epoch = Number(Read(GetServerTime)), build = Text(build), locale = Text(Read(GetLocale)),
        events = {}, unavailable = {}, rows = {}, reason = "open",
    }
    captures[#captures + 1] = capture
    if #captures > MAX_CAPTURES then table.remove(captures, 1) end
    AdventurersDiaryRecorderAnnouncements = captures
    local session = { capture = capture, started = started, bytes = 0 }
    active = session
    for _, event in ipairs(EVENTS) do
        local ok, registered = pcall(frame.RegisterEvent, frame, event)
        local list = ok and registered ~= false and capture.events or capture.unavailable
        list[#list + 1] = event
    end
    if #capture.events == 0 then Finish("events unavailable", true); return end
    frame:RegisterEvent("PLAYER_LOGOUT")
    C_Timer.After(CAPTURE_SECONDS, function()
        if active == session then Finish("time limit", true) end
    end)
    Print("Announcement capture is running for 15 minutes. Use /sdrecord announcements stop when done.")
end

local function Copy(index)
    local captures = AdventurersDiaryRecorderAnnouncements
    local capture = type(captures) == "table" and captures[#captures - index + 1]
    if not capture then Print("There is no announcement capture at that index."); return end
    local header = {
        "Adventurers Diary Recorder announcement log",
        ("build=%s locale=%s serverStart=%s end=%q"):format(capture.build, capture.locale, capture.epoch, capture.reason),
        "events=" .. table.concat(capture.events, ","),
    }
    if #capture.unavailable > 0 then header[#header + 1] = "unavailable=" .. table.concat(capture.unavailable, ",") end
    local report = table.concat(header, "\n") .. "\n" .. table.concat(capture.rows, "\n")
    if not (recorder.ShowAnnouncementCopy and recorder.ShowAnnouncementCopy(report)) then
        Print("The copy box could not open. Reload or log out to save the announcement file.")
    end
end

function recorder.AnnouncementCommand(command)
    if command == "start" then
        Start()
    elseif command == "stop" then
        if active then Finish("stopped", true) else Print("No announcement capture is running.") end
    elseif command == "status" then
        local captures = AdventurersDiaryRecorderAnnouncements
        Print(("%s. %d announcement captures kept. Use /sdrecord announcements start or copy."):format(
            active and "Announcement capture is running" or "Announcement capture is idle", type(captures) == "table" and #captures or 0))
    elseif command == "clear" then
        if active then Print("Stop announcement capture before clearing it."); return end
        AdventurersDiaryRecorderAnnouncements = nil
        Print("Announcement captures cleared.")
    else
        local index = command == "copy" and 1 or tonumber(command:match("^copy%s+(%d+)$"))
        if index and index >= 1 and index <= MAX_CAPTURES then Copy(index)
        else Print("Use /sdrecord announcements start, stop, copy, copy 2, status, or clear.") end
    end
end
