local T = ...
local ns = T.Boot()
local History, mock, F = ns.CreatureHistory, T.mock, T.F
local Eq, Section = T.Eq, T.Section
local t0, owner = mock.now - 2000, F.SELF.guid
local SILK = "|cffffffff|Hitem:4306:0|h[Silk Cloth]|h|r"
local LINEN = "|cffffffff|Hitem:2589:0|h[Linen Cloth]|h|r"
local QUEST = "|cffffffff|Hitem:17124:0|h[An Old Seal]|h|r"
local RING = "|cff0070dd|Hitem:18236:0|h[Circle of Dawn]|h|r"
local journey = ns.Journey.Begin(owner, t0, 20)
journey.segments[1] = { kind = "stop", from = t0, to = t0 + 200, mapID = 1412,
    x = 0.4, y = 0.5, r = 30, seconds = 200 }

local serial = 0
local function Take(npcID, killed, checked, mapID, amount, item, who)
    who = who or owner
    serial = serial + 1
    local source = ("Creature-0-1-2-3-%d-%x"):format(npcID, serial)
    local sample, receipts = {}, {}
    if amount then
        local link = item or SILK
        sample[1] = { link = link, count = amount, quest = link == QUEST or nil }
        receipts[1] = { link = link, count = amount, recipient = who, quest = sample[1].quest }
    end
    return History.Record({ npcID = npcID, name = "Moor Weaver" }, {
        kind = "kill", time = t0 + killed, me = who, source = source, mapID = mapID, personal = true,
        personalLootAt = checked and t0 + checked, personalLootSample = sample, loot = sample, lootReceipts = receipts,
    })
end

local function Insights(id)
    return History.LootInsights and History.LootInsights(owner, id, History.Get(id).encounters) or { sections = {} }
end

local function Find(result, key)
    for _, section in ipairs(result.sections) do
        for _, row in ipairs(section.rows) do
            if row.key == key then return row end
        end
    end
    return {}
end

local function Has(result, key, words)
    local row = Find(result, key)
    return row.detail and row.detail:find(words, 1, true) ~= nil or false
end

Section("Solo loot insights distinguish the order checked from the order killed")
Take(51001, 1, 21, 1412)
Take(51001, 2, 10, 1412, 2)
for i = 3, 8 do Take(51001, i, 20 + i * 6, 1412, 1, LINEN) end
Take(51001, 9, 90, 1412, 6)
Take(51001, 92, 100, 1412, 1)
Take(51001, 104, 110, 1412, 1)
Take(51001, 300, 310, 1413, 3)
Take(51002, 311, 320, 1413, 16)
Take(51003, 312, 321, 1413, 100, SILK, F.FRIEND.guid)

local result = Insights(51001)
Eq(Has(result, "loot-record:4306", "First recorded solo loot yielded 2"), true,
    "first checked-corpse success follows loot-window time")
Eq(Has(result, "loot-record:4306", "Biggest confirmed haul from one corpse was 6"), true,
    "the largest amount is the one received from a single corpse")
Eq(Has(result, "loot-record:4306", "2 or more received from 3 of 12 solo corpses"), true,
    "stack frequency includes solo loots that held none of the item")
Eq(Has(result, "loot-record:4306", "Longest dry run was 7"), true,
    "coin-only and other-item corpses count in the timed dry run")
Eq(Has(result, "loot-record:4306", "Longest run with this item was 3"), true,
    "positive streaks count distinct corpses within one stop instead of linking a different zone")
Eq(Has(result, "loot-source:4306", "13 of 29"), true,
    "share includes the same character's other creatures and excludes another character")
Eq(Has(result, "loot-zone:1412:4306", "10 received"), true, "zone totals use the exact sampled corpse location")
Eq(Has(result, "loot-zone:1413:4306", "3 received"), true, "another zone remains visible separately")
Eq(Has(result, "loot-zone:1413:4306", "Highest recorded yield per corpse"), false,
    "one lucky corpse is not enough to rank a zone")
Eq(Has(result, "loot-span:1412:4306", "10 received across 1 min 40 sec"), true,
    "yield uses the exact interval separating recorded loots within one route stop")
