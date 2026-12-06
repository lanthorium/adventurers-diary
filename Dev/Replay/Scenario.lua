local Scenario = {}
local zones = {
    Westfall = { 1436, "Alliance", "Sentinel Hill", .56, .47, "Elwynn Forest", "The Jansen Stead", .59, .21 },
    ["Elwynn Forest"] = { 1429, "Alliance", "Goldshire", .42, .65, "Westfall", "Westbrook Garrison", .24, .73 },
    ["Dun Morogh"] = { 1426, "Alliance", "Kharanos", .47, .52, "Loch Modan", "South Gate Outpost", .84, .51 },
    ["Loch Modan"] = { 1432, "Alliance", "Thelsamar", .34, .48, "Dun Morogh", "Valley of Kings", .22, .72 },
    ["Redridge Mountains"] = { 1433, "Alliance", "Lakeshire", .29, .45, "Elwynn Forest", "Three Corners", .15, .66 },
    Duskwood = { 1431, "Alliance", "Darkshire", .73, .47, "Westfall", "Raven Hill", .20, .45 },
    Wetlands = { 1437, "Alliance", "Menethil Harbor", .10, .59, "Loch Modan", "Dun Algaz", .52, .71 },
    Durotar = { 1411, "Horde", "Razor Hill", .52, .43, "The Barrens", "Far Watch Post", .35, .43 },
    ["The Barrens"] = { 1413, "Horde", "The Crossroads", .52, .30, "Durotar", "Far Watch Post", .63, .22 },
    Mulgore = { 1412, "Horde", "Bloodhoof Village", .47, .60, "The Barrens", "The Rolling Plains", .68, .58 },
    Orgrimmar = { 1454, "Horde", "Valley of Strength", .52, .75, "Durotar", "Valley of Strength", .52, .87 },
    ["Stranglethorn Vale"] = { 1434, "Either", "Booty Bay", .27, .77, "Duskwood", "Nesingwary's Expedition", .35, .10 },
}
-- One verified Classic race per class/faction. A race is chosen with the class
-- so the fictional identity cannot accidentally request a cross-faction class.
local classes = {
    WARRIOR = { 1, "Human", "Orc" }, PALADIN = { 2, "Human" }, HUNTER = { 3, "Dwarf", "Orc" },
    ROGUE = { 4, "Human", "Orc" }, PRIEST = { 5, "Human", "Undead" },
    SHAMAN = { 7, nil, "Orc" }, MAGE = { 8, "Human", "Undead" },
    WARLOCK = { 9, "Human", "Orc" }, DRUID = { 11, "NightElf", "Tauren" },
}
local raceIDs = { Human = 1, Orc = 2, Dwarf = 3, NightElf = 4, Undead = 5, Tauren = 6 }
local names = { "Avelren", "Cerelin", "Demerith", "Ironsedge", "Neralith", "Thornmere" }
local schedule = { "travel", "zone-changes", "questing", "world-pvp", "gathering", "crafting",
    "loot", "dungeon", "raid", "battleground", "leveling" }
local aliases = { ["zone-change"] = "zone-changes", ["worldpvp"] = "world-pvp", ["level-up"] = "leveling" }
-- Approximate local projection for route distances. Normalized positions are
-- the gameplay coordinates. No cross-zone world distance is inferred.
local mapSize = {
    [1436] = 3500, [1429] = 3470, [1426] = 4920, [1432] = 2760, [1433] = 2180,
    [1431] = 2700, [1437] = 4140, [1411] = 5280, [1413] = 10130, [1412] = 5140,
    [1454] = 1740, [1434] = 6380,
}
local kalimdor = { [1411] = true, [1412] = true, [1413] = true, [1454] = true }
local estimates = { travel = 480, ["zone-changes"] = 750, questing = 1250, ["world-pvp"] = 480,
    gathering = 480, crafting = 480, loot = 480, leveling = 180, dungeon = 700, raid = 1000, battleground = 900 }
local outdoorKinds = { ["world-pvp"] = true, gathering = true, crafting = true, loot = true, battleground = true }
local outcomes = { "hand-in", "complete", "unfinished", "abandon", "unreadable" }

