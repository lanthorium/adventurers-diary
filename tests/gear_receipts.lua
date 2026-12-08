local T = ...
local mock, Section, Eq = T.mock, T.Section, T.Eq
local function Link(id)
    return ("|cffffffff|Hitem:%d::::::::::::|h[Test Gear]|h|r"):format(id)
end
local reward, choice, rejected = Link(68101), Link(68102), Link(68103)
local vendor, auction, loot = Link(68104), Link(68105), Link(68106)
local native, twins, blocked = Link(68107), Link(68108), Link(68109)

_G.LOOT_ITEM_SELF = "You receive loot: %s."
_G.LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
_G.LOOT_ITEM_PUSHED_SELF = "You receive item: %s."
_G.LOOT_ITEM_PUSHED_SELF_MULTIPLE = "You receive item: %sx%d."
_G.C_EventUtils = { IsEventValid = function(event) return event ~= "CURSOR_UPDATE" end }
_G.GetQuestID = function() return 69101 end
_G.GetTitleText = function() return "A Light in the Hollow" end
_G.GetNumQuestRewards = function() return 1 end
_G.GetNumQuestChoices = function() return 2 end
_G.GetQuestItemLink = function(kind, slot)
    if kind == "reward" then return reward end
    return slot == 1 and rejected or choice
end
local acceptChoice
_G.GetQuestReward = function()
    if acceptChoice then mock.fire("QUEST_TURNED_IN", 69101) end
end
_G.GetMerchantItemLink = function() return vendor end
_G.BuyMerchantItem = function() end
local money, cursorKind, cursorIndex = 20000
_G.GetMoney = function() return money end
_G.GetCursorInfo = function() return cursorKind, cursorIndex end
_G.C_MerchantFrame = {
    GetItemInfo = function() return { price = 1350, stackCount = 1, hasExtendedCost = false } end,
}
_G.GetInboxItemLink = function(index, slot)
    if slot == 1 then return index == 1 and auction or blocked end
end
_G.GetInboxHeaderInfo = function() return nil, nil, "Auction House", "", 0, 0, 10, 1 end
_G.GetInboxInvoiceInfo = function(index)
    if index == 1 then return "buyer", "Test Gear", "Seller", 12345, 12345 end
end
_G.TakeInboxItem = function() end
_G.hooksecurefunc = function(name, callback)
    if type(name) ~= "string" then return end
    local original = _G[name]
    _G[name] = function(...)
        original(...)
        callback(...)
    end
end

local function At(location)
    if location.bag then return mock.bags[location.bag] and mock.bags[location.bag][location.slot] end
    return mock.equipped[location.slot]
end
_G.ItemLocation = {
    CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end,
    CreateFromEquipmentSlot = function(_, slot) return { slot = slot } end,
}
local itemAPI = {}
for key, fn in pairs(C_Item) do itemAPI[key] = fn end
_G.C_Item = itemAPI
itemAPI.DoesItemExist = function(location) return At(location) ~= nil end
itemAPI.GetItemGUID = function(location) return At(location) and At(location).itemGUID end

local ns = T.Boot()
local j = ns.Journey.Mine() or ns.Journey.Begin(ns.ownGUID, mock.now - 60, 24)
for i = 68101, 68111 do
    mock.itemInfo[i] = { classID = 4, subclassID = 1, equipLoc = "INVTYPE_FINGER" }
end
local function Copy(n) return "Item-1-0-" .. n end
local function Gear(n, link)
    return { link = link, quality = 1, itemGUID = Copy(n) }
end
local function Put(slot, link)
    mock.bags[0][slot] = Gear(slot, link)
end
local function Story(n) return j.gearStories and j.gearStories[Copy(n)] end
local function Origin(n) return Story(n) and Story(n).origin end
local function Bags() mock.fire("BAG_UPDATE_DELAYED") end
local function Settle()
    mock.now = mock.now + 6
    mock.RunTimers()
