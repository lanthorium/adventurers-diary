-- Compose completed runs whose saved encounter order and outcomes agree.
local _, ns = ...
local Text = ns.UI.JourneyText
local L, Fmt = ns.L, ns.Fmt

local function Pulls(visit)
    local total = visit.bossTotal or ns.Dungeons.BossTotal(visit.instanceID, visit.difficultyID, visit.wing)
    local tally = visit.bossesKilled or {}
    if type(total) ~= "number" or total < 3 or #tally ~= total then return end
    local events, known = {}, {}
    for index, pull in ipairs(visit.pulls or {}) do
        local outcome = not pull.secret and ns.Instances.PullOutcome(pull)
        if outcome == "failure" then return end
        if outcome == "success" then
            if type(pull.name) ~= "string" or pull.name == "" or known[pull.name]
                or type(pull.start) ~= "number" or type(pull.stop) ~= "number"
                or pull.start < visit.startedAt or pull.start >= pull.stop or pull.stop > visit.endedAt then return end
            known[pull.name] = true
            events[#events + 1] = { kind = "boss", at = pull.stop, start = pull.start, name = pull.name,
                ref = index }
        end
    end
    if #events ~= total then return end
    table.sort(events, function(a, b) return a.at < b.at end)
    for i, beat in ipairs(events) do
        if beat.name ~= tally[i] or (i > 1 and events[i - 1].at >= beat.start) then return end
    end
    return events, total
end

local function Inside(visit, at)
    for _, span in ipairs(visit.spans or {}) do
        if span.from and span.to and span.from <= at and at < span.to then return true end
    end
end

