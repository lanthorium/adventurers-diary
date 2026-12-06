local _, ns = ...
local WorldMoments = ns.WorldMoments
local JANG, STRANGLETHORN, TASTYFISH = 15078, 1434, 19807
local SETTLE = 3

-- These bind-on-pickup pouches are sold by Jang for fish. The separate
-- Extravagant Extravaganza Coin is a prize from the winning quest.
local COST = { [276278] = 1, [276279] = 5, [276280] = 10 }
local merchant

local function BagCount(item)
    local read = C_Item and C_Item.GetItemCount
    local count = read and ns.Plain(read(item))
    if type(count) == "number" and count >= 0 and count % 1 == 0 then return count end
end

local function Inventory()
    local counts = { fish = BagCount(TASTYFISH) }
    if counts.fish == nil then return end
    for item in pairs(COST) do
        local count = BagCount(item)
        if count == nil then return end
        counts[item] = count
    end
    return counts
end

ns.On("MERCHANT_SHOW", function()
    merchant = nil
    local journey = WorldMoments.Live()
    if not journey or ns.NpcID(ns.Plain(UnitGUID("npc"))) ~= JANG then return end
    local where = WorldMoments.Where()
    if where.mapID == STRANGLETHORN then
        merchant = { journey = journey, where = where, inventory = Inventory() }
    end
end)

ns.On("MERCHANT_CLOSED", function()
    local visit = merchant
    if not visit then return end
    visit.closedAt = ns.Now()
    ns.After(SETTLE, function() if merchant == visit then merchant = nil end end)
end)

ns.On("BAG_UPDATE_DELAYED", function()
    local visit = merchant
    if not visit then return end
    local now = ns.Now()
    if WorldMoments.Live() ~= visit.journey or visit.closedAt and now - visit.closedAt > SETTLE then
        merchant = nil
        return
    end
    local before, after = visit.inventory, Inventory()
    if not before or not after or visit.pending and now - visit.pending.at > SETTLE then
        visit.inventory, visit.pending = after, nil
        return
    end
    local paid, cost, removed = before.fish - after.fish, 0, false
    for item, price in pairs(COST) do
        local gained = after[item] - before[item]
        cost = cost + gained * price
        removed = removed or gained < 0
    end
    if paid < 0 or removed or (paid > 0 and paid == cost) then
        visit.inventory, visit.pending = after, nil
        if paid > 0 and paid == cost and not removed then
            WorldMoments.FishingCashOut(visit.journey, now, visit.where, paid, after.fish)
        end
    elseif (paid > 0 or cost > 0) and not visit.pending then
        -- The debit and receipt can arrive in separate bag updates.
        local pending = { at = now }
        visit.pending = pending
        ns.After(SETTLE, function()
            if merchant == visit and visit.pending == pending then
                visit.inventory, visit.pending = Inventory(), nil
            end
        end)
    end
end)

for _, event in ipairs({ "PLAYER_LEAVING_WORLD", "TRADE_SHOW", "MAIL_SHOW", "BANKFRAME_OPENED" }) do
    ns.On(event, function() merchant = nil end)
end
