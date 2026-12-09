-- The events that drive together sessions (SES-2 to SES-4).
--
-- Core/Sessions.lua holds the model and never touches a unit token; this file
-- is where the client's signals are read and handed to it: the lifecycle
-- (login, the tick, logout) and what happens during a session -- zones,
-- quests, levels. Rares and deaths are features' (Features/Rares/,
-- Features/Deaths/), which write them into the session (Sessions.Rare,
-- Sessions.Death).

local addonName, ns = ...

local TICK_SECONDS = 30

--------------------------------------------------------------------------
-- Presence
--------------------------------------------------------------------------

local function Grouped(guid)
    return ns.Roster.Has(guid)
end

-- "Seen nearby": the unit tokens that can name a player, read live rather
-- than from the sightings store (M2). Built once per tick, on first use.
-- Drawn by the client, too: a party frame's mouseover across the map is not
-- "nearby" (Capture/Nearby.lua). The group's own tokens are in it as well,
-- which is how a grouped member counts as near (Sessions' `near`): grouped
-- is together wherever they are, but only a member the client is drawing
-- shares the user's place.
local POINTED = { "target", "focus", "mouseover" }

local VISIBLE = { visible = true }

local function VisibleSet(accept)
    local set = {}
    if not UnitIsVisible then return set end
    local function Add(unit)
        local guid = ns.PlayerGUIDFromUnit(unit, VISIBLE)
        if guid and not set[guid] and (not accept or accept(guid, unit)) then set[guid] = true end
    end
    ns.Units.Each(ns.Units.Group(), Add)
    ns.Units.Each(POINTED, Add)
    ns.Units.Each(ns.Units.Plates, Add)
    return set
end

local function CloseEnough(unit)
    if UnitDistanceSquared then
        local ok, distance, checked = pcall(UnitDistanceSquared, unit)
        distance = ok and ns.Plain(distance)
        if ok and ns.Plain(checked) == true and type(distance) == "number" then
            return distance >= 0 and distance <= 28 ^ 2
        end
    end
    if CheckInteractDistance then
        local ok, near = pcall(CheckInteractDistance, unit, 4)
        return ok and ns.Plain(near) == true
    end
end

local function ObserveNearbyZone()
    local session = ns.Sessions.Current()
    if not session or not ns.Journey.Kept() then return end
    if not IsInInstance or ns.Plain((IsInInstance())) ~= false then return end
    local mapID = ns.ZoneWhere()
    if not mapID then return end
    local now = ns.Now()
    local close = VisibleSet(function(guid, unit)
        local person = session.participants[guid]
        return person and not person.done and not person.noCredit and CloseEnough(unit)
    end)
    for guid, person in pairs(session.participants) do
        if not person.done and not person.noCredit then
            ns.Sessions.ObserveNearbyZone(person, close[guid] and mapID or nil, now)
        end
    end
end

local function NearbyTest()
    local visible
    return function(guid)
        visible = visible or VisibleSet()
        return visible[guid] == true
    end
end

-- Only actual readable group tokens or visibly nearby tokens are evidence:
-- the persisted roster can retain a member through an incomplete scan.
local lastPresence, earlierPresence
local function Presence(now)
    local journey, session = ns.Journey.Kept(), ns.Sessions.Current()
    if not journey or not session then return nil end
    local seen = {}
    if IsInGroup and ns.Plain(IsInGroup()) then
        ns.Units.Each(ns.Units.Group(), function(unit)
            local guid = ns.PlayerGUIDFromUnit(unit)
            if guid then seen[guid] = true end
        end)
    end
    if UnitIsVisible then
        for guid in pairs(VisibleSet()) do seen[guid] = true end
    end
    for guid in pairs(seen) do
        local p = session.participants[guid]
        if not p or p.done or p.noCredit then seen[guid] = nil else seen[guid] = p end
    end
    return { at = now, seen = seen, session = session, journey = journey }
end

local function NoDeparture(guid, me, from, to)
    local rows = ns.history.interactions[guid]
    if type(rows) ~= "table" then return false end
    for _, row in ipairs(rows) do
        if row.type == "group_leave" and (row.me == nil or row.me == me)
            and (type(row.time) ~= "number" or (row.time >= from and row.time <= to)) then
            return false
        end
    end
    return true
end

-- A level is sampled at its event; a week is bounded by the adjacent
-- presence pulses. Save the two observations, not an invented exact time.
local function Boundary(boundary, before, after)
    if not before or not after or before.session ~= after.session or before.journey ~= after.journey
        or before.at >= boundary or after.at < boundary
        or boundary - before.at > ns.JourneyRecap.BOUNDARY_WINDOW
        or after.at - boundary > ns.JourneyRecap.BOUNDARY_WINDOW then return end
    local session = after.session
    for guid in pairs(after.seen) do
        local p = session.participants[guid]
        if p and before.seen[guid] == p and after.seen[guid] == p
            and NoDeparture(guid, session.me, before.at, after.at)
            and (p.journeyBoundaries == nil or type(p.journeyBoundaries) == "table") then
            local boundaries = p.journeyBoundaries or {}
            local proof = boundaries[boundary]
            if proof == nil then
                boundaries[boundary] = { before = before.at, after = after.at }
                p.journeyBoundaries = boundaries
                ns.TouchRelationshipEvidence()
            elseif type(proof) == "table" and type(proof.before) == "number" and type(proof.after) == "number" then
                local a, b = math.max(proof.before, before.at), math.min(proof.after, after.at)
                if a ~= proof.before or b ~= proof.after then
                    proof.before, proof.after = a, b
                    ns.TouchRelationshipEvidence()
                end
            end
        end
    end
end

local function Observe(levelAt)
    local now = ns.Now()
    local current = Presence(now)
    if not current then
        lastPresence, earlierPresence = nil, nil
        return
    end

    local level = ns.Plain(UnitLevel("player"))
    if lastPresence and lastPresence.at < now and type(level) == "number" and level >= ns.Journey.MaxLevel() then
        local week = ns.JourneyRecap.WeekStart(now)
        if lastPresence.at < week then Boundary(week, lastPresence, current) end
    end
    if levelAt then
        local before = lastPresence
        if before and before.at >= levelAt then before = earlierPresence end
        Boundary(levelAt, before, current)
    end
    if lastPresence and now < lastPresence.at then
        earlierPresence = nil
    elseif lastPresence and now > lastPresence.at then
        earlierPresence = lastPresence
    end
    lastPresence = current
end

--------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------

local function Tick()
    if not ns.ownGUID then return end

    -- A diary entry can be in the group without a roster change announcing
    -- it: added to the diary mid-group, or resumed after a reload.
    local nearby = NearbyTest()
    ns.Sessions.Roster(ns.Roster.Members(), nearby)
    ns.Sessions.Tick(Grouped, nearby)
    ObserveNearbyZone()
    ns.Fire("SD_TOGETHER_PULSE", ns.Sessions.Current())
    -- After the sessions: someone added here joins the open one next tick.
    ns.AutoAdd.CheckGroup()
    ns.Roster.Touch()
    Observe()
end

ns._test.TogetherTick = Tick

ns.On("PLAYER_LOGIN", function()
    lastPresence, earlierPresence = nil, nil
    ns.Sessions.Resume()
    ns.Every(TICK_SECONDS, Tick)
end)

ns.On("PLAYER_LOGOUT", function()
    ns.Sessions.Flush(Grouped, NearbyTest())
    ns.Roster.Touch()
    lastPresence, earlierPresence = nil, nil
end)

--------------------------------------------------------------------------
-- During a session (SES-4)
--------------------------------------------------------------------------

ns.On("ZONE_CHANGED_NEW_AREA", function()
    ns.Sessions.Zone(NearbyTest())
    ObserveNearbyZone()
end)

local function RecordPartyQuest(questID, title, now)
    if not (ns.ownGUID and ns.db and not ns.dbReadOnly) then return end
    local outdoors = IsInInstance and ns.Plain(IsInInstance()) == false
    for guid, unit in pairs(ns.Group.Party()) do
        local visible = UnitIsVisible and ns.Plain(UnitIsVisible(unit)) == true
        ns.Interactions.Add(guid, "group_quest", { time = now, session = false,
            context = { questID = questID, title = title, groupOnly = not (outdoors and visible) or nil } })
        ns.Fire("SD_PARTY_ACTIVITY_CHANGED", guid)
    end
end

-- Your Diary counts them too, on the route (JRN-6, JRN-7): one handler
-- for each event, calling both.
ns.On("QUEST_TURNED_IN", function(_, questID, xpReward, moneyReward)
    local now = ns.Now()
    questID = ns.Plain(questID)
    if type(questID) == "number" then
        local readTitle = C_QuestLog and C_QuestLog.GetTitleForQuestID
        local title
        if readTitle then
            local ok, value = pcall(readTitle, questID)
            if ok then title = ns.Plain(value) end
        end
        local n = ns.Sessions.Quest(questID, Grouped, NearbyTest(), title)
        if n > 0 then ns.Debug("quest %s counted for %d participant(s)", tostring(questID), n) end
        RecordPartyQuest(questID, title, now)
    end
    ns.JourneyCapture.QuestTurnedIn(questID, ns.Plain(xpReward), ns.Plain(moneyReward), now)
end)

ns.On("PLAYER_LEVEL_UP", function(_, level)
    ns.Sessions.MyLevel(level, NearbyTest())
    local at = ns.JourneyCapture.LevelUp(level)
    if at then Observe(at) end
end)