local function Party(visit)
    local names, guids, seen, members = {}, {}, {}, {}
    for _, member in ipairs(visit.members or {}) do
        local guid = member.guid
        if guid and guid ~= visit.me and member.joined == visit.startedAt and not seen[guid]
            and type(member.first) == "string" and member.first ~= "" then
            seen[guid] = true
            members[#members + 1] = member
        end
    end
    table.sort(members, function(a, b) return a.guid < b.guid end)
    for i, member in ipairs(members) do
        names[i] = member.surname and member.surname ~= "" and
            (member.first .. " " .. member.surname) or member.first
        guids[i] = member.guid
    end
    return names, guids, members
end

local function Deaths(visit, events)
    local deaths, ids = {}, {}
    for index, death in ipairs(visit.deathLog or {}) do
        if death.guid == visit.me and type(death.time) == "number" and Inside(visit, death.time) then
            local killer = death.killer
            events[#events + 1] = { kind = "death", at = death.time, order = index,
                killer = killer and killer.source == "recap" and killer or nil, ref = ns.JourneyID(death.deathID) }
            deaths[#deaths + 1] = death
            if death.deathID then ids[death.deathID] = true end
        end
    end
    for i = 1, #(visit.spans or {}) - 1 do
        local before, after = visit.spans[i], visit.spans[i + 1]
        if before.ghost == true and before.from and before.to and after.from and before.to < after.from then
            for _, death in ipairs(deaths) do
                if before.from <= death.time and death.time <= before.to then
                    events[#events + 1] = { kind = "return", at = after.from, before = before, after = after, death = death }
                    break
                end
            end
        end
    end
    return ids
end

-- Choose sentence subjects and paragraph breaks from the ordered facts.
-- Each sentence keeps the encounters or items the locale will name.
local function Outline(events, total, ended)
    local priority = { ["return"] = 1, boss = 2, gear = 3, death = 4 }
    table.sort(events, function(a,b)
        if a.at ~= b.at then return a.at < b.at end
        if a.kind ~= b.kind then return priority[a.kind] < priority[b.kind] end
        return (a.order or 0) < (b.order or 0)
    end)
    local sentences = { { kind = "opening" } }
    local paragraphs, defeated, i = { sentences }, 0, 1
    while i <= #events do
        local event = events[i]
        local returned
        if event.kind == "return" then
            sentences = {}
            paragraphs[#paragraphs + 1] = sentences
            local nextEvent = events[i + 1]
            if nextEvent and nextEvent.kind == "boss" and type(event.after.to) == "number"
                and event.at <= nextEvent.start and nextEvent.at <= event.after.to then
                returned = event
                event, i = nextEvent, i + 1
            end
        end
        local sentence = { kind = event.kind }
        if event.kind == "boss" or event.kind == "gear" then
            local group = {}
            repeat
                group[#group + 1] = events[i]
                i = i + 1
            until returned or not events[i] or events[i].kind ~= event.kind
            sentence.group = group
            if event.kind == "boss" then
                defeated = defeated + #group
                local nextEvent = events[i]
                if returned then
                    sentence.kind, sentence.last, sentence.returned = "returnBoss", defeated == total, returned
                elseif defeated == total then
                    sentence.kind = "close"
                elseif nextEvent and nextEvent.kind == "death" and group[#group].at < nextEvent.at then
                    sentence.kind = "afterBoss"
                    sentence.death = nextEvent
                    i = i + 1
                elseif defeated == 1 then
                    sentence.kind = "firstBoss"
                end
            end
        else
            if event.kind == "death" then sentence.death = event
            else sentence.returned = event end
            i = i + 1
        end
        if sentence.death then sentence.shortly = ended - sentence.death.at <= 60 end
        sentences[#sentences + 1] = sentence
    end
    return paragraphs
end

local function ReadRun(visit, scope, journey)
    local last = visit.spans and visit.spans[#visit.spans]
    local from, to = visit.startedAt, visit.endedAt
    if scope.kind ~= "day" or (visit.instanceType ~= "party" and visit.instanceType ~= "raid")
        or (scope.me or ns.ownGUID) ~= visit.me
        or not ns.JourneyID(visit.id) or not (from and to and from < to and last and last.to == to)
        or from < scope.from or to >= scope.to or ns.Instances.Current() == visit
        or type(visit.name) ~= "string" or visit.name == "" then return end
    local events, total = Pulls(visit)
    if not events then return end
    local dead = Deaths(visit, events)
    local records = { visit }
    for index, upgrade in ipairs(ns.Journey.List(journey, "upgrades")) do
        if type(upgrade.t) == "number" and Inside(visit, upgrade.t)
            and (not upgrade.instanceID or upgrade.instanceID == visit.instanceID)
            and not upgrade.custom then
            local link = upgrade.link
            if type(link) == "string" then
                local ref, name = link:match("|H(item:%d+[%d:%-]*)|h%[(.-)%]|h")
                if name and name ~= "" then
                    events[#events + 1] = { kind = "gear", at = upgrade.t, ref = ref, name = name, order = index }
                    records[#records + 1] = upgrade
                end
            end
        end
    end
    for _, death in ipairs(ns.Journey.List(journey, "deaths")) do
        if dead[death.deathID] and not death.custom then records[#records + 1] = death end
    end
    local names, people, members
    if visit.instanceType == "party" then names, people, members = Party(visit) end
    -- The counted boss roster is the authority for calling this a full
    -- clear. The raw visit tally can include rare or optional encounters.
    local counted, expected, full = ns.DungeonRun.Bosses(visit)
    return { events = events, names = names, people = people, members = members, records = records, total = total,
        full = full and counted == total and expected == total }
end

function Text.DungeonStory(visit, scope, journey)
    local facts = ReadRun(visit, scope, journey)
    if not facts then return end
    local title = Text.Written(visit.name)
    local paragraphs = Outline(facts.events, facts.total, visit.endedAt)
    facts.entryPartyAlreadyTold = scope.partyEntry == visit
    local words, claims = Text.WriteDungeonScene(visit, title, facts, paragraphs)
    return { id = ("dungeon-story:%d"):format(visit.id), title = title, at = visit.startedAt, endAt = visit.endedAt,
        text = words, claims = claims,
        people = facts.people, records = facts.records, priority = 82, outcome = "success",
        entryPartyDetail = facts.entryPartyAlreadyTold and facts or nil, entryVisit = visit }
end

local function SharedParty(visit, prior)
    local function ObservedTogether(run, member)
        local at = member.sharedEncounterAt
        if type(at) ~= "number" or not Inside(run, at) then return end
        for _, pull in ipairs(run.pulls or {}) do
            if not pull.secret and pull.stop == at and ns.Instances.PullOutcome(pull) == "success"
                and ns.Instances.SharedEncounter(run, member, pull) then return true end
        end
    end
    local previous, priorEncounter, returnEncounter = {}
    for _, former in ipairs(prior.members or {}) do
        if former.guid ~= visit.me then
            if not (ns.SafeGUID(former.guid) and ObservedTogether(prior, former))
                or (priorEncounter and priorEncounter ~= former.sharedEncounterAt) then return false end
            previous[former.guid], priorEncounter = true, former.sharedEncounterAt
        end
    end
    for _, member in ipairs(visit.members or {}) do
        if member.guid ~= visit.me then
            if not (previous[member.guid] and ObservedTogether(visit, member))
                or (returnEncounter and returnEncounter ~= member.sharedEncounterAt) then return false end
            previous[member.guid], returnEncounter = nil, member.sharedEncounterAt
        end
    end
    return returnEncounter ~= nil and not next(previous)
end

function Text.DungeonReturn(visit, prior, scope)
    local from, to = visit.startedAt, visit.endedAt
    if not (prior and visit.me == (scope.me or ns.ownGUID) and type(to) == "number" and from < to
        and scope.from <= from and to < scope.to and type(visit.name) == "string" and visit.name ~= ""
        and #(visit.bossesKilled or {}) > 0 and (visit.deaths or 0) == 0
        and #ns.JournalMemories.EncounterNotes(visit.me, from, to + 1) == 0) then return end
    for _, pull in ipairs(visit.pulls or {}) do
        if ns.Instances.PullOutcome(pull) == "failure" then return end
    end
    for _, death in ipairs(visit.deathLog or {}) do
        if death.guid == visit.me then return end
    end

    local title = Text.Written(visit.name)
    local shared = SharedParty(visit, prior)
    local words = Fmt(shared and L["We ran %s again.##dungeon"] or L["I ran %s again.##dungeon"], title)
    local sources = {
        { record = prior, fields = { "me", "instanceID", "instanceType", "startedAt", "endedAt",
            "spans", "pulls", "deaths", "deathLog", "loot", "bossesKilled" } },
        { record = visit, fields = { "me", "instanceID", "instanceType", "startedAt", "endedAt", "name",
            "bossesKilled", "pulls", "deaths", "deathLog" } },
    }
    if shared then
        sources[#sources + 1] = { record = prior, fields = { "members" } }
        sources[#sources + 1] = { record = visit, fields = { "members", "spans" } }
    end
    local claim = Text.Narrative.Claim("instance.visited", "recorded-dungeon-return", from, words, sources,
        { visit = visit.id, previousVisit = prior.id, shared = shared })
    return { id = "dungeon-return:" .. visit.id, title = title, at = from, endAt = to, text = words,
        claims = { claim }, records = { visit }, priority = 79 }
end

-- Tell the victories that resolved in this passage. A visit can outlast a
-- passage or an edition, and its roster need not account for a full clear.
function Text.DungeonVictories(visit, phase, retry, first, entryPartyAlreadyTold)
    local from = visit.startedAt
    if not (from and ns.JourneyID(visit.id) and (visit.instanceType == "party" or visit.instanceType == "raid")
        and type(visit.name) == "string" and visit.name ~= "") then return end
    local group, seen = {}, {}
    for ref, pull in ipairs(visit.pulls or {}) do
        local outcome = not pull.secret and ns.Instances.PullOutcome(pull)
        if outcome == "failure" then return end -- the retry writer owns setbacks
        local at = pull.confirmedAt or pull.stop
        if outcome == "success" and pull ~= retry and ns.JourneyID(pull.id) and not seen[pull.id]
            and type(pull.name) == "string" and pull.name ~= ""
            and type(pull.start) == "number" and type(pull.stop) == "number"
            and from <= pull.start and pull.start <= pull.stop
            and type(at) == "number" and pull.stop <= at and phase.from <= at and at < phase.to then
            group[#group + 1] = { at = at, name = pull.name, ref = ref }
            seen[pull.id] = true
        end
    end
    if #group == 0 then return end
    table.sort(group, function(a, b)
        if a.at ~= b.at then return a.at < b.at end
        return a.ref < b.ref
    end)
    local entered = from >= phase.from
    local title = Text.Written(visit.name)
    local sentences, records, facts = {}, {}, {}
    if entered then
        sentences[1] = { kind = "recordedOpening" }
        records[1] = visit
        if first then facts.names, facts.people, facts.members = Party(visit) end
        facts.entryPartyAlreadyTold = first and entryPartyAlreadyTold
    end
    sentences[#sentences + 1] = { kind = "recordedBosses", group = group, place = not entered and title or nil }
    for _, event in ipairs(group) do records[#records + 1] = visit.pulls[event.ref] end
    local words, claims = Text.WriteDungeonScene(visit, title, facts, { sentences })
    return { id = ("dungeon-victories:%d:%d"):format(visit.id, group[1].ref), title = title,
        at = entered and from or group[1].at, endAt = group[#group].at, text = words, claims = claims,
        records = records, people = facts.people, evidence = not entered and { visit } or nil, priority = 79, outcome = "success",
        entryPartyDetail = facts.entryPartyAlreadyTold and facts or nil, entryVisit = visit }
end
