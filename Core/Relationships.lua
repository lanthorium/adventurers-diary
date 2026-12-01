-- A character's relationship with the current diary owner, read from
-- retained deeds. Party membership and confirmed presence stay separate.
local _, ns = ...
local Relationships = {}
ns.Relationships = Relationships

local MIN_QUEST_SPREAD = 30 * 60

local function NoteQuest(profile, id, title, at)
    local latest = profile.questMemory
    if type(title) == "string" and title:find("%S")
        and (not latest or at > latest.at or (at == latest.at and title < latest.title)) then
        profile.questMemory = { title = title, at = at }
    end
    if type(id) == "number" then
        local evidence = profile.quests[id]
        if evidence then
            evidence.first, evidence.last = math.min(at, evidence.first), math.max(at, evidence.last)
        else
            profile.quests[id] = { first = at, last = at }
        end
    end
end

local function SessionQuests(profile, session, guid, inParty)
    local grouped, repeats = {}, {}
    local p = session.participants[guid]
    for _, id in ipairs(p.quests or {}) do grouped[id] = true end
    local quests = ns.Sessions.QuestTurnIns(session, guid)
    for _, quest in ipairs(quests) do
        local id = quest.questID
        if id then repeats[id] = (repeats[id] or 0) + 1 end
    end
    for _, quest in ipairs(quests) do
        if quest.participants[guid] == "nearby" and type(quest.t) == "number" then
            local id = quest.questID
            -- Old participant lists kept grouped quest IDs separately from
            -- nearby moments. Only an unambiguous overlap earns credit.
            if inParty and not quest.instanceID and grouped[id] and repeats[id] == 1 then
                NoteQuest(profile, id, quest.title, quest.t)
            end
        end
    end
end

local function Latest(candidate, current)
    return not current or candidate.endedAt > current.endedAt
        or (candidate.endedAt == current.endedAt and candidate.id > current.id)
end

local function ConfirmedVisit(visit, guid)
    for _, member in ipairs(visit.members or {}) do
        if member.guid == guid then
            for _, pull in ipairs(visit.pulls or {}) do
                if not pull.secret and ns.Instances.PullOutcome(pull) == "success"
                    and ns.Instances.SharedEncounter(visit, member, pull) then return true end
            end
        end
    end
    return false
end

local function NoteActivity(profile, row, kind)
    local activity, id
    if kind.relationship then
        activity, id = kind.relationship(row)
    elseif kind.activity == "trade" then
        activity, id = "trade", row.context and row.context.tradeId
    end
    if not activity then return end
    local history = profile.activities[activity]
    if not history then
        history = { events = {}, days = {}, count = 0 }
        profile.activities[activity] = history
    end
    local key = id and "id:" .. tostring(id) or row.time
    if not history.events[key] then
        history.events[key] = true
        history.count = history.count + 1
        history.days[ns.DayStart(row.time)] = true
        history.last = math.max(history.last or 0, row.time)
    end
end

local function NoteVisit(history, visit, guid)
    history.count = history.count + 1
    if Latest(visit, history.latest) then history.latest = visit end
    if ConfirmedVisit(visit, guid) then
        history.shared = history.shared + 1
        if Latest(visit, history.latestShared) then history.latestShared = visit end
    end
end

function Relationships.For(guid, owner)
    local profile = { quests = {}, questCount = 0, partyDays = 0, activities = {},
        dungeons = { count = 0, shared = 0 }, raids = { count = 0, shared = 0 },
        matches = ns.Matches.ParticipantHistory(guid, owner),
        rows = ns.Interactions.For(guid) or {}, groupSessions = {}, moments = {} }
    local sessions, joined, party, days = ns.Sessions.For(guid), {}, {}, {}
    local buffered = ns.Sessions.BufferedJoins(guid, sessions, profile.rows)
    for _, row in ipairs(profile.rows) do
        if row.me == owner and type(row.time) == "number" then
            if row.type == "group_join" then
                local id = row.session or buffered[row]
                if id then joined[id] = true end
                if not (row.context and row.context.raid) then
                    if id then party[id] = true end
                    days[ns.DayStart(row.time)] = true
                end
            elseif row.type == "group_quest" and row.context and not (row.context.inInstance or row.context.groupOnly) then
                NoteQuest(profile, row.context.questID, row.context.title, row.time)
            else
                NoteActivity(profile, row, ns.Rows.Get(row.type))
            end
        end
    end
    for _, session in ipairs(sessions) do
        local p = session.participants[guid]
        if session.me == owner and session.source == "group" and (joined[session.id] or not p.zones) then
            profile.groupSessions[#profile.groupSessions + 1] = p
            SessionQuests(profile, session, guid, party[session.id])
        end
        if session.me == owner then
            profile.moments[#profile.moments + 1] = session
        end
    end

    local firstID, first
    for id, evidence in pairs(profile.quests) do
        profile.questCount = profile.questCount + 1
        if not first or evidence.first < first.first then firstID, first = id, evidence end
    end
    for id, evidence in pairs(profile.quests) do
        if id ~= firstID and math.max(evidence.last - first.first, first.last - evidence.first) >= MIN_QUEST_SPREAD then
            profile.questing = true
            break
        end
    end
    profile.partyDays = ns.CountKeys(days)

    for _, visit in ipairs(ns.Instances.For(guid)) do
        if visit.me == owner and visit.endedAt then
            local named = visit.name and visit.name ~= ""
            if visit.instanceType == "party" or (not visit.instanceType and named) then
                NoteVisit(profile.dungeons, visit, guid)
            elseif visit.instanceType == "raid" then
                NoteVisit(profile.raids, visit, guid)
            end
        end
    end
    return profile
end

local function HandIn(events, quests, id, at)
    if type(id) == "number" and type(at) == "number" then
        events[id .. ":" .. at] = true
        quests[id] = true
    end
end

function Relationships.PartyActivity(guid, owner)
    local totals = { kills = 0, handIns = 0, peerHandIns = 0, sharedQuests = 0, dungeonVisits = 0 }
    local mine, peer, myQuests, theirQuests = {}, {}, {}, {}
    for _, row in ipairs(ns.Interactions.For(guid) or {}) do
        local c = row.context
        if row.me == owner and c then
            if row.type == "group_kills" and type(c.count) == "number" then
                totals.kills = totals.kills + c.count
            elseif row.type == "group_quest" then
                HandIn(mine, myQuests, c.questID, row.time)
            elseif row.type == "group_peer_quest" then
                HandIn(peer, theirQuests, c.questID, c.at)
            end
        end
    end
    local j = ns.Journey.For(owner)
    if j then
        for _, row in ipairs(ns.Journey.ChapterEvidence(j)) do
            if row.kind == "partyQuestHandIn" and row.guid == guid and row.me == owner and row.nearby then
                HandIn(mine, myQuests, row.questID, row.t)
                HandIn(peer, theirQuests, row.questID, row.peerAt)
            end
        end
    end
    totals.handIns = ns.CountKeys(mine)
    totals.peerHandIns = ns.CountKeys(peer)
    for id in pairs(myQuests) do
        if theirQuests[id] then totals.sharedQuests = totals.sharedQuests + 1 end
    end
    for _, visit in ipairs(ns.Instances.For(guid)) do
        if visit.me == owner and (visit.instanceType == "party"
            or (not visit.instanceType and visit.name and visit.name ~= "")) and ConfirmedVisit(visit, guid) then
            totals.dungeonVisits = totals.dungeonVisits + 1
        end
    end
    return totals
end
