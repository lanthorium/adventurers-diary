local _, ns = ...
local History, L, Fmt = ns.CreatureHistory, ns.L, ns.Fmt
local Format, Text = ns.UI.Format, ns.UI.JourneyText

local function Quantities(receipts, owner, checkpoint)
    local items = {}
    for _, receipt in ipairs(receipts or {}) do
        if checkpoint then checkpoint() end
        local link, count = receipt.link, receipt.count
        local id = type(link) == "string" and tonumber(link:match("|Hitem:(%d+)"))
        if id and (not owner or receipt.recipient == owner) and type(count) == "number" and count > 0 then
            local item = items[id] or { link = link, count = 0 }
            item.count = item.count + count
            item.quest = item.quest or receipt.quest == true
            items[id] = item
        end
    end
    return items
end

local function AddQuantities(total, items)
    for id, item in pairs(items) do
        local summary = total[id] or { count = 0, corpses = 0 }
        summary.count = summary.count + item.count
        summary.corpses = summary.corpses + 1
        total[id] = summary
    end
end

local function Recorded(row, owner)
    return row.me == owner and ns.NpcID(row.source) and not (row.hidden or row.custom or row.customOf or row.inserted)
end

local function SharedFinds(shared, row, ownItems, checkpoint)
    for _, receipt in ipairs(row.lootReceipts or {}) do
        if checkpoint then checkpoint() end
        local link, recipient = receipt.link, ns.SafeGUID(receipt.recipient)
        local id = type(link) == "string" and tonumber(link:match("|Hitem:(%d+)"))
        local mine = ownItems[id]
        if mine and mine.link == link and recipient and recipient ~= row.me and type(receipt.count) == "number" and receipt.count > 0
            and ((mine.quest and receipt.quest == true) or (ns.Timeline.Quality(link) or 0) >= 3) then
            local name, item = ns.Characters.FullName(recipient), History.LootName(link)
            if name and item then
                local key = "shared-loot:" .. id .. ":" .. recipient .. ":" .. item
                local find = shared[key] or { key = key, name = name, item = Text.Written(item), corpses = {} }
                find.corpses[row.source] = true
                shared[key] = find
            end
        end
    end
end

-- Item postings already index the native loot list. The personal samples are
-- the same dated, detached receipts for both the creature’s share and its denominator.
local sourceCache = {}
ns.RegisterStore("creature loot source shares", function() sourceCache = {} end)

local function SourceTotals(owner, itemID, checkpoint)
    local revision = ns.HistoryRevisions.MemoryRevision(owner)
    local cache = sourceCache[owner]
    if not cache or cache.revision ~= revision then
        cache = { revision = revision, totals = {} }
        sourceCache[owner] = cache
    end
    local total = cache.totals[itemID]
    if total then return total, true end
    local rows, complete = ns.History.RetainedSubject(owner, { kind = "item", id = itemID },
        { domains = { creatures = true }, checkpoint = checkpoint })
    if not complete then return nil, false end
    local seen = {}
    total = { count = 0, byCreature = {} }
    for _, entry in ipairs(rows) do
        if checkpoint then checkpoint() end
        local row = entry.record
        if Recorded(row, owner) and type(row.personalLootSample) == "table" and not seen[row.source] then
            seen[row.source] = true
            local item = Quantities(row.personalLootSample, nil, checkpoint)[itemID]
            if item then
                local creature = ns.NpcID(row.source)
                total.byCreature[creature] = (total.byCreature[creature] or 0) + item.count
                total.count = total.count + item.count
                total.quest = total.quest or item.quest
            end
        end
    end
    cache.totals[itemID] = total
    return total, true
end

local RUN_GAP, RUN_SPAN = 120, 600

