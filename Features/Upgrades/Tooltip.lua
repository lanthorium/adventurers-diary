-- A short history for the physical item the player is pointing at, or
-- a labelled earlier entry about an item of that design.
local _, ns = ...
local Upgrades, Journey = ns.Upgrades, ns.Journey
local L, Fmt = ns.L, ns.Fmt
local Format = ns.UI.Format
local Text = ns.UI.JourneyText

local function Slot(value, minimum)
    value = ns.Plain(value)
    if type(value) == "number" and value >= minimum and value % 1 == 0 then return value end
end

local function ItemGUID(value)
    value = ns.Plain(value)
    if type(value) == "string" and value:match("^Item%-") then return value end
end

local function ItemRead(method, arg)
    if not method then return end
    local ok, value = pcall(method, arg)
    if ok then return ns.Plain(value) end
end

local function OwnedLocation(info)
    local args = ns.Plain(info.getterArgs)
    if type(args) ~= "table" then return end
    local getter = ns.Plain(info.getterName)
    if getter == "GetInventoryItem" and ns.Plain(args[1]) == "player" and ItemLocation.CreateFromEquipmentSlot then
        local slot = Slot(args[2], 1)
        if slot then return ItemLocation:CreateFromEquipmentSlot(slot) end
    elseif getter == "GetBagItem" and ItemLocation.CreateFromBagAndSlot then
        local bag, slot = Slot(args[1], -3), Slot(args[2], 1)
        if bag and slot then return ItemLocation:CreateFromBagAndSlot(bag, slot), bag, slot end
    end
end

-- The getter identifies an owned slot. The current copy there must agree
-- with the tooltip data before its GUID may name a diary record.
local function TooltipItem(info, data)
    if not (ItemLocation and C_Item and C_Item.GetItemGUID) or ns.IsSecret(data.guid) then return end
    local location, bag, slot = OwnedLocation(info)
    if not location then return end
    local guid = ItemGUID(ItemRead(C_Item.GetItemGUID, location))
    local shownGUID = ItemGUID(data.guid)
    if not guid or (data.guid ~= nil and shownGUID ~= guid) then return end

    local link = ItemRead(C_Item.GetItemLink, location)
    local key, id = Upgrades.Key(link)
    id = id or ItemRead(C_Item.GetItemID, location)
    local shownKey, shownLinkID = Upgrades.Key(ns.Plain(data.hyperlink))
    local shownID = ns.Plain(data.id)
    if (key and shownKey and key ~= shownKey)
        or (id and shownLinkID and id ~= shownLinkID)
        or (id and shownID ~= nil and id ~= shownID) then return end
    if shownGUID == guid or (key and key == shownKey) or (id and (id == shownID or id == shownLinkID)) then
        return guid, key, id, bag, slot, link
    end
end

local function Recorded(rec)
    return rec and not (rec.custom or rec.customOf or rec.inserted) and type(rec.t) == "number" and rec.t > 0
end

local function Equipment(j, guid)
    local linked
    for _, rec in ipairs(Upgrades.List(j)) do
        if rec.itemGUID == guid then
            if Recorded(rec) then return rec, rec, rec.soloOrigin and rec.found end
            -- Authored or hidden equipment must not reappear via a
            -- matching first-wear record supplied by another feature.
            return nil, nil, nil, true
        end
        if rec.confirmedCopy == guid then linked = rec end
    end
    if linked and not Recorded(linked) then return nil, nil, nil, true end
    for _, cand in ipairs(j.fitting or {}) do
        if cand.itemGUID == guid or cand.arrivalGUID == guid then
            if not Recorded(cand) then return nil, nil, nil, true end
            return cand, Recorded(cand.on) and cand.on or nil, cand.arrivalGUID == guid and cand.t
        end
    end
    if linked then return linked, linked, linked.soloOrigin and linked.found end
end

local function Name(value)
    return type(value) == "string" and value ~= "" and value or nil
end

