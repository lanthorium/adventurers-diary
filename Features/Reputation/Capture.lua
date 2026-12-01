-- Forever 1.60.1 (71037): Camelot's ReputationFrame.lua refreshes the
-- C_Reputation list on UPDATE_FACTION. This is a refresh cue, not a gain
-- or a cause. Resolve the row by ID and compare known standard personal
-- reactions. Never open or expand the player's Reputation pane.
local _, ns = ...
local Journey, Reputation = ns.Journey, ns.Reputation
local MAX_FACTIONS, MAX_REACTION = 512, 8
local inWorld, worldReady, baseline, queued = false, false, nil, nil
local RECENT_LINES = 64
local seenLines, recentLines, nextLine = {}, {}, 1

local function Read(fn, ...)
    if not fn then return end
    local ok, value = pcall(fn, ...)
    if ok and not ns.IsSecret(value) then return value, true end
end

local function Integer(value)
    value = ns.Plain(value)
    if type(value) == "number" and value > -math.huge and value < math.huge and value % 1 == 0 then return value end
end

local function Visible(row)
    return type(row) == "table" and ns.Plain(row.isHeader) == false and ns.Plain(row.isCollapsed) == false
        and ns.Plain(row.isAccountWide) == false
end

local function Standard(api, id)
    if Read(api.IsMajorFaction, id) ~= false or Read(api.IsFactionParagonForCurrentPlayer, id) ~= false then return false end
    local friendship, readable = Read(C_GossipInfo and C_GossipInfo.GetFriendshipReputation, id)
    if not readable then return false end
    if friendship == nil then return true end
    local friendID = type(friendship) == "table" and Integer(friendship.friendshipFactionID)
    return friendID and friendID <= 0
end

local function Faction(api, id, at)
    local data = Read(api.GetFactionDataByID, id)
    if not Visible(data) or Integer(data.factionID) ~= id then return end
    local title = ns.Plain(data.name)
    local reaction = Integer(data.reaction)
    if type(title) ~= "string" or not reaction or reaction < 1 or reaction > MAX_REACTION then return end
    title = ns.Diary.Clean(title, 160)
    if not title then return end
    local standing = Integer(data.currentStanding)
    local lower, upper = Integer(data.currentReactionThreshold), Integer(data.nextReactionThreshold)
    if not (standing and lower and upper) or standing < lower or upper < lower then return end
    if reaction < MAX_REACTION and standing >= upper then return end
    if Standard(api, id) then return { id = id, title = title, reaction = reaction, at = at } end
end

local function Scan(j)
    local api = C_Reputation
    local count = api and Integer(Read(api.GetNumFactions))
    local previous, current = baseline and baseline.journey == j and baseline.factions or {}, {}
    local factionIDs = {}
    baseline = { journey = j, factions = current, factionIDs = factionIDs }
    if not count or count < 1 or count > MAX_FACTIONS then return end
    local ids, seen = {}, {}
    for i = 1, count do
        local row = Read(api.GetFactionDataByIndex, i)
        local id = Visible(row) and Integer(row.factionID)
        if id and id > 0 then
            local name = ns.Plain(row.name)
            if type(name) == "string" and name ~= "" then
                local known = factionIDs[name]
                if known == nil then factionIDs[name] = id
                elseif known ~= id then factionIDs[name] = false end
            end
            if seen[id] == nil then
                ids[#ids + 1] = id
                seen[id] = true
            else
                seen[id] = false
            end
        end
    end
    table.sort(ids)
    local at = ns.Now()
    for _, id in ipairs(ids) do
        local faction = seen[id] and Faction(api, id, at) or nil
        current[id] = faction
        local before = previous[id]
        if before and faction and at >= before.at and faction.reaction ~= before.reaction then
            Reputation.Record(j, before, faction)
        end
    end
end

-- The game reports the amount as it happens, even within an unchanged tier.
-- The message identifies the faction, but provides no encounter source.
ns.OnChat("CHAT_MSG_COMBAT_FACTION_CHANGE", function(text, _, _, lineID)
    local j = inWorld and not ns.dbReadOnly and Journey.Kept()
    if not j then return end
    text = ns.Plain(text)
    if type(text) ~= "string" then return end

    local parts = ns.ReadString(FACTION_STANDING_INCREASED, text)
    local direction = 1
    if not parts then
        parts = ns.ReadString(FACTION_STANDING_DECREASED, text)
        direction = -1
    end
    local amount = parts and Integer(tonumber(parts[2]))
    local name = parts and ns.Diary.Clean(parts[1], 160)
    if not name or not amount or amount <= 0 then return end

    lineID = Integer(lineID)
    if lineID and lineID > 0 then
        if seenLines[lineID] then return end
        local old = recentLines[nextLine]
        if old then seenLines[old] = nil end
        recentLines[nextLine], seenLines[lineID] = lineID, true
        nextLine = nextLine % RECENT_LINES + 1
    end

    local factionID = baseline and baseline.journey == j and baseline.factionIDs[parts[1]]
    Reputation.RecordPoints(j, name, direction * amount, factionID or nil)
end)

local function Reset()
    inWorld, worldReady, baseline, queued = false, false, nil, nil
    seenLines, recentLines, nextLine = {}, {}, 1
end
ns.On("PLAYER_LEAVING_WORLD", Reset)
ns.On("PLAYER_ENTERING_WORLD", function()
    Reset()
    inWorld = true
end)
ns.On("SD_WORLD_SETTLED", function()
    worldReady, baseline = true, nil
    local j = Journey.Kept()
    if j then Scan(j) end
end)

ns.On("UPDATE_FACTION", function()
    if not worldReady then return end
    local j = Journey.Kept()
    if not j or (queued and queued.journey == j) then return end
    local ticket = { journey = j }
    queued = ticket
    ns.After(0.25, function()
        if queued ~= ticket then return end
        queued = nil
        if worldReady and Journey.Kept() == j then Scan(j) end
    end)
end)

ns.On("SD_SETTING_CHANGED", function(_, key, enabled)
    if key ~= "keepRoute" then return end
    baseline, queued = nil, nil
    local j = worldReady and enabled and Journey.Kept()
    if j then Scan(j) end
end)
