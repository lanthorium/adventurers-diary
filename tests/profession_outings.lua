local T = ...
local mock, Check, Eq, Section = T.mock, T.Check, T.Eq, T.Section
local ns = T.Boot()
local J, G, W = ns.Journey, ns.Gathering, ns.Workmanship
local start = ns.DayStart(mock.now) + 36000
local gatheringDay, craftDay, enchantDay, quietDay = start, start + T.DAY, start + 2 * T.DAY, start + 3 * T.DAY
local mixedDay, chatDay = start + 4 * T.DAY, start + 5 * T.DAY
local map, zone, place = 1412, "Mulgore", "Red Rocks"
mock.mapID, mock.zone, mock.subZone = map, zone, place
mock.now = start - 60
mock.fire("PLAYER_ENTERING_WORLD")
mock.RunTimers()
local journey = J.Mine()

LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %s.", "You receive loot: %sx%d."
LOOT_ITEM_CREATED_SELF = "You create: %s."
local function Link(id, name, enchant)
    return ("|Hitem:%d:%s::::::::|h[%s]|h"):format(id, enchant or "", name)
end

local function Receipt(item, serial)
    mock.fire("CHAT_MSG_LOOT", "You receive loot: " .. item .. ".", "", nil, nil, nil, nil, nil, nil, nil, nil, serial)
end