local function PlacePhrase(mapID, zone, subZone, subZoneRole)
    zone, subZone = Name(zone), Name(subZone)
    if subZone and subZone ~= zone then
        return ns.ZoneIn(nil, subZone, subZoneRole), zone
    elseif zone then
        return ns.ZoneIn(mapID, zone)
    end
end

local function AtLevel(level)
    return type(level) == "number" and level > 0 and level % 1 == 0 and level or nil
end

local function Worn(wear)
    local level = AtLevel(wear.level)
    if wear.observedOnly then
        return level and Fmt(L["You wore it at level %d."], level)
            or Fmt(L["You wore it on %s."], Format.DayMonth(wear.t, ns.Now()))
    end
    return level and Fmt(L["You first wore it at level %d."], level)
        or Fmt(L["You first wore it on %s."], Format.DayMonth(wear.t, ns.Now()))
end

local function QuestReward(source, wear)
    local hasTitle = type(source.title) == "string" and source.title ~= ""
    local delay = wear and wear.t - source.time
    local firstWear = delay and delay >= 0 and wear
    if source.inferred then
        local origin = hasTitle and Upgrades.ProvenanceLine(source) or L["Likely a quest reward."]
        return origin, firstWear and Worn(firstWear) or nil
    end
    if hasTitle and firstWear and delay <= 60 then
        return Fmt(L["You took it as your reward for “%s” and put it straight on."], source.title)
    end
    local origin = hasTitle and Fmt(L["You took it as your reward for “%s”."], source.title)
        or L["You received it as a quest reward."]
    return origin, firstWear and Worn(firstWear) or nil
end

local function TradeSource(j, item)
    if not (item and item.from == "trade") then return end
    local story = Upgrades.TradeStory(j, item)
    local row = story and story.trade
    if not (row and row.context and type(row.time) == "number" and row.time > 0) then return end
    if item.tradeId then
        if row.context.tradeId ~= item.tradeId then return end
    elseif row.time ~= item.found then
        return
    end
    local name = ns.Characters.FullName(item.guid)
    if name then return name, row.time end
end

local function Workmanship(j, guid)
    local work = ns.Workmanship
    if not work then return end
    local craft, latest = work.CraftedCopy(j, guid), work.Copy(j, guid)
    return Recorded(craft) and craft or nil,
        Recorded(latest) and latest.kind == "enchant" and latest or nil
end

-- C_Item.GetItemInfo gives binding as its fourteenth result. Only a
-- bound-on-pickup reward may be inferred from a one-time quest receipt.
local BIND_ON_PICKUP = 1
local function BindType(id)
    return (select(14, C_Item.GetItemInfo(id)))
end

local function RoutePlace(j, at)
    local seg, mapID = Journey.At(j, at)
    if not seg then return end
    if seg.kind == "dungeon" and seg.name and seg.name ~= "" then
        return ns.DungeonIn(seg.instanceID, seg.name)
    end
    if seg.kind == "stop" or seg.kind == "road" then
        return PlacePhrase(mapID, ns.MapName(mapID), seg.subZone, "at")
    end
end

local function LootPlace(j, source)
    local instance = Name(source.instanceName)
    if instance then return ns.DungeonIn(source.instanceID, instance) end

    local zone = Name(source.zone) or ns.MapName(source.mapID)
    local place, parent = PlacePhrase(source.mapID, zone, source.subZone)
    if not place then place, parent = RoutePlace(j, source.time) end
    return parent and Fmt(L["%1$s, %2$s"], place, parent) or place
end

local function PurchaseWords(source)
    local price = source.price
    local paid = type(price) == "number" and price > 0 and price < math.huge and Format.Money(price) or nil
    if source.kind == "auction" then
        return paid and Fmt(L["You bought it at auction for %s."], paid) or L["You bought it at auction."]
    end
    local seller = Name(source.title)
    if seller and paid then return Fmt(L["You bought it from %1$s for %2$s."], seller, paid) end
    if seller then return Fmt(L["You bought it from %s."], seller) end
    if paid then return Fmt(L["You bought it for %s."], paid) end
    return L["You bought it from a vendor."]
end

