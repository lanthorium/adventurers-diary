-- Dated milestones for a permanent class ability learned while recording
-- and a later use with an independently observed context.
local _, ns = ...
local Journey = ns.Journey
local Learning = { list = "classAbilities" }
ns.ClassLearning = Learning

-- Permanent spell IDs from the Forever client and, for self-teleports,
-- the destination UI maps. Every spell has one way to verify its use.
local abilities = {
    WARLOCK = { [5697] = { use = "dive" } }, -- Unending Breath
    SHAMAN = { [131] = { use = "dive" } }, -- Water Breathing
    DRUID = {
        [1066] = { use = "swim-in-form" }, -- Aquatic Form
        [18960] = { use = "teleport", destination = 1450 }, -- Moonglade
    },
    MAGE = {
        [3561] = { use = "teleport", destination = 1453 }, -- Stormwind
        [3562] = { use = "teleport", destination = 1455 }, -- Ironforge
        [3563] = { use = "teleport", destination = 1458 }, -- Undercity
        [3565] = { use = "teleport", destination = 1457 }, -- Darnassus
        [3566] = { use = "teleport", destination = 1456 }, -- Thunder Bluff
        [3567] = { use = "teleport", destination = 1454 }, -- Orgrimmar
    },
}

function Learning.Abilities()
    local _, class = UnitClass("player")
    return abilities[ns.Plain(class)] or {}
end

Journey.RegisterList(Learning.list, { cap = 32 })
ns.JourneyRecap.RegisterMoment("class-learning", { order = 62, list = Learning.list, readingOnly = true,
    searchTerms = function(record, add) add(record.name); add(record.destination) end })

local L, Fmt = ns.L, ns.Fmt
local firstUse = L["First recorded use of %s"]
local labels = { learn = L["Learned %s"], dive = firstUse, ["swim-in-form"] = firstUse, teleport = firstUse }
ns.Milestones.RegisterList(Learning.list, L["Character"], function(record)
    local name, label = ns.Diary.Clean(record.name, 160), labels[record.kind]
    if name and label then return Fmt(label, name) end
end)

function Learning.Records(journey, spellID)
    local lesson, use
    for _, record in ipairs(Journey.List(journey, Learning.list)) do
        if record.spellID == spellID and not record.custom and not record.customOf then
            if record.kind == "learn" then lesson = record end
            if record.kind == "dive" or record.kind == "swim-in-form" or record.kind == "teleport" then use = record end
        end
    end
    return lesson, use
end
