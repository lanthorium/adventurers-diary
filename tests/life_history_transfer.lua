local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot(true)
local History, Journey = ns.LifeHistory, ns.Journey
local owner, other, guid = ns.ownGUID, "Player-1-ALT", F.STRANGER.guid
local map = 1412
local staff, grain = "|Hitem:90015|h[Trail Staff]|h", "|Hitem:90016|h[Spring Grain]|h"
local journey = Journey.For(owner) or Journey.Begin(owner, mock.now, 12, map)
mock.SetUnit("NPC", F.STRANGER)

local function Trade(contents, outcome)
    contents.given, contents.received = contents.given or {}, contents.received or {}
    mock.trade = contents
    mock.fire("TRADE_SHOW")
    mock.fire("TRADE_ACCEPT_UPDATE", 1, 1)
    mock.fire("TRADE_CLOSED")
    mock.fire("UI_INFO_MESSAGE", outcome or 251)
    return ns._test.LatestInteraction(guid, "trade")
end

local function Wear(row, time, link, copy)
    return Journey.Append(journey, "upgrades", { t = time, found = row.time, link = link,
        from = "trade", guid = guid, itemGUID = copy, tradeId = row.context.tradeId }, { mapID = map })
end

local function Adventure(book, family, id)
    return History.Select(book, "adventure", book.owner .. "/" .. family .. ":" .. id)[1]
end

local function Includes(docs, target)
    for _, doc in ipairs(docs) do if doc == target then return true end end
    return false
end

Section("one confirmed transfer and its worn copy share one account")
ns.db.meta.nextTradeId = 10000
local row = Trade({ moneyGiven = 1250, given = { { name = "Spring Grain", link = grain, count = 2 } },
    received = { { name = "Trail Staff", link = staff, count = 1 } } })
Check(row, "the actual capture emitted a confirmed trade")
row.mapID = map
local wear = Wear(row, row.time, staff, "Item-1-WORN")
local book = History.Build(owner)
local account = Adventure(book, "trade", row.context.tradeId)
Check(account and #account.blocks == 2, "trade plus exact wear must stay in a single experience")
local partner = ns.Characters.FullName(guid)
Eq(account.blocks[1].text, "I gave " .. partner .. " 2 × Spring Grain and 12s 50c for Trail Staff.",
    "the confirmed transfer preserves observed consideration, the partner and the acquisition")
Eq(account.blocks[2].text, "I put on Trail Staff from the trade.", "same-second wear follows the acquisition")
Check(account.coverage["equipment:" .. wear.diaryRecordID], "the wear has its own coverage obligation")
Check(Includes(History.Select(book, "date", ns.DayStart(row.time)), account), "date uses the published account")
Check(Includes(History.Select(book, "person", guid), account), "person uses the published account")
Check(Includes(History.Select(book, "place", map), account), "place uses the published account")
Check(Includes(History.Select(book, "keepsake", 90015), account), "keepsake uses the published account")
Eq(#History.Build(other).documents, 0, "another character cannot inherit this acquisition")
Eq(Adventure(History.Build(owner), "trade", row.context.tradeId).blocks[2].id, account.blocks[2].id,
    "rebuilding does not give the wear a new identity")
Eq(row.context.given[1].count, 2, "building changes neither side of the saved trade")

row.context.received[1].itemGUID = "Item-1-OTHER"
local contradicted = History.Build(owner)
Eq(#Adventure(contradicted, "trade", row.context.tradeId).blocks, 1, "another physical copy stays with its own trade")
Eq(Adventure(contradicted, "equipment", wear.diaryRecordID).blocks[1].text, "I put on Trail Staff.", "independent wear survives")
row.context.received[1].itemGUID = nil

Section("unknown consideration stays unknown and one design can have two histories")
mock.now = mock.now + 20
local uncertain = Trade({ received = { { name = "Trail Staff", link = staff, count = 1 } } })
local detached = Wear(uncertain, mock.now + 1, staff, nil)
local uncertainBook = History.Build(owner)
local trade = Adventure(uncertainBook, "trade", uncertain.context.tradeId)
local equipment = Adventure(uncertainBook, "equipment", detached.diaryRecordID)
Eq(#trade.blocks, 1, "wear without evidence of the physical copy stays separate")
Eq(trade.blocks[1].text, "I received Trail Staff from " .. partner .. ".", "missing consideration remains a neutral transfer")
Eq(equipment.blocks[1].text, "I put on Trail Staff.", "the second copy does not inherit the first copy's source")
Check(Includes(History.Select(uncertainBook, "keepsake", 90015), trade)
    and Includes(History.Select(uncertainBook, "keepsake", 90015), equipment),
    "same-design items remain discoverable without combining occurrences")

local before = ns.Interactions.Count(guid)
Trade({ received = { { name = "Trail Staff", link = staff, count = 1 } } }, 250)
Eq(ns.Interactions.Count(guid), before, "acceptance and cancellation do not create a transfer")

Section("legacy acquisition is readable without retroactive trade attribution")
ns.Firsts.Held(journey, {})
local first = ns.Firsts.Found(journey, "rare", { t = mock.now, link = staff, from = "trade", guid = guid })
local milestone = Adventure(History.Build(owner), "first-item", first.diaryRecordID)
Eq(milestone.blocks[1].text, "My first recorded blue item was Trail Staff.",
    "the legacy milestone supplies neither a payment claim nor a gift claim")

Section("ambiguous copies cannot inherit one single-copy receipt")
mock.now = mock.now + 30
local claimed = Trade({ received = { { name = "Trail Staff", link = staff, count = 1 } } })
local firstCopy = Wear(claimed, mock.now + 1, staff, "Item-1-ONE")
local secondCopy = Wear(claimed, mock.now + 2, staff, "Item-1-TWO")
local competed = History.Build(owner)
Eq(#Adventure(competed, "trade", claimed.context.tradeId).blocks, 1, "conflicting copy claims do not attach to the receipt")
Check(Adventure(competed, "equipment", firstCopy.diaryRecordID)
    and Adventure(competed, "equipment", secondCopy.diaryRecordID), "both independent wear records remain readable")
