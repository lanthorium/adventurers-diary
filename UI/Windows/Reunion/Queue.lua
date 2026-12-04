-- The reunion toasts' queue (REU-1, REU-2, REU-5): one card shows at a
-- time, for TOAST_SECONDS, longer while the mouse is on it.
--
-- REU-2: nothing appears in combat. Toasts wait in a queue and the queue
-- moves on PLAYER_REGEN_ENABLED. When a fight starts, a visible nearby
-- card is done and other cards go back in line. One toast shows at a time; a raid full of
-- friends would otherwise bury the screen, so the queue is capped and the
-- overflow becomes one "and N more" toast at the end.
--
-- Here: showing a card and putting it away (Display, Dismiss, Hover), the
-- combat gate (InCombat, Pump), forgetting (PRV-3), and the entry point,
-- ns.UI.Reunion, with the SD_REUNION handler that calls it. The card is
-- UI/Windows/Reunion/Toast.lua, which lists the state shared on
-- ns.UI.Toast; its words Words.lua's; placing it Placing.lua's.

local addonName, ns = ...

local Toast = ns.UI.Toast
local Slot = ns.UI.NotificationSlot

local TOAST_SECONDS = 7
-- While the mouse is on it the card stays; once it leaves a card that is
-- past its time, the card goes this much later.
local LINGER_SECONDS = 1.5
local MAX_QUEUE = 5

--------------------------------------------------------------------------
-- Showing
--------------------------------------------------------------------------

local Pump

local function Dismiss()
    Toast.showing, Toast.overdue = nil, false
    if Toast.toast then Toast.toast:Hide() end
    Slot.Release("reunion")
    Pump()
end
Toast.Dismiss = Dismiss

local function Hover(over)
    Toast.hovered = over
    if over or not Toast.overdue then return end
    local shown = Toast.shown
    C_Timer.After(LINGER_SECONDS, function()
        if Toast.showing and Toast.shown == shown and not Toast.hovered then Dismiss() end
    end)
end
Toast.Hover = Hover

local function Display(snap)
    Toast.toast = Toast.toast or Toast.Build()
    local toast = Toast.toast
    Toast.showing, Toast.overdue = snap, false
    -- This showing's own number, for its timers: a card put back in the
    -- queue comes again as the same snapshot, and a timer left from its
    -- first showing must not take it for its own and put it away early.
    Toast.shown = (Toast.shown or 0) + 1
    local shown = Toast.shown

    toast:Show()
    toast:Raise()
    toast:Fill(snap)
    toast.view:Show()

    C_Timer.After(TOAST_SECONDS, function()
        if not Toast.showing or Toast.shown ~= shown then return end
        if Toast.hovered then Toast.overdue = true else Dismiss() end
    end)
end

local function InCombat()
    return (InCombatLockdown and InCombatLockdown())
        or (UnitAffectingCombat and ns.Plain(UnitAffectingCombat("player")))
end
Toast.InCombat = InCombat

Pump = function()
    if Toast.showing or Toast.placing or InCombat() then return end
    if #Toast.queue == 0 and Toast.more == 0 then return end
    if not Slot.Take("reunion") then return end

    local snap = table.remove(Toast.queue, 1)
    if not snap and Toast.more > 0 then
        snap = { more = Toast.more, reason = Toast.moreReason }
        Toast.more, Toast.moreReason = 0, nil
    end
    if snap then Display(snap) end
end
Toast.Pump = Pump

ns.On("SD_NOTIFICATION_SLOT_FREE", function(_, owner)
    if owner ~= "reunion" then Pump() end
end)

ns.On("PLAYER_REGEN_ENABLED", function() Pump() end)

-- Hide the current card during combat. Nearby cards already shown stay
-- dismissed. Other cards return to the front even at MAX_QUEUE, and an
-- overflow card that returns goes back into the count to stay last.
ns.On("PLAYER_REGEN_DISABLED", function()
    local snap = Toast.showing
    if not snap then return end
    Toast.showing, Toast.overdue, Toast.hovered = nil, false, false
    Toast.toast:Hide()
    if snap.reason ~= "nearby" then
        if snap.more then
            Toast.more = Toast.more + snap.more
            Toast.moreReason = (Toast.moreReason == nil or Toast.moreReason == snap.reason) and snap.reason or "mixed"
        else
            table.insert(Toast.queue, 1, snap)
        end
    end
    Slot.Release("reunion")
end)

--------------------------------------------------------------------------
-- Forgetting
--------------------------------------------------------------------------

-- PRV-3: a toast still waiting to show a forgotten person goes, and so does
-- one showing them now. Their cooldown stamp is Core/Reunions.lua's store.
ns.RegisterStore("toasts", function(guid)
    if guid == nil then Toast.more, Toast.moreReason = 0, nil end

    local queue = Toast.queue
    for i = #queue, 1, -1 do
        if guid == nil or queue[i].guid == guid then table.remove(queue, i) end
    end
    local showing = Toast.showing
    if showing and (guid == nil or showing.guid == guid) then Dismiss() end
end)

--------------------------------------------------------------------------
-- Entry point
--------------------------------------------------------------------------

local function AlreadyQueued(guid)
    -- Without a cooldown (a foe, settings.foeToastsUncooled) a nameplate
    -- at the edge of range comes and goes: one toast per person in line.
    local showing, queue = Toast.showing, Toast.queue
    if showing and showing.guid == guid then return true end
    for i = 1, #queue do
        if queue[i].guid == guid then return true end
    end
end

local function Enqueue(snap, greetedAt)
    local guid, reason = snap.guid, snap.reason
    if AlreadyQueued(guid) then return end
    ns.Reunions.Greet(guid, greetedAt)
    local queue = Toast.queue
    if #queue >= MAX_QUEUE then
        Toast.more = Toast.more + 1
        Toast.moreReason = (Toast.moreReason == nil or Toast.moreReason == reason) and reason or "mixed"
    else
        queue[#queue + 1] = snap
    end
    Pump()
end

-- Hold the pre-join snapshot only when an observed return has a chance
-- to become a saved reunion. The original queue is used on release.
function ns.UI.Reunion(guid, reason, request)
    reason = reason or "group"
    local now = ns.Now()
    guid = ns.Reunions.Due(guid, reason, now)
    if not guid or AlreadyQueued(guid) then return end
    local snap = Toast.Snapshot(guid, reason)
    if not snap then return end
    snap.at = now
    if request and request.defer then
        request.release = function()
            if ns.Diary.IsDiary(guid) and ns.Reunions.Due(guid, reason) then Enqueue(snap, now) end
        end
    else
        Enqueue(snap, now)
        if request then request.ordinary = true end
    end
end

-- The foe alert's sound, for the Sounds settings to play as a sample too.
function Toast.PlayFoeAlert()
    ns.Style.PlaySound("foeAlert", "Master")
end

-- Capture says who; this file decides whether that is worth a toast, and
-- Core/Reunions.lua whether it is a foe worth a warning.
ns.On("SD_REUNION", function(_, guid, reason, request)
    if reason == "nearby" then
        if ns.Reunions.FoeAlert(guid) then Toast.PlayFoeAlert() end
        if request and request.continuingNearby then return end
    end
    ns.UI.Reunion(guid, reason, request)
end)

-- For the smoke test.
function ns.UI.ReunionShowing()
    return Toast.showing
end
