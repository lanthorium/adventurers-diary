local T = ...
local mock, Eq, Check = T.mock, T.Eq, T.Check
local day = T.DAY
local mailbox, scanPrice = {}, 100
local cloth = "|cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|r"
local function Mail(kind, item, gross, payout, count, expires)
    return { kind = kind, item = item, gross = gross, payout = payout, count = count, expires = expires }
end
GetInboxNumItems = function() return #mailbox end
GetInboxHeaderInfo = function(i)
    local m = mailbox[i]
    return nil, nil, "Auction House", "Auction mail", m.payout, 0, (m.expires - mock.now) / day
end
GetInboxInvoiceInfo = function(i)
    local m = mailbox[i]
    return m.kind, m.item, "Someone", m.gross, 99999, nil, nil, nil, nil, nil, m.count
end
C_Item.GetItemInfo = function(name)
    if name == "Linen Cloth" then return name, cloth, 1, 1, 1, "Trade Goods", "Cloth", 20, "" end
end
Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function(_, link)
    Eq(link, cloth, "prices use the resolved item link")
    return scanPrice
end } } }

local ns = T.Boot()
local Diary = ns.UI.YourDiary
local start = ns.DayStart(mock.now) + 9 * 3600
mock.now = start
mock.fire("PLAYER_ENTERING_WORLD")
local journey = ns.Journey.Kept()
local function Sales() return ns.Journey.List(journey, "auctionSales") end
local expires = mock.now + 30 * day
local high = Mail("seller", "Linen Cloth", 300, 285, 2, expires)
local regular = Mail("seller", "Linen Cloth", 200, 190, 2, expires)
local missing = Mail("seller", "Uncached Stone", 300, 285, 1, expires)
mailbox = { high, high, regular, missing, Mail("seller_temp_invoice", "Linen Cloth", 300, 285, 2, expires),
    Mail("seller", "Linen Cloth", 300, 0, 2, expires),
    Mail(nil, nil, nil, 500, nil, expires) }

