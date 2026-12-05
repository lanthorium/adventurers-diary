-- A current party member can grant one quest report. Separate prefixes keep
-- hand-in consent and compatibility independent of objective completion.
local _, ns = ...
local Journey, Evidence = ns.Journey, ns.ChapterEvidence
local REPLY_WINDOW, MATCH_WINDOW, JOINT_WINDOW = 10, 90, 20
local RETRY_DELAY = 3
local LIMIT = 24
local HAND_IN = { prefix = "SDQuest1", setting = "sharePartyQuestHandIns", kind = "partyQuestHandIn" }
local OBJECTIVES = { prefix = "SDQuestO1", setting = "sharePartyQuestObjectives", kind = "partyQuestObjectives" }
local CHANNELS = { [HAND_IN.prefix] = HAND_IN, [OBJECTIVES.prefix] = OBJECTIVES }
local sequence, rosterKey = 0, nil
local pendingStory, retryScheduled
local visible = { visible = true }

local function Read(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, result = pcall(fn, ...)
    if ok then return ns.Plain(result) end
end

local function ClearChannel(sync)
    sync.outgoing, sync.grants, sync.reports = {}, {}, {}
end

local function Clear()
    for _, sync in pairs(CHANNELS) do ClearChannel(sync) end
    pendingStory = nil
end
Clear()

local function Party()
    local count = Read(GetNumGroupMembers)
    if type(count) ~= "number" or count < 2 or count > 5 or Read(IsInRaid) ~= false then return end
    local roster, guids = {}, {}
    for i = 1, count - 1 do
        local unit = "party" .. i
        local guid = ns.PlayerGUIDFromUnit(unit)
        local first, surname = ns.NameFromUnit(unit)
        if not guid or not first or guids[guid] then return end
        guids[guid] = true
        roster[i] = { unit = unit, guid = guid, first = first, surname = surname }
    end
    return roster
end

local function CurrentParty()
    local roster, guids = Party(), {}
    for _, member in ipairs(roster or {}) do guids[#guids + 1] = member.guid end
    table.sort(guids)
    local key = roster and table.concat(guids, "/")
    if key ~= rosterKey then
        Clear()
        rosterKey = key
    end
    return roster
end

local function Active(sync)
    return ns.ownGUID and ns.db and not ns.dbReadOnly and ns.PartyQuestSharingEnabled(sync.setting)
        and (sync == HAND_IN or Read(IsInInstance) == false and Journey.Kept())
end

local function Available(sync)
    local chat = C_ChatInfo
    return sync.registered and chat
        and (not chat.AreOutgoingAddonChatMessagesRestricted or Read(chat.AreOutgoingAddonChatMessagesRestricted) == false)
        and (not chat.InChatMessagingLockdown or Read(chat.InChatMessagingLockdown) == false)
end

local function Send(sync, message, channel, target)
    if not Available(sync) then return end
    local success = Enum and Enum.SendAddonMessageResult and Enum.SendAddonMessageResult.Success or 0
    local result = Read(C_ChatInfo.SendAddonMessage, sync.prefix, message, channel, target)
    return result == true or result == success
end

local function Allowed(guid)
    return not ns.AutoAdd.Declined(guid)
        and not (C_FriendList and Read(C_FriendList.IsIgnoredByGuid, guid) == true)
end

local function Nearby(member)
    return UnitIsVisible and ns.PlayerGUIDFromUnit(member.unit, visible) == member.guid
end

local function Sender(roster, name)
    local player, realm = name:match("^([^%-]+)%-(.+)$")
    if realm and realm ~= Read(GetRealmName) and realm ~= Read(GetNormalizedRealmName) then return end
    player = player or name
    local first, surname = ns.NormalizeName(player)
    if not first then return end
    if not surname and first == ns.NameFromUnit("player") then return end
    local match
    for _, member in ipairs(roster or {}) do
        if member.first == first and (not surname or member.surname == surname) then
            if match then return end
            match = member
        end
    end
    if not match or not Allowed(match.guid) then return end
    local target = ns.JoinName(match.first, surname and match.surname)
    if player == target then return match, target end
end

local function Keep(queue, item)
    if #queue == LIMIT then table.remove(queue, 1) end
    queue[#queue + 1] = item
end

local function FindGrant(sync, token, guid, now)
    for i = #sync.grants, 1, -1 do
        local grant = sync.grants[i]
        if grant.token == token and grant.guid == guid and now - grant.received <= REPLY_WINDOW then
            return grant
        end
    end
end

local function FindOffer(sync, token, guid, now)
    for i = #sync.outgoing, 1, -1 do
        local own = sync.outgoing[i]
        local request = own.requests[token]
        if request then
            if (not request.guid or request.guid == guid) and own.allowed[guid]
                and now - request.at <= REPLY_WINDOW and now - own.at <= MATCH_WINDOW then return own end
            return
        end
    end
end

local function Attach(sync, j, report, now)
    local match, offered
    for _, own in ipairs(sync.outgoing) do
        local story = own.story
        local record = story and story.record
        if story and story.journey == j and own.near[report.guid] and record.questID == report.questID
            and record.mapID == report.mapID and now - record.t <= MATCH_WINDOW
            and math.abs(record.t - report.at) <= MATCH_WINDOW then
            if match then return end
            match, offered = record, own
        end
    end
    if not match then return end
    report.matched = true
    for _, prior in ipairs(Evidence.List(j)) do
        if prior.kind == sync.kind and prior.guid == report.guid and prior.cycle == match.cycle
            and prior.questID == match.questID and prior.t == match.t then return offered end
    end
    Evidence.Append(j, { kind = sync.kind, guid = report.guid, me = ns.ownGUID, t = match.t,
        questID = match.questID, cycle = match.cycle, title = match.title, peerAt = report.at,
        observedAt = report.received, nearby = true, joint = math.abs(match.t - report.at) <= JOINT_WINDOW },
        { mapID = match.mapID, subZone = match.subZone })
    return offered
end

local function ValidID(id)
    return type(id) == "number" and id > 0 and id < 2147483648 and id % 1 == 0
end

local function RecordReceived(member, report, now)
    for _, row in ipairs(ns.Interactions.For(member.guid) or {}) do
        local c = row.context
        if row.type == "group_peer_quest" and row.me == ns.ownGUID and c
            and c.questID == report.questID and c.at == report.at then return end
    end
    ns.Characters.ObserveUnit(member.unit)
    ns.Interactions.Add(member.guid, "group_peer_quest", { time = now, session = false,
        context = { questID = report.questID, at = report.at } })
    return true
end

ns.On("PLAYER_LOGIN", function()
    local chat = C_ChatInfo
    local codes = Enum and Enum.RegisterAddonMessagePrefixResult
    for prefix, sync in pairs(CHANNELS) do
        local result = chat and Read(chat.RegisterAddonMessagePrefix, prefix)
        sync.registered = result == true or result == (codes and codes.Success or 0)
            or result == (codes and codes.DuplicatePrefix or 1)
    end
end)

ns.On("SD_OWN_QUEST_HAND_IN_RECORDED", function(_, j, record)
    if Active(HAND_IN) and Read(IsInInstance) == false and ValidID(record.mapID) then
        pendingStory = { journey = j, record = record }
    end
end)

local function Request(sync, own, now, guid, target)
    -- A new token lets older peers grant a retry too. The earlier request
    -- keeps its own deadline so a reply already in flight still works.
    sequence = sequence + 1
    local token = ("%09d%06d"):format(math.random(1, 999999999), sequence % 1000000)
    if not Send(sync, "Q|" .. token, target and "WHISPER" or "PARTY", target) then return end
    own.requests[token] = { at = now, guid = guid }
    if guid then own.targeted[guid] = true end
end

local function TryOffer(sync, own, roster, now)
    if own.attempts >= 2 or now - own.at > MATCH_WINDOW then return end
    if sync == OBJECTIVES and own.story.journey ~= Journey.Kept() then return end
    local ready, waiting = now >= own.nextAttempt and Available(sync), false
    for _, member in ipairs(roster or {}) do
        if own.allowed[member.guid] and Allowed(member.guid) then
            if ready and (sync == HAND_IN or Nearby(member)) then
                own.attempts = own.attempts + 1
                own.nextAttempt = now + RETRY_DELAY
                Request(sync, own, now)
                return own.attempts < 2
            end
            waiting = true
        end
    end
    return waiting
end

local FlushOffers
local function ScheduleRetry()
    if retryScheduled or not (C_Timer and C_Timer.After) then return end
    retryScheduled = true
    ns.After(RETRY_DELAY, function()
        retryScheduled = nil
        FlushOffers()
    end)
end

local function Offer(sync, id, at, story)
    if not (Active(sync) and sync.registered and ValidID(id)) then return end
    local now = ns.Now()
    at = at or now
    if story and (story.record.questID ~= id or story.record.t ~= at) then story = nil end
    local party = CurrentParty()
    local previous = sync.outgoing[#sync.outgoing]
    if previous and previous.questID == id and previous.at == at then return end
    local allowed, near = {}, {}
    for _, member in ipairs(party or {}) do
        if Allowed(member.guid) then
            if story and Nearby(member) then near[member.guid] = true end
            if sync == HAND_IN or near[member.guid] then allowed[member.guid] = true end
        end
    end
    if not next(allowed) then return end
    local own = { questID = id, at = at, story = story, allowed = allowed, near = near,
        attempts = 0, nextAttempt = now, requests = {}, targeted = {} }
    Keep(sync.outgoing, own)
    if story then
        for _, report in ipairs(sync.reports) do
            if not report.matched and now - report.received <= MATCH_WINDOW then Attach(sync, story.journey, report, now) end
        end
    end
    if TryOffer(sync, own, party, now) then ScheduleRetry() end
end

-- Hand-ins still have a party-statistics path when route recording is off.
ns.On("SD_QUEST_TURNED_IN", function(_, id, _, _, at)
    local story = pendingStory
    pendingStory = nil
    Offer(HAND_IN, id, at, story)
end)

ns.On("SD_QUEST_EPISODE_OBSERVED", function(_, record)
    if record.state ~= "objectivesMet" or not ValidID(record.mapID) then return end
    local journey = Journey.Kept()
    if journey then Offer(OBJECTIVES, record.questID, record.t, { journey = journey, record = record }) end
end)

-- Share one wake-up across both queues. Chat can unlock without a combat event.
FlushOffers = function()
    local roster, now = CurrentParty(), ns.Now()
    local pending
    for _, sync in pairs(CHANNELS) do
        if Active(sync) then
            for _, own in ipairs(sync.outgoing) do
                if TryOffer(sync, own, roster, now) then pending = true end
            end
        end
    end
    if pending then ScheduleRetry() end
end

ns.On("PLAYER_REGEN_ENABLED", function()
    if #HAND_IN.outgoing + #OBJECTIVES.outgoing > 0 then ns.After(0.3, FlushOffers) end
end)

ns.On("CHAT_MSG_ADDON", function(_, prefix, message, channel, name)
    local sync = CHANNELS[ns.Plain(prefix)]
    if not sync then return end
    message, channel, name = ns.Plain(message), ns.Plain(channel), ns.Plain(name)
    if type(message) ~= "string" or #message > 52 or type(name) ~= "string" or #name > 120 then return end
    if not (Active(sync) and sync.registered) then return end
    local command, token, tail = message:match("^([QAD])|(%d+)(.*)$")
    if not token or #token > 15 then return end
    if command == "Q" and (tail ~= "" or channel ~= "PARTY"
        and not (sync == OBJECTIVES and channel == "WHISPER")) then return end
    if command ~= "Q" and channel ~= "WHISPER" then return end
    -- An outgoing restriction can start after a grant was sent. A readable,
    -- already granted report can still arrive without sending anything back.
    if command ~= "D" and not Available(sync) then return end
    local member, target = Sender(CurrentParty(), name)
    if not member or sync == OBJECTIVES and not Nearby(member) then return end
    local guid, now = member.guid, ns.Now()
    if command == "Q" then
        if FindGrant(sync, token, guid, now) then return end
        local previous = 0
        for _, grant in ipairs(sync.grants) do
            if grant.guid == guid and now - grant.received <= 2 then previous = previous + 1 end
        end
        if previous >= 4 then return end
        if Send(sync, "A|" .. token, "WHISPER", target) then
            Keep(sync.grants, { guid = guid, token = token, received = now })
        end
    elseif command == "A" then
        local own = tail == "" and FindOffer(sync, token, guid, now)
        if not own then return end
        local story = own.story
        local mapID = story and own.near[guid] and Nearby(member) and Read(IsInInstance) == false
            and story.journey == Journey.Kept() and story.record.mapID or 0
        if sync == OBJECTIVES and mapID == 0 then return end
        if Send(sync, ("D|%s|%d|%d|%d"):format(token, own.questID, own.at, mapID), "WHISPER", target) then
            own.allowed[guid] = nil
        end
    else
        local grant = FindGrant(sync, token, guid, now)
        if not grant or grant.used then return end
        local id, at, mapID = tail:match("^|(%d+)|(%d+)|(%d+)$")
        id, at, mapID = tonumber(id), tonumber(at), tonumber(mapID)
        if not (ValidID(id) and at and math.abs(now - at) <= MATCH_WINDOW
            and (ValidID(mapID) or sync == HAND_IN and mapID == 0)) then return end
        grant.used = true
        local report = { guid = guid, questID = id, mapID = mapID, at = at, received = now }
        if sync == HAND_IN and not RecordReceived(member, report, now) then return end
        local j = mapID > 0 and Nearby(member) and Read(IsInInstance) == false and Journey.Kept()
        if j then
            local own = Attach(sync, j, report, now)
            if not report.matched then Keep(sync.reports, report) end
            -- The peer could have been restricted when our first party
            -- request arrived. Their own matching report now proves they
            -- can exchange this quest; offer ours once directly.
            if sync == OBJECTIVES and own and own.allowed[guid] and not own.targeted[guid] then
                Request(sync, own, now, guid, target)
            end
        end
        if sync == HAND_IN then ns.Fire("SD_PARTY_ACTIVITY_CHANGED", guid) end
    end
end)

ns.On("GROUP_ROSTER_UPDATE", CurrentParty)
ns.On("PLAYER_ENTERING_WORLD", Clear)
ns.On("PLAYER_LEAVING_WORLD", Clear)
ns.On("SD_DIARY_CHANGED", Clear)
ns.On("SD_CLEAR_PARTY_QUESTS", function()
    Clear()
    if not ns.dbReadOnly and ns.ownGUID then ns.Interactions.ClearPartyHandIns(ns.ownGUID) end
end)
ns.On("SD_SETTING_CHANGED", function(_, key)
    if key == "keepRoute" or key == "sharePartyQuestProgress" then Clear()
    elseif key == HAND_IN.setting then
        ClearChannel(HAND_IN)
        pendingStory = nil
    elseif key == OBJECTIVES.setting then
        ClearChannel(OBJECTIVES)
    end
end)
