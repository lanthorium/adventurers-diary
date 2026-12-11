-- Match own casts by cast GUID. A cast success identifies the spell
-- that finished. A resurrection choice and a later living player sample
-- can establish how the user returned.
local _, ns = ...
local Resurrections, Journey = ns.Resurrections, ns.Journey
local POINTED = { "target", "mouseover", "focus" }
local SPELLS = { 2006, 2008, 7328, 20484 }
-- Reincarnation's learned spell and the spell that performs the resurrection.
local REINCARNATION = { [20608] = true, [21169] = true }
local ASK_WINDOW, RETURN_WINDOW = 60, 8
local cast, pending, reincarnation
local offers = {}

local function Live()
    return not ns.dbReadOnly and Journey.Kept() or nil
end

local function Clock() return GetTime and GetTime() or ns.Now() end

local function Sender(name)
    return ns.JoinName(ns.NormalizeName(name))
end

local function Person(name, forCast)
    local first, surname = ns.NormalizeName(name)
    if not first then return end
    local guid, unit, ambiguous
    local function Compare(token)
        if ns.Plain(UnitExists(token)) ~= true then return end
        local id = ns.SafeGUID(UnitGUID(token))
        local a, b = ns.NameFromUnit(token)
        if id and id ~= ns.ownGUID and a == first and b == surname then
            if guid and id ~= guid then ambiguous = true end
            guid, unit = id, token
        end
    end
    ns.Units.Each(POINTED, Compare)
    ns.Units.Each(ns.Units.Group(), Compare)
    ns.Units.Each(ns.Units.Plates, Compare)
    if ambiguous then return end
    if not guid and forCast and surname then
        local hits
        guid, hits = ns.Characters.FindByName(first, surname)
        if hits == 0 and ns.NormalizeName(first) and not first:find("[%c%p%d]")
            and not surname:find("[%s%c%p%d]") then
            -- A cast on a released corpse can name the recipient even when
            -- the client has no player GUID for them.
            local name = ns.JoinName(first, surname)
            if C_FriendList and C_FriendList.IsIgnored and ns.Plain(C_FriendList.IsIgnored(name)) == true then
                return nil, true
            end
            return nil, nil, name
        end
    end
    if not guid or guid == ns.ownGUID then return end
    if ns.AutoAdd.Declined(guid) or (C_FriendList and C_FriendList.IsIgnoredByGuid
        and ns.Plain(C_FriendList.IsIgnoredByGuid(guid)) == true) then return nil, true end
    if not unit then return guid end
    if forCast and ns.Plain(UnitIsDeadOrGhost(unit)) ~= true then return end
    return ns.Characters.ObserveUnit(unit) and guid or nil
end

-- Use the client names of the four targeted player resurrection
-- spells so ranked versions use the same rule in every locale.
local function Resurrection(spellID)
    if type(spellID) ~= "number" then return false end
    local query = C_Spell and C_Spell.GetSpellName
    local name = query and ns.Plain(query(spellID))
    for _, base in ipairs(SPELLS) do
        if spellID == base or (type(name) == "string" and name ~= "" and name == ns.Plain(query(base))) then
            return true
        end
    end
    return false
end

ns.On("UNIT_SPELLCAST_SENT", function(_, unit, target, castID, spellID)
    if ns.Plain(unit) ~= "player" then return end
    castID, spellID, target = ns.Plain(castID), ns.Plain(spellID), ns.Plain(target)
    local j = Live()
    if not j or type(castID) ~= "string" or castID == "" or not Resurrection(spellID) then return end
    local guid, blocked, recipient = Person(target, true)
    if blocked then return end
    cast = { id = castID, spell = spellID, guid = guid, recipient = recipient, at = Clock(), journey = j }
end)

ns.On("UNIT_SPELLCAST_START", function(_, unit, castID, spellID)
    if ns.Plain(unit) ~= "player" or not cast or cast.guid or cast.recipient or cast.id ~= ns.Plain(castID)
        or cast.spell ~= ns.Plain(spellID) or cast.journey ~= Live() or not UnitSpellTargetName then return end
    local guid, blocked, recipient = Person(UnitSpellTargetName("player"), true)
    if blocked then cast = nil else cast.guid, cast.recipient = guid, recipient end
end)

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, castID, spellID)
    if ns.Plain(unit) ~= "player" or not cast or cast.id ~= ns.Plain(castID) then return end
    local finished = cast
    cast = nil
    if finished.journey == Live() and finished.spell == ns.Plain(spellID)
        and Clock() - finished.at <= 30 then
        Resurrections.Save(finished.journey, finished.guid, true, finished.recipient, finished.spell)
    end
