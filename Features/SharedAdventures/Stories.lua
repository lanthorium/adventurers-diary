-- Relate the few feature records that can identify the person and their
-- part in an episode. The timeline remains the owner of its rows.
local _, ns = ...
local Stories = ns.SharedStories
local L, Fmt = ns.L, ns.Fmt

local function BestObject(items)
    local best, name, quality
    for _, item in ipairs(items or {}) do
        local title = ns.Upgrades.ItemName(item.link)
        local rank = ns.Timeline.Quality(item.link) or 0
        if title and title ~= "" and (not best or rank > quality) then
            best, name, quality = item, title, rank
        end
    end
    return best, name, quality
end

-- Both links point at the real transfer, with a known item instance.
-- Build this once per character's route version, even in a long history.
local routes = setmetatable({}, { __mode = "k" })
local function TradeLinks(owner)
    local journey = ns.Journey.For(owner)
    if not journey then return end
    local index = routes[journey]
    if index and index.version == ns.Journey.version then return index, journey end
    index = { version = ns.Journey.version, wear = {}, craft = {} }
    routes[journey] = index
    for _, rec in ipairs(ns.Upgrades.List(journey)) do
        if rec.from == "trade" and rec.tradeId and rec.itemGUID and rec.guid and not rec.custom then
            local candidates = ns.ListFor(index.wear, rec.tradeId)
            candidates[#candidates + 1] = rec
        end
    end
    for _, rec in ipairs(ns.Workmanship.List(journey)) do
        if rec.kind == "craft" and rec.tradeId and rec.itemGUID and rec.recipient and not rec.custom then
            local first = index.craft[rec.tradeId]
            if not first or rec.t < first.t then index.craft[rec.tradeId] = rec end
        end
    end
    return index, journey
end

local function Trade(row, guid, add, verify, linkedOnly)
    local c = row.context or {}
    local links, journey
    if c.tradeId then links, journey = TradeLinks(row.me) end
    local wear, title, exactCopy
    for _, candidate in ipairs(links and links.wear[c.tradeId] or {}) do
        if candidate.guid == guid and candidate.t >= row.time and not candidate.tradeTypeOnly
            and (not wear or candidate.t < wear.t) then
            local name = ns.Upgrades.ItemName(candidate.link)
            local count, incoming = ns.Upgrades.Received(c.received, candidate.key or ns.Upgrades.Key(candidate.link))
            local ref = ns.History.Ref(candidate)
            if name and count == 1 and (not incoming or incoming == candidate.itemGUID)
                and (not ref or not ns.History.IsErased(row.me, ref)) and verify(journey, candidate, row) then
                -- Older receipts can support the existing account of a trade.
                -- Only an identified copy should replace an established pattern.
                wear, title, exactCopy = candidate, name, incoming == candidate.itemGUID
            end
        end
    end
    if wear then
        add({ kind = "trade", role = "actor", at = row.time, place = row, source = row, tie = c.tradeId,
            object = title, direction = "received", wear = wear, priority = 90, relationshipDeed = "shared",
            recollectionLead = true, recollectionPatternExample = exactCopy, recollectionLink = {
                reason = "traded", domain = "interactions", support = wear, supportAt = wear.t,
                legacyInteractionKey = true },
            recollectionWords = function(fact)
                return Fmt(L["I equipped %s from our trade."], fact.object)
            end })
        return
    end
    if linkedOnly then return end
    local craft = links and links.craft[c.tradeId]
    if craft then
        local title = ns.Upgrades.ItemName(craft.link)
        if title and craft.recipient == guid and craft.tradedAt == row.time and craft.t <= row.time
            and ns.Upgrades.Received(c.given, ns.Upgrades.Key(craft.link)) >= 1 then
            add({ kind = "trade", role = "recipient", at = row.time, place = row, source = row, tie = c.tradeId,
                object = title, direction = "given", craft = craft, priority = 90, relationshipDeed = "shared" })
            return
        end
    end
    local incoming, incomingName, incomingQuality = BestObject(c.received)
    local outgoing, outgoingName, outgoingQuality = BestObject(c.given)
    if not incoming and not outgoing then return end
    local received = incoming and (not outgoing or incomingQuality >= outgoingQuality)
    local item = received and incoming or outgoing
    local quality = received and incomingQuality or outgoingQuality
    add({ kind = "trade", role = received and "actor" or "recipient", at = row.time, place = row, source = row,
        tie = c.tradeId, object = received and incomingName or outgoingName,
        direction = received and "received" or "given", count = item.count,
        priority = 65 + quality, contextOnly = quality < 3, relationshipDeed = "shared",
        recollectionWeight = quality < 3 and 3 or nil })
end

local function Row(row, guid, add, verify)
    if row.type == "trade" then
        Trade(row, guid, add, verify)
    elseif row.type == "campfire" and row.context and row.context.nearby == true then
        add({ kind = "camp", role = "nearby", at = row.time, place = row, source = row, priority = 30,
            contextOnly = true, recollectionWeight = 3 })
    elseif row.type == "pvp_kill" or row.type == "pvp_death" then
        local context = row.context or {}
        if context.probable then return end
        add({ kind = "pvp", role = "opponent", at = row.time, place = row, source = row,
            outcome = row.type == "pvp_death" and "failure" or "success",
            relationshipDeed = row.type == "pvp_death" and "harm" or not context.by and "opposition" or nil,
            actor = row.type == "pvp_death" and guid or context.by or row.me, priority = 76 })
    end
end

local function SharedQuest(item, guid, owner, add)
    local session = item.session or item.replacing
    local participant = session and session.participants[guid]
    local journey = participant and ns.Journey.For(owner)
    if not journey or not ns.Journey.ChapterEvidence then return end
    local from = math.max(session.startedAt, participant.since or 0)
    local to = math.min(session.endedAt or ns.Now(), participant.last or ns.Now())
    if item.visit then
        from = math.max(from, item.visit.startedAt)
        to = math.min(to, item.visit.endedAt or to)
    end
    for _, fact in ipairs(ns.Journey.ChapterEvidence(journey)) do
        if fact.kind == "partyQuest" and fact.state == "acceptedShare" and fact.guid == guid
            and fact.title and fact.t >= from and fact.t <= to then
            local title = ns.UI.JourneyText.Written(fact.title)
            add({ kind = "quest-share", source = fact, at = fact.t, object = title, priority = 73, recollection = false,
                title = Fmt(L["“%s”"], title), relationshipDeed = "shared",
                words = function(_, name)
                    return Fmt(L["I shared “%1$s” with %2$s, who took it on."], title, name)
                end })
        end
    end
end

-- A later party join can recall an earlier deed by that very player.
-- Both books look up the same two rows and the earlier journey occurrence.
local Text, Journey = ns.UI.JourneyText, ns.Journey
local returns = setmetatable({}, { __mode = "k" })

local function PartyJoin(row)
    return row.type == "group_join" and not (row.context and row.context.raid)
end

local function AidOccurrence(row, guid, encounters, resurrections)
    local c = row.context
    if not c then return end
    if row.type == ns.Resurrections.row then
        local rec = resurrections[c.id]
        if rec and rec.guid == guid and rec.t == row.time and (rec.given or rec.recovered)
            and rec.given == c.given and rec.recovered == c.recovered then
            return rec
        end
        return
    end
    local fight = encounters[c.encounter]
    if not fight or type(fight.started) ~= "number" or type(fight.ended) ~= "number"
        or row.time < fight.started or row.time > fight.ended then return end
    if row.type == "combat_aid_given" then
        if c.substantial or c.returned or c.recipientFell or c.action == "kill" or fight.result == "died" then
            for _, fact in ipairs(fight.aids or {}) do
                if not fact.actor and fact.recipient == guid and fact.action == c.action then return fight end
            end
        end
    elseif (row.type == ns.Witnesses.AID or row.type == ns.Witnesses.HELPED) and ns.Witnesses.Proven(c)
        and c.started == fight.started and c.ended == row.time
        and (c.substantial or c.action == "kill" or row.type == ns.Witnesses.HELPED) and c.action ~= "witness" then
        return fight
    end
end

local function Index(list)
    local byID = {}
    for _, rec in ipairs(list) do
        local id = ns.JourneyID(rec.diaryRecordID)
        if id and not rec.custom then byID[id] = rec end
    end
    return byID
end

local function DifferentOutings(journey, first, next)
    if ns.DayStart(first) ~= ns.DayStart(next) then return true end
    local before = ns.Sittings.At(journey, first)
    local after = ns.Sittings.At(journey, next)
    return before and after and before.ordinal ~= after.ordinal
end

local function AidReturns(owner, guid, journey)
    if not (journey and owner and guid) then return end
    local index = returns[journey]
    if not index or index.route ~= Journey.version or index.people ~= ns.dataVersion or index.rows ~= ns.seenVersion then
        index = { route = Journey.version, people = ns.dataVersion, rows = ns.seenVersion, byPerson = {},
            fights = Index(ns.CombatStories.List(journey)), resurrections = Index(Journey.List(journey, ns.Resurrections.list)) }
        returns[journey] = index
    end
    if index.byPerson[guid] then return index.byPerson[guid] end

    local times, events, links = {}, {}, {}
    for _, row in ipairs(ns.Interactions.For(guid) or {}) do
        if row.me == owner and type(row.time) == "number" then
            local joined = PartyJoin(row)
            local source = not joined and AidOccurrence(row, guid, index.fights, index.resurrections)
            if joined or source then
                local at = source and (source.recoveredAt or source.ended) or row.time
                if not events[at] then
                    times[#times + 1] = at
                    events[at] = {}
                end
                local event = events[at]
                if joined then
                    event.join = event.join == nil and row or false
                elseif event.aid == nil then
                    event.aid = { row = row, source = source, at = at }
                elseif event.aid and event.aid.source ~= source then
                    event.aid = false
                end
            end
        end
    end
    table.sort(times)
    local earlier
    for _, at in ipairs(times) do
        local event = events[at]
        if event.join ~= nil then
            if event.join and event.aid == nil and earlier and DifferentOutings(journey, earlier.at, at) then
                links[at] = { join = event.join, prior = earlier }
            end
            -- Another join has used up the return, or its order against
            -- simultaneous aid could not be established.
            earlier = nil
        else
            earlier = event.aid
        end
    end
    index.byPerson[guid] = links
    return links
end

local function Returned(owner, guid, at)
    local journey = owner and Journey.For(owner)
    local links = AidReturns(owner, guid, journey)
    return links and links[at], journey
end

local function ReturnID(link, guid)
    return ("aid-return:%.0f:%s"):format(link.join.time, guid)
end

local function JoinedWords(name)
    return Fmt(L["I grouped with %s."], Text.Written(name))
end

Text.RegisterLines("aid-return", { at = 73, lines = function() end,
    episodes = function(entry, journey, add)
        local owner = entry.me
        if not (owner and journey and journey == Journey.For(owner)) then return end
        for _, join in ipairs(entry.partyJoins or {}) do
            local link = Returned(owner, join.guid, join.t)
            local name = link and ns.Characters.FullName(join.guid)
            if name then
                local at, guid = join.t, join.guid
                add(Text.Story({ id = ReturnID(link, guid), at = at, title = Text.Written(name), priority = 58,
                    text = JoinedWords(name), person = guid, records = { link.join }, companyOpening = true,
                    relatedAt = link.prior.at, relatedLabel = L["Read the earlier outing"],
                    relatedAvailable = function()
                        local current, active = Returned(owner, guid, at)
                        return active == journey and current and current.join == link.join
                            and current.prior.row == link.prior.row and current.prior.source == link.prior.source
                    end }))
            end
        end
    end })

local function SharedReturn(item, guid, owner, add)
    local session = item.session
    local participant = session and session.source == "group" and session.participants[guid]
    local row = item.row
    local at = participant and participant.since or row and PartyJoin(row) and row.time
    if not at then return end
    local link = Returned(owner, guid, at)
    if not link or row and row ~= link.join or session and link.join.session and link.join.session ~= session.id then return end
    local prior = link.prior.row
    local anchor = ns.Timeline.Anchor({ kind = "row", row = prior })
    local name = anchor and ns.Characters.FullName(guid)
    if not name then return end
    add({ kind = "aid-return", source = link.join, at = at, priority = 68, title = Text.Written(name),
        recollection = false,
        earlier = { time = prior.time, anchor = anchor }, encounterRef = ReturnID(link, guid), encounterAt = at,
        words = function() return JoinedWords(name) end })
end

Stories.Register(function(item, guid, owner, add)
    local lookup
    local function Verify(journey, wear, row)
        if not lookup then lookup = ns.Upgrades.TradeSourceLookup(journey, guid, item.recollectionRows) end
        return lookup(wear, row)
    end
    local function AddRow(row)
        if not (row and row.me == owner) then return end
        if not item.linkedOnly then
            Row(row, guid, add, Verify)
        elseif row.type == "trade" then
            Trade(row, guid, add, Verify, true)
        end
    end
    if not item.linkedOnly then
        SharedReturn(item, guid, owner, add)
        SharedQuest(item, guid, owner, add)
    end
    AddRow(item.row)
    for _, child in ipairs(item.all or {}) do
        -- Runs and matches are their own episode, with their own facts.
        local row = child.row
        if row and row.me == owner and item.kind == "exchange" then SharedReturn(child, guid, owner, add) end
        AddRow(row)
    end
end, { "trade" })
