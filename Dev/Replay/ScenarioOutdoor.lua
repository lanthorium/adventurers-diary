-- Compact, independently fictional routes. Resource and creature observations
-- were cross-checked against the Forever Scout / EG Link sources linked below.
-- EG Link data is from Efficient Games (CC BY 4.0). Changes: selected IDs,
-- rounded route stops, and synthetic timing and outcomes; no recorded player data.
local Outdoor = {}

-- Build 71139 observations: https://raw.githubusercontent.com/JIVESCORP/eg-link-output-wowf/1fbd6d34ae32d6aa9489f33cd96384c10f67f929/data/wowf/1.60.1.71139/npcs.json
-- Copper Vein locations and recorded yields: https://guide.wow4ever.se/en/objects/1731
local copperRoutes = {
    Westfall = { { .29, .51 }, { .30, .47 } },
    ["The Barrens"] = { { .62, .47 } },
    ["Elwynn Forest"] = { { .38, .82 }, { .41, .83 } },
    ["Dun Morogh"] = { { .61, .57 }, { .62, .62 } },
    ["Loch Modan"] = { { .26, .45 } },
    ["Redridge Mountains"] = { { .27, .13 } },
    Wetlands = { { .32, .27 }, { .30, .28 }, { .31, .35 } },
    Duskwood = { { .59, .78 }, { .65, .79 } },
}

-- Source for each row: https://guide.wow4ever.se/en/npc/<npcID>.
-- Use ordinary loot that can drop without an active quest or a profession.
local hunts = {
    Westfall = { npcID = 454, npc = "Young Goretusk", low = 12, high = 13, x = .54, y = .43,
        drops = { { 769, "Chunk of Boar Meat", 1 }, { 3171, "Broken Boar Tusk", 0 } } },
    ["Elwynn Forest"] = { npcID = 113, npc = "Stonetusk Boar", low = 5, high = 6, x = .42, y = .87,
        drops = { { 769, "Chunk of Boar Meat", 1 }, { 3171, "Broken Boar Tusk", 0 } } },
    ["Dun Morogh"] = { npcID = 1125, npc = "Crag Boar", low = 5, high = 6, x = .44, y = .56,
        drops = { { 2886, "Crag Boar Rib", 1 }, { 769, "Chunk of Boar Meat", 1 } } },
    ["Loch Modan"] = { npcID = 1190, npc = "Mountain Boar", low = 10, high = 11, x = .37, y = .38,
        drops = { { 769, "Chunk of Boar Meat", 1 } } },
    Durotar = { npcID = 3100, npc = "Elder Mottled Boar", low = 8, high = 8, x = .46, y = .14,
        drops = { { 769, "Chunk of Boar Meat", 1 } } },
    ["The Barrens"] = { npcID = 3244, npc = "Greater Plainstrider", low = 11, high = 12, x = .50, y = .31,
        drops = { { 17056, "Light Feather", 1 }, { 5469, "Strider Meat", 1 } } },
}

local mapIDs = {
    Westfall = 1436, ["Elwynn Forest"] = 1429, ["Dun Morogh"] = 1426, ["Loch Modan"] = 1432,
    Durotar = 1411, Mulgore = 1412, ["The Barrens"] = 1413, ["Redridge Mountains"] = 1433,
    Wetlands = 1437, Duskwood = 1431,
}

local function localPlace(config, x, y)
    return { mapID = mapIDs[config.zone], zone = config.zone, x = x, y = y }
end

local function resolveGathering(config)
    local herbalism = config.zone == "Durotar"
    local route = herbalism and { { .54, .64 } } or assert(copperRoutes[config.zone], "No verified gathering route for " .. config.zone
        .. ". Try Westfall, Elwynn Forest, Dun Morogh, Loch Modan, Redridge Mountains, Wetlands, Duskwood, Durotar or The Barrens.")
    local stops = {}
    if config.gatheringStops then
        local first = route[1]
        for i = 1, config.gatheringStops do
            -- Nearby fictional node positions, spaced beyond one node's radius.
            local column, row = (i - 1) % 4, math.floor((i - 1) / 4)
            if row == 1 then column = 3 - column end
            stops[i] = localPlace(config, first[1] + column * .018, first[2] + row * .026)
        end
    else
        for i, stop in ipairs(route) do stops[i] = localPlace(config, stop[1], stop[2]) end
    end
    if herbalism then
        return { stops = stops, nodeID = 1618, node = "Peacebloom", spellID = 2366,
            itemID = 2447, item = "Peacebloom", profession = "Herbalism", minimumSkill = 1 }
    end
    return { stops = stops, nodeID = 1731, node = "Copper Vein", spellID = 2575,
        itemID = 2770, item = "Copper Ore", profession = "Mining", minimumSkill = 1 }