T.Section("only completed sale invoices with a payout are recorded")
mock.fire("MAIL_SHOW")
mock.fire("MAIL_INBOX_UPDATE")
Eq(#Sales(), 4, "each distinct payable seller letter contributes one sale, including two identical sales")
Eq(Sales()[1].gross, 300, "use the final bid rather than the advertised buyout")
Eq(Sales()[1].payout, 285, "preserve the mail payout separately")
Eq(Sales()[1].quantity, 2, "keep the actual quantity from the invoice")
Eq(Sales()[1].unitPrice, 100, "snapshot the quote used for the sale")
Eq(Sales()[1].priceSource, "auctionator", "the source of the comparison is saved")
Eq(Sales()[1].buyer, nil, "the buyer is not stored")
Eq(Sales()[4].unitPrice, nil, "an unpriced sale is still recorded")

T.Section("refresh, index changes and a reopened mailbox do not duplicate sales")
scanPrice = 250
mock.now = mock.now + 3
mock.fire("MAIL_INBOX_UPDATE")
mock.fire("MAIL_CLOSED")
mailbox = { missing, regular, high }
mock.now = mock.now + 10
mock.fire("MAIL_SHOW")
mock.fire("MAIL_INBOX_UPDATE")
Eq(#Sales(), 4, "same mail is recognized after the inbox changes order and time advances")
Eq(Sales()[1].unitPrice, 100, "a later quote does not rewrite an earlier comparison")

T.Section("above-estimate sales reach the same reading and Copy")
local showPopup = StaticPopup_Show
StaticPopup_Show = function(...)
    local dialog = showPopup(...)
    dialog.EditBox = {
        SetMultiLine = function() end,
        SetText = function(self, value) self.text = value end,
        SetFocus = function() end,
        HighlightText = function() end,
    }
    return dialog
end
ns.UI.ShowJournal(nil, "journey")
Check(Diary.OpenOutingAt(start), "open the outing with the auction mail")
local page = ns.UI.JourneyPage()
local reading = Diary.EntryItems(page.recap, page.now, page.fights)
local found
for _, item in ipairs(reading) do
    if item.readBlock and item.text:find("Linen Cloth", 1, true) then found = item.text; break end
end
local money = ns.UI.Format.Money
local count = ns.Locale.Is("enUS") and "two" or "2"
local premium = ("I’d sold %s%sLinen Cloth at auction for %s, %s above the market estimate.")
    :format(count, ns.Locale.nbsp, money(300), money(100))
Eq(found, premium, "the sale is highlighted with the stack-adjusted premium")
local routine = "My mail showed I’d sold 2 × Linen Cloth at auction for 2s."
local unpriced = "My mail showed I’d sold Uncached Stone at auction for 3s."
local copy = assert(Diary.OutingCopyItem(page, page.recap.entries[page.open]))
copy.action()
local collapsed = mock.popups[#mock.popups].EditBox.text
Check(collapsed:find(premium, 1, true), "native Copy includes the same passage")
Check(not collapsed:find(routine, 1, true) and not collapsed:find(unpriced, 1, true),
    "routine and unpriced sales stay in Details")
for _, item in ipairs(reading) do
    if item.chapterKey == "outing-details" then item.action(); break end
end
copy.action()
local expanded = mock.popups[#mock.popups].EditBox.text
Check(expanded:find(routine, 1, true) and expanded:find(unpriced, 1, true),
    "opening Details includes ordinary facts in both the reader and Copy")
local premiumDetail = "My mail showed I’d sold 2 × Linen Cloth at auction for 3s, 1s above the market estimate."
Check(expanded:find(premiumDetail, 1, true), "the second sale's detail gives the premium in one sentence")
Check(not expanded:find("Auctionator", 1, true), "expanded Copy leaves price-source software out of the diary")
local saleSource = "The Auction House sale receipt for Linen Cloth was in my mail."
Check(expanded:find(saleSource, 1, true), "the featured sale keeps its source in Details")
if os.getenv("AD_PRINT_DIRECT_ACTION_READINGS") == "1" then
    print(("\nAUCTION SALES\nMAIN\n%s\nDETAILS\n%s"):format(collapsed, expanded))
end

T.Section("new sales keep working with an optional quote provider or without one")
AucAdvanced = { API = { GetMarketValue = function() return 120 end } }
mock.now = mock.now + 60
mailbox = { Mail("seller", "Linen Cloth", 300, 285, 2, expires + 60), regular }
mock.fire("MAIL_INBOX_UPDATE")
Eq(#Sales(), 5, "a later identical sale has its own invoice")
Eq(Sales()[5].priceSource, "auctioneer", "use Auctioneer when its market value is available")
Eq(Sales()[5].unitPrice, 120, "use Auctioneer's unit value")

Auctioneer = { Statistics = function(_, itemID)
    Eq(itemID, "2589", "the Forever fork looks up the commodity by string ID")
    local historical = { name = "Over time", Best = function() return 125, 10, "median" end }
    return {
        { name = "Current", Best = function() return 170 end },
        historical, ["Stats:OverTime"] = historical,
    }
end }
mock.now = mock.now + 60
mailbox = { Mail("seller", "Linen Cloth", 300, 285, 2, expires + 120),
    Mail("seller", "Linen Cloth", 450, 428, nil, expires + 120) }
mock.fire("MAIL_INBOX_UPDATE")
Eq(#Sales(), 7, "a sale with unknown quantity still has a record")
Eq(Sales()[6].priceSource, "auctioneerHistory", "prefer Auctioneer's historical statistic when available")
Eq(Sales()[6].unitPrice, 125, "choose the historical statistic over the current price")
Eq(Sales()[7].unitPrice, nil, "unknown quantity cannot establish a comparable sale")

mock.fire("MAIL_CLOSED")
mailbox = { Mail("seller", "Linen Cloth", 400, 380, 1, expires + 120) }
mock.fire("MAIL_INBOX_UPDATE")
Eq(#Sales(), 7, "mail events after closing do not record sales")
ns.SetSetting("keepRoute", false)
mock.fire("MAIL_SHOW")
Eq(#Sales(), 7, "paused route recording leaves the inbox alone")

T.Section("single-item sales use the same wording across price sources")
ns.SetSetting("keepRoute", true)
local function CheckSingleSale(daysLater, difference)
    local at = start + daysLater * day
    mock.now = at
    mailbox = { Mail("seller", "Linen Cloth", 300, 285, 1, expires + daysLater * day) }
    mock.fire("MAIL_CLOSED")
    mock.fire("MAIL_SHOW")
    mock.now = at + 15
    ns.UI.RefreshJourneyPage(false)
    Check(Diary.OpenOutingAt(at), "open the outing with one item sold")
    local expected = ("I’d sold Linen Cloth at auction for %s, %s above the market estimate.")
        :format(money(300), money(difference))
    local actual
    for _, item in ipairs(Diary.EntryItems(page.recap, page.now, page.fights)) do
        if item.readBlock and item.text:find("Linen Cloth", 1, true) then actual = item.text; break end
    end
    Eq(actual, expected, "tell the single sale and its premium without naming the price provider")
end
CheckSingleSale(1, 175)
Auctioneer = nil
CheckSingleSale(2, 180)

T.Section("purchases and ordinary sales appear alongside the other outing prose")
local at = start + 3 * day
mock.now = at
local sale = Mail("seller", "Copper Ore", 650, 618, 1, at + 30 * day)
local purchase = Mail("buyer", "Copper Ore", 650, 0, 1, at + 30 * day)
local stack = Mail("buyer", "Silverleaf", 700, 0, 3, at + 30 * day)
mailbox = { sale, purchase, stack, stack, Mail("buyer", "Unknown Price", 0, 0, 1, expires),
    Mail(nil, "Ordinary Attachment", 700, 0, 1, expires) }
mock.fire("MAIL_CLOSED")
mock.fire("MAIL_SHOW")
mock.fire("MAIL_INBOX_UPDATE")
local function Purchases() return ns.Journey.List(journey, "auctionPurchases") end
Eq(#Purchases(), 3, "buyer invoices without mail money each record a completed purchase")
local firstPurchase = Purchases()[1]
Eq(firstPurchase and firstPurchase.gross, 650, "use the bid on the receipt as the amount paid")
Eq(firstPurchase and firstPurchase.seller, nil, "the seller's name is omitted")
mock.fire("MAIL_CLOSED")
mailbox = { stack, purchase }
mock.now = at + 10
ns.Journey.Append(journey, "workmanship", { kind = "learn", t = mock.now,
    recipeID = 95021, recipeName = "Moss Tonic" }, {})
ns.Sittings.Note(journey, mock.now)
mock.now = at + 20
mock.fire("MAIL_SHOW")
Eq(#Purchases(), 3, "reopening a reordered inbox does not duplicate purchases")

ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(at), "open the outing with purchases and an ordinary sale")
reading = Diary.EntryItems(page.recap, page.now, page.fights)
local paid = "I’d bought Copper Ore at auction for 6s 50c."
local sold = "I’d sold Copper Ore at auction for 6s 50c."
local extra = "My mail showed I’d bought 3 × Silverleaf at auction for 7s."
local function HasPassage(words)
    for _, item in ipairs(reading) do
        if item.readBlock and not item.expandedDetail and item.text:find(words, 1, true) then return true end
    end
    return false
end
Check(HasPassage(paid), "the closed entry includes a purchase")
Check(HasPassage(sold), "the closed entry includes a sale without a market estimate")
Check(HasPassage("I learned Moss Tonic"), "the same entry still tells the other story from the outing")
local tradeCopy = assert(Diary.OutingCopyItem(page, page.recap.entries[page.open]))
tradeCopy.action()
local main = mock.popups[#mock.popups].EditBox.text
Check(main:find(paid, 1, true) and main:find(sold, 1, true), "native Copy includes both transaction types")
Check(not main:find("Silverleaf", 1, true), "additional routine receipts stay in Details")
Check(not main:find("Ordinary Attachment", 1, true) and not main:find("Unknown Price", 1, true),
    "an attachment or unpriced letter does not establish a purchase")
for _, item in ipairs(reading) do
    if item.chapterKey == "outing-details" then item.action(); break end
end
tradeCopy.action()
local all = mock.popups[#mock.popups].EditBox.text
local _, copies = all:gsub(extra, "")
Eq(copies, 2, "expanded Copy preserves both matching purchase receipts")
Check(all:find("The Auction House purchase receipt for Copper Ore was in my mail.", 1, true),
    "the featured purchase keeps its source in Details")
if os.getenv("AD_PRINT_DIRECT_ACTION_READINGS") == "1" then
    print(("\nPURCHASE AND SALE\nMAIN\n%s\nDETAILS\n%s"):format(main, all))
end
StaticPopup_Show = showPopup

T.Section("a later premium sale preserves a choice about the first sale")
local function OutingPlan(preferences)
    local scope = ns.JourneyRecap.Gather(journey, at, mock.now + 1,
        { me = ns.ownGUID, sessions = {}, notes = {}, visits = {} }, nil, true)
    scope.kind = "day"
    return scope, ns.UI.JourneyText.PlanOuting(scope, journey, nil, preferences)
end
local scope, plan = OutingPlan()
local saleID
for _, option in ipairs(plan.options[scope]) do
    if option.text == sold then saleID = option.id; break end
end
Check(saleID, "the first sale is a selectable story")
mock.now = at + 45
mailbox = { Mail("seller", "Linen Cloth", 500, 475, 1, mock.now + 30 * day) }
mock.fire("MAIL_INBOX_UPDATE")
scope, plan = OutingPlan({ selected = { passage = saleID } })
local chosen
for _, story in ipairs(plan.stories[scope]) do
    if story.manuallyChosen then chosen = story.id; break end
end
Eq(chosen, saleID, "a later premium does not discard the reader's explicit choice")
scope, plan = OutingPlan({ hidden = { [saleID] = true } })
Eq(plan.hidden[scope][1] and plan.hidden[scope][1].id, saleID, "a hidden sale can still be restored")

T.Section("auction ingredients belong to the quest that used them")
local questID, requirements, hooks, bags = nil, {}, {}, {}
GetQuestID = function() return questID end
GetNumQuestItems = function() return #requirements end
GetQuestItemInfo = function(_, i)
    local item = requirements[i]
    return item.name, nil, item.quantity, nil, nil, item.id
end
GetInboxItem = function(i, slot)
    local mail = mailbox[i]
    if mail.id and slot == 1 then return mail.item, mail.id, nil, mail.count end
end
GetQuestReward = function()
    hooks.GetQuestReward()
end
TakeInboxItem = function(i, slot)
    if hooks.TakeInboxItem then hooks.TakeInboxItem(i, slot) end
end
C_Item.GetItemCount = function(id) return bags[id] or 0 end
hooksecurefunc = function(name, hook)
    if name == "GetQuestReward" or name == "TakeInboxItem" then hooks[name] = hook end
end
mock.fire("PLAYER_LOGIN")
mock.SetUnit("questnpc", { name = { "Cook Bram" }, guid = "Creature-0-0-0-0-115-00000001", isPlayer = false })
local function Collecting(id, title, ingredients, have)
    local objectives = {}
    for i, item in ipairs(ingredients) do
        local count = have[i] or 0
        objectives[i] = { type = "item", text = ("%s: %d/%d"):format(item.name, count, item.quantity),
            numFulfilled = count, numRequired = item.quantity, finished = count == item.quantity }
    end
    mock.quests = { { questID = id, title = title, objectives = objectives } }
    mock.fire("QUEST_LOG_UPDATE")
    mock.RunTimers()
end
local function AuctionQuest(daysLater, id, title, ingredients, prices, gains, expected, total, otherPurchase)
    local opening = start + daysLater * day
    mock.now = opening
    questID, requirements, bags = id, ingredients, {}
    ns.Fire("SD_WORLD_SETTLED")
    Collecting(id, title, ingredients, {})
    mock.fire("QUEST_ACCEPTED", 1, id)
    mock.now = opening + 75
    mailbox = {}
    for i, item in ipairs(ingredients) do
        if prices[i] then
            local receipt = Mail("buyer", item.name, prices[i], 0, item.bought or item.quantity, mock.now + 30 * day)
            receipt.id, receipt.uncollected = item.receiptID or item.id, item.uncollected
            mailbox[#mailbox + 1] = receipt
            if item.split then mailbox[#mailbox + 1] = receipt end
        end
    end
    if otherPurchase then mailbox[#mailbox + 1] = otherPurchase end
    mock.fire("MAIL_CLOSED")
    mock.fire("MAIL_SHOW")
    mock.fire("MAIL_INBOX_UPDATE")
    mock.now = opening + 77
    while #mailbox > 0 do
        TakeInboxItem(1, 1)
        local receipt = table.remove(mailbox, 1)
        if not receipt.uncollected then bags[receipt.id] = (bags[receipt.id] or 0) + receipt.count end
        mock.fire("MAIL_INBOX_UPDATE")
        if #mailbox > 0 then mock.fire("BAG_UPDATE_DELAYED") end
    end
    mock.now = opening + 79
    Collecting(id, title, ingredients, gains)
    -- The log can show the objective gain before the delayed bag event.
    mock.now = opening + 80
    mock.fire("BAG_UPDATE_DELAYED")
    mock.now = opening + 350
    local full = {}
    for i, item in ipairs(ingredients) do full[i] = item.quantity end
    Collecting(id, title, ingredients, full)
    mock.now = opening + 500
    mock.fire("QUEST_PROGRESS")
    mock.fire("QUEST_COMPLETE")
    GetQuestReward()
    mock.fire("QUEST_TURNED_IN", id, 100, 0)
    mock.quests = {}
    page.outingDetails = nil
    ns.UI.RefreshJourneyPage(false)
    Check(Diary.OpenOutingAt(opening), "open the quest outing")
    local copyItem = assert(Diary.OutingCopyItem(page, page.recap.entries[page.open]))
    copyItem.action()
    local mainText = mock.popups[#mock.popups].EditBox.text
    for _, item in ipairs(Diary.EntryItems(page.recap, page.now, page.fights)) do
        if item.chapterKey == "outing-details" then item.action(); break end
    end
    copyItem.action()
    local detailsText = mock.popups[#mock.popups].EditBox.text
    if os.getenv("AD_PRINT_QUEST_PURCHASE_READINGS") == "1" then
        print(("\n%s\nMAIN\n%s\nDETAILS\n%s"):format(title, mainText, detailsText))
    end
    if expected then
        Check(mainText:find(expected, 1, true), "Copy tells the evidence-supported relationship")
    else
        Check(detailsText:find("My mail showed I’d bought", 1, true), "the separate invoice stays readable")
    end
    Check(mainText:find("handed in", 1, true) or mainText:find("turned in", 1, true)
        or mainText:find("I brought", 1, true), "the main reading keeps the quest outcome")
    Check(detailsText:find(total, 1, true), "expanded Copy gives the sum of confirmed purchases once")
    if expected then
        Check(not mainText:find("\n\nI’d bought", 1, true), "the linked receipt does not repeat the quest prose")
    else
        Check(not mainText:find("For the hand-in, I’d bought", 1, true),
            "a similar-looking invoice stays independent of the quest")
    end
    return opening
end
StaticPopup_Show = function(...)
    local dialog = showPopup(...)
    dialog.EditBox = { SetMultiLine = function() end, SetText = function(self, value) self.text = value end,
        SetFocus = function() end, HighlightText = function() end }
    return dialog
end
local pouch = Mail("buyer", "Empty Pouch", 250, 0, 1, start + 34 * day + 75)
pouch.id = 90030
local stew = AuctionQuest(4, 99001, "Bram’s Stew", {
    { name = "Clam Meat", quantity = 10, id = 5503 },
    { name = "Fresh Eggs", quantity = 6, id = 6889 },
    { name = "Alterac Swiss", quantity = 20, id = 8932 },
}, { 700, 1200, 11800 }, { 10, 6, 20 },
    "I’d bought 10 × Clam Meat, 6 × Fresh Eggs and 20 × Alterac Swiss at auction for 1g 37s.",
    "My auction purchases came to 1g 39s 50c.", pouch)
AuctionQuest(5, 99002, "Pitch for the Wharf", {
    { name = "Pine Pitch", quantity = 4, id = 90031, bought = 2, split = true },
    { name = "Iron Nails", quantity = 8, id = 90032, bought = 3 },
}, { 175, 600 }, { 4, 3 }, "I’d bought 4 × Pine Pitch and 3 × Iron Nails at auction for 9s 50c.",
    "My auction purchases came to 9s 50c.")
AuctionQuest(6, 99003, "Fletching Practice", {
    { name = "Plain Feather", quantity = 4, id = 90033, receiptID = 90034 },
}, { 850 }, { 4 }, nil, "My auction purchases came to 8s 50c.")
AuctionQuest(7, 99004, "Canvas for the Tents", {
    { name = "Canvas Roll", quantity = 4, id = 90035, uncollected = true },
}, { 900 }, { 4 }, nil, "My auction purchases came to 9s.")

T.Section("settled quest purchases retain their receipt and quest evidence")
local stewEntry = ns.JourneyRecap.Gather(journey, stew, stew + 501,
    { me = ns.ownGUID, sessions = {}, notes = {}, visits = {} }, nil, true)
stewEntry.kind = "day"
local stewPlan = ns.UI.JourneyText.PlanOuting(stewEntry, journey)
local clams
for _, choice in ipairs(stewPlan.options[stewEntry]) do
    if choice.kind == "auctionPurchase" and choice.records[1].item == "Clam Meat" then clams = choice end
end
Check(clams and clams.id, "a linked receipt keeps its existing story choice")
stewPlan = ns.UI.JourneyText.PlanOuting(stewEntry, journey, nil, { selected = { receipt = clams.id } })
local choseReceipt, stillTellsQuest
for _, story in ipairs(stewPlan.stories[stewEntry]) do
    if story.manuallyChosen and story.id == clams.id then choseReceipt = true end
    if story.kind == "quest" and story.text:find("For the hand-in, I’d bought", 1, true) then stillTellsQuest = true end
end
Check(choseReceipt and stillTellsQuest, "a reader's receipt choice does not take the quest hand-in out of the diary")

mock.now = mock.now + ns.Sittings.GAP + 120
Diary.BookText.Settle(mock.now)
local settled
for _, edition in pairs(ns.PublishedBook.Editions(ns.ownGUID) or {}) do
    for _, part in ipairs(edition.parts) do
        for _, block in ipairs(part.blocks) do
            if block.text:find("20 × Alterac Swiss at auction for 1g 37s", 1, true) then settled = block end
        end
    end
end
Check(settled and settled.claimsComplete, "the settled quest passage binds all purchase and turn-in claims")
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(stew), "the earlier settled outing still opens")
local settledCopy = assert(Diary.OutingCopyItem(page, page.recap.entries[page.open]))
settledCopy.action()
Check(mock.popups[#mock.popups].EditBox.text:find(settled.text, 1, true),
    "Copy uses the settled passage with the exact purchase wording")
local clamReceipt = clams.records[1]
clamReceipt.gross = clamReceipt.gross + 1
ns.Journey.Revise(journey, ns.AuctionSales.purchases, clamReceipt)
ns.UI.RefreshJourneyPage(false)
settledCopy = assert(Diary.OutingCopyItem(page, page.recap.entries[page.open]))
settledCopy.action()
local repaired = mock.popups[#mock.popups].EditBox.text
Check(repaired:find("20 × Alterac Swiss at auction for 1g 37s 1c", 1, true),
    "factual repair recomputes the settled price from the corrected receipt")
Check(settled.text:find("20 × Alterac Swiss at auction for 1g 37s.", 1, true),
    "the original settled reading is still unchanged")
StaticPopup_Show = showPopup

T.Section("settled Copy keeps direct wording when regenerated or repaired")
local CopyOuting = dofile("tests/fixtures/WetlandsCopy.lua").Copy
Diary.BookText.Settle(mock.now)
local sealed, sealedPage = CopyOuting(ns, start, false)
Check(sealed:find(premium, 1, true), "the settled outing states the verified sale directly")
local proposal = assert(Diary.BookRewritePreview(sealedPage, sealedPage.recap.entries[sealedPage.open]))
Check(Diary.BookRewriteAccept(proposal), "regenerate the settled outing through the book")
Eq(CopyOuting(ns, start, false), sealed, "regeneration preserves the direct account")
local receipt = Sales()[1]
receipt.gross = 330
ns.Journey.Revise(journey, "auctionSales", receipt)
local repaired = CopyOuting(ns, start, false)
local repairedDetails = CopyOuting(ns, start, true)
local repairedSale = ("I’d sold %s%sLinen Cloth at auction for %s, %s above the market estimate.")
    :format(count, ns.Locale.nbsp, money(330), money(130))
Check(repaired:find(repairedSale, 1, true) and not repaired:find(premium, 1, true),
    "factual repair updates the price without restoring source-led prose")
Check(repairedDetails:find(saleSource, 1, true),
    "the repaired outing keeps the receipt in Details")
if os.getenv("AD_PRINT_DIRECT_ACTION_READINGS") == "1" then
    print(("\nREPAIRED SALE\nMAIN\n%s\nDETAILS\n%s"):format(repaired, repairedDetails))
end
