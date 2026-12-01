-- Read completed auction invoices during the mailbox visit, before the
-- proceeds or purchased items are collected.
local _, ns = ...
local Journey, Plain = ns.Journey, ns.Plain
local SALES, PURCHASES = ns.AuctionSales.list, ns.AuctionSales.purchases
local LISTS = { SALES, PURCHASES }
local EXPIRY_DRIFT = 5
local open = false

local function Positive(value)
    value = Plain(value)
    return type(value) == "number" and value > 0 and value < math.huge and value or nil
end

local function Integer(value)
    value = Positive(value)
    return value and value % 1 == 0 and value or nil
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
local function Match(receipts, used, invoice)
    local best, distance
    for _, saved in ipairs(receipts or {}) do
        if not used[saved] and saved.gross == invoice.gross and saved.payout == invoice.payout
            and saved.quantity == invoice.quantity then
            local gap = math.abs(saved.expires - invoice.expires)
            if gap <= EXPIRY_DRIFT and (not distance or gap < distance) then
                best, distance = saved, gap
                if gap == 0 then break end
            end
        end
    end
    if best then used[best] = true end
    return best
end

local function Scan()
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
        if receipt and not Match(known[list][receipt.item], used, receipt) then
            if list == SALES and receipt.quantity then
                receipt.unitPrice, receipt.priceSource = Price(receipt.item)
            end
            Journey.Append(j, list, receipt, {})
            ns.Sittings.Note(j, now)
        end
    end
end

local function Close()
    open = false
end

ns.On("MAIL_SHOW", function()
    open = true
    Scan()
end)
ns.On("MAIL_INBOX_UPDATE", Scan)
ns.On("MAIL_CLOSED", Close)
ns.On("PLAYER_LEAVING_WORLD", Close)