end

local function resolveCrafting(config)
    -- Apprentice has no character-level minimum in the build-71139 catalog.
    -- https://www.60.tools/guides/blacksmithing-leveling-guide
    -- https://bindonforever.com/item/2835 (build 71139 ingredient/recipe)
    -- https://bindonforever.com/spell/2660 (client recipe ID)
    local plan = { recipeID = 2660, itemID = 2862, item = "Rough Sharpening Stone",
        profession = "Blacksmithing", professionID = 164, startingSkill = 8, ingredient = "Rough Stone", ingredientID = 2835 }
    if config.craftingPair then
        -- https://www.wowhead.com/classic/spell=3115/rough-weightstone
        plan.second = { recipeID = 3115, itemID = 3239, item = "Rough Weightstone" }
    end
    return plan
end

local function resolveWorldPvP(config)
    assert(config.level >= 5, "The world PvP scenario needs level 5 or above with a similarly leveled opponent. Try --level 10.")
    return { zone = config.zone, low = math.max(1, config.level - 1), high = math.min(60, config.level + 1),
        opposingFaction = config.faction == "Alliance" and "Horde" or "Alliance",
        flaggedVisitor = true }
end

local function resolveBattleground(config)
    -- https://guide.wow4ever.se/en/instances/warsong-gulch (client level range)
    -- Core/Matches.lua documents the instance ID used by Forever capture.
    assert(config.level >= 10 and config.level <= 60,
        "Warsong Gulch requires level 10–60. Try --level 10, or use world-pvp for a low-level encounter.")
    assert(config.group <= 5, "Warsong Gulch scenarios queue solo or with up to 5 players. Try --group 5.")
    return { instanceID = 489, mapID = 1460, name = "Warsong Gulch", group = config.group,
        scoreboard = "unreadable" }
end

local function resolveLoot(config)
    local hunt = assert(hunts[config.zone], "No verified corpse-loot route for " .. config.zone
        .. ". Try Westfall, Elwynn Forest, Dun Morogh, Loch Modan, Durotar or The Barrens.")
    assert(config.level >= hunt.low - 2, ("%s is level %d–%d. Try --level %d, or change to a zone with lower-level creatures.")
        :format(hunt.npc, hunt.low, hunt.high, hunt.low))
    return { place = localPlace(config, hunt.x, hunt.y), hunt = hunt }
end

local resolvers = {
    gathering = resolveGathering, crafting = resolveCrafting, ["world-pvp"] = resolveWorldPvP,
    battleground = resolveBattleground, loot = resolveLoot,
}

function Outdoor.Resolve(config, _, kind)
    return assert(resolvers[kind], "unknown outdoor activity " .. tostring(kind))(config)
end

local function collect(sim, sourceID, spawn, itemID, item, quantity, quality, sourceType)
    sim:observe("loot-open", sourceID, spawn, itemID, item, quantity, sourceType, quality)
    sim:wait(sim:random(1, 2))
    sim:observe("loot-take")
    sim:loot(itemID, item, quantity, quality, 0)
    sim:observe("loot-close")
end

