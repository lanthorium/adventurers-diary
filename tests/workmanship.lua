local T = ...
local mock, F = T.mock, T.F
local Check, Eq, Section = T.Check, T.Eq, T.Section

_G.LOOT_ITEM_CREATED_SELF = "You create: %s."
_G.LOOT_ITEM_CREATED_SELF_MULTIPLE = "You create: %sx%d."
_G.LOOT_ITEM_SELF = "You receive loot: %s."
_G.LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
local offers, cursor = {}, nil
for _, slot in ipairs({ 1, 3 }) do
    _G["TradePlayerItem" .. slot .. "ItemButton"] = { HookScript = function(_, _, fn) offers[slot] = fn end }
end
_G.C_Cursor = { GetCursorItem = function() return cursor end }
_G.ItemLocation = {
    CreateFromEquipmentSlot = function(_, slot) return mock.equipped[slot] end,
    CreateFromBagAndSlot = function(_, bag, slot) return mock.bags[bag][slot] end,
}
_G.C_Item.GetItemGUID = function(item) return item and item.itemGUID end
_G.C_Item.GetItemLink = function(item) return item and item.link end
_G.C_Item.GetItemMaxStackSizeByID = function(id) return (id == 2570 or id == 4496 or id == 4327 or id == 90088) and 1 or 20 end
_G.C_Item.GetItemLinkByGUID = function(guid)
    for _, item in pairs(mock.equipped) do if item.itemGUID == guid then return item.link end end
