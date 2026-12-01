-- Only finalized records enter this queue. Combat and world transitions
-- can end a presentation, but never put it back in the queue.
local _, ns = ...
local Memory, UI = ns.Memorable, ns.UI
local Slip, Slot = UI.MemorableSlip, UI.NotificationSlot
local Queue = {}
UI.MemorableQueue = Queue

local SLOT = "memorable"
local order = { permanent = 1, chapter = 2, relationship = 3, discovery = 4 }
local pending, active, generation = {}, nil, 0
local settled, combat, cinematic, loading = false, false, false, false
local safeSince, safeKind
local pumping = false

local function Read(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, value, extra = pcall(fn, ...)
    if ok then return ns.Plain(value), ns.Plain(extra) end
end

local function SafeKind()
    if not settled or loading or cinematic or combat then return nil end
    if Read(InCombatLockdown) ~= false or Read(UnitIsDeadOrGhost, "player") ~= false
        or Read(UnitOnTaxi, "player") ~= false or Read(IsFalling) ~= false then return nil end
    if CinematicFrame and Read(CinematicFrame.IsShown, CinematicFrame) ~= false then return nil end
    if MovieFrame and Read(MovieFrame.IsShown, MovieFrame) ~= false then return nil end
    local inside, kind = Read(IsInInstance)
    if inside == false then return "world" end
    if inside ~= true or kind ~= "party" then return nil end
    local encounter = C_InstanceEncounter and C_InstanceEncounter.IsEncounterInProgress
    if Read(encounter) == false then return "party" end
end

local function Ready(now)
    local kind = SafeKind()
    if kind ~= safeKind then
        safeKind, safeSince = kind, kind and now or nil
    end
    if not kind then return false end
    return now - safeSince >= (kind == "party" and 5 or 3)
end

local function Better(a, b)
    if a.priority ~= b.priority then return order[a.priority] < order[b.priority] end
    if a.occurredAt ~= b.occurredAt then return a.occurredAt < b.occurredAt end
    return a.noticeID < b.noticeID
end

local function Stop()
    local was = active
    active = nil
    if was then
        if was.inline then Slip.HideInline() else Slip.Hide() end
        if not was.inline then Slot.Release(SLOT) end
    end
end

local function Report(err)
    if geterrorhandler then geterrorhandler()(err) end
end

local function ProtectedStop()
    local ok, err = pcall(Stop)
    Slot.Release(SLOT)
    if not ok then Report(err) end
end

local function Present(notice, view, inline)
    if not inline and not Slot.Take(SLOT) then return false end
    local state = { notice = notice, inline = inline }
    active = state
    local function Done()
        if active == state then ProtectedStop() end
    end
    local function CanPlay()
        return active == state and (notice.preview or ns.Setting("memorableEntries"))
            and ns.Setting("memorableSound") and SafeKind() ~= nil
            and (notice.preview or Ready(GetTime()))
            and (notice.preview or not Slip.JournalOpen()) and Memory.Resolve(notice) ~= nil
    end
    local duration = math.min(12, math.max(7, ns.PositiveSetting("memorableReadTime")))
    local flat = ns.Setting("flatSheets") or not ns.Setting("memorableMotion")
    local ok, shown
    if inline then
        ok, shown = pcall(Slip.ShowInline, notice, view, duration, Done)
    else
        ok, shown = pcall(Slip.Show, notice, view, duration, flat, CanPlay, Done)
    end
    if not ok or not shown then
        ProtectedStop()
        if not ok then Report(shown) end
        return false
    end
    return true
end

local Pump
local function Wake(delay)
    generation = generation + 1
    local token = generation
    if not (C_Timer and C_Timer.After) then return end
    C_Timer.After(delay, function()
        if generation == token then Pump() end
    end)
end

local function Step()
    local now = GetTime()
    local safe = Ready(now)
    if active and (not (safe or (active.notice.preview and SafeKind())) or not Memory.Resolve(active.notice)) then
        ProtectedStop()
    end
    for i = #pending, 1, -1 do
        local notice = pending[i]
        if now >= notice.expiresOn or Memory.FamilyLimited(notice) or not Memory.Resolve(notice) then
            table.remove(pending, i)
        end
    end
    if not active and safe and #pending > 0 then
        local notice = pending[1]
        if now >= notice.readyAt and Memory.PacingDelay(notice.ownerGUID) <= 0 then
            local inline = Slip.JournalOpen()
            if inline or Slot.HeldBy() then
                table.remove(pending, 1)
                if Present(notice, Memory.Resolve(notice), inline) then
                    Memory.Started(notice)
                end
            end
        end
    end
    if active or #pending > 0 then
        Wake(0.25)
    else
        safeSince, safeKind = nil, nil
    end
end

Pump = function()
    if pumping then return end
    pumping = true
    local ok, err = pcall(Step)
    pumping = false
    if not ok then
        ProtectedStop()
        Report(err)
    end
end

ns.On("SD_MEMORY_COMMITTED", function(_, notice)
    if not ns.Setting("memorableEntries") then return end
    if notice.causeKey then
        for i, older in ipairs(pending) do
            if older.causeKey == notice.causeKey then
                if not Better(notice, older) then return end
                table.remove(pending, i)
                break
            end
        end
    end
    pending[#pending + 1] = notice
    table.sort(pending, Better)
    if #pending > 3 then table.remove(pending) end
    Pump()
end)

local function Unsafe()
    safeSince, safeKind = nil, nil
    ProtectedStop()
    Pump()
end

ns.On("PLAYER_LEAVING_WORLD", function()
    settled = false
    Unsafe()
end)
ns.On("PLAYER_ENTERING_WORLD", function()
    settled = false
    Unsafe()
end)
ns.On("LOADING_SCREEN_ENABLED", function()
    loading = true
    Unsafe()
end)
ns.On("LOADING_SCREEN_DISABLED", function()
    loading = false
    Pump()
end)
ns.On("ZONE_CHANGED_NEW_AREA", function()
    Unsafe()
end)
ns.On("SD_WORLD_SETTLED", function()
    settled = true
    Pump()
end)
ns.On("PLAYER_REGEN_DISABLED", function()
    combat = true
    Unsafe()
end)
ns.On("PLAYER_REGEN_ENABLED", function()
    combat = false
    -- Begin the continuous safety interval at the explicit combat end.
    Pump()
end)
ns.On("CINEMATIC_START", function()
    cinematic = true
    Unsafe()
end)
ns.On("CINEMATIC_STOP", function()
    cinematic = false
    Pump()
end)
ns.On("PLAYER_DEAD", Unsafe)
ns.On("PLAY_MOVIE", Unsafe)
ns.On("ENCOUNTER_START", Unsafe)
ns.On("SD_NOTIFICATION_SLOT_FREE", Pump)
ns.On("SD_NOTIFICATION_PLACEMENT_REQUESTED", function()
    if active and not active.inline then
        local wasPumping = pumping
        pumping = true
        ProtectedStop()
        pumping = wasPumping
    end
end)
ns.On("SD_MEMORABLE_JOURNAL_CHANGED", function()
    if active and not active.notice.preview then
        if active.inline and not Slip.JournalOpen() then
            ProtectedStop()
        elseif not active.inline and Slip.JournalOpen() then
            local notice = active.notice
            local view = Memory.Resolve(notice)
            -- The floating notice already accounted for pacing. Its journal
            -- link may remain available without starting the writing again.
            pumping = true
            ProtectedStop()
            if view and Ready(GetTime()) then Present(notice, view, true) end
            pumping = false
        end
    end
    Pump()
end)
ns.On("SD_MEMORABLE_INVALIDATED", function(_, guid, all)
    if all then pending = {} end
    if guid then
        for i = #pending, 1, -1 do
            if Memory.Involves(pending[i], guid) then table.remove(pending, i) end
        end
    end
    if active and (all or (guid and Memory.Involves(active.notice, guid))) then ProtectedStop() end
    Pump()
end)
ns.On("SD_DIARY_CHANGED", Memory.Invalidate)
ns.On("SD_SETTING_CHANGED", function(_, key, value)
    if key == "memorableEntries" and not value then
        pending = {}
        ProtectedStop()
    elseif key == "memorableSound" and not value then
        Slip.CancelAudio()
    elseif (key == "flatSheets" and value) or (key == "memorableMotion" and not value) then
        Slip.MotionOff()
    end
end)

function Queue.Preview()
    if active or not SafeKind() or not Slot.HeldBy() then return false end
    local notice = { preview = true, ownerGUID = ns.ownGUID, occurredAt = ns.Now() }
    if not Present(notice, Memory.Resolve(notice), false) then return false end
    Pump()
    return true
end