local function integer(value, default, min, max, name)
    local n = value == nil and default or tonumber(value)
    assert(n and n % 1 == 0 and n >= min and n <= max,
        ("%s must be an integer from %d to %d"):format(name, min, max))
    return n
end

local function enum(value, choices, name)
    for _, choice in ipairs(choices) do
        if choice:lower() == value:lower() then return choice end
    end
    error(name .. " must be one of " .. table.concat(choices, ", "), 0)
end

local function keys(tableValue)
    local out = {}
    for key in pairs(tableValue) do out[#out + 1] = key end
    table.sort(out)
    return out
end

local function place(zone, route)
    local info = zones[zone]
    local offset = route and 4 or 0
    return { mapID = info[1], zone = zone, subZone = info[3 + offset], x = info[4 + offset], y = info[5 + offset] }
end

local function resolve(raw)
    local config = {}
    config.build = raw.build or "71139"
    assert(config.build == "71139", "the scenario catalog covers build 71139; use --build 71139")
    config.zone = enum(assert(raw.zone, "supply --zone"), keys(zones), "--zone")
    local zoneFaction = zones[config.zone][2]
    config.faction = enum(raw.faction or (zoneFaction == "Horde" and "Horde" or "Alliance"), { "Alliance", "Horde" }, "--faction")
    assert(zoneFaction == "Either" or config.faction == zoneFaction,
        ("%s starts on the %s route in this catalog; use --faction %s or select a friendly zone")
            :format(config.zone, zoneFaction, zoneFaction))
    config.level = integer(raw.level, nil, 1, 60, "--level")
    config.seed = integer(raw.seed, 71139, 1, 2147483646, "--seed")
    config.locale = enum(raw.locale or "enUS", { "enUS", "enGB" }, "--locale")
    config.utcOffset = integer(raw.utcOffset, 0, -720, 840, "--utc-offset")
    config.class = enum(raw.class or "WARRIOR", keys(classes), "--class")
    local class = classes[config.class]
    config.race = assert(class[config.faction == "Alliance" and 2 or 3],
        config.class .. " is unavailable to " .. config.faction .. " in this catalog; use --class WARRIOR or switch faction and zone")
    config.character = raw.character or names[config.seed % #names + 1]
    assert(config.character:match("^[A-Za-z]+$") and #config.character <= 12,
        "--character needs a fictional name of 1–12 ASCII letters")
    config.group = integer(raw.group, 1, 1, 5, "--group")
    config.priorOutings = integer(raw.priorOutings, 0, 0, 1, "--prior-outings")
    config.quest, config.dungeon, config.raid = raw.quest, raw.dungeon, raw.raid
    config.wipe, config.allowUnreleased = raw.wipe == "true", raw.allowUnreleased == "true"
    config.fullRun = raw.fullRun == "true" or nil
    local requested = {}
    for activity in assert(raw.activities, "supply --activities, for example questing,dungeon"):gmatch("[^,]+") do
        local key = activity:match("^%s*(.-)%s*$"):lower()
        key = aliases[key] or key
        assert(estimates[key], ("unknown activity %q; choose from %s"):format(key, table.concat(schedule, ", ")))
        assert(not requested[key], "activity repeated: " .. key)
        requested[key] = true
    end
    if raw.levelUp == "true" then requested.leveling = true end
    assert(next(requested), "--activities needs at least one activity")
    assert(not requested.leveling or config.level < 60, "level 60 cannot level up; use --level 59 or omit leveling")
    assert(not config.quest or requested.questing, "--quest requires questing in --activities")
    assert(not raw.questOutcome or requested.questing, "--quest-outcome requires questing in --activities")
    assert(not config.dungeon or requested.dungeon, "--dungeon requires dungeon in --activities")
    assert(not config.fullRun or requested.dungeon, "--full-run requires dungeon in --activities")
    assert(not config.raid or requested.raid, "--raid requires raid in --activities")
    config.craftingPair = raw.craftingPair == "true" or nil
    assert(not config.craftingPair or requested.crafting, "--crafting-pair requires crafting in --activities")
    assert(not raw.gatheringStops or requested.gathering, "--gathering-stops requires gathering in --activities")
    config.gatheringStops = raw.gatheringStops and integer(raw.gatheringStops, nil, 1, 8, "--gathering-stops")
    assert(not config.wipe or requested.dungeon or requested.raid, "--wipe requires dungeon or raid")
    config.questOutcome = raw.questOutcome and enum(raw.questOutcome, outcomes, "--quest-outcome")
        or (requested.questing and (config.seed % 7 == 0 and "unfinished" or "hand-in") or nil)
    config.loot = requested.loot == true
    config.activities = {}
    local budget = 180 + math.max(0, (config.gatheringStops or 0) - 2) * 90
    for _, activity in ipairs(schedule) do
        if requested[activity] then
            config.activities[#config.activities + 1] = activity
            budget = budget + estimates[activity]
        end
    end
    config.duration = integer(raw.duration, math.ceil(budget / 60), 1, 240, "--duration")
    return config, requested
end

local function token(value)
    if value == nil then return "~" end
    if type(value) == "boolean" then return value and "1" or "0" end
    return (tostring(value):gsub("[^A-Za-z0-9._%-]", function(ch) return ("%%%02X"):format(ch:byte()) end))
end

local Sim = {}
Sim.__index = Sim

function Sim:row(kind, ...)
    local row = { kind }
    for i = 1, select("#", ...) do row[#row + 1] = token(select(i, ...)) end
    self.rows[#self.rows + 1] = table.concat(row, "|")
end

function Sim:random(min, max)
    self.rng = (self.rng * 48271) % 2147483647
    return min + self.rng % (max - min + 1)
end

function Sim:wait(seconds)
    self.at = self.at + math.floor(seconds * 1000 + .5)
end

function Sim:event(name, a, b, c, title)
    self:row("E", self.at, name, a, b, c, title)
end

function Sim:observe(name, ...)
    if name == "kill" and select("#", ...) == 5 then
        local actor, kind, id, label, level = ...
        self:row("X", self.at, name, actor, kind, id, label, level, nil)
    else
        self:row("X", self.at, name, ...)
    end
end

function Sim:mark(activity, expectation)
    self:observe("note", activity, expectation)
end

function Sim:state()
    local s = self.where
    local wx, wy, continent
    local width = not s.instanceType and mapSize[s.mapID]
    if width and s.x and s.y then
        local origin = (s.mapID - 1400) * 12000
        wx, wy = origin - s.y * width * 2 / 3, origin - s.x * width
        continent = kalimdor[s.mapID] and 1 or 0
    end
    self:row("S", self.at, s.mapID, s.x, s.y, wx, wy, continent, s.zone, s.subZone, self.level,
        s.resting or false, self.dead, self.ghost, self.combat, s.instanceType or "none", s.instanceID,
        s.instanceName, false, false, false)
end

function Sim:location(where, event)
    local areaChanged = where.mapID ~= self.where.mapID or where.instanceType ~= self.where.instanceType
        or where.instanceID ~= self.where.instanceID
    local difficultyChanged = areaChanged and where.instanceType ~= nil
    self.where = where
    self:state()
    if difficultyChanged then
        local normal = where.instanceType == "party"
        self:observe("difficulty", where.difficultyID or (normal and 1 or nil),
            where.difficultyName or (normal and "Normal" or nil))
    end
    self:event(event or (areaChanged and "ZONE_CHANGED_NEW_AREA" or "ZONE_CHANGED"))
end

function Sim:log(quests)
    self:row("Q", self.at, quests and #quests)
    for _, quest in ipairs(quests or {}) do
        local list = quest.objectives
        self:row("L", quest.id, quest.title, list and #list)
        for _, o in ipairs(list or {}) do self:row("O", o.type, o.text, o.have, o.need, o.finished) end
    end
end

function Sim:group(size, raid, silent)
    self.groupSize, self.raid = size, raid
    self:row("G", self.at, size > 1, raid, size > 1 and size or 0, raid and size or size - 1)
    local roster = { "WARRIOR", "PRIEST", "ROGUE", "MAGE", "HUNTER", "DRUID" }
    for i = 1, raid and size or size - 1 do
        local id = raid and i - 1 or i
        local class = id == 0 and self.config.class or roster[1 + (id + self.config.seed) % #roster]
        local level = id == 0 and self.level or math.max(1, math.min(60, self.level + (id % 3) - 1))
        self:row("M", i, id, true, nil, level, class, classes[class][1], self.dead)
    end
    if not silent then self:event("GROUP_ROSTER_UPDATE") end
end

function Sim:beginCombat()
    self.combat = true
    self:state()
    self:event("PLAYER_REGEN_DISABLED")
end

function Sim:endCombat()
    self.combat = false
    self:state()
    self:event("PLAYER_REGEN_ENABLED")
end

function Sim:fight(seconds, beforeEnd)
    self:beginCombat()
    self:wait(seconds)
    if beforeEnd then beforeEnd() end
    self:endCombat()
end

function Sim:encounter(id, name, difficulty, size, success)
    local outcome = "start"
    if success ~= nil then outcome = success and "success" or "failure" end
    self:observe("encounter", id, name, difficulty, size, outcome)
end

function Sim:wipe(npcID, npcName)
    self.dead = true
    self:state()
    self:group(self.groupSize, self.raid, true)
    self:row("D", self.at, npcID and 1 or 0)
    if npcID then
        self:row("H", self.config.epoch + self.at / 1000, "SWING_DAMAGE", "npc", npcID, 1, npcName, nil, nil, true)
    end
    self:event("PLAYER_DEAD")
end

function Sim:recover()
    self:wait(self:random(12, 24))
    self.ghost = true
    self:state()
    self:event("PLAYER_ALIVE")
    self:wait(self:random(35, 65))
    self.dead, self.ghost = false, false
    self:state()
    self:event("PLAYER_UNGHOST")
    self:group(self.groupSize, self.raid)
end

function Sim:loot(itemID, name, quantity, quality, member)
    self:row("P", self.at, member or 0, itemID, name, quantity, quality)
end

function Sim:recipe(id, name, learned, itemID, profession, skill)
    self:row("W", self.at, id, name, learned, itemID, profession, skill)
end

function Sim:crafted(itemID, name, quantity, maximum, equippable, copy, operationID)
    self:row("C", self.at, itemID, name, quantity, copy, operationID, maximum, equippable)
end

function Sim:questReward(id, npcID, name)
    self:observe("reward", id, npcID, name)
end

function Sim:walkTo(destination, seconds)
    local sim = self
    local start = sim.where
    local dx, dy = destination.x - start.x, destination.y - start.y
    local distance = math.sqrt(dx * dx + dy * dy * 4 / 9) * mapSize[start.mapID]
    local stride = sim:random(57, 70) / 10
    local duration = math.max(seconds or 0, distance / stride)
    local samples = math.max(1, math.ceil(duration / 3))
    for i = 1, samples - 1 do
        sim:wait(duration / samples)
        local progress = i / samples
        sim.where = { mapID = start.mapID, zone = start.zone, subZone = start.subZone,
            x = start.x + dx * progress, y = start.y + dy * progress }
        sim:state()
    end
    sim:wait(duration / samples)
    sim:location(destination)
end

local function travel(sim, changeZone)
    local zone = sim.config.zone
    local destination = place(zone, true)
    local entrances = {
        Mulgore = { mapID = 1413, zone = "The Barrens", subZone = "Camp Taurajo", x = .45, y = .59 },
        Orgrimmar = { mapID = 1411, zone = "Durotar", x = .45, y = .14 },
    }
    sim:walkTo(destination, sim:random(65, 110))
    if changeZone then
        local neighbor = zones[zone][6]
        sim:wait(sim:random(60, 110))
        sim:location(entrances[zone] or place(neighbor, true))
        sim:wait(sim:random(85, 145))
        sim:location(destination)
        sim:mark("zone-changes", "Crossed from " .. zone .. " into " .. neighbor .. " and back on the same road.")
    else
        sim:mark("travel", "Sampled a walking leg from " .. zone .. " to " .. destination.subZone .. ".")
    end
    sim:walkTo(sim.home, sim:random(60, 100))
end

local function levelUp(sim)
    sim:fight(sim:random(17, 33))
    sim:wait(sim:random(8, 24))
    sim.level = sim.level + 1
    sim:state()
    sim:event("PLAYER_LEVEL_UP", sim.level)
    sim:mark("leveling", "Player level reads " .. sim.level .. " after PLAYER_LEVEL_UP; XP source unresolved.")
end

function Scenario.Generate(raw, root)
    local config, requested = resolve(raw)
    local quest = requested.questing and dofile(root .. "/Dev/Replay/ScenarioQuest.lua")
    local instance = (requested.dungeon or requested.raid) and dofile(root .. "/Dev/Replay/ScenarioInstance.lua")
    local instanceLoot = requested.loot and (requested.dungeon or requested.raid)
    local outdoor
    for kind in pairs(outdoorKinds) do
        if requested[kind] and not (kind == "loot" and instanceLoot) then outdoor = dofile(root .. "/Dev/Replay/ScenarioOutdoor.lua"); break end
    end
    config.plans = {}
    for _, kind in ipairs(config.activities) do
        local module = kind == "questing" and quest or ((kind == "dungeon" or kind == "raid") and instance)
            or (outdoorKinds[kind] and not (kind == "loot" and instanceLoot) and outdoor)
        if module then config.plans[kind] = module.Resolve(config, root, kind) end
    end

    local home = place(config.zone)
    -- Date is fictional and fixed. A prior outing uses the preceding local
    -- date by twelve hours, inside the recorder's 24-hour observation budget.
    config.epoch = 1795975200 - config.utcOffset * 60
    local sim = setmetatable({ at = 0, rng = config.seed, config = config, rows = { "SDR6" }, home = home,
        where = home, level = config.level, dead = false, ghost = false, combat = false }, Sim)
    sim:row("META", config.epoch, config.build, config.locale, false, 1, config.utcOffset)
    sim:state()
    sim:log({})
    sim:group(1, false, true)
    sim:observe("identity", config.character, config.faction, config.class, classes[config.class][1],
        config.race, raceIDs[config.race])
    sim:wait(sim:random(18, 38))
    if config.priorOutings == 1 then
        if config.group > 1 then sim:group(config.group, false) end
        if quest then
            quest.Play(sim, config.plans.questing, "unfinished", false)
        elseif config.craftingPair then
            outdoor.PriorCraft(sim, config.plans.crafting)
        else
            travel(sim, false)
            sim:fight(sim:random(20, 32))
        end
        sim:walkTo(home)
        if config.group > 1 then sim:group(1, false) end
        sim:wait(sim:random(18, 44))
        sim:event("PLAYER_LEAVING_WORLD")
        sim.at = 12 * 3600 * 1000
        sim:state()
        sim:event("PLAYER_ENTERING_WORLD")
        sim:wait(sim:random(22, 38))
    end

    local start = config.priorOutings == 1 and 12 * 3600 * 1000 or 0
    if config.group > 1 then sim:group(config.group, false) end
    for _, kind in ipairs(config.activities) do
        sim:wait(sim:random(12, 35))
        if kind == "questing" then
            quest.Play(sim, config.plans[kind], config.questOutcome, config.priorOutings > 0)
        elseif kind == "dungeon" or kind == "raid" then
            instance.Play(sim, config.plans[kind], kind)
        elseif kind == "loot" and instanceLoot then
            sim:mark("loot", "Requested loot will be supplied by the selected instance visits.")
        elseif outdoorKinds[kind] then
            outdoor.Play(sim, config.plans[kind], kind)
        elseif kind == "leveling" then
            levelUp(sim)
        else
            travel(sim, kind == "zone-changes")
        end
    end
    sim:wait(sim:random(30, 75))
    if config.group > 1 then sim:group(1, false) end
    local played = sim.at - start
    if not raw.duration and played > (config.duration * 60 - 90) * 1000 then
        config.duration = math.ceil((played / 1000 + 90) / 60)
    end
    assert(played <= config.duration * 60000,
        ("this seed needs at least %d minutes for the selected activities; increase --duration or remove an activity")
            :format(math.ceil(played / 60000)))
    sim:wait((config.duration * 60000 - played) / 1000)
    sim:state()
    sim:row("END", sim.at, "manual", "ok")
    return table.concat(sim.rows, "\n") .. "\n", config
end

return Scenario
