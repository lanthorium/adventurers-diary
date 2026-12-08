local T = ...
local mock, Check, Eq = T.mock, T.Check, T.Eq
local mailbox, expires = {}, 0
local function Link(id, name)
    return ("|Hitem:%d::::::::|h[%s]|h"):format(id, name)
end

GetInboxNumItems = function() return #mailbox end
GetInboxHeaderInfo = function(index)
    return nil, nil, nil, nil, mailbox[index].payout, nil, (expires - mock.now) / T.DAY
end
GetInboxInvoiceInfo = function(index)
    local letter = mailbox[index]
    return letter.kind, letter.name, nil, letter.price, nil, nil, nil, nil, nil, nil, letter.count
end
GetInboxItem = function(index, slot)
    local letter = mailbox[index]
    if slot == 1 and letter.attachment then return letter.name, letter.attachment, nil, letter.count end
end

local recipes = {
    [2330] = { 118, "Minor Healing Potion", "Alchemy", 171, { 765, 3371 } },
    [2538] = { 2679, "Charred Wolf Meat", "Cooking", 185, { 2672, 3371 } },
}
C_TradeSkillUI = {
    GetRecipeInfo = function(id) return { name = recipes[id][2] } end,
    GetRecipeOutputItemData = function(id) return { itemID = recipes[id][1] } end,
    GetProfessionInfoByRecipeID = function(id)
        return { professionName = recipes[id][3], professionID = recipes[id][4] }
    end,
    GetRecipeSchematic = function(id)
        local reagents = recipes[id][5]
        return { reagentSlotSchematics = {
            { required = true, reagents = { { itemID = reagents[1] } } },
            { required = true, reagents = { { itemID = reagents[2] } } },
            { required = false, reagents = { { itemID = 2447 } } },
        } }
    end,
}

local ns = T.Boot()
local Diary = ns.UI.YourDiary
local start = ns.DayStart(mock.now) + 36000
mock.now = start - T.DAY
mock.fire("PLAYER_ENTERING_WORLD")
local journey = ns.Journey.Kept()
local function Craft(id)
    local recipe = recipes[id]
    mock.fire("TRADE_SKILL_CRAFT_BEGIN", id)
    mock.fire("TRADE_SKILL_ITEM_CRAFTED_RESULT", { itemID = recipe[1], hyperlink = Link(recipe[1], recipe[2]), quantity = 1 })
end
Craft(2330)
mock.now = mock.now + 40
Craft(2538)
mock.now = mock.now + 40
local vein = "GameObject-0-1-1412-9-1800-000000001"
local ore = Link(2770, "Copper Ore")
LOOT_ITEM_SELF = "You receive loot: %s."
mock.SetUnit("softinteract", { name = { "Copper Vein" }, guid = vein })
mock.fire("UNIT_SPELLCAST_SENT", "player", "Copper Vein", "Cast-finances-1", 2576)
mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-finances-1", 2576)
mock.loot = { { link = ore, sources = { vein, 1 } } }
mock.fire("LOOT_READY", true)
mock.fire("LOOT_OPENED", true, false)
mock.fire("CHAT_MSG_LOOT", "You receive loot: " .. ore .. ".")
mock.fire("LOOT_CLOSED")
mock.SetUnit("softinteract", nil)

local function Seller(name, gross, payout)
    return { kind = "seller", name = name, price = gross, payout = payout, count = 1 }
end
local function Buyer(name, id, price)
    return { kind = "buyer", name = name, attachment = id, price = price, count = 1 }
end
local function Mail(at, ...)
    mock.fire("MAIL_CLOSED")
    mock.now, mailbox, expires = at, { ... }, at + 29 * T.DAY
    mock.fire("MAIL_SHOW")
    mock.fire("MAIL_INBOX_UPDATE")
end

T.Section("dates count each matched auction payout and cost once")
Mail(start, Seller("Minor Healing Potion", 300, 281), Seller("Minor Healing Potion", 300, 281),
    Seller("Charred Wolf Meat", 250, 230), Buyer("Silverleaf", 765, 123), Buyer("Silverleaf", 765, 123),
    Buyer("Refreshing Spring Water", 3371, 980), Buyer("Peacebloom", 2447, 994),
    Buyer("Silverleaf", 99999, 995), Buyer("Silverleaf", nil, 996), Buyer("Stringy Wolf Meat", 2672, 94))