Eq(Find(result, "loot-span:1413:4306").key, nil, "a single sample outside a route stop supplies no elapsed yield")
Eq(result.line, "I checked 7 of these in one stretch without finding Silk Cloth.",
    "the tooltip leads with one standout run")
local addedSource = Take(51002, 350, 360, 1413, 2)
Eq(Has(Insights(51001), "loot-source:4306", "13 of 31"), true,
    "another recorded source refreshes the cached share without changing this creature")
ns.History.EraseRevision(owner, ns.History.Ref(addedSource, "creatures"))
Eq(Has(Insights(51001), "loot-source:4306", "13 of 29"), true,
    "an erased source stops contributing to the share")
local available = History.LootInsights(owner, 51001, History.Get(51001).encounters, nil, false)
Eq(Has(available, "loot-record:4306", "First recorded solo loot"), false,
    "incomplete archived chronology cannot supply a first observation")
Eq(Has(available, "loot-record:4306", "Longest dry run"), false,
    "incomplete archived chronology cannot bridge an unknown run")
Take(51001, 30, nil, 1412)
Eq(Insights(51001).line, "I checked 7 of these in one stretch without finding Silk Cloth.",
    "an untimed sample leaves the scoped check count readable")

Section("Untimed, tied and quest receipts have narrower readings")
Take(51004, 400, nil, 1412, 4)
Take(51004, 401, 430, 1412, 1)
Take(51004, 402, 430, 1412, 2)
Take(51004, 430, 440, 1412, 2, QUEST)
result = Insights(51004)
Eq(Has(result, "loot-record:4306", "Biggest confirmed haul from one corpse was 4"), true,
    "older samples still supply exact amounts")
Eq(Has(result, "loot-record:4306", "First recorded solo loot"), false,
    "untimed samples cannot support a first checked-corpse claim")
Eq(Has(result, "loot-record:4306", "Longest run with this item"), false,
    "same-second positive samples cannot fabricate an order")
Eq(Find(result, "loot-source:17124").key, nil, "quest-gated items cannot enter the general source comparison")

journey.segments[2] = { kind = "stop", from = t0 + 500, to = t0 + 1250, mapID = 1413,
    x = 0.4, y = 0.5, r = 30, seconds = 750 }
Take(51006, 500, 530, 1413, 5)
Take(51006, 600, 610, 1413)
Take(51006, 1100, 1130, 1413, 5)
Eq(Has(Insights(51006), "loot-span:1413:4306", "60.0 per hour over this span"), true,
    "a ten-minute observed interval supports a clearly scoped hourly yield")

_G.C_Item.IsEquippableItem = function(item) return item == 18236 end
Take(51005, 490, 512, 1412, 1, RING)
result = Insights(51005)
Eq(result.line, "I looted Circle of Dawn from one of these.",
    "a rare confirmed piece of gear can stand out without guessing how long it was worn")

Section("Separate outings stay separate even when every loot window is confirmed")
_G.LOOT_ITEM_SELF = "You receive loot: %s."
_G.GetLootSlotInfo = function() return nil, nil, nil, nil, nil, false, false end
_G.UnitIsDeadOrGhost = function(unit) return unit == "target" end
local receiptID = 2000
local function LootAt(id, offset, link)
    mock.now = t0 + offset - 1
    receiptID = receiptID + 1
    local guid = ("Creature-0-1-2-3-%d-%x"):format(id, receiptID)
    mock.SetUnit("target", { guid = guid, name = { "Moor Weaver" }, dead = true, isPlayer = false })
    mock.fire("PARTY_KILL", owner, guid)
    mock.now = mock.now + 1
    mock.loot = { { link = link, sources = { guid, 1 } } }
    mock.fire("LOOT_READY", false)
    mock.fire("LOOT_OPENED", false, false)
    mock.fire("LOOT_SLOT_CLEARED", 1)
    mock.fire("CHAT_MSG_LOOT", LOOT_ITEM_SELF:format(link), "", nil, nil, nil, nil, nil, nil, nil, nil, receiptID, owner)
    mock.fire("LOOT_CLOSED")
    return guid
