-- Read retained, owner-scoped trade and equipment evidence. The companion
-- and keepsake indexes point to the same experience as the dated reader.
local _, ns = ...
local History, Upgrades = ns.LifeHistory, ns.Upgrades
local Format, Written = ns.UI.Format, ns.UI.JourneyText.Written
local L, Fmt = ns.L, ns.Fmt

local function ID(value)
    return ns.JourneyID(ns.Plain(value))
end

local function Label(value)
    value = ns.Plain(value)
    if type(value) ~= "string" or value == "" then return end
    local name = Written(value)
    if name ~= "" then return name end
end

local function Item(link, count)
    link = ns.Plain(link)
    if type(link) ~= "string" or link == "" then return end
    local name = Label(ns.Firsts.ItemName(link) or link)
    if not name then return end
    local variant = link:match("|Hitem:([%d:%-]+)|h")
    local itemID = variant and ID(tonumber(variant:match("^%d+")))
    -- The key includes bonus IDs, and the saved count drives the parser's
    -- loop. Only pass it bounded serialized item fields.
    local tail = variant and variant:match("^" .. string.rep("[^:]*:", 12) .. "([^:]*)")
    local key = itemID and (not tail or (tonumber(tail) or 0) <= #variant) and Upgrades.Key(link)
    return { name = name, id = itemID, count = ID(count), key = key or nil }
end

local function Side(raw, items)
    local result = {}
    raw = ns.Plain(raw)
    if type(raw) ~= "table" then return result end
    for _, value in ipairs(raw) do
        value = ns.Plain(value)
        if type(value) == "table" then
            local item = Item(value.link, value.count)
            if item then
                result[#result + 1] = item
                if item.id then items[item.id] = item.name end
            end
        end
    end
    return result
end

local Place = History.Place

local function SideWords(items, money)
    local words = {}
    for _, item in ipairs(items) do
        words[#words + 1] = item.count and item.count > 1
            and Fmt(L["%1$d × %2$s"], item.count, item.name) or item.name
    end
    if money then words[#words + 1] = Format.Money(money) end
    return Format.List(words)
end

History.RegisterKind("transfer", function(fact)
    local data = fact.data
    local given = SideWords(data.given, data.moneyGiven)
    local received = SideWords(data.received, data.moneyReceived)
    local partner = data.partner
    if given and received then
        return partner and Fmt(L["I gave %1$s to %2$s in exchange for %3$s."], given, partner, received)
            or Fmt(L["I gave %1$s and received %2$s in a trade."], given, received)
    elseif received then
        return partner and Fmt(L["I received %1$s from %2$s."], received, partner)
            or Fmt(L["I received %s in a trade."], received)
    elseif given then
        return partner and Fmt(L["I gave %1$s to %2$s."], given, partner)
            or Fmt(L["I gave away %s."], given)
    end
    return partner and Fmt(L["I completed a trade with %s."], partner) or L["I completed a trade."]
end)

History.RegisterKind("equipment", function(fact)
    local data = fact.data
    if data.transfer then return Fmt(L["I put on %s from the trade."], data.item) end
    return Fmt(L["I put on %s."], data.item)
end)

local FIRST_WORDS = {
    bag = L["My first recorded bag was %s."],
    shoulder = L["My first recorded shoulder piece was %s."],
    uncommon = L["My first recorded green item was %s."],
    rare = L["My first recorded blue item was %s."],
    epic = L["My first recorded epic item was %s."],
}

History.RegisterKind("first-item", function(fact)
    return Fmt(FIRST_WORDS[fact.data.category], fact.data.item)
end)

local function TradeFacts(owner, emit)
    local indexed = {}
    for guid, rows in pairs(ns.history.interactions or {}) do
        guid = ns.SafeGUID(guid)
        local name = guid and Label(ns.Characters.FullName(guid))
        for _, row in ipairs(rows) do
            local context = ns.Plain(row.context)
            local id = type(context) == "table" and ID(context.tradeId)
            local time = ID(row.time)
            if ns.SafeGUID(row.me) == owner and ns.Plain(row.type) == "trade" and id and time then
                local ref = ("trade:%.0f"):format(id)
                local items = {}
                local given, received = Side(context.given, items), Side(context.received, items)
                local data = { given = given, received = received, partner = name,
                    moneyGiven = ID(context.moneyGiven), moneyReceived = ID(context.moneyReceived) }
                local fact = { id = ref, owner = owner, source = ref, kind = "transfer", experience = ref,
                    title = name and Fmt(L["A trade with %s"], name) or L["A trade"], scene = "trade",
                    at = time, sequence = 0, people = name and { [guid] = name } or nil,
                    places = Place(row.mapID), items = items, data = data }
                emit(fact)
                local prior = indexed[id]
                if prior == nil then
                    indexed[id] = { row = row, guid = guid, fact = fact }
                elseif prior and prior.row ~= row then
                    indexed[id] = false
                end
            end
        end
    end
    return indexed
end

local function ReceivedCopy(trade, key)
    local count = 0
    for _, item in ipairs(trade.fact.data.received) do
        if item.key == key then
            -- Capture could match one of these designs, but an absent
            -- count cannot establish a unique copy in a legacy row.
            if not item.count then return false end
            count = count + item.count
        end
    end
    return count == 1
end

local function TransferLink(record, item, time, trades)
    local trade = trades[ID(record.tradeId)]
    local copy = ns.Plain(record.itemGUID)
    if ns.Plain(record.from) ~= "trade" or not (trade and trade.guid and trade.guid == ns.SafeGUID(record.guid))
        or type(copy) ~= "string" or not copy:match("^Item%-.+")
        or not (item.key and trade.fact.at <= time and ReceivedCopy(trade, item.key)) then return end
    local found = ID(record.found)
    if found and found > time then return end
    return trade.fact, copy
end

local function Recorded(raw)
    -- The prototype reads observations. Historical card edits stay in the
    -- original readers until authored facts can be represented separately.
    return not (ns.Plain(raw.custom) or ns.Plain(raw.customOf) or ns.Plain(raw.inserted))
end

local function EquipmentFacts(owner, journey, trades, emit)
    local entries, claims = {}, {}
    for _, record in ipairs(Upgrades.List(journey)) do
        local id, time = ID(record.diaryRecordID), ID(record.t)
        local item = Item(record.link)
        if id and time and item and Recorded(record) then
            local transfer, copy = TransferLink(record, item, time, trades)
            local key = transfer and transfer.id .. "/" .. item.key
            if key then
                if claims[key] == nil then
                    claims[key] = record
                elseif claims[key] ~= record then
                    claims[key] = false
                end
            end
            entries[#entries + 1] = { record = record, id = id, time = time, item = item, transfer = transfer, copy = copy, key = key }
        end
    end
    for _, entry in ipairs(entries) do
        local record, item = entry.record, entry.item
        local transfer = entry.key and claims[entry.key] == record and entry.transfer
        local ref = ("equipment:%.0f"):format(entry.id)
        local items = item.id and { [item.id] = item.name } or nil
        emit({ id = ref, owner = owner, source = ref, kind = "equipment",
            experience = transfer and transfer.id or ref, title = transfer and transfer.title or item.name,
            scene = "equipment", at = entry.time, sequence = entry.id, places = Place(record.mapID),
            items = items, data = { item = item.name, transfer = transfer and transfer.id or nil,
                copy = transfer and entry.copy or nil } })
    end
end

local function FirstFacts(owner, journey, emit)
    for category, record in pairs(journey and journey.firsts or {}) do
        if FIRST_WORDS[category] and type(record) == "table" and Recorded(record) then
            local id, time = ID(record.diaryRecordID), ID(record.t)
            local item = Item(record.link)
            if id and time and item then
                local ref = ("first-item:%.0f"):format(id)
                emit({ id = ref, owner = owner, source = ref, kind = "first-item",
                    experience = ref, title = item.name, scene = "first-item",
                    at = time, sequence = id, places = Place(record.mapID),
                    items = item.id and { [item.id] = item.name } or nil,
                    data = { category = category, item = item.name } })
            end
        end
    end
end

History.RegisterSource(function(owner, emit)
    local trades = TradeFacts(owner, emit)
    local journey = ns.Journey.For(owner)
    EquipmentFacts(owner, journey, trades, emit)
    FirstFacts(owner, journey, emit)
end)
