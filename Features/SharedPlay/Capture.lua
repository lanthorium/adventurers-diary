-- Built-in emotes arrive as complete, localized chat lines. Match only
-- literal client forms from CHAT_MSG_TEXT_EMOTE. Custom roleplay stays
-- ephemeral and an empty author field is fine when the GUID is readable.
local _, ns = ...
local Play, Journey = ns.SharedPlay, ns.Journey
local DIRECT_WINDOW, COMPANY_WINDOW = 20, 8
local POINTED = { "target", "mouseover", "focus" }
local own, replies, active

-- English client payloads, independent of the addon's chosen reading language.
-- Trailing punctuation is removed once before matching the whole message.
local DIRECT = {
    { "wave", "You wave at %s", "%s waves at you" },
    { "bow", "You bow before %s", "%s bows before you" },
    { "dance", "You dance with %s", "%s dances with you" },
    { "cheer", "You cheer at %s", "%s cheers at you" },
    { "salute", "You salute %s with respect", "%s salutes you with respect" },
    { "hug", "You hug %s", "%s hugs you" },
    { "highfive", "You give %s a high five", "%s gives you a high five" },
}
local COMPANY = {
    { "dance", "You burst into dance", "%s bursts into dance" },
    { "cheer", "You cheer", "%s cheers" },
    { "laugh", "You laugh", "%s laughs" },
}

local function Reset()
    own, replies, active = {}, {}, nil
end
Reset()

local function ReadFriend(check, guid)
    local fn = C_FriendList and C_FriendList[check]
    if not fn then return false end
    local ok, value = pcall(fn, guid)
    return ok and ns.Plain(value) == true
end

local function Nearby(first, surname, wanted, company)
    if not UnitIsVisible then return end
    local guid, unit, ambiguous, grouped
    local function Look(token, group)
        if ns.Plain(UnitExists(token)) ~= true then return end
        local id = ns.SafeGUID(UnitGUID(token))
        if not id or id == ns.ownGUID or (wanted and id ~= wanted) then return end
        local a, b = ns.NameFromUnit(token)
        if not a or (first and (a ~= first or b ~= surname)) then return end
        if guid and guid ~= id then ambiguous = true; return end
        guid = id
        grouped = grouped or group
        if ns.Plain(UnitIsVisible(token)) == true and (not company or (CheckInteractDistance
            and ns.Plain(CheckInteractDistance(token, 2)) == true)) then unit = token end
    end
    ns.Units.Each(POINTED, Look)
    ns.Units.Each(ns.Units.Group(), function(token) Look(token, true) end)
    ns.Units.Each(ns.Units.Plates, Look)
    if ambiguous or not unit or ns.AutoAdd.Declined(guid) or ReadFriend("IsIgnoredByGuid", guid) then return end
    if company and not (grouped or ns.Diary.HasTag(guid, "friend") or ReadFriend("IsFriend", guid)) then return end
    return guid, unit
end

local function Decode(text, mine)
    for _, form in ipairs(DIRECT) do
        local args = ns.ReadString(form[mine and 2 or 3], text)
        if args and args[1] then return form[1], "directed", ns.NormalizeName(args[1]) end
    end
    for _, form in ipairs(COMPANY) do
        if mine then
            if text == form[2] then return form[1], "company" end
        else
            local args = ns.ReadString(form[3], text)
            if args and args[1] then return form[1], "company", ns.NormalizeName(args[1]) end
        end
    end
end

local function Match(journey, cue, partner)
    local window = cue.mode == "company" and COMPANY_WINDOW or DIRECT_WINDOW
    if math.abs(cue.at - partner.at) > window or not Play.SamePlace(cue.where, partner.where) then return end
    local guid, unit = Nearby(nil, nil, partner.guid, cue.mode == "company")
    if guid and ns.Characters.ObserveUnit(unit) then
        Play.Save(journey, cue, partner, guid)
        return true
    end
end

ns.OnChat("CHAT_MSG_TEXT_EMOTE", function(message, _, sender)
    local text = ns.Plain(message)
    if not sender or not ns.ownGUID or type(text) ~= "string" then return end
    local locale = GetLocale()
    if locale ~= "enUS" and locale ~= "enGB" then return end
    local player = sender == ns.ownGUID
    local kind, mode, first, surname = Decode((text:gsub("[.!]$", "")), player)
    if not kind then return end
    local journey = Journey.Kept()
    if not journey or ns.InBattleground() then return end
    if active ~= journey then Reset(); active = journey end
    local where, now = ns.Where(), ns.Now()
    if not (where.mapID or where.instanceID) then return end
    local guid
    if not player or mode == "directed" then
        if not first then return end
        guid = Nearby(first, surname, not player and sender or nil, mode == "company")
        if not guid then return end
    end

    for key, cue in pairs(own) do
        if cue.at > now or cue.at < now - DIRECT_WINDOW then own[key] = nil end
    end
    for key, cue in pairs(replies) do
        if cue.at > now or cue.at < now - DIRECT_WINDOW then replies[key] = nil end
    end
    local group = mode .. ":" .. kind
    local key = mode == "directed" and (group .. ":" .. guid) or group
    local cue = { kind = kind, mode = mode, at = now, where = where, guid = guid, key = key,
        spot = player and Journey.Spot(where, true) or nil }
    if player then
        own[key] = cue
        local pending = {}
        for id, partner in pairs(replies) do
            if partner.key == key then pending[#pending + 1] = id end
        end
        table.sort(pending)
        for _, id in ipairs(pending) do
            if Match(journey, cue, replies[id]) then replies[id] = nil end
        end
    else
        local id = group .. ":" .. guid
        if own[key] and Match(journey, own[key], cue) then replies[id] = nil
        else replies[id] = cue end
    end
end)

ns.On("PLAYER_LEAVING_WORLD", Reset)
ns.On("PLAYER_ENTERING_WORLD", Reset)
ns.On("ZONE_CHANGED_NEW_AREA", Reset)
ns.On("SD_SETTING_CHANGED", function(_, key) if key == "keepRoute" then Reset() end end)
ns.RegisterStore("pending shared play", Reset)