end

LootAt(51007, 1400, SILK)
for i = 1, 3 do LootAt(51007, 1400 + 10 * i, LINEN) end
mock.fire("PLAYER_LEAVING_WORLD")
LootAt(51007, 1400 + ns.DAY, LINEN)
LootAt(51007, 1410 + ns.DAY, LINEN)
local last = LootAt(51007, 1420 + ns.DAY, LINEN)
Eq(History.PersonalLootRates(History.Get(51007).encounters, owner).samples, 7,
    "every native kill and loot transaction supplies a full sample")
result = Insights(51007)
Eq(Has(result, "loot-record:4306", "Longest dry run was 3"), true,
    "three misses on each of two days do not combine into one six-check dry run")
Eq(table.concat(mock.UnitTooltip(last), "\n"), "", "separate outings do not manufacture a standout tooltip streak")

LootAt(51008, 1500 + ns.DAY, SILK)
for i = 1, 5 do last = LootAt(51008, 1500 + ns.DAY + 10 * i, LINEN) end
Eq(table.concat(mock.UnitTooltip(last), "\n"),
    "I checked 5 of these in one stretch without finding Silk Cloth.",
    "a tightly grouped, readable solo stretch supplies just one tooltip memory")

Section("Confirmed shared finds credit both named recipients")
mock.SetUnit("party1", F.FRIEND)
ns.Characters.ObserveUnit("party1")
local companion = ns.Characters.FullName(F.FRIEND.guid)
local function FindWith(id, spawn, ...)
    local guid = ("Creature-0-1-2-3-%d-%x"):format(id, spawn)
    History.Record({ npcID = id, name = "Moor Weaver" }, {
        kind = "loot", time = mock.now, me = owner, source = guid,
        loot = { { link = QUEST, count = select("#", ...), quest = true } }, lootReceipts = { ... },
    })
    return guid
end
local mySeal = { link = QUEST, count = 1, recipient = owner, quest = true }
local theirSeal = { link = QUEST, count = 1, recipient = F.FRIEND.guid, quest = true }
local together = FindWith(51009, 1, mySeal, theirSeal)
FindWith(51009, 2, theirSeal, mySeal)
Eq(table.concat(mock.UnitTooltip(together), "\n"),
    ("%s and I both found An Old Seal on the same corpse."):format(companion),
    "one tooltip fact credits the exact named shared find without claiming quest completion")
Eq(Has(Insights(51009), "shared-loot:17124:" .. F.FRIEND.guid .. ":An Old Seal", "2 corpses"), true,
    "the page counts the distinct corpses that yielded the same item to both players")
local separate = FindWith(51010, 1, mySeal)
FindWith(51010, 2, theirSeal)
Eq(table.concat(mock.UnitTooltip(separate), "\n"), "", "separate corpse sources cannot become a shared find")
local variant = { link = "|cffffffff|Hitem:17124:1|h[An Old Seal of Dawn]|h|r", count = 1,
    recipient = F.FRIEND.guid, quest = true }
local different = FindWith(51011, 1, mySeal, variant)
Eq(table.concat(mock.UnitTooltip(different), "\n"), "", "an item ID alone cannot name both players' item variants")
local myVariant = { link = variant.link, count = 1, recipient = owner, quest = true }
FindWith(51012, 1, mySeal, theirSeal)
FindWith(51012, 2, myVariant, variant)
local sharedCount = 0
for _, section in ipairs(Insights(51012).sections) do
    if section.key == "shared-loot" then sharedCount = #section.rows end
end
Eq(sharedCount, 2, "distinct shared variants from separate corpses have separate named counts")

for i = 1, 5 do
    Take(51013, 1600 + i, 1600 + i, 1412, 1)
    Take(51013, 1620 + i, 1620 + i, 1413, 2)
end
Eq(Has(Insights(51013), "loot-zone:1413:4306", "Highest recorded yield per corpse"), true,
    "a comparison between two adequately sampled zones names the highest recorded yield")
