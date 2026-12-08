local T = ...
local mock, F = T.mock, T.F
local Eq, Section = T.Eq, T.Section

local ITEM, MONEY = 1, 2
local SILK = "|cffffffff|Hitem:4306:0|h[Silk Cloth]|h|r"
local SILK_AGAIN = "|cffffffff|Hitem:4306:1|h[Silk Cloth]|h|r"
local LINEN = "|cffffffff|Hitem:2589:0|h[Linen Cloth]|h|r"
local QUEST = "|cffffffff|Hitem:17124:0|h[An Old Seal]|h|r"

_G.LOOT_SLOT_ITEM, _G.LOOT_SLOT_MONEY = ITEM, MONEY
_G.LOOT_ITEM_SELF = "You receive loot: %s."
_G.LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
_G.GetLootSlotType = function(slot)
    local data = mock.loot[slot]
    return data and data.kind
end
_G.GetLootSlotInfo = function(slot)
    local data = mock.loot[slot]
    if data then return nil, nil, nil, nil, nil, false, data.quest == true end
end
_G.UnitIsDeadOrGhost = function(unit)
    return unit ~= "player" and mock.units[unit] and mock.units[unit].dead or false
end

local ns = T.Boot()
local History = ns.CreatureHistory
local owner, npcID = F.SELF.guid, 41901
local serial, line = 0, 0

local function Creature(id, unit, kill)
    mock.now = mock.now + 1
    serial = serial + 1
    local source = ("Creature-0-1-2-3-%d-%x"):format(id, serial)
    mock.SetUnit(unit, { guid = source, name = { "Moor Trader" }, dead = true, isPlayer = false })
    if kill then mock.fire("PARTY_KILL", owner, source) end
    return source
end

local function Item(link, source, count)
    return { kind = ITEM, link = link, sources = { source, count } }
end

local function Open(loot, fromItem)
    mock.loot = loot
    mock.fire("LOOT_READY", false)
    mock.fire("LOOT_OPENED", false, fromItem == true)
end

local function Receive(link, count)
    line = line + 1
    local text = count == 1 and LOOT_ITEM_SELF:format(link) or LOOT_ITEM_SELF_MULTIPLE:format(link, count)
    mock.fire("CHAT_MSG_LOOT", text, "", nil, nil, nil, nil, nil, nil, nil, nil, line, owner)
end

local function Clear(index)
    mock.fire("LOOT_SLOT_CLEARED", index)
end

local function Close()
    mock.fire("LOOT_CLOSED")
end

local function Rates(who)
    local profile = History.Get(npcID)
    if not History.PersonalLootRates then return { samples = 0, items = {} } end
    return History.PersonalLootRates(profile and profile.encounters or {}, who or owner)
end

Section("Solo windows count confirmed items, other items and coin-only corpses")
local silkCorpse = Creature(npcID, "target", true)
Creature(41902, "target", false)
Open({ Item(SILK, silkCorpse, 3) })
Receive(SILK, 3)
Clear(1)
Eq(Rates().samples, 0, "an open loot transaction has not finished")
Close()
Eq(Rates().samples, 1, "the loot source identifies the corpse even after the player changes targets")
Eq(History.Get(41902), nil, "the current unrelated target acquires no sample")
local firstRef = ns.History.Ref(History.Get(npcID).encounters[1], "creatures")
local revision = ns.History.ResolveAt(owner, firstRef, ns.HistoryRevisions.Current(owner))
Eq(History.PersonalLootRates({ revision.record }, owner).items[1].count, 3,
    "the retained record carries the sample along with its confirmed receipt")

Open({ Item(LINEN, Creature(npcID, "target", true), 1) })
Clear(1)
Close()
Eq(Rates().samples, 1, "the close by itself does not confirm the item was received")
Receive(LINEN, 1)
Eq(Rates().samples, 2, "a delayed receipt confirms a different-item negative for Silk Cloth")

