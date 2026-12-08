-- A character's relationship with the current diary owner, read from
-- retained deeds. Party membership and confirmed presence stay separate.
local _, ns = ...
local Relationships = {}
ns.Relationships = Relationships

local MIN_QUEST_SPREAD = 30 * 60

local function NoteQuest(profile, id, at, source)
    if type(id) ~= "number" then return end
    local day = ns.DayStart(at)
    profile.questDays[day] = true
    local evidence = profile.quests[id]
    if evidence then
        evidence.first, evidence.last = math.min(at, evidence.first), math.max(at, evidence.last)
    else
        profile.quests[id] = { first = at, last = at }
    end

    local zone = ns.RowZone(source)
    if zone and zone ~= "" then
        local place = profile.questPlaces[zone]
        if not place then
            place = { mapID = source.mapID, first = at, last = at, quests = {}, days = {} }
            profile.questPlaces[zone] = place
        end
        place.quests[id] = true
        place.days[day] = true
        place.first, place.last = math.min(at, place.first), math.max(at, place.last)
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
                NoteQuest(profile, id, quest.t, quest)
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
        local day = ns.DayStart(row.time)
        history.events[key] = row
        history.count = history.count + 1
        history.days[day] = true
        history.last = math.max(history.last or 0, row.time)
        if activity == "travel" and row.context and row.context.kind then
            history.modes = history.modes or {}
            local mode = row.context.kind
            history.modes[mode] = (history.modes[mode] or 0) + 1
        elseif activity == "trade" or activity == "duel" then
            local zone = ns.RowZone(row)
            if zone and zone ~= "" then
                history.places = history.places or {}
                local place = history.places[zone] or { mapID = row.mapID, first = row.time, last = row.time, count = 0, days = {} }
                place.first, place.last = math.min(place.first, row.time), math.max(place.last, row.time)
                place.count = place.count + 1
                place.days[day] = true
                if activity == "duel" then
                    place.won = place.won or (row.context.won or 0) > 0
                    place.lost = place.lost or (row.context.lost or 0) > 0
                end
                history.places[zone] = place
            end
        end
    end
end

local function NoteVisit(history, visit, guid)
    history.count = history.count + 1
    if Latest(visit, history.latest) then history.latest = visit end
    if ConfirmedVisit(visit, guid) then
        history.shared = history.shared + 1
        history.days[ns.DayStart(visit.endedAt)] = true
        if Latest(visit, history.latestShared) then history.latestShared = visit end
        if visit.name and visit.name ~= "" then
            local key = visit.instanceID or visit.name
            local place = history.places[key] or { count = 0 }
            place.count = place.count + 1
            if Latest(visit, place.latest) then place.latest = visit end
            history.places[key] = place
        end
    end
end

local MEMORY_DOMAINS = { interactions = true, sessions = true, visits = true, chapterEvidence = true, matches = true }

