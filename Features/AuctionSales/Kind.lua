-- Receipts belong to the character's reading. The mailbox does not tell
-- us where the transaction took place or give it a route marker.
local _, ns = ...
local Journey = ns.Journey
local sales, purchases = "auctionSales", "auctionPurchases"
ns.AuctionSales = { list = sales, purchases = purchases }

local function Register(kind, list)
    Journey.RegisterList(list, { retain = true })
    ns.JourneyRecap.RegisterMoment(kind, { list = list, readingOnly = true,
        searchTerms = function(record, add) add(record.item) end,
    })
end

Register("auctionSale", sales)
Register("auctionPurchase", purchases)
