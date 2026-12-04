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

function Text.QuestReward(record)
    if record.state ~= "turnedIn" or record.custom or record.customOf or record.inserted then return end
    local money = Amount(record.moneyReward)
    if not (money or record.itemRewards) then return end
    local parts, fields = {}, { "questID", "cycle", "state", "title", "t" }
    if money then
        parts[1] = Format.Money(record.moneyReward)
        fields[#fields + 1] = "moneyReward"
    end
    local items = {}
    for _, receipt in ipairs(record.itemRewards or {}) do
        local name = ns.Upgrades.ItemName(receipt.link)
        if name and name ~= "" and Amount(receipt.quantity) then
            name = Text.Written(name)
            items[#items + 1] = receipt.quantity > 1 and Fmt(L["%1$d × %2$s"], receipt.quantity, name) or name
        end
    end
    if #items > 0 then
        table.sort(items)
        for _, name in ipairs(items) do parts[#parts + 1] = name end
        fields[#fields + 1] = "itemRewards"
    end
    if #parts == 0 then return end
    local value = Format.List(parts)
    return function(questTitle)
        local words = questTitle and Fmt(L["For %1$s, I received %2$s."], questTitle, value)
            or Fmt(L["My reward was %s."], value)
        return words, Text.Narrative.Claim("quest.reward", "confirmed-quest-reward", record.t, words,
            { { record = record, fields = fields } }, { quest = record.questID, cycle = record.cycle })
    end
end