Section("Mining, Herbalism and Skinning retain late loot slots")
local skills = {
    { key = "mining", spell = 2576, target = "Copper Vein", id = 2770, item = "Copper Ore", verb = "I mined" },
    { key = "herbalism", spell = 2366, target = "Briarthorn", id = 2450, item = "Briarthorn", verb = "I gathered herbs" },
    { key = "skinning", spell = 8613, target = "Plainstrider", id = 2318, item = "Light Leather", verb = "I did some skinning" },
}
local isDead = UnitIsDeadOrGhost
local corpse = false
UnitIsDeadOrGhost = function(unit) return unit == "softinteract" and corpse or isDead(unit) end
local function StartGather(skill, serial)
    corpse = skill.key == "skinning"
    local target = skill.target
    local guid = ("%s-0-1-1412-9-%d-000000001"):format(corpse and "Creature" or "GameObject", 1600 + serial)
    mock.SetUnit("softinteract", { name = { target }, guid = guid })
    mock.fire("UNIT_SPELLCAST_SENT", "player", target, "Cast-gather-" .. serial, skill.spell)
    mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-gather-" .. serial, skill.spell)
    local records = G.List(journey)
    return records[#records], Link(skill.id, skill.item), guid
end
local function Gather(skill, serial)
    mock.now = gatheringDay + serial * 5
    local harvest, item, guid = StartGather(skill, serial)
    mock.loot = { { link = item, sources = { guid, 1 } } }
    mock.fire("LOOT_READY", true)
    Receipt(item, 100 + serial)
    if serial == 11 then mock.loot[1].sources[2] = 2
    else mock.loot[2] = { link = item, sources = { guid, 1 } } end
    mock.fire("LOOT_OPENED", true, false)
    Receipt(item, 200 + serial)
    Receipt(item, 200 + serial)
    Receipt(item, 300 + serial)
    mock.fire("LOOT_CLOSED")
    Eq(harvest.skill, skill.key, "the completed cast identifies " .. skill.key)
    Eq(harvest.outcome, "gathered", "the completed cast retains the action")
    Eq(harvest.yield[1] and harvest.yield[1].count, 2, skill.key .. " keeps the late slot and counts each receipt once")
end
for i, skill in ipairs(skills) do
    Gather(skill, i * 10 + 1)
    Gather(skill, i * 10 + 2)
end

Section("same-item loot from another source cannot become a harvest")
mock.now = craftDay + 4
local mixed, ore, vein = StartGather(skills[1], 51)
mock.loot = { { link = ore, sources = { vein, 1 } } }
mock.fire("LOOT_READY", true)
Receipt(ore, 450)
local other = "Creature-0-1-1412-9-1800-000000001"
mock.loot[1].sources = { vein, 1, other, 1 }
mock.fire("LOOT_OPENED", true, false)
Receipt(ore, 451)
mock.fire("LOOT_CLOSED")
Eq(#mixed.yield, 0, "OPENED can rule out the source of a receipt seen before it")
mock.now = mock.now + 5
local closed, _, source = StartGather(skills[1], 52)
mock.loot = { { link = ore, sources = { source, 1 } } }
mock.fire("LOOT_READY", true)
mock.fire("LOOT_CLOSED")
mock.loot[1].sources = { other, 1 }
mock.fire("LOOT_READY", true)
mock.fire("LOOT_OPENED", true, false)
Receipt(ore, 452)
mock.fire("LOOT_CLOSED")
Eq(#closed.yield, 0, "a new window cannot give its receipt to an unlooted vein")
for i, skill in ipairs(skills) do
    mock.now = mixedDay + 60 + i * 5
    StartGather(skill, 60 + i)
end
mock.SetUnit("softinteract", nil)
UnitIsDeadOrGhost = isDead

Section("shared craft events retain completed batches and profession identity")
local recipes = {
    { 2330, 118, "Minor Healing Potion", "Alchemy", 171 },
    { 2657, 2840, "Copper Bar", "Mining", 186 },
    { 2660, 2862, "Rough Sharpening Stone", "Blacksmithing", 164 },
    { 2538, 2679, "Charred Wolf Meat", "Cooking", 185 },
    { 3918, 4357, "Rough Blasting Powder", "Engineering", 202 },
    { 3275, 1251, "Linen Bandage", "First Aid", 129 },
    { 2149, 2302, "Handstitched Leather Boots", "Leatherworking", 165 },
    { 2963, 2996, "Bolt of Linen Cloth", "Tailoring", 197 },
}
local byID = {}
for _, recipe in ipairs(recipes) do byID[recipe[1]] = recipe end
local incidental = { 2540, 2681, "Roasted Boar Meat", "Cooking", 185 }
local unfinished = { 25278, 20817, "Bronze Setting", "Jewelcrafting", 755 }
byID[incidental[1]], byID[unfinished[1]] = incidental, unfinished
C_TradeSkillUI = {
    GetRecipeInfo = function(id) local row = byID[id]; return row and { name = row[3], learned = true } end,
    GetRecipeOutputItemData = function(id) local row = byID[id]; return row and { itemID = row[2] } end,
    GetProfessionInfoByRecipeID = function(id)
        local row = byID[id]
        return row and { professionName = row[4], professionID = row[5] }
    end,
}
local function Make(recipe, operation)
    mock.fire("TRADE_SKILL_ITEM_CRAFTED_RESULT", { itemID = recipe[2], hyperlink = Link(recipe[2], recipe[3]),
        quantity = 1, operationID = operation })
end
mock.now = gatheringDay + 330
mock.fire("TRADE_SKILL_CRAFT_BEGIN", incidental[1])
Make(incidental, 20)
for i, recipe in ipairs(recipes) do
    mock.now = gatheringDay + 315 + i
    mock.fire("TRADE_SKILL_CRAFT_BEGIN", recipe[1])
    Make(recipe, i)
end
for i, recipe in ipairs(recipes) do
    mock.now = craftDay + 35 * i
    mock.fire("TRADE_SKILL_CRAFT_BEGIN", recipe[1])
    Make(recipe, 100 + i)
    mock.fire("CHAT_MSG_LOOT", "You create: " .. Link(recipe[2], recipe[3]) .. ".")
    Make(recipe, 100 + i)
    Make(recipe, 200 + i)
    local records = W.List(journey)
    local batch = records[#records]
    Eq(batch.profession, recipe[4], "the batch retains its recorded profession")
    Eq(batch.recipeID, recipe[1], "the batch retains its recipe")
    Eq(batch.quantity, 2, "the batch counts completed products once")
    Check(not batch.first, "the repeat batch is ordinary work")
end
mock.now = craftDay + 288
mock.fire("TRADE_SKILL_CRAFT_BEGIN", incidental[1])
Make(incidental, 300)
local before = #W.List(journey)
mock.now = craftDay + 290
mock.fire("TRADE_SKILL_CRAFT_BEGIN", unfinished[1])
mock.fire("TRADE_SKILL_CLOSE")
Eq(#W.List(journey), before, "a recipe selected and abandoned creates no work")

Section("an exact enchant is distinct from a craft or ordinary loot")
local enchanted = {}
C_Item.GetItemLinkByGUID = function(id) return enchanted[id] end
local function Enchant(at, serial, name)
    local link, guid = Link(2501, name, 33), "Item-1-0-" .. serial
    mock.now, enchanted[guid] = at, link
    mock.fire("TRADE_SKILL_ITEM_CRAFTED_RESULT", { itemID = 2501, hyperlink = link,
        itemGUID = guid, isEnchant = true, operationID = serial })
end
Enchant(enchantDay + 60, 501, "Training Blade")
local work = W.List(journey)
Eq(work[#work].kind, "enchant", "a verified changed item is retained as an enchant")
Eq(work[#work].quantity, nil, "an enchant creates no additional item")
local otherEnchants = { "Alder Staff", "Birch Staff", "Cedar Staff", "Dogwood Staff" }
for i, name in ipairs(otherEnchants) do Enchant(enchantDay + 60 + i, 501 + i, name) end
Enchant(mixedDay + 25, 506, "Practice Blade")
mock.now = quietDay + 60
mock.fire("TRADE_SKILL_CRAFT_BEGIN", recipes[1][1])
Make(recipes[1], 600)

Section("self-created loot can prove a repeat craft without recipe context")
local created = "You create: " .. Link(118, "Minor Healing Potion") .. "."
mock.now = quietDay + 330
mock.fire("TRADE_SKILL_CLOSE")
mock.fire("CHAT_MSG_LOOT", created)
mock.now = mock.now + 3
mock.RunTimers()
mock.now = chatDay + 60
mock.fire("CHAT_MSG_LOOT", created)
mock.now = mock.now + 3
mock.RunTimers()
local chatCraft = work[#work]
Check(chatCraft and chatCraft.name == "Minor Healing Potion" and chatCraft.quantity == 1 and not chatCraft.first,
    "the repeat craft was confirmed by a self-created receipt")
Check(not chatCraft.explicitBatch and not chatCraft.recipeID, "the receipt has no recipe or batch metadata")

Section("dated Copy keeps the workshop story and all completed work")
local sittings = {}
journey.segments = {}
for _, day in ipairs({ gatheringDay, craftDay, enchantDay, quietDay, mixedDay, chatDay }) do
    journey.segments[#journey.segments + 1] = { kind = "stop", from = day, to = day + 300, seconds = 300,
        mapID = map, subZone = place, x = 0.4, y = 0.6, r = 20, levelFrom = 10, levelTo = 10 }
    sittings[#sittings + 1] = { from = day, to = day + 300, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
end
journey.sittings = ns.Sittings.Lines(sittings)
mock.now = chatDay + 300
J.Touch()
local diary, show = ns.UI.YourDiary, StaticPopup_Show
StaticPopup_Show = function(...)
    local dialog = show(...)
    dialog.EditBox = CreateFrame("EditBox")
    return dialog
end
local function Copy(at, expanded)
    ns.UI.ShowJournal(nil, "journey")
    ns.UI.RefreshJourneyPage(false)
    Check(diary.OpenOutingAt(at), "open the profession chapter")
    local page = ns.UI.JourneyPage()
    if expanded then
        for _, row in ipairs(page.items) do
            if row.chapterKey == "outing-details" then row.action(); break end
        end
    end
    assert(diary.OutingCopyItem(page, page.recap.entries[page.open])).action()
    return mock.popups[#mock.popups].EditBox:GetText()
end
local gathered = Copy(gatheringDay + 60)
for _, skill in ipairs(skills) do
    Eq(select(2, gathered:gsub(skill.verb, "")), 1, skill.key .. " is told once in main Copy | " .. gathered)
end
Check(gathered:find("I gathered herbs at Red Rocks.", 1, true), "the gathering story uses the recorded place")
local crafted = Copy(craftDay + 35)
local details = Copy(craftDay + 35, true)
for i, recipe in ipairs(recipes) do
    local product = recipe[4] == "Tailoring" and "Bolts of Linen Cloth" or recipe[3]
    if i <= 6 then
        Check(crafted:find(product, 1, true), "an earlier batch stays in the workshop story for " .. recipe[4])
    else
        Check(not crafted:find(product, 1, true), "the crowded workshop story leaves later batches in Details")
    end
    Check(details:find(recipe[3], 1, true), "expanded Copy retains the completed batch for " .. recipe[4])
end
Check(not crafted:find(incidental[3], 1, true), "one routine recipe stays out of the main account")
Check(crafted:find("At Red Rocks, I made two Minor Healing Potions and two Copper Bars.", 1, true),
    "the workshop story names the place and combines the batches: " .. crafted)
Check(details:find("I made 2 × Charred Wolf Meat.", 1, true), "expanded Copy retains the exact batch output")
Check(details:find("I made Roasted Boar Meat.", 1, true), "expanded Copy retains the smaller craft")
Check(not details:find(unfinished[3], 1, true), "an abandoned recipe never becomes a craft in Copy")
Check(Copy(enchantDay + 60):find("I enchanted Training Blade.", 1, true), "a quiet chapter names the exact enchant")
Check(Copy(quietDay + 60):find("I made a Minor Healing Potion at Red Rocks.", 1, true),
    "a single completed recipe can carry a quiet chapter")
Check(Copy(chatDay + 60):find("I made a Minor Healing Potion at Red Rocks.", 1, true),
    "a repeat craft confirmed by chat alone can carry a quiet chapter")

Section("expanded Copy retains profession work outside the lead story")
local mixedMain = Copy(mixedDay + 25)
Check(mixedMain:find("I enchanted Practice Blade.", 1, true), "the enchant leads the mixed outing: " .. mixedMain)
local mixedDetails = Copy(mixedDay + 25, true)
for _, words in ipairs({ "I skinned Plainstrider.", "I did some mining.", "I gathered herbs." }) do
    Check(mixedDetails:find(words, 1, true), "expanded Copy retains " .. words .. " | " .. mixedDetails)
end
local enchantDetails = Copy(enchantDay + 60, true)
for _, name in ipairs(otherEnchants) do
    Check(enchantDetails:find("I enchanted " .. name .. ".", 1, true), "expanded Copy retains " .. name .. " | " .. enchantDetails)
end
StaticPopup_Show = show
