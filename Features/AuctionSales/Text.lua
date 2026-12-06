local _, ns = ...
local Text, Money, L, Fmt = ns.UI.JourneyText, ns.UI.Format.Money, ns.L, ns.Fmt
local Auction = ns.AuctionSales

local function ItemWords(name, count, detail)
    local item = Text.Written(name)
    if not count or count <= 1 then return item end
    local spokenCount = not detail and ns.Locale.Is("enUS") and Text.WORDS[count]
    return spokenCount and Text.Count(spokenCount, Text.ItemWord(count, item))
        or Fmt(L["%1$d × %2$s"], count, item)
end

local function Premium(sale)
    local difference = sale.priceSource and sale.quantity and sale.unitPrice
        and sale.gross - sale.unitPrice * sale.quantity
    return difference and difference > 0 and difference or nil
end

local function Words(receipt, detail, purchase)
    local item = ItemWords(receipt.item, receipt.quantity, detail)
    local difference = not purchase and Premium(receipt)
    local gross = Money(receipt.gross)
    local line
    -- The invoice confirms the transaction. Its timestamp is the mailbox
    -- check, so the wording leaves the transaction date open.
    if purchase then
        line = Fmt(detail and L["My mail showed I’d bought %1$s at auction for %2$s."]
            or L["I’d bought %1$s at auction for %2$s."], item, gross)
    elseif difference then
        line = Fmt(detail and L["My mail showed I’d sold %1$s at auction for %2$s, %3$s above the market estimate."]
            or L["I’d sold %1$s at auction for %2$s, %3$s above the market estimate."], item, gross, Money(difference))
    else
        line = Fmt(detail and L["My mail showed I’d sold %1$s at auction for %2$s."]
            or L["I’d sold %1$s at auction for %2$s."], item, gross)
    end
    local fields = { "t", "item", "gross", "quantity" }
    if difference then
        fields[#fields + 1], fields[#fields + 2] = "unitPrice", "priceSource"
    end
    return line, Text.Narrative.Claim(purchase and "auction.purchase" or "auction.sale",
        purchase and "buyer-invoice" or "seller-invoice", receipt.t, line, { { record = receipt, fields = fields } })
end

local function Receipt(receipt, detail, purchase)
    return { write = function()
        local words, claim = Words(receipt, detail, purchase)
        return words, { claim }
    end }
end

function Auction.ApplyQuestPurchases(owner, handIn, candidate)
    if handIn.custom or handIn.customOf or handIn.inserted or not handIn.questPurchases then return end
    local rows = Auction.QuestPurchases(owner, handIn)
    if #rows == 0 then return end
    local sources = { { record = handIn, fields = { "t", "questID", "cycle", "state", "title",
        "handInRequirements", "questPurchases" } } }
    local items, names, total = {}, {}, 0
    candidate.includedRecords = {}
    candidate.sources, candidate.sourceClaims, candidate.sourceRecords =
        candidate.sources or {}, candidate.sourceClaims or {}, candidate.sourceRecords or {}
    for _, row in ipairs(rows) do
        local receipt = row.receipt
        local item = items[receipt.item]
        if not item then
            item = { name = receipt.item, quantity = 0 }
            names[#names + 1], items[receipt.item] = item, item
        end
        item.quantity = item.quantity + receipt.quantity
        total = total + receipt.gross
        candidate.includedRecords[#candidate.includedRecords + 1] = receipt
        local detail, claim = Words(receipt, true, true)
        candidate.sources[#candidate.sources + 1] = detail
        candidate.sourceClaims[#candidate.sources] = { claim }
        candidate.sourceRecords[#candidate.sources] = receipt
        sources[#sources + 1] = { record = receipt, fields = { "t", "item", "itemID", "quantity", "gross",
            "collectionRequestedAt", "collectedAt" } }
        sources[#sources + 1] = { record = row.progress, fields = { "from", "t", "questID", "cycle", "changes" } }
    end
    for i, item in ipairs(names) do names[i] = ItemWords(item.name, item.quantity, true) end
    local words = Fmt(L["For the hand-in, I’d bought %1$s at auction for %2$s."], Text.List(names), Money(total))
    Text.Story(candidate)
    candidate.outline[#candidate.outline + 1] = { text = words, claims = {
        Text.Narrative.Claim("quest.purchases", "purchases-with-recorded-quest-progress", handIn.t, words, sources),
    } }
    candidate.automatic, candidate.detailsOnly = true, nil
    candidate.priority = math.max(candidate.priority, 56)
    return true
end

local function Spending(entry)
    local total, latest, sources = 0, 0, {}
    for _, receipt in ipairs(entry[Auction.purchases] or {}) do
        if type(receipt.gross) == "number" and receipt.gross > 0 and not (receipt.customOf or receipt.inserted) then
            total = total + receipt.gross
            latest = math.max(latest, receipt.t)
            sources[#sources + 1] = { record = receipt, fields = { "t", "gross" } }
        end
    end
    if #sources == 0 then return end
    local words = Fmt(L["My auction purchases came to %s."], Money(total))
    return { key = "spending", text = words, claims = {
        Text.Narrative.Claim("auction.spending", "buyer-invoice-total", latest, words, sources),
    } }
end

local function Register(key, list, order, title, purchase)
    Text.RegisterLines(key, { at = order, outing = false,
        episodes = function(entry, journey, add)
            -- Give each side of the trading a passage without letting a full
            -- inbox crowd out the rest of the outing. Prefer an above-market sale.
            local first, featured
            local episodes = Text.RecordEpisodes(list, 46, function(receipt)
                local premium = not purchase and Premium(receipt)
                if first and not premium then return end
                local source = Fmt(purchase and L["The Auction House purchase receipt for %s was in my mail."]
                    or L["The Auction House sale receipt for %s was in my mail."], Text.Written(receipt.item))
                local claim = Text.Narrative.Claim("auction.receipt", purchase and "buyer-invoice" or "seller-invoice",
                    receipt.t, source, { { record = receipt, fields = { "t", "item" } } })
                return { outline = { Receipt(receipt, false, purchase) }, title = title, interlude = premium and true or nil,
                    sources = { source }, sourceClaims = { { claim } }, sourceRecords = { receipt } }
            end)
            local beats = {}
            episodes(entry, journey, function(beat)
                first = first or beat
                if beat.interlude then featured = featured or beat end
                beats[#beats + 1] = beat
            end)
            featured = featured or first
            for _, beat in ipairs(beats) do
                if beat == featured then
                    beat.priority = ns.StoryInterest.main
                elseif not beat.interlude then
                    -- A premium can change the automatic choice. The earlier
                    -- receipt still has the same saved story controls.
                    beat.automatic = false
                end
                add(beat)
            end
        end,
        lines = function(entry, _, _, _, passage)
            local outline = {}
            for _, receipt in ipairs(entry[list] or {}) do
                outline[#outline + 1] = Receipt(receipt, true, purchase)
            end
            local lines, claims = Text.Narrative.Write({ outline })
            if purchase then
                local blocks = {}
                if lines[1] then blocks[1] = { key = "receipts", text = lines[1], claims = claims[1] } end
                local spending = Spending(passage or entry)
                if spending then blocks[#blocks + 1] = spending end
                return blocks[1] and blocks or nil
            end
            return lines[1], nil, claims[1]
        end,
    })
end

Register("auctionSale", Auction.list, 84, L["Auction sale"])
Register("auctionPurchase", Auction.purchases, 85, L["Auction purchase"], true)
