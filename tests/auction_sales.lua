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
local premium = ("My mail showed I’d sold %s%sLinen Cloth at auction for %s, %s above the market estimate I had that day.")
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
local premiumDetail = "My mail showed I’d sold 2 × Linen Cloth at auction for 3s, 1s above the market estimate I had that day."
Check(expanded:find(premiumDetail, 1, true), "the second sale's detail gives the premium in one sentence")
Check(not expanded:find("Auctionator", 1, true), "expanded Copy leaves price-source software out of the diary")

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
    local expected = ("My mail showed I’d sold Linen Cloth at auction for %s, %s above the market estimate I had that day.")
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
local paid = "My mail showed I’d bought Copper Ore at auction for 6s 50c."
local sold = "My mail showed I’d sold Copper Ore at auction for 6s 50c."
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
for _, item in ipairs(reading) do
    if item.chapterKey == "outing-details" then item.action(); break end
end
tradeCopy.action()
local all = mock.popups[#mock.popups].EditBox.text
local _, copies = all:gsub(extra, "")
Eq(copies, 2, "expanded Copy preserves both matching purchase receipts")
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