end
_G.C_Item.GetItemSpell = function(id) return "First Aid", id == 1251 and 746 or nil end
local inspectRequests, wornItem = {}, nil
_G.CanInspect = function(unit) return UnitExists(unit) end
_G.CheckInteractDistance = function(unit) return UnitExists(unit) end
_G.NotifyInspect = function(unit) inspectRequests[#inspectRequests + 1] = unit end
_G.ClearInspectPlayer = function() end
_G.GetInventoryItemLink = function(unit, slot)
    if unit == "player" then return mock.equipped[slot] and mock.equipped[slot].link end
    return wornItem and slot == 15 and wornItem.link or nil
end
_G.hooksecurefunc = function() end
_G.C_TooltipInfo = _G.C_TooltipInfo or {}
_G.C_TooltipInfo.GetInventoryItem = function(_, slot)
    return wornItem and slot == 15 and { id = 2570, guid = wornItem.itemGUID } or nil
end
local recipes = { [3275] = { itemID = 1251, name = "Linen Bandage", skill = "First Aid", id = 129 },
    [2387] = { itemID = 2570, name = "Linen Cloak", skill = "Tailoring", id = 197 },
    [6686] = { itemID = 4496, name = "Small Brown Pouch", skill = "Tailoring", id = 197 } }
_G.C_TradeSkillUI = {
    GetRecipeInfo = function(id)
        local rec = recipes[id]
        return rec and { name = rec.name, learned = true }
    end,
    GetRecipeOutputItemData = function(id) return recipes[id] end,
    GetProfessionInfoByRecipeID = function(id)
        local rec = recipes[id]
        return rec and { professionName = rec.skill, professionID = rec.id }
    end,
}

local ns = T.Boot()
mock.fire("PLAYER_ENTERING_WORLD")
mock.RunTimers()
local Work, Upgrades = ns.Workmanship, ns.Upgrades
local j = ns.Journey.Mine()
local function Count() return #Work.List(j) end
local function Last() return Work.List(j)[Count()] end
local function Link(id, name, enchant)
    return ("|cff1eff00|Hitem:%d:%s:::::::10:::::|h[%s]|h|r"):format(id, enchant or "", name)
end
local function Craft(id, link, count, guid, flags)
    local data = flags or {}
    data.itemID, data.hyperlink, data.quantity, data.itemGUID = id, link, count, guid
    mock.fire("TRADE_SKILL_ITEM_CRAFTED_RESULT", data)
end
local function Step(seconds)
    mock.now = mock.now + seconds
    mock.RunTimers()
end

local function OutingEpisode(from, to, work)
    local outing = { from = from, to = to, workmanship = work or {} }
    return ns.UI.JourneyText.PlanOuting(outing, j).episodes[outing]
end

Section("a city's plate says what you did")
local function Caption(...)
    local moments = { { kind = "stay", seg = { seconds = 420 } } }
    for _, work in ipairs({ ... }) do moments[#moments + 1] = { kind = "workmanship", work = work } end
    return ns.UI.JourneyText.PlateCaption({ mapID = 1457, moments = moments })
end
Eq(Caption(), "A short stop, 7 min.", "a stop by itself gives the stay")
Eq(Work.Words({ kind = "learn", recipeID = 99999 }), "You learned a new recipe.",
    "an unidentified recipe still has a clear ledger line")
Eq(Work.Words({ kind = "learn", recipeName = "Enchant Bracer - Minor Health" }),
    "You learned Enchant Bracer - Minor Health.", "learning an enchant does not claim a crafted product")
Eq(Caption({ kind = "learn", recipeName = "Linen Bandage" }), "Learned Linen Bandage.",
    "a learned recipe replaces the generic stop")
Eq(Caption(
    { kind = "learn", recipeName = "Copper Tonic" },
    { kind = "learn", recipeName = "Copper Tonic" },
    { kind = "craft", name = "Travel Salve" },
    { kind = "learn", recipeName = "Forest Tonic" },
    { kind = "learn", recipeName = "Clearwater Tonic" },
    { kind = "learn", recipeName = "Evening Tonic" }),
    "Learned Copper Tonic, Forest Tonic and Clearwater Tonic.",
    "up to three distinct recipes share a caption and other kinds keep their own marks")
Eq(Caption({ kind = "craft", link = Link(1251, "Linen Bandage") }), "Made Linen Bandage.",
    "a captured item link names the work")
Eq(Caption({ kind = "enchant", name = "Linen Cloak" }), "Enchanted Linen Cloak.",
    "an enchant names the affected item")
Eq(Caption({ kind = "fish" }, { kind = "fish", name = "Raw Brilliant Smallfish" }),
    "Caught Raw Brilliant Smallfish.", "a later named action is more informative than an unnamed one")

Section("nearby recipe learnings share one dated paragraph")
do
    local from = mock.now
    local learned = {
        { kind = "learn", recipeID = 30, name = "Forest Tonic", t = from, mapID = 1455, zone = "Ironforge" },
        { kind = "learn", recipeID = 31, name = "Copper Tonic", t = from + 15, mapID = 1455, zone = "Ironforge" },
    }
    local outing = { kind = "day", at = from, from = from, to = from + 300, workmanship = learned,
        stops = {}, fights = {}, people = {} }
    local function Read() return ns.UI.JourneyText.OutingStory(outing, outing.to).lines end
    local lines = Read()
    Eq(lines[1], "I learned Forest Tonic and Copper Tonic in Ironforge.", "one action names both observed recipes and their place")
    Eq(#lines, 1, "the recipes were repeated")
    learned[3] = { kind = "learn", recipeID = 32, name = "Copper Tonic", t = from + 16, mapID = 1455, zone = "Ironforge" }
    Eq(Read()[1], lines[1], "distinct recipes sharing a display name repeated the same words")
    learned[3] = nil
    learned[2].t = from + 220
    Eq(#Read(), 2, "an unrelated later learning was folded into the first visit")
    learned[2].t, learned[2].zone, learned[2].mapID = from + 15, "Stormwind City", 1453
    lines = Read()
    Eq(lines[2], "I learned Copper Tonic in Stormwind City.", "two places did not keep their own recipe")
end

Section("mapless recipe learning uses the recorded local place")
do
    local from = mock.now
    local learned = {
        { kind = "learn", recipeID = 30, name = "Forest Tonic", t = from, zone = "Pinehall Keep",
            subZone = "South Gate", skillLine = 171 },
        { kind = "learn", recipeID = 31, name = "Copper Tonic", t = from + 15, zone = "Pinehall Keep",
            subZone = "South Gate", skillLine = 171 },
    }
    local outing = { kind = "day", at = from, from = from, to = from + 300, workmanship = learned,
        stops = {}, fights = {}, people = {} }
    local function Read() return table.concat(ns.UI.JourneyText.OutingLines(outing, outing.to), " ") end
    Eq(Read(), "I learned Forest Tonic and Copper Tonic at South Gate.",
        "the two pre-entry recipes use the recorded local place when there is no map")
    learned[2].zone = "Stonewall"
    Eq(Read(), "I learned Forest Tonic at South Gate. I learned Copper Tonic at South Gate.",
        "a common subzone label cannot join observations from different mapless zones")
    learned[1].zone, learned[1].subZone = "Silvergrove", "Amber Terrace"
    learned[2] = nil
    Eq(Read(), "I learned Forest Tonic at Amber Terrace.", "a separate mapless observation uses its own subzone")
    learned[1].subZone = nil
    Eq(Read(), "I learned Forest Tonic in Silvergrove.", "a mapless row without a subzone keeps the broader place")
    learned[1].mapID, learned[1].zone, learned[1].subZone = 1455, "Ironforge", "The Forlorn Cavern"
    Eq(Read(), "I learned Forest Tonic in Ironforge.", "a mapped recipe still uses its zone")
end

Section("expanded dated details collect every compatible craft batch")
do
    local from = mock.now
    local function CraftRecord(id, quantity, t, quality, guid)
        return { kind = "craft", name = id == 6371 and "Fire Oil" or "Other Oil",
            itemID = id, quantity = quantity, t = from + t, quality = quality, itemGUID = guid, diaryRecordID = t }
    end
    local first, second, third = CraftRecord(6371, 4, 1), CraftRecord(6371, 9, 5), CraftRecord(6371, 8, 7)
    local records = { first, CraftRecord(6370, 2, 2), CraftRecord(6371, 3, 3, 1),
        CraftRecord(6371, 1, 4, nil, "Item-1-0-999"), second, CraftRecord(6370, 7, 6), third }
    local outing = { kind = "day", at = from, from = from, to = from + 300, workmanship = records,
        stops = {}, fights = {}, people = {} }
    local story = ns.UI.JourneyText.OutingStory(outing, outing.to)
    Eq(table.concat(story.details, "\n"), table.concat({
        "I made 21 × Fire Oil.",
        "I made 9 × Other Oil.",
        "I made 3 × Fire Oil.",
        "I made Fire Oil.",
    }, "\n"), "every same-product stack is counted without combining qualities or exact copies")
    local proof = story.detailClaims[1][1]
    Eq(proof.arguments.quantity, 21, "the exact total is available to the claim")
    Eq(#proof.sources, 3, "the claim binds each contributing source")
    Eq(proof.sources[1].record, first, "the earliest batch is retained")
    Eq(proof.sources[2].record, second, "the second batch is retained")
    Eq(proof.sources[3].record, third, "the last batch is retained")
    Check(not table.concat(story.lines, "\n"):find("Fire Oil", 1, true), "routine batches remain in Details")
end

Section("completed and partially completed recipe batches")
local bandage = Link(1251, "Linen Bandage")
mock.fire("LEARNED_SPELL_IN_SKILL_LINE", 3275, 129, true)
mock.fire("TRADE_SKILL_CRAFT_BEGIN", 3275)
Eq(Count(), 0, "a selection, started craft, or guild spell is not a completed recipe")
mock.fire("LEARNED_SPELL_IN_SKILL_LINE", 3275, 129, false)
mock.fire("LEARNED_SPELL_IN_SKILL_LINE", 3275, 129, false)
Eq(Count(), 1, "the learned recipe stays as one record")
Eq(Last().outputItemID, 1251, "the lesson keeps the recipe's output before anything is crafted")
mock.fire("CHAT_MSG_LOOT", "You create: " .. bandage .. "x3.")
Craft(1251, bandage, 1)
Craft(1251, bandage, 2)
Craft(1251, bandage, 10, nil, { firstCraftReward = true })
mock.fire("TRADE_SKILL_CLOSE")
Step(3)
local batch = Last()
Eq(Count(), 2, "created-item chat does not duplicate results")
Eq(batch.quantity, 3, "only actually completed quantity is kept")
Eq(batch.crafts, 2, "two observed completions form one batch")
Check(batch.first and Work.Learned(j, batch.recipeID, batch.t), "the first recipe craft can find its actual learning")
Eq(batch.profession, "First Aid", "profession is read from the same recipe")
mock.fire("TRADE_SKILL_CRAFT_BEGIN", 3275)
Craft(1251, bandage, 4, nil, { operationID = 17, multicraft = 2 })
Craft(1251, bandage, 4, nil, { operationID = 17, multicraft = 2 })
mock.fire("CHAT_MSG_LOOT", "You create: " .. bandage .. "x2.")
mock.fire("CHAT_MSG_LOOT", "You create: " .. bandage .. "x2.")
Step(3)
Eq(batch.quantity, 3, "a new batch did not change the completed partial batch")
Eq(Last().quantity, 4, "split echoes and a duplicate operation leave the actual completed quantity")
Eq(Last().crafts, nil, "a duplicated operation did not count as another completed cast")
Step(125)
mock.fire("TRADE_SKILL_CRAFT_BEGIN", 3275)
mock.fire("CHAT_MSG_LOOT", "You create: " .. bandage .. ".")
Step(3)
Eq(Last().quantity, 1, "a self-created receipt is kept if the client has no result")
Eq(Last().first, nil, "a later batch does not claim a first")
Eq(Last().itemGUID, nil, "a stack receipt has no physical copy")
local repeatCraft = Last()
Eq(OutingEpisode(repeatCraft.t, repeatCraft.t + 1, { repeatCraft }), nil,
    "making another batch is work for Details until it has a notable outcome")
local repeatOuting = { from = repeatCraft.t, to = repeatCraft.t + 1, workmanship = { repeatCraft } }
local oldKey = "workmanship:" .. repeatCraft.diaryRecordID
local remembered = ns.UI.JourneyText.PlanOuting(repeatOuting, j, nil, { selected = { passage = oldKey } })
Eq(remembered.episodes[repeatOuting].id, oldKey, "the reader can still see a batch story they deliberately chose before")
local firstCraft = OutingEpisode(batch.t, batch.t + 1, { batch })
Check(firstCraft, "the learned recipe has its first craft story")
Eq(firstCraft.text, "I made 3 × Linen Bandage from my new recipe.",
    "the earlier recipe and the first batch read in order")

local firstDated = { kind = "day", from = batch.t, to = batch.t + 1, workmanship = { batch } }
local datedCraft = ns.UI.JourneyText.PlanOuting(firstDated, j).episodes[firstDated]
Eq(datedCraft.text, firstCraft.text, "the dated story keeps the exact amount in the main prose")
Eq(datedCraft.sources, nil, "expanded dated Details does not restate the same completed batch")
Eq(datedCraft.records[1], batch, "the craft still supports the dated story")
Eq(datedCraft.records[2], Work.Learned(j, batch.recipeID, batch.t), "the recipe still supports the dated story")

Section("one crafted copy and its first wear and replacement")
local cloak = Link(2570, "Linen Cloak")
local exact, clone = "Item-1-0-71", "Item-1-0-72"
mock.fire("TRADE_SKILL_CRAFT_BEGIN", 2387)
Craft(2570, cloak, 1, exact)
local made = Last()
mock.equipped[15] = { link = cloak, itemGUID = clone }
mock.fire("PLAYER_EQUIPMENT_CHANGED", 15, true)
Eq(made.wear, nil, "putting on another copy with the same link cannot mark wear")
local unlinked = OutingEpisode(made.t, made.t + 1, { made })
Check(unlinked and not unlinked.item and not unlinked.text:find("I equipped", 1, true),
    "an identical cloak cannot turn the craft into a first-wear story")
mock.equipped[15].itemGUID = exact
mock.fire("PLAYER_EQUIPMENT_CHANGED", 15, true)
Check(made.wear and made.wear.t == mock.now, "the exact copy can be worn in an empty slot")
local worn = OutingEpisode(made.t, made.t + 1, { made })
Check(worn and worn.item == made and worn.text:find("I equipped Linen Cloak, which I’d made", 1, true)
    and not worn.text:find("first time", 1, true), "the exact copy's recorded wear supports the item history")
local laterAt = made.t + ns.DAY
local earlierCraft = { kind = "craft", t = made.t, name = "Bronze Shortsword",
    itemGUID = "Item-1-0-73", wear = { t = laterAt } }
local laterOuting = { from = laterAt, to = laterAt + 1 }
local laterWear = ns.UI.JourneyText.PlanOuting(laterOuting, { workmanship = { earlierCraft } }).episodes[laterOuting]
Eq(laterWear.text, "I equipped Bronze Shortsword, which I’d made on " .. ns.UI.Format.DayMonth(made.t, laterAt) .. ".",
    "equipping a crafted weapon keeps the earlier date even without a recorded place")
local hiddenWear = { t = made.wear.t, itemGUID = exact, custom = { hidden = true } }
local hiddenHistory = { workmanship = { made }, upgrades = { hiddenWear } }
local hiddenOuting = { from = made.t, to = made.wear.t + 1 }
Eq(ns.UI.JourneyText.PlanOuting(hiddenOuting, hiddenHistory).episodes[hiddenOuting], nil,
    "a hidden exact wear cannot reappear as part of a craft story")
local changed = Link(2570, "Linen Cloak", 33)
Craft(2570, changed, nil, exact, { isEnchant = true })
Eq(Last(), made, "an unverified enchant link doesn't assert a target")
mock.equipped[15].link = changed
Craft(2570, changed, nil, exact, { isEnchant = true })
Eq(Last().kind, "enchant", "confirmed enchant target becomes its own fact")
Upgrades.Saw(j, 15, "piece", changed, exact)
local new = Link(3319, "Short Cloak")
local replacementKey = Upgrades.Key(new)
Upgrades.Arrived(j, { key = replacementKey, link = new, quality = 2, equipLoc = "INVTYPE_CLOAK" },
    { t = mock.now, level = 18 })
Step(30)
local was, gift, storyID = Upgrades.Before(j, 15, "piece")
Upgrades.PutOn(j, replacementKey, { t = mock.now, level = 18, slot = 15, kind = "piece",
    was = was, wasGift = gift, wasStory = storyID })
local replacement = Upgrades.Confirm(j, replacementKey)
local story = Upgrades.ItemStory(j, replacement, true)
Eq(story and story.item, made, "the replacement points back to the actual crafted copy")
Eq(Upgrades.ItemStory(j, made).replacement, replacement, "pressing the craft can find the replacement")
Check(Upgrades.ItemStory(j, made).enchanted, "the item story also knows exact enchantment")
Check(Upgrades.Story.Has(replacement), "an upgrade can offer a replacement's earlier story")

Section("an identical equipped copy cannot inherit the craft's upgrade")
local silk = Link(4327, "Silk Cloak")
local silkKey, silkID = Upgrades.Key(silk), "Item-1-0-81"
mock.itemInfo[4327] = { classID = 4, subclassID = 1, equipLoc = "INVTYPE_CLOAK" }
Craft(4327, silk, 1, silkID)
Upgrades.Arrived(j, { key = silkKey, link = silk, quality = 2, equipLoc = "INVTYPE_CLOAK" },
    { t = mock.now, level = 18 })
mock.equipped[15] = { link = silk, quality = 2, itemGUID = silkID }
mock.fire("PLAYER_EQUIPMENT_CHANGED", 15, true)
local fitting = Upgrades.Candidate(j, silkKey)
Eq(fitting and fitting.on and fitting.on.storyCopy, silkID, "the tracked copy began its fitting")
mock.equipped[15].itemGUID = "Item-1-0-82"
mock.fire("PLAYER_EQUIPMENT_CHANGED", 15, true)
Step(125)
local upgrades = Upgrades.List(j)
local ordinary = upgrades[#upgrades]
local _, _, previousCopy = Upgrades.Before(j, 15, "piece")
Check(ordinary.key == silkKey and ordinary.itemGUID == nil and previousCopy == nil,
    "the ordinary upgrade or its eventual replacement asserted the identical crafted copy")

Section("exact copies join only a completed accepted trade")
local bag = Link(4496, "Small Brown Pouch")
local bagID = "Item-1-0-73"
mock.fire("TRADE_SKILL_CRAFT_BEGIN", 6686)
Craft(4496, bag, 1, bagID)
local madeBag = Last()
local function Offer(guid, slot)
    slot = slot or 1
    mock.SetUnit("NPC", F.STRANGER)
    mock.trade = { given = {}, received = {} }
    mock.fire("TRADE_SHOW")
    cursor = guid and { itemGUID = guid, link = bag }
    if cursor then offers[slot](nil, "LeftButton", false) end
    if slot == 3 then mock.trade.given[1] = { name = "Small Brown Pouch", link = bag, count = 1 } end
    mock.trade.given[slot] = { name = "Small Brown Pouch", link = bag, count = 1 }
    mock.fire("TRADE_PLAYER_ITEM_CHANGED", slot)
    mock.fire("TRADE_ACCEPT_UPDATE", 1, 1)
    cursor = nil
end
Offer(bagID)
mock.fire("UI_INFO_MESSAGE", 250)
Eq(madeBag.recipient, nil, "cancellation leaves the craft alone")
Offer("Item-1-0-74")
mock.fire("UI_INFO_MESSAGE", 251)
Eq(madeBag.recipient, nil, "the same link isn't a physical item match")
Offer(bagID)
mock.fire("TRADE_PLAYER_ITEM_CHANGED", 1)
mock.fire("TRADE_ACCEPT_UPDATE", 0, 0)
mock.fire("TRADE_ACCEPT_UPDATE", 1, 1)
mock.fire("UI_INFO_MESSAGE", 251)
Eq(madeBag.recipient, nil, "an accepted replacement with the same link loses the stale association")
Step(31)
Offer(bagID, 3)
mock.trade.given = {}
mock.fire("TRADE_PLAYER_ITEM_CHANGED", 1)
mock.fire("TRADE_CLOSED")
mock.fire("UI_INFO_MESSAGE", 251)
local sent = Upgrades.ItemStory(j, madeBag)
Check(sent and sent.trade and sent.person == F.STRANGER.guid, "the accepted exact copy links to the retained trade")
local exactLeg = sent.trade.context.given[2]
Eq(sent.trade.context.given[1].itemGUID, nil, "the otherwise identical unproven trade leg has no instance ID")
Eq(exactLeg.itemGUID, bagID, "only the exact captured outgoing leg identifies the crafted copy")
Eq(exactLeg.slot, 3, "the original slot survives compaction into the second receipt leg")
Eq(madeBag.tradeSlot, 3, "the exact crafted copy remembers its confirmed outgoing slot")
local exactRef = ns.History.TradeLineRef(sent.trade, "given", 3)
Eq(ns.History.Resolve(ns.ownGUID, exactRef).record, exactLeg, "shared history resolves the exact leg")
local exactTrade = ns.History.Query(ns.ownGUID, { domain = "interactions", role = "given",
    subject = { kind = "itemCopy", id = bagID } })
Eq(#exactTrade.rows, 1, "exact outgoing copy and direction are independently queryable")
Eq(exactTrade.rows[1].record, sent.trade, "exact copy and receipt views point to the same settled transaction")
exactLeg.itemGUID = "Item-1-0-OTHER"
Check(not Upgrades.ItemStory(j, madeBag).trade, "a corrected identical replacement in the same slot breaks exact-copy continuity")
exactLeg.itemGUID = bagID
local beforeTransfer = OutingEpisode(madeBag.t, sent.trade.time, { madeBag })
Check(beforeTransfer and not beforeTransfer.person, "the earlier outing cannot give away the later trade")
local transfer = OutingEpisode(sent.trade.time, sent.trade.time + 1)
Check(transfer and transfer.person == F.STRANGER.guid and transfer.item == madeBag
    and transfer.text:find("the Small Brown Pouch", 1, true)
    and transfer.text:find("I gave ", 1, true),
    "the completed one-way transfer recalls the earlier craft")
sent.trade.context.moneyReceived = 100
local exchange = OutingEpisode(sent.trade.time, sent.trade.time + 1)
Check(exchange and exchange.text:find("I traded ", 1, true), "a recorded payment makes the transfer an exchange")
sent.trade.context.moneyReceived = nil
local oldTradeZone = sent.trade.subZone
sent.trade.subZone = "Stonebrook Ford"
local afterMaking = OutingEpisode(madeBag.t, sent.trade.time + 1, { madeBag })
Check(afterMaking and afterMaking.text:find("I gave ", 1, true)
    and afterMaking.text:find("At Stonebrook Ford", 1, true)
    and afterMaking.text:find("I’d made", 1, true),
    "the exact copy links the gift at its own recorded place to the earlier craft")
sent.trade.subZone = oldTradeZone
madeBag.wear = { t = sent.trade.time - 1 }
local complete = OutingEpisode(madeBag.t, sent.trade.time + 1, { madeBag })
Check(complete and complete.item == madeBag and complete.text:find("I wore the piece, then gave it to ", 1, true),
    "wear and trade of the same copy are told in their recorded order")
madeBag.wear = nil
madeBag.custom = { hidden = true }
Eq(OutingEpisode(sent.trade.time, sent.trade.time + 1), nil, "an excluded craft cannot reappear through its trade")
madeBag.custom = nil

Section("actual fishing and confirmed bandaging")
local fish = Link(6289, "Raw Longjaw Mud Snapper")
local function Fishing(source, take, receiptFirst)
    mock.loot = { { link = fish, sources = { source, 1 } } }
    mock.fire("UNIT_SPELLCAST_CHANNEL_START", "player", "Cast-fishing", 7620)
    mock.fire("UNIT_SPELLCAST_CHANNEL_STOP", "player", "Cast-fishing", 7620)
    mock.fire("LOOT_READY", true)
    mock.fire("LOOT_OPENED", true, false)
    if receiptFirst then mock.fire("CHAT_MSG_LOOT", "You receive loot: " .. fish .. ".") end
    if take then mock.fire("LOOT_SLOT_CLEARED", 1) end
    mock.fire("LOOT_CLOSED")
    if not receiptFirst then mock.fire("CHAT_MSG_LOOT", "You receive loot: " .. fish .. ".") end
end
local bobber = "GameObject-0-1-1412-9-35591-000000001"
Step(1)
local count = Count()
Fishing("Creature-0-1-1412-9-35591-000000001", true, false)
Fishing(bobber, false, true)
Eq(Count(), count, "a corpse or a receipt with an unlooted bobber proves no catch")
local previousSubZone = mock.subZone
mock.subZone = "Stonewater Pier"
Fishing(bobber, true, true)
Check(Last().kind == "fish" and Last().first, "a confirmed first catch is saved")
local firstCatch = Last()
local discovery = OutingEpisode(firstCatch.t, firstCatch.t + 1, { firstCatch })
Check(discovery and discovery.text:find("I caught my first recorded Raw Longjaw Mud Snapper", 1, true),
    "the first catch is told as a recorded discovery")
Step(930)
Fishing(bobber, true, false)
Check(Last().kind == "fish" and Last().returned and not Last().first, "a spaced return to the same waters is a new visit")
local catch = Last()
local fishing = { from = catch.t, to = catch.t + 1, workmanship = { catch } }
local fishingPlan = ns.UI.JourneyText.PlanOuting(fishing, j)
Eq(fishingPlan.episodes[fishing], nil, "a later catch at the same waters does not repeat the first discovery as a headline")
local returned = fishingPlan.options[fishing][1]
Check(returned and returned.text == "I fished at Stonewater Pier again and caught Raw Longjaw Mud Snapper."
    and returned.records[1] == catch, "the repeat catch names the waters in its story")
Eq(returned and returned.relatedAt, firstCatch.t, "the fishing return links the earlier catch at the same waters")
Check(returned and returned.relatedAvailable and returned.relatedAvailable(), "the earlier catch is available to reread")
firstCatch.custom = { hidden = true }
Check(not returned.relatedAvailable(), "an excluded catch no longer supplies a reading destination")
local withoutEarlierCatch = ns.UI.JourneyText.PlanOuting(fishing, j).options[fishing][1]
Check(withoutEarlierCatch and not withoutEarlierCatch.relatedAt, "the hidden earlier catch cannot supply a new link")
firstCatch.custom = nil
Step(1)
Offer(nil)
mock.fire("UI_INFO_MESSAGE", 251)
Step(1)
Fishing(bobber, true, false)
Check(Last() ~= catch and Last().kind == "fish", "a settled trade separates matching catches without changing the ordinary fish story")
Eq(catch.quantity, 1, "the earlier catch keeps its own amount before the trade")
Eq(Last().quantity, 1, "the later catch keeps its distinct amount")
Step(10)
mock.subZone = "Glasswater Bank"
Fishing(bobber, true, false)
Step(10)
mock.subZone = "Stonewater Pier"
Fishing(bobber, true, false)
local revisited = Last()
Eq(revisited.returned, "moved", "a catch elsewhere separates visits to the original waters")
local returnStory = OutingEpisode(revisited.t, revisited.t + 1, { revisited })
Eq(returnStory and returnStory.text, "I returned to the same waters and caught Raw Longjaw Mud Snapper at Stonewater Pier.",
    "the diary tells the recorded return and catch")
Eq(Work.Words(revisited), "You caught Raw Longjaw Mud Snapper on a return visit.",
    "the ledger names the catch and the return")
local savedSubZone, savedZone = revisited.subZone, revisited.zone
revisited.subZone = nil
local zoneReturn = OutingEpisode(revisited.t, revisited.t + 1, { revisited })
Eq(zoneReturn and zoneReturn.text, "I returned to the same waters and caught Raw Longjaw Mud Snapper in Mulgore.",
    "a recorded zone can name the place when the subzone is missing")
revisited.zone = nil
local unnamedReturn = OutingEpisode(revisited.t, revisited.t + 1, { revisited })
Eq(unnamedReturn and unnamedReturn.text, "I caught Raw Longjaw Mud Snapper on a return visit.",
    "older records without a place name still describe the catch and return")
revisited.subZone, revisited.zone = savedSubZone, savedZone
local originalFishingPosition = mock.position
mock.position = { x = originalFishingPosition.x + 0.12, y = originalFishingPosition.y }
Step(10)
Fishing(bobber, true, false)
mock.position = originalFishingPosition
Step(10)
Fishing(bobber, true, false)
local sameLandmarkReturn = Last()
Eq(sameLandmarkReturn.returned, "moved", "moving between fishing spots can stay within one landmark")
local localReturn = OutingEpisode(sameLandmarkReturn.t, sameLandmarkReturn.t + 1, { sameLandmarkReturn })
Eq(localReturn and localReturn.text, returnStory.text, "the return belongs to the waters even within one landmark")
local placePhrases = ns.Locale.grammar.SUBZONES
ns.Locale.grammar.SUBZONES = { ["Stonewater Pier"] = { at = "am Steinwassersteg" } }
local fallbackReturn = OutingEpisode(revisited.t, revisited.t + 1, { revisited })
Eq(fallbackReturn and fallbackReturn.text, returnStory.text, "the English fallback keeps its English place phrase")
local returnKey = "I returned to the same waters and caught %1$s %2$s.##zone"
local originalReturnWords = rawget(ns.L, returnKey)
ns.L[returnKey] = "%2$s fing ich %1$s, als ich wieder dort angelte."
local translatedReturn = OutingEpisode(revisited.t, revisited.t + 1, { revisited })
Eq(translatedReturn and translatedReturn.text,
    "am Steinwassersteg fing ich Raw Longjaw Mud Snapper, als ich wieder dort angelte.",
    "a translated return uses the locale's place grammar and argument order")
ns.L[returnKey], ns.Locale.grammar.SUBZONES = originalReturnWords, placePhrases
mock.subZone = previousSubZone
Step(1)
mock.SetUnit("target", F.STRANGER)
mock.fire("UNIT_SPELLCAST_SENT", "player", ns.Characters.FullName(F.STRANGER.guid), "Cast-bandage", 746)
mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-other", 746)
Eq(Last().kind, "fish", "another cast doesn't stand in for the bandage")
mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-bandage", 746)
Eq(Last().patient, F.STRANGER.guid, "a uniquely observed recipient can be recorded")
Eq(Last().recipeID, nil, "bandaging keeps no inferred link to made stacks")

Section("routine bandaging remains a detail of the outing")
local aid, text = Last(), ns.UI.JourneyText
local context = { me = ns.ownGUID, notes = {}, visits = {}, sessions = {} }
local outing = ns.JourneyRecap.Gather(j, aid.t, aid.t + 1, context)
outing.kind = "day"
local plan = text.PlanOuting(outing, j)
Eq(plan.episodes[outing], nil, "a successful cast alone does not supply a main story")
Eq(#plan.options[outing], 0, "routine bandaging is not a story choice")
local account = text.OutingStory(outing, mock.now, nil, plan)
local bandaging = "I bandaged " .. ns.Characters.FullName(F.STRANGER.guid) .. "."
Check(table.concat(account.details, " "):find(bandaging, 1, true), "Details still names the recorded recipient")
outing.passage = { kind = "detail", mapID = aid.mapID }
Check(not (text.DayPassage(outing, mock.now, {}) or ""):find(bandaging, 1, true),
    "a day overview's fallback does not promote a bandage either")
Check(not ns.JourneyDays.HasCards({ workmanship = { aid } }), "a bandage alone does not create a dated entry")
for _, moment in ipairs(ns.JourneyRecap.Moments(j, outing, context, true)) do
    Check(moment.work ~= aid, "routine bandaging has no dedicated map highlight")
end

Section("read the crafted copy and its exact trade")
ns.UI.ShowJournal()
ns.UI.SetJournalView("journey")
local page, mark = ns.UI.JourneyPage(), nil
for _, at in ipairs(T.DiaryPages(page)) do
    T.OpenDiaryPage(page, at.i, at.k)
    for _, plate in ipairs(page.plates) do
        for _, candidate in ipairs(plate:Marks()) do
            for _, moment in ipairs(candidate.frame.spot and candidate.frame.spot.list or {}) do
                if candidate.frame.action and moment.work == madeBag then mark = candidate end
            end
        end
    end
    if mark then break end
end
Check(mark, "the craft has a readable action on the route's plate")
mark.frame.scripts.OnMouseUp(mark.frame, "LeftButton")
local view = Upgrades.Story.View()
Check(view and view:IsShown(), "the map mark opens the existing Item story")
for _ = 1, #view.stories do
    if view.title:GetText() == "Small Brown Pouch" then break end
    view.nextItem:Click()
end
Eq(view.title:GetText(), "Small Brown Pouch", "a nearby craft doesn't hide the bag")
Check(view.prose[1]:GetText():find("You made it", 1, true), "the sheet describes where it was made")
Check(view.trade:IsShown(), "the exact trade is available from the craft")
view.trade:Click()
Check(view.prose[2]:GetText():find("Small Brown Pouch", 1, true), "the sheet reads the retained trade")
view.trade:Click()
view.back:Click()
Check(not view:IsShown(), "closing the item story returns to its plate")

mark.frame.scripts.OnMouseUp(mark.frame, "LeftButton")
for _ = 1, #view.stories do
    if view.title:GetText() == "Small Brown Pouch" then break end
    view.nextItem:Click()
end
Check(view.history:IsShown(), "the craft and confirmed handoff have related pages")
view.history:Click()
local history = ns.UI.YourDiary.MemoryHistory.View()
local checkpoints = history and history.rows.data or {}
Eq(#checkpoints, 2, "the item has one craft and one exact transfer checkpoint")
Eq(checkpoints[1].words, "You made it.", "the craft remains the first checkpoint")
Eq(checkpoints[2].words, "You gave it to " .. ns.Characters.FullName(F.STRANGER.guid) .. ".",
    "the retained exact trade identifies the recipient")
local Diary = ns.UI.YourDiary
Check(Diary.OpenOutingAt(madeBag.t), "the craft has a dated starting page")
local tradeEntry, tradeOuting = Diary.OutingAt(sent.trade.time)
history.rows:Reveal(2)
history.rows:RowOf(2):Click()
Check(tradeEntry and page.open == tradeEntry.index and page.piece == tradeOuting,
    "opening the transfer checkpoint reveals its dated outing")
Check(Diary.ReturnToOuting(), "the reader can return to the item's checkpoints")
local restored = ns.UI.YourDiary.MemoryHistory.View()
Check(restored and restored.rows.data[2], "return opens the same related pages")
restored.back:Click()

Section("an enchant is readable alongside a gift's original trade")
local gift, giftID = Link(2501, "Given Blade"), "Item-1-0-83"
mock.SetUnit("NPC", F.STRANGER)
mock.trade = { given = {}, received = { { name = "Given Blade", link = gift, count = 1 } } }
mock.fire("TRADE_SHOW")
mock.fire("TRADE_ACCEPT_UPDATE", 1, 1)
mock.fire("UI_INFO_MESSAGE", 251)
local received = ns._test.LatestInteraction(F.STRANGER.guid, "trade")
local givenUpgrade = ns.Journey.Append(j, "upgrades", { t = mock.now, level = 18, receivedLevel = 18,
    key = Upgrades.Key(gift), link = gift, from = "trade", itemGUID = giftID,
    guid = F.STRANGER.guid, tradeId = received.context.tradeId, was = {} })
local receiptOuting = { from = mock.now, to = mock.now + 1, wornPieces = { givenUpgrade } }
local receipt = ns.UI.JourneyText.PlanOuting(receiptOuting, j).episodes[receiptOuting]
Check(receipt and receipt.person == F.STRANGER.guid and receipt.item == givenUpgrade
    and receipt.text == "I equipped Given Blade, which I’d received from " .. ns.Characters.FullName(F.STRANGER.guid) .. ".",
    "the wear sentence names where that exact copy came from")
Eq(receipt.claims[1].predicate, "item.worn", "wear has its own claim")
Eq(receipt.claims[2].predicate, "item.received", "the transfer has a separate receipt claim")
givenUpgrade.itemGUID = nil
Eq(ns.UI.JourneyText.PlanOuting(receiptOuting, j).episodes[receiptOuting].text, "I put on Given Blade.",
    "an unidentified copy still records the wear")
givenUpgrade.itemGUID = giftID
Step(1)
local enchantedGift = Link(2501, "Given Blade", 33)
mock.equipped[16] = { link = enchantedGift, itemGUID = giftID }
Craft(2501, enchantedGift, nil, giftID, { isEnchant = true })
Upgrades.Story.Open({ givenUpgrade })
Check(view.trade:IsShown() and view.nextItem:IsShown(), "the enchant displaced the gift's original trade")
view.nextItem:Click()
Check(view.prose[1]:GetText():find("You enchanted it", 1, true), "the gift has no way to read its later enchant")
view.back:Click()

Section("the map opens a completed partial batch and its learned recipe")
local batchMark
for _, at in ipairs(T.DiaryPages(page)) do
    T.OpenDiaryPage(page, at.i, at.k)
    for _, plate in ipairs(page.plates) do
        for _, candidate in ipairs(plate:Marks()) do
            for _, moment in ipairs(candidate.frame.spot and candidate.frame.spot.list or {}) do
                if moment.work == batch and candidate.frame.action then batchMark = candidate end
            end
        end
    end
    if batchMark then break end
end
Check(batchMark, "a completed batch had no readable mark")
batchMark.frame.scripts.OnMouseUp(batchMark.frame, "LeftButton")
for _ = 1, #view.stories do
    if view.stories[view.index].record == batch then break end
    view.nextItem:Click()
end
Eq(view.title:GetText(), "Linen Bandage", "the batch did not use the Item story sheet")
Check(view.prose[1]:GetText():find("3 × Linen Bandage", 1, true), "the card omitted the actual partial yield")
Check(view.prose[2]:GetText():find("You learned the recipe", 1, true), "same-second observed learning lost its link")
Check(not view.trade:IsShown() and not view.worn:IsShown(), "the stack borrowed an exact copy's story")
view.back:Click()

Section("distinct batches, delayed receipts and a long run of completions")
Step(60)
mock.fire("TRADE_SKILL_CRAFT_BEGIN", 3275)
mock.fire("CHAT_MSG_LOOT", "You create: " .. bandage .. "x2.")
mock.now = mock.now + 3 -- The receipt timer has not run yet when another craft completes.
Craft(1251, bandage, 1, nil, { operationID = 100 })
Step(1)
local longBatch = Last()
Eq(longBatch.quantity, 3, "a stale echo check discarded a real pending chat receipt")
for i = 1, 2 do
    Step(40)
    Craft(1251, bandage, 1, nil, { operationID = 100 + i })
end
Check(Last() == longBatch and longBatch.quantity == 5 and longBatch.recipeID == 3275,
    "a long uninterrupted batch lost recipe linkage or completed results")
mock.fire("UPDATE_TRADESKILL_CAST_STOPPED", false)
mock.fire("TRADE_SKILL_CRAFT_BEGIN", 3275)
mock.fire("CHAT_MSG_LOOT", "You create: " .. bandage .. ".")
mock.fire("UPDATE_TRADESKILL_CAST_STOPPED", false)
Step(3)
Check(Last() ~= longBatch and Last().quantity == 1 and longBatch.quantity == 5,
    "a receipt across a new begin stays independent even within the prompt window")
mock.fire("TRADE_SKILL_CRAFT_BEGIN", 3275)
mock.fire("CHAT_MSG_LOOT", "You create: " .. bandage .. "x2.")
Step(3)
Check(Last() ~= longBatch and Last().quantity == 2 and longBatch.quantity == 5,
    "the previous batch consumed a new batch's receipt")

Section("recipe learning can arrive before its profession metadata")
local learnedAt, firstCount = mock.now, Count()
mock.fire("NEW_RECIPE_LEARNED", 77750)
Eq(Count(), firstCount, "unresolved metadata was written immediately")
recipes[77750] = { itemID = 90070, name = "Learned Linen Pattern", skill = "Tailoring", id = 197 }
mock.fire("TRADE_SKILL_CRAFT_BEGIN", 77750)
Craft(90070, Link(90070, "Learned Linen Pattern"), 2)
local firstWork = Last()
Step(1)
local learned = Last()
Check(learned.kind == "learn" and learned.recipeID == 77750 and learned.t == learnedAt,
    "the learning signal lost its observed recipe or time")
mock.fire("LEARNED_SPELL_IN_SKILL_LINE", 77750, 197, false)
Eq(Count(), firstCount + 2, "the second learning signal duplicated the milestone")
Eq(Upgrades.ItemStory(j, firstWork).learned, learned, "late resolution rewrote the same-second learning order")
recipes[77751] = { itemID = 90071, name = "Another Pattern", skill = "Tailoring", id = 197 }
mock.fire("TRADE_SKILL_CRAFT_BEGIN", 77751)
local line = "You create: " .. Link(90071, "Another Pattern") .. "."
for _ = 1, 2 do mock.fire("CHAT_MSG_LOOT", line, nil, nil, nil, nil, nil, nil, nil, nil, nil, 450) end
mock.fire("NEW_RECIPE_LEARNED", 77751)
Step(3)
local beforeLearning = Last()
Check(beforeLearning.quantity == 1 and Upgrades.ItemStory(j, beforeLearning).learned == nil,
    "duplicated chat or deferred persistence changed what was observed before learning")

Section("an enchant can settle after the result, on the same identifiable piece")
local enchantCount = Count()
local finalGift = Link(2501, "Given Blade", 69)
recipes[77752] = { itemID = 2501, name = "An Unrelated Enchant", skill = "Enchanting", id = 333 }
mock.fire("TRADE_SKILL_CRAFT_BEGIN", 77752)
Craft(2501, finalGift, 1, giftID, { isEnchant = true, operationID = 200 })
Eq(Count(), enchantCount, "the in-flight target was credited before being verified")
mock.equipped[16].link = finalGift
Step(1)
Check(Count() == enchantCount + 1 and Last().kind == "enchant" and Last().itemGUID == giftID and Last().quantity == nil,
    "the settled exact enchant was lost or counted as another created item")
Eq(Last().recipeID, nil, "the target's enchant borrowed the currently selected recipe")
local noRouteResult = Link(2501, "Given Blade", 99)
Craft(2501, noRouteResult, 1, giftID, { isEnchant = true, operationID = 201 })
ns.SetSetting("keepRoute", false)
ns.SetSetting("keepRoute", true)
mock.equipped[16].link = noRouteResult
Step(2)
Eq(Count(), enchantCount + 1, "an enchant from before the route was paused returned afterwards")

Section("exact replacements can happen in the same server second")
local sameSecond = Link(2570, "Another Linen Cloak")
local sameID = "Item-1-0-91"
Craft(2570, sameSecond, nil, sameID)
local sameTime = Last()
Check(sameTime.itemGUID == sameID and sameTime.quantity == 1, "a non-stackable result lost its exact copy when quantity was absent")
Work.Wear(j, sameID, 18, mock.now)
local different = Link(91200, "Another Cloak")
local nextKey = Upgrades.Key(different)
Upgrades.Arrived(j, { key = nextKey, link = different, quality = 2 }, { t = mock.now, level = 18 })
Upgrades.PutOn(j, nextKey, { t = mock.now, level = 18, slot = 15, kind = "piece", was = sameSecond, wasStory = sameID })
local nextCopy = Upgrades.Confirm(j, nextKey)
Eq(Upgrades.ItemStory(j, sameTime).replacement, nextCopy, "the exact replacement was lost to the timestamp tie")

Section("a later meeting with the wearer of the exact crafted gift")
local function HandOff(link, guid, recipient)
    mock.SetUnit("NPC", recipient)
    mock.trade = { given = {}, received = {} }
    mock.fire("TRADE_SHOW")
    cursor = { itemGUID = guid, link = link }
    offers[1](nil, "LeftButton", false)
    mock.trade.given[1] = { name = Work.Name(link), link = link, count = 1 }
    mock.fire("TRADE_PLAYER_ITEM_CHANGED", 1)
    mock.fire("TRADE_ACCEPT_UPDATE", 1, 1)
    mock.fire("UI_INFO_MESSAGE", 251)
    cursor = nil
end

Step(61)
local gift, copyID = Link(2570, "Linen Cloak"), "Item-1-0-156"
local recipient = F.GARRICK
Craft(2570, gift, 1, copyID)
local craft = Last()
HandOff(gift, copyID, recipient)
Eq(craft.recipient, recipient.guid, "a completed trade links the gift to its recipient")

Step(61)
mock.SetUnit("target", F.PUG)
wornItem = { link = gift, itemGUID = copyID }
local before = #inspectRequests
mock.fire("PLAYER_TARGET_CHANGED")
Eq(#inspectRequests, before, "another wearer is not an inspection target for this hand-off")

mock.SetUnit("target", recipient)
wornItem.itemGUID = "Item-1-0-157"
mock.fire("PLAYER_TARGET_CHANGED")
Eq(#inspectRequests, before + 1, "the known recipient can be inspected without adding them to the diary")
mock.fire("INSPECT_READY", recipient.guid)
Eq(Last(), craft, "an identical link cannot confirm the exact gift is worn")
Step(4)
mock.fire("PLAYER_TARGET_CHANGED")
Eq(#inspectRequests, before + 1, "checking the gift does not repeatedly inspect the same recipient")

Step(61)
wornItem.link, wornItem.itemGUID = Link(2570, "Linen Cloak", 42), nil
mock.fire("PLAYER_TARGET_CHANGED")
mock.fire("INSPECT_READY", recipient.guid)
Eq(Last(), craft, "the same item ID with a different variant is insufficient")

Step(61)
wornItem.link, wornItem.itemGUID = gift, copyID
mock.fire("PLAYER_TARGET_CHANGED")
mock.fire("INSPECT_READY", recipient.guid)
local seen = Last()
Check(seen ~= craft and seen.recipient == recipient.guid, "wearing the exact gift is recorded at the later meeting")
Eq(seen.certainty, "exact", "the observed item ID confirms the exact copy")
local witness = OutingEpisode(seen.t, seen.t + 1, { seen })
Check(witness and witness.text:find("I saw ", 1, true) and witness.text:find("Linen Cloak I’d made", 1, true),
    "the later meeting has its own first-person story")
Eq(witness.person, recipient.guid, "the story links to the wearer")
Eq(witness.relatedAt, craft.t, "the later story links back to crafting the item")
Step(1)
ns.UI.RefreshJourneyPage(false)
Check(Upgrades.Story.Open({ craft }), "the original craft can be read after the encounter")
Check(view.history:IsShown(), "the crafted item's related pages can show the later sighting")
view.history:Click()
local pages = ns.UI.YourDiary.MemoryHistory.View()
local lastCheckpoint = #pages.rows.data
local laterPage = pages.rows.data[lastCheckpoint]
Check(laterPage and laterPage.key == "seenWearing" and laterPage.words:find("wearing it", 1, true),
    "the last item checkpoint links to the confirmed later sighting")
local laterEntry, laterOuting = Diary.OutingAt(seen.t)
pages.rows:Reveal(lastCheckpoint)
pages.rows:RowOf(lastCheckpoint):Click()
Check(laterEntry and page.open == laterEntry.index and page.piece == laterOuting,
    "opening the sighting checkpoint reveals its dated outing")
Check(Diary.ReturnToOuting(), "the reader can return to the item's checkpoints")
pages.back:Click()
Check(not ns.GearHistory.ForPerson(recipient.guid), "the focused inspection does not save a stranger's whole outfit")

Step(61)
mock.fire("PLAYER_TARGET_CHANGED")
mock.fire("INSPECT_READY", recipient.guid)
Eq(Last(), seen, "the first confirmed wear does not repeat")
ns.Characters.Forget(recipient.guid)
Eq(OutingEpisode(seen.t, seen.t + 1, { seen }), nil, "forgetting the recipient removes the story")

Section("a real hand-off and matching inspect link support a qualified story")
Step(61)
local matching, matchingID = Link(4327, "Linen Pants", 23), "Item-1-0-161"
local ambiguous, firstID, secondID = Link(4327, "Linen Pants"), "Item-1-0-162", "Item-1-0-163"
recipient = F.PUG
Craft(4327, ambiguous, 1, firstID)
HandOff(ambiguous, firstID, recipient)
Step(61)
Craft(4327, ambiguous, 1, secondID)
HandOff(ambiguous, secondID, recipient)
Step(61)
mock.SetUnit("target", recipient)
wornItem = { link = ambiguous }
local beforeWear = Count()
mock.fire("PLAYER_TARGET_CHANGED")
mock.fire("INSPECT_READY", recipient.guid)
Eq(Count(), beforeWear, "an observed link shared by two gifts cannot be assigned to either")

Step(61)
Craft(4327, matching, 1, matchingID)
HandOff(matching, matchingID, recipient)
Step(61)
_G.C_TooltipInfo.GetInventoryItem = nil
wornItem.link = matching:gsub(":10:", ":40:")
mock.fire("PLAYER_TARGET_CHANGED")
mock.fire("INSPECT_READY", recipient.guid)
local matchingWear = Last()
Check(matchingWear.kind == "wornGift" and matchingWear.itemGUID == nil and matchingWear.craftGUID == matchingID,
    "the normalized link records the hand-off relationship without inventing the worn copy ID")
Eq(matchingWear.certainty, "matching", "the stored evidence distinguishes a matching variant")
local matchingStory = OutingEpisode(matchingWear.t, matchingWear.t + 1, { matchingWear })
Check(matchingStory and matchingStory.text:find("wearing something like the Linen Pants I’d made and given them", 1, true),
    "the diary distinguishes a matching variant from the crafted copy")
local giftTrade = ns._test.LatestInteraction(recipient.guid, "trade")
ns.History.EraseRevision(ns.ownGUID, ns.History.TradeLineRef(giftTrade, "given", 1))
Eq(OutingEpisode(matchingWear.t, matchingWear.t + 1, { matchingWear }), nil,
    "erasing the accepted trade item removes the story that depended on it")

Section("a late recipe confirmation can fill in missing profession metadata")
Step(60)
local beforeMetadata, observedLearning = Count(), mock.now
mock.fire("NEW_RECIPE_LEARNED", 77753)
Step(0.5)
Step(0.5)
local fallback = Last()
Check(Count() == beforeMetadata + 1 and fallback.recipeID == 77753 and not fallback.profession,
    "the first confirmation saves one recipe before its metadata is readable")
recipes[77753] = { itemID = 90072, name = "Minor Elixir", skill = "Alchemy", id = 171 }
mock.fire("LEARNED_SPELL_IN_SKILL_LINE", 77753, 171, false)
Eq(Count(), beforeMetadata + 1, "the second confirmation still describes one lesson")
Eq(fallback.profession, "Alchemy", "the existing record receives the readable profession")
Eq(fallback.skillLine, 171, "the existing record receives the readable skill line")
Eq(fallback.t, observedLearning, "the original learning time is retained")

Section("a craft can match recipe details that become readable at completion")
Step(60)
local lateRecipe = { name = "Minor Elixir" }
recipes[77754] = lateRecipe
mock.fire("TRADE_SKILL_CRAFT_BEGIN", 77754)
lateRecipe.itemID, lateRecipe.skill, lateRecipe.id = 90074, "Alchemy", 171
Craft(90074, Link(90074, "Minor Elixir"), 1)
Eq(Last().recipeID, 77754, "a matching result completes the begun recipe context")
Eq(Last().profession, "Alchemy", "the completed craft has its observed profession")
Eq(Last().skillLine, 171, "the completed craft has its observed skill line")

Section("world transitions preserve a same-route confirmed craft receipt")
Step(60)
local beforeTravel = Count()
local firstBrew = Link(90075, "Lesser Elixir")
mock.subZone = "Red Rocks"
mock.fire("CHAT_MSG_LOOT", "You create: " .. firstBrew .. ".")
mock.fire("PLAYER_LEAVING_WORLD")
mock.subZone = "The Golden Plains"
mock.fire("PLAYER_ENTERING_WORLD")
Step(3)
Eq(Count(), beforeTravel + 1, "the confirmed craft survives loading before the receipt timer")
Eq(Last().subZone, "Red Rocks", "the pending receipt retains its original location")

local secondBrew = Link(90076, "Golden Elixir")
mock.fire("CHAT_MSG_LOOT", "You create: " .. secondBrew .. "x2.")
mock.fire("PLAYER_LEAVING_WORLD")
mock.fire("PLAYER_ENTERING_WORLD")
Craft(90076, secondBrew, 2)
Step(3)
Eq(Count(), beforeTravel + 2, "a result around the transition consumes the pending receipt")
Eq(Last().quantity, 2, "the same output is not counted twice")

Section("world transitions retain confirmed recipe and exact enchant evidence")
Step(60)
local beforeLearningLoad = Count()
mock.fire("NEW_RECIPE_LEARNED", 77755)
mock.fire("PLAYER_LEAVING_WORLD")
mock.fire("PLAYER_ENTERING_WORLD")
recipes[77755] = { itemID = 90077, name = "Juniper Elixir", skill = "Alchemy", id = 171 }
Step(1)
Eq(Count(), beforeLearningLoad + 1, "the confirmed learning survives loading for its metadata")
Eq(Last().recipeName, "Juniper Elixir", "the pending learning gets the readable recipe name")

local travelBlade = "Item-1-0-188"
local enchantedBlade = Link(2501, "Travel Blade", 72)
mock.equipped[17] = { itemGUID = travelBlade, link = Link(2501, "Travel Blade") }
Craft(2501, enchantedBlade, 1, travelBlade, { isEnchant = true, operationID = 888 })
mock.fire("PLAYER_LEAVING_WORLD")
mock.fire("PLAYER_ENTERING_WORLD")
Eq(Count(), beforeLearningLoad + 1, "world loading alone proves no enchant")
mock.equipped[17].link = enchantedBlade
Step(1)
Eq(Count(), beforeLearningLoad + 2, "the verified enchant survives world loading")
Eq(Last().itemGUID, travelBlade, "the enchant still belongs to the exact piece")

Section("a queued spell cannot replace the pending First Aid cast")
local beforeQueuedAid = Count()
mock.fire("UNIT_SPELLCAST_SENT", "player", "", "Cast-queued-bandage", 746)
mock.fire("UNIT_SPELLCAST_SENT", "player", "", "Cast-queued-other", 133)
mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-queued-other", 133)
Eq(Count(), beforeQueuedAid, "an unrelated cast still cannot confirm the bandage")
mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-queued-bandage", 746)
mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-queued-bandage", 746)
Eq(Count(), beforeQueuedAid + 1, "the matching success records exactly one bandage")
Eq(Last().itemID, 1251, "the cast retains the original bandage")
mock.fire("UNIT_SPELLCAST_SENT", "player", "", "Cast-interrupted-bandage", 746)
mock.fire("UNIT_SPELLCAST_INTERRUPTED", "player", "Cast-interrupted-bandage", 746)
mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-interrupted-bandage", 746)
Eq(Count(), beforeQueuedAid + 1, "an interrupted cast cannot be confirmed later")

Section("recipe and enchant retries wait for world loading to finish")
Step(60)
local beforeLongLoad, learnedDuringLoad = Count(), mock.now
mock.fire("NEW_RECIPE_LEARNED", 77756)
local loadingBlade = "Item-1-0-189"
local loadingEnchant = Link(2501, "Loading Blade", 74)
mock.equipped[17] = { itemGUID = loadingBlade, link = Link(2501, "Loading Blade") }
Craft(2501, loadingEnchant, 1, loadingBlade, { isEnchant = true, operationID = 889 })
mock.fire("PLAYER_LEAVING_WORLD")
Step(0.5)
Step(0.5)
Eq(Count(), beforeLongLoad, "retry timers cannot settle incomplete evidence during loading")
mock.fire("PLAYER_ENTERING_WORLD")
recipes[77756] = { itemID = 90078, name = "Alder Elixir", skill = "Alchemy", id = 171 }
mock.equipped[17].link = loadingEnchant
Step(0.5)
local learnedAfterLoad, enchantedAfterLoad
for i = beforeLongLoad + 1, Count() do
    local record = Work.List(j)[i]
    if record.kind == "learn" then learnedAfterLoad = record end
    if record.kind == "enchant" then enchantedAfterLoad = record end
end
Eq(Count(), beforeLongLoad + 2, "world entry retries once for each confirmed observation")
Eq(learnedAfterLoad and learnedAfterLoad.recipeName, "Alder Elixir", "learning includes its later-readable name")
Eq(learnedAfterLoad.profession, "Alchemy", "learning includes its later-readable profession")
Eq(learnedAfterLoad.t, learnedDuringLoad, "learning retains its original observation time")
Eq(enchantedAfterLoad and enchantedAfterLoad.itemGUID, loadingBlade, "the enchant still requires the exact piece")
Step(1)
Eq(Count(), beforeLongLoad + 2, "initial timers cannot duplicate the settled observations")

Section("known and unknown recipe metadata share the product's observed history")
do
    Step(60)
    local product = Link(90080, "Sungrass Tonic")
    mock.fire("CHAT_MSG_LOOT", "You create: " .. product .. ".")
    Step(3)
    Check(Last().first and Last().firstProduct and not Last().firstRecipe and not Last().recipeID,
        "the first anonymous receipt establishes the product alone")
    recipes[77760] = { itemID = 90080, name = "Sungrass Tonic", skill = "Alchemy", id = 171 }
    Step(121)
    mock.fire("TRADE_SKILL_CRAFT_BEGIN", 77760)
    Craft(90080, product, 1)
    Check(Last().recipeID == 77760 and Last().firstRecipe and not Last().firstProduct and not Last().first,
        "the first confirmed recipe use does not make the product new again")
    local _, recipeTip = Work.Tip(Last(), mock.now)
    Eq(recipeTip[2], "Your first recorded use of the Sungrass Tonic recipe.", "the card can show the distinct recipe first")
    mock.fire("TRADE_SKILL_CLOSE")

    local known = Link(90081, "Riverleaf Tonic")
    for _, id in ipairs({ 77761, 77762 }) do
        recipes[id] = { itemID = 90081, name = "Riverleaf Tonic", skill = "Alchemy", id = 171 }
        Step(121)
        mock.fire("TRADE_SKILL_CRAFT_BEGIN", id)
        Craft(90081, known, 1)
        Check(Last().recipeID == id and Last().first and Last().firstRecipe,
            "a different confirmed recipe can have its own first use")
        Eq(Last().firstProduct, id == 77761 or nil, "two recipes share one first observed product")
        mock.fire("TRADE_SKILL_CLOSE")
    end
    Step(121)
    mock.fire("CHAT_MSG_LOOT", "You create: " .. known .. ".")
    Step(3)
    Check(not Last().recipeID and not Last().first, "losing recipe metadata also keeps a repeat ordinary")

    Step(121)
    local pending = Link(90084, "Silverleaf Tonic")
    recipes[77764] = { itemID = 90084, name = "Silverleaf Tonic", skill = "Alchemy", id = 171 }
    mock.fire("CHAT_MSG_LOOT", "You create: " .. pending .. ".")
    mock.now = mock.now + 1 -- The new attempt starts before the earlier receipt timer runs.
    mock.fire("TRADE_SKILL_CRAFT_BEGIN", 77764)
    Craft(90084, pending, 1)
    local history = Work.List(j)
    Check(history[#history - 1].first and not history[#history - 1].recipeID
        and Last().recipeID == 77764 and not Last().first, "receipt timing cannot move the first flag to later work")
    Step(3)
end

Section("legacy craft records and seen keys establish history without rewriting the old entry")
do
    Step(121)
    local product = Link(90091, "Copperleaf Tonic")
    local saved = { kind = "craft", t = mock.now - 200, endedAt = mock.now - 200,
        itemID = 90091, recipeID = 77765, recipeName = "Copperleaf Tonic", first = true, quantity = 1 }
    ns.Journey.Append(j, "workmanship", saved, {})
    j.workmanshipSeen["recipe:77765"] = true
    recipes[77765] = { itemID = 90091, name = "Copperleaf Tonic", skill = "Alchemy", id = 171 }
    mock.fire("TRADE_SKILL_CRAFT_BEGIN", 77765)
    Craft(90091, product, 1)
    Check(not Last().firstProduct and not Last().firstRecipe, "legacy confirmed work counts for both firsts")
    Check(saved.first and not saved.firstProduct and not saved.firstRecipe, "the legacy record keeps its saved fields")
    local _, legacyTip = Work.Tip(saved, mock.now)
    Eq(legacyTip[2], "Your first recorded use of the Copperleaf Tonic recipe.", "the original tooltip still reads")
    mock.fire("TRADE_SKILL_CLOSE")
end

Section("late chat echoes preserve exact result quantities and separate observed attempts")
do
    Step(60)
    local product = Link(90082, "Clean Linen")
    recipes[77763] = { itemID = 90082, name = "Clean Linen", skill = "Tailoring", id = 197 }
    mock.fire("TRADE_SKILL_CRAFT_BEGIN", 77763)
    Craft(90082, product, 2)
    local first = Last()
    mock.fire("UPDATE_TRADESKILL_CAST_STOPPED", false)
    Step(3)
    mock.fire("CHAT_MSG_LOOT", "You create: " .. product .. "x2.")
    Step(3)
    Check(Last() == first and first.quantity == 2 and not first.crafts, "the late echo adds no output or completions")

    mock.fire("TRADE_SKILL_CRAFT_BEGIN", 77763)
    Craft(90082, product, 1)
    local second = Last()
    Step(3)
    -- The batch can stay open while a new begin distinguishes this attempt.
    mock.fire("TRADE_SKILL_CRAFT_BEGIN", 77763)
    mock.fire("CHAT_MSG_LOOT", "You create: " .. product .. "x3.")
    Step(3)
    Check(Last() == second and second.quantity == 4, "a new attempt's chat survives an unmatched result for the same product")

    Step(60)
    recipes[77766] = { itemID = 90083, name = "Fine Linen", skill = "Tailoring", id = 197 }
    mock.fire("TRADE_SKILL_CRAFT_BEGIN", 77766)
    Craft(90083, nil, 2)
    local unnamed = Last()
    local link = Link(90083, "Fine Linen")
    Step(3)
    mock.fire("CHAT_MSG_LOOT", "You create: " .. link .. "x2.")
    Step(3)
    Check(Last() == unnamed and unnamed.quantity == 2 and unnamed.name == "Fine Linen" and unnamed.link == link,
        "the matching chat supplies a missing label without adding quantity")
    mock.fire("TRADE_SKILL_CLOSE")

    Step(60)
    local yarn = Link(90085, "Fine Yarn")
    Craft(90085, yarn, 1)
    local prompt = Last()
    Step(4)
    Craft(90085, yarn, 1)
    mock.fire("CHAT_MSG_LOOT", "You create: " .. yarn .. ".")
    Step(7)
    mock.fire("CHAT_MSG_LOOT", "You create: " .. yarn .. ".")
    Step(3)
    Eq(prompt.quantity, 3, "prefer the prompt echo match so a later independent receipt survives")
end

Section("ambiguous receipts keep their own quantity and physical items keep their original provenance")
do
    Step(60)
    local product = Link(90086, "Fine Twine")
    Craft(90086, product, 1)
    local unscoped = Last()
    Step(3)
    mock.fire("CHAT_MSG_LOOT", "You create: " .. product .. ".")
    Step(3)
    Eq(unscoped.quantity, 2, "two late observations without a witnessed recipe attempt stay recorded")

    Step(60)
    recipes[77767] = { itemID = 90087, name = "Fine Thread", skill = "Tailoring", id = 197 }
    local thread = Link(90087, "Fine Thread")
    mock.fire("TRADE_SKILL_CRAFT_BEGIN", 77767)
    Craft(90087, thread, 1, nil, { operationID = 970 })
    Craft(90087, thread, 1, nil, { operationID = 971 })
    local crowded = Last()
    Step(3)
    mock.fire("CHAT_MSG_LOOT", "You create: " .. thread .. ".")
    Step(3)
    Eq(crowded.quantity, 3, "a late receipt that fits two results is kept without choosing either")
    mock.fire("TRADE_SKILL_CLOSE")

    Step(60)
    local cloak, variant = Link(90088, "Woollen Cloak"), Link(90088, "Woollen Cloak", 19)
    local guid = "Item-1-0-290"
    recipes[77768] = { itemID = 90088, name = "Woollen Cloak", skill = "Tailoring", id = 197 }
    mock.fire("TRADE_SKILL_CRAFT_BEGIN", 77768)
    mock.fire("CHAT_MSG_LOOT", "You create: " .. variant .. ".")
    Craft(90088, cloak, 1, guid)
    local exact = Work.CraftedCopy(j, guid)
    Step(3)
    Check(Last() ~= exact and Last().link == variant and not Last().itemGUID,
        "a prompt chat receipt for a conflicting variant is kept without a physical identity")
    Check(exact and exact.link == cloak and exact.quantity == 1, "the original physical copy keeps native provenance")
    Check(Last().firstProduct and Last().firstRecipe and not exact.firstProduct and not exact.firstRecipe,
        "settlement order does not move the firsts onto the later native result")
    mock.fire("TRADE_SKILL_CLOSE")
end

Section("logout saves confirmed craft receipts still waiting for a matching result")
Step(60)
local beforeLogout = Count()
local result = Link(90073, "Minor Elixir")
mock.fire("CHAT_MSG_LOOT", "You create: " .. result .. "x3.")
Craft(90073, result, 1, nil, { operationID = 887 })
Eq(Count(), beforeLogout + 1, "the unmatched part is still pending when logout begins")
Eq(Last().quantity, 1, "only the native result is recorded so far")
mock.fire("PLAYER_LOGOUT")
Eq(Last().quantity, 3, "logout preserves just the unmatched part of the confirmed receipt")
Step(3)
Eq(Last().quantity, 3, "the receipt timer cannot write the same units after logout")

Section("a recorded hunt and terminal work keep their own dated scenes")
do
    local Case = assert(loadfile("tests/fixtures/OutingClosing.lua"))("fixture")
    local finished = Case.Read(".", mock, "complete")
    local hunt = finished.main:find("River Stalkers and Mire Stalkers", 1, true)
    local flight = finished.main:find("After flying to Ironforge,", 1, true)
    local learning = finished.main:find("I learned Herbed Trout and Roast Quail", 1, true)
    local craft = finished.main:find("I made Honey Cakes and Spiced Catfish.", 1, true)
    Check(hunt and flight and learning and craft and hunt < flight and flight < learning and learning < craft,
        "the hunt resolves before the arrival, and the recipes and cooking make one ending: " .. finished.main)
    Check(not finished.main:find("14", 1, true) and not finished.main:find(" × ", 1, true)
        and finished.details:find("9 × Honey Cake", 1, true) and finished.details:find("3 × Spiced Catfish", 1, true)
        and finished.details:find("River Stalkers", 1, true), "routine counts stay in expanded Copy: " .. finished.details)
    local second = Case.Read(".", mock, "second")
    Check(second.main:find("After flying to Stormwind City,", 1, true)
        and second.main:find("I made Honey Cakes and Spiced Catfish.", 1, true),
        "a separate arrival supports the same kind of ending: " .. second.main)
    local delivered = Case.Read(".", mock, "hand-ins")
    Check(delivered.main:find("I found a River Stalker Fang for “A Bounty for the Crossing”. Later, I turned in the quest.", 1, true),
        "the hunt scene closes with the same quest attempt's recorded hand-in: " .. delivered.main)
    Check(delivered.main:find("After flying to Ironforge, I turned in “A Letter for the Archivist”. I learned Herbed Trout", 1, true),
        "the closing stop names its hand-in between the flight and learning: " .. delivered.main)
    Check(delivered.details:find("Mira Reed was nearby for the hand-in of “A Letter for the Archivist”.", 1, true)
        and delivered.details:find("I’d taken it on 24 November.", 1, true),
        "the witness and earlier acceptance survive as separate lookup lines: " .. delivered.details)
    local journalCopy = dofile("tests/fixtures/WetlandsCopy.lua").Copy
    for _, record in ipairs(delivered.route.questEpisodes) do
        if record.state == "turnedIn" then
            if record.questID == delivered.hunt.questID then record.cycle = record.cycle + 100
            else record.mapID = 1437 end
            delivered.ns.Journey.RecordRevision(delivered.route, record, "questEpisodes")
        end
    end
    delivered.ns.Journey.Touch()
    local repaired = journalCopy(delivered.ns, delivered.start, false)
    Check(not repaired:find("Later, I turned in the quest.", 1, true)
        and not repaired:find("After flying to Ironforge, I turned in", 1, true)
        and repaired:find("River Stalkers and Mire Stalkers", 1, true)
        and repaired:find("I made Honey Cakes and Spiced Catfish.", 1, true)
        and select(2, repaired:gsub("Honey Cakes", "")) == 1,
        "factual repair keeps the hunt and work while removing invalid hand-in joins: " .. repaired)
    local elsewhere = Case.Read(".", mock, "hand-ins-second")
    Check(elsewhere.main:find("After flying to Stormwind City, I turned in “A Letter for the Archivist”.", 1, true),
        "another destination can include its own evidenced hand-in: " .. elsewhere.main)
    local unrelated = Case.Read(".", mock, "hand-ins-unrelated")
    Check(not unrelated.main:find("Later, I turned in the quest.", 1, true)
        and unrelated.main:find("After flying to Ironforge, I learned", 1, true)
        and not unrelated.main:find("After flying to Ironforge, I turned in", 1, true),
        "a different attempt and a hand-in on the wrong map stay outside both scenes: " .. unrelated.main)
    local interlude = Case.Read(".", mock, "hand-ins-interrupted").main
    local level = interlude:find("I reached level 26", 1, true)
    local resumed = interlude:find("Later, I turned in “A Bounty for the Crossing”.", 1, true)
    Check(level and resumed and level < resumed,
        "an independent milestone keeps its place before the named hand-in: " .. interlude)
    local sparse = Case.Read(".", mock, "sparse")
    Check(not sparse.main:find("River Stalkers and Mire Stalkers", 1, true)
        and not sparse.main:find("I made Honey Cakes and Spiced Catfish.", 1, true)
        and sparse.details:find("9 × Honey Cake", 1, true), "an incomplete hunt or missing transport keeps a narrower account")
    local interrupted = Case.Read(".", mock, "interrupted")
    Check(interrupted.main:find("I reached level 26", 1, true)
        and not interrupted.main:find("I made Honey Cakes and Spiced Catfish.", 1, true)
        and interrupted.details:find("9 × Honey Cake", 1, true),
        "a milestone between batches keeps the separate sequence and receipts: " .. interrupted.main)
end
