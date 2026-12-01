-- Read the activity of each local party meeting on this map. The time of
-- the map pin represents the main stretch of company, so it cannot date
-- formation. Nor can an overlapping solo quest tell us why someone joined.
local _, ns = ...
local Journey, YourDiary = ns.Journey, ns.UI.YourDiary

local RANK = { ["quest-hand-in"] = 6, ["quest-share"] = 5, ["quest-work"] = 4,
    kill = 3, ["kill-present"] = 2, place = 1 }
local HARD = { elite = true, rareelite = true, worldboss = true }
local RETRY_WINDOW = 5 * 60
local DEPARTURE_SAMPLE = 30 -- one nearby-party sample interval
local NEXT_STOP_WINDOW = 5 * 60

local function OnPlate(plate, journey, at, place)
    if place and place.instanceID then return false end
    local map, x, y
    if place then map, x, y = place.mapID, place.x, place.y end
    if map and map ~= plate.mapID then
        if ns.ZoneOf(map) ~= plate.mapID then return false end
        if x and y then x, y = ns.ProjectMapPos(map, plate.mapID, x, y) end
        map = plate.mapID
    end
    if not (map and x and y) then
        local segment
        segment, map, x, y = Journey.At(journey, at)
        if not segment or (segment.kind ~= "stop" and segment.kind ~= "road") then return false end
    end
    return map == plate.mapID and plate.At(x, y) ~= nil
end

local function MemberAt(roster, at)
    for i = #roster, 1, -1 do
        local row = roster[i]
        if row.time <= at then return row.type == "group_join", row end
    end
end