function History.TimedLootCheck(journey, row, items)
    local at = type(row.personalLootAt) == "number" and row.personalLootAt > 0 and row.personalLootAt
    if not at then return end
    local place = row.zone or (row.mapID and ns.MapName(row.mapID))
    local stop = row.mapID and ns.Journey.At(journey, at)
    if stop and (stop.kind ~= "stop" or stop.mapID ~= row.mapID) then stop = nil end
    return { at = at, items = items, day = ns.DayStart(at), place = row.mapID or (place ~= "" and place),
        subZone = row.subZone, stop = stop and (stop.diaryRecordID or stop.from) }, place
end

local function SameRun(before, loot, started)
    if not before or not loot.place or before.place ~= loot.place then return false end
    if before.stop or loot.stop then return before.stop ~= nil and before.stop == loot.stop end
    return before.subZone == loot.subZone and before.day == loot.day
        and loot.at - before.at <= RUN_GAP and loot.at - started <= RUN_SPAN
end

function History.LootRuns(timed, itemID, checkpoint)
    local successes, misses, bestSuccess, bestMiss = 0, 0, 0, 0
    local started
    for i, loot in ipairs(timed) do
        if checkpoint then checkpoint() end
        local before, after = timed[i - 1], timed[i + 1]
        if not SameRun(before, loot, started) then started, successes, misses = loot.at, 0, 0 end
        if (before and before.at == loot.at) or (after and after.at == loot.at) then
            started, successes, misses = loot.at, 0, 0
        elseif loot.items[itemID] then
            successes, misses = successes + 1, 0
            bestSuccess = math.max(bestSuccess, successes)
        else
            misses, successes = misses + 1, 0
            bestMiss = math.max(bestMiss, misses)
        end
    end
    return bestSuccess, bestMiss
end

