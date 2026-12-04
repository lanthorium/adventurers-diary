-- Developer recorder only. Each line describes local observations, never a delivery.
local _, recorder = ...
local frame = CreateFrame("Frame")
local events = {
    "MAIL_SHOW", "MAIL_CLOSED", "MAIL_SEND_SUCCESS", "MAIL_FAILED",
    "SECURE_TRANSFER_CONFIRM_SEND_MAIL", "SECURE_TRANSFER_CANCEL", "PLAYER_LEAVING_WORLD",
}
local window, hooked
local function Report(message)
    recorder.Print("Parcel probe: " .. message)
end

local function Stop(reason)
    window = nil
    for _, event in ipairs(events) do pcall(frame.UnregisterEvent, frame, event) end
    Report(reason)
end

local function PositiveInteger(v)
    return not issecretvalue(v) and type(v) == "number" and v >= 1
        and v <= 2147483647 and v % 1 == 0
end

local function Sample(visit)
    -- The stock frame has twelve outgoing slots on build 71139.
    local cod = SendMailCODButton:GetChecked()
    if issecretvalue(cod) or cod ~= false then return end
    local items = {}
    for slot = 1, 12 do
        if visit ~= window then return end
        local name, id, texture, count = GetSendMailItem(slot)
        if issecretvalue(name) or issecretvalue(id) or issecretvalue(texture) or issecretvalue(count) then return end
        if id ~= nil or name ~= nil or texture ~= nil or count ~= nil then
            if not PositiveInteger(id) or not PositiveInteger(count) then return end
            items[#items + 1] = ("%dx%d"):format(id, count)
        end
    end
    if visit ~= window or #items == 0 then return end
    local recipient = SendMailNameEditBox:GetText()
    if issecretvalue(recipient) or type(recipient) ~= "string" or not recipient:find("%S") then return end
    return table.concat(items, ", ")
end

local function Returned()
    local visit = window
    if not visit or not visit.open then return end
    if visit.pending then Stop("overlap before a terminal signal"); return end
    if visit.attempts >= 8 then Stop("attempt limit"); return end
    visit.attempts = visit.attempts + 1
    visit.pending = "sampling"
    local ok, items = pcall(Sample, visit)
    if visit ~= window then return end
    visit.pending = "reported"
    Report(("return %d: %s"):format(visit.attempts, ok and items or "no eligible snapshot"))
end

frame:SetScript("OnEvent", function(_, event)
    if not window then return end
    if event == "MAIL_SHOW" then
        if window.open then Stop("repeated mailbox opening"); return end
        window.open = true
        Report("mailbox open")
    elseif event == "MAIL_CLOSED" or event == "PLAYER_LEAVING_WORLD" then
        Stop(window.pending and "closed with outstanding attempt" or "closed")
    elseif not window.open then
        return
    elseif event == "SECURE_TRANSFER_CONFIRM_SEND_MAIL" then
        window.confirmation = true
        Report("secure mail confirmation signal")
    elseif event == "SECURE_TRANSFER_CANCEL" and (window.pending or window.confirmation) then
        Stop("secure transfer cancellation signal. Window ended")
    elseif event == "MAIL_FAILED" then
        -- Inbox work can raise this as well, and a send can fail before the post-hook runs.
        Stop("mail failure signal. Window ended")
    elseif event == "MAIL_SEND_SUCCESS" then
        if window.pending == "sampling" then Stop("success before snapshot report"); return end
        if not window.pending then Stop("success without outstanding return"); return end
        window.pending, window.confirmation = nil, nil
        Report(("return %d followed by success signal"):format(window.attempts))
    end
end)

function recorder.ParcelCommand(command)
    if command == "stop" and window then Stop("stopped"); return end
    if command ~= "start" then Report("use /sdrecord parcels start before opening a mailbox, or parcels stop"); return end
    if window then Report("already armed"); return end
    if type(issecretvalue) ~= "function" or type(SendMailFrame_SendMail) ~= "function" then
        Report("stock observer unavailable"); return
    end
    if not hooked then
        hooked = pcall(hooksecurefunc, "SendMailFrame_SendMail", Returned)
        if not hooked then Report("stock observer unavailable"); return end
    end
    local visit = { attempts = 0 }
    for _, event in ipairs(events) do
        if recorder.Register(frame, event) ~= "accepted" then
            Stop("event registration unavailable for " .. event)
            return
        end
    end
    window = visit
    local ok = pcall(function()
        C_Timer.After(120, function() if window == visit then Stop("time limit") end end)
    end)
    if not ok then Stop("timer unavailable"); return end
    Report("armed for one mailbox visit")
end
