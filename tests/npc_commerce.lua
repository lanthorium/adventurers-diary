local T = ...
local mock, Eq, Check = T.mock, T.Eq, T.Check
local hooks, bag, wallet = {}, {}, 100000
local stock = {
    [1] = { link = "|cffffffff|Hitem:101:0|h[Plain Vial]|h|r", price = 100, stackCount = 5, hasExtendedCost = false },
    [2] = { link = "|cffffffff|Hitem:202:0|h[Waxed Cord]|h|r", price = 600, stackCount = 1, hasExtendedCost = false },
    [3] = { link = "|cffffffff|Hitem:303:0|h[Trade Token]|h|r", price = 70, stackCount = 1, hasExtendedCost = true },
}
local repairCost, damage, gear, cursor = 0, 100, "Item-0000-00000001", nil

_G.hooksecurefunc = function(parent, name, fn)
    if type(parent) == "string" then hooks[parent] = name else hooks[name] = fn end
end
_G.GetMoney = function() return wallet end
_G.BuyMerchantItem = function(index, count) if hooks.BuyMerchantItem then hooks.BuyMerchantItem(index, count) end end
_G.BuybackItem = function() if hooks.BuybackItem then hooks.BuybackItem() end end
_G.GetMerchantItemLink = function(index) return stock[index] and stock[index].link end
_G.GetCursorInfo = function() if cursor then return "merchant", cursor end end
_G.C_MerchantFrame = { GetItemInfo = function(index) return stock[index] end }
C_Item.GetItemCount = function(id) return bag[id] or 0 end
_G.GetRepairAllCost = function() return repairCost, repairCost > 0 end
_G.RepairAllItems = function(guild) if hooks.RepairAllItems then hooks.RepairAllItems(guild) end end
_G.GetInventoryItemDurability = function(slot) if slot == 1 then return damage, 100 end end
_G.InRepairMode = function() return true end
_G.PickupInventoryItem = function(slot) if hooks.PickupInventoryItem then hooks.PickupInventoryItem(slot) end end
_G.C_TooltipInfo = { GetInventoryItem = function() return { repairCost = repairCost } end }
_G.ItemLocation = { CreateFromEquipmentSlot = function(_, slot) return { equipSlot = slot } end }
C_Item.GetItemGUID = function(location) if location.equipSlot == 1 then return gear end end

local ns = T.Boot()
local me = ns.ownGUID
local journey = ns.Journey.Begin(me, mock.now, 14, mock.mapID)
local vendor = { name = { "Forester Finch" }, guid = "Creature-0-0-0-0-8761-ABC", isPlayer = false }
local other = { name = { "Forester Finch" }, guid = "Creature-0-0-0-0-8762-DEF", isPlayer = false }
local function Shop(npc)
    mock.SetUnit("npc", npc or vendor)
    mock.fire("MERCHANT_SHOW")
end
local function Debit(copper)
    wallet = wallet - copper
    mock.fire("PLAYER_MONEY")
end
local function Receive(id, amount)
    bag[id] = (bag[id] or 0) + amount
    mock.fire("BAG_UPDATE_DELAYED")
end
local function Settle()
    mock.now = mock.now + 1
    mock.RunTimers()
end
local function Transactions() return #(journey.npcCommerce or {}) end
local function Insights(id, owner)
    Check(type(ns.CreatureHistory.CommerceInsights) == "function", "the creature reader offers commerce insights")
    local result = ns.CreatureHistory.CommerceInsights(owner or me, id or 8761)
    Check(result.complete, "the mock book has readable commerce evidence")
    return result
end