local function Section(sections, key, title, detail)
    local section = { key = key, title = title, detail = detail, rows = {} }
    sections[#sections + 1] = section
    return section.rows
end

local function Row(rows, key, title, detail)
    rows[#rows + 1] = { key = key, title = title, detail = detail }
end

local function BestSpan(zone, id, checkpoint)
    local best, duration
    for _, span in pairs(zone.spans) do
        if checkpoint then checkpoint() end
        local item, seconds = span.items[id], span.last - span.first
        if item and seconds >= 60 and (not best or item.count > best.count
            or item.count == best.count and seconds < duration) then
            best, duration = item, seconds
        end
    end
    return best, duration
end

local function Elapsed(seconds)
    local wholeMinutes, remainder = Format.Duration(seconds), seconds % 60
    if remainder == 0 then return wholeMinutes end
    return Fmt(L["%1$s %2$d sec##loot span"], wholeMinutes, remainder)
end

local function HighestYield(zones, id, checkpoint)
    local best, highest, count, tied = nil, 0, 0, false
    for _, zone in ipairs(zones) do
        if checkpoint then checkpoint() end
        local item = zone.items[id]
        if item and zone.corpses >= 5 then
            count = count + 1
            local yield = item.count / zone.corpses
            if yield > highest then best, highest, tied = zone, yield, false
            elseif yield == highest then tied = true end
        end
    end
    if count > 1 and not tied then return best end
end

function History.LootInsights(owner, id, encounters, checkpoint, chronologyComplete)
    local sections, items, timed, zones, seen = {}, {}, {}, {}, {}
    local shared = {}
    local untimed, complete, samples = false, true, 0
    local journey = ns.Journey.For(owner)

    local function Remember(itemID, item, amount)
        local known = items[itemID] or { id = itemID, link = item.link, largest = 0, sampled = 0, stacks = 0 }
        items[itemID] = known
        known.largest = math.max(known.largest, item.count)
        known.quest = known.quest or item.quest
        known.sampled = known.sampled + (amount or 0)
        if amount and amount >= 2 then known.stacks = known.stacks + 1 end
    end

    for _, row in ipairs(encounters) do
        if checkpoint then checkpoint() end
        local source = row.source
        if Recorded(row, owner) then
            local ownItems = Quantities(row.lootReceipts, owner, checkpoint)
            if next(ownItems) then SharedFinds(shared, row, ownItems, checkpoint) end
            for itemID, item in pairs(ownItems) do Remember(itemID, item) end
            if type(row.personalLootSample) == "table" and not seen[source] then
                seen[source] = true
                samples = samples + 1
                local sample = Quantities(row.personalLootSample, nil, checkpoint)
                for itemID, item in pairs(sample) do Remember(itemID, item, item.count) end
                local check, place = History.TimedLootCheck(journey, row, sample)
                if check then timed[#timed + 1] = check else untimed = true end
                place = place or row.zone or (row.mapID and ns.MapName(row.mapID))
                if type(place) == "string" and place ~= "" then
                    local key = tostring(row.mapID or place)
                    local zone = zones[key] or { key = key, name = place, corpses = 0, items = {}, spans = {} }
                    zones[key] = zone
                    zone.corpses = zone.corpses + 1
                    AddQuantities(zone.items, sample)
                    -- The span is elapsed time between exact loot openings within one
                    -- route stop. It makes no claim about time spent actively fighting.
                    if check and check.stop then
                        local stopKey, at = check.stop, check.at
                        local span = zone.spans[stopKey] or { first = at, last = at, items = {} }
                        zone.spans[stopKey] = span
                        span.first, span.last = math.min(span.first, at), math.max(span.last, at)
                        AddQuantities(span.items, sample)
                    end
                end
            end
        end
    end
    if not next(items) then return { sections = sections, complete = complete } end

    table.sort(timed, function(a, b) return a.at < b.at end)
    local first = chronologyComplete ~= false and not untimed and timed[1]
    if first and timed[2] and first.at == timed[2].at then first = nil end
    local zoneList, itemList = {}, {}
    for _, zone in pairs(zones) do zoneList[#zoneList + 1] = zone end
    for _, item in pairs(items) do itemList[#itemList + 1] = item end
    table.sort(zoneList, function(a, b) return a.key < b.key end)
    table.sort(itemList, function(a, b) return a.id < b.id end)

    local records = Section(sections, "loot-records", L["Loot records"], L["Runs use timed solo checks at one stop or a brief stretch in the same area."])
    local locations = Section(sections, "loot-zones", L["Loot by zone"], L["Confirmed solo loot by corpse location"])
    local shares = Section(sections, "loot-sources", L["Share of my creature loot"], L["Pieces received in recorded solo loots"])
    local spans = Section(sections, "loot-spans", L["Timed loot spans"], L["Elapsed time between recorded loots at one stop"])
    local line, priority, magnitude
    local function Offer(score, rank, words)
        if not priority or score > priority or score == priority and rank > magnitude then
            priority, magnitude, line = score, rank, words
        end
    end

    for _, item in ipairs(itemList) do
        if checkpoint then checkpoint() end
        local itemID, name = item.id, History.LootName(item.link)
        if name then
            name = Text.Written(name)
            local detail = { Fmt(L["Biggest confirmed haul from one corpse was %d"], item.largest) }
            if item.stacks > 0 and not item.quest then
                detail[#detail + 1] = Fmt(L["2 or more received from %1$d of %2$d solo corpses"], item.stacks, samples)
            end
            local opening = first and first.items[itemID]
            if opening then
                detail[#detail + 1] = Fmt(L["First recorded solo loot yielded %d"], opening.count)
                if opening.count >= 2 then Offer(30, opening.count,
                    Fmt(L["My first recorded solo loot held %1$d %2$s."], opening.count, Text.ItemWord(opening.count, name))) end
            end
            local quality = ns.Timeline.Quality(item.link) or 0
            if quality >= 3 and C_Item and C_Item.IsEquippableItem and ns.Plain(C_Item.IsEquippableItem(itemID)) == true then
                Offer(60, quality, Fmt(L["I looted %s from one of these."], name))
            end
            if item.largest >= 3 then Offer(20, item.largest,
                Fmt(L["I once looted %1$d %2$s from a single corpse."], item.largest, Text.ItemWord(item.largest, name))) end
            if not item.quest and item.sampled > 0 then
                local streak, dry = 0, 0
                if chronologyComplete ~= false then streak, dry = History.LootRuns(timed, itemID, checkpoint) end
                if streak >= 2 then detail[#detail + 1] = Fmt(L["Longest run with this item was %d"], streak) end
                if dry >= 2 then detail[#detail + 1] = Fmt(L["Longest dry run was %d"], dry) end
                if streak >= 4 then Offer(40, streak,
                    Fmt(L["I found %1$s on %2$d of these I checked in one stretch."], name, streak)) end
                if dry >= 5 then Offer(50, dry,
                    Fmt(L["I checked %1$d of these in one stretch without finding %2$s."], dry, name)) end

                local total, available = SourceTotals(owner, itemID, checkpoint)
                complete = complete and available
                if total and not total.quest and total.count > 0 and total.byCreature[id] == item.sampled then
                    local ratio = item.sampled / total.count
                    Row(shares, "loot-source:" .. itemID, name, Fmt(L["%1$d of %2$d pieces from these creatures (%3$s%%)"],
                        item.sampled, total.count, Format.Decimal(100 * ratio, 1)))
                    if total.count >= 20 and ratio >= 0.6 and ratio < 1 then Offer(25, ratio,
                        Fmt(L["I got %1$d of my %2$d recorded %3$s from these."],
                            item.sampled, total.count, Text.ItemWord(total.count, name))) end
                end
            end
            Row(records, "loot-record:" .. itemID, name, table.concat(detail, "\n"))
            local highest = not item.quest and HighestYield(zoneList, itemID, checkpoint)
            for _, zone in ipairs(zoneList) do
                if checkpoint then checkpoint() end
                local zoneItem = zone.items[itemID]
                if zoneItem and not item.quest then
                    local label = Fmt(L["%1$s (%2$s)"], name, zone.name)
                    local summary = Fmt(L["%1$d received from %2$d of %3$d solo corpses (%4$s per corpse)"],
                        zoneItem.count, zoneItem.corpses, zone.corpses, Format.Decimal(zoneItem.count / zone.corpses, 2))
                    if zone == highest then summary = summary .. "\n" .. L["Highest recorded yield per corpse"] end
                    Row(locations, "loot-zone:" .. zone.key .. ":" .. itemID, label, summary)
                    local span, duration = BestSpan(zone, itemID, checkpoint)
                    if span then
                        local timing = Fmt(L["%1$d received across %2$s between recorded loots"], span.count, Elapsed(duration))
                        if duration >= 600 then timing = timing .. "\n"
                            .. Fmt(L["%s per hour over this span"], Format.Decimal(span.count * 3600 / duration, 1)) end
                        Row(spans, "loot-span:" .. zone.key .. ":" .. itemID, label, timing)
                    end
                end
            end
        end
    end
    local sharedLine, sharedList = nil, {}
    for _, find in pairs(shared) do
        find.count = 0
        for _ in pairs(find.corpses) do
            if checkpoint then checkpoint() end
            find.count = find.count + 1
        end
        sharedList[#sharedList + 1] = find
    end
    table.sort(sharedList, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.key < b.key
    end)
    local firstShared = sharedList[1]
    if firstShared then
        local party = Section(sections, "shared-loot", L["Shared finds"], L["Confirmed receipts for the same item from the same corpse"])
        for _, find in ipairs(sharedList) do
            if checkpoint then checkpoint() end
            local title = Fmt(L["%1$s with %2$s"], find.item, find.name)
            Row(party, find.key, title, find.count == 1 and L["Both looted from one corpse"]
                or Fmt(L["Both looted from %d corpses"], find.count))
        end
        sharedLine = Fmt(L["%1$s and I both found %2$s on the same corpse."], firstShared.name, firstShared.item)
    end
    for i = #sections, 1, -1 do if #sections[i].rows == 0 then table.remove(sections, i) end end
    return { sections = sections, line = line, sharedLine = sharedLine, complete = complete }
end