local function ReceiptWords(j, source, wear)
    if not (source and type(source.time) == "number" and source.time > 0) then return end
    if source.kind == "quest" then return QuestReward(source, wear) end

    local line
    if source.kind == "vendor" or source.kind == "auction" then
        line = PurchaseWords(source)
    elseif source.kind == "loot" then
        local creature = Name(source.boss) or Name(source.name)
        if source.won and Name(source.boss) then
            line = Fmt(L["You won it after %s fell."], source.boss)
        elseif creature and not source.won then
            line = Fmt(L["You looted it from %s."], creature)
        else
            local place = LootPlace(j, source)
            if place then
                line = Fmt(source.won and L["You won it %s.##zone"] or L["You looted it %s.##zone"], place)
            else
                line = source.won and L["You won it in a loot roll."] or L["You looted it."]
            end
        end
    end
    if line then return line, wear and wear.t >= source.time and Worn(wear) or nil end
end

function Upgrades.BossWords(boss)
    if not (Recorded(boss) and Name(boss.name)) then return end
    local instance = Name(boss.instanceName)
    if instance then
        return Fmt(L["You were wearing it when you defeated %1$s %2$s.##zone"],
            boss.name, ns.DungeonIn(boss.instanceID, instance))
    end
    return Fmt(L["You were wearing it when you defeated %s."], boss.name)
end

local function WithBoss(boss, first, second, earlier)
    if not first then return boss end
    return first, boss or second, earlier
end

local function EarlierWords(j, key)
    if not key then return end
    local rec = Upgrades.LegacyDiaryEntry(j, key)
    if not rec then return end

    local now = ns.Now()
    local wearPlace = RoutePlace(j, rec.t) or PlacePhrase(rec.mapID, rec.zone, rec.subZone)
    if not wearPlace and rec.mapID then
        local name = ns.MapName(rec.mapID)
        if name then wearPlace = ns.ZoneIn(rec.mapID, name) end
    end
    local day = Format.DayMonth(rec.t, now)
    local wear = wearPlace and Fmt(L["You first wore it %1$s on %2$s.##zone"], wearPlace, day)
        or Fmt(L["You first wore it on %s."], day)

    local trader, tradedAt = TradeSource(j, rec)
    if trader and tradedAt <= rec.t then return Fmt(L["%s traded it to you."], trader), wear, true end

    local source = Upgrades.Provenance(j, rec)
    if not source then return wear, nil, true end
    if source.kind == "quest" then
        local origin = Upgrades.ProvenanceLine(source)
            or (source.inferred and L["Likely a quest reward."] or L["You received it as a quest reward."])
        return origin, wear, true
    end
    if source.boss then return Upgrades.ProvenanceLine(source), wear, true end

    local originPlace = source.kind == "dungeon" and ns.DungeonIn(source.instanceID, source.title)
        or RoutePlace(j, source.time)
    if originPlace then
        local days = math.floor((ns.DayStart(rec.t) - ns.DayStart(source.time)) / ns.DAY + 0.5)
        if wearPlace and originPlace ~= wearPlace and source.time < rec.t then
            if days == 0 then
                return Fmt(L["You picked it up %1$s and first equipped it %2$s later that day.##zone"],
                    originPlace, wearPlace), nil, true
            end
            local count = days == 1 and L["one"] or Text.WORDS[days] or tostring(days)
            local delay = ns.Plural(days, L["%s day|%s days##plural"], count)
            return Fmt(L["You picked it up %1$s and first equipped it %2$s %3$s later.##zone"],
                originPlace, wearPlace, delay), nil, true
        end
        if originPlace ~= wearPlace or days > 0 then
            return Fmt(L["You picked it up %1$s on %2$s.##zone"],
                originPlace, Format.DayMonth(source.time, now)), wear, true
        end
    end
    return wear, nil, true
end

local SUPPLY_WORDS = {
    craft = { L["You made %1$s %2$s.##zone"], L["You made %1$s on %2$s."] },
    fish = { L["You caught %1$s %2$s.##zone"], L["You caught %1$s on %2$s."] },
    gather = { L["You gathered %1$s %2$s.##zone"], L["You gathered %1$s on %2$s."] },
    loot = { L["You looted %1$s %2$s.##zone"], L["You looted %1$s on %2$s."] },
}

