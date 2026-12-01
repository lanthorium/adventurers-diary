-- Confirm Unending Breath through the owner's successful cast and a fresh,
-- helpful aura on the intended recipient. A target name alone is not proof.
local _, ns = ...
local Favors, Journey = ns.SmallFavors, ns.Journey
local WINDOW = 4
local POINTED = { "target", "mouseover", "focus" }
local ready, pending

local function Live()
    if not ready or not ns.ownGUID or ns.dbReadOnly or not IsInInstance or ns.Plain((IsInInstance())) ~= false
        or ns.Plain(UnitAffectingCombat("player")) ~= false
        or ns.Plain(UnitIsDeadOrGhost("player")) ~= false then return end
    return Journey.Kept()
end

local function Player(unit)
    if ns.Plain(UnitExists(unit)) == true and ns.Plain(UnitIsPlayer(unit)) == true
        and UnitIsVisible and ns.Plain(UnitIsVisible(unit)) == true then
        return ns.SafeGUID(UnitGUID(unit))
    end
end

local function Allowed(guid)
    return not ns.AutoAdd.Declined(guid) and not (C_FriendList and C_FriendList.IsIgnoredByGuid
        and ns.Plain(C_FriendList.IsIgnoredByGuid(guid)) == true)
end

local function Recipient(target)
    local first, surname = ns.NormalizeName(target)
    if not first then return end
    local found, ambiguous
    local function Find(unit)
        local guid = Player(unit)
        if not guid or guid == ns.ownGUID then return end
        local a, b = ns.NameFromUnit(unit)
        if a == first and b == surname then
            if found and found ~= guid then ambiguous = true end
            found = guid
        end
    end
    ns.Units.Each(POINTED, Find)
    ns.Units.Each(ns.Units.Group(), Find)
    ns.Units.Each(ns.Units.Plates, Find)
    if not ambiguous and found and Allowed(found) then return found end
end

local function Reset()
    pending = nil
end

local function Leaving()
    ready = nil
    Reset()
end

ns.On("PLAYER_ENTERING_WORLD", Leaving)
ns.On("PLAYER_LEAVING_WORLD", Leaving)
ns.On("PLAYER_LOGOUT", Leaving)
ns.On("SD_WORLD_SETTLED", function() ready = true; Reset() end)
ns.On("PLAYER_REGEN_DISABLED", Reset)
ns.On("PLAYER_DEAD", Reset)
ns.On("ZONE_CHANGED_NEW_AREA", Reset)
ns.On("SD_SETTING_CHANGED", function(_, key) if key == "keepRoute" then Reset() end end)
ns.RegisterStore("pending small favor", function(guid)
    if not guid or (pending and pending.recipient == guid) then Reset() end
end)

ns.On("UNIT_SPELLCAST_SENT", function(_, unit, target, cast, spellID)
    if ns.Plain(unit) ~= "player" then return end
    Reset()
    cast, spellID = ns.Plain(cast), ns.Plain(spellID)
    local journey = Live()
    if not journey or spellID ~= Favors.unendingBreath or type(cast) ~= "string" or cast == "" then return end
    local recipient = Recipient(target)
    if recipient then
        pending = { journey = journey, recipient = recipient, cast = cast, spellID = spellID, sent = GetTime() }
    end
end)

local function Active()
    if not pending then return end
    local elapsed = GetTime() - pending.sent
    if pending.journey ~= Live() or elapsed < 0 or elapsed > WINDOW then return Reset() end
    return pending
end

local function Confirm(cast)
    if not (cast.succeeded and cast.recipientUnit) then return end
    Reset()
    local unit = cast.recipientUnit
    if Player(unit) ~= cast.recipient or not Allowed(cast.recipient) then return end
    local name = C_Spell and C_Spell.GetSpellName and ns.Plain(C_Spell.GetSpellName(cast.spellID))
    local where = ns.Where()
    if type(name) ~= "string" or name == "" or not where.mapID or not ns.Characters.ObserveUnit(unit) then return end
    Favors.Save(cast.journey, cast.recipient, cast.spellID, name, where)
end

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, castID, spellID)
    if ns.Plain(unit) ~= "player" then return end
    local cast = Active()
    if not cast or cast.cast ~= ns.Plain(castID) or cast.spellID ~= ns.Plain(spellID) then return end
    cast.succeeded = true
    Confirm(cast)
end)

local function Failed(_, unit, castID)
    if ns.Plain(unit) == "player" and pending and pending.cast == ns.Plain(castID) then Reset() end
end
ns.On("UNIT_SPELLCAST_FAILED", Failed)
ns.On("UNIT_SPELLCAST_INTERRUPTED", Failed)

ns.On("UNIT_AURA", function(_, unit, info)
    local cast = Active()
    unit, info = ns.Plain(unit), ns.Plain(info)
    if not cast or type(unit) ~= "string" or Player(unit) ~= cast.recipient
        or type(info) ~= "table" or ns.IsSecret(info.isFullUpdate) or info.isFullUpdate == true then return end
    local additions = ns.Plain(info.addedAuras)
    if type(additions) ~= "table" then return end
    for _, value in ipairs(additions) do
        local aura = ns.Plain(value)
        if type(aura) == "table" and ns.Plain(aura.spellId) == cast.spellID
            and ns.Plain(aura.isHelpful) == true then
            local source, id = ns.Plain(aura.sourceUnit), ns.Plain(aura.auraInstanceID)
            if type(id) == "number" and id > 0 and id < math.huge and type(source) == "string"
                and ns.SafeGUID(UnitGUID(source)) == ns.ownGUID then
                cast.recipientUnit = unit
                Confirm(cast)
                return
            end
        end
    end
end)
