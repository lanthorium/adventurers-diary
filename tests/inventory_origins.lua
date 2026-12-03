-- Inventory receipts through the live bag and item tooltip event paths.
local T = ...
local mock, Section, Eq = T.mock, T.Section, T.Eq
local function Link(id)
    return ("|cff1eff00|Hitem:%d::::::::::::|h[Test Item]|h|r"):format(id)
end
local recipe, roots, quest = Link(68141), Link(68142), Link(68143)
local purchase, auction, departing = Link(68144), Link(68145), Link(68146)
local scout = "Creature-0-0-0-0-73312-00000"
local bank, cursor, money, tooltip = 12, nil, 15000
local function Setup()
    _G.Enum.BagIndex = { CharacterBankTab_1 = bank }
    _G.Enum.BankType = { Character = 0 }
    _G.C_Bank = { FetchPurchasedBankTabIDs = function() return { bank } end }
    _G.C_EventUtils = { IsEventValid = function() return true end }
    _G.LOOT_ITEM_SELF = "You receive loot: %s."
    _G.LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
    _G.GetCursorInfo = function() return cursor end
    _G.GetMoney = function() return money end
    _G.GetMerchantItemLink = function() return purchase end
    _G.BuyMerchantItem = function() end
    _G.C_MerchantFrame = { GetItemInfo = function() return { price = 250, stackCount = 1, hasExtendedCost = false } end }
    _G.GetInboxItemLink = function(_, slot) if slot == 1 then return auction end end
    _G.GetInboxHeaderInfo = function() return nil, nil, "Auction House", "", 0, 0, 10, 1 end
    _G.GetInboxInvoiceInfo = function() return "buyer", "Test Item", "Seller", 1200, 1200 end
    _G.TakeInboxItem = function() end
    _G.hooksecurefunc = function(name, callback)
        if type(name) ~= "string" then return end
        local original = _G[name]
        _G[name] = function(...)
            original(...)
            callback(...)
        end
    end
    _G.ItemLocation = {
        CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end,
        CreateFromEquipmentSlot = function(_, slot) return { slot = slot } end,
    }
    local function At(loc)
        if loc.bag then return mock.bags[loc.bag] and mock.bags[loc.bag][loc.slot] end
        return mock.equipped[loc.slot]
    end
    local api = setmetatable({}, { __index = C_Item })
    _G.C_Item = api
    api.DoesItemExist = function(loc) return At(loc) ~= nil end
    api.GetItemGUID = function(loc) return At(loc) and At(loc).guid end
    api.GetItemLink = function(loc) return At(loc) and At(loc).link end
    api.IsEquippableItem = function() return false end
    local container = setmetatable({}, { __index = C_Container })
    local itemInfo = C_Container.GetContainerItemInfo
    _G.C_Container = container
    container.GetContainerItemInfo = function(bag, slot)
        local info = itemInfo(bag, slot)
        if info then info.stackCount = mock.bags[bag][slot].count end
        return info
    end
    tooltip = {
        GetProcessingTooltipInfo = function(self) return self.infoList[1] end,
        NumLines = function(self) return #self.lines end,
        AddLine = function(self, line) self.lines[#self.lines + 1] = line end,
    }
    _G.GameTooltip = tooltip
end

local function Item(serial, link, count)
    return { guid = "Item-1-0-" .. serial, link = link, count = count or 1, quality = 2 }
end
local function Read(bag, slot, item, getter)
    tooltip.lines = {}
    tooltip.infoList = { { getterName = getter or "GetBagItem", getterArgs = { bag, slot } } }
    for _, fn in ipairs(mock.tooltipCalls[Enum.TooltipDataType.Item]) do
        fn(tooltip, { guid = item.guid, hyperlink = item.link })
    end
    return tooltip.lines[3]
end
local function Bags() mock.fire("BAG_UPDATE_DELAYED") end
local function Settle()
    mock.now = mock.now + 6
    mock.RunTimers()
end
local function Loot(item)
    local text = item.count > 1 and LOOT_ITEM_SELF_MULTIPLE:format(item.link, item.count)
        or LOOT_ITEM_SELF:format(item.link)
    mock.fire("CHAT_MSG_LOOT", text)
end
local function NamedLoot(item)
    mock.loot = { { link = item.link, sources = { scout, item.count } } }
    mock.fire("LOOT_OPENED")
    mock.fire("LOOT_SLOT_CLEARED", 1)
    mock.fire("LOOT_CLOSED")
    Loot(item)
end

local old, found = Item(1, recipe), Item(2, recipe)
local function Boot()
    Setup()
    local ns = T.Boot()
    if not ns.Journey.Mine() then ns.Journey.Begin(ns.ownGUID, mock.now - 60, 24) end
    mock.SetUnit("target", { guid = scout, name = "Ashfield Scout", isPlayer = false })
    ns.Fire("SD_WORLD_SETTLED")
end
local bags = mock.bags[0]
bags[1] = old
Boot()

Section("a recipe remembers the creature that dropped this copy")
NamedLoot(found)
bags[2] = found
Bags()
Settle()
local source = "You looted it from Ashfield Scout."
Eq(Read(0, 2, found), source, "the existing item story shows the observed recipe drop")
Eq(Read(0, 1, old), nil, "the identical recipe already held gets no source")
Eq(Read(0, 2, found, "GetHyperlink"), nil, "a link cannot borrow a bag copy's source")

Section("moving an item keeps its source and letting it go removes it")
bags[2], cursor = nil, "item"
Bags()
bags[6], cursor = found, nil
mock.fire("CURSOR_CHANGED")
mock.RunTimers()
Bags()
Eq(Read(0, 6, found), source, "dragging to another bag slot keeps the receipt")

mock.bags[bank] = { size = 10 }
mock.fire("BANKFRAME_OPENED")
mock.RunTimers()
mock.bags[bank][1], bags[6] = found, nil
Eq(Read(bank, 1, found), source, "the bank tooltip has the same source")
mock.fire("BAG_UPDATE", bank)
mock.bags[bank] = nil
mock.fire("BANKFRAME_CLOSED")
Bags()
mock.fire("PLAYER_LOGOUT")
Eq(AdventurersDiaryCharDB.inventoryOrigins[found.guid].source.name, "Ashfield Scout", "the saved character profile keeps the receipt")
local savedAccount, savedCharacter = AdventurersDiaryDB, AdventurersDiaryCharDB
mock.Reset()
_G.AdventurersDiaryDB, _G.AdventurersDiaryCharDB = savedAccount, savedCharacter
bags = mock.bags[0]
mock.bags[bank] = { size = 10, found }
Boot()
mock.fire("BANKFRAME_OPENED")
mock.RunTimers()
bags[7], mock.bags[bank][1] = found, nil
Bags()
mock.fire("BANKFRAME_CLOSED")
Eq(Read(0, 7, found), source, "a banked receipt survives logout and withdrawal")
bags[7] = nil
Bags()
Eq(AdventurersDiaryCharDB.inventoryOrigins[found.guid], nil, "a departed item no longer occupies the profile")
bags[7] = found
Bags()
Settle()
Eq(Read(0, 7, found), nil, "a buyback cannot recover a discarded receipt even with the same GUID")

Section("identifiable stacks and quest rewards")
local stack, reward = Item(3, roots, 4), Item(4, quest, 3)
NamedLoot(stack)
bags[8], bags[9] = stack, reward
Bags()
mock.fire("QUEST_LOOT_RECEIVED", 69141, reward.link, reward.count)
Settle()
Eq(Read(0, 8, stack), source, "a loot receipt for the full new stack is enough")
Eq(Read(0, 9, reward), "You received it as a quest reward.", "a confirmed multi-item quest reward has a source")
stack.count = 2
Bags()
Eq(Read(0, 8, stack), source, "using part of a single-source stack keeps the source")
stack.count = 3
Eq(Read(0, 8, stack), nil, "a growing stack cannot show stale provenance before the bag event")
Bags()
stack.count = 2
Bags()
Eq(Read(0, 8, stack), nil, "the earlier source cannot reappear after a mixed stack shrinks")

Section("paid purchases and arrivals that leave before their receipt settles")
local bought, bid, shortLived = Item(5, purchase), Item(6, auction), Item(7, departing)
mock.SetUnit("npc", { guid = scout, name = "Ashfield Trader", isPlayer = false })
mock.fire("MERCHANT_SHOW")
BuyMerchantItem(1, 1)
money = money - 250
mock.fire("PLAYER_MONEY")
bags[10] = bought
mock.fire("MERCHANT_CLOSED")
TakeInboxItem(1, 1)
bags[11] = bid
NamedLoot(shortLived)
bags[12] = shortLived
Bags()
bags[12] = nil
Bags()
Settle()
local vendorWords, auctionWords = Read(0, 10, bought), Read(0, 11, bid)
Eq(vendorWords and vendorWords:match("You bought it from Ashfield Trader"),
    "You bought it from Ashfield Trader", "the merchant receipt names the seller")
Eq(auctionWords and auctionWords:match("You bought it at auction"),
    "You bought it at auction", "the buyer invoice identifies the auction purchase")
Eq(AdventurersDiaryCharDB.inventoryOrigins[shortLived.guid], nil, "an item already gone does not create a receipt")
