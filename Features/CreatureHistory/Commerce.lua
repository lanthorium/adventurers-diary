-- A merchant quote describes an offered price. A labelled purchase or
-- repair needs the matching player's debit and the delivered result.
local _, ns = ...
local Creatures, Journey, History = ns.CreatureHistory, ns.Journey, ns.History
local L, Fmt, Format, Text = ns.L, ns.Fmt, ns.UI.Format, ns.UI.JourneyText
local DOMAIN, WINDOW, CLOSE_TAIL = "npcCommerce", 3, 2
local merchant, pending

Journey.RegisterList(DOMAIN, { cap = 512 })

local function Read(fn, ...)
    if not fn then return end
    local ok, a, b = pcall(fn, ...)
    if ok then return ns.Plain(a), ns.Plain(b) end
end

local function Whole(value, min)
    value = ns.Plain(value)
    if type(value) == "number" and value >= (min or 0) and value < math.huge and value % 1 == 0 then return value end
end

local function Live()
    if ns.ownGUID and not ns.dbReadOnly then return Journey.Kept() end
end

local function Reset()
    merchant, pending = nil, nil
end

ns.RegisterStore("creature commerce interaction", Reset)

ns.On("MERCHANT_SHOW", function()
    Reset()
    local j, guid = Live(), Read(UnitGUID, "npc")
    local npc = j and Creatures.FromUnit("npc", guid)
    if npc then merchant = { j = j, guid = guid, id = npc.npcID, name = npc.name } end
end)

ns.On("MERCHANT_CLOSED", function()
    if merchant and not merchant.closed then merchant.closed = ns.Now() end
end)

for _, event in ipairs({ "PLAYER_LEAVING_WORLD", "PLAYER_LOGOUT", "GOSSIP_SHOW", "TRAINER_SHOW", "QUEST_DETAIL",
    "QUEST_COMPLETE", "QUEST_PROGRESS", "TRADE_SHOW", "MAIL_SHOW", "BANKFRAME_OPENED", "AUCTION_HOUSE_SHOW", "LOOT_OPENED" }) do
    ns.On(event, Reset)
end
ns.On("SD_SETTING_CHANGED", function(_, key)
    if key == "keepRoute" then Reset() end
end)

local function Current(now, allowClosed)
    if not merchant or Live() ~= merchant.j then return end
    local raw = UnitGUID("npc")
    if ns.IsSecret(raw) then return end
    local guid = ns.Plain(raw)
    if merchant.closed then
        if allowClosed and now >= merchant.closed and now - merchant.closed <= CLOSE_TAIL
            and (not guid or guid == merchant.guid) then return merchant end
    elseif guid == merchant.guid then
        return merchant
    end
end

local function Balance()
    return Whole(Read(GetMoney))
end

local function Items(id)
    return Whole(Read(C_Item and C_Item.GetItemCount, id, false, false, false))
end

local function Position(slot, bag)
    if not ItemLocation then return end
    if bag then return Read(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot) end
    return Read(ItemLocation.CreateFromEquipmentSlot, ItemLocation, slot)
end

local function Durability(slot, bag)
    local now, full
    if bag then
        now, full = Read(C_Container and C_Container.GetContainerItemDurability, bag, slot)
    else
        now, full = Read(GetInventoryItemDurability, slot)
    end
    now, full = Whole(now), Whole(full, 1)
    local pos = now and full and Position(slot, bag)
    local guid = pos and Read(C_Item and C_Item.GetItemGUID, pos)
    if type(guid) == "string" and guid:sub(1, 5) == "Item-" and now <= full then return now, full, guid end
end

local function Damaged(slot, bag)
    local current, full, guid = Durability(slot, bag)
    if current and current < full then return { slot = slot, bag = bag, health = current, max = full, guid = guid } end
end

