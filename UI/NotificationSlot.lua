-- The reunion card and Fresh Ink share one place on the screen.
local _, ns = ...

local Slot = {}
ns.UI.NotificationSlot = Slot

local owner

function Slot.Take(requester)
    if owner and owner ~= requester then return false end
    owner = requester
    return true
end

function Slot.HeldBy(requester)
    return owner == requester
end

function Slot.Release(requester)
    if owner ~= requester then return end
    owner = nil
    ns.Fire("SD_NOTIFICATION_SLOT_FREE", requester)
end
