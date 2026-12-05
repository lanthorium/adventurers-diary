-- The game's native item post-call, with real source contexts and two
-- physically different copies of the same item link.
local T = ...
local mock, Section, Check, Eq = T.mock, T.Section, T.Check, T.Eq
local gameTooltip = {
    AddLine = function(self, text, r, g, b, wrap)
        self.lines[#self.lines + 1] = { text = text, wrap = wrap }
    end,
    NumLines = function(self) return #self.lines end,
    GetProcessingTooltipInfo = function(self) return self.info end,
    GetPrimaryTooltipInfo = function(self) return self.primary end,
    GetPrimaryTooltipData = function(self) return self.primary and self.primary.tooltipData end,
}
_G.GameTooltip = gameTooltip

local slots, bags = {}, {}
_G.ItemLocation = {
    CreateFromEquipmentSlot = function(_, slot) return { slot = slot } end,
    CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end,
}
local itemAPI = {}
for key, method in pairs(C_Item) do itemAPI[key] = method end
_G.C_Item = itemAPI
local function At(location)
    if location.bag then return bags[location.bag] and bags[location.bag][location.slot] end
    return slots[location.slot]
end
_G.C_Item.DoesItemExist = function(location) return At(location) ~= nil end
_G.C_Item.GetItemGUID = function(location) return At(location) and At(location).guid end
_G.C_Item.GetItemLink = function(location) return At(location) and At(location).link end
_G.C_Item.GetItemID = function(location) return At(location) and At(location).id end

local ns = T.Boot()
local callbacks = mock.tooltipCalls[Enum.TooltipDataType.Item]
Check(callbacks and #callbacks == 1, "item history registers once with the native item tooltip")

local me, trader = ns.ownGUID, T.F.STRANGER.guid
ns.Characters.Observe(trader, { first = "Mira", surname = "Reed" })
ns.Diary.Add(trader, { quiet = true })
local now = mock.now
local j = ns.Journey.For(me) or ns.Journey.Begin(me, now - 4 * T.DAY, 12, 1412)
local function Link(id, name) return ("|cff0070dd|Hitem:%d::::::::::::|h[%s]|h|r"):format(id, name) end
local belt = Link(68321, "Wayfarer's Belt")
local other = Link(68322, "Felt Boots")
local traded, sameDesign, crafted = "Item-1-0-10", "Item-1-0-11", "Item-1-0-12"
local row = ns.Interactions.Add(trader, "trade", { time = now - 3 * T.DAY, session = false,
    where = { mapID = 1412, zone = "Mulgore" }, context = { tradeId = 41, received = { { link = belt, count = 1 } } } })
row.myLevel = 12
local wear = { t = now - T.DAY, found = row.time, level = 14, from = "trade", guid = trader,
    tradeId = 41, itemGUID = traded, key = ns.Upgrades.Key(belt), link = belt }
j.upgrades = { wear }
j.workmanship = { { t = now - 200, level = 24, kind = "craft", itemGUID = crafted, link = other,
    zone = "Mulgore", mapID = 1412, wear = { t = now - 100, level = 24, mapID = 1412 } } }
slots[6] = { id = 68321, guid = traded, link = belt }
bags[0] = { { id = 68321, guid = sameDesign, link = belt }, { id = 68322, guid = crafted, link = other } }
ns.Journey.Touch()

local function Build(getter, args, data, opts)
    opts = opts or {}
    local tooltip = opts.target or gameTooltip
    tooltip.lines = { { text = "Native item" }, { text = "Native stats" } }
    for _ = 1, opts.extraLines or 0 do tooltip.lines[#tooltip.lines + 1] = { text = "Native detail" } end
    tooltip.info = opts.info or { getterName = getter, getterArgs = args, tooltipData = data, append = opts.append }
    tooltip.infoList = { tooltip.info }
    tooltip.primary = opts.primary or tooltip.info
    for _, call in ipairs(callbacks) do call(tooltip, data) end
    if opts.repeatCall then
        for _, call in ipairs(callbacks) do call(tooltip, data) end
    end
    return tooltip.lines
end

local function Words(lines)
    local text = {}
    for i = 3, #lines do text[#text + 1] = lines[i].text end
    return table.concat(text, "\n")
end

Section("the equipped copy gets a compact story after the native item")
local equipped = { type = Enum.TooltipDataType.Item, id = 68321, hyperlink = belt, guid = traded, dataInstanceID = 1 }
local lines = Build("GetInventoryItem", { "player", 6 }, equipped, { repeatCall = true })
Eq(lines[1].text, "Native item", "the heading is preserved")
Eq(lines[2].text, "Native stats", "the stats are preserved")
local words = Words(lines)
Check(words:find("Item story", 1, true), "the item's tooltip has its own footer")
Check(words:find("Mira Reed", 1, true) and words:lower():find("trad"), "the actual trade is the lead")
Check(words:lower():find("worn") or words:lower():find("wore"), "first wear is a distinct second fact")
Check(not words:find("Wayfarer's Belt", 1, true), "the footer does not repeat the item name")
row.context.received[1].itemGUID = sameDesign
ns.Journey.Touch()
local contradicted = Words(Build("GetInventoryItem", { "player", 6 }, equipped))
Check(not contradicted:find("Mira Reed", 1, true) and (contradicted:lower():find("worn") or contradicted:lower():find("wore")),
    "the equipped tooltip keeps wear when the receipt describes another copy")
Eq(ns.Upgrades.Heading(wear), "Newly worn", "the plate agrees with the item tooltip")
Eq(ns.Upgrades.How(wear), nil, "the equipment mark cannot repeat the disputed source")
row.context.received[1].itemGUID = nil
ns.Journey.Touch()
local count = 0
for _, line in ipairs(lines) do
    if line.text ~= "" and line.text ~= " " and line.text ~= "Native item" and line.text ~= "Native stats" then
        count = count + 1
        if line.text ~= "Item story" then Check(line.wrap, "story lines can wrap") end
    end
end
Eq(count, 3, "one heading and two short facts with no duplicate callback")
Eq(Words(Build("GetInventoryItem", { "player", 6 }, equipped)), words, "rebuilding the tooltip restores its footer")
lines = Build("GetInventoryItem", { "player", 6 }, equipped, { info = gameTooltip.info, extraLines = 5 })
Eq(lines[9] and lines[9].text, "Item story", "a rebuilt native tooltip can reuse the item data and grow")

Section("a bag slot can establish identity without the optional payload GUID")
local bagCraft = { type = Enum.TooltipDataType.Item, id = 68322, hyperlink = other, dataInstanceID = 2 }
local craftWords = Words(Build("GetBagItem", { 0, 2 }, bagCraft))
Check(craftWords:lower():find("made") or craftWords:lower():find("craft"), "the exact crafted piece has a history")
Check(craftWords:lower():find("worn") or craftWords:lower():find("wore"), "the exact craft's later wear is available")
Check(not craftWords:find("Mira Reed", 1, true), "the craft did not inherit another piece's trade")

Section("an ordinary arrival tells only what the diary observed")
local ordinary = "Item-1-0-13"
bags[0][3] = { id = 68321, guid = ordinary, link = belt }
j.upgrades[2] = { t = now - 100, found = now - T.DAY, level = 23, soloOrigin = true, itemGUID = ordinary }
ns.Journey.Touch()
local ordinaryWords = Words(Build("GetBagItem", { 0, 3 }, {
    type = Enum.TooltipDataType.Item, id = equipped.id, hyperlink = equipped.hyperlink,
}))
Check(ordinaryWords:find("You had it by", 1, true), "an exact arrival is phrased as observed possession")
Check(ordinaryWords:find("You first wore it at level 23.", 1, true), "the same ordinary copy gets its first-wear milestone")

Section("item design, an outdated slot and somebody else's gear stay silent")
local matchingDesign = { type = Enum.TooltipDataType.Item, id = 68321, hyperlink = belt, dataInstanceID = 3 }
Eq(Words(Build("GetBagItem", { 0, 1 }, matchingDesign)), "", "another copy of the identical item has no story")
Eq(Words(Build("GetBagItem", { 0, 1 }, equipped)), "", "a conflicting payload and current slot are rejected")
Eq(Words(Build("GetInventoryItem", { "target", 6 }, equipped)), "", "an inspected item's story stays private")
Eq(Words(Build("GetHyperlink", { belt }, equipped)), "", "a linked item does not stand for this physical copy")
Eq(Words(Build("GetMerchantItem", { 1 }, equipped)), "", "a merchant tooltip stays native")
Eq(Words(Build("GetInventoryItem", { "player", 6 }, equipped, { append = true })), "", "appended item data stays quiet")
local comparison = { AddLine = gameTooltip.AddLine, NumLines = gameTooltip.NumLines,
    GetProcessingTooltipInfo = gameTooltip.GetProcessingTooltipInfo, GetPrimaryTooltipInfo = gameTooltip.GetPrimaryTooltipInfo }
Eq(Words(Build("GetInventoryItem", { "player", 6 }, equipped, { target = comparison })), "", "comparison tooltip stays quiet")
Eq(Words(Build("GetInventoryItem", { "player", mock.secret(6) }, equipped)), "", "a restricted slot cannot acquire a history")
slots[6].guid = mock.secret(traded)
Eq(Words(Build("GetInventoryItem", { "player", 6 }, matchingDesign)), "", "a restricted physical copy stays quiet")
slots[6].guid = traded
Eq(Words(Build("GetInventoryItem", { "player", 6 }, bagCraft)), "", "changed slot data cannot describe a different item")

Section("the tooltip follows the diary's visibility and the current character")
wear.custom = { hidden = true }
ns.Journey.Touch()
Eq(Words(Build("GetInventoryItem", { "player", 6 }, equipped)), "", "hiding history keeps it out of the tooltip")
wear.custom, wear.itemGUID = nil, nil
ns.Journey.Touch()
Check(Words(Build("GetInventoryItem", { "player", 6 }, equipped)):find("Earlier diary entry", 1, true),
    "a matching historical entry can appear without a recorded copy")
wear.itemGUID = traded
ns.ownGUID = T.F.FRIEND.guid
Eq(Words(Build("GetInventoryItem", { "player", 6 }, equipped)), "", "another character's history cannot leak here")
ns.ownGUID = me

Section("older quest rewards can identify a single character-bound copy")
local rewardID, questID = 68323, 77663
local rewardLink = Link(rewardID, "Waykeeper's Mantle")
local oldReward = { t = now - 2000, found = now - 2002, level = 19, from = "quest",
    soloOrigin = true, link = rewardLink, key = ns.Upgrades.Key(rewardLink) }
j.upgrades[#j.upgrades + 1] = oldReward
local finale = { t = oldReward.found, questID = questID, title = "A Signal in the Fog" }
j.finales = { finale }
slots[3] = { id = rewardID, guid = "Item-1-0-14", link = rewardLink }
local rewardData = { id = rewardID, hyperlink = rewardLink }
local bind, repeatable, complete, otherSources, questFlags = 1, false, true, nil, nil
local rewardQuests = { questID }
local oldQuest, oldQuestie = C_QuestLog, LibQuestieDB
_G.C_QuestLog = setmetatable({
    IsQuestFlaggedCompleted = function(id) return id == questID and complete end,
    IsRepeatableQuest = function() return repeatable end,
    GetTitleForQuestID = function() return finale.title end,
}, { __index = oldQuest })
_G.LibQuestieDB = {
    RequireContract = function(v) return v == 3 end,
    Item = { Get = function(id, field)
        if id == rewardID then
            if field == "questRewards" then return rewardQuests end
            if field == "npcDrops" then return otherSources end
        end
    end },
    Quest = { Get = function(id, field)
        if id == questID then
            if field == "name" then return finale.title end
            if field == "questFlags" then return questFlags end
        end
    end },
}
local getItemInfo = C_Item.GetItemInfo
C_Item.GetItemInfo = function(id)
    if id == rewardID then
        return nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, bind
    end
    if getItemInfo then return getItemInfo(id) end
end
ns.Journey.Touch()

local function RewardWords()
    return Words(Build("GetInventoryItem", { "player", 3 }, rewardData))
end
local rewardWords = RewardWords()
Check(rewardWords:find("Item story", 1, true), "the proven reward has its own item story")
Check(rewardWords:find(finale.title, 1, true), "the older reward can name its exact turn-in")
Check(rewardWords:find("put it straight on", 1, true), "the old reward connects the hand-in to immediate wear")
Check(not rewardWords:find("You first wore it", 1, true), "the connected sentence tells first wear once")
Eq(oldReward.itemGUID, nil, "reading a reward tooltip does not write a GUID")
Check(ns.Upgrades.Story.Has(oldReward), "the one-outing reward has an item story in the diary")
bind = 2
local earlierReward = RewardWords()
Check(earlierReward:find("Earlier diary entry", 1, true), "a tradeable reward still has an earlier entry")
bind, repeatable = 1, true
Eq(RewardWords(), earlierReward, "repeatable quests rely on the earlier diary entry")
repeatable = nil
Eq(RewardWords(), rewardWords, "known QuestieDB flags can identify a one-time quest when the client does not say")
questFlags = 32768
Eq(RewardWords(), earlierReward, "weekly quest data rules out an exact link")
questFlags = nil
repeatable, otherSources = false, { 12345 }
Eq(RewardWords(), earlierReward, "a known drop rules out an exact reward link")
otherSources, rewardQuests = nil, { questID, questID + 1 }
Eq(RewardWords(), earlierReward, "another rewarding quest rules out an exact link")
rewardQuests, complete = { questID }, false
Eq(RewardWords(), earlierReward, "an exact link needs the quest to be completed on this character")
complete, finale.t = true, oldReward.found - 3
Check(RewardWords():find("Earlier diary entry", 1, true), "a likely source gives context without an exact link")
Check(ns.Upgrades.Provenance(j, oldReward).inferred, "a sole completed reward without a timed turn-in is qualified")
finale.t = oldReward.found
oldReward.custom = { hidden = true }
Eq(RewardWords(), "", "hidden legacy upgrades stay quiet")
oldReward.custom = nil

Section("a recorded quest turn-in tells the story of the confirmed copy")
local firstWear = oldReward.t
oldReward.itemGUID = slots[3].guid
local episode = { t = oldReward.found - 1, state = "turnedIn",
    questID = questID, title = finale.title }
j.questEpisodes = { episode }
j.finales = nil
Eq(RewardWords(), rewardWords, "the ordinary quest episode supports a reward that arrives on the next clock tick")
j.finales = { finale }
Eq(RewardWords(), rewardWords, "the finale and episode of one quest describe the same hand-in")
oldReward.t = oldReward.found + 600
local laterWords = RewardWords()
Check(laterWords:find(finale.title, 1, true) and laterWords:find("You first wore it at level 19.", 1, true),
    "a later wear keeps its own milestone")
Check(not laterWords:find("put it straight on", 1, true), "a delayed wear does not read as immediate")
oldReward.t, j.finales = firstWear, nil
episode.state = "accepted"
local likelyWords = RewardWords()
Check(likelyWords:find("Likely a reward", 1, true) and likelyWords:find(finale.title, 1, true),
    "the completed quest flag and reward list alone give a qualified source")
episode.state = "turnedIn"
rewardQuests = { questID, questID + 1 }
j.questEpisodes[2] = { t = oldReward.found, state = "turnedIn", questID = questID + 1, title = "A Spare Signal" }
local ambiguousWords = RewardWords()
Check(ambiguousWords:find("Likely a quest reward.", 1, true), "competing eligible turn-ins keep the source unnamed")
Check(not ambiguousWords:find(finale.title, 1, true), "a coincident turn-in does not choose between two quests")
local rewardProvider = LibQuestieDB
_G.LibQuestieDB = nil
local noDataWords = RewardWords()
Check(noDataWords:find("Likely a quest reward.", 1, true), "the recorded quest hint survives a missing reward provider")
Check(not noDataWords:find("You had it by", 1, true), "the hint carries more context than possession alone")
_G.LibQuestieDB = rewardProvider
j.questEpisodes[2], episode.title, finale.title, rewardQuests = nil, nil, nil, { questID }
local unnamedWords = RewardWords()
Check(unnamedWords:find("You received it as a quest reward.", 1, true),
    "the matching receipt and turn-in still prove a reward without a readable title")
C_Item.GetItemInfo = getItemInfo
_G.C_QuestLog, _G.LibQuestieDB = oldQuest, oldQuestie

Section("an archived run can tell a loot story without claiming today's copy")
local lootID = 68324
local lootLink = Link(lootID, "Harbor Watch Belt")
local oldLoot = { t = now - 997, found = now - 1000, level = 21, from = "loot",
    soloOrigin = true, link = lootLink, key = ns.Upgrades.Key(lootLink) }
j.upgrades[#j.upgrades + 1] = oldLoot
local pull = { id = 1, name = "Captain Ash", killed = true, stop = oldLoot.found - 20 }
ns.db.instances[123] = { name = "Sunken Wharf", me = me,
    loot = { { guid = me, item = lootLink, time = oldLoot.found } },
    rolls = { { winner = me, item = lootLink, time = oldLoot.found - 10 } }, pulls = { pull } }
local LootBoss = ns.Dungeons.LootBoss
ns.Dungeons.LootBoss = function(_, id, unique)
    if unique and id == lootID then return { id = pull.id, name = pull.name } end
end
ns.Journey.Touch()
local source = ns.Upgrades.Provenance(j, oldLoot)
Check(source and source.won, "an archived roll and receipt tell how you received the loot")
Eq(source and source.boss, pull.name, "its sole listed boss also fell just before the receipt")
Check(ns.Upgrades.Story.Has(oldLoot), "the archived drop has a diary story without a GUID")
pull.stop = oldLoot.found + 10
Eq(ns.Upgrades.Provenance(j, oldLoot).boss, nil, "a boss killed after the receipt gets no credit")
slots[6] = { id = lootID, guid = "Item-1-0-15", link = lootLink }
Check(Words(Build("GetInventoryItem", { "player", 6 }, { id = lootID, hyperlink = lootLink }))
    :find("Earlier diary entry", 1, true), "an archived drop can appear as an earlier entry")
ns.Dungeons.LootBoss = LootBoss

Section("a player can link and unlink an earlier weapon without borrowing another copy's story")
local weaponID = 68325
local weaponLink = Link(weaponID, "Crescent Axe")
local oldWeapon = { t = now - 700, found = now - 705, level = 22, from = "trade",
    guid = trader, link = weaponLink, key = ns.Upgrades.Key(weaponLink) }
j.upgrades[#j.upgrades + 1] = oldWeapon
ns.Interactions.Add(trader, "trade", { time = oldWeapon.found, session = false,
    context = { received = { { link = weaponLink, count = 1 } } } })
local weaponGUID, secondGUID = "Item-1-0-16", "Item-1-0-17"
slots[16] = { id = weaponID, link = weaponLink, guid = weaponGUID }
bags[0][4] = { id = weaponID, link = weaponLink, guid = secondGUID }
local weaponData = { id = weaponID, hyperlink = weaponLink }
local getWornLink = GetInventoryItemLink
_G.GetInventoryItemLink = function(unit, slot)
    return unit == "player" and slots[slot] and slots[slot].link or nil
end
ns.Journey.Touch()
local function WeaponWords()
    return Words(Build("GetInventoryItem", { "player", 16 }, weaponData))
end
local earlierWeapon = WeaponWords()
Check(earlierWeapon:find("Earlier diary entry", 1, true), "a spare weapon leaves the historical entry visible")
Check(ns.Upgrades.Story.Has(oldWeapon), "the older weapon has a diary story to link from")
local pending = ns.Upgrades.LinkableCopy(j, oldWeapon)
Eq(pending, weaponGUID, "a uniquely equipped match can be offered")
slots[17] = bags[0][4]
Eq(ns.Upgrades.LinkableCopy(j, oldWeapon), nil, "two equipped matches require the player to separate them")
slots[17] = nil
slots[16].guid = secondGUID
Eq(ns.Upgrades.LinkLegacyCopy(j, oldWeapon, pending), false, "accepting after a swap cannot attach the new copy")
slots[16].guid = weaponGUID
ns.dbReadOnly = true
Eq(ns.Upgrades.LinkLegacyCopy(j, oldWeapon, pending), false, "read-only diary cannot attach a new link")
ns.dbReadOnly = false
Check(ns.Upgrades.LinkLegacyCopy(j, oldWeapon, pending), "the player can confirm the offered current copy")
Eq(oldWeapon.itemGUID, nil, "confirmation preserves the historical captured identity")
Eq(oldWeapon.confirmedCopy, weaponGUID, "the record keeps the player's separate confirmation")
local linkedWords = WeaponWords()
Check(linkedWords:find("Mira Reed traded you this.", 1, true), "an exact old trade receipt supplies its trader")
Check(linkedWords:find("You first wore it at level 22.", 1, true), "the confirmed weapon shows first wear")
Eq(Words(Build("GetBagItem", { 0, 4 }, weaponData)), "", "a second copy with the same link cannot inherit the trade")
slots[16], bags[0][5] = nil, slots[16]
Eq(Words(Build("GetBagItem", { 0, 5 }, weaponData)), linkedWords, "the linked copy keeps its story when moved to a bag")
Check(ns.Upgrades.UnlinkLegacyCopy(j, oldWeapon), "the link can be undone after the item is unequipped")
Eq(Words(Build("GetBagItem", { 0, 5 }, weaponData)), earlierWeapon, "undo restores the earlier entry without linking a copy")
Eq(oldWeapon.found, now - 705, "undo preserves the diary's arrival record")
_G.GetInventoryItemLink = getWornLink

Section("one matching diary entry tells the story before a copy is linked")
local staffID = 68326
local staffLink = Link(staffID, "Ashfield Staff")
local earlier = { t = now - T.DAY, found = now - 3 * T.DAY, level = 22, from = "loot",
    link = staffLink, key = ns.Upgrades.Key(staffLink) }
j.upgrades[#j.upgrades + 1] = earlier
j.segments = {
    { kind = "stop", mapID = 1412, subZone = "Ashfield Cemetery", from = earlier.found - 20, to = earlier.found + 20 },
    { kind = "dungeon", instanceID = 36, name = "Deadmines", from = earlier.t - 20, to = earlier.t + 20 },
}
local staff = { id = staffID, link = staffLink, guid = "Item-1-0-18" }
local spare = { id = staffID, link = staffLink, guid = "Item-1-0-19" }
local staffData = { id = staffID, hyperlink = staffLink }
slots[16] = staff
ns.Journey.Touch()
local function StaffWords()
    return Words(Build("GetInventoryItem", { "player", 16 }, staffData))
end
local earlierWords = StaffWords()
Check(earlierWords:find("Earlier diary entry", 1, true), "the tooltip clearly labels its historical context")
Check(earlierWords:find("You picked it up at Ashfield Cemetery and first equipped it in Deadmines two days later.", 1, true),
    "the earlier entry connects the discovery and first wear in one sentence")
Check(not earlierWords:find("Item story", 1, true), "unlinked history does not claim a physical match")
Eq(earlier.itemGUID, nil, "the hover does not assign a captured identity")
Eq(earlier.confirmedCopy, nil, "the hover does not confirm the copy for the player")
bags[0][6] = spare
Eq(StaffWords(), earlierWords, "a spare current copy does not hide the one matching historical entry")
Eq(Words(Build("GetBagItem", { 0, 6 }, staffData)), earlierWords, "a bag hover can also show the earlier entry")
bags[0][6] = nil
bags[-1] = { spare }
Eq(Words(Build("GetBagItem", { -1, 1 }, staffData)), earlierWords, "an owned bank item can show the earlier entry")
earlier.confirmedCopy = spare.guid
Check(Words(Build("GetBagItem", { -1, 1 }, staffData)):find("Item story", 1, true),
    "an explicitly linked bank copy keeps its verified story")
bags[-1] = nil
Eq(StaffWords(), "", "a link to a different copy takes priority over the historical clue")
earlier.confirmedCopy = nil
j.upgrades[#j.upgrades + 1] = { t = earlier.t + 60, link = staffLink, key = earlier.key }
Eq(StaffWords(), "", "two historical entries for the design are ambiguous")
table.remove(j.upgrades)
earlier.custom = { hidden = true }
Eq(StaffWords(), "", "older hidden history stays out of the tooltip")
earlier.custom = nil
slots[16], bags[0][7] = nil, staff
Eq(Words(Build("GetBagItem", { 0, 7 }, staffData)), earlierWords, "the story follows the item from equipment to bags")
Eq(Words(Build("GetHyperlink", { staffLink }, staffData)), "", "chat links cannot read the character's context")

Section("a recorded receipt and first boss fit in one short footer")
local firstBoss = { t = now - 2, name = "The Harbor Watcher", instanceID = 123, instanceName = "Sunken Wharf" }
j.gearStories = {
    [staff.guid] = {
        origin = { kind = "auction", time = now - T.DAY, price = 12345 },
        wear = { t = now - 60, level = 23 },
        boss = firstBoss,
    },
}
local storyLines = Build("GetBagItem", { 0, 7 }, staffData)
Eq(#storyLines, 6, "native lines, heading and at most two facts")
Check(storyLines[5].text:find("You bought it at auction for", 1, true), "paid price comes from the receipt")
Check(storyLines[6].text:find("defeated The Harbor Watcher", 1, true), "the first boss takes the second line")
Check(storyLines[6].text:find("Sunken Wharf", 1, true), "the victory names the recorded instance")
local story = j.gearStories[staff.guid]
story.origin = { kind = "quest", time = now - 65, title = "Answer the Watch" }
Check(Words(Build("GetBagItem", { 0, 7 }, staffData)):find("“Answer the Watch” and put it straight on.", 1, true),
    "a quest reward and immediate equip read as one thought")
story.origin = { kind = "loot", time = now - T.DAY, name = "An Ashfield Scout" }
Check(Words(Build("GetBagItem", { 0, 7 }, staffData)):find("You looted it from An Ashfield Scout.", 1, true),
    "a directly observed creature source replaces the older location")

local function LootLine(origin)
    story.origin = origin
    local tooltipLines = Build("GetBagItem", { 0, 7 }, staffData)
    Check(tooltipLines[5].wrap, "the location sentence can wrap")
    return tooltipLines[5].text
end

Eq(LootLine({ kind = "loot", time = now - T.DAY, subZone = "Northwatch Hold", zone = "The Barrens", mapID = 1413 }),
    "You looted it in Northwatch Hold, The Barrens.", "the receipt names the recorded subzone and its zone")
Eq(LootLine({ kind = "loot", time = now - T.DAY, subZone = "Northwatch Hold", mapID = 1413 }),
    "You looted it in Northwatch Hold, The Barrens.", "an older receipt can resolve its zone from the saved map")
Eq(LootLine({ kind = "loot", time = now - T.DAY, subZone = "The Barrens", zone = "The Barrens" }),
    "You looted it in The Barrens.", "the zone is shown only once when both names match")
Eq(LootLine({ kind = "loot", time = now - T.DAY, subZone = "Northwatch Hold" }),
    "You looted it in Northwatch Hold.", "a subzone alone does not borrow a zone from elsewhere")
Eq(LootLine({ kind = "loot", time = earlier.found }),
    "You looted it at Ashfield Cemetery, Mulgore.", "a historical route fallback can name its own zone")

story.origin = { kind = "vendor", time = now - T.DAY, title = "The Quartermaster" }
Check(Words(Build("GetBagItem", { 0, 7 }, staffData)):find("You bought it from The Quartermaster.", 1, true),
    "an observed seller can be named without a price")
j.gearStories[crafted] = { boss = firstBoss }
Check(Words(Build("GetBagItem", { 0, 2 }, bagCraft)):find("defeated The Harbor Watcher", 1, true),
    "the boss memory can accompany a craft without a gear arrival")
j.gearStories[spare.guid] = { boss = firstBoss }
bags[0][6] = spare
earlier.confirmedCopy = staff.guid
local onlyBoss = Words(Build("GetBagItem", { 0, 6 }, staffData))
Check(onlyBoss:find("Item story", 1, true) and onlyBoss:find("defeated The Harbor Watcher", 1, true),
    "a copy with no acquisition story gets its own first boss memory")
earlier.custom = { hidden = true }
Eq(Words(Build("GetBagItem", { 0, 7 }, staffData)), "", "hidden exact diary history cannot resurface as a new footer")
earlier.custom, earlier.confirmedCopy = nil, nil

Section("owned supplies can recall how the character obtained that kind of item before")
local potion = Link(68401, "Healing Potion")
local ore = Link(68402, "Copper Ore")
local fish = Link(68403, "Raw Brilliant Smallfish")
local ration = Link(68404, "Scout's Ration")
local cloth = Link(68405, "Linen Cloth")
local supplies = { potion, ore, fish, ration, cloth }
local function SupplyTooltip(which, getter)
    local link = supplies[which]
    local _, id = ns.Upgrades.Key(link)
    local slot = 10 + which
    bags[0][slot] = { link = link, id = id, guid = "Item-1-0-" .. id }
    return Build(getter or "GetBagItem", { 0, slot }, { id = id, hyperlink = link }, { repeatCall = true })
end
itemAPI.IsEquippableItem = function(id) return id < 68401 end
local function EarlierSupply(which, expected)
    local result = SupplyTooltip(which)
    Eq(result[4] and result[4].text, "Earlier diary entry", "the footer labels the item-type memory")
    Eq(result[5] and result[5].text, expected, "the footer describes a recorded event")
    Eq(result[5] and result[5].wrap, true, "the entry can wrap")
    Eq(#result, 5, "one short fact follows the native lines")
end

Eq(Words(SupplyTooltip(1)), "", "supplies without diary evidence have no footer")
local made = ns.Workmanship.Add(j, { kind = "craft", t = now - 480, link = potion, itemID = 68401, quantity = 5 },
    { mapID = 1412, zone = "Mulgore" })
ns.Workmanship.Add(j, { kind = "learn", t = now - 60, link = potion, itemID = 68401, recipeID = 42 })
ns.Workmanship.Add(j, { kind = "fish", t = now - 450, link = fish, quantity = 2 },
    { mapID = 1412, subZone = "Stonebull Lake" })
local mined = ns.Journey.Append(j, "gathering", { t = now - 420, skill = "mining", outcome = "gathered", yield = {},
    subZone = "The Venture Co. Mine" }, { mapID = 1412 })
ns.Gathering.Yield(j, mined, 68402, "Copper Ore", ore, 3, 1)
ns.Journey.Append(j, "questEpisodes", { t = now - 300, state = "turnedIn", title = "Watch the Road",
    itemRewards = { { link = ration, quantity = 4 } } })
ns.Instances.New({ me = me, name = "Deadmines", instanceID = 36, loot = {
    { guid = me, item = cloth, time = now - 240 },
} })
EarlierSupply(1, "You made Healing Potion in Mulgore.")
EarlierSupply(2, "You gathered Copper Ore in The Venture Co. Mine.")
EarlierSupply(3, "You caught Raw Brilliant Smallfish in Stonebull Lake.")
EarlierSupply(4, "You received Scout's Ration for “Watch the Road”.")
EarlierSupply(5, "You looted Linen Cloth in Deadmines.")
Eq(Words(SupplyTooltip(1, "GetHyperlink")), "", "a link does not show a private diary entry")
itemAPI.IsEquippableItem = function() return true end
Eq(Words(SupplyTooltip(1)), "", "equipment does not use supply memories")
itemAPI.IsEquippableItem = function() return false end

ns.Instances.New({ me = me, name = "Sunken Wharf", loot = { { guid = trader, item = potion, time = now - 10 } } })
ns.Instances.New({ me = trader, name = "Sunken Wharf", loot = { { guid = me, item = potion, time = now - 9 } } })
ns.Touch()
EarlierSupply(1, "You made Healing Potion in Mulgore.")
local later = ns.Workmanship.Add(j, { kind = "craft", t = now - 8, link = potion, itemID = 68401, quantity = 2 })
EarlierSupply(1, "You made Healing Potion on " .. ns.UI.Format.DayMonth(later.t, now) .. ".")
ns.Custom.Hide(later)
EarlierSupply(1, "You made Healing Potion in Mulgore.")

local satchel = ns.InventoryOriginsSaved()
local key = ns.Upgrades.Key(potion)
local supply = bags[0][11]
satchel[supply.guid] = { key = key, count = 5, source = { kind = "vendor", time = now - 60, title = "The Quartermaster" } }
local itemInfo = C_Container.GetContainerItemInfo
local amount = 5
C_Container.GetContainerItemInfo = function() return { stackCount = amount } end
local stackResult = SupplyTooltip(1)
Eq(stackResult[4] and stackResult[4].text, "Item story", "a confirmed receipt gets the exact-item heading")
Eq(stackResult[5] and stackResult[5].text, "You bought it from The Quartermaster.", "the exact stack receipt wins")
amount = 6
EarlierSupply(1, "You made Healing Potion in Mulgore.")
C_Container.GetContainerItemInfo = itemInfo
ns.Custom.Hide(made)
Eq(Words(SupplyTooltip(1)), "", "no footer remains when all matching evidence is hidden")

Section("routine exact wear stays available without opening an outing story")
local ordinaryWear = { t = now - T.DAY, found = now - 3 * T.DAY, link = staffLink, itemGUID = staff.guid,
    soloOrigin = true, quality = 2, diaryRecordID = ns.NewJourneyID() }
j.upgrades[#j.upgrades + 1] = ordinaryWear
j.questEpisodes = nil
ns.Journey.Touch()
ns.UI.ShowJournal(nil, "journey")
Check(ns.Upgrades.Story.OutingOrigin(ordinaryWear), "the fixture has separate acquisition and wear outings")
local Text = ns.UI.JourneyText
local outing = { from = ordinaryWear.t - 1, to = ordinaryWear.t + 1, upgrades = { ordinaryWear } }
local plan = Text.PlanOuting(outing, j)
local option = plan.options[outing][1]
Check(option and option.text:find("I put on ", 1, true) and not option.text:find("first time", 1, true),
    "the exact ordinary item stays a deliberate story option with verified wear")
Eq(plan.episodes[outing], nil, "the ordinary item does not take the automatic lead")
plan = Text.PlanOuting(outing, j, nil, { selected = { test = option.id } })
Eq(plan.episodes[outing].id, option.id, "the routine item story can still be chosen")
ordinaryWear.ilvl, ordinaryWear.was = 21, { ilvl = 16 }
Check(Text.PlanOuting(outing, j).episodes[outing], "a recorded improvement can carry the story")
