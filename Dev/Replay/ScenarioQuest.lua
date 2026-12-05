-- Curated playable routes. Quest identities and approved hand-in recipients are
-- read from the pinned QuestPassages catalog. The objective counts, quest
-- requirements and NPC positions are from the Forever client and EG Link
-- observations cited in that catalog, plus the explicit sources below.
local Quest = {}
local maps = { Westfall = 1436, ["Elwynn Forest"] = 1429, Durotar = 1411, ["The Barrens"] = 1413 }

local routes = {
    {
        id = 12, level = 9, zone = "Westfall", faction = "Alliance", npc = "Gryan Stoutmantle",
        hub = { "Sentinel Hill", .56, .48 },
        sites = { { "Jangolode Mine", .44, .25 }, { "The Molsen Farm", .45, .35 } },
        goals = { { "monster", "Defias Trapper slain", 15 }, { "monster", "Defias Smuggler slain", 15 } },
    },
    {
        id = 102, level = 8, zone = "Westfall", faction = "Alliance", npc = "Captain Danuvin",
        hub = { "Sentinel Hill", .56, .48 },
        sites = { { "The Dead Acre", .57, .70 }, { "The Dagger Hills", .31, .70 } },
        goals = { { "item", "Gnoll Paw", 8 } },
    },
    {
        id = 153, level = 10, zone = "Westfall", faction = "Alliance", npc = "Scout Galiaan",
        hub = { "Sentinel Hill", .54, .53 },
        sites = { { "The Molsen Farm", .45, .35 }, { "Alexston Farmstead", .37, .54 } },
        goals = { { "item", "Red Leather Bandana", 15 } },
    },
    {
        id = 83, level = 4, zone = "Elwynn Forest", faction = "Alliance", npc = "Sara Timberlain",
        hub = { "Eastvale Logging Camp", .80, .69 },
        sites = { { "Jerod's Landing", .49, .85 }, { "Brackwell Pumpkin Patch", .69, .79 } },
        goals = { { "item", "Red Linen Bandana", 6 } },
    },
    {
        id = 6, level = 2, zone = "Elwynn Forest", faction = "Alliance", npc = "Deputy Willem",
        hub = { "Northshire Abbey", .48, .43 },
        sites = { { "Northshire Vineyards", .57, .48 } },
        goals = { { "item", "Garrick's Head", 1 } }, guaranteed = true,
    },
    {
        id = 815, level = 6, zone = "Durotar", faction = "Horde", npc = "Cook Torka",
        hub = { "Razor Hill", .511, .425 },
        sites = { { "Echo Isles", .68, .804 } },
        goals = { { "item", "Taillasher Egg", 3 } }, travel = { 145, 190 },
        source = "https://www.60.tools/quests/815-break-a-few-eggs",
    },
    {
        id = 867, title = "Harpy Raiders", level = 12, zone = "The Barrens", faction = "Horde",
        npc = "Darsok Swiftdagger", npcID = 3449,
        source = "https://www.60.tools/quests/867-harpy-raiders",
        hub = { "The Crossroads", .516, .309 },
        sites = { { "The Dry Hills", .407, .168 } },
        goals = { { "item", "Witchwing Talon", 8 } },
    },
}

local function readCatalog(root)
    local titles, npcs = {}, {}
    for _, file in ipairs({ "Northshire-71139.jsonl", "Verified-71139.jsonl" }) do
        for line in io.lines(root .. "/Dev/QuestPassages/" .. file) do
            -- Only these flat fields on compiler-produced rows are needed. The
            -- known scenario titles have no JSON escapes.
            local id = tonumber(line:match('"quest_id":(%d+)'))
            if id and line:find('"game_build":71139', 1, true)
                and line:find('"availability_status":"confirmed_playable"', 1, true)
                and line:find('"review_status":"approved"', 1, true) then
                titles[id] = line:match('"title":"([^"\\]+)"')
            elseif line:find('"subject_type":"quest"', 1, true)
                and line:find('"passage_type":"completion"', 1, true)
                and line:find('"review_status":"approved"', 1, true) then
                id = tonumber(line:match('"subject_id":(%d+)'))
                local recipient = tonumber(line:match('"fact":"hand_in_npc","value":(%d+)'))
                if id and recipient and not npcs[id] then npcs[id] = recipient end
            end
        end
    end
    return titles, npcs
end

local function label(title, id)
    return ("%s (#%d)"):format(title or "Quest", id)
end