T.Section("Only corroborated purchases change personal totals")
Shop()
Eq(#Insights().sections, 0, "opening a merchant supplies no purchase")
BuyMerchantItem(1)
Debit(100)
Eq(Transactions(), 0, "a wallet drop alone supplies no purchase")
Receive(101, 5)
Settle()
Eq(Transactions(), 1, "the default request buys a confirmed bundle")
Eq(journey.npcCommerce[1].quantity, 5, "the receipt keeps the number of items")
Eq(journey.npcCommerce[1].cost, 100, "the receipt keeps the confirmed debit")
Eq(journey.npcCommerce[1].npcID, 8761, "the receipt keeps the exact merchant")
mock.fire("PLAYER_MONEY")
mock.fire("BAG_UPDATE_DELAYED")
Eq(Transactions(), 1, "repeat refresh signals do not repeat the transaction")

stock[1].price = 60
BuyMerchantItem(1, 10)
Receive(101, 10)
Eq(Transactions(), 1, "items alone provide no paid purchase")
Debit(120)
Settle()
BuyMerchantItem(2, 1)
Debit(600)
Receive(202, 1)
Settle()
Eq(Transactions(), 3, "reverse event order and distinct later requests reconcile")
local supplies = Insights()
Eq(#supplies.sections, 1, "confirmed purchases show a shop section")
Eq(supplies.sections[1].rows[1].title, "Plain Vial", "the most purchased item comes first")
local vial = supplies.sections[1].rows[1].detail
Check(vial:find("15", 1, true) and vial:find("12c", 1, true), "the detail includes quantity and best confirmed unit price")
Check(vial:find("First paid 20c each", 1, true) and vial:find("most recently 12c each", 1, true),
    "the price change compares confirmed normalized prices for the same item")
Check(supplies.line and supplies.line:find("Waxed Cord", 1, true), "the largest bill has an interesting item name")
Eq(#Insights(8762).sections, 0, "a same-named vendor does not receive another NPC's receipts")
Eq(#Insights(8761, "Player-1-0000DDDD").sections, 0, "another character cannot inherit purchases")

BuyMerchantItem(3, 1)
Debit(70)
Receive(303, 1)
BuyMerchantItem(1, 5)
Debit(70)
Receive(101, 5)
BuyMerchantItem(1, 5)
BuybackItem()
Debit(60)
Receive(101, 5)
Settle()
Eq(Transactions(), 3, "mixed costs, mismatched debits, and buyback do not count as purchases")

T.Section("A repair bill needs the player's debit and the same repaired item")
damage, repairCost = 25, 800
Shop()
RepairAllItems(true)
Debit(800)
damage, repairCost = 100, 0
mock.fire("UPDATE_INVENTORY_DURABILITY")
Settle()
Eq(Transactions(), 3, "the guild repair request cannot debit the player's record")

damage, repairCost = 25, 1200
RepairAllItems()
Debit(1200)
Eq(Transactions(), 3, "the quoted bill and a wallet debit still need a repair outcome")
damage, repairCost = 100, 0
mock.fire("UPDATE_INVENTORY_DURABILITY")
Settle()
Eq(Transactions(), 4, "the actual repair-all bill is retained")
Eq(journey.npcCommerce[4].cost, 1200, "the paid bill is exact")

damage, repairCost = 70, 230
PickupInventoryItem(1)
damage, repairCost = 100, 0
mock.fire("UPDATE_INVENTORY_DURABILITY")
Debit(230)
Settle()
Eq(Transactions(), 5, "one-item repair uses the same successful receipt path")

damage, repairCost = 70, 260
PickupInventoryItem(1)
gear = "Item-0000-00000002"
damage, repairCost = 100, 0
mock.fire("UPDATE_INVENTORY_DURABILITY")
Debit(260)
Settle()
Eq(Transactions(), 5, "swapping in another item never proves repair of the old one")
local results = Insights()
Eq(#results.sections, 2, "the same merchant gets separate purchase and repair details")
Check(results.sections[2].detail:find("14s 30c", 1, true), "the repair section totals the two bills")
local profiles = ns.CreatureHistory.CommerceProfiles(me)
Eq(#profiles, 1, "the NPC directory includes the confirmed merchant only")
Eq(profiles[1].npcID, 8761, "the shop profile uses the merchant's exact NPC ID")

T.Section("The directory and records use retained receipts and respect erasure")
local ref = ns.History.Ref(journey.npcCommerce[5], "npcCommerce")
journey.npcCommerce = nil
ns.Journey.Touch()
Eq(#Insights().sections, 2, "retained-only purchases and repairs still read")
Check(ns.History.EraseRevision(me, ref), "the repair has a durable reference")
Check(Insights().sections[2].detail:find("12s", 1, true), "erasure updates the retained repair total")

T.Section("A cursor purchase resolves against its earlier exact stock offer")
Shop(other)
cursor = 1
mock.fire("CURSOR_CHANGED")
cursor = nil
mock.fire("CURSOR_CHANGED")
Settle()
Eq(Transactions(), 0, "putting the merchant's item back on its own cursor buys nothing")
mock.now = mock.now + 4
cursor = 1
mock.fire("CURSOR_CHANGED")
Debit(60)
Receive(101, 5)
cursor = nil
mock.fire("CURSOR_CHANGED")
Settle()
Eq(Transactions(), 1, "cursor release can follow the money and bag update")
Eq(journey.npcCommerce[1].npcID, 8762, "the second same-named merchant owns the cursor purchase")

T.Section("Only an exact active merchant can supply a closing receipt")
Shop(other)
BuyMerchantItem(2)
mock.fire("MERCHANT_CLOSED")
mock.SetUnit("npc", nil)
Receive(202, 1)
Debit(600)
Settle()
Eq(Transactions(), 2, "the same pending purchase can confirm just after the shop shuts")

Shop(other)
BuyMerchantItem(2)
mock.fire("MERCHANT_CLOSED")
Shop()
Debit(600)
Receive(202, 1)
Settle()
Eq(Transactions(), 2, "an already superseded merchant cannot supply a new receipt")

BuyMerchantItem(2)
BuyMerchantItem(1)
Debit(660)
Receive(202, 1)
Receive(101, 5)
Settle()
Eq(Transactions(), 2, "ambiguous overlapping charges are not distributed across transactions")

T.Section("Repairs after multiple distinct recorded dungeon visits become a milestone")
local function RepairAfter(ghost, times)
    local visit = ns.Instances.Enter({ instanceID = 36, name = "Mire Vault", instanceType = "party" }, mock.now)
    visit.pulls[1] = { start = mock.now + 5, stop = mock.now + 30, killed = true }
    mock.now = mock.now + 40
    ns.Instances.Leave(mock.now, ghost)
    for _ = 1, times do
        mock.now = mock.now + 60
        damage, repairCost = 25, 100
        Shop(other)
        RepairAllItems()
        Debit(100)
        damage, repairCost = 100, 0
        mock.fire("UPDATE_INVENTORY_DURABILITY")
    end
    ns.Instances.Close(mock.now)
    return visit
end
RepairAfter(false, 2)
RepairAfter(true, 1)
RepairAfter(false, 1)
Eq(Insights(8762).line, nil, "duplicate repairs and a corpse run do not establish three separate visits")
local lastVisit = RepairAfter(false, 1)
local after = Insights(8762)
Eq(after.line, "I came here for repairs after 3 different dungeon visits.", "repeat repairs after dungeon exits stand out")
Check(after.sections[2].detail:find("3 different dungeon visits", 1, true), "the repairs section states the count")
Check(ns.History.EraseRevision(me, ns.History.Ref(lastVisit, "visits")), "the latest visit can be forgotten")
Eq(Insights(8762).line, nil, "a forgotten visit no longer contributes to the post-dungeon milestone")
