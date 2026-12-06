-- Receipts belong to the character's reading. The mailbox does not tell
-- us where the transaction took place or give it a route marker.
local _, ns = ...
local Journey = ns.Journey
local sales, purchases = "auctionSales", "auctionPurchases"
ns.AuctionSales = { list = sales, purchases = purchases }
local Auction = ns.AuctionSales

local function Register(kind, list)
    Journey.RegisterList(list, { retain = true })
    ns.JourneyRecap.RegisterMoment(kind, { list = list, readingOnly = true,
        searchTerms = function(record, add) add(record.item) end,
    })
end

Register("auctionSale", sales)
Register("auctionPurchase", purchases)

-- A paid stack must account for the exact gain observed on a required
-- objective while this attempt was open. If a later read loses progress,
-- any earlier acquisitions of that objective cease to be attributable.
function Auction.MatchQuest(j, questID, cycle, at, requirements)
    if not cycle.acceptedAt then return end
    local alreadyUsed = {}
    for _, prior in ipairs(Journey.Range(j, "questEpisodes", cycle.acceptedAt, at + 1)) do
        for _, pair in ipairs(prior.questPurchases or {}) do alreadyUsed[pair.receipt] = true end
    end

    local eligible = {}
    -- A letter may have been opened before the quest was accepted and
    -- collected afterwards. The bag gain, not the mailbox visit, dates use.
    for _, receipt in ipairs(Journey.Range(j, purchases, cycle.acceptedAt - 31 * ns.DAY, at + 1)) do
        local id = ns.JourneyID(receipt.diaryRecordID)
        if id and not alreadyUsed[id] and not receipt.custom and not receipt.inserted
            and receipt.itemID and receipt.collectedAt and receipt.collectedAt >= cycle.acceptedAt
            and receipt.collectedAt <= at and type(receipt.quantity) == "number" and receipt.quantity > 0 then
            local rows = ns.ListFor(eligible, receipt.itemID)
            rows[#rows + 1] = receipt
        end
    end
    if not next(eligible) then return end
    local observations = Journey.Range(j, "questObjectiveObservations", cycle.acceptedAt, at + 1)
    local seenNames, matched = {}, {}
    for _, item in ipairs(requirements) do
        seenNames[item.name] = (seenNames[item.name] or 0) + 1
    end
    for _, item in ipairs(requirements) do
        local receipts = item.id and eligible[item.id]
        if receipts and seenNames[item.name] == 1 then
            local purchasesForItem, used = {}, {}
            for _, read in ipairs(observations) do
                local progress = ns.JourneyID(read.diaryRecordID)
                if progress and read.questID == questID and read.cycle == cycle.id and not read.custom
                    and type(read.from) == "number" and read.from < read.t then
                    local observed
                    for _, change in ipairs(read.changes or {}) do
                        if change.kind == "item" and change.key == item.name and change.need == item.count then
                            if observed then observed = nil; break end
                            observed = change
                        end
                    end
                    local gain = observed and type(observed.to) == "number" and type(observed.from) == "number"
                        and observed.to - observed.from
                    if gain and gain < 0 then
                        purchasesForItem = {}
                    elseif gain and gain > 0 then
                        local batch, count = {}, 0
                        for _, receipt in ipairs(receipts) do
                            local requested = receipt.collectionRequestedAt or receipt.collectedAt
                            if not used[receipt.diaryRecordID] and receipt.collectedAt > read.from and requested <= read.t
                                and receipt.item == item.name then
                                count = count + receipt.quantity
                                batch[#batch + 1] = { receipt = receipt.diaryRecordID, progress = progress }
                            end
                        end
                        if count == gain then
                            for _, pair in ipairs(batch) do
                                purchasesForItem[#purchasesForItem + 1], used[pair.receipt] = pair, true
                            end
                        end
                    end
                end
            end
            for _, pair in ipairs(purchasesForItem) do matched[#matched + 1] = pair end
        end
    end
    return matched[1] and matched or nil
end

function Auction.QuestPurchases(owner, handIn)
    local rows = {}
    for _, pair in ipairs(handIn.questPurchases or {}) do
        local purchaseID, progressID = ns.JourneyID(pair.receipt), ns.JourneyID(pair.progress)
        local receipt = purchaseID and ns.History.Resolve(owner, ("r:%.0f"):format(purchaseID))
        local progress = progressID and ns.History.Resolve(owner, ("r:%.0f"):format(progressID))
        if receipt and receipt.domain == purchases and not receipt.hidden and not receipt.record.custom
            and progress and progress.domain == "questObjectiveObservations" and not progress.hidden
            and not progress.record.custom then
            rows[#rows + 1] = { receipt = receipt.record, progress = progress.record }
        end
    end
    return rows
end
