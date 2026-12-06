local _, ns = ...
local Quests, Journey, Text = ns.Quests, ns.Journey, ns.UI.JourneyText
local Format, L, Fmt = ns.UI.Format, ns.L, ns.Fmt

local function Amount(value)
    return type(value) == "number" and value > 0 and value < math.huge and value % 1 == 0
end

-- A receipt has already been matched to a physical arrival. It belongs to
-- a quest cycle only when there is exactly one compatible own hand-in.
function Quests.RecordItemReward(journey, receipt, from, to)
    local link, quantity = receipt.link, receipt.quantity or 1
    local item = ns.Upgrades.Key(link)
    if not (item and Amount(quantity)) then return end
    local handIn
    for _, record in ipairs(journey.questEpisodes or {}) do
        if record.state == "turnedIn" and record.questID == receipt.questID and type(record.t) == "number"
            and from <= record.t and record.t <= to then
            if handIn then return end
            handIn = record
        end
    end
    if not handIn then return end
    local rewards = handIn.itemRewards or {}
    for _, reward in ipairs(rewards) do
        if ns.Upgrades.Key(reward.link) == item then return handIn end
    end
    rewards[#rewards + 1] = { link = link, quantity = quantity }
    handIn.itemRewards = rewards
    Journey.Revise(journey, "questEpisodes", handIn)
    return handIn
end

local function RewardName(receipt)
    local name = ns.Upgrades.ItemName(receipt.link)
    if name and name ~= "" and Amount(receipt.quantity) then
        name = Text.Written(name)
        return receipt.quantity > 1 and Fmt(L["%1$d × %2$s"], receipt.quantity, name) or name
    end
end

local function ReceiptSource(record, receipt)
    return { record = record, collection = "itemRewards", match = { link = receipt.link },
        fields = { "$record.questID", "$record.cycle", "$record.state", "$record.t", "link", "quantity" } }
end

-- Return one stable receipt identity within this hand-in. An ambiguous base ID
-- leaves the receipts to the ordinary reward sentence.
function Text.FeaturedQuestReward(record, itemID)
    local matched, key
    for _, receipt in ipairs(record.itemRewards or {}) do
        local current, id = ns.Upgrades.Key(receipt.link)
        if id == itemID then
            if matched then return end
            matched, key = receipt, current
        end
    end
    if not matched then return end
    local name = RewardName(matched)
    if not name then return end
    return name, key, ReceiptSource(record, matched)
end

function Text.QuestReward(record, toldItem)
    if record.state ~= "turnedIn" or record.custom or record.customOf or record.inserted then return end
    local money = Amount(record.moneyReward)
    if not (money or record.itemRewards) then return end
    local parts, fields = {}, { "questID", "cycle", "state", "title", "t" }
    local sources = { { record = record, fields = fields } }
    if money then
        parts[1] = Format.Money(record.moneyReward)
        fields[#fields + 1] = "moneyReward"
    end
    local items = {}
    for _, receipt in ipairs(record.itemRewards or {}) do
        local name
        if not toldItem or ns.Upgrades.Key(receipt.link) ~= toldItem then name = RewardName(receipt) end
        if name then
            items[#items + 1] = name
            if toldItem then sources[#sources + 1] = ReceiptSource(record, receipt) end
        end
    end
    if #items > 0 then
        table.sort(items)
        for _, name in ipairs(items) do parts[#parts + 1] = name end
        if not toldItem then fields[#fields + 1] = "itemRewards" end
    end
    if #parts == 0 then return end
    local value = Format.List(parts)
    return function(questTitle, time)
        local words = time and Fmt(L["I turned in %1$s at %2$s and received %3$s."], questTitle, time, value)
            or questTitle and Fmt(L["For %1$s, I received %2$s."], questTitle, value)
            or toldItem and Fmt(L["I received %s."], value) or Fmt(L["My reward was %s."], value)
        return words, Text.Narrative.Claim("quest.reward", "confirmed-quest-reward", record.t, words,
            sources, { quest = record.questID, cycle = record.cycle })
    end
end