local function DamagedGear()
    local items = {}
    for slot = INVSLOT_FIRST_EQUIPPED or 1, INVSLOT_LAST_EQUIPPED or 19 do
        local item = Damaged(slot)
        if item then items[#items + 1] = item end
    end
    local bags = NUM_BAG_SLOTS or 4
    if Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag then bags = math.max(bags, Enum.BagIndex.ReagentBag) end
    for bag = 0, bags do
        local slots = Whole(Read(C_Container and C_Container.GetContainerNumSlots, bag)) or 0
        for slot = 1, slots do
            local item = Damaged(slot, bag)
            if item then items[#items + 1] = item end
        end
    end
    return items
end

local function Start(now, ticket)
    -- If a second request overlaps, later balance and inventory deltas can
    -- combine both. Let the client finish before binding another receipt.
    if pending and now >= pending.t and now - pending.t <= WINDOW then
        local prior = pending
        if prior.cursor ~= ticket.cursor and prior.kind == "purchase" and ticket.kind == "purchase"
            and prior.itemID == ticket.itemID and prior.quantity == ticket.quantity and prior.cost == ticket.cost then
            if not ticket.cursor then return end
        else
            pending = { t = now, blocked = true }
            return
        end
    end
    local money = ticket.wallet or Balance()
    if not (money and ticket.cost and ticket.cost > 0 and money >= ticket.cost) then return end
    ticket.t, ticket.wallet, ticket.where = now, money, ticket.where or ns.Where()
    pending = ticket
    return true
end

local function PurchaseTicket(index, quantity)
    index = Whole(index, 1)
    if not index or ns.IsSecret(quantity) then return end
    local info = Read(C_MerchantFrame and C_MerchantFrame.GetItemInfo, index)
    local link = Read(GetMerchantItemLink, index)
    if type(info) ~= "table" or type(link) ~= "string" or ns.Plain(info.hasExtendedCost) ~= false
        or ns.IsSecret(info.currencyID) or (info.currencyID and info.currencyID ~= 0) then return end
    local itemID = ns.JourneyID(tonumber(link:match("|Hitem:(%d+)")))
    local itemName = Creatures.LootName(link)
    local stack, quote = Whole(info.stackCount, 1), Whole(info.price, 1)
    if not (itemID and itemName and stack and quote) then return end
    local count = quantity == nil and stack or Whole(quantity, 1)
    local initial = Items(itemID)
    local expected = count and Whole(quote * count / stack, 1)
    if expected and initial then
        return { kind = "purchase", itemID = itemID, title = itemName, quantity = count,
            initial = initial, cost = expected, wallet = Balance(), where = ns.Where() }
    end
end

local function Requested(index, quantity)
    local now = ns.Now()
    local active = Current(now)
    if not active then return end
    local ticket = PurchaseTicket(index, quantity)
    if ticket then Start(now, ticket) elseif pending then pending = { t = now, blocked = true } end
end

local function RepairAll(guild)
    local now = ns.Now()
    local active = Current(now)
    if not active then return end
    if ns.IsSecret(guild) or (guild ~= nil and guild ~= false) then
        if pending then pending = { t = now, blocked = true } end
        return
    end
    local quote, offered = Read(GetRepairAllCost)
    local cost = offered == true and Whole(quote, 1)
    if cost then
        local anchors = DamagedGear()
        if #anchors > 0 then Start(now, { kind = "repair", cost = cost, gear = anchors }) end
    end
end

local function RepairOne(slot, bag)
    local now = ns.Now()
    local active = Current(now)
    if not active or not slot or Read(InRepairMode) ~= true then return end
    local item = Damaged(slot, bag)
    if not item then return end
    local infoAPI = C_TooltipInfo
    local info
    if bag then info = Read(infoAPI and infoAPI.GetBagItem, bag, slot)
    else info = Read(infoAPI and infoAPI.GetInventoryItem, "player", slot) end
    local cost = type(info) == "table" and Whole(info.repairCost, 1)
    if cost then Start(now, { kind = "repair", cost = cost, gear = { item } }) end
end

local function HookGlobal(name, fn)
    if hooksecurefunc and type(_G[name]) == "function" then hooksecurefunc(name, fn) end
end

HookGlobal("BuyMerchantItem", Requested)
HookGlobal("RepairAllItems", RepairAll)
HookGlobal("PickupInventoryItem", function(slot) RepairOne(Whole(slot, 1)) end)
HookGlobal("BuybackItem", function()
    if pending then pending = { t = ns.Now(), blocked = true } end
end)
if hooksecurefunc and C_Container and C_Container.PickupContainerItem then
    hooksecurefunc(C_Container, "PickupContainerItem", function(bag, slot)
        bag, slot = Whole(bag), Whole(slot, 1)
        if bag and slot then RepairOne(slot, bag) end
    end)
end

local function RepairOutcome(ticket)
    local complete = true
    for _, item in ipairs(ticket.gear) do
        local current, full, guid = Durability(item.slot, item.bag)
        if guid ~= item.guid or full ~= item.max or current < item.health then return end
        if current ~= full then complete = false end
    end
    return complete
end

local function RecentDungeon(now)
    local visit = ns.Instances.Current()
    local span = visit and visit.spans and visit.spans[#visit.spans]
    if span and visit.instanceType == "party" and span.exitObserved and not span.ghost
        and span.to < now and now - span.to <= ns.Instances.GAP and ns.Instances.Substantive(visit, now) then
        return ns.JourneyID(visit.id)
    end
end

local function TryReceipt(event)
    local ticket, now = pending, ns.Now()
    if not ticket or ticket.blocked then return end
    local active = Current(now, true)
    if not active or now < ticket.t or now - ticket.t > WINDOW then pending = nil; return end

    if event == "PLAYER_MONEY" then
        local money = Balance()
        if not money or (money ~= ticket.wallet and ticket.wallet - money ~= ticket.cost) then
            pending = nil
            return
        end
        if ticket.wallet - money == ticket.cost then ticket.paid = true end
    elseif ticket.kind == "purchase" and event == "BAG_UPDATE_DELAYED" then
        local count = Items(ticket.itemID)
        if not count or (count ~= ticket.initial and count - ticket.initial ~= ticket.quantity) then
            pending = nil
            return
        end
        if count - ticket.initial == ticket.quantity then ticket.received = true end
    elseif ticket.kind == "repair" then
        ticket.received = RepairOutcome(ticket)
        if ticket.received == nil then pending = nil; return end
    end

    if ticket.paid and ticket.received then
        pending = nil
        if Balance() ~= ticket.wallet - ticket.cost then return end
        if ticket.kind == "purchase" then
            if Items(ticket.itemID) ~= ticket.initial + ticket.quantity then return end
            if active.cursor and active.cursor.itemID == ticket.itemID then active.cursor = nil end
        elseif RepairOutcome(ticket) ~= true then return end
        Journey.Append(active.j, DOMAIN, { kind = ticket.kind, t = now, npcID = active.id, name = active.name,
            cost = ticket.cost, itemID = ticket.itemID, title = ticket.title, quantity = ticket.quantity,
            afterVisitID = ticket.kind == "repair" and RecentDungeon(now) or nil }, ticket.where)
        ns.Fire("SD_CREATURE_HISTORY_CHANGED", active.id)
    end
end

local function Optional(event, callback)
    if not C_EventUtils or not C_EventUtils.IsEventValid or Read(C_EventUtils.IsEventValid, event) then
        ns.On(event, callback)
    end
end

for _, event in ipairs({ "PLAYER_MONEY", "BAG_UPDATE_DELAYED", "UPDATE_INVENTORY_DURABILITY" }) do
    Optional(event, function() TryReceipt(event) end)
end

Optional("CURSOR_CHANGED", function()
    local now = ns.Now()
    local active = Current(now)
    if not active or not GetCursorInfo then return end
    local ok, kind, index = pcall(GetCursorInfo)
    if not ok or ns.IsSecret(kind) then active.cursor = nil; return end
    if kind == "merchant" then
        local candidate = PurchaseTicket(index)
        if candidate then candidate.cursor, candidate.heldAt = true, now end
        active.cursor = candidate
    elseif active.cursor then
        local candidate = active.cursor
        active.cursor = nil
        if candidate.wallet and now >= candidate.heldAt and now - candidate.heldAt <= WINDOW and Start(now, candidate) then
            -- The bag or wallet can change before the cursor notification.
            TryReceipt("PLAYER_MONEY")
            TryReceipt("BAG_UPDATE_DELAYED")
        end
    end
end)

local book, reads = nil, {}

local function Catalog(owner, checkpoint)
    if book ~= ns.history then book, reads = ns.history, {} end
    local j, revision = Journey.For(owner), ns.HistoryRevisions.CreatureStatisticsRevision(owner)
    local old = reads[owner]
    if old and old.j == j and old.revision == revision and old.edit == Journey.readingRevision
        and (not old.retryAt or ns.Now() < old.retryAt) then return old end
    local result = { j = j, revision = revision, edit = Journey.readingRevision, groups = {}, profiles = {} }
    local skip = {}
    local function Include(row)
        if row.hidden or row.custom or row.customOf or row.inserted or row.me and row.me ~= owner then return end
        local id, t, cost = ns.JourneyID(row.npcID), Whole(row.t), Whole(row.cost, 1)
        if not (id and t and cost and type(row.name) == "string" and row.name ~= "") then return end
        if row.kind == "purchase" then
            if not (ns.JourneyID(row.itemID) and Whole(row.quantity, 1) and type(row.title) == "string" and row.title ~= "") then return end
        elseif row.kind ~= "repair" then return end
        local group = result.groups[id]
        if not group then
            group = { rows = {}, profile = { npcID = id, npcName = row.name, t = t } }
            result.groups[id] = group
            result.profiles[#result.profiles + 1] = group.profile
        elseif t > group.profile.t then
            group.profile.t, group.profile.npcName = t, row.name
        end
        group.rows[#group.rows + 1] = row
    end
    for _, row in ipairs(Journey.List(j, DOMAIN)) do
        if checkpoint then checkpoint() end
        local ref = History.Ref(row, DOMAIN)
        if ref then
            skip[ref] = true
            if not History.IsErased(owner, ref) then Include(row) end
        end
    end
    local durable, complete = History.RetainedDomain(owner, DOMAIN, { skip = skip, checkpoint = checkpoint })
    for _, entry in ipairs(durable) do
        if checkpoint then checkpoint() end
        Include(entry.record)
    end
    result.complete = complete
    if not complete then result.retryAt = ns.Now() + CLOSE_TAIL end
    table.sort(result.profiles, function(a, b) return a.npcID < b.npcID end)
    if book == ns.history and Journey.For(owner) == j and ns.HistoryRevisions.CreatureStatisticsRevision(owner) == revision then
        reads[owner] = result
    end
    return result
end

local function BestPrice(item)
    local each = item.best.cost / item.best.quantity
    if each % 1 == 0 then return Fmt(L["Best price %s each"], Format.Money(each)) end
    return Fmt(L["Best price %1$s for %2$d"], Format.Money(item.best.cost), item.best.quantity)
end

local function UnitPrice(record)
    local each = record.cost / record.quantity
    if each % 1 == 0 then return Fmt(L["%s each"], Format.Money(each)) end
    return Fmt(L["%1$s for %2$d"], Format.Money(record.cost), record.quantity)
end

function Creatures.CommerceInsights(owner, id, checkpoint)
    local result = { sections = {}, complete = true }
    if not (ns.history and not ns.dbReadOnly and ns.SafeGUID(owner) and ns.JourneyID(id)) then return result end
    local catalog = Catalog(owner, checkpoint)
    result.complete = catalog.complete
    local group = catalog.groups[id]
    if not group then return result end
    local purchases, items, repairs = {}, {}, {}
    local spent, repaired, count, largest, biggestRepair = 0, 0, 0
    local visits, visitCount = {}, 0
    for _, record in ipairs(group.rows) do
        if checkpoint then checkpoint() end
        if record.kind == "purchase" then
            local item = items[record.itemID]
            if not item then
                item = { id = record.itemID, title = record.title, count = 0, spent = 0, purchases = 0,
                    best = record, first = record, last = record }
                items[record.itemID] = item
                purchases[#purchases + 1] = item
            end
            item.count, item.spent, item.purchases = item.count + record.quantity, item.spent + record.cost, item.purchases + 1
            local best = item.best
            if record.cost * best.quantity < best.cost * record.quantity then item.best = record end
            if record.t < item.first.t then item.first = record end
            if record.t > item.last.t then item.last = record end
            if not largest or record.cost > largest.cost or (record.cost == largest.cost and record.t > largest.t) then
                largest = record
            end
            spent, count = spent + record.cost, count + 1
        else
            repairs[#repairs + 1] = record
            repaired = repaired + record.cost
            if not biggestRepair or record.cost > biggestRepair.cost then biggestRepair = record end
            local visit = ns.JourneyID(record.afterVisitID)
            if visit and not visits[visit] and not History.IsErased(owner, ("v:%.0f"):format(visit)) then
                visits[visit], visitCount = true, visitCount + 1
            end
        end
    end
    if largest then
        table.sort(purchases, function(a, b)
            if a.count ~= b.count then return a.count > b.count end
            if a.title ~= b.title then return a.title < b.title end
            return a.id < b.id
        end)
        local section = { key = "merchant-purchases", title = L["Purchases"], detail = Fmt(L["Paid %s"], Format.Money(spent)), rows = {} }
        for _, item in ipairs(purchases) do
            if checkpoint then checkpoint() end
            local detail = Fmt(L["%1$d bought, %2$s paid. %3$s."], item.count, Format.Money(item.spent), BestPrice(item))
            if item.purchases > 1 then detail = detail .. "\n" .. Fmt(L["Bought on %d occasions"], item.purchases) end
            if item.first.cost * item.last.quantity ~= item.last.cost * item.first.quantity then
                detail = detail .. "\n" .. Fmt(L["First paid %1$s, most recently %2$s."], UnitPrice(item.first), UnitPrice(item.last))
            end
            section.rows[#section.rows + 1] = { key = "buy:" .. item.id, title = item.title,
                detail = detail }
        end
        section.rows[#section.rows + 1] = { key = "biggest-buy", title = L["Largest purchase"],
            detail = Fmt(L["%1$d × %2$s for %3$s"], largest.quantity, largest.title, Format.Money(largest.cost)) }
        result.sections[#result.sections + 1] = section
        if largest.cost >= 10000 or (count >= 3 and largest.cost * (count - 1) >= (spent - largest.cost) * 3) then
            result.line = Fmt(L["My biggest purchase here was %1$s for %2$s."],
                Text.Items(largest.quantity, largest.title), Format.Money(largest.cost))
        elseif purchases[1].purchases >= 3 and purchases[1].count >= 20 then
            result.line = Fmt(L["I bought %s here."], Text.Items(purchases[1].count, purchases[1].title))
        end
    end
    if biggestRepair then
        table.sort(repairs, function(a, b) return a.t > b.t or (a.t == b.t and a.diaryRecordID > b.diaryRecordID) end)
        local section = { key = "merchant-repairs", title = L["Repairs"], detail = Fmt(L["Paid %s"], Format.Money(repaired)), rows = {} }
        if visitCount > 0 then
            section.detail = section.detail .. "\n" .. ns.Plural(visitCount,
                L["Repairs after %d dungeon visit|Repairs after %d different dungeon visits##plural"])
        end
        section.rows[1] = { key = "biggest-repair", title = L["Largest repair bill"], detail = Format.Money(biggestRepair.cost) }
        for _, repair in ipairs(repairs) do
            if checkpoint then checkpoint() end
            section.rows[#section.rows + 1] = { key = "repair:" .. repair.diaryRecordID,
                title = Format.ShortDate(repair.t, true), detail = Format.Money(repair.cost) }
        end
        result.sections[#result.sections + 1] = section
        local standsOut = biggestRepair.cost >= 10000
            or (#repairs >= 2 and biggestRepair.cost * (#repairs - 1) >= (repaired - biggestRepair.cost) * 3)
        if standsOut and (not result.line or biggestRepair.cost > largest.cost) then
            result.line = Fmt(L["My biggest repair bill here came to %s."], Format.Money(biggestRepair.cost))
        elseif not result.line and visitCount >= 3 then
            result.line = Fmt(L["I came here for repairs after %d different dungeon visits."], visitCount)
        end
    end
    return result
end

function Creatures.CommerceProfiles(owner)
    if not (ns.history and not ns.dbReadOnly and ns.SafeGUID(owner)) then return {} end
    return Catalog(owner).profiles
end
