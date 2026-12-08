-- Match a client receipt to a newly observed physical copy. Upgrade recaps
-- keep their own quality and replacement rules.
local _, ns = ...
local Journey, Upgrades = ns.Journey, ns.Upgrades
local SLACK = 2
local route, held, equipped, quest, merchant
local arrivals, receipts, recentWear, lootSlots, debits = {}, {}, {}, {}, {}

local function Reset()
    route, held, equipped, quest, merchant = nil, nil, nil, nil, nil
    arrivals, receipts, recentWear, lootSlots, debits = {}, {}, {}, {}, {}
end

local function Live()
    if ns.dbReadOnly then return end
    local j = Journey.Kept()
    if j ~= route then Reset(); route = j end
    return j
end

local function Word(value)
    value = ns.Plain(value)
    return type(value) == "string" and value ~= "" and value or nil
end

local function Number(value)
    value = ns.Plain(value)
    return type(value) == "number" and value or nil
end

local function Prune(now)
    for key, list in pairs(receipts) do
        for i = #list, 1, -1 do
            if now - list[i].time > 3 * SLACK + 1 then table.remove(list, i) end
        end
        if #list == 0 then receipts[key] = nil end
    end
    for guid, copy in pairs(arrivals) do
        if copy.resolved and now - copy.time > 4 * SLACK + 1 then arrivals[guid] = nil end
    end
    for i = #debits, 1, -1 do
        if now - debits[i].time > 4 * SLACK + 1 then table.remove(debits, i) end
    end
end

