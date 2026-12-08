-- The person diary's reading layer. Select from the timeline's evidence
-- without copying history into a second store or handing it to the prose
-- as a list of activity counters.
local _, ns = ...
local Stories = {}
ns.SharedStories = Stories
local Interest = ns.StoryInterest

local providers, linkProviders, linkRows = {}, {}, {}
function Stories.Register(provider, linkedRowKinds)
    providers[#providers + 1] = provider
    if linkedRowKinds then
        linkProviders[#linkProviders + 1] = provider
        for _, kind in ipairs(linkedRowKinds) do linkRows[kind] = true end
    end
end

-- Callers supply one role-qualified receipt per action. Separate dates
-- supply spread unless the receipts belong to one observed sitting.
-- The two sources license recurrence without a frequency or duration claim.
function Stories.Recurrence(journey, receipts, checkpoint)
    local first, last, from, to
    for _, receipt in pairs(receipts or {}) do
        if checkpoint then checkpoint() end
        local at = receipt.time or receipt.t
        if not from or at < from then first, from = receipt, at end
        if not to or at > to then last, to = receipt, at end
    end
    if not from or date("%Y-%m-%d", from) == date("%Y-%m-%d", to) then return end
    local sitting = ns.Sittings.At(journey, from)
    if sitting and not sitting.inferred then
        if to <= sitting.to then return end
        local sittings = ns.Sittings.List(journey)
        -- The next heartbeat can still extend this sitting to cover the
        -- later receipt. Wait for a separate sitting or a real gap.
        if sitting == sittings[#sittings] and to - sitting.to <= ns.Sittings.GAP then return end
    end
    return { first = first, last = last, at = to }
end

local function Character(item)
    local session = item.session or item.replacing
    if session then return session.me end
    if item.visit then return item.visit.me end
    if item.match then return item.match.me end
    if item.row then return item.row.me end
    local first = item.rows and item.rows[1]
    return first and first.me
end

local function OwnMoments(item, guid, add)
    local session = item.session or item.replacing
    if not session then return end
    local function Belongs(at)
        local visit = item.visit
        return type(at) == "number" and (not visit or at >= visit.startedAt and at <= (visit.endedAt or ns.Now()))
    end
    for _, quest in ipairs(ns.Sessions.QuestTurnIns and ns.Sessions.QuestTurnIns(session, guid) or {}) do
        local title = quest.title
        if not (title and title ~= "") and C_QuestLog and C_QuestLog.GetTitleForQuestID then
            title = ns.Plain(C_QuestLog.GetTitleForQuestID(quest.questID))
        end
        if Belongs(quest.t) and quest.participants[guid] == "nearby" and type(title) == "string" and title ~= "" then
            add({ kind = "quest", at = quest.t, object = title, place = quest, role = "nearby",
                source = quest, priority = 60, contextOnly = true, recollection = false })
        end
    end
    local participant = session.participants[guid]
    for _, rare in ipairs(participant and participant.rares or {}) do
        if Belongs(rare.time) and type(rare.name) == "string" and rare.name ~= "" and type(rare.actorGUID) == "string"
            and (rare.actorGUID == guid or rare.role == "nearby") then
            add({ kind = "rare", at = rare.time, object = rare.name, source = rare, actor = rare.actorGUID,
                role = rare.actorGUID == guid and "actor" or "nearby", priority = 74,
                recollection = rare.confirmation ~= false,
                relationshipDeed = rare.actorGUID == guid and rare.confirmation ~= false and "shared" or nil })
        end
    end
end

local function ReadablePull(pull)
    return not pull.secret and type(pull.stop) == "number" and type(pull.name) == "string" and pull.name ~= ""
        and (pull.killed == true or pull.outcome == "success" or pull.outcome == "failure" or pull.signal == "encounter"
            or pull.signal == "kill" or pull.signal == "both" or pull.confirmation)
end

local function LatestPull(candidate, current)
    return not current or candidate.stop > current.stop
        or (candidate.stop == current.stop and candidate.name < current.name)
end

local function EarlierAttempt(first, next)
    return first.id and first.id == next.id and type(next.start) == "number"
        and next.start < next.stop and first.stop <= next.start
end

local function Instance(item, guid, add)
    local visit = item.visit
    local member
    for _, observed in ipairs(visit.members or {}) do
        if observed.guid == guid then member = observed; break end
    end
    if not member then return end

    local won, lost, failed = nil, nil, {}
    local prior = item.previousAttempt
    for _, pull in ipairs(visit.pulls or {}) do
        if ReadablePull(pull) then
            local result = ns.Instances.PullOutcome(pull)
            if result == "success" and LatestPull(pull, won) then won = pull end
            if result == "failure" then
                failed[#failed + 1] = pull
                if LatestPull(pull, lost) then lost = pull end
            end
        end
    end
    -- A known retry takes precedence over a later, unrelated victory.
    local retry
    if prior and prior.visit ~= visit and prior.pull and ReadablePull(prior.pull)
        and ns.Instances.PullOutcome(prior.pull) == "failure" then
        for _, pull in ipairs(visit.pulls or {}) do
            if ReadablePull(pull) and ns.Instances.PullOutcome(pull) == "success"
                and EarlierAttempt(prior.pull, pull) and LatestPull(pull, retry) then
                retry = pull
            end
        end
    end
    won = retry or won
    local pull = won or lost
    local failures, attempts = {}, 0
    if pull then
        for _, attempt in ipairs(failed) do
            if attempt == pull or EarlierAttempt(attempt, pull) then
                failures[#failures + 1], attempts = attempt, attempts + 1
            end
        end
    end
    local role = pull and ns.Instances.SharedEncounter(visit, member, pull) and "nearby" or "grouped"
    local formerBoss = not pull and visit.bossesKilled and visit.bossesKilled[#visit.bossesKilled]
    add({ kind = "visit", source = visit, member = member, role = role, at = visit.startedAt,
        object = visit.name, pull = pull, attempts = attempts, proof = failures, formerBoss = formerBoss,
        relationshipDeed = won and role == "nearby" and "shared" or nil,
        outcome = (won or formerBoss) and "success" or lost and "failure" or visit.endedAt and "unknown" or "open",
        previous = retry and prior or nil, priority = (pull or formerBoss) and 100 or 35 })

    -- A second encounter can change the account of a visit. Its outcome
    -- says nothing about whether this member was present for it.
    local setback
    if won and won.id then
        for _, attempt in ipairs(failed) do
            if attempt.id and attempt.id ~= won.id and attempt.stop > won.stop
                and (not member.joined or member.joined <= attempt.stop)
                and (not member.left or member.left >= attempt.stop) and LatestPull(attempt, setback) then
                setback = attempt
            end
        end
    end
    if setback then
        add({ kind = "visit-setback", source = setback, at = setback.stop, pull = setback,
            attempts = 1, previousVictory = won, priority = 99 })
    end
end

-- Both the tooltip and earlier-outing link read these same retained records.
function Stories.PersonRecollectionItem(owner, rows, sessions, visits, options)
    local linkedOnly, onRow = options and options.linkedOnly, options and options.onRow
    local checkpoint = options and options.checkpoint
    local item = { all = {}, linkedOnly = linkedOnly, recollectionOwner = owner, recollectionRows = rows,
        recollectionSessions = {}, recollectionVisits = {}, checkpoint = checkpoint }
    for _, row in ipairs(rows) do
        if checkpoint then checkpoint() end
        if row.me == owner and type(row.time) == "number" and (not linkedOnly or linkRows[row.type]) then
            local kind = ns.Rows.Get(row.type)
            if onRow then onRow(row, kind) end
            if row.type ~= "group_join" and not (kind.directContact or kind.structural or kind.hidden or kind.chat or kind.observed) then
                if not item.row then item.row = row
                else item.all[#item.all + 1] = { row = row } end
            end
        end
    end
    if not linkedOnly then
        for _, session in ipairs(sessions) do
            if checkpoint then checkpoint() end
            if session.me == owner then item.recollectionSessions[#item.recollectionSessions + 1] = session end
        end
    end
    for _, visit in ipairs(visits) do
        if checkpoint then checkpoint() end
        if visit.me == owner and visit.endedAt then item.recollectionVisits[#item.recollectionVisits + 1] = visit end
    end
    return item
end

local function RecollectEncounters(visit, guid, add)
    for _, member in ipairs(visit.members or {}) do
        if member.guid == guid then
            local family = visit.instanceType == "raid" and "raid" or "dungeon"
            for _, pull in ipairs(visit.pulls or {}) do
                if ReadablePull(pull) and ns.Instances.PullOutcome(pull) == "success"
                    and ns.Instances.SharedEncounter(visit, member, pull) then
                    add({ kind = "visit", relationship = family, source = visit, at = pull.stop,
                        object = visit.name, member = member, pull = pull, attempts = 0, role = "nearby",
                        outcome = "success", relationshipDeed = "shared", priority = 100, recollectionLead = true,
                        recollectionLink = { reason = "together", domain = "visits", confirmedAt = pull.confirmedAt,
                            part = pull.memorableID and "pull:" .. pull.memorableID } })
                end
            end
        end
    end
end

local function Match(item, add)
    local match = item.match
    if not (item.side == "with" or item.side == "against") then return end
    local won = ns.Matches.Won(match)
    add({ kind = "match", source = match, at = item.time, role = item.side, object = match.mapName,
        relationshipDeed = item.side == "with" and "shared" or "opposition",
        outcome = won == true and "success" or won == false and "failure"
            or ns.Matches.ObservedExit(match) and "left" or "unknown", priority = won ~= nil and 100 or 35 })
end

local LIMIT = 3
local function EarlierFact(a, b)
    if a.at ~= b.at then return a.at < b.at end
    if a.kind ~= b.kind then return a.kind < b.kind end
    local aObject, bObject = tostring(a.object or ""), tostring(b.object or "")
    if aObject ~= bObject then return aObject < bObject end
    return (a.tie or 0) < (b.tie or 0)
end

-- A span's ends are the observations, not proof of what happened
-- between them. Use named ground places only when the participant's
-- captured nearby zones also say the player was seen there.
local function QuietPlaces(item, owner, add)
    local p = item.participant
    local journey = p and p.near and p.zones and ns.Journey.For(owner)
    if not journey then return end
    local nearbyZones, first, last = {}, nil, nil
    for _, zone in ipairs(p.zones) do nearbyZones[zone] = true end
    for _, span in ipairs(p.near) do
        for _, at in ipairs(span) do
            local seg = ns.Journey.At(journey, at)
            local zone = seg and (seg.kind == "road" or seg.kind == "stop") and ns.MapName(seg.mapID)
            if zone and nearbyZones[zone] then
                local place = { zone = zone, subZone = seg.subZone, mapID = seg.mapID, source = seg, at = at }
                first = first or place
                if (place.subZone or place.zone) ~= (first.subZone or first.zone) then last = place end
            end
        end
    end
    if first then
        add({ kind = "place", source = first.source, object = first.subZone or first.zone,
            at = first.at, role = "nearby", place = first, second = last, priority = 10 })
    end
end

function Stories.Candidates(item, guid)
    if not (item and guid) then return end
    local owner = item.recollectionOwner or Character(item)
    local candidates, hasLead = {}, false
    local function Add(beat)
        if item.checkpoint then item.checkpoint() end
        if beat.source and type(beat.at) == "number" and (not item.linkedOnly or beat.recollectionLink) then
            beat.interestScore = Interest.Score(beat, guid)
            candidates[#candidates + 1] = beat
            if Interest.Automatic(beat) then hasLead = true end
        end
    end
    if not item.linkedOnly then
        if item.visit then Instance(item, guid, Add) end
        if item.match then Match(item, Add) end
        OwnMoments(item, guid, Add)
        for _, session in ipairs(item.recollectionSessions or {}) do
            if session.participants[guid].rares then
                OwnMoments({ session = session }, guid, Add)
            end
        end
    end
    for _, visit in ipairs(item.recollectionVisits or {}) do RecollectEncounters(visit, guid, Add) end
    for _, provider in ipairs(item.linkedOnly and linkProviders or providers) do provider(item, guid, owner, Add) end
    if not (item.linkedOnly or hasLead) and item.session then QuietPlaces(item, owner, Add) end
    return candidates, owner, hasLead
end

-- Providers can weigh a quiet recollection or designate an evidence-backed
-- lead. Each surface chooses how many candidates it can present.
function Stories.RecollectionCandidates(item, guid)
    local facts, owner = Stories.Candidates(item, guid)
    local candidates = {}
    for _, fact in ipairs(facts or {}) do
        if item.checkpoint then item.checkpoint() end
        local automatic = Interest.Automatic(fact)
        local weight = fact.recollectionWeight or (automatic and 4)
        if fact.recollection ~= false and weight then
            local bonus = automatic and weight >= 4
                and math.floor(Interest.RelationshipBonus(guid, fact.relationshipDeed) / 4) or 0
            candidates[#candidates + 1] = {
                fact = fact, weight = weight + bonus, lead = automatic and fact.recollectionLead,
                family = fact.recollectionFamily or fact.relationship or fact.kind,
            }
        end
    end
    return candidates, owner
end

function Stories.Plan(item, guid)
    local candidates, owner, hasLead = Stories.Candidates(item, guid)
    if not hasLead then return end

    table.sort(candidates, function(a, b)
        if Interest.Automatic(a) ~= Interest.Automatic(b) then return Interest.Automatic(a) end
        if a.interestScore ~= b.interestScore then return a.interestScore > b.interestScore end
        if a.priority ~= b.priority then return a.priority > b.priority end
        return EarlierFact(a, b)
    end)
    local beats, details, claimed, families = {}, {}, {}, {}
    local lead
    for _, beat in ipairs(candidates) do
        if not claimed[beat.source] then
            claimed[beat.source] = true
            if Interest.Automatic(beat) and #beats < LIMIT and not families[beat.kind] then
                beats[#beats + 1] = beat
                families[beat.kind] = true
                lead = lead or beat
            else
                details[#details + 1] = beat
            end
        end
    end
    table.sort(beats, EarlierFact)
    table.sort(details, EarlierFact)
    local earlier = lead.earlier
    for _, beat in ipairs(beats) do earlier = earlier or beat.earlier end
    return { kind = lead.kind, owner = owner, lead = lead, beats = beats, details = details, earlier = earlier or item.earlier }
end
