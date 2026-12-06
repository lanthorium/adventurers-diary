-- Trade capture: only a trade the client confirms is stored, with what was
-- in the window when both sides accepted.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local sent, failSend = {}, nil
_G.C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return 0 end,
    SendAddonMessage = function(prefix, payload, channel, target)
        if failSend and failSend(payload) then return 99 end
        sent[#sent + 1] = { prefix, payload, channel, target }
        return 0
    end,
}
local ns = T.Boot()
local Latest, Pending = ns._test.LatestInteraction, ns._test.TradeCapturePending

--------------------------------------------------------------------------
Section("trade capture (INT-1, T-E8)")

local GUID = F.STRANGER.guid
mock.SetUnit("NPC", F.STRANGER)
mock.trade = {
    given = { { name = "Tough Jerky", link = "|Hitem:117|h[Tough Jerky]|h", count = 3 } },
    received = { { name = "Linen Cloth", link = "|Hitem:2589|h[Linen Cloth]|h", count = 5 } },
    moneyGiven = 0,
    moneyReceived = 1234,
}

-- As a trade is stored, it is told (SD_TRADE_COMPLETED, Core/Events.lua):
-- who it was with, and what was received, as the row keeps it.
local told = {}
ns.On("SD_TRADE_COMPLETED", function(_, guid, received, row) told[#told + 1] = { guid = guid, received = received, row = row } end)

mock.fire("TRADE_SHOW")
Check(Pending(), "trade snapshot not opened")
mock.fire("TRADE_MONEY_CHANGED")

-- Nothing is stored until the client confirms the trade went through.
Eq(ns.Interactions.Count(GUID), 0, "trade stored before it completed")

mock.fire("TRADE_CLOSED")
mock.fire("UI_INFO_MESSAGE", 251)

local row = Latest(GUID, "trade")
Check(row, "completed trade not recorded")
Eq(row.context.given[1].count, 3, "items given")
Eq(row.context.given[1].link, "|Hitem:117|h[Tough Jerky]|h", "item link given")
Eq(row.context.received[1].link, "|Hitem:2589|h[Linen Cloth]|h", "item link received")
Eq(row.context.moneyReceived, 1234, "money received")
Eq(row.context.moneyGiven, nil, "zero money should not be stored")
Eq(row.theirLevel, 1, "partner level")
Eq(ns.Recent.Get("trade"), GUID, "last trade partner not remembered (DIA-3)")
Eq(Pending(), nil, "snapshot not cleared after committing")
Eq(#told, 1, "the completed trade was not told")
Eq(told[1] and told[1].guid, GUID, "who the trade told of was with")
Check(told[1] and told[1].received == row.context.received, "what the trade told of is not what its row received")
Eq(told[1].row, row, "a confirmed trade did not supply its retained row")
local firstId = row.context.tradeId
local givenRef = ns.History.TradeLineRef(row, "given", 1)
local receivedRef = ns.History.TradeLineRef(row, "received", 1)
Check(givenRef and receivedRef and givenRef ~= receivedRef, "the same original slot has separate line identities by direction")
Eq(ns.History.Resolve(ns.ownGUID, givenRef).record, row.context.given[1], "the outgoing reference binds its original receipt leg")
Eq(ns.History.RefFor(ns.ownGUID, row.context.received[1]), receivedRef, "the incoming receipt leg binds by exact reference")
Eq(ns.History.Resolve(F.STRANGER.guid, givenRef), nil, "an exact receipt leg does not reveal another owner's history")

-- Completing a trade empties its slots, and those change events can arrive
-- before the confirmation: the contents as accepted are what is stored.
ns.db.interactions = {}
local tradeContents = mock.trade
mock.fire("TRADE_SHOW")
mock.fire("TRADE_ACCEPT_UPDATE", 1, 0)
mock.trade = { given = {}, received = {}, moneyGiven = 0, moneyReceived = 0 }
mock.fire("TRADE_PLAYER_ITEM_CHANGED", 1)
mock.fire("TRADE_TARGET_ITEM_CHANGED", 1)
mock.fire("TRADE_MONEY_CHANGED")
mock.fire("UI_INFO_MESSAGE", 251)
row = Latest(GUID, "trade")
Check(type(firstId) == "number" and row.context.tradeId > firstId, "same-second trades reused a receipt identifier")
Check(row.context.given and row.context.given[1].count == 3, "the emptied window overwrote what was given")
Eq(row.context.moneyReceived, 1234, "the emptied window overwrote the money")

-- A change after accepting resets the acceptance, and the next accept counts.
mock.trade = tradeContents
mock.fire("TRADE_SHOW")
mock.fire("TRADE_ACCEPT_UPDATE", 1, 0)
mock.trade = { given = {}, received = tradeContents.received, moneyGiven = 0, moneyReceived = 0 }
mock.fire("TRADE_PLAYER_ITEM_CHANGED", 1)
mock.fire("TRADE_ACCEPT_UPDATE", 0, 0)
mock.fire("TRADE_ACCEPT_UPDATE", 0, 1)
mock.fire("UI_INFO_MESSAGE", 251)
row = Latest(GUID, "trade")
Eq(row.context.given, nil, "an item taken back after accepting was stored")
Eq(row.context.received[1].count, 5, "the re-accepted contents")

-- Without any accept event, nothing read after the window closed counts.
mock.trade = tradeContents
mock.fire("TRADE_SHOW")
mock.fire("TRADE_CLOSED")
mock.trade = { given = {}, received = {}, moneyGiven = 0, moneyReceived = 0 }
mock.fire("TRADE_PLAYER_ITEM_CHANGED", 1)
mock.fire("UI_INFO_MESSAGE", 251)
row = Latest(GUID, "trade")
Check(row.context.given and row.context.given[1].count == 3, "a reading after the window closed was stored")
mock.trade = tradeContents
Eq(ns.Interactions.Count(GUID), 3, "trades stored")

-- A cancelled trade leaves nothing behind.
mock.fire("TRADE_SHOW")
mock.fire("UI_INFO_MESSAGE", 250)
Eq(Pending(), nil, "cancelled trade kept its snapshot")
Eq(ns.Interactions.Count(GUID), 3, "cancelled trade was stored")
Eq(#told, 4, "a cancelled trade was told as completed")

-- A window that closes with no verdict at all expires on the backstop timer.
mock.fire("TRADE_SHOW")
mock.fire("TRADE_CLOSED")
Check(Pending(), "snapshot dropped on TRADE_CLOSED, before the verdict")
mock.RunTimers()
Eq(Pending(), nil, "stale snapshot never expired")
Eq(ns.Interactions.Count(GUID), 3, "an abandoned trade was stored")

Section("the same confirmed receipt can be read in the owner's outing")
mock.now = mock.now + 60
mock.trade = { given = { { name = "Tin Bar", link = "|Hitem:3576|h[Tin Bar]|h", count = 2 } },
    received = { { name = "Trail Staff", link = "|cff1eff00|Hitem:90015|h[Trail Staff]|h|r", count = 1 } } }
mock.fire("TRADE_SHOW")
mock.fire("TRADE_ACCEPT_UPDATE", 1, 1)
mock.fire("UI_INFO_MESSAGE", 251)
local own = ns.ownGUID
local journey = ns.Journey.For(own) or {}
local recap = ns.JourneyRecap
local context = recap.Context(own, mock.now + 1)
local function Read(ctx)
    local entry = recap.Gather(journey, mock.now, mock.now + 1, ctx)
    return table.concat(ns.UI.JourneyText.Lines(entry, mock.now), " ")
end
local partner = ns.Characters.FullName(GUID)
Check(Read(context):find("I gave " .. partner .. " 2 × Tin Bar for Trail Staff.", 1, true),
    "both sides of the confirmed exchange and its partner are named")
Check(not Read(recap.Context("Player-1-ALT", mock.now + 1)):find("Trail Staff", 1, true),
    "another character's outing cannot inherit the exchange")

local rare = ns.Interactions.Add(GUID, "trade", { time = mock.now, context = { tradeId = 9876,
    given = { { link = "|cff0070dd|Hitem:90016|h[Starfire Wand]|h|r", count = 1 } },
} })
local read = recap.Gather(journey, mock.now, mock.now + 1, recap.Context(own, mock.now + 1))
local plan = ns.UI.JourneyText.PlanOuting(read, journey)
local exchange = plan.episodes[read]
Check(exchange and exchange.id == "trade:9876" and exchange.records[1] == rare,
    "the rare exchange leads with the actual receipt")
Eq(exchange.text, "I gave Starfire Wand to " .. partner .. ".", "an outgoing receipt names who received the gift")
local _, outgoing = ns.UI.DescribeItem({ kind = "row", row = rare, time = rare.time }, GUID)
Eq(outgoing, "You gave " .. rare.context.given[1].link, "the People timeline also credits the giver")
local gift = ns.Interactions.Add(GUID, "trade", { time = mock.now + 1, context = { tradeId = 9877,
    received = { { link = "|cff0070dd|Hitem:90017|h[Ancient Wand]|h|r", count = 1 } },
} })
local _, incoming = ns.UI.DescribeItem({ kind = "row", row = gift, time = gift.time }, GUID)
Eq(incoming, "You received " .. gift.context.received[1].link, "a gift to the reader credits their part of the receipt")
ns.Characters.Forget(GUID)
Check(not Read(context):find("Trail Staff", 1, true), "erasing a receipt also removes its derived outing line")

Section("consenting trade partners exchange exact, non-stackable item stories")
do
    local friend = F.Like(F.FRIEND, { name = { "Alda", "Reed" } })
    local staff = { name = "Trail Staff", link = "|Hitem:90015|h[Trail Staff]|h", count = 1 }
    local herb = { name = "Riverleaf", link = "|Hitem:90018|h[Riverleaf]|h", count = 1 }
    local copy = "Item-1-STAFF"
    local prefix, peer = "SDTradeStory1", "Alda Reed"
    local route = ns.Journey.For(own) or ns.Journey.Begin(own, mock.now, 12, 1412)
    route.gearStories = {
        [copy] = { origin = { kind = "quest", time = mock.now - 60, mapID = 1412, questID = 110 } },
        ["Item-1-HERB"] = { origin = { kind = "loot", time = mock.now - 60, mapID = 1412 } },
    }
    _G.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end }
    C_Item.GetItemGUID = function(loc) return mock.bags[loc.bag][loc.slot].itemGUID end
    C_Item.GetItemMaxStackSizeByID = function(id) return id == 90018 and 20 or 1 end
    local function Bag(slot, item, id)
        mock.bags[0][slot] = item and { link = item.link, quality = 2, itemGUID = id }
    end
    local function Exchange(given, received, up, result, partner)
        partner = partner or friend
        mock.SetUnit("NPC", partner)
        mock.trade = { given = given, received = received }
        mock.fire("TRADE_SHOW")
        mock.fire("TRADE_ACCEPT_UPDATE", 1, 1)
        if up then up() end
        mock.fire("TRADE_CLOSED")
        mock.fire("UI_INFO_MESSAGE", result or 251)
        mock.RunTimers()
        return Latest(partner.guid, "trade")
    end
    local function Receive(payload, name, channel)
        mock.fire("CHAT_MSG_ADDON", prefix, payload, channel or "WHISPER", name or peer)
    end
    local function StaffInBag()
        Bag(1, staff, copy)
        Bag(2, herb, "Item-1-HERB")
    end
    local function EmptyBags() Bag(1); Bag(2) end
    StaffInBag()
    Exchange({ staff, herb }, {}, EmptyBags)
    Eq(#sent, 0, "item sharing starts off")
    ns.SetSetting("shareWithTradePartners", true)
    StaffInBag()
    Exchange({ staff, herb }, {}, EmptyBags, 250)
    Eq(#sent, 0, "a cancelled trade exchanges nothing")
    StaffInBag()
    mock.now = mock.now + 30
    Exchange({ staff, herb }, {}, EmptyBags)
    local offer = sent[1]
    Check(offer and offer[1] == prefix and offer[3] == "WHISPER" and offer[4] == peer,
        "a successful trade privately offers the item story to its partner")
    local token, stamp, receipt = assert(offer[2]:match("^Q|(%d+)|(%d+)|(%d+)$"))
    local before = #sent
    Receive("A|" .. token .. "|72", "Other Person")
    Receive("A|" .. token .. "|72", peer, "PARTY")
    Eq(#sent, before, "only the partner can consent to this trade")
    Receive("A|" .. token .. "|72")
    Eq(#sent, before + 1, "only the staff story is shared, even though a single herb had an origin")
    Check(sent[#sent][2]:match("^D|" .. token .. "|72|1|"), "consent unlocks the facts for the matching slot")
    local facts = assert(sent[#sent][2]:match("^D|%d+|%d+|%d+|(.+)$"))
    before = #sent
    Receive("A|" .. token .. "|72")
    Eq(#sent, before, "repeat grants do not resend a completed story")

    mock.now = tonumber(stamp) + 35
    local incoming = Exchange({}, { staff, herb }, function() Bag(1, staff, "Item-1-NEW") end)
    local request = ("Q|82|%d|%s"):format(mock.now, receipt)
    Receive(request, "Other Person")
    Receive("D|82|13|1|" .. facts)
    Eq(#sent, before, "outsiders and unsolicited reports are ignored")
    Receive(request)
    local challenge = assert(sent[#sent][2]:match("^A|82|(%d+)$"))
    Receive("D|82|" .. challenge .. "|2|" .. facts)
    Eq(incoming.context.received[2].itemStory, nil, "a story cannot be attached to a stackable receipt leg")
    Receive("D|82|" .. challenge .. "|1|" .. facts)
    local first = incoming.context.received[1].itemStory
    Check(first and first[1] and first[1].kind == "quest" and first[1].questID == 110,
        "the recipient's actual trade leg keeps the attributed typed fact")
    Eq(incoming.context.received[1].itemGUID, "Item-1-NEW", "an unambiguous bag arrival links the recipient's copy")
    Receive("D|82|" .. challenge .. "|1|" .. facts)
    Eq(incoming.context.received[1].itemStory, first, "duplicate reports do not rewrite history")

    mock.now = mock.now + 35
    EmptyBags()
    local later = Exchange({}, { staff, herb })
    Receive(("Q|83|%d|%s"):format(mock.now, receipt))
    local stale = assert(sent[#sent][2]:match("^A|83|(%d+)$"))
    ns.SetSetting("shareWithTradePartners", false)
    before = #sent
    Receive(("Q|84|%d|%s"):format(mock.now, receipt))
    Receive("D|83|" .. stale .. "|1|" .. facts)
    Eq(#sent, before, "the account opt-out sends no consent")
    ns.SetSetting("shareWithTradePartners", true)
    Receive("D|83|" .. stale .. "|1|" .. facts)
    Eq(later.context.received[1].itemStory, nil, "re-enabling cannot revive an earlier grant")

    mock.now = mock.now + 35
    EmptyBags()
    local noArrival = Exchange({}, { staff, herb })
    mock.now = mock.now + 3
    Bag(1, staff, "Item-1-LATER")
    Receive(("Q|85|%d|%s"):format(noArrival.time, receipt))
    local due = assert(sent[#sent][2]:match("^A|85|(%d+)$"))
    Receive("D|85|" .. due .. "|1|note,1,0,0")
    Eq(noArrival.context.received[1].itemStory, nil, "private text is not an allowed fact")
    Receive(("D|85|%s|1|wear,%d,0,0"):format(due, mock.now))
    Eq(noArrival.context.received[1].itemStory, nil, "a reported event cannot happen after the recipient's trade")
    Receive("D|85|" .. due .. "|1|" .. facts)
    Check(noArrival.context.received[1].itemStory, "the story can be read from its receipt alone")
    Eq(noArrival.context.received[1].itemGUID, nil, "late bag changes do not attach the receipt to another copy")

    Section("non-equipment with an exact past can travel, while duplicate copies cannot")
    local relic = { name = "Carved Totem", link = "|Hitem:90019|h[Carved Totem]|h", count = 1 }
    local relicGUID = "Item-1-TOTEM"
    local origins = ns.InventoryOriginsSaved()
    origins[relicGUID] = { key = "90019:0", count = 1,
        source = { kind = "quest", questID = 110, time = mock.now - 60 } }
    mock.now = mock.now + 35
    EmptyBags()
    Bag(1, relic, relicGUID)
    Bag(2, relic, "Item-1-SECOND-TOTEM")
    before = #sent
    Exchange({ relic }, {}, function() Bag(1) end)
    Eq(#sent, before, "the bag fallback cannot select between otherwise identical copies")
    mock.now = mock.now + 35
    EmptyBags()
    Bag(1, relic, relicGUID)
    Exchange({ relic }, {}, EmptyBags)
    local relicOffer = assert(sent[before + 1][2]:match("^Q|(%d+)|"))
    Receive("A|" .. relicOffer .. "|96")
    Check(sent[#sent][2]:find("|1|quest,", 1, true), "a non-stackable non-equipment item's exact origin is shared")

    Section("onward sharing keeps the original author's separate permission")
    mock.now = mock.now + 35
    EmptyBags()
    local inheritedCopy = "Item-1-INHERITED"
    local history = Exchange({}, { staff, herb }, function() Bag(1, staff, inheritedCopy) end)
    Receive(("Q|97|%d|%s"):format(mock.now, receipt))
    local agreed = assert(sent[#sent][2]:match("^A|97|(%d+)$"))
    local older = mock.now - 10
    local header = "C|97|" .. agreed .. "|1|"
    Receive(header .. ("2|2|%d|0||wear,%d,1412,0"):format(mock.now, mock.now - 2))
    Eq(history.context.received[1].itemHistory, nil, "partial history is not saved")
    Receive(header .. ("1|2|%d|0|Mariel Dawn|craft,%d,1412,0"):format(older, older - 10))
    Eq(history.context.received[1].itemHistory, nil, "a prior chapter without onward consent is rejected")
    Receive(header .. ("1|2|%d|1|Mariel Dawn|craft,%d,1412,0"):format(older, older - 10))
    local chapters = history.context.received[1].itemHistory
    Check(chapters and #chapters == 2, "the receiver reconstructs both permitted chapters in order")
    Eq(chapters[1].author, "Mariel Dawn", "the original contributor's name survives the relay")
    Eq(chapters[2].author, peer, "the direct author is taken from the confirmed partner")
    Eq(chapters[2].onward, false, "direct sharing does not implicitly grant onward sharing")

    mock.now = mock.now + 35
    local nextFriend = F.Like(F.GARRICK, { name = { "Nell", "Vale" } })
    before = #sent
    Exchange({ staff }, {}, EmptyBags, nil, nextFriend)
    local nextToken = assert(sent[before + 1][2]:match("^Q|(%d+)|"))
    local offered = #sent
    Receive("A|" .. nextToken .. "|98|2")
    Eq(#sent, offered, "the prior trading partner cannot grant a new handoff")
    failSend = function(message) return message:match("^C|.+|1|2|2|") ~= nil end
    Receive("A|" .. nextToken .. "|98|2", "Nell Vale")
    Eq(#sent, offered + 1, "an interruption can leave the chapter exchange partially sent")
    failSend = nil
    Receive("A|" .. nextToken .. "|98|2", "Nell Vale")
    Eq(#sent, offered + 2, "a retry sends the missing chapter without duplicating the first one")
    Check(sent[#sent - 1][2]:find("|1|2|" .. older .. "|1|Mariel Dawn|", 1, true),
        "the original permission and attribution travel even when this trader's onward permission is off")
    Check(sent[#sent][2]:find("|2|2|" .. mock.now .. "|0||", 1, true),
        "the new handoff stays private to this recipient")
    for i = before + 1, #sent do
        Check(not sent[i][2]:find("Alda Reed", 1, true), "the previous partner's private chapter is withheld")
    end
    mock.now = mock.now + 35
    Bag(1, staff, "Item-1-NEW")
    before = #sent
    Exchange({ staff }, {}, EmptyBags, nil, nextFriend)
    Eq(#sent, before, "a legacy story stays private even when its exact copy is traded again")

    ns.SetSetting("shareTradeItemHistoryOnward", true)
    mock.now = mock.now + 35
    StaffInBag()
    before = #sent
    Exchange({ staff }, {}, EmptyBags)
    local granted = assert(sent[before + 1][2]:match("^Q|(%d+)|"))
    Receive("A|" .. granted .. "|99|2")
    Check(sent[#sent][2]:find("|1|1|" .. mock.now .. "|1||quest,", 1, true),
        "the separate local preference grants onward permission to a newly shared chapter")

    Section("each trade partner uses exactly one sharing audience")
    local gameFriend = true
    _G.C_FriendList = { IsFriend = function(guid) return gameFriend and guid == friend.guid end }
    mock.groupSize = 2
    mock.SetUnit("party1", friend)
    mock.now = mock.now + 35
    StaffInBag()
    before = #sent
    Exchange({ staff }, {}, EmptyBags)
    Check(#sent > before, "the default automatically offers the item story to a grouped friend")

    ns.SetSetting("shareWithParty", true)
    ns.SetSetting("shareWithFriends", false)
    mock.now = mock.now + 35
    StaffInBag()
    before = #sent
    Exchange({ staff }, {}, EmptyBags)
    Eq(#sent, before, "a grouped friend never falls back to the enabled party or trade audience")
    ns.SetSetting("shareWithFriends", true)
    StaffInBag()
    Exchange({ staff }, {}, EmptyBags)
    Check(#sent > before, "enabling Friends permits the same grouped trade partner")

    gameFriend = false
    ns.SetSetting("shareWithParty", false)
    mock.now = mock.now + 35
    StaffInBag()
    before = #sent
    Exchange({ staff }, {}, EmptyBags)
    Eq(#sent, before, "a grouped non-friend never falls back to Other trade partners")
    mock.groupSize = 0
    mock.SetUnit("party1", nil)
    StaffInBag()
    Exchange({ staff }, {}, EmptyBags)
    Check(#sent > before, "Other trade partners works independently for an ungrouped non-friend")

    mock.now = mock.now + 35
    StaffInBag()
    local stack = C_Item.GetItemMaxStackSizeByID
    before = #sent
    Exchange({ staff }, {}, function() C_Item.GetItemMaxStackSizeByID = function() return nil end end)
    Eq(#sent, before, "a still-held copy with uncached stack metadata cannot be mistaken for a departure")
    C_Item.GetItemMaxStackSizeByID = stack
    _G.C_FriendList = { IsIgnoredByGuid = function(guid) return guid == friend.guid end }
    mock.now = mock.now + 35
    Exchange({ staff }, {}, EmptyBags)
    Eq(#sent, before, "an ignored partner gets no offers")
    Eq(incoming.context.received[1].itemStory, first, "sharing preferences leave already received history readable")
end
