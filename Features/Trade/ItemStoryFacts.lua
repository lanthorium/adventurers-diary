-- Item stories use observed copies. A link identifies a design and variant,
-- so a receipt alone cannot establish what happened to the outgoing copy.
local _, ns = ...
local Trade = ns.Trade
local Facts = {}
Trade.ItemStoryFacts = Facts

local kinds = { craft = true, quest = true, vendor = true, loot = true, wear = true, victory = true }
local MAX_FACTS = 4

function Facts.Read(method, ...)
    if type(method) ~= "function" then return nil, true end
    local ok, value = pcall(method, ...)
    if ok then return ns.Plain(value), ns.IsSecret(value) end
    return nil, true
end
local Read = Facts.Read

local function Single(id)
    return id and C_Item and Read(C_Item.GetItemMaxStackSizeByID, id) == 1
end

function Facts.Legs(items)
    local Upgrades = ns.Upgrades
    local byID, bySlot = {}, {}
    for _, leg in ipairs(items or {}) do
        local _, id = Upgrades.Key(leg.link)
        if id then
            byID[id] = (byID[id] or 0) + 1
        end
    end
    for _, leg in ipairs(items or {}) do
        local key, id = Upgrades.Key(leg.link)
        if byID[id] == 1 and leg.count == 1 and Single(id) then
            bySlot[leg.slot] = { leg = leg, key = key, id = id }
        end
    end
    return bySlot
end

-- A duplicate item ID blocks the bag fallback even when its variant differs.
-- Partial reads leave the stock trade button's exact cursor identity usable.
function Facts.Held()
    local Upgrades = ns.Upgrades
    local bags, items, locations = C_Container, C_Item, ItemLocation
    if not (bags and items and locations and locations.CreateFromBagAndSlot
        and items.GetItemGUID and GetInventoryItemLink) then return end
    local cursor, hidden = Read(GetCursorInfo)
    if cursor == "item" or (GetCursorInfo and hidden) then return end
    local copies = {}
    local function Keep(link, create, ...)
        local key, id = Upgrades.Key(link)
        if not id then return false end
        if not Single(id) then copies[id] = false; return true end
        local location = Read(create, locations, ...)
        local guid = location and ns.JournalMemories.ItemRef(Read(items.GetItemGUID, location))
        if copies[id] ~= nil or not guid then copies[id] = false
        else copies[id] = { guid = guid, key = key } end
        return true
    end
    local lastBag = NUM_BAG_SLOTS or 4
    local function Scan(bag)
        local size = Read(bags.GetContainerNumSlots, bag)
        if type(size) ~= "number" or (bag == 0 and size == 0) then return end
        for slot = 1, size do
            local item, unreadable = Read(bags.GetContainerItemInfo, bag, slot)
            if unreadable or (item and not Keep(ns.Plain(item.hyperlink), locations.CreateFromBagAndSlot, bag, slot)) then
                return
            end
        end
        return true
    end
    for bag = 0, lastBag do if not Scan(bag) then return end end
    local extra = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
    if extra and extra > lastBag and not Scan(extra) then return end
    for slot = 1, 19 do
        local link, unreadable = Read(GetInventoryItemLink, "player", slot)
        if unreadable or (link and not Keep(link, locations.CreateFromEquipmentSlot, slot)) then return end
    end
    return copies
end

local function Positive(value)
    return type(value) == "number" and value > 0 and value % 1 == 0 and value < 2147483648 and value or nil
end

local function Fact(kind, at, mapID, questID, before)
    at = ns.JourneyID(at)
    if not (kinds[kind] and at and at <= before) then return end
    return { kind = kind, time = at, mapID = Positive(mapID), questID = kind == "quest" and Positive(questID) or nil }
end

function Facts.Encode(list)
    local words = {}
    for i, fact in ipairs(list) do
        words[i] = ("%s,%d,%d,%d"):format(fact.kind, fact.time, fact.mapID or 0, fact.questID or 0)
    end
    return #words > 0 and table.concat(words, ";") or nil
end