local function gather(sim, plan)
    local first = sim:random(1, #plan.stops)
    for offset = 0, #plan.stops - 1 do
        local index = (first + offset - 1) % #plan.stops + 1
        sim:wait(sim:random(37, 65))
        sim:walkTo(plan.stops[index])
        local alias = 100 + index * 10
        local taps = plan.profession == "Mining" and sim:random(1, 2) or 1
        for tap = 1, taps do
            sim:wait(sim:random(3, 5))
            sim:observe("gather", alias + tap, plan.spellID, plan.node, plan.nodeID, alias)
            if tap == 1 or sim:random(1, 3) > 1 then
                collect(sim, plan.nodeID, alias, plan.itemID, plan.item, sim:random(1, 2), 1, "node")
            else
                collect(sim, plan.nodeID, alias, 2835, "Rough Stone", 1, 1, "node")
            end
        end
    end
    sim:wait(sim:random(24, 45))
    sim:mark("gathering", plan.profession .. " casts, source-scoped " .. plan.node .. " loot windows and owned item receipts")
end

local function craftBatch(sim, plan, product, firstOperation)
    local count = sim:random(2, 5)
    sim:recipe(product.recipeID, product.item, true, product.itemID, plan.profession, plan.professionID)
    for i = 1, count do
        sim:wait(sim:random(2, 4))
        sim:crafted(product.itemID, product.item, 1, 20, false, nil, firstOperation + i)
    end
    sim:event("UPDATE_TRADESKILL_CAST_STOPPED")
    sim:wait(sim:random(3, 8))
    sim:event("TRADE_SKILL_CLOSE")
end

local function craft(sim, plan)
    sim:wait(sim:random(35, 90))
    craftBatch(sim, plan, plan, 900)
    if plan.second then craftBatch(sim, plan, plan.second, 910) end
    sim:wait(sim:random(15, 44))
    sim:mark("crafting", plan.second and "Two learned Blacksmithing recipes using materials already in the character's bags"
        or "Learned Blacksmithing recipe and craft results from Rough Stone already in the character's bags")
end

function Outdoor.PriorCraft(sim, plan)
    craftBatch(sim, plan, plan.second, 920)
    sim:mark("crafting", "Earlier use of one Blacksmithing recipe")
end

local function worldPvP(sim, plan)
    sim:wait(sim:random(30, 95))
    sim:fight(sim:random(18, 38), function()
        sim:observe("kill", 0, "player", 900 + sim:random(1, 30), nil, sim:random(plan.low, plan.high))
    end)
    sim:wait(sim:random(28, 73))
    sim:mark("world-pvp", "Open-world party kill of an already PvP-flagged opposing-faction visitor (flag state is scenario context)")
end

local function battleground(sim, plan)
    local queuedFrom = sim.where
    sim:wait(sim:random(25, 55))
    sim:location({ mapID = plan.mapID, zone = plan.name, instanceType = "pvp",
        instanceID = plan.instanceID, instanceName = plan.name }, "ZONE_CHANGED_NEW_AREA")
    sim:observe("match-active")
    sim:wait(60)
    local duration = sim:random(380, 650)
    local combat = sim:random(9, 26)
    sim:wait(math.floor(duration / 3))
    sim:fight(combat)
    sim:wait(duration - math.floor(duration / 3) - combat)
    sim:observe("match-complete", sim:random(0, 1), duration)
    sim:wait(20)
    sim:location(queuedFrom, "ZONE_CHANGED_NEW_AREA")
    sim:mark("battleground", "Warsong Gulch entry, combat and match outcome; the scoreboard and flag actions were unreadable")
end

local function loot(sim, plan)
    sim:wait(sim:random(35, 75))
    sim:walkTo(plan.place)
    local hunt, drops = plan.hunt, 0
    local fights = sim:random(2, 5)
    for i = 1, fights do
        sim:fight(sim:random(7, 22), function()
            sim:observe("kill", 0, "npc", hunt.npcID, hunt.npc, sim:random(hunt.low, hunt.high), 300 + i)
        end)
        if sim:random(1, 3) == 1 or (i == fights and drops == 0) then
            local item = hunt.drops[sim:random(1, #hunt.drops)]
            collect(sim, hunt.npcID, 300 + i, item[1], item[2], 1, item[3], "npc")
            drops = drops + 1
        end
        sim:wait(sim:random(7, 15))
    end
    sim:mark("loot", "Ordinary creature fights, at least one source-scoped corpse loot window and an owned item receipt")
end

local players = { gathering = gather, crafting = craft, ["world-pvp"] = worldPvP,
    battleground = battleground, loot = loot }

function Outdoor.Play(sim, plan, kind)
    assert(players[kind], "unknown outdoor activity " .. tostring(kind))(sim, plan)
end

return Outdoor
