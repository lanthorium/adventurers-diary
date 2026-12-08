local T = ...
local mock, Eq, Check = T.mock, T.Eq, T.Check
local ns = T.Boot()
local owner, now = ns.ownGUID, mock.now
local j = ns.Journey.Begin(owner, now, 18, 1412)
local History, Hunts = ns.CreatureHistory, ns.Hunts
local link = "|cffffffff|Hitem:91011:0|h[Amber Shard]|h|r"

local function Collect(id, quest, completeTimes)
    local creature = { npcID = id, name = "Moor Amberjaw" }
    Hunts.Begin(j, { questID = id, index = 1, title = quest, item = "Amber Shard", need = 2, t = now, itemID = 91011 })
    Hunts.Drop(j, "Amber Shard", id, creature.name, 91011)
    for i, t in ipairs({ now + 60, now + ns.DAY + 120 }) do
        local guid = ("Creature-0-0-0-0-%d-%08x"):format(id, i)
        History.Record(creature, { kind = "kill", time = t, me = owner, partyKill = true, personal = true,
            source = guid, zone = "Mulgore", personalLootAt = (i == 1 or completeTimes) and t or nil,
            personalLootSample = { { link = link, count = 1, quest = true } } })
        Hunts.Kill(j, id, creature.name)
        Hunts.Looted(j, "Amber Shard", 91011, 1)
    end
    Hunts.Done(j, id, 1, { t = now + ns.DAY + 121 })
    return ("Creature-0-0-0-0-%d-00000003"):format(id)
end

T.Section("A dated first and last quest pickup must both be accounted for")
local guid = Collect(9125, "Light for the Ford", true)
local reading = table.concat(mock.UnitTooltip(guid), "\n")
Check(reading:find("Light for the Ford", 1, true) and reading:find("last the next day", 1, true),
    "an actual two-day completion can lead the creature tooltip")
local stats = History.Statistics(owner, 9125)
Eq(stats.memory, reading, "the selected creature profile gets the exact standout shown on hover")
local pickups
for _, section in ipairs(stats.sections) do if section.key == "quest-pickups" then pickups = section end end
Check(pickups, "the page keeps the dated collection outcome")
Eq(#pickups.rows, 1, "one completed objective yields one collection row")

guid = Collect(9126, "A Light Through Mist", false)
Eq(table.concat(mock.UnitTooltip(guid), "\n"), "", "an old undated loot sample cannot identify the last pickup")
stats = History.Statistics(owner, 9126)
Eq(stats.memory, nil, "statistics with sparse evidence supply no standout profile memory")
Eq(#stats.quests, 1, "the safe per-quest defeat tally survives sparse pickup evidence")

T.Section("A lucky start and a dry spell can belong to a specific quest collection")
local creature = { npcID = 9127, name = "Moor Amberjaw" }
local title = "Amber Light"
Hunts.Begin(j, { questID = 9127, index = 1, title = title, item = "Amber Shard", need = 3, t = now, itemID = 91011 })
Hunts.Drop(j, "Amber Shard", 9127, creature.name, 91011)
for i, count in ipairs({ 2, 0, 0, 0, 0, 0, 1 }) do
    local t = now + 60 + i * 10
    guid = ("Creature-0-0-0-0-9127-%08x"):format(i)
    History.Record(creature, { kind = "kill", time = t, me = owner, partyKill = true, personal = true,
        source = guid, zone = "Mulgore", personalLootAt = t,
        personalLootSample = count > 0 and { { link = link, count = count, quest = true } } or {} })
    Hunts.Kill(j, 9127, creature.name)
    if count > 0 then Hunts.Looted(j, "Amber Shard", 91011, count) end
end
mock.now = now + 131
Hunts.Done(j, 9127, 1, { t = mock.now })
reading = table.concat(mock.UnitTooltip(guid), "\n")
Eq(reading, "My first recorded loot for “Amber Light” held 2 Amber Shards.",
    "the lucky first verified check can lead the tooltip")
stats = History.Statistics(owner, 9127)
for _, section in ipairs(stats.sections) do if section.key == "quest-pickups" then pickups = section end end
local details = pickups.rows[1].detail
Check(details:find("5 solo checks without Amber Shard", 1, true), "dry checks come from this objective's recorded stretch")
Check(details:find("1 minute from first to last pickup", 1, true), "elapsed collection time is visible")