local function Note(link, kind, details)
    if not (Live() and held) then return end
    link = Word(link)
    local key = Upgrades.Key(link)
    if not key then return end
    local now = ns.Now()
    Prune(now)
    local receipt = details or {}
    receipt.kind, receipt.time = kind, receipt.time or now
    if kind == "quest" or kind == "loot" then receipt.link = link end
    local here = ns.Where()
    receipt.mapID, receipt.zone, receipt.subZone = here.mapID, here.zone, here.subZone
    local list = receipts[key] or {}
    receipts[key] = list
    list[#list + 1] = receipt
end

-- A native quest notification can duplicate the reward dialog. A
-- merchant confirmation can also follow a drag from the vendor.
local function SameTransaction(a, b)
    if a.kind ~= b.kind then return false end
    if a.kind == "quest" then return a.questID == b.questID and a.native ~= b.native end
    return a.kind == "vendor" and a.merchant == b.merchant and a.index == b.index
        and a.cursor ~= b.cursor and math.abs(a.time - b.time) <= 1
end

local function Paid(receipt)
    if not receipt.cost then return end
    local match
    for _, debit in ipairs(debits) do
        if debit.amount == receipt.cost and math.abs(debit.time - receipt.time) <= SLACK then
            if match then return end
            match = debit
        end
    end
    if not match then return end
    for _, list in pairs(receipts) do
        for _, other in ipairs(list) do
            if other ~= receipt and other.kind == "vendor" and not SameTransaction(receipt, other)
                and other.cost == match.amount
                and math.abs(match.time - other.time) <= SLACK then return end
        end
    end
    return match.amount
end

local function ConfirmedCorpse(slot, loot)
    local source = slot and slot.creatureSource
    local creatures = ns.CreatureHistory
    local id = source and ns.NpcID(source)
    local profile = id and creatures.Get(id)
    for i = #(profile and profile.encounters or {}), 1, -1 do
        local row = profile.encounters[i]
        if row.source == source and row.me == ns.ownGUID and row.personalLootAt == slot.opened
            and not ns.History.IsErased(ns.ownGUID, ns.History.Ref(row, "creatures")) then
            for _, receipt in ipairs(row.personalLootSample or {}) do
                if receipt.link == loot.link and (loot.quantity or 1) == receipt.count then return source end
            end
        end
    end
end

local function Origin(copy)
    local actual, loot, blocked, namedLoot, pushed
    local firstQuestAt, lastQuestAt
    for _, receipt in ipairs(receipts[copy.key] or {}) do
        if math.abs(receipt.time - copy.time) <= SLACK
            and (receipt.kind == "other" or (receipt.quantity or 1) == (copy.quantity or 1)) then
            if receipt.kind == "quest" then
                firstQuestAt = math.min(firstQuestAt or receipt.time, receipt.time)
                lastQuestAt = math.max(lastQuestAt or receipt.time, receipt.time)
            end
            if receipt.kind == "other" then
                blocked = true
            elseif receipt.kind == "lootSlot" then
                namedLoot = namedLoot == nil and receipt or false
            elseif receipt.kind == "push" then
                pushed = pushed == nil and receipt or false
            elseif receipt.kind == "loot" then
                if loot then return end
                loot = receipt
            elseif actual then
                if not SameTransaction(actual, receipt) then return end
                if receipt.native then
                    receipt.title = receipt.title or actual.title
                    actual = receipt
                elseif not actual.title then
                    actual.title = receipt.title
                end
            else
                actual = receipt
            end
        end
    end
    if blocked then return end
    -- The same quest can also announce its reward in loot chat.
    if loot and actual and actual.kind ~= "quest" then return end
    if actual and actual.kind == "vendor" then
        actual.price = Paid(actual)
        if not (actual.price or pushed) then return end
    end
    if loot then
        loot.name = namedLoot and namedLoot.name or nil
        loot.creatureSource = ConfirmedCorpse(namedLoot, loot)
    end
    return actual or loot, firstQuestAt, lastQuestAt
end

local function SavedOrigin(source)
    local origin = {}
    for _, field in ipairs({ "kind", "time", "questID", "title", "price", "mapID", "zone", "subZone", "name",
        "instanceID", "instanceName", "won", "questRef", "creatureSource", "link" }) do
        origin[field] = source[field]
    end
    return origin
end

local function Resolve(j, guid, copy)
    if Live() ~= j or arrivals[guid] ~= copy or copy.resolved then return end
    if copy.quantity and not Upgrades.InventoryArrivalPresent(guid, copy) then
        copy.resolved = true
        return
    end
    local source, firstQuestAt, lastQuestAt = Origin(copy)
    if source then
        for otherGUID, other in pairs(arrivals) do
            if otherGUID ~= guid and other.key == copy.key and math.abs(source.time - other.time) <= SLACK then
                source.used = true
                break
            end
        end
        if not source.used then
            source.used = true
            if source.kind == "quest" then
                local handIn = ns.Quests.RecordItemReward(j, source, firstQuestAt - SLACK, lastQuestAt + SLACK)
                source.questRef = ns.History.Ref(handIn, "questEpisodes")
            end
            if copy.quantity then
                Upgrades.SaveInventoryOrigin(guid, SavedOrigin(source))
            else
                j.gearStories = j.gearStories or {}
                local story = j.gearStories[guid] or {}
                j.gearStories[guid] = story
                if not story.origin then
                    story.origin, story.wear = SavedOrigin(source), copy.wear
                    Journey.Touch()
                end
            end
        end
    end
    -- Later resolutions still need to see this possible competing copy.
    copy.resolved = true
end

local function Queue(j, guid, copy)
    arrivals[guid] = copy
    C_Timer.After(2 * SLACK + 1, function() Resolve(j, guid, copy) end)
    return copy
end

function Upgrades.InventoryArrived(guid, key, quantity, now)
    local j = Live()
    if not (j and held) then return end
    Prune(now)
    if not arrivals[guid] then return Queue(j, guid, { key = key, time = now, quantity = quantity }) end
end

function Upgrades.ObserveGear(j, copies, worn, bankOpen, now)
    if Live() ~= j then return end
    if not held then
        if copies then held, equipped = copies, worn end
        return
    end
    Prune(now)
    if copies then
        for guid, key in pairs(copies) do
            if not (held[guid] or bankOpen or arrivals[guid] or (j.gearStories and j.gearStories[guid]
                and j.gearStories[guid].origin)) then
                local wear = recentWear[guid]
                local copy = { key = key, time = now, wear = wear and now - wear.t <= SLACK and wear or nil }
                Queue(j, guid, copy)
            end
        end
        held = copies
    end
    local level = Number(UnitLevel("player"))
    local laterWear
    for guid in pairs(worn) do
        local story = j.gearStories and j.gearStories[guid]
        if level and story and story.origin and story.origin.creatureSource and story.wear and story.wear.level
            and level > (story.wearLastLevel or story.wear.level) then
            story.wearLastLevel, laterWear = level, true
        end
        if not equipped[guid] then
            local copy = arrivals[guid]
            local wear = { t = now, level = level, observedOnly = true }
            recentWear[guid] = wear
            if story and story.origin and not story.wear then
                story.wear = wear
                Journey.Touch()
            elseif copy and not copy.resolved and not copy.wear then
                copy.wear = wear
            end
        end
    end
    if laterWear then Journey.Touch() end
    for guid, wear in pairs(recentWear) do
        if now - wear.t > SLACK then recentWear[guid] = nil end
    end
    equipped = worn
end

local function QuestTitle(id)
    return C_QuestLog and C_QuestLog.GetTitleForQuestID and Word(C_QuestLog.GetTitleForQuestID(id))
end

if C_EventUtils and C_EventUtils.IsEventValid and ns.Plain(C_EventUtils.IsEventValid("QUEST_LOOT_RECEIVED")) == true then
    ns.On("QUEST_LOOT_RECEIVED", function(_, id, link, quantity)
        id = Number(id)
        quantity = Number(quantity)
        if id and id > 0 and quantity and quantity > 0 then
            Note(link, "quest", { questID = id, title = QuestTitle(id), native = true, quantity = quantity })
        end
    end)
end

-- The quest dialog supplies guaranteed and selected rewards on clients
-- which do not emit a native gear receipt. The turn-in must actually finish.
local function Claim(dialog)
    if quest == dialog then quest = nil end
    if not dialog.claimed then return end
    for _, link in pairs(dialog.rewards) do
        Note(link, "quest", { questID = dialog.id, title = dialog.title, time = dialog.turnedIn })
    end
    if dialog.selected then
        Note(dialog.selected, "quest", { questID = dialog.id, title = dialog.title, time = dialog.turnedIn })
    end
end

ns.On("QUEST_COMPLETE", function()
    if not (Live() and GetQuestID and GetQuestItemLink and GetNumQuestRewards) then return end
    local id = Number(GetQuestID())
    if not id or id <= 0 then quest = nil; return end
    quest = { id = id, title = QuestTitle(id) or (GetTitleText and Word(GetTitleText())), rewards = {}, choices = {} }
    for i = 1, Number(GetNumQuestRewards()) or 0 do
        quest.rewards[i] = Word(GetQuestItemLink("reward", i))
    end
    for i = 1, GetNumQuestChoices and Number(GetNumQuestChoices()) or 0 do
        quest.choices[i] = Word(GetQuestItemLink("choice", i))
    end
end)
ns.On("QUEST_DETAIL", function() quest = nil end)
ns.On("QUEST_PROGRESS", function() quest = nil end)
ns.On("QUEST_FINISHED", function()
    if quest then quest.closed = ns.Now() end
end)
ns.On("QUEST_TURNED_IN", function(_, id)
    if not (Live() and quest and quest.id == Number(id)) or quest.turnedIn then return end
    if quest.closed and ns.Now() - quest.closed > SLACK then quest = nil; return end
    quest.turnedIn = ns.Now()
    local dialog = quest
    -- The turn-in can dispatch inside GetQuestReward, before its secure
    -- post-hook reports which choice was actually submitted.
    C_Timer.After(0, function() Claim(dialog) end)
end)

local function ChoseReward(choice)
    if not (Live() and quest) then return end
    if quest.closed and ns.Now() - quest.closed > SLACK then return end
    local id = GetQuestID and Number(GetQuestID())
    if id ~= quest.id and not quest.turnedIn then return end
    quest.selected, quest.claimed = quest.choices[Number(choice) or 0], true
end

ns.On("MERCHANT_SHOW", function()
    if Live() then
        merchant = { title = Word(UnitName("npc")), balance = GetMoney and Number(GetMoney()) }
    end
end)
ns.On("MERCHANT_CLOSED", function() merchant = nil end)
ns.On("PLAYER_MONEY", function()
    if not (merchant and GetMoney and Live()) then return end
    local balance = Number(GetMoney())
    if balance and merchant.balance and balance < merchant.balance then
        local now = ns.Now()
        Prune(now)
        debits[#debits + 1] = { amount = merchant.balance - balance, time = now }
    end
    merchant.balance = balance
end)

local function BuyFromMerchant(index, quantity, viaCursor)
    if not (merchant and GetMerchantItemLink and Number(index)) then return end
    local cost
    local info = C_MerchantFrame and C_MerchantFrame.GetItemInfo and ns.Plain(C_MerchantFrame.GetItemInfo(index))
    if type(info) == "table" and ns.Plain(info.hasExtendedCost) == false
        and Number(info.stackCount) == 1 and (quantity == nil or Number(quantity) == 1) then
        local price = Number(info.price)
        cost = price and price > 0 and price or nil
    end
    Note(GetMerchantItemLink(index), "vendor", {
        title = merchant.title, cost = cost, merchant = merchant, index = index, cursor = viaCursor,
    })
end

-- The native merchant also sells via drag-and-drop. A cursor leaving the
-- merchant is only an attempt until the payment or receipt and item arrive.
if C_EventUtils and C_EventUtils.IsEventValid and ns.Plain(C_EventUtils.IsEventValid("CURSOR_CHANGED")) == true then
    ns.On("CURSOR_CHANGED", function()
        if not (merchant and GetCursorInfo and Live()) then return end
        local kind, index = GetCursorInfo()
        if Word(kind) == "merchant" then
            merchant.cursor = Number(index)
        elseif merchant.cursor then
            local previous = merchant.cursor
            merchant.cursor = nil
            BuyFromMerchant(previous, nil, true)
        end
    end)
end

local function CollectMail(index, attachment)
    if not GetInboxItemLink or not Number(index) then return end
    local invoice, paid, quantity
    if GetInboxInvoiceInfo then
        local kind, _, _, amount, _, _, _, _, _, _, count = GetInboxInvoiceInfo(index)
        invoice, paid, quantity = kind, amount, Number(count)
    end
    local buyer = Word(invoice) == "buyer"
    local count = GetInboxHeaderInfo and Number((select(8, GetInboxHeaderInfo(index))))
    local price = buyer and count == 1 and (quantity == nil or quantity == 1) and Number(paid) or nil
    if price and price <= 0 then price = nil end
    for slot = attachment or 1, attachment or ATTACHMENTS_MAX_RECEIVE or 16 do
        Note(GetInboxItemLink(index, slot), buyer and "auction" or "other", { price = price })
    end
end

if hooksecurefunc then
    if type(GetQuestReward) == "function" then hooksecurefunc("GetQuestReward", ChoseReward) end
    if type(BuyMerchantItem) == "function" then
        hooksecurefunc("BuyMerchantItem", function(index, quantity) BuyFromMerchant(index, quantity) end)
    end
    if type(BuybackItem) == "function" and GetBuybackItemLink then
        hooksecurefunc("BuybackItem", function(index) Note(GetBuybackItemLink(index), "other") end)
    end
    if type(TakeInboxItem) == "function" then hooksecurefunc("TakeInboxItem", CollectMail) end
    if type(AutoLootMailItem) == "function" then
        hooksecurefunc("AutoLootMailItem", function(index) CollectMail(index) end)
    end
end

local function OpenLoot()
    if not (Live() and held and GetNumLootItems and GetLootSlotLink and GetLootSourceInfo) then return end
    lootSlots = {}
    local now = ns.Now()
    for slot = 1, Number(GetNumLootItems()) or 0 do
        local link = Word(GetLootSlotLink(slot))
        local raw, count, other = GetLootSourceInfo(slot)
        local source = Word(raw)
        if link and source and not ns.IsSecret(other) and other == nil then
            for _, token in ipairs({ "target", "mouseover" }) do
                if source == Word(UnitGUID(token)) then
                    local name = Word(UnitName(token))
                    if name then
                        lootSlots[slot] = { link = link, name = name, quantity = Number(count),
                            creatureSource = ns.NpcID(source) and source or nil, opened = now }
                        break
                    end
                end
            end
        end
    end
end

ns.On("LOOT_READY", OpenLoot)
ns.On("LOOT_OPENED", OpenLoot)
ns.On("LOOT_CLOSED", function() lootSlots = {} end)
ns.On("LOOT_SLOT_CHANGED", function(_, slot)
    slot = Number(slot)
    local source = lootSlots[slot]
    if source and Word(GetLootSlotLink(slot)) ~= source.link then lootSlots[slot] = nil end
end)
ns.On("LOOT_SLOT_CLEARED", function(_, slot)
    slot = Number(slot)
    local source = lootSlots[slot]
    if not source then return end
    lootSlots[slot] = nil
    Note(source.link, "lootSlot", { name = source.name, quantity = source.quantity, creatureSource = source.creatureSource,
        opened = source.opened })
end)

ns.OnChat("CHAT_MSG_LOOT", function(text)
    text = Word(text)
    if not (text and Live() and held) then return end
    local pushed = ns.ReadString(LOOT_ITEM_PUSHED_SELF_MULTIPLE, text) or ns.ReadString(LOOT_ITEM_PUSHED_SELF, text)
    if pushed then
        if not pushed[2] or tonumber(pushed[2]) == 1 then Note(pushed[1], "push") end
        return
    end
    local args = ns.ReadString(LOOT_ITEM_SELF_MULTIPLE, text) or ns.ReadString(LOOT_ITEM_SELF, text)
    if not args then return end
    local quantity = args[2] and tonumber(args[2]) or 1
    if quantity < 1 then return end
    local inside, visit = ns.Instances.Inside()
    local details = { quantity = quantity }
    if inside then
        details.instanceID, details.instanceName = visit.instanceID, visit.name
        local key, now = Upgrades.Key(args[1]), ns.Now()
        for _, roll in ipairs(visit.rolls or {}) do
            if roll.winner == ns.ownGUID and type(roll.time) == "number"
                and math.abs(now - roll.time) <= SLACK and Upgrades.Key(roll.item) == key then
                details.won = true
                break
            end
        end
    end
    Note(args[1], "loot", details)
end)

ns.On("SD_TRADE_COMPLETED", function(_, _, items)
    for _, item in ipairs(items or {}) do Note(item.link, "other") end
end)
ns.On("PLAYER_ENTERING_WORLD", function()
    lootSlots, merchant, quest = {}, nil, nil
end)
ns.On("PLAYER_LOGOUT", function()
    local j = Live()
    if j then
        for guid, copy in pairs(arrivals) do Resolve(j, guid, copy) end
    end
    Reset()
end)
ns.On("SD_SETTING_CHANGED", function(_, key)
    if key == "keepRoute" then Reset() end
end)