local coinCorpse = Creature(npcID, "target", true)
Open({ { kind = MONEY, sources = { coinCorpse, 10 } } })
Clear(1)
Close()
Eq(Rates().samples, 3, "a source-linked coin-only corpse adds a zero-item sample")

Open({ Item(SILK_AGAIN, Creature(npcID, "target", true), 2) })
Clear(1)
Receive(SILK_AGAIN, 2)
Close()
local rates = Rates()
Eq(rates.samples, 4, "distinct fully looted corpses are counted once")
Eq(#rates.items, 2, "variant links are grouped by item ID")
Eq(rates.items[1].count, 5, "pieces of silk are aggregated across links")
Eq(rates.items[1].corpses, 2, "a stack contributes one positive corpse")
Eq(rates.items[2].count, 1, "the other receipt remains available too")
Eq(Rates(F.FRIEND.guid).samples, 0, "another character cannot borrow these samples")

Open({ Item(SILK, coinCorpse, 10) })
Receive(SILK, 10)
Clear(1)
Close()
local coinRow = History.Corpse(npcID, coinCorpse, mock.now, nil, owner)
Eq(coinRow.lootReceipts[1].count, 10, "the reopened corpse gains a confirmed receipt in the encounter history")
rates = Rates()
Eq(rates.samples, 4, "reopening does not duplicate or revoke the initial sample")
Eq(rates.items[1].count, 5, "a later receipt cannot change the originally observed item total")
Eq(rates.items[1].corpses, 2, "the first sample keeps its original zero for that item")

Section("Partial, unidentifiable, mixed and grouped windows stay outside the rate")
local skipped = Creature(npcID, "target", true)
Open({ Item(SILK, skipped, 1), Item(LINEN, skipped, 1) })
Receive(SILK, 1)
Clear(1)
Close()
Open({ Item(LINEN, skipped, 1) })
Receive(LINEN, 1)
Clear(1)
Close()
Eq(Rates().samples, 4, "a partially looted corpse cannot later become a full sample from its leftovers")

Creature(npcID, "target", true)
Open({})
Close()
Eq(Rates().samples, 4, "an empty window never borrows the target as its source")

local first = Creature(npcID, "target", true)
local second = Creature(npcID, "mouseover", true)
Open({ Item(SILK, first, 1), Item(LINEN, second, 1) })
Receive(SILK, 1)
Receive(LINEN, 1)
Clear(1)
Clear(2)
Close()
Eq(Rates().samples, 4, "an area window with several participants cannot establish a full single-corpse sample")

local unknown = Creature(npcID, "target", true)
Open({ Item(SILK, unknown, 1), { kind = MONEY, sources = { mock.secret(unknown), 10 } } })
Receive(SILK, 1)
Clear(1)
Clear(2)
Close()
Eq(Rates().samples, 4, "a restricted source cancels the sample")

mock.groupSize = 2
Open({ Item(SILK, Creature(npcID, "target", true), 1) })
Receive(SILK, 1)
Clear(1)
Close()
mock.groupSize = 0
Eq(Rates().samples, 4, "group loot is outside the personal rate sample")

local coinChanged = Creature(npcID, "target", true)
Open({ { kind = MONEY, sources = { coinChanged, 5 } } })
mock.loot[1] = Item(SILK, coinChanged, 1)
mock.fire("LOOT_SLOT_CHANGED", 1)
Clear(1)
Close()
Eq(Rates().samples, 4, "a coin slot replaced by an item cannot stand for a zero-item sample")

local questCorpse = Creature(npcID, "target", true)
local questSlot = Item(QUEST, questCorpse, 1)
questSlot.quest = true
Open({ questSlot })
Receive(QUEST, 1)
Clear(1)
Close()
rates = Rates()
Eq(rates.samples, 5, "quest loot can still accompany an ordinary-item negative")
Eq(#rates.items, 2, "quest-only item eligibility is not mixed into ordinary rates")
