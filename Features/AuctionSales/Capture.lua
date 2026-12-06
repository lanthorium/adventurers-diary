-- Read completed auction invoices during the mailbox visit, before the
-- proceeds or purchased items are collected.
local _, ns = ...
local Journey, Plain = ns.Journey, ns.Plain
local SALES, PURCHASES = ns.AuctionSales.list, ns.AuctionSales.purchases
local LISTS = { SALES, PURCHASES }
local EXPIRY_DRIFT = 5
local open = false
local visible, pending = {}, {}
local COLLECTION_WINDOW = 5

local function Positive(value)
    value = Plain(value)
    return type(value) == "number" and value > 0 and value < math.huge and value or nil
end

local function Integer(value)
    value = Positive(value)
    return value and value % 1 == 0 and value or nil
end

local function BagCount(itemID)
    if not (C_Item and C_Item.GetItemCount) then return end
    local ok, count = pcall(C_Item.GetItemCount, itemID, false, false, false)
    count = ok and Plain(count)
    if count == 0 then return 0 end
    return Integer(count)
end

local function Attachment(index, slot, receipt)
    if not GetInboxItem then return end
    local name, itemID, _, count = GetInboxItem(index, slot)
    if Plain(name) == receipt.item and Integer(count) == receipt.quantity then return Integer(itemID) end
end

local function Quote(get, ...)
    if type(get) ~= "function" then return end
    local ok, price = pcall(get, ...)
    price = ok and Positive(price)
    return price and math.floor(price + 0.5) or nil
end

-- The Forever Auctioneer fork accepts a string item ID for stackable
-- items without variants. Its numeric conversion can look up the wrong key.
local function AuctioneerHistory(provider, itemID)
    local stats = provider:Statistics(tostring(itemID))
    local history = stats and stats["Stats:OverTime"]
    if history then return history:Best() end
end

local function Price(item)
    if not (C_Item and C_Item.GetItemInfo) then return end
    local ok, name, link, _, _, _, _, _, stack = pcall(C_Item.GetItemInfo, item)
    if not ok then return end
    link = Plain(link)
    if Plain(name) ~= item or type(link) ~= "string" then return end
    local itemID = tonumber(link:match("|Hitem:(%d+):"))
    if not itemID then return end

    if Auctioneer and type(Auctioneer.Statistics) == "function" and (Integer(stack) or 0) > 1 then
        local price = Quote(AuctioneerHistory, Auctioneer, itemID)
        if price and price > 0 then return price, "auctioneerHistory" end
    end
    local market = AucAdvanced and AucAdvanced.API
    local price = market and Quote(market.GetMarketValue, link)
    if price and price > 0 then return price, "auctioneer" end

    local scans = Auctionator and Auctionator.API and Auctionator.API.v1
    price = scans and Quote(scans.GetAuctionPriceByItemLink, ns.addonName, link)
    if price and price > 0 then return price, "auctionator" end
end

local function Receipt(index, now)
    local _, _, _, _, payout, _, left = GetInboxHeaderInfo(index)
    left = Positive(left)
    if not left then return end
    local kind, item, _, bid, _, _, _, _, _, _, quantity = GetInboxInvoiceInfo(index)
    kind, item, bid = Plain(kind), Plain(item), Integer(bid)
    local list = kind == "buyer" and PURCHASES or kind == "seller" and SALES
    if not (list and bid) or type(item) ~= "string" or item == "" then return end
    local receipt = { t = now, item = item, gross = bid, quantity = Integer(quantity),
        expires = math.floor(now + left * ns.DAY + 0.5) }
    if list == SALES then
        receipt.payout = Integer(payout)
        if not receipt.payout then return end
    end
    return receipt, list
end

-- Inbox indices change when mail is collected. Match each visible letter
-- to one saved receipt by its amounts and estimated expiration. A little
-- clock drift is allowed, and identical letters in one inbox each count.
local function Match(receipts, used, invoice, attachment)
    local best, distance
    for _, saved in ipairs(receipts or {}) do
        if not used[saved] and saved.gross == invoice.gross and saved.payout == invoice.payout
            and saved.quantity == invoice.quantity then
            local gap = math.abs(saved.expires - invoice.expires)
            local uncollected = attachment and best and best.collectedAt and not saved.collectedAt
            if gap <= EXPIRY_DRIFT and (not distance or gap < distance or gap == distance and uncollected) then
                best, distance = saved, gap
                if gap == 0 and not (attachment and saved.collectedAt) then break end
            end
        end
    end
    if best then used[best] = true end
    return best
