-- Sources of currently held non-equipment items belong to the character,
-- outside the diary's permanent equipment history.
local _, ns = ...
local Upgrades = ns.Upgrades
local held, ready, bankOpen, bankClosing, trading, queued

local function Quantity(info)
    local count = ns.Plain(info.stackCount)
    if type(count) == "number" and count >= 1 and count % 1 == 0 then return count end
end

local function Scan(bag, copies, banked, required)
    local size = ns.Plain(C_Container.GetContainerNumSlots(bag))
    if type(size) ~= "number" or (required and size == 0) then return end
    for slot = 1, size do
        local raw = C_Container.GetContainerItemInfo(bag, slot)
        if ns.IsSecret(raw) then return end
        if raw then
            local key, id = Upgrades.Key(ns.Plain(raw.hyperlink))
            if not key then return end
            local equippable = ns.Plain(C_Item.IsEquippableItem(id))
            if equippable == nil then return end
            if not equippable then
                local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
                local guid = ns.Plain(C_Item.GetItemGUID(loc))
                local count = Quantity(raw)
                if not (type(guid) == "string" and guid:match("^Item%-") and count) then return end
                copies[guid] = { key = key, count = count, banked = banked }
            end
        end
    end
    return size
end

local function Snapshot()
    if not (C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerItemInfo
        and C_Item and C_Item.IsEquippableItem and C_Item.GetItemGUID
        and ItemLocation and ItemLocation.CreateFromBagAndSlot) then return end
    local cursor = GetCursorInfo and GetCursorInfo()
    if ns.IsSecret(cursor) or cursor == "item" or trading then return end

    local copies = {}
    if not Scan(0, copies, nil, true) then return end
    local lastBag = NUM_BAG_SLOTS or 4
    for bag = 1, lastBag do
        if not Scan(bag, copies) then return end
    end
    local bags = Enum and Enum.BagIndex
    if bags then
        for _, bag in ipairs({ "ReagentBag", "Keyring" }) do
            local id = bags[bag]
            if id and (id < 0 or id > lastBag) and not Scan(id, copies) then return end
        end
    end
    if bankOpen then
        local ids, purchased = Upgrades.BankContainers()
        local bankRead
        for _, bag in ipairs(ids) do
            local size = Scan(bag, copies, true, purchased[bag])
            if not size then return end
            bankRead = bankRead or size > 0
        end
        if not bankRead then return end
    end
    return copies
end

local function Read()
    local saved = ns.InventoryOriginsSaved()
    if not (ready and ns.ownGUID and saved) then return end
    local copies = Snapshot()
    if not copies then return end
    local before = held
    held = copies

    if before and not bankOpen then
        -- Bank contents are unreadable away from the bank. Carry the
        -- last observed copies until the next successful bank read.
        for guid, copy in pairs(before) do
            if (copy.banked or bankClosing) and not copies[guid] then
                copy.banked, copies[guid] = true, copy
            end
        end
    end
    bankClosing = nil
    for guid, entry in pairs(saved) do
        local copy = copies[guid]
        if copy then
            if copy.key ~= entry.key or copy.count > entry.count then
                saved[guid] = nil
            else
                entry.count, entry.banked = copy.count, copy.banked
            end
        elseif bankOpen or not entry.banked then
            saved[guid] = nil
        end
    end
    if not before then return true end

    local delta, added = {}, {}
    for _, copy in pairs(before) do
        delta[copy.key] = (delta[copy.key] or 0) - copy.count
    end
    for guid, copy in pairs(copies) do
        delta[copy.key] = (delta[copy.key] or 0) + copy.count
        local previous = before[guid]
        if previous then
            if copy.key == previous.key and copy.count <= previous.count then copy.arrival = previous.arrival end
        elseif not bankOpen then
            added[copy.key] = added[copy.key] == nil and guid or false
        end
    end
    local now = ns.Now()
    for key, guid in pairs(added) do
        local copy = guid and copies[guid]
        if copy and delta[key] == copy.count then
            copy.arrival = Upgrades.InventoryArrived(guid, key, copy.count, now)
        end
    end
    return true
end

function Upgrades.InventoryArrivalPresent(guid, arrival)
    local copy = held and held[guid]
    return copy and copy.arrival == arrival
end

function Upgrades.SaveInventoryOrigin(guid, source)
    local copy, saved = held[guid], ns.InventoryOriginsSaved()
    saved[guid] = { key = copy.key, count = copy.count, banked = copy.banked, source = source }
end

function Upgrades.InventoryOrigin(guid, key, bag, slot)
    local saved = ns.InventoryOriginsSaved()
    local entry = bag and key and saved and saved[guid]
    if not entry or entry.key ~= key then return end
    local info = ns.Plain(C_Container.GetContainerItemInfo(bag, slot))
    local count = type(info) == "table" and Quantity(info)
    if count and count <= entry.count then return entry.source end
end

local function QueueRead()
    if queued then return end
    queued = true
    C_Timer.After(0, function()
        queued = nil
        Read()
    end)
end

ns.On("SD_WORLD_SETTLED", function()
    ready = true
    Read()
end)
ns.On("BAG_UPDATE_DELAYED", Read)
ns.On("BAG_UPDATE", function() if bankOpen then QueueRead() end end)
ns.On("BANKFRAME_OPENED", function()
    bankOpen = true
    QueueRead()
end)
ns.On("PLAYERBANKSLOTS_CHANGED", function() if bankOpen then QueueRead() end end)
ns.On("BANKFRAME_CLOSED", function()
    -- The last update and close can arrive in the same frame. If the bank
    -- has already gone unreadable, hold missing copies for its next read.
    if bankOpen and not Read() then bankClosing = true end
    bankOpen = nil
    QueueRead()
end)
ns.On("TRADE_SHOW", function() trading = true end)
ns.On("TRADE_CLOSED", function()
    trading = nil
    QueueRead()
end)
if C_EventUtils and C_EventUtils.IsEventValid and ns.Plain(C_EventUtils.IsEventValid("CURSOR_CHANGED")) == true then
    ns.On("CURSOR_CHANGED", QueueRead)
end
ns.On("PLAYER_LOGOUT", Read)
ns.RegisterStore("inventory origins", function(guid)
    if guid then return end
    held = nil
    local saved = ns.InventoryOriginsSaved()
    if saved then for copy in pairs(saved) do saved[copy] = nil end end
end)
