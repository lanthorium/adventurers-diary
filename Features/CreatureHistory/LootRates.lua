local _, ns = ...
local History = ns.CreatureHistory

-- Denominator and receipts come from the same completed, personal windows.
-- A corpse can supply quantity for an item and only one positive observation.
function History.PersonalLootRates(encounters, owner, checkpoint)
    local samples, items = 0, {}
    local seen, byID, questItems = {}, {}, {}
    for _, row in ipairs(encounters) do
        if checkpoint then checkpoint() end
        local source = row.source
        local sample = row.personalLootSample
        if type(sample) == "table" and row.me == owner and source and not seen[source] then
            seen[source] = true
            samples = samples + 1
            local present = {}
            for _, receipt in ipairs(sample) do
                if checkpoint then checkpoint() end
                local link, count = receipt.link, receipt.count
                local id = type(link) == "string" and tonumber(link:match("|Hitem:(%d+)"))
                if id and type(count) == "number" and count > 0 then
                    if receipt.quest == true then questItems[id] = true end
                    local item = byID[id]
                    if not item then
                        item = { id = id, link = link, count = 0, corpses = 0 }
                        byID[id] = item
                    end
                    item.count = item.count + count
                    if not present[id] then
                        item.corpses = item.corpses + 1
                        present[id] = true
                    end
                end
            end
        end
    end
    for id, item in pairs(byID) do
        -- Quest availability changes the eligible sample for its items.
        if not questItems[id] then items[#items + 1] = item end
    end
    table.sort(items, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        if a.corpses ~= b.corpses then return a.corpses > b.corpses end
        return a.id < b.id
    end)
    return { samples = samples, items = items }
end