local supplyIndex
local function SupplyIndex(j)
    local owner = ns.ownGUID
    if supplyIndex and supplyIndex.journey == j and supplyIndex.owner == owner
        and supplyIndex.routeVersion == Journey.version and supplyIndex.dataVersion == ns.dataVersion then
        return supplyIndex.items
    end

    -- Index what the character obtained, regardless of which copies still exist.
    -- This is a read of the diary, so it remains valid after stacks are mixed.
    local items, now = {}, ns.Now()
    local function Offer(kind, rec, at, id, link)
        local _, linkedID = Upgrades.Key(link)
        if id and linkedID and id ~= linkedID then return end
        id = id or linkedID
        if not (ns.JourneyID(id) and type(at) == "number" and at > 0 and at <= now) then return end
        local prior = items[id]
        if not prior or at > prior.at
            or (at == prior.at and kind == "visit" and prior.kind == kind and rec.id > prior.record.id) then
            items[id] = { kind = kind, record = rec, at = at, link = link }
        end
    end

    for _, rec in ipairs(ns.Workmanship.List(j)) do
        if Recorded(rec) and (rec.kind == "craft" or rec.kind == "fish") then
            Offer(rec.kind, rec, rec.endedAt or rec.t, rec.itemID, rec.link)
        end
    end
    for _, rec in ipairs(ns.Gathering.List(j)) do
        if Recorded(rec) and (rec.outcome == "gathered" or rec.skill == "loot") then
            for _, item in ipairs(rec.yield or {}) do
                Offer(rec.skill == "loot" and "loot" or "gather", rec, rec.gatheredAt or rec.t, item.itemID, item.link)
            end
        end
    end
    for _, rec in ipairs(Journey.List(j, "questEpisodes")) do
        if Recorded(rec) and rec.state == "turnedIn" then
            for _, item in ipairs(rec.itemRewards or {}) do Offer("quest", rec, rec.t, nil, item.link) end
        end
    end
    for _, visit in ipairs(ns.Instances.All()) do
        if visit.me == owner and not (visit.custom or visit.customOf or visit.inserted) then
            for _, item in ipairs(visit.loot or {}) do
                if item.guid == owner then Offer("visit", visit, item.time, item.itemID, item.item) end
            end
        end
    end
    supplyIndex = { journey = j, owner = owner, routeVersion = Journey.version, dataVersion = ns.dataVersion, items = items }
    return items
end

local function SupplyWords(j, id, link)
    if not id or ItemRead(C_Item.IsEquippableItem, id) ~= false then return end
    local memory = SupplyIndex(j)[id]
    if not memory then return end
    local name = Name(Upgrades.ItemName(link)) or Name(ItemRead(C_Item.GetItemNameByID, id))
        or Name(Upgrades.ItemName(memory.link))
    if not name then return end

    local rec, kind = memory.record, memory.kind
    local day = Format.DayMonth(memory.at, ns.Now())
    if kind == "quest" then
        local title = Name(rec.title)
        return title and Fmt(L["You received %1$s for “%2$s”."], name, title)
            or Fmt(L["You received %1$s as a quest reward on %2$s."], name, day)
    end
    local place
    if kind == "visit" then
        place = Name(rec.name) and ns.DungeonIn(rec.instanceID, rec.name)
        kind = "loot"
    else
        place = PlacePhrase(rec.mapID, Name(rec.zone) or ns.MapName(rec.mapID), rec.subZone)
    end
    local words = SUPPLY_WORDS[kind]
    return place and Fmt(words[1], name, place) or Fmt(words[2], name, day)
end

