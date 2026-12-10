-- An audience is mutually exclusive. In particular, opting out of sharing
-- with a friend cannot fall back to party or trade-partner permissions.
local _, ns = ...
local Sharing = {}
ns.Sharing = Sharing

local PARTY, FRIENDS, TRADERS = "shareWithParty", "shareWithFriends", "shareWithTradePartners"

local function Read(method, ...)
    if type(method) ~= "function" then return end
    local ok, value = pcall(method, ...)
    if ok then return ns.Plain(value) end
end

local function Friend(guid)
    if ns.Diary.HasTag(guid, "friend") then return true end
    local friends = C_FriendList
    if not friends then return false end
    local isFriend = Read(friends.IsFriend, guid)
    if isFriend == true then return true end
    -- Check the list itself for an exact match when the quick lookup misses.
    local count = Read(friends.GetNumFriends)
    if count == nil and not (friends.IsFriend or friends.GetNumFriends) then return false end
    if type(count) ~= "number" or count < 0 or count > 500 then
        if isFriend == false then return false end
        return
    end
    local complete = true
    for i = 1, count do
        local entry = Read(friends.GetFriendInfoByIndex, i)
        local friend = type(entry) == "table" and ns.SafeGUID(entry.guid)
        if friend == guid then return true end
        if not friend then complete = false end
    end
    if complete or isFriend == false then return false end
end

local function Grouped(guid)
    local count = Read(GetNumGroupMembers)
    if count == 0 then return false end
    local raid = Read(IsInRaid)
    if type(count) ~= "number" or type(raid) ~= "boolean" or count < 1 or count > (raid and 40 or 5) then return end
    local prefix, slots = raid and "raid" or "party", raid and count or count - 1
    local complete = true
    for i = 1, slots do
        local member = ns.SafeGUID(Read(UnitGUID, prefix .. i))
        if member == guid then return true end
        if not member then complete = false end
    end
    if complete then return false end
end

local function Audience(guid, party)
    if not ns.SafeGUID(guid) or guid == ns.ownGUID or ns.AutoAdd.Declined(guid)
        or (C_FriendList and Read(C_FriendList.IsIgnoredByGuid, guid) == true) then return end
    local friend = Friend(guid)
    if friend then return FRIENDS end
    if friend ~= false then return end
    if party == nil then party = Grouped(guid) end
    if party == true then return PARTY end
    if party == false then return TRADERS end
end

function Sharing.QuestEnabled()
    return ns.Setting(PARTY) == true or ns.Setting(FRIENDS) == true
end

function Sharing.QuestAllowed(guid)
    local audience = Audience(guid, true)
    return audience ~= nil and ns.Setting(audience) == true
end

function Sharing.TradeAudience(guid)
    local audience = Audience(guid)
    if audience and ns.Setting(audience) == true then return audience end
end

function Sharing.IsAudienceSetting(key)
    return key == PARTY or key == FRIENDS or key == TRADERS
end
