-- Small, geographically constrained catalog for the Forever 71139 scenario generator.
-- Instance and encounter IDs, floors and loot membership come from the vendored
-- Dungeon Crawler Forever data. Positions are omitted where its floor is a
-- custom art map rather than a client UiMapID.
local Instance = {}

local profiles = {
    {
        id = 36, name = "The Deadmines", zone = "Westfall", entrance = "Moonbrook",
        map = 291, entry = { 0.2991, 0.1329 }, bossIDs = { 2741, 2742 },
        fullBossIDs = { 2741, 2742, 2743, 2745, 2744, 2747, 2746 }, floors = { [292] = true },
        faction = "Alliance", outdoor = { 1436, 0.42, 0.72 },
        lootNames = { [5187] = { "Rhahk'Zor's Hammer", 2 }, [5194] = { "Taskmaster Axe", 3 } },
    },
    {
        id = 43, name = "Wailing Caverns", zone = "The Barrens", entrance = "Wailing Caverns",
        map = 279, bossIDs = { 585, 586 },
        outdoor = { 1413, 0.46, 0.36 },
        lootNames = { [5404] = { "Serpent's Shoulders", 2 }, [6465] = { "Robe of the Moccasin", 2 } },
    },
    {
        id = 389, name = "Ragefire Chasm", zone = "Orgrimmar", entrance = "The Cleft of Shadow",
        map = 213, entry = { 0.6120, 0.0724 }, bossIDs = { 2732, 2733 },
        faction = "Horde", outdoor = { 1454, 0.53, 0.48 },
    },
    {
        id = 309, name = "Zul'Gurub", zone = "Stranglethorn Vale", entrance = "Zul'Gurub",
        map = 233, bossIDs = { 785, 784 }, raid = true,
        outdoor = { 1434, 0.54, 0.17 },
        lootNames = { [19918] = { "Jeklik's Crusher", 4 }, [19903] = { "Fang of Venoxis", 4 } },
    },
}

local function normalize(value)
    return (value:lower():match("^%s*(.-)%s*$"):gsub("^the%s+", ""):gsub("[^%w]", ""))
end

local function compatible(profile, kind, zone, name)
    return (kind == "raid") == (profile.raid == true)
        and normalize(profile.zone) == zone
        and (not name or normalize(profile.name) == name)
end

local function vendors(root)
    local namespace = { DCF = {} }
    for _, file in ipairs({ "Dungeons", "Loot" }) do
        assert(loadfile(root .. "/Vendor/DungeonCrawlerForever/Data/" .. file .. ".lua"))("Scenario", namespace)
    end
    return namespace.DCF
end

