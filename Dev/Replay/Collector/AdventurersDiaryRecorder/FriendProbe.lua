-- One manually initiated character-friend trial. Names and GUIDs are used
-- only in memory and are never printed or included in a replay.
local _, recorder = ...
local frame = CreateFrame("Frame")
local events = { "FRIENDLIST_UPDATE", "CHAT_MSG_SYSTEM", "PLAYER_LEAVING_WORLD" }
local trial

local function Report(message)
    recorder.Print("Friend probe: " .. message)
end

local function Stop(message)
    trial = nil
    for _, event in ipairs(events) do pcall(frame.UnregisterEvent, frame, event) end
    Report(message)
end

local function Snapshot()
    local count = C_FriendList.GetNumFriends()
    if issecretvalue(count) or type(count) ~= "number" or count < 0 or count > 1000 or count % 1 ~= 0 then return end
    local members = {}
    for i = 1, count do
        local row = C_FriendList.GetFriendInfoByIndex(i)
        if issecretvalue(row) or type(row) ~= "table" then return end
        local guid, name = row.guid, row.name
        if issecretvalue(guid) or type(guid) ~= "string" or not guid:match("^Player%-.+") or members[guid]
            or issecretvalue(name) or type(name) ~= "string" or name == "" then return end
        members[guid] = name
    end
    local after = C_FriendList.GetNumFriends()
    if not issecretvalue(after) and after == count then return members end
end

frame:SetScript("OnEvent", function(_, event, message)
    if not trial then return end
    if event == "PLAYER_LEAVING_WORLD" then Stop("world changed"); return end
    if event == "CHAT_MSG_SYSTEM" then
        if issecretvalue(message) or type(message) ~= "string" or #message > 512 then return end
        local receipt = recorder.Receipt(ERR_FRIEND_ADDED_S, message)
        if not receipt then return end
        if trial.name then Stop("multiple confirmations; inconclusive"); return end
        trial.name = receipt[1]
        Report("named confirmation observed")
    else
        local ok, members = pcall(Snapshot)
        if not ok or not members then Stop("incomplete list"); return end
        for guid in pairs(trial.before) do
            if not members[guid] then Stop("baseline changed; inconclusive"); return end
        end
        local added
        for guid in pairs(members) do
            if not trial.before[guid] then
                if added then Stop("multiple new GUIDs; inconclusive"); return end
                added = guid
            end
        end
        if trial.added and trial.added ~= added then Stop("baseline changed; inconclusive"); return end
        trial.members, trial.added = members, added
        Report(added and "one new GUID observed" or "updated list has the same GUIDs")
    end
    if trial.name and trial.added then
        local count = 0
        for _, name in pairs(trial.members) do
            if name == trial.name then count = count + 1 end
        end
        if count == 1 and trial.members[trial.added] == trial.name then
            Stop("correlated one named confirmation with one new character GUID")
        else
            Stop("name mismatch or ambiguity; inconclusive")
        end
    end
end)

function recorder.FriendCommand(command)
    if command == "stop" and trial then Stop("stopped"); return end
    if command ~= "start" then Report("use /sdrecord friends start or /sdrecord friends stop"); return end
    if trial then Report("a trial is already active"); return end
    if type(issecretvalue) ~= "function" or issecretvalue(ERR_FRIEND_ADDED_S)
        or type(ERR_FRIEND_ADDED_S) ~= "string" or ERR_FRIEND_ADDED_S == "" then
        Report("friend confirmation format unavailable"); return
    end
    local ok, members = pcall(Snapshot)
    if not ok or not members then Report("incomplete baseline"); return end
    for _, event in ipairs(events) do
        if recorder.Register(frame, event) ~= "accepted" then Stop("event registration unavailable"); return end
    end
    local window = { before = members }
    trial = window
    ok = pcall(function()
        C_Timer.After(60, function() if trial == window then Stop("time limit; inconclusive") end end)
    end)
    if not ok then Stop("timer unavailable"); return end
    Report("baseline ready; add one character using the WoW friends list within 60 seconds")
end
