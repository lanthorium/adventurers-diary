-- Listen at the point a client actually exposes the evidence. Invitations
-- identify only the incoming sender. Quest membership is a positive
-- sample from a visible party token, distinct from somebody's completion.
local _, ns = ...
local Journey, Evidence = ns.Journey, ns.ChapterEvidence
local Visible = { visible = true }
local SHARE_WINDOW = 120
local pending = {}

local function Read(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, value = pcall(fn, ...)
    if ok then return ns.Plain(value) end
end

local function Label(value, limit)
    return ns.Diary.Clean(ns.Plain(value), limit)
end

local function ID(value)
    value = ns.Plain(value)
    if type(value) == "number" and value > 0 and value < math.huge and value % 1 == 0 then return value end
end

local function Place()
    local where = ns.Where()
    where.zone, where.subZone = Label(where.zone, 120), Label(where.subZone, 120)
    if where.mapID or where.zone then return where end
end

local function Live()
    if ns.dbReadOnly then return end
    return Journey.Kept()
end

local function Excluded(guid)
    return ns.AutoAdd.Declined(guid) or (C_FriendList and Read(C_FriendList.IsIgnoredByGuid, guid) == true)
end

local function Friend(guid)
    local list = C_FriendList
    local count = list and ID(Read(list.GetNumFriends))
    if not count or count > 500 then return end
    for i = 1, count do
        local info = Read(list.GetFriendInfoByIndex, i)
        if type(info) == "table" and ns.SafeGUID(info.guid) == guid then return true end
    end
end

ns.On("PARTY_INVITE_REQUEST", function(_, name, _, _, _, _, _, inviterGUID)
    local j = Live()
    local guid = ns.SafeGUID(inviterGUID)
    if not j or not guid or guid == ns.ownGUID or not Label(name, 120) or Excluded(guid) then return end
    local first, surname = ns.NormalizeName(name)
    if not first then return end
    ns.Characters.Observe(guid, { first = first, surname = surname })
    Evidence.Append(j, { kind = "invite", t = ns.Now(), guid = guid, me = ns.ownGUID,
        directContact = "in", friend = Friend(guid) }, Place() or {})
end)

local function DialogueGiver()
    for _, unit in ipairs({ "questnpc", "npc" }) do
        if Read(UnitExists, unit) == true and Read(UnitIsPlayer, unit) == false then
            local guid = Read(UnitGUID, unit)
            local npcID = ns.NpcID(guid)
            local name = Label(Read(UnitName, unit), 120)
            if name and npcID then return name, npcID end
        end
    end
end

ns.On("QUEST_DETAIL", function()
    local j, id = Live(), ID(Read(GetQuestID))
    if not (j and id) then return end
    local where = Place()
    local title = Label(Read(GetTitleText), 180)
    if not (where and title) then return end
    local giver, npcID = DialogueGiver()
    Evidence.Append(j, { kind = "dialogue", questID = id, title = title, t = ns.Now(),
        giver = giver, npcID = npcID, objective = Label(Read(GetObjectiveText), 384) }, where)
end)

local function InParty()
    return Read(IsInGroup) == true and Read(IsInRaid) == false
end

local function PartyQuest(j, id, title, cycle, step)
    local query = C_QuestLog and C_QuestLog.IsUnitOnQuest
    if not j or not query or not InParty() or not UnitIsVisible then return end
    local where = Place()
    if not where then return end
    ns.Units.Each(ns.Units.Group(), function(unit)
        local guid = ns.PlayerGUIDFromUnit(unit, Visible)
        if guid and not Excluded(guid) and Read(query, unit, id) == true then
            ns.Characters.ObserveUnit(unit)
            Evidence.Append(j, { kind = "partyQuest", state = "held", t = step and step.t or ns.Now(), questID = id,
                title = title, cycle = cycle, guid = guid, nearby = true, me = ns.ownGUID,
                step = step and step.diaryRecordID }, where)
        end
    end)
end

ns.On("SD_QUEST_EPISODE_OBSERVED", function(_, rec, contributors)
    local j = Live()
    if not j then return end
    local work = rec.state == "progress" or rec.state == "objectivesMet"
    if work and rec.mapID and contributors then
        for guid, at in pairs(contributors) do
            if not Excluded(guid) then
                Evidence.Append(j, { kind = "partyQuestWork", state = "helped", t = rec.t, actionAt = at,
                    questID = rec.questID, title = rec.title, cycle = rec.cycle, guid = guid,
                    me = ns.ownGUID, step = rec.diaryRecordID }, rec)
            end
        end
    end
    PartyQuest(j, rec.questID, rec.title, rec.cycle, work and rec or nil)
end)

local function BeforeTurnIn()
    local j, id = Live(), ID(Read(GetQuestID))
    if not (j and id) then return end
    local cycle = j.openQuests and j.openQuests[id]
    -- Progress and reward screens still have the quest in the player's
    -- log. Its party state may disappear by the confirmed hand-in event.
    if cycle then PartyQuest(j, id, cycle.title, cycle.id) end
end

ns.On("QUEST_PROGRESS", BeforeTurnIn)
ns.On("QUEST_COMPLETE", BeforeTurnIn)

local function QuestShare(index)
    local j = Live()
    index = ID(index)
    if not j or not index or not InParty() or not C_QuestLog then return end
    local info = Read(C_QuestLog.GetInfo, index)
    local id = type(info) == "table" and ID(info.questID)
    if not id then return end
    local now, members = ns.Now(), {}
    for quest, share in pairs(pending) do
        if now - share.t > SHARE_WINDOW or share.journey ~= j then pending[quest] = nil end
    end
    -- A reply names a party member, but doesn't identify the quest. Keep
    -- all still-possible shares so a second one makes the reply ambiguous.
    ns.Units.Each(ns.Units.Group(), function(unit)
        local guid = ns.PlayerGUIDFromUnit(unit)
        if guid then members[guid] = true end
    end)
    local cycle = j.openQuests and j.openQuests[id]
    local cycleID = cycle and cycle.id
    local earlier = pending[id]
    -- If this quest was shared twice across an abandonment, the reply
    -- can establish the quest but cannot identify the player's own cycle.
    local ambiguous = earlier and (earlier.ambiguous or earlier.cycle ~= cycleID)
    pending[id] = { journey = j, t = now, members = members, title = Label(info.title, 180),
        cycle = not ambiguous and cycleID or nil, ambiguous = ambiguous }
end

ns.On("PLAYER_LOGIN", function()
    if type(hooksecurefunc) == "function" and type(QuestLogPushQuest) == "function" then
        hooksecurefunc("QuestLogPushQuest", QuestShare)
    end
end)

local function AcceptedBy(text)
    local format = ns.Plain(ERR_QUEST_PUSH_ACCEPTED_S)
    if type(text) ~= "string" or type(format) ~= "string" then return end
    local from, to = format:find("%%[%d%$]*s")
    if not from or format:find("%%[%d%$]*s", to + 1) then return end
    local before, after = format:sub(1, from - 1), format:sub(to + 1)
    if #text <= #before + #after or text:sub(1, #before) ~= before
        or (#after > 0 and text:sub(-#after) ~= after) then return end
    return Label(text:sub(#before + 1, #text - #after), 120)
end

ns.On("CHAT_MSG_SYSTEM", function(_, text)
    if not next(pending) then return end
    local name = AcceptedBy(ns.Plain(text))
    local j = name and Live()
    if not j or not InParty() then return end
    local first, surname = ns.NormalizeName(name)
    if not first then return end
    local count = ID(Read(GetNumGroupMembers))
    if not count or count < 2 or count > 5 then return end
    local member, near, hits, readable = nil, nil, 0, 0
    ns.Units.Each(ns.Units.Group(), function(unit)
        local guid = ns.PlayerGUIDFromUnit(unit)
        if not guid then return end
        local record = ns.Characters.ObserveUnit(unit)
        if not record then return end
        local f, s = ns.NormalizeName(Read(UnitName, unit))
        if not f then return end
        readable = readable + 1
        -- UnitName may put the Forever surname in its second return.
        local knownFirst, knownSurname = ns.Characters.Name(guid)
        if knownFirst == f and not s then s = knownSurname end
        if f == first and (not surname or s == surname) then
            hits = hits + 1
            member, near = guid, UnitIsVisible and ns.PlayerGUIDFromUnit(unit, Visible) == guid or nil
        end
    end)
    if readable ~= count - 1 or hits ~= 1 or Excluded(member) then return end
    local id, match, now = nil, nil, ns.Now()
    for quest, share in pairs(pending) do
        if share.journey == j and now - share.t <= SHARE_WINDOW and share.members[member] then
            if match then return end
            id, match = quest, share
        end
    end
    local where = match and Place()
    if where then
        match.members[member] = nil
        Evidence.Append(j, { kind = "partyQuest", state = "acceptedShare", t = now, questID = id,
            title = match.title, cycle = match.cycle, guid = member, nearby = near }, where)
    end
end)

local function Clear()
    pending = {}
end

ns.On("PLAYER_LEAVING_WORLD", Clear)
ns.On("SD_SETTING_CHANGED", function(_, key)
    if key == "keepRoute" then Clear() end
end)
ns.RegisterStore("quest share observation", function(guid)
    if not guid then return Clear() end
    for _, share in pairs(pending) do share.members[guid] = nil end
end)