local function Words(j, guid, key, id, bag, slot, link)
    local item, wear, arrived, edited = Equipment(j, guid)
    if edited then return end

    local history = j.gearStories and j.gearStories[guid]
    local boss = Upgrades.BossWords(history and history.boss)
    local craft, enchant = Workmanship(j, guid)
    if not wear and craft and Recorded(craft.wear) then wear = craft.wear end
    if not wear and history and Recorded(history.wear) then wear = history.wear end

    local origin = history and history.origin or Upgrades.InventoryOrigin(guid, key, bag, slot)
    local first, second = ReceiptWords(j, origin, wear)
    if first then return WithBoss(boss, first, second) end

    if not (item or craft or enchant or wear) and key and id and Upgrades.LegacyQuestCopy
        and C_Item.GetItemInfo and ItemRead(BindType, id) == BIND_ON_PICKUP then
        local reward, source = Upgrades.LegacyQuestCopy(j, key, id)
        if reward then return WithBoss(boss, QuestReward(source, reward)) end
    end

    local line, at
    if item and (item.confirmedCopy or (item.itemGUID and item.tradeId)) then
        local trader
        trader, at = TradeSource(j, item)
        if trader then line = Fmt(L["%s traded you this."], trader) end
    end
    if not line and wear and item and Upgrades.Provenance then
        local source = Upgrades.Provenance(j, item)
        if source and source.kind == "quest" and (not source.inferred or not (craft or enchant)) then
            return WithBoss(boss, QuestReward(source, wear))
        end
        if source and not source.inferred then line, at = Upgrades.ProvenanceLine(source), source.time end
    end
    if not line and craft then
        local where = PlacePhrase(craft.mapID, craft.zone, craft.subZone)
        line, at = where and Fmt(L["You made it %s.##zone"], where) or L["You made it."], craft.t
    elseif not line and type(arrived) == "number" and arrived > 0 then
        line, at = Fmt(L["You had it by %s."], Format.DayMonth(arrived, ns.Now())), arrived
    end

    if wear and (not at or wear.t >= at) then
        if line then return WithBoss(boss, line, Worn(wear)) end
        line, at = Worn(wear), wear.t
    end
    if enchant and (not at or enchant.t >= at) then
        if line then return WithBoss(boss, line, L["You enchanted it."]) end
        line = L["You enchanted it."]
    end
    if line then return WithBoss(boss, line) end
    if not item then
        local previous, secondLine, earlier = EarlierWords(j, key)
        if previous then return WithBoss(boss, previous, secondLine, earlier) end
        local supply = not boss and bag and SupplyWords(j, id, link)
        if supply then return supply, nil, true end
    end
    return boss
end

-- The tooltip may rebuild as new data arrives. Keep the native object
-- untouched apart from the lines this post-call appends.
local lastBuild, lastInfo, lastData, lastLines
local function OnItemTooltip(tooltip, data)
    if not (tooltip == GameTooltip and tooltip and tooltip.GetProcessingTooltipInfo and ns.db
        and ns.ownGUID) or type(ns.Plain(data)) ~= "table" then return end
    local info = ns.Plain(tooltip:GetProcessingTooltipInfo())
    if type(info) ~= "table" or ns.IsSecret(info.append) or info.append then return end
    -- Blizzard creates a new list even for a rebuild that reuses info/data.
    local build = ns.Plain(tooltip.infoList)
    if type(build) == "table" then
        if build == lastBuild then return end
    else
        build = nil
        if lastInfo == info and lastData == data and tooltip:NumLines() >= lastLines then return end
    end

    local j = Journey.Mine()
    if not j or j.test then return end
    local guid, key, id, bag, slot, link = TooltipItem(info, data)
    if not guid then return end
    local first, second, earlier = Words(j, guid, key, id, bag, slot, link)
    if not first then return end
    tooltip:AddLine(" ")
    tooltip:AddLine(earlier and L["Earlier diary entry"] or L["Item story"], 1, 0.82, 0.45, true)
    tooltip:AddLine(first, 0.88, 0.85, 0.77, true)
    if second then tooltip:AddLine(second, 0.88, 0.85, 0.77, true) end
    lastBuild, lastInfo, lastData, lastLines = build, info, data, tooltip:NumLines()
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall
    and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item ~= nil then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnItemTooltip)
end
