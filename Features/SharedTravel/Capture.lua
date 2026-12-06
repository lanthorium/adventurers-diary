-- Travel samples carry an in-memory trip identity. Nearby passengers must
-- stay close over several ticks, including while a ferry moves away from
-- the pier. No companion coordinates or unconfirmed rides are stored.
local _, ns = ...
local Journey, Travel = ns.Journey, ns.SharedTravel
local GAP = Journey.T.roadSampleGap
local MIN_SECONDS = Journey.T.tick * 2
local RANGE = { flight = 60, boat = 18, follow = 28 }
local INTERACT = { flight = 4, boat = 2, follow = 4 }
local POINTED = { "target", "focus", "mouseover" }
local VISIBLE = { visible = true }
local active, follow

local function Read(fn, ...)
    if fn then
        local ok, a, b = pcall(fn, ...)
        if ok then return ns.Plain(a), ns.Plain(b) end
    end
end

local function Close(unit, mode)
    local distance, checked = Read(UnitDistanceSquared, unit)
    if checked == true and type(distance) == "number" then
        return distance >= 0 and distance <= RANGE[mode] ^ 2
    end
    return Read(CheckInteractDistance, unit, INTERACT[mode]) == true
end

local function Allowed(guid)
    return not ns.AutoAdd.Declined(guid) and not ns.Diary.HasTag(guid, "foe")
        and Read(C_FriendList and C_FriendList.IsIgnoredByGuid, guid) ~= true
end

local function FindUnit(look)
    return ns.Units.Each(ns.Units.Group(), look) or ns.Units.Each(POINTED, look)
        or ns.Units.Each(ns.Units.Plates, look)
end

local function UnderWay(mode, unit)
    local taxi = Read(UnitOnTaxi, unit)
    if mode == "flight" then return taxi == true end
    return taxi ~= true
end

local function Advance(prior, sample, now)
    if prior and now > prior.lastAt and now - prior.lastAt <= GAP
        and (not sample or prior.firstSample.inst == sample.inst) then
        prior.lastAt, prior.count = now, prior.count + 1
        return prior
    end
    return { firstAt = now, lastAt = now, count = 1, firstSample = sample }
end

local function DistanceSq(a, b)
    local dx, dy = b.wx - a.wx, b.wy - a.wy
    return dx * dx + dy * dy
end

local function Confirmed(streak, sample, mode)
    if streak.count < 3 or streak.lastAt - streak.firstAt < MIN_SECONDS then return false end
    if mode == "flight" then return true end
    -- The player must travel farther than the width of the proximity
    -- circle. Someone standing in one place cannot remain inside it.
    return DistanceSq(streak.firstSample, sample) > (2 * RANGE[mode]) ^ 2
end

ns.On("SD_TRANSPORT_SAMPLE", function(_, journey, mode, trip, sample)
    if Journey.Kept() ~= journey or not UnitIsVisible then return end
    if not active or active.trip ~= trip then
        active = { trip = trip, streaks = {}, companions = {} }
    end
    local now, nextStreaks = sample and sample.t or ns.Now(), {}
    local function Look(unit)
        local guid = ns.PlayerGUIDFromUnit(unit, VISIBLE)
        if not guid or nextStreaks[guid] or active.companions[guid] or not Allowed(guid)
            or not UnderWay(mode, unit) or not Close(unit, mode) then return end
        local prior = active.streaks[guid]
        local streak = prior and prior.lastAt == now and prior or Advance(prior, mode == "boat" and sample or nil, now)
        nextStreaks[guid] = streak
        if Confirmed(streak, sample, mode) and ns.Characters.ObserveUnit(unit) then
            active.companions[guid] = { firstAt = streak.firstAt, lastAt = now }
        end
    end
    FindUnit(Look)
    active.streaks = nextStreaks
end)

ns.On("SD_TRANSPORT_FINISHED", function(_, journey, mode, trip, arrival)
    if not active or active.trip ~= trip then return end
    local companions = active.companions
    active = nil
    if not arrival or Journey.Kept() ~= journey then return end
    for guid in pairs(companions) do
        if not Allowed(guid) then companions[guid] = nil end
    end
    Travel.Save(journey, mode, arrival.t, companions)
end)

-- The client names the followed player at the start. Resolve that name
-- once, then use the same GUID even if the player's target changes.
ns.On("AUTOFOLLOW_BEGIN", function(_, name)
    local previous = follow
    follow = nil
    local journey, first, surname = Journey.Kept(), ns.NormalizeName(name)
    if not journey or not first or not UnitIsVisible then return end
    local found, nearby, ambiguous
    FindUnit(function(unit)
        local guid = ns.PlayerGUIDFromUnit(unit)
        if not guid then return end
        local a, b = ns.NameFromUnit(unit)
        if a ~= first or b ~= surname then return end
        if found and found ~= guid then ambiguous = true end
        found = guid
        if Read(UnitIsVisible, unit) == true and Close(unit, "follow") then nearby = true end
    end)
    if not found or ambiguous or not nearby or not Allowed(found) then return end
    if previous and previous.journey == journey and previous.guid == found then
        follow = previous
    else
        follow = { journey = journey, guid = found }
    end
end)

local function EndFollow() follow = nil end
local function BreakFollow()
    if follow then follow.streak, follow.previous = nil, nil end
end

ns.On("AUTOFOLLOW_END", EndFollow)
ns.On("PLAYER_DEAD", EndFollow)
ns.On("SD_ROAD_PAUSE", BreakFollow)
ns.On("SD_ROAD_SAMPLE", function(_, journey, sample, replayed)
    if not follow or follow.confirmed or journey ~= follow.journey or replayed then return end
    local guid = follow.guid
    if type(sample.inst) ~= "number" or (IsFlying and Read(IsFlying) ~= false)
        or (IsSwimming and Read(IsSwimming) ~= false) or not Allowed(guid) then return BreakFollow() end
    local unit = FindUnit(function(token)
        if ns.PlayerGUIDFromUnit(token, VISIBLE) == guid and Close(token, "follow") then return token end
    end)
    if not unit then return BreakFollow() end
    local previous = follow.previous
    if previous and (previous.inst ~= sample.inst or DistanceSq(previous, sample) > Journey.T.teleport ^ 2) then
        BreakFollow()
    end
    follow.previous = sample
    local streak = Advance(follow.streak, sample, sample.t)
    follow.streak = streak
    if Confirmed(streak, sample, "follow") and ns.Characters.ObserveUnit(unit) then
        Travel.Save(journey, "follow", sample.t, { [guid] = streak })
        follow.confirmed = true
        BreakFollow()
    end
end)

-- Ferries can cross a loading screen. Preserve completed observations on
-- the same trip, but a new visibility streak must begin after the screen.
ns.On("PLAYER_LEAVING_WORLD", function()
    if active then active.streaks = {} end
    EndFollow()
end)
ns.On("SD_SETTING_CHANGED", function(_, key)
    if key == "keepRoute" then
        active = nil
        EndFollow()
    end
end)
ns.RegisterStore("pending shared travel", function(guid)
    if not guid or (follow and follow.guid == guid) then EndFollow() end
    if not guid then active = nil
    elseif active then
        active.streaks[guid], active.companions[guid] = nil, nil
    end
end)
