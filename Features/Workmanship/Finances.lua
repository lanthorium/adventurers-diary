-- Auction mail supplies amounts. The character's work supplies item matches,
-- which identify a profession without tracing the copies bought or sold.
local _, ns = ...
local Auction, Journey, Work = ns.AuctionSales, ns.Journey, ns.Workmanship
local Text, Money = ns.UI.JourneyText, ns.UI.Format.Money
local L, Fmt = ns.L, ns.Fmt
local indexes = setmetatable({}, { __mode = "k" })

local function Observed(record)
    return not (record.custom or record.customOf or record.inserted or record.hidden)
end

local function MatchItem(index, key, match)
    local old = index[key]
    if old == nil then
        index[key] = match
    elseif old and (old.skill ~= match.skill or old.id ~= match.id) then
        index[key] = false
    end
end

local function Output(index, skill, profession, id, name, source)
    if not ns.JourneyID(id) then return end
    local match = { skill = skill, profession = profession, id = id, source = source }
    MatchItem(index.outputs, id, match)
    if type(name) == "string" and name ~= "" then MatchItem(index.names, name, match) end
end

local function ItemMatches(j)
    local index = indexes[j]
    if index and index.version == Journey.version then return index end
    index = { version = Journey.version, outputs = {}, names = {}, reagents = {} }
    indexes[j] = index

    for _, work in ipairs(Work.List(j)) do
        if Observed(work) then
            if work.kind == "craft" and ns.JourneyID(work.skillLine) and work.profession then
                Output(index, work.skillLine, work.profession, work.itemID, work.name,
                    { record = work, fields = { "kind", "itemID", "name", "skillLine", "profession" } })
                local source = { record = work, fields = { "kind", "recipeID", "skillLine", "profession", "reagentIDs" } }
                for _, id in ipairs(work.reagentIDs or {}) do
                    MatchItem(index.reagents, id,
                        { skill = work.skillLine, profession = work.profession, id = id, source = source })
                end
            elseif work.kind == "fish" then
                Output(index, 356, L["Fishing"], work.itemID, work.name,
                    { record = work, fields = { "kind", "itemID", "name" } })
            end
        end
    end
    local skills = {
        mining = { 186, L["Mining"] }, herbalism = { 182, L["Herbalism"] }, skinning = { 393, L["Skinning"] },
    }
    for _, work in ipairs(ns.Gathering.List(j)) do
        local skill = skills[work.skill]
        if skill and Observed(work) and work.outcome == "gathered" then
            for _, item in ipairs(work.yield or {}) do
                Output(index, skill[1], skill[2], item.itemID, item.name, { record = work, fields = { "skill", "outcome", "yield" } })
            end
        end
    end
    return index
end

local function Row()
    return { copper = 0, at = 0, sources = {}, seen = {} }
end

local function Add(row, rec, amount, source, basis)
    row.copper = row.copper + amount
    row.at = math.max(row.at, rec.t)
    row.sources[#row.sources + 1] = source
    if not row.seen[basis] then
        row.seen[basis] = true
        row.sources[#row.sources + 1] = basis
    end
end

local function AddReceipt(totals, rec, match, payment)
    local amount = ns.JourneyID(rec[payment])
    if not (match and amount and Observed(rec)) then return end
    local group = totals[match.skill]
    if not group then
        group = { profession = match.profession, skill = match.skill, summary = Row(), earned = 0, spent = 0,
            payouts = {}, purchases = {} }
        totals[match.skill] = group
    end
    local payout = payment == "payout"
    local items = payout and group.payouts or group.purchases
    local item = items[match.id]
    if not item then
        item = Row()
        item.name, item.id = rec.item, match.id
        items[match.id] = item
    end
    local direction = payout and "earned" or "spent"
    group[direction] = group[direction] + amount
    local fields = { "t", "item", payment }
    if not payout then fields[#fields + 1] = rec.invoiceItemID and "invoiceItemID" or "itemID" end
    local source = { record = rec, fields = fields }
    Add(item, rec, amount, source, match.source)
    Add(group.summary, rec, amount, source, match.source)
end

local function Sorted(map, field, tie)
    local rows = {}
    for _, row in pairs(map) do rows[#rows + 1] = row end
    table.sort(rows, function(a, b)
        if a[field] ~= b[field] then return a[field] < b[field] end
        return a[tie] < b[tie]
    end)
    return rows
end

local function Detail(lines, key, words, row, form)
    lines[#lines + 1] = { key = key, text = words, claims = {
        Text.Narrative.Claim("profession.auction", form, row.at, words, row.sources),
    } }
end

Text.RegisterLines("profession-finances", { at = 86, onlyInDetails = true, lines = function(entry, _, _, _, passage)
    entry = passage or entry
    local sales, purchases = entry[Auction.list] or {}, entry[Auction.purchases] or {}
    if not (sales[1] or purchases[1]) then return end
    local j = Journey.For(entry.me or ns.ownGUID)
    if not j then return end
    local index, totals = ItemMatches(j), {}
    for _, rec in ipairs(sales) do
        -- A seller invoice gives a name and a payable amount, with no item link.
        local match = index.names[rec.item]
        if match and index.outputs[match.id] then AddReceipt(totals, rec, match, "payout") end
    end
    for _, rec in ipairs(purchases) do
        local match = index.reagents[rec.invoiceItemID or rec.itemID]
        AddReceipt(totals, rec, match, "gross")
    end
    if not next(totals) then return end

    local lines = { { key = "basis", text = L["Auction mail matched by item to my recorded profession activity."] } }
    for _, group in ipairs(Sorted(totals, "profession", "skill")) do
        local profession, words = Text.Written(group.profession)
        if group.earned > 0 and group.spent > 0 then
            words = Fmt(L["%1$s — auction income %2$s, spending %3$s"], profession, Money(group.earned), Money(group.spent))
        elseif group.earned > 0 then
            words = Fmt(L["%1$s — auction income %2$s"], profession, Money(group.earned))
        else
            words = Fmt(L["%1$s — auction spending %2$s"], profession, Money(group.spent))
        end
        Detail(lines, group.skill, words, group.summary, "matched-auction-totals")
        for _, item in ipairs(Sorted(group.payouts, "name", "id")) do
            Detail(lines, "payout:" .. item.id, Fmt(L["%1$s — auction payout %2$s"], Text.Written(item.name), Money(item.copper)),
                item, "matched-auction-payout")
        end
        for _, item in ipairs(Sorted(group.purchases, "name", "id")) do
            Detail(lines, "cost:" .. item.id, Fmt(L["%1$s — auction cost %2$s"], Text.Written(item.name), Money(item.copper)),
                item, "matched-auction-cost")
        end
    end
    return lines
end })
