-- The inspect channel is shared with Blizzard's Inspect window and other
-- addons. Keep one request at a time and let an outside request take over.
local _, ns = ...
local History = ns.GearHistory
local Capture = {}
ns.GearCapture = Capture

local MIN_REQUEST_GAP = 3
local RECHECK_SECONDS = 60
local INSPECT_TIMEOUT = 5
local ITEM_RETRY = 0.5
local VISIBLE = { visible = true }

local pending, notifying, nextRequest
local wearCandidates, observeWear
local lastWearCheck = setmetatable({}, { __mode = "k" })
local canInspect = type(CanInspect) == "function" and type(NotifyInspect) == "function"
    and type(GetInventoryItemLink) == "function" and type(ClearInspectPlayer) == "function"
    and type(hooksecurefunc) == "function"

-- A feature can request a narrow check for particular equipped items. The
-- shared inspect channel still owns scheduling and range validation.
function Capture.RegisterWearObserver(candidates, observe)
    wearCandidates, observeWear = candidates, observe
end

local function Wanted(guid)
    if wearCandidates then return wearCandidates(guid) end
end

local function InspectOpen()
    return InspectFrame and InspectFrame:IsShown()
        or PlayerSpellsFrame and PlayerSpellsFrame.IsInspecting and PlayerSpellsFrame:IsInspecting()
end

local function Stop(request)
    if pending ~= request then return end
    pending = nil
    if request.automatic and not InspectOpen() then ClearInspectPlayer() end
end

local function Watch(unit, guid, automatic)
    local request = { unit = unit, guid = guid, automatic = automatic }
    pending = request
    nextRequest = ns.Now() + MIN_REQUEST_GAP
    ns.After(INSPECT_TIMEOUT, function() Stop(request) end)
end

local function ReadItems(unit)
    local items = {}
    for slot = History.FIRST_SLOT, History.LAST_SLOT do
        local link = GetInventoryItemLink(unit, slot)
        local icon = GetInventoryItemTexture and GetInventoryItemTexture(unit, slot)
        if ns.IsSecret(link) or ns.IsSecret(icon) then return end
        if type(link) == "string" and link:match("|Hitem:[^|]+|h") then
            if not icon and C_Item and C_Item.GetItemIconByID then
                icon = ns.Plain(C_Item.GetItemIconByID(link))
            end
            items[slot] = { link = link, icon = icon }
        else
            local id = GetInventoryItemID and GetInventoryItemID(unit, slot)
            -- An occupied slot can be known before its full link arrives.
            if ns.IsSecret(id) or id or icon then return end
        end
    end
    if next(items) then return items end
end

local function InCombat()
    return InCombatLockdown and InCombatLockdown()
end

local function MayRequest(now)
    if not canInspect or not ns.ownGUID or ns.dbReadOnly or pending then return end
    return (not nextRequest or now >= nextRequest) and not InspectOpen() and not InCombat()
end

function Capture.Consider(unit, guid)
    local now = ns.Now()
    if not MayRequest(now) then return end
    local wanted = Wanted(guid)
    if not (ns.Diary.IsDiary(guid) or wanted) then return end
    local last = wanted and lastWearCheck[wanted]
    if last and now - last < RECHECK_SECONDS then return end
    local history = History.ForPerson(guid)
    if history and now - history[#history].lastSeen < RECHECK_SECONDS then return end
    if ns.Plain(CanInspect(unit)) ~= true then return end
    if CheckInteractDistance and ns.Plain(CheckInteractDistance(unit, 1)) ~= true then return end

    Watch(unit, guid, true)
    notifying = true
    NotifyInspect(unit)
    notifying = false
    return true
end

-- Revisit visible diary characters and known recipients on the nearby scan.
-- This picks up someone who came into view while the channel was busy.
local scanCursor = 1
function Capture.ScanVisible()
    if not MayRequest(ns.Now()) or (ns.Diary.Count() == 0 and not Wanted()) then return end
    local tokens = { "target", "focus", "mouseover" }
    for _, unit in ipairs(ns.Units.Group()) do tokens[#tokens + 1] = unit end
    for _, unit in ipairs(ns.Units.Plates) do tokens[#tokens + 1] = unit end

    -- Start after the last request so a visible group cannot starve others.
    for offset = 0, #tokens - 1 do
        local index = (scanCursor + offset - 1) % #tokens + 1
        local unit = tokens[index]
        local guid = ns.PlayerGUIDFromUnit(unit, VISIBLE)
        if guid and Capture.Consider(unit, guid) then
            scanCursor = index + 1
            return
        end
    end
end

if canInspect then
    hooksecurefunc("NotifyInspect", function(unit)
        if notifying or not ns.ownGUID or ns.dbReadOnly then return end
        unit = ns.Plain(unit)
        local guid = type(unit) == "string" and ns.PlayerGUIDFromUnit(unit)
        -- Even a request for a stranger owns the channel until it finishes.
        Watch(unit, guid, false)
    end)
    hooksecurefunc("ClearInspectPlayer", function() pending = nil end)

    local function ObserveWorn(unit, person, wanted, items)
        if ns.PlayerGUIDFromUnit(unit, VISIBLE) ~= person then return end
        lastWearCheck[wanted] = ns.Now()
        for slot, item in pairs(items) do
            local id = tonumber(item.link:match("|Hitem:(%d+)"))
            if id and wanted[id] then
                local copy
                if C_TooltipInfo and C_TooltipInfo.GetInventoryItem then
                    local ok, info = pcall(C_TooltipInfo.GetInventoryItem, unit, slot)
                    info = ok and ns.Plain(info)
                    local guid = type(info) == "table" and ns.Plain(info.guid)
                    if type(guid) == "string" and guid:match("^Item%-%w[%w%-]*$") then copy = guid end
                end
                observeWear(person, copy, item.link)
            end
        end
    end

    local function Complete(request, retry)
        if pending ~= request then return end
        local diary = ns.Diary.IsDiary(request.guid)
        local wanted = Wanted(request.guid)
        if InCombat() or not (diary or wanted) or ns.PlayerGUIDFromUnit(request.unit) ~= request.guid then
            Stop(request)
            return
        end

        local items = ReadItems(request.unit)
        if items then
            if wanted then ObserveWorn(request.unit, request.guid, wanted, items) end
            Stop(request)
            if diary then History.Record(request.guid, items) end
        elseif retry then
            ns.After(ITEM_RETRY, function() Complete(request, false) end)
        else
            Stop(request)
        end
    end

    ns.On("INSPECT_READY", function(_, guid)
        guid = ns.SafeGUID(guid)
        if guid and pending and pending.guid == guid then Complete(pending, true) end
    end)

    ns.On("SD_DIARY_ADDED", function(_, guid, unit)
        local function Try(token)
            if ns.PlayerGUIDFromUnit(token, VISIBLE) ~= guid then return nil end
            Capture.Consider(token, guid)
            return true
        end
        if Try(unit) or Try("target") or Try("focus") or Try("mouseover") then return end
        if ns.Units.Each(ns.Units.Group(), Try) then return end
        ns.Units.Each(ns.Units.Plates, Try)
    end)

    ns.On("PLAYER_LEAVING_WORLD", function()
        if pending then Stop(pending) end
    end)
    ns.RegisterStore("pending gear inspection", function(guid)
        if pending and (not guid or pending.guid == guid) then Stop(pending) end
    end)
end