end
local lootLine = 0
local function SelfLoot(link)
    lootLine = lootLine + 1
    mock.fire("CHAT_MSG_LOOT", LOOT_ITEM_SELF:format(link), "", nil, nil, nil, nil, nil, nil, nil, nil, lootLine, ns.ownGUID)
end

Section("a completed quest records what actually arrived")
Put(1, loot)
Bags()
SelfLoot(loot)
Settle()
Eq(Origin(1), nil, "gear held at the start is a baseline, not an arrival")
mock.fire("QUEST_COMPLETE")
GetQuestReward(1)
acceptChoice = true
GetQuestReward(2)
acceptChoice = false
mock.fire("QUEST_FINISHED")
Put(2, reward)
Put(3, choice)
Put(4, rejected)
Bags()
Settle()
Eq(Origin(2) and Origin(2).questID, 69101, "the guaranteed reward has the actual quest")
Eq(Origin(3) and Origin(3).title, "A Light in the Hollow", "the selected reward has the actual quest title")
Eq(Origin(4), nil, "an earlier failed choice has no quest credit")
local handIn = j.questEpisodes and j.questEpisodes[#j.questEpisodes]
local confirmed = {}
for _, item in ipairs(handIn and handIn.itemRewards or {}) do confirmed[ns.Upgrades.Key(item.link)] = item.quantity end
Eq(confirmed[ns.Upgrades.Key(reward)], 1, "the landed guaranteed reward is recorded on the exact quest hand-in")
local acquisition = ns.KitKeepsakes.Source(ns.ownGUID, { guid = Copy(2) }, mock.now)
Eq(acquisition and acquisition.kind, "acquisition", "the physical reward can link to its captured hand-in")
Eq(acquisition and acquisition.ref, ns.History.Ref(handIn, "questEpisodes"), "the kept item points to the exact hand-in")
Eq(ns.KitKeepsakes.Source(ns.ownGUID, { guid = Copy(2) }, handIn.t - 1), nil, "a kit predating the hand-in cannot link it")
Eq(confirmed[ns.Upgrades.Key(choice)], 1, "the landed selected reward is recorded on that hand-in")
Eq(confirmed[ns.Upgrades.Key(rejected)], nil, "the earlier unclaimed choice does not enter the hand-in")
Put(5, native)
Bags()
mock.fire("QUEST_LOOT_RECEIVED", 69102, native, 1)
Settle()
Eq(Origin(5) and Origin(5).questID, 69102, "a late native receipt joins the new copy")
mock.equipped[13], mock.bags[0][5] = mock.bags[0][5], nil
mock.fire("PLAYER_EQUIPMENT_CHANGED", 13, true)
Bags()
Eq(Story(5).wear.t, mock.now, "a white item in an otherwise empty slot records wear")
Eq(Story(5).origin.questID, 69102, "moving from bag to equipment keeps the receipt")
local function SameQuestHandIn(cycle, time)
    return ns.Journey.Append(j, "questEpisodes", { t = time, questID = 69110, cycle = cycle,
        title = "The Old Pledge", state = "turnedIn" })
end
local firstHandIn = SameQuestHandIn(1, mock.now - 1)
local secondHandIn = SameQuestHandIn(2, mock.now + 1)
local repeatReward = Link(68110)
mock.itemInfo[68110] = { classID = 4, subclassID = 1, equipLoc = "INVTYPE_FINGER" }
mock.bags[0].size = 19
Put(18, repeatReward)
Bags()
mock.fire("QUEST_LOOT_RECEIVED", 69110, repeatReward, 1)
Settle()
Eq(Origin(18) and Origin(18).questID, 69110, "the landed item is still a confirmed quest reward")
Eq(firstHandIn.itemRewards, nil, "a receipt with two possible cycles stays out of the first hand-in")
Eq(secondHandIn.itemRewards, nil, "a receipt with two possible cycles stays out of the second hand-in")

Section("native and dialog receipts cannot select between different cycles")
local firstAt = mock.now
mock.fire("QUEST_COMPLETE")
acceptChoice = true
GetQuestReward(2)
acceptChoice = false
mock.RunTimers()
local previousCycle = j.questEpisodes[#j.questEpisodes]
mock.now = firstAt + 2
Put(19, reward)
Bags()
mock.now = firstAt + 4
local laterCycle = ns.Journey.Append(j, "questEpisodes", { t = mock.now, questID = 69101,
    cycle = ns.NewJourneyID(), title = "A Light in the Hollow", state = "turnedIn" })
mock.fire("QUEST_LOOT_RECEIVED", 69101, reward, 1)
Settle()
Eq(Origin(19) and Origin(19).questID, 69101, "the native and dialog observations still establish quest provenance")
Eq(previousCycle.itemRewards, nil, "the older dialog date cannot settle the reward's cycle")
Eq(laterCycle.itemRewards, nil, "the preferred native receipt alone cannot settle the reward's cycle")

Section("vendor and auction stories require transaction evidence")
mock.fire("MERCHANT_SHOW")
Put(6, vendor)
Bags()
Settle()
Eq(Origin(6), nil, "an open merchant window is not a purchase")
BuyMerchantItem(1, 1)
Put(7, vendor)
Bags()
money = money - 1350
mock.fire("PLAYER_MONEY")
Settle()
Eq(Origin(7) and Origin(7).kind, "vendor", "the purchase joins the new physical copy")
Eq(Origin(7).price, 1350, "the confirmed wallet debit provides the purchase price")
Eq(Origin(6), nil, "the already held identical copy remains separate")
BuyMerchantItem(1, 1)
Put(13, vendor)
Bags()
Settle()
Eq(Origin(13), nil, "a direct purchase attempt alone is insufficient")
cursorKind, cursorIndex = "merchant", 1
mock.fire("CURSOR_CHANGED", false, 5, 0, 0)
mock.now = mock.now + 10
cursorKind, cursorIndex = nil, nil
mock.fire("CURSOR_CHANGED", true, 0, 5, 0)
mock.fire("CHAT_MSG_LOOT", LOOT_ITEM_PUSHED_SELF:format(vendor))
Put(14, vendor)
Bags()
Settle()
Eq(Origin(14) and Origin(14).kind, "vendor", "using the merchant cursor can also yield a confirmed purchase")
Eq(Origin(14).price, nil, "the posted price is omitted when the debit was not observed")
mock.fire("MERCHANT_CLOSED")
TakeInboxItem(1, 1)
Put(8, auction)
Bags()
Settle()
Eq(Origin(8) and Origin(8).kind, "auction", "a buyer invoice identifies the collected auction purchase")
Eq(Origin(8).price, 12345, "an unambiguous buyer invoice keeps the actual paid amount")
TakeInboxItem(2, 1)
SelfLoot(blocked)
Put(9, blocked)
Bags()
Settle()
Eq(Origin(9), nil, "an ordinary attachment is not loot or an auction purchase")

Section("a loot receipt belongs to one new copy")
local previousDead = UnitIsDeadOrGhost
_G.UnitIsDeadOrGhost = function(unit)
    if unit == "player" then return previousDead(unit) end
    return mock.units[unit] and mock.units[unit].dead or false
end
local scout = "Creature-0-0-0-0-73312-00000"
mock.SetUnit("target", { guid = scout, name = "Ashfield Scout", isPlayer = false, dead = true })
mock.fire("PARTY_KILL", ns.ownGUID, scout)
mock.loot = { { link = loot, sources = { scout, 1 } } }
mock.fire("LOOT_OPENED", false, false)
mock.fire("LOOT_SLOT_CLEARED", 1)
mock.fire("LOOT_CLOSED")
SelfLoot(loot)
Put(10, loot)
Bags()
mock.fire("PLAYER_ENTERING_WORLD")
Settle()
Eq(Origin(10) and Origin(10).kind, "loot", "a self-loot line establishes the acquisition")
Eq(Origin(10).name, "Ashfield Scout", "a matching cleared loot slot provides the actual source name")
Eq(Origin(10).creatureSource, scout, "the receipt binds the physical copy to the exact readable corpse")
Eq(Origin(10).link, loot, "the retained source can describe the exact item")
local player = mock.units.player
mock.bags[0][10], mock.equipped[11] = nil, Gear(10, loot)
mock.fire("PLAYER_EQUIPMENT_CHANGED", 11)
local level = Story(10).wear.level
mock.SetUnit("player", T.F.Like(player, { level = level + 5 }))
mock.fire("PLAYER_LEVEL_UP", level + 5)
Settle()
Eq(Story(10).wearLastLevel, level + 5, "a later wearable observation is tied to the same copy")
local function GearSection(id)
    local stats = ns.CreatureHistory.Statistics(ns.ownGUID, id)
    for _, section in ipairs(stats.sections) do
        if section.key == "creature-equipment" then return section end
    end
end
Eq(GearSection(73312).rows[1].title, "Test Gear", "the source creature can show the item's wear evidence")
Eq(GearSection(73313), nil, "another creature cannot borrow the equipment")
local sourceRow = ns.CreatureHistory.Get(73312).encounters[1]
ns.History.EraseRevision(ns.ownGUID, ns.History.Ref(sourceRow, "creatures"))
Eq(GearSection(73312), nil, "a forgotten corpse cannot supply a creature equipment memory")
mock.SetUnit("player", player)
mock.equipped[11], mock.bags[0][10] = nil, Gear(10, loot)
mock.fire("PLAYER_EQUIPMENT_CHANGED", 11)
Eq(Origin(1), nil, "the same design from the baseline does not inherit the receipt")
Put(11, twins)
Bags()
mock.now = mock.now + 1
SelfLoot(twins)
mock.now = mock.now + 1
Put(12, twins)
Bags()
Settle()
Eq(Origin(11), nil, "the first of two matching new copies does not get an ambiguous receipt")
Eq(Origin(12), nil, "the second of two matching new copies stays unassigned too")

SelfLoot(twins)
mock.now = mock.now + 1
Put(15, twins)
Bags()
mock.now = mock.now + 1
SelfLoot(twins)
mock.now = mock.now + 1
Put(16, twins)
Bags()
Settle()
Eq(Origin(15), nil, "two plausible loot lines leave the first arrival ambiguous")
Eq(Origin(16), nil, "resolving the first arrival does not erase the conflict from the second")

mock.fire("CHAT_MSG_LOOT", LOOT_ITEM_SELF_MULTIPLE:format(loot, 2))
Put(17, loot)
Bags()
Settle()
Eq(Origin(17), nil, "a multiple-item loot line cannot be read as a single-copy receipt")

Section("An unrelated group slot-clear cannot supply the source of a copy")
local groupLink = Link(68111)
local groupCorpse = "Creature-0-0-0-0-73312-00001"
mock.SetUnit("target", { guid = groupCorpse, name = "Ashfield Scout", isPlayer = false, dead = true })
mock.groupSize = 2
mock.fire("PARTY_KILL", ns.ownGUID, groupCorpse)
mock.loot = { { link = groupLink, sources = { groupCorpse, 1 } } }
mock.fire("LOOT_OPENED", false, false)
mock.fire("LOOT_SLOT_CLEARED", 1)
SelfLoot(groupLink)
mock.fire("LOOT_CLOSED")
mock.bags[0].size = 20
Put(20, groupLink)
Bags()
Settle()
Eq(Origin(20) and Origin(20).kind, "loot", "the item acquisition is still observed")
Eq(Origin(20).creatureSource, nil, "a grouped slot clear alone cannot associate this copy with its corpse")

Section("loading when the optional cursor notification is unavailable")
mock.Reset()
_G.C_EventUtils = { IsEventValid = function(event)
    return event ~= "CURSOR_UPDATE" and event ~= "CURSOR_CHANGED"
end }
T.Load()
Eq(mock.registered.CURSOR_CHANGED, nil, "the unrecognised cursor notification is skipped")
Eq(mock.registered.MERCHANT_SHOW, true, "ordinary merchant recording still loads")