end)

local function Failed(_, unit, castID)
    if ns.Plain(unit) == "player" and cast and cast.id == ns.Plain(castID) then cast = nil end
end
ns.On("UNIT_SPELLCAST_FAILED", Failed)
ns.On("UNIT_SPELLCAST_INTERRUPTED", Failed)

ns.On("RESURRECT_REQUEST", function(_, sender)
    pending = nil
    local j = Live()
    if not j or ns.Plain(UnitIsDeadOrGhost("player")) ~= true then return end
    local name = Sender(sender)
    local guid, blocked = Person(name)
    if blocked then return end
    local key = guid or name or false
    local proof = offers[key]
    if not proof or proof.journey ~= j then
        local record, row = Resurrections.Save(j, guid, false)
        if not record then return end
        proof = { record = record, row = row, journey = j }
        offers[key] = proof
    end
    pending = { proof = proof, name = name, at = Clock() }
end)

local function Accepted()
    local offerer = ResurrectGetOfferer and Sender(ResurrectGetOfferer())
    if pending and offerer and offerer == pending.name and Clock() - pending.at <= ASK_WINDOW
        and pending.proof.journey == Live() and ns.Plain(UnitIsDeadOrGhost("player")) == true then
        pending.accepted = Clock()
    end
end

local function ClearRecovery() pending, reincarnation = nil, nil end

local function SelfResurrect(optionType, id)
    local spell = ns.Plain(id)
    local types = Enum and Enum.SelfResurrectOptionType
    if not (types and ns.Plain(optionType) == types.Spell and REINCARNATION[spell]) then
        return ClearRecovery()
    end
    local j = Live()
    if j and ns.Plain(UnitIsDeadOrGhost("player")) == true and ns.Plain(UnitIsGhost("player")) == false then
        reincarnation = { journey = j, spell = spell, at = Clock() }
    end
end

local function Living()
    if reincarnation and ns.Plain(UnitIsGhost("player")) == true then reincarnation = nil end
    if ns.Plain(UnitIsDeadOrGhost("player")) ~= false then return end
    local accepted, selfRes = pending, reincarnation
    pending, offers, reincarnation = nil, {}, nil
    if not (accepted or selfRes) then return end
    local j, now = Live(), Clock()
    local offeredReturn = accepted and accepted.accepted and now - accepted.accepted <= RETURN_WINDOW
        and accepted.proof.journey == j
    local selfReturn = selfRes and now - selfRes.at <= RETURN_WINDOW and selfRes.journey == j
    -- If both choices preceded the same recovery, the living sample cannot credit either one.
    if offeredReturn and not selfReturn then
        Resurrections.Recovered(accepted.proof.record, accepted.proof.row)
    elseif selfReturn and not offeredReturn then
        Resurrections.Reincarnated(j, selfRes.spell)
    end
end
ns.On("PLAYER_ALIVE", Living)
ns.On("PLAYER_UNGHOST", Living)

ns.On("PLAYER_LOGIN", function()
    if type(hooksecurefunc) ~= "function" then return end
    if type(AcceptResurrect) == "function" then hooksecurefunc("AcceptResurrect", Accepted) end
    if type(DeclineResurrect) == "function" then hooksecurefunc("DeclineResurrect", function() pending = nil end) end
    for _, name in ipairs({ "RepopMe", "RetrieveCorpse", "AcceptAreaSpiritHeal" }) do
        if type(_G[name]) == "function" then hooksecurefunc(name, ClearRecovery) end
    end
    if C_DeathInfo and type(C_DeathInfo.UseSelfResurrectOption) == "function" then
        hooksecurefunc(C_DeathInfo, "UseSelfResurrectOption", SelfResurrect)
    end
end)

local function Clear()
    ClearRecovery()
    cast, offers = nil, {}
end
ns.On("PLAYER_ENTERING_WORLD", Clear)
ns.On("PLAYER_LEAVING_WORLD", Clear)
ns.On("PLAYER_DEAD", Clear)
ns.On("SD_SETTING_CHANGED", function(_, key) if key == "keepRoute" then Clear() end end)
function Resurrections.ForgetPendingNames(names)
    if cast and cast.recipient and names[cast.recipient:lower()] then cast = nil end
end

ns.RegisterStore("resurrection in progress", function(guid)
    if not guid then Clear(); return end
    if cast and cast.guid == guid then cast = nil end
    if pending and pending.proof.record.guid == guid then pending = nil end
    offers[guid] = nil
end)