function Facts.Decode(payload, before)
    local list, seen = {}, {}
    for part in (payload .. ";"):gmatch("(.-);") do
        local kind, at, map, quest = part:match("^(%l+),(%d+),(%d+),(%d+)$")
        local fact = Fact(kind, tonumber(at), tonumber(map), tonumber(quest), before)
        if not fact or seen[kind] or #list == MAX_FACTS then return end
        list[#list + 1], seen[kind] = fact, true
    end
    table.sort(list, function(a, b)
        if a.time == b.time then return a.kind < b.kind end
        return a.time < b.time
    end)
    return #list > 0 and list or nil
end

function Facts.Author(name)
    if type(name) == "string" and #name <= 95 and name:match("^[%a\128-\255][%a\128-\255 ']*$")
        and name:sub(-1) ~= " " then return name end
end

-- Only an exact received copy can carry an earlier chapter. A newer
-- handoff supersedes the older receipt even when it brought no story.
function Facts.Onward(copy, key, at)
    local owner = ns.ownGUID
    local options = { subject = { kind = "itemCopy", id = copy },
        role = "received", domain = "interactions", to = at + 1, checkpoint = false }
    local latest, leg, ambiguous
    repeat
        local query = ns.History.Query(owner, options)
        if query.status ~= "complete" and not query.cursor then return end
        for _, row in ipairs(query.rows) do
            if row.kind == "trade" and (not latest or row.at >= latest.at) then
                local context = row.record.context
                for _, item in ipairs(context and context.received or {}) do
                    if item.itemGUID == copy and item.count == 1 and ns.Upgrades.Key(item.link) == key then
                        ambiguous, latest, leg = latest and row.at == latest.at, row, item
                    end
                end
            end
        end
        options.cursor = query.cursor
    until not options.cursor
    if not (leg and not ambiguous and not latest.hidden and not latest.visible
        and type(leg.itemHistory) == "table") then return end
    local ref = ns.History.TradeLineRef(latest.record, "received", leg.slot)
    if not ref or ns.History.IsErased(owner, ref) then return end
    local chapters = {}
    for _, chapter in ipairs(leg.itemHistory) do
        if type(chapter) == "table" and chapter.onward == true and Facts.Author(chapter.author)
            and ns.JourneyID(chapter.time) and type(chapter.facts) == "table" then
            chapters[#chapters + 1] = { author = chapter.author, time = chapter.time, payload = Facts.Encode(chapter.facts) or "" }
        end
    end
    return #chapters > 0 and chapters or nil
end

local function Observed(record)
    return record and not (record.custom or record.customOf or record.inserted or record.hidden)
end

function Facts.ForCopy(guid, key, now)
    local Upgrades = ns.Upgrades
    local j = ns.Journey.For(ns.ownGUID)
    if j and j.test then return end
    local exact = j and j.gearStories and j.gearStories[guid]
    local origins = ns.InventoryOriginsSaved()
    local held = origins and origins[guid]
    local origin = exact and exact.origin or held and held.key == key and held.source
    local work = j and ns.Workmanship.CraftedCopy(j, guid)
    local list = {}
    local function Add(kind, at, mapID, quest)
        local fact = Fact(kind, at, mapID, quest, now)
        if fact then list[#list + 1] = fact end
    end
    if Observed(work) and (work.key or Upgrades.Key(work.link)) == key then
        Add("craft", work.t, work.mapID)
    elseif Observed(origin) then
        Add(origin.kind, origin.time, origin.mapID, origin.questID)
    end
    local wear = exact and exact.wear or Observed(work) and work.wear
    if not wear then
        for _, observed in ipairs(Upgrades.List(j)) do
            if observed.itemGUID == guid and (observed.key or Upgrades.Key(observed.link)) == key and Observed(observed) then
                wear = observed
                break
            end
        end
    end
    if Observed(wear) then Add("wear", wear.t, wear.mapID) end
    local boss = exact and exact.boss
    if Observed(boss) then Add("victory", boss.t) end
    return Facts.Encode(list)
end