function Instance.Resolve(config, root, kind)
    local name = config[kind] and normalize(config[kind])
    local zone = normalize(config.zone)
    local profile
    for _, candidate in ipairs(profiles) do
        if compatible(candidate, kind, zone, name) then
            profile = candidate
            break
        end
    end
    if not profile then
        local supported = kind == "raid" and "Zul'Gurub in Stranglethorn Vale at level 60 with --allow-unreleased"
            or "The Deadmines in Westfall, Wailing Caverns in The Barrens, or Ragefire Chasm in Orgrimmar"
        error(("No supported %s%s for %s. Try %s."):format(kind,
            name and (" named " .. config[kind]) or "", config.zone, supported), 0)
    end
    if profile.faction and config.faction ~= profile.faction then
        error(("%s approach in this catalog is %s only. Try --faction %s or Wailing Caverns in The Barrens.")
            :format(profile.name, profile.faction, profile.faction), 0)
    end
    if profile.raid and not config.allowUnreleased then
        error(("Live availability of %s is unverified for build %s. Use --allow-unreleased for an explicitly fictional raid.")
            :format(profile.name, config.build), 0)
    end

    local dcf = vendors(root)
    local record = assert(dcf.Dungeons[profile.id], "Missing Forever instance metadata for " .. profile.name)
    local maxLevel = profile.raid and record.recMax or record.recMax + 2
    if config.level < record.recMin or config.level > maxLevel then
        error(("%s needs level %d%s for a plausible run. Try --level %d --zone %q.")
            :format(profile.name, record.recMin, maxLevel > record.recMin and ("-" .. maxLevel) or "",
                record.recMin, profile.zone), 0)
    end
    if config.loot and not profile.lootNames then
        error(("The %s scenario has no verified loot labels. Try the dungeon without loot, or use Wailing Caverns in The Barrens.")
            :format(profile.name), 0)
    end

    local full = kind == "dungeon" and config.fullRun
    assert(not full or profile.fullBossIDs, "No full scenario is available for " .. profile.name)
    local bosses = {}
    for index, encounterID in ipairs(full and profile.fullBossIDs or profile.bossIDs) do
        local boss
        for _, row in ipairs(record.bosses) do
            if row.id == encounterID then
                boss = { id = row.id, name = row.name }
                if row.floor == profile.map then boss.x, boss.y = row.x, row.y end
                if full and profile.floors and profile.floors[row.floor] then
                    boss.mapID, boss.x, boss.y = row.floor, row.x, row.y
                end
                for _, item in ipairs((dcf.Loot[profile.id] or {})[row.name] or {}) do
                    local label = profile.lootNames and profile.lootNames[item[1]]
                    if label then
                        boss.loot = { id = item[1], name = label[1], quality = label[2] }
                        break
                    end
                end
                break
            end
        end
        assert(boss, "Missing Forever encounter " .. encounterID .. " in " .. profile.name)
        assert(not config.loot or index > #profile.bossIDs or boss.loot, "Missing Forever loot match for " .. boss.name)
        bosses[#bosses + 1] = boss
    end
    return {
        name = profile.name, id = profile.id, zone = config.zone, entrance = profile.entrance,
        map = profile.map, entry = profile.entry, outdoor = profile.outdoor, bosses = bosses, full = full,
        raid = profile.raid == true, fictionalAvailability = profile.raid == true,
    }
end

local function inside(plan, point)
    return {
        mapID = point and point.mapID or plan.map, zone = plan.name, x = point and point.x, y = point and point.y,
        instanceType = plan.raid and "raid" or "party", instanceID = plan.id, instanceName = plan.name,
        difficultyID = not plan.raid and 1 or nil, difficultyName = not plan.raid and "Normal" or nil,
    }
end

local function pull(sim, plan, boss, size, fail)
    local difficulty = not plan.raid and 1 or nil
    sim:encounter(boss.id, boss.name, difficulty, size)
    sim:beginCombat()
    sim:wait(sim:random(plan.raid and 60 or 32, plan.raid and 100 or 58))
    if fail then sim:wipe() end
    sim:encounter(boss.id, boss.name, difficulty, size, not fail)
    sim:endCombat()
    if fail then
        sim:wait(sim:random(40, 58))
        sim:recover()
    end
end

function Instance.Play(sim, plan, kind)
    local size = plan.raid and sim:random(18, 20) or 5
    sim:wait(sim:random(45, 70))
    local entrance = {
        mapID = plan.outdoor[1], zone = plan.zone, subZone = plan.entrance, x = plan.outdoor[2], y = plan.outdoor[3],
    }
    sim:walkTo(entrance)
    sim:group(size, plan.raid)
    sim:wait(sim:random(8, 15))
    local entry = plan.entry and { x = plan.entry[1], y = plan.entry[2] }
    sim:location(inside(plan, entry), "ZONE_CHANGED_NEW_AREA")
    local count = (plan.full or sim.config.loot) and #plan.bosses or sim:random(1, #plan.bosses)
    local wiped = false
    for i = 1, count do
        local boss = plan.bosses[i]
        sim:wait(sim:random(18, 31))
        for _ = 1, sim:random(1, 2) do
            sim:fight(sim:random(12, 24))
            sim:wait(sim:random(8, 15))
        end
        sim:location(inside(plan, boss), "ZONE_CHANGED")
        sim:wait(sim:random(3, 12))
        if i == 1 and (sim.config.wipe or sim:random(1, 5) == 1) then
            pull(sim, plan, boss, size, true)
            wiped = true
            sim:wait(sim:random(10, 25))
        end
        pull(sim, plan, boss, size, false)
        local loot = boss.loot
        if loot and (sim.config.loot or sim:random(1, 3) == 1) then
            sim:wait(sim:random(2, 7))
            local member = i == 1 and 0 or sim:random(0, size - 1)
            sim:loot(loot.id, loot.name, 1, loot.quality, member)
        end
    end
    sim:wait(sim:random(18, 38))
    sim:location(entrance, "ZONE_CHANGED_NEW_AREA")
    sim:group(sim.config.group, false)
    sim:mark(kind, ("Entered %s with %d players, observed %d named boss kills%s, and left %s.")
        :format(plan.name, size, count, wiped and " and a failed pull with the group down" or "",
            plan.full and "after the clear" or "during the run"))
    if plan.fictionalAvailability then
        sim:mark(kind, "Fictional availability override. The raid was formed before entry; no release or lockout is inferred.")
    end
end

return Instance