end

local function Scan()
    visible = {}
    if not (open and GetInboxNumItems and GetInboxHeaderInfo and GetInboxInvoiceInfo) then return end
    local j = Journey.Kept()
    local count = j and Integer(GetInboxNumItems())
    if not count then return end
    local now = ns.Now()
    local known, used = {}, {}
    for _, list in ipairs(LISTS) do
        local byItem = {}
        known[list] = byItem
        for _, saved in ipairs(Journey.Range(j, list, now - 31 * ns.DAY, now + 1)) do
            if saved.expires and saved.expires >= now - EXPIRY_DRIFT then
                local receipts = ns.ListFor(byItem, saved.item)
                receipts[#receipts + 1] = saved
            end
        end
    end
    for i = 1, count do
        local receipt, list = Receipt(i, now)
        if receipt then
            local attachment = list == PURCHASES and Attachment(i, 1, receipt)
            local saved = Match(known[list][receipt.item], used, receipt, attachment)
            if not saved then
                if list == SALES and receipt.quantity then
                    receipt.unitPrice, receipt.priceSource = Price(receipt.item)
                end
                saved = Journey.Append(j, list, receipt, {})
                ns.Sittings.Note(j, now)
            end
            if list == PURCHASES then visible[i] = saved end
        end
    end
end

local function Collect(index, slot)
    index = Integer(index)
    local saved = index and visible[index]
    if open and saved and saved.collectedAt then
        Scan()
        saved = visible[index]
    end
    if not (open and saved and saved.quantity and not saved.collectedAt) then return end
    local now = ns.Now()
    local receipt, list = Receipt(index, now)
    if list ~= PURCHASES or receipt.item ~= saved.item or not Match({ saved }, {}, receipt) then return end
    local itemID
    if slot then
        itemID = Attachment(index, slot, saved)
    else
        -- One auction invoice describes one stack. If the attachment is
        -- ambiguous, the invoice still establishes the price paid.
        for i = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
            local id = Attachment(index, i, saved)
            if id then
                if itemID then return end
                itemID = id
            end
        end
    end
    local j = Journey.Kept()
    local before = itemID and BagCount(itemID)
    if not (j and before) then return end
    local batch = pending[itemID]
    if not batch or batch.journey ~= j or now - batch.at > COLLECTION_WINDOW then
        batch = { journey = j, before = before, quantity = 0, at = now, receipts = {} }
        pending[itemID] = batch
    end
    if not batch.receipts[saved] then
        batch.receipts[saved] = now
        batch.quantity = batch.quantity + saved.quantity
    end
end

local function ConfirmCollections()
    if not next(pending) then return end
    local j, now = Journey.Kept(), ns.Now()
    for itemID, batch in pairs(pending) do
        local count = batch.journey == j and now - batch.at <= COLLECTION_WINDOW and BagCount(itemID)
        local gained = count and count - batch.before
        if gained == batch.quantity then
            for receipt, requestAt in pairs(batch.receipts) do
                receipt.itemID, receipt.collectionRequestedAt, receipt.collectedAt = itemID, requestAt, now
                Journey.Revise(j, PURCHASES, receipt)
            end
        end
        if not gained or gained < 0 or gained >= batch.quantity then pending[itemID] = nil end
    end
end

local function Close()
    open = false
    visible = {}
end

ns.On("MAIL_SHOW", function()
    open = true
    Scan()
end)
ns.On("MAIL_INBOX_UPDATE", Scan)
ns.On("MAIL_CLOSED", Close)
ns.On("BAG_UPDATE_DELAYED", ConfirmCollections)
ns.On("PLAYER_LEAVING_WORLD", function()
    Close()
    pending = {}
end)
ns.On("SD_SETTING_CHANGED", function(_, key)
    if key == "keepRoute" then pending = {} end
end)
ns.On("PLAYER_LOGIN", function()
    if type(hooksecurefunc) ~= "function" then return end
    if type(TakeInboxItem) == "function" then hooksecurefunc("TakeInboxItem", Collect) end
    if type(AutoLootMailItem) == "function" then
        hooksecurefunc("AutoLootMailItem", function(index) Collect(index) end)
    end
end)
