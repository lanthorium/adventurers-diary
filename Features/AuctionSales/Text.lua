local _, ns = ...
local Text, Money, L, Fmt = ns.UI.JourneyText, ns.UI.Format.Money, ns.L, ns.Fmt

local function Premium(sale)
    local difference = sale.priceSource and sale.quantity and sale.unitPrice
        and sale.gross - sale.unitPrice * sale.quantity
    return difference and difference > 0 and difference or nil
end

local function Words(receipt, detail, purchase)
    local item = Text.Written(receipt.item)
    local count = receipt.quantity
    local difference = not purchase and Premium(receipt)
    local gross = Money(receipt.gross)
    local line
    if count and count > 1 then
        local spokenCount = not detail and ns.Locale.Is("enUS") and Text.WORDS[count]
        item = spokenCount and Text.Count(spokenCount, Text.ItemWord(count, item))
            or Fmt(L["%1$d × %2$s"], count, item)
        if purchase then
            line = Fmt(L["I bought %1$s at auction for %2$s total."], item, gross)
        elseif difference then
            line = Fmt(L["I sold %1$s at auction for %2$s total, %3$s above the market estimate."],
                item, gross, Money(difference))
        else
            line = Fmt(L["I sold %1$s at auction for %2$s total."], item, gross)
        end
    elseif purchase then
        line = Fmt(L["I bought %1$s at auction for %2$s."], item, gross)
    else
        line = difference and Fmt(L["I sold %1$s at auction for %2$s, %3$s above the market estimate."],
            item, gross, Money(difference)) or Fmt(L["I sold %1$s at auction for %2$s."], item, gross)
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

local function Register(key, list, order, title, purchase)
    Text.RegisterLines(key, { at = order, outing = false,
        episodes = function(entry, journey, add)
            -- Give each side of the trading a passage without letting a full
            -- inbox crowd out the rest of the outing. Prefer an above-market sale.
            local first, featured
            local episodes = Text.RecordEpisodes(list, 46, function(receipt)
                local premium = not purchase and Premium(receipt)
                if first and not premium then return end
                return { outline = { Receipt(receipt, false, purchase) }, title = title, interlude = premium and true or nil }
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
        lines = function(entry)
            local outline = {}
            for _, receipt in ipairs(entry[list] or {}) do
                outline[#outline + 1] = Receipt(receipt, true, purchase)
            end
            local lines, claims = Text.Narrative.Write({ outline })
            return lines[1], nil, claims[1]
        end,
    })
end

Register("auctionSale", ns.AuctionSales.list, 84, L["Auction sale"])
Register("auctionPurchase", ns.AuctionSales.purchases, 85, L["Auction purchase"], true)
