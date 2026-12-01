-- Item-specific drink notices describe a consumption. Plain intoxication
-- notices can also occur as someone sobers up through the same tiers.
local _, ns = ...
local Drinks, Journey = ns.SharedDrinks, ns.Journey
local WINDOW = 60
local POINTED = { "target", "mouseover", "focus" }
local stop

local function Reset() stop = nil end

local function Stationary(unit)
    return GetUnitSpeed and ns.Plain((GetUnitSpeed(unit))) == 0
end

local function AtRest()
    return IsResting and ns.Plain(IsResting()) == true
        and ns.Plain((IsInInstance())) == false and ns.Plain(UnitAffectingCombat("player")) == false
        and Stationary("player")
end

-- Resolve the exact client name against close, visible units. A known GUID
-- can disambiguate a namesake, but cannot replace evidence of proximity.
local function Find(first, surname, wanted)
    if not CheckInteractDistance or not UnitIsVisible then return end
    local guid, unit, ambiguous
    local function Look(token)
        local id = ns.PlayerGUIDFromUnit(token, { visible = true })
        if not id or (wanted and id ~= wanted) then return end
        local a, b = ns.NameFromUnit(token)
        if not a or (first and (a ~= first or b ~= surname)) then return end
        if guid and guid ~= id then ambiguous = true; return end
        guid = id
        if ns.Plain(CheckInteractDistance(token, 2)) == true and Stationary(token) then unit = token end
    end
    ns.Units.Each(POINTED, Look)
    ns.Units.Each(ns.Units.Group(), Look)
    ns.Units.Each(ns.Units.Plates, Look)
    if not ambiguous and unit then return guid, unit end
end

local function Evidence(text)
    for tier = 2, 4 do
        if ns.ReadString(_G["DRUNK_MESSAGE_ITEM_SELF" .. tier], text) then return true end
        local other = ns.ReadString(_G["DRUNK_MESSAGE_ITEM_OTHER" .. tier], text)
        if other and other[1] then return false, other[1] end
    end
end

local function Confirm(journey, guid, unit)
    if stop.rowed[guid] or ns.AutoAdd.Declined(guid)
        or (C_FriendList and C_FriendList.IsIgnoredByGuid
            and ns.Plain(C_FriendList.IsIgnoredByGuid(guid)) == true) then return end
    if not ns.Characters.ObserveUnit(unit) then return end
    stop.rowed[guid] = true
    Drinks.Save(journey, guid, stop, stop.where)
end

ns.On("CHAT_MSG_SYSTEM", function(_, message, ...)
    local text = ns.Plain(message)
    if not ns.ownGUID or type(text) ~= "string" then return end
    if not AtRest() then Reset(); return end
    local mine, name = Evidence(text)
    if mine == nil then return end
    local journey = Journey.Kept()
    if not journey then Reset(); return end
    local where, now = ns.Where(), ns.Now()
    if not where.mapID then Reset(); return end

    local guid, unit
    if not mine then
        local first, surname = ns.NormalizeName(name)
        if not first then return end
        local sender = select(11, ...)
        if ns.IsSecret(sender) then return end
        guid, unit = Find(first, surname, ns.SafeGUID(sender))
        if not guid then return end
    end

    if not stop or stop.journey ~= journey or now < stop.last or now - stop.last > WINDOW
        or not Drinks.SamePlace(stop.where, where) then
        stop = { journey = journey, where = where, heard = {}, rowed = {} }
    end
    stop.last = now
    if stop.at and now - stop.at > WINDOW then stop.at, stop.id, stop.rowed = nil, nil, {} end
    if mine then
        stop.mineAt = now
        -- Recheck each earlier drinker's current proximity. An old unit
        -- token can now point at a different person.
        local heard = {}
        for id, at in pairs(stop.heard) do
            if now - at <= WINDOW then heard[#heard + 1] = id end
        end
        table.sort(heard)
        stop.heard = {}
        for _, id in ipairs(heard) do
            local found, nearby = Find(nil, nil, id)
            if found then Confirm(journey, found, nearby) end
        end
    elseif stop.mineAt and now - stop.mineAt <= WINDOW then
        Confirm(journey, guid, unit)
    else
        for id, at in pairs(stop.heard) do
            if now - at > WINDOW then stop.heard[id] = nil end
        end
        stop.heard[guid] = now
    end
end)

ns.On("PLAYER_STARTED_MOVING", Reset)
ns.On("PLAYER_REGEN_DISABLED", Reset)
ns.On("PLAYER_UPDATE_RESTING", Reset)
ns.On("PLAYER_LEAVING_WORLD", Reset)
ns.On("PLAYER_LOGOUT", Reset)
ns.On("SD_SETTING_CHANGED", function(_, key) if key == "keepRoute" then Reset() end end)
ns.RegisterStore("pending shared drinks", Reset)