local function RetainedSources(guid, owner, live, checkpoint)
    local result, seen = { matches = {} }, {}
    local erased = ns.HistoryRevisions.LiveErasureCheck(owner)
    for domain, records in pairs(live) do
        local selected = {}
        result[domain] = selected
        for _, record in ipairs(records) do
            checkpoint()
            if record.me == owner and (domain ~= "chapterEvidence" or record.guid == guid) then
                local ref = ns.History.Ref(record, domain)
                if ref then seen[ref] = true end
                if not (record.hidden or ref and erased(ref)) then selected[#selected + 1] = record end
            end
        end
    end
    local past, complete = ns.History.RetainedSubject(owner, { kind = "person", id = guid },
        { domains = MEMORY_DOMAINS, skip = seen, checkpoint = checkpoint,
            hasLive = function(ref)
                local match = ref:match("^m:(%d+)$")
                return match and ns.Matches.Get(tonumber(match)) ~= nil
            end })
    for _, row in ipairs(past) do
        checkpoint()
        local record = row.record
        if row.domain == "matches" and type(record.endedAt) == "number" and ns.JourneyID(record.id)
            and not ns.Matches.Get(record.id) then
            local side = {}
            for _, subject in ipairs(row.subjects) do
                if subject.kind == "person" and subject.id == guid then side[subject.role or "listed"] = true end
            end
            if side.with ~= side.against then
                result.matches[#result.matches + 1] = { match = record, side = side.with and "with" or "against" }
            end
        elseif (row.domain == "interactions" and row.counterpart == guid)
            or (row.domain == "sessions" and record.participants and record.participants[guid])
            or (row.domain == "visits" and record.members)
            or (row.domain == "chapterEvidence" and record.guid == guid) then
            result[row.domain][#result[row.domain] + 1] = record
        end
    end
    return result, complete
end

function Relationships.For(guid, owner, checkpoint)
    local sources = {
        interactions = ns.Interactions.For(guid) or {},
        sessions = ns.Sessions.For(guid, checkpoint),
        visits = ns.Instances.For(guid, checkpoint),
    }
    local complete, matches = true, ns.Matches.ParticipantHistory(guid, owner, checkpoint)
    if checkpoint then
        local journey = ns.Journey.For(owner)
        sources.chapterEvidence = journey and ns.Journey.ChapterEvidence(journey) or {}
        sources, complete = RetainedSources(guid, owner, sources, checkpoint)
        matches = ns.Matches.AddRetainedParticipants(matches, sources.matches)
    end
    local profile = { quests = {}, questPlaces = {}, questCount = 0, questDays = {}, partyDays = 0, activities = {},
        dungeons = { count = 0, shared = 0, places = {}, days = {} },
        raids = { count = 0, shared = 0, places = {}, days = {} },
        matches = matches,
        rows = sources.interactions, groupSessions = {}, moments = {}, visits = {},
        chapterEvidence = sources.chapterEvidence, complete = complete, checkpoint = checkpoint }
    local sessions, joined, party, days = sources.sessions, {}, {}, {}
    local buffered = ns.Sessions.BufferedJoins(guid, sessions, profile.rows, checkpoint)
    for _, row in ipairs(profile.rows) do
        if checkpoint then checkpoint() end
        if row.me == owner and type(row.time) == "number" then
            if row.type == "group_join" then
                local id = row.session or buffered[row]
                if id then joined[id] = true end
                if not (row.context and row.context.raid) then
                    if id then party[id] = true end
                    days[ns.DayStart(row.time)] = true
                end
            elseif row.type == "group_quest" and row.context and not (row.context.inInstance or row.context.groupOnly) then
                NoteQuest(profile, row.context.questID, row.time, row)
            else
                NoteActivity(profile, row, ns.Rows.Get(row.type))
            end
        end
    end
    for _, session in ipairs(sessions) do
        if checkpoint then checkpoint() end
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
    profile.groupDays = days

    for _, visit in ipairs(sources.visits) do
        if checkpoint then checkpoint() end
        if visit.me == owner and visit.endedAt then
            profile.visits[#profile.visits + 1] = visit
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

-- Keep the role-qualified evidence beside the relationship profile. The
-- writer can use the same quest receipts for a single scene or a recurrence.
function Relationships.RecallEvidence(guid, owner, profile)
    local result = { quests = {}, invites = {}, questPlaces = {} }
    local journey = ns.Characters.Get(guid) and ns.Journey.For(owner)
    local actions, places = {}, {}
    local chapters = profile.chapterEvidence or journey and ns.Journey.ChapterEvidence(journey) or {}
    local checkpoint = profile.checkpoint
    for _, record in ipairs(chapters) do
        if checkpoint then checkpoint() end
        if record.guid == guid and record.me == owner and type(record.t) == "number" then
            if record.kind == "invite" and record.directContact == "in" then
                result.invites[#result.invites + 1] = record
            elseif record.kind == "partyQuestObjectives" and record.joint and record.nearby then
                local step, complete = ns.Journey.PartyQuestObjectiveFor(journey, owner, record, checkpoint)
                if complete == false then profile.complete = false end
                if step and ns.JourneyID(step.questID) then
                    local action = step.questID .. ":" .. step.cycle
                    local other = actions[action]
                    -- Conflicting receipts cannot establish an additional
                    -- completion or choose its place.
                    if other == nil then
                        actions[action] = { t = step.t, mapID = step.mapID, zone = ns.RowZone(step),
                            source = step, report = record }
                    elseif other and other.source ~= step then
                        actions[action] = false
                    end
                end
            end
        end
    end
    for action, quest in pairs(actions) do
        if checkpoint then checkpoint() end
        if not quest then
            actions[action] = nil
        else
            result.quests[#result.quests + 1] = quest
            local map = quest.mapID
            places[map] = places[map] or {}
            places[map][action] = quest
        end
    end

    local Recurrence = ns.SharedStories.Recurrence
    result.quest = Recurrence(journey, actions, checkpoint)
    for map, records in pairs(places) do
        local recurrence = Recurrence(journey, records, checkpoint)
        if recurrence then result.questPlaces[map] = recurrence end
    end
    for _, facet in ipairs({ "aid", "campfire" }) do
        local activity = profile.activities[facet]
        result[facet] = activity and Recurrence(journey, activity.events, checkpoint)
    end
    return result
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