Mail(start + T.DAY, Seller("Minor Healing Potion", 500, 450), Seller("Copper Ore", 100, 91))
local delayed = Buyer("Silverleaf", nil, 44)
Mail(start + 2 * T.DAY, delayed)
delayed.attachment = 765
mock.fire("MAIL_INBOX_UPDATE")
mock.now = mock.now + 5

local show = StaticPopup_Show
StaticPopup_Show = function(...)
    local dialog = show(...)
    dialog.EditBox = { SetMultiLine = function() end, SetFocus = function() end, HighlightText = function() end,
        SetText = function(self, words) self.text = words end }
    return dialog
end
ns.UI.ShowJournal(nil, "journey")
local page = ns.UI.JourneyPage()
local function Rows()
    return Diary.EntryItems(page.recap, page.now, page.fights)
end
local function Copy()
    local copy = assert(Diary.OutingCopyItem(page, page.recap.entries[page.open]))
    copy.action()
    return mock.popups[#mock.popups].EditBox.text
end
local function Expand()
    for _, item in ipairs(Rows()) do
        if item.chapterKey == "outing-details" then item.action(); return end
    end
    error("No Details control")
end
local function Has(text, words) return text:find(words, 1, true) ~= nil end
Check(Diary.OpenOutingAt(start), "open the older date that has both income and spending")
local main = Copy()
Check(not Has(main, "auction income") and not Has(main, "auction spending"), "totals belong in Details")
Expand()
local expanded = Copy()
local alchemy = "Alchemy — auction income 5s 62c, spending 2s 46c"
local cooking = "Cooking — auction income 2s 30c, spending 94c"
Check(Has(expanded, alchemy), "two payable seller letters and two exact buyer stacks count once each: " .. expanded)
Check(Has(expanded, cooking), "the other profession gets its own receipts and totals")
Check(Has(expanded, "Silverleaf — auction cost 2s 46c"), "the breakdown shows the material and aggregate price")
Check(Has(expanded, "Minor Healing Potion — auction payout 5s 62c"), "the breakdown shows the payout instead of the bid")
local onPage = false
for _, item in ipairs(Rows()) do
    if item.expandedDetail and item.text == alchemy then
        onPage = true
        Check(item.detailEvidence and item.detailEvidence.claimsComplete, "the total is bound to the mail and workmanship records")
    end
end
Check(onPage, "the rendered Details rows agree with expanded Copy")
if os.getenv("AD_PRINT_DIRECT_ACTION_READINGS") == "1" then
    print(("\nPROFESSION FINANCES\nMAIN\n%s\nDETAILS\n%s"):format(main, expanded))
end

T.Section("the next date has its own receipts")
Check(Diary.OpenOutingAt(start + T.DAY), "open the newer date")
Expand()
local newer = Copy()
Check(Has(newer, "Alchemy — auction income 4s 50c"), "income-only date has its own total: " .. newer)
Check(Has(newer, "Mining — auction income 91c"), "a confirmed gather can identify auction income")
Check(not Has(newer, cooking) and not Has(newer, alchemy), "a separate date does not inherit the earlier totals")
Eq(#ns.Journey.List(journey, "auctionSales"), 5, "viewing and copying do not add receipts")

T.Section("attachment metadata can arrive after the buyer receipt")
Check(Diary.OpenOutingAt(start + 2 * T.DAY), "open the purchase-only date")
Expand()
local spending = Copy()
Check(Has(spending, "Alchemy — auction spending 44c"), "a later scan identifies the existing purchase: " .. spending)
local purchases = ns.Journey.List(journey, "auctionPurchases")
Eq(#purchases, 8, "the later attachment does not create another purchase")
Eq(purchases[#purchases].collectedAt, nil, "mail identifies the item without claiming bag collection")

T.Section("an unreadable attachment cannot take a different item's receipt")
local herb, namesake = Buyer("Silverleaf", 765, 64), Buyer("Silverleaf", 99999, 64)
Mail(start + 3 * T.DAY, herb, namesake)
local count = #purchases
namesake.attachment = nil
mailbox = { namesake, herb }
mock.fire("MAIL_INBOX_UPDATE")
Eq(#purchases, count, "a reordered same-price letter does not duplicate a matched purchase")