local function LocalMeetings(plate, journey, moment, person, rows, owner)
    local session, entry = moment.session, plate.entry
    local roster = {}
    for _, row in ipairs(rows) do
        if session.id and row.me == owner and row.session == session.id and type(row.time) == "number"
            and (row.type == "group_join" or row.type == "group_leave") then roster[#roster + 1] = row end
    end
    table.sort(roster, function(a, b)
        if a.time ~= b.time then return a.time < b.time end
        return a.type == "group_join" and b.type == "group_leave"
    end)
    local near = ns.Sessions.NearStretches(session, person, rows) or {}
    local function At(at, place, personalProof)
        if type(at) ~= "number" or at < entry.from or at >= entry.to then return end
        for _, span in ipairs(near) do
            if at >= span[1] and at <= span[2] then
                local grouped, join = MemberAt(roster, at)
                if (grouped or (personalProof and #roster == 0)) and OnPlate(plate, journey, at, place) then
                    return span, join
                end
                return
            end
        end
    end
    return At, near, roster
end

local function SharedQuest(held, record, guid, owner)
    for _, fact in ipairs(held) do
        if fact.guid == guid and Journey.PartyQuestHeldAt(fact, record, owner) then return true end
    end
end

local function Activity(plate, journey, guid, owner, person, rows, At)
    local entry, best = plate.entry
    local function Add(kind, name, evidenceAt, place, rank, record)
        if type(name) ~= "string" or not name:find("%S") then return end
        local span, join = At(evidenceAt, place, kind ~= "place")
        if not span then return end
        local distance = evidenceAt - math.max(span[1], join and join.time or entry.from, entry.from)
        if not best or RANK[kind] > RANK[best.kind]
            or (kind == best.kind and (distance < best.distance
                or (distance == best.distance and (evidenceAt < best.evidenceAt
                    or (evidenceAt == best.evidenceAt and name < best.name))))) then
            best = { kind = kind, name = name, rank = rank, evidenceAt = evidenceAt,
                span = span, join = join, distance = distance, record = record or place }
        end
    end

    local evidence = entry.chapterEvidence or {}
    for _, fact in ipairs(evidence) do
        if (not fact.me or fact.me == owner) and fact.guid == guid and fact.nearby then
            if fact.kind == "partyQuest" and fact.state == "acceptedShare" then
                Add("quest-share", fact.title, fact.t, fact)
            elseif fact.kind == "partyQuestHandIn" and fact.joint then
                local span, join = At(fact.t, fact, true)
                local peerSpan, peerJoin = At(fact.peerAt, fact, true)
                if span and span == peerSpan and join == peerJoin then
                    Add("quest-hand-in", fact.title, fact.t, fact)
                end
            end
        end
    end
    for _, quest in ipairs(entry.questEpisodes or {}) do
        if not quest.custom and (quest.state == "progress" or quest.state == "objectivesMet")
            and SharedQuest(evidence, quest, guid, owner) then Add("quest-work", quest.title, quest.t, quest) end
    end

    local function Difficult(fact, at)
        if HARD[fact.rank] then return true end
        if not (fact.npcID and type(at) == "number") then return false end
        for _, death in ipairs(entry.observedDeaths or {}) do
            if death.npcID == fact.npcID and death.t < at and at - death.t <= RETRY_WINDOW
                and OnPlate(plate, journey, death.t, death) then return true end
        end
        return false
    end
    for _, rare in ipairs(person.rares or {}) do
        if rare.confirmation ~= false and rare.role == "actor" and rare.actorGUID == guid then
            Add("kill", rare.name, rare.time, nil, rare.kind, rare)
        elseif rare.role == "nearby" and rare.confirmation ~= false
            and (rare.actorGUID == owner or rare.confirmation == "PARTY_KILL") then
            Add("kill-present", rare.name, rare.time, nil, rare.kind, rare)
        end
    end
    for _, row in ipairs(rows) do
        local read = row.me == owner and ns.Rows.Get(row.type).partyKill
        if read then
            local fact, at = read(row)
            if fact and Difficult(fact, at) then Add("kill", fact.name, at, row, fact.rank) end
        end
    end

    if not best then
        for _, stop in ipairs(entry.stops or {}) do
            local seg = stop.seg
            if seg.subZone and seg.from > entry.from then
                local before = Journey.At(journey, seg.from - 1)
                local first, firstJoin
                if before and before.subZone and before.subZone ~= seg.subZone then
                    first, firstJoin = At(seg.from - 1, before)
                end
                local arrival, arrivalJoin = At(seg.from, seg)
                if first and first == arrival and firstJoin == arrivalJoin then
                    Add("place", seg.subZone, seg.from, seg)
                end
            end
        end
    end
    return best
end

-- Follow a continuous outdoor road. A gap, an intervening stop, or an
-- instance door would leave the next place unconnected to the departure.
local function NextStop(journey, place, through)
    local last = place
    while last.to < through do
        local segment = Journey.At(journey, last.to + 1)
        if not segment or segment.to <= last.to then return end
        if segment.kind == "stop" then
            if segment.subZone and segment.subZone ~= "" and (segment.mapID ~= place.mapID
                or segment.subZone ~= place.subZone) then return segment end
            return
        end
        if segment.kind ~= "road" then return end
        last = segment
    end
end

local function Parting(plate, journey, story, roster, rows, owner)
    if not story.span then return end
    local lastNear = story.span[2]
    local place = Journey.At(journey, lastNear)
    if not place or place.kind ~= "stop" or not place.subZone or place.subZone == "" then return end
    for _, row in ipairs(roster) do
        if row.time > story.evidenceAt then
            if row.type ~= "group_leave" or row.time < lastNear or row.time > lastNear + DEPARTURE_SAMPLE
                or not (row.context and row.context.observed) or row.time >= plate.entry.to
                or Journey.At(journey, row.time) ~= place or not OnPlate(plate, journey, row.time, row) then return end
            local onward = NextStop(journey, place, math.min(plate.entry.to - 1, row.time + NEXT_STOP_WINDOW))
            if not onward then return end
            for _, rejoined in ipairs(rows) do
                if rejoined.type == "group_join" and rejoined.me == owner and type(rejoined.time) == "number"
                    and rejoined.time >= row.time and rejoined.time <= onward.from then return end
            end
            return { place = place.subZone, onward = onward.subZone }
        end
    end
end

local function Story(plate, journey, moment, guid, owner, rows)
    local session = moment.session
    local person = session and session.source == "group" and session.participants[guid]
    if not person then return end
    local At, near, roster = LocalMeetings(plate, journey, moment, person, rows, owner)
    local story = Activity(plate, journey, guid, owner, person, rows, At)
    local span, join
    if story then span, join = story.span, story.join end
    if join and At(join.time, join) then
        story.at, story.timing = join.time, join.context and join.context.observed and "join" or "by"
    elseif not story then
        for _, row in ipairs(roster) do
            if row.type == "group_join" and At(row.time, row) then
                story = { at = row.time, timing = row.context and row.context.observed and "join" or "by", join = row }
                break
            end
        end
    end
    if not (story and story.at) then
        -- Only date a local sighting from an actual endpoint. A clipped
        -- midpoint would date the pin rather than the company here.
        for _, localSpan in ipairs(span and { span } or near) do
            for _, at in ipairs(localSpan) do
                if At(at) then
                    story = story or {}
                    story.at, story.timing = at, "near"
                    break
                end
            end
            if story and story.at then break end
        end
    end
    if story then
        if not story.at then story.at, story.timing = story.evidenceAt, "near" end
        story.seconds = moment.seconds
        if story.kind and story.kind ~= "place" then story.parting = Parting(plate, journey, story, roster, rows, owner) end
    end
    return story
end

function YourDiary.GroupStories(plate, moments, guid, ctx)
    if not (guid and ctx and ctx.me and plate.entry) then return end
    local journey = Journey.For(ctx.me)
    if not journey then return end
    local rows = (ctx.interactions or {})[guid] or {}
    local stories = {}
    for _, moment in ipairs(moments) do
        if moment.kind == "session" then
            local story = Story(plate, journey, moment, guid, ctx.me, rows)
            if story then stories[#stories + 1] = story end
        end
    end
    table.sort(stories, function(a, b)
        local ar, br = RANK[a.kind] or 0, RANK[b.kind] or 0
        if ar ~= br then return ar > br end
        return (a.at or a.evidenceAt) < (b.at or b.evidenceAt)
    end)
    return stories[1] and stories or nil
end