function Quest.Resolve(config, root)
    assert(tostring(config.build) == "71139", "questing uses the build 71139 catalog. Try --build 71139.")
    local titles, npcs = readCatalog(root)
    local requested = config.quest and tostring(config.quest):lower()
    local requestedID = tonumber(requested)
    local matches, eligible, alternatives = {}, {}, {}
    for _, route in ipairs(routes) do
        local title = assert(titles[route.id] or route.title, "missing catalog quest " .. route.id)
        if requestedID == route.id or requested == title:lower() then matches[#matches + 1] = route end
        if route.zone == config.zone and route.faction == config.faction then
            local choice = ("%s (level %d+)"):format(label(title, route.id), route.level)
            alternatives[#alternatives + 1] = choice
            if config.level >= route.level then eligible[#eligible + 1] = route end
        end
    end
    local route
    if requested then
        local prerequisite = ({ [7] = 783, [13] = 12, [14] = 13, [870] = 886 })[requestedID]
        if prerequisite then
            error(("%s requires a prior hand-in of #%d, which this route does not establish. Omit --quest for a standalone outing.")
                :format(label(titles[requestedID], requestedID), prerequisite), 0)
        end
        route = assert(matches[1],
            ("no curated replay route for quest %s. Try one of %s."):format(config.quest,
                #alternatives > 0 and table.concat(alternatives, ", ") or "the supported zones listed in --help"))
        assert(route.zone == config.zone and route.faction == config.faction and config.level >= route.level,
            ("%s requires %s at level %d+ in %s. Try --zone %q --faction %s --level %d.")
                :format(label(titles[route.id] or route.title, route.id), route.faction, route.level, route.zone,
                    route.zone, route.faction, route.level))
    else
        assert(#eligible > 0,
            ("no curated quest route for %s level %d in %s. Try %s.")
                :format(config.faction, config.level, config.zone,
                    #alternatives > 0 and table.concat(alternatives, ", ") or
                    'Alliance Westfall (level 8+), Alliance Elwynn Forest (level 2+), Horde Durotar (level 6+), or Horde The Barrens (level 12+)'))
        route = eligible[((tonumber(config.seed) or 1) - 1) % #eligible + 1]
    end
    local plan = {}
    for key, value in pairs(route) do plan[key] = value end
    plan.title = titles[route.id] or route.title
    plan.npcID = npcs[route.id] or route.npcID
    plan.source = route.source or "Dev/QuestPassages/Verified-71139.jsonl"
    return plan
end

local function visit(sim, plan, place)
    sim:walkTo({ mapID = maps[plan.zone], zone = plan.zone, subZone = place[1], x = place[2], y = place[3] })
end

local function observe(sim, plan, progress)
    local objectives = {}
    for index, goal in ipairs(plan.goals) do
        local have, need = progress[index], goal[3]
        objectives[index] = {
            type = goal[1], text = ("%s: %d/%d"):format(goal[2], have, need),
            have = have, need = need, finished = have == need,
        }
    end
    sim:log({ { id = plan.id, title = plan.title, objectives = objectives } })
end

function Quest.Play(sim, plan, outcome, continuing)
    local progress = continuing and assert(sim.scenarioQuest, "there is no prior quest to resume") or {}
    if not continuing then
        for index = 1, #plan.goals do progress[index] = 0 end
        sim:wait(sim:random(15, 35))
        visit(sim, plan, plan.hub)
        sim:wait(sim:random(3, 10))
        observe(sim, plan, progress)
        sim:event("QUEST_ACCEPTED", plan.id, nil, nil, plan.title)
    end
    sim.scenarioQuest = progress
    sim:wait(plan.travel and sim:random(unpack(plan.travel)) or sim:random(45, 80))
    visit(sim, plan, plan.sites[sim:random(1, #plan.sites)])

    local targets = {}
    for index, goal in ipairs(plan.goals) do
        local count = goal[3]
        local target = count
        if outcome ~= "hand-in" and outcome ~= "complete" then
            target = count > 1 and sim:random(1, count - 1) or 0
        end
        for _ = progress[index] + 1, target do targets[#targets + 1] = index end
    end
    -- Interleave concurrent objectives and put ordinary no-credit fights and
    -- recovery time between some pickups. Drop rates are illustrative.
    if #targets == 0 then sim:fight(sim:random(8, 20)) end
    while #targets > 0 do
        local index = table.remove(targets, sim:random(1, #targets))
        if plan.goals[index][1] == "item" and not plan.guaranteed and sim:random(1, 3) ~= 1 then
            sim:fight(sim:random(8, 18))
            sim:wait(sim:random(2, 8))
        end
        sim:fight(sim:random(8, 18))
        sim:wait(sim:random(2, 8))
        progress[index] = progress[index] + 1
        observe(sim, plan, progress)
        sim:event("QUEST_LOG_UPDATE")
    end

    if outcome == "hand-in" then
        sim:wait(plan.travel and sim:random(unpack(plan.travel)) or sim:random(48, 80))
        visit(sim, plan, plan.hub)
        sim:wait(sim:random(3, 10))
        if plan.npcID then sim:questReward(plan.id, plan.npcID, plan.npc) end
        sim:wait(1)
        sim:log({})
        sim:event("QUEST_REMOVED", plan.id, nil, nil, plan.title)
        sim:wait(1)
        sim:event("QUEST_TURNED_IN", plan.id, nil, nil, plan.title)
    elseif outcome == "abandon" then
        sim:wait(sim:random(5, 15))
        sim:log({})
        sim:event("QUEST_REMOVED", plan.id, nil, nil, plan.title)
    elseif outcome == "unreadable" then
        sim:wait(sim:random(5, 15))
        sim:log(nil)
        sim:event("QUEST_LOG_UPDATE")
    end
    local action = ({
        ["hand-in"] = "objectives fulfilled and hand-in observed",
        complete = "objectives fulfilled; quest remains in log with no hand-in",
        unfinished = "still in log with outstanding objectives",
        abandon = "removed from readable log with no hand-in",
        unreadable = "final quest log observation unreadable",
    })[outcome]
    sim:mark("questing", ("%s: %s%s"):format(label(plan.title, plan.id), action,
        continuing and " (continued from previous outing)" or ""))
end

return Quest
