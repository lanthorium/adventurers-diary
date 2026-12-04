-- One controlled, developer-operated trial. Only fixed diagnostic markers
-- reach chat. Nothing here is an input to gameplay replay or the diary.
local _, recorder = ...
local frame = CreateFrame("Frame")
local events = { "QUEST_DETAIL", "QUEST_ACCEPTED", "QUEST_FINISHED", "QUEST_GREETING",
    "GOSSIP_SHOW", "GOSSIP_OPTIONS_REFRESHED", "GOSSIP_CLOSED", "GOSSIP_CONFIRM",
    "GOSSIP_CONFIRM_CANCEL", "GOSSIP_ENTER_CODE", "PLAYER_LEAVING_WORLD", "PLAYER_LOGOUT" }
local hooked = setmetatable({}, { __mode = "k" })
local trial

local function Finish(reason)
    local current = trial
    trial = nil
    for _, event in ipairs(events) do pcall(frame.UnregisterEvent, frame, event) end
    local markers = table.concat(current.markers, " > ")
    recorder.Print("Gossip trial (" .. reason .. "): " .. (markers ~= "" and markers or "no callbacks or events"))
end

local function Mark(marker)
    local markers = trial.markers
    markers[#markers + 1] = marker
    if #markers == 24 then Finish("event limit") end
end

local function Npc()
    local guid = recorder.Read(UnitGUID, "npc")
    if type(guid) == "string" and guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-%d+%-%x+$") then return guid end
end

local function QuestID(value)
    if not issecretvalue(value) and type(value) == "number" and value > 0 and value <= 2147483647
        and value % 1 == 0 then return value end
end

-- Read text only on a visible stock option row. Keep only its readability.
local function VisibleOption(button)
    if issecretvalue(button) then return end
    local visible = button:IsVisible()
    if issecretvalue(visible) or visible ~= true then return end
    local data = button:GetElementData()
    if issecretvalue(data) or type(data) ~= "table" or issecretvalue(data.buttonType)
        or data.buttonType ~= 3 then return end -- GOSSIP_BUTTON_TYPE_OPTION on 71139
    local label = button:GetText()
    if not issecretvalue(label) and type(label) == "string" and #label <= 512 and label:find("%S") then return data end
end

local function OnRowClick(button)
    if not trial or not trial.rows[button] then return end
    local ok, data = pcall(VisibleOption, button)
    Mark(ok and rawequal(data, trial.rows[button]) and not trial.menuChanged and Npc() == trial.npc
        and "option callback" or "row callback: unverified")
end

local function WatchRows(current)
    local buttons = GossipFrame.GreetingPanel.ScrollBox:GetFrames()
    if issecretvalue(buttons) or type(buttons) ~= "table" or #buttons > 64 then return end
    for _, button in ipairs(buttons) do
        local data = VisibleOption(button)
        if data then
            if not hooked[button] then
                button:HookScript("OnClick", OnRowClick)
                hooked[button] = true
            end
            current.rows[button] = data
        end
    end
    return next(current.rows) ~= nil
end

frame:SetScript("OnEvent", function(_, event, ...)
    if not trial then return end
    if event == "PLAYER_LEAVING_WORLD" or event == "PLAYER_LOGOUT" then Finish(event); return end
    if event == "QUEST_DETAIL" then
        local npc = Npc()
        trial.quest = QuestID(recorder.Read(GetQuestID))
        Mark("detail: " .. (not npc and "unknown NPC" or npc == trial.npc and "same NPC" or "different NPC")
            .. (trial.quest and "" or ", unknown ID"))
    elseif event == "QUEST_ACCEPTED" then
        local count = select("#", ...)
        local id = (count == 1 or count == 2) and QuestID((select(count, ...)))
        Mark("acceptance: " .. (not (id and trial.quest) and "unknown ID"
            or id == trial.quest and "matching ID" or "different ID"))
    else
        trial.menuChanged = true
        Mark(event)
    end
end)

function recorder.GossipTrial(command)
    if command == "gossip stop" then
        if trial then Finish("stopped") else recorder.Print("No active gossip trial.") end
        return
    end
    if trial then recorder.Print("Gossip trial already active."); return end
    local _, build = recorder.Read(GetBuildInfo)
    if type(issecretvalue) ~= "function" or build ~= "71139" then
        recorder.Print("Gossip trial requires readable Forever build 71139."); return
    end
    -- ScrollBox owns both objects. Do not retain recycled element data.
    local current = { npc = Npc(), markers = {}, rows = setmetatable({}, { __mode = "kv" }) }
    local ok, observed
    if current.npc then ok, observed = pcall(WatchRows, current) end
    if not current.npc or not ok or not observed then
        recorder.Print("Open a creature's stock gossip menu with a readable visible option first."); return
    end
    trial = current
    for _, event in ipairs(events) do
        if recorder.Register(frame, event) ~= "accepted" then Finish("registration failed: " .. event); return end
    end
    if not pcall(function() C_Timer.After(30, function() if trial == current then Finish("timeout") end end) end) then
        Finish("timer unavailable"); return
    end
    recorder.Print("Gossip trial armed for 30 seconds. Use one option, then /sdrecord gossip stop.")
end
