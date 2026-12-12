-- The ends of several logged steps belong to one quest, wherever they
-- were observed. Give an outing one account of that cycle, with a return
-- to its earlier beginning when the reader can still open it.
local _, ns = ...
local Text, Quests = ns.UI.JourneyText, ns.Quests
local L, Fmt = ns.L, ns.Fmt

local WORDS = {
    accepted = L["I took on “%s”."],
    progress = L["I made progress on “%s”."],
    objectivesMet = L["I finished the objectives for “%s”."],
    turnedIn = L["I turned in “%s”."],
    failed = L["I failed “%s”."],
    unknown = L["“%s” was no longer in my quest log."],
}

local PREDICATES = { accepted = "quest.accepted", progress = "quest.progressed", objectivesMet = "quest.objectives-met",
    turnedIn = "quest.turned-in", failed = "quest.failed", unknown = "quest.left-log" }

local function QuestClaim(record, words, form, place, unit, recipient)
    local fields = { "questID", "cycle", "state", "title", "t" }
    local objective = record.state == "objectivesMet"
    if place or objective then fields[6], fields[7] = "mapID", "subZone" end
    if recipient then
        fields[#fields + 1] = "handInNpcID"
        fields[#fields + 1] = "handInNpcName"
    end
    if record.retryCount then fields[#fields + 1] = "retryCount" end
    return Text.Narrative.Claim(PREDICATES[record.state], form, record.t, words, { { record = record, fields = fields } },
        { quest = record.questID, cycle = record.cycle, map = (place or objective) and record.mapID,
            subzone = place and not objective and record.subZone or nil,
            npc = recipient and record.handInNpcID or nil }, unit)
end

local function RetryDetail(record, title)
    if not (record.retryCount and title) or record.custom or record.customOf or record.inserted then return end
    local words = ns.Plural(record.retryCount, L["%1$s, %2$d retry|%1$s, %2$d retries##plural"],
        Fmt(L["“%s”"], title), record.retryCount)
    return words, Text.Narrative.Claim("quest.retry-count", "recorded-quest-retries", record.t, words,
        { { record = record, fields = { "questID", "cycle", "state", "title", "retryCount", "t" } } },
        { quest = record.questID, cycle = record.cycle, count = record.retryCount })
end

local function RetryEnding(title, place, recipient)
    if recipient then
        return place and Text.Capital(Fmt(L["%1$s, I came back to “%2$s” and handed it in to %3$s.##zone"], place, title, recipient))
            or Fmt(L["I came back to “%1$s” and handed it in to %2$s."], title, recipient)
    end
    return place and Text.Capital(Fmt(L["%1$s, I came back to “%2$s” and turned it in.##zone"], place, title))
        or Fmt(L["I came back to “%s” and turned it in."], title)
end

local function Recipient(record)
    if record.state == "turnedIn" and type(record.handInNpcID) == "number" and record.handInNpcID > 0
        and type(record.handInNpcName) == "string" and record.handInNpcName ~= "" then
        return Text.Written(record.handInNpcName)
    end
end

function Text.NamedQuestHandIn(record, titles, place)
    local recipient = Recipient(record)
    if not recipient then return end
    return place and Fmt(L["I handed in %1$s to %2$s %3$s.##zone"], titles, recipient, place)
        or Fmt(L["I handed in %1$s to %2$s."], titles, recipient)
end

function Text.NamedQuestHandInClaim(record, words, place, unit)
    return QuestClaim(record, words, "hand-in-to-recorded-npc", place, unit, true)
end

local function EpisodesOf(entry)
    local byCycle, episodes = {}, {}
    for _, record in ipairs(entry.questEpisodes or {}) do
        local cycle = ns.JourneyID(record.cycle)
        local cycles = cycle and record.questID and ns.ListFor(byCycle, record.questID)
        local episode = cycles and cycles[cycle]
        if not episode then
            episode = { records = {} }
            if cycles then cycles[cycle] = episode end
            episodes[#episodes + 1] = episode
        end
        episode.records[#episode.records + 1] = record
        episode.current = record
        if record.state == "accepted" then episode.start = record end
        if record.state == "objectivesMet" then episode.metObjectives = record end
    end
    return episodes
end

local function Curated(entry, record)
    if not record.curated then return end
    for _, finale in ipairs(entry.finales or {}) do
        if finale.questID == record.questID and record.t >= finale.t and record.t - finale.t <= 1 then return finale end
    end
end

local function Sentence(episode, handInPlace)
    local record = episode.current
    local template = WORDS[record.state]
    if not template or not record.title then return end
    local title = Text.Written(record.title)
    local recipient, words = Recipient(record)
    if recipient and episode.start then
        words = handInPlace and Fmt(L["I took on “%1$s” and handed it in to %2$s %3$s.##zone"], title, recipient, handInPlace)
            or Fmt(L["I took on “%1$s” and handed it in to %2$s."], title, recipient)
    elseif recipient then
        words = Text.NamedQuestHandIn(record, Fmt(L["“%s”"], title), handInPlace)
    elseif handInPlace then
        template = episode.start and L["I took on “%1$s” and turned it in %2$s.##zone"]
            or L["I turned in “%1$s” %2$s.##zone"]
    elseif record.state == "turnedIn" and episode.start then
        template = L["I took on “%s” and turned it in."]
    elseif record.state == "unknown" and episode.start then
        template = L["I took on “%s”. Later it was gone from my quest log."]
    elseif record.state == "accepted" and record.retryCount and not (record.custom or record.customOf or record.inserted) then
        template = L["I took on “%s” again."]
    end
    words = words or Fmt(template, title, handInPlace)
    local start = episode.start
    if start and (record.state == "turnedIn" or record.state == "unknown") then
        if start.t < record.t and start.title == record.title then
            local unit = {}
            return words, {
                QuestClaim(start, words, "recorded-quest-acceptance", nil, unit),
                QuestClaim(record, words, "recorded-quest-milestone", handInPlace, unit, recipient),
            }
        end
        return words
    end
    return words, { QuestClaim(record, words, "recorded-quest-milestone", handInPlace, nil, recipient) }
end

local function Landmark(entry, record)
    if entry.kind == "day" and record.mapID and record.subZone and record.subZone ~= ""
        and record.subZone ~= Text.MapName(record.mapID) then
        return Text.Narrative.Place(record)
    end
end

local function ObjectivesLine(title, place, handInFollows)
    if handInFollows then
        return place and Fmt(L["I finished the work for %1$s %2$s.##zone"], Fmt(L["“%s”"], title), place)
            or Fmt(L["I finished the work for “%s”."], title)
    end
    return place and Text.Capital(Fmt(L["%1$s, I was ready to turn in “%2$s”.##zone"], place, title))
        or Fmt(L["I was ready to turn in “%s”."], title)
end

function Text.LastQuestItem(item, need)
    item = item:lower()
    return need > 1 and not (item:match("^the ") or item:match("^an? "))
end

local function ItemPlace(entry, journey, record, reading)
    local place = Landmark(entry, record)
    if not place or type(reading.from) ~= "number" or reading.from > record.t
        or reading.mapID ~= record.mapID then return end
    local function Here(source)
        return source and source.mapID == record.mapID and source.subZone == record.subZone
    end
    local segment = ns.Journey.At(journey, reading.from)
    if Here(segment) and segment.kind == "stop" and segment.to >= record.t then
        return place, { record = segment, fields = { "kind", "from", "to", "mapID", "subZone" } }
    end
    -- The earlier reading can be inside the named fight and the new
    -- quest count arrive just after it. Both readings must fit that span.
    local settleSeconds = 3
    for _, fight in ipairs(entry.combatEncounters or {}) do
        if Here(fight) and fight.started and fight.ended and fight.started <= reading.from
            and reading.from <= fight.ended and record.t <= fight.ended + settleSeconds then
            return place, { record = fight, fields = { "started", "ended", "mapID", "subZone" } }
        end
    end
end

function Text.FinalQuestItem(entry, journey, record)
    local change, observation = Quests.FinalItem(journey, record)
    if not change or not record.title then return end
    local item, title = Text.Written(change.key), Text.Written(record.title)
    if item == "" or title == "" then return end
    local place, location = ItemPlace(entry, journey, record, observation)
    local last = Text.LastQuestItem(item, change.need)
    local sources = {
        { record = record, fields = { "questID", "cycle", "t", "state", "title" } },
        { record = observation, collection = "changes", match = { index = change.index },
            fields = { "$record.questID", "$record.cycle", "$record.t", "kind", "key", "from", "to", "need", "done", "wasDone" } },
    }
    if location then
        sources[1].fields[6], sources[1].fields[7] = "mapID", "subZone"
        sources[2].fields[11], sources[2].fields[12] = "$record.from", "$record.mapID"
        sources[3] = location
    end
    local function Reading(where)
        local template = where and (last and L["I collected the last %1$s I needed for “%2$s” %3$s.##zone"]
            or L["I collected %1$s for “%2$s” %3$s.##zone"])
            or (last and L["I collected the last %1$s I needed for “%2$s”."] or L["I collected %1$s for “%2$s”."])
        local words = Fmt(template, item, title, where)
        local form = not where and place and "final-item-at-established-place" or "recorded-final-item"
        return words, { Text.Narrative.Claim("quest.objectives-met", form, record.t, words, sources,
            { quest = record.questID, cycle = record.cycle, item = change.key,
                map = place and record.mapID, subzone = place and record.subZone }) }
    end
    local words, claims = Reading(place)
    local stop = location and location.record
    local scene = stop and stop.kind == "stop"
        and { record = record, stop = stop, withoutPlace = Reading }
    return words, claims, scene, { item = item, place = place, last = last, index = change.index, need = change.need }
end

local function CountedGain(change)
    return type(change) == "table" and type(change.index) == "number"
        and change.wasDone == false and type(change.done) == "boolean"
        and type(change.key) == "string" and type(change.from) == "number" and type(change.need) == "number"
        and type(change.to) == "number" and change.from >= 0 and change.from < change.to and change.to <= change.need
        and change.done == (change.to == change.need)
end

local function HuntTarget(template, change)
    if not (CountedGain(change) and change.kind == "monster") then return end
    -- Read the creature out of the same client wording used to make the
    -- saved key. The log credits the objective, even when the actor is unknown.
    local ok, label = pcall(Fmt, template, "%s", change.to, change.need)
    if not ok then return end
    local args = ns.ReadString(Quests.ObjectiveKey(label, change.to, change.need), change.key)
    local name = args and Text.Written(args[1])
    -- Some log labels already name a group, such as "Ridge scouts".
    if name and name ~= "" then return Text.ItemWord(change.need, name) end
end

local function ObjectiveChangeSource(observation, change)
    return { record = observation, collection = "changes", match = { index = change.index },
        fields = { "$record.questID", "$record.cycle", "$record.from", "$record.t", "$record.mapID", "$record.subZone",
            "kind", "key", "from", "to", "need", "done", "wasDone" } }
end

local function FinalQuestHunt(entry, journey, record)
    if entry.kind ~= "day" or record.state ~= "objectivesMet" or not record.title then return end
    local final = Quests.ObjectiveObservation(journey, record)
    local template = final and Quests.MonsterTemplate()
    if not template or final.custom or final.customOf or final.inserted or not final.changes or #final.changes == 0 then return end
    for _, change in ipairs(final.changes) do
        if not HuntTarget(template, change) or not change.done then return end
    end

    local place, location = ItemPlace(entry, journey, record, final)
    local stop = location and location.record
    local latest, ordered = {}, {}
    local function Observe(observation, eligible)
        for _, change in ipairs(observation.changes or {}) do
            if type(change) == "table" and type(change.index) == "number" then
                local name = eligible and change.done and HuntTarget(template, change)
                local occurrence = name and { name = name, record = observation, change = change }
                latest[change.index] = occurrence
                if occurrence then ordered[#ordered + 1] = occurrence end
            end
        end
    end
    if stop and stop.kind == "stop" then
        for _, observation in ipairs(ns.Journey.Range(journey, "questObjectiveObservations", stop.from, final.t)) do
            if observation.questID == record.questID and observation.cycle == record.cycle then
                Observe(observation, not (observation.custom or observation.customOf or observation.inserted)
                    and observation.mapID == stop.mapID and (not observation.subZone or observation.subZone == stop.subZone)
                    and type(observation.from) == "number" and stop.from <= observation.from and observation.from < observation.t)
            end
        end
    end
    Observe(final, true)
    local names, seen = {}, {}
    local title = Text.Written(record.title)
    local claim = QuestClaim(record, nil, "recorded-hunt-completion", place)
    for _, occurrence in ipairs(ordered) do
        if latest[occurrence.change.index] == occurrence then
            local name = occurrence.name
            if not seen[name] then names[#names + 1], seen[name] = name, true end
            claim.sources[#claim.sources + 1] = ObjectiveChangeSource(occurrence.record, occurrence.change)
        end
    end
    if #names == 0 or title == "" then return end
    if location then claim.sources[#claim.sources + 1] = location end
    local words = place and Text.Capital(Fmt(L["%1$s, I finished hunting %2$s for “%3$s”.##zone"], place, Text.List(names), title))
        or Fmt(L["I finished hunting %1$s for “%2$s”."], Text.List(names), title)
    claim.words = words
    return words, { claim }
end

function Text.UnfinishedQuestClaim(proof, words)
    local function Reading(record)
        return { record = record, collection = "changes", match = { index = proof.objective.index },
            fields = { "$record.questID", "$record.cycle", "$record.t", "$record.from", "$record.encounter",
                "kind", "from", "to", "need", "done", "wasDone" } }
    end
    local deathFields = proof.recovered and { "id", "t", "encounterID", "aliveAt", "mapID", "instanceID", "visitID", "matchID" }
        or { "id", "t", "encounterID" }
    local sources = {
        { record = proof.lead, fields = { "questID", "cycle", "t", "title", "state", "encounter" } },
        Reading(proof.before),
        { ref = ns.History.Ref(proof.death, "deathHistory"), fields = deathFields },
        Reading(proof.after),
    }
    if proof.work then
        sources[#sources + 1] = Reading(proof.work)
        sources[#sources + 1] = { record = proof.finished, fields = { "questID", "cycle", "t", "title", "state" } }
    end
    local predicate = proof.recovered and "quest.finished-after-recovery"
        or proof.work and "quest.resumed-after-death" or "quest.unfinished-at-death"
    return Text.Narrative.Claim(predicate, "recorded-objective-bounds", proof.finished and proof.finished.t or proof.death.t,
        words, sources, { quest = proof.lead.questID, cycle = proof.lead.cycle, death = proof.death.id,
            objective = proof.objective.index })
end

local function ResumedLine(entry, journey, record)
    if entry.kind ~= "day" then return end
    local proof = Quests.ResumedAfterDeath(journey, entry.me or ns.ownGUID, record)
    if proof then
        local words = Fmt(proof.recovered and L["After I was back on my feet, I finished the objectives for “%s”."]
            or L["I went back to “%s” and finished the objectives."], Text.Written(record.title))
        return words, { Text.UnfinishedQuestClaim(proof, words) }
    end
end

local function Companion(journey, record, from)
    if not ns.Journey.ChapterEvidence or not journey then return end
    local nearby
    for _, fact in ipairs(ns.Journey.ChapterEvidence(journey)) do
        if fact.kind == "partyQuest" and fact.questID == record.questID
            and fact.cycle == record.cycle and fact.t >= from and fact.t <= record.t then
            if ns.Characters.FullName(fact.guid) then
                if fact.state == "acceptedShare" then
                    if ns.JourneyID(record.cycle) then return fact end
                elseif fact.nearby then
                    nearby = nearby or fact
                end
            end
        end
    end
    return nearby
end

-- A passing party member earns a place in the quest's account when
-- there is a matching observation during the player's own work.
local function QuestGuests(entry, episode)
    if not entry.partyCompanions or entry.kind ~= "day" then return end
    local owner = entry.me or ns.ownGUID
    local companions = entry.partyCompanions or {}
    local joins = {}
    for _, join in ipairs(entry.partyJoins or {}) do
        if not companions[join.guid] then joins[join.guid] = join.t end
    end
    for i = #episode.records, 1, -1 do
        local step = episode.records[i]
        if not (step.custom or step.customOf or step.inserted)
            and (step.state == "progress" or step.state == "objectivesMet") then
            local guests, names = {}, {}
            for _, fact in ipairs(entry.chapterEvidence or {}) do
                local guid = fact.guid
                local joined = joins[guid]
                if joined and joined <= step.t and ns.Journey.PartyQuestHeldAt(fact, step, owner)
                    and not ns.ChapterEvidence.QuestPartyJoin(owner, fact) then
                    names[guid] = ns.Characters.FullName(guid)
                    if names[guid] then guests[guid] = fact end
                end
            end
            if next(guests) then return step, guests, names end
        end
    end
end

-- Keep the place and each person's role with the quest step until the
-- composer has selected that step. A roster entry cannot supply this scene.
local function ProgressScene(candidate, entry, step, guestNames, guestPeople, guestSources)
    local place = Landmark(entry, step)
    if not place then return end
    local company, companySources, names = {}, {}, {}
    for _, fact in ipairs(entry.chapterEvidence or {}) do
        if entry.partyCompanions and entry.partyCompanions[fact.guid] and not names[fact.guid]
            and ns.Journey.PartyQuestHeldAt(fact, step, entry.me) then
            local name = ns.Characters.FullName(fact.guid)
            if name then
                names[fact.guid] = Text.Written(name)
                company[#company + 1] = fact.guid
                companySources[fact.guid] = Text.QuestCompanySource(fact)
            end
        end
    end
    table.sort(company)
    local title, at = Text.Written(step.title), step.t
    candidate.outline = {
        { write = function(introduced)
            local line, claims
            local companions, sources = {}, {}
            for _, guid in ipairs(company) do
                if not (introduced and introduced[guid]) then
                    companions[#companions + 1] = names[guid]
                    sources[#sources + 1] = companySources[guid]
                end
            end
            if #companions > 0 then
                line = Text.Capital(Fmt(L["%1$s, I had %2$s for company when I made headway on “%3$s”.##zone"],
                    place, ns.UI.Format.List(companions), title))
                local unit = {}
                claims = { QuestClaim(step, line, "recorded-quest-state", place, unit),
                    Text.Narrative.Claim("quest.company-at-progress", "observed-party-at-progress", at,
                        line, sources, { quest = step.questID, cycle = step.cycle }, unit) }
            else
                line = Text.Capital(Fmt(L["%1$s, I made headway on “%2$s”.##zone"], place, title))
                claims = { QuestClaim(step, line, "recorded-quest-state", place) }
            end
            return line, claims
        end },
        { write = function()
            local line = ns.Plural(#guestPeople, L["%s was there on the same errand.|%s were there on the same errand.##plural"],
                ns.UI.Format.List(guestNames))
            return line, { Text.Narrative.Claim("quest.same-quest", "observed-party-quest-log", at, line,
                guestSources, { quest = step.questID, cycle = step.cycle }) }
        end },
    }
    candidate.text, candidate.claims, candidate.companyInScene = nil, nil, company
    return company
end

local function DescribeGuests(candidate, step, guests, names, entry, completionScope)
    local people, words, sources = {}, {}, {
        { record = step, fields = { "questID", "cycle", "t", "state", "mapID" } },
    }
    for guid in pairs(guests) do people[#people + 1] = guid end
    table.sort(people)
    for _, guid in ipairs(people) do
        local fact = guests[guid]
        words[#words + 1] = Text.Written(names[guid])
        sources[#sources + 1] = Text.QuestCompanySource(fact)
        candidate.records[#candidate.records + 1] = fact
    end
    local list = ns.UI.Format.List(words)
    local line, predicate, form, unit
    local company = step.state == "progress" and candidate.at == step.t
        and ProgressScene(candidate, entry, step, words, people, sources)
    if company then
        local all = {}
        for _, guid in ipairs(people) do all[#all + 1] = guid end
        for _, guid in ipairs(company) do all[#all + 1] = guid end
        people = all
    elseif completionScope then
        -- The matching party snapshot records company at the completion,
        -- without identifying whose actions earned objective credit.
        local place = Landmark(completionScope, step)
        local title = Text.Written(step.title)
        local template = place and L["%1$s was with me when I finished my objectives for “%2$s” %3$s.|%1$s were with me when I finished my objectives for “%2$s” %3$s.##zone##plural"]
            or L["%1$s was with me when I finished my objectives for “%2$s”.|%1$s were with me when I finished my objectives for “%2$s”.##plural"]
        line = ns.Plural(#people, template, list, title, place)
        predicate, form, unit = "quest.party-at-completion", "observed-party-at-objective-completion", {}
        candidate.text = line
        candidate.claims = { QuestClaim(step, line, "recorded-objective-state", place, unit) }
        candidate.chainMilestone, candidate.questProgress = nil, nil
    else
        line = candidate.at > step.t and Fmt(L["Earlier, %s had been on the same quest."], list)
            or ns.Plural(#people, L["%s was on it too.|%s were on it too.##plural"], list)
        predicate, form = "quest.same-quest", "observed-party-quest-log"
        candidate.text = candidate.text .. " " .. line
        candidate.claims = candidate.claims or {}
    end
    if line then
        candidate.claims[#candidate.claims + 1] = Text.Narrative.Claim(predicate, form, step.t, line, sources,
            { quest = step.questID, cycle = step.cycle }, unit)
    end
    if step ~= candidate.records[1] then candidate.evidence[#candidate.evidence + 1] = step end
    candidate.people, candidate.automatic, candidate.detailsOnly = people, true, nil
    candidate.priority = math.max(candidate.priority, 52)
    candidate.join, candidate.compose, candidate.routineTurnIn, candidate.objectiveCompletion = nil, nil, nil, nil
    if candidate.quest then
        candidate.quest.handIn, candidate.quest.namedHandIn, candidate.quest.afterProgress = nil, nil, nil
    end
end

local function ApplySyncedObjectives(candidate, synced)
    candidate.text, candidate.claims, candidate.people = synced.text, synced.claims, synced.people
    candidate.records, candidate.evidence = { candidate.records[1] }, nil
    candidate.person, candidate.actors = synced.people[1], {}
    for _, report in ipairs(synced.records) do candidate.records[#candidate.records + 1] = report end
    for _, guid in ipairs(synced.people) do candidate.actors[guid] = true end
    candidate.automatic, candidate.detailsOnly, candidate.priority = true, nil, math.max(candidate.priority, 57)
    candidate.chainMilestone, candidate.questProgress, candidate.objectiveCompletion = nil, nil, nil
    candidate.join, candidate.compose, candidate.follow = nil, nil, nil
end

local function Lines(entry)
    local lines, claims = {}, {}
    for _, episode in ipairs(EpisodesOf(entry)) do
        local record = episode.current
        local finale = Curated(entry, record)
        if not finale or Recipient(record) then
            local place = record.state == "turnedIn" and Landmark(entry, record)
            local words, described
            if finale then
                words = Text.NamedQuestHandIn(record, Fmt(L["“%s”"], Text.Written(record.title or finale.title)), place)
                described = { Text.NamedQuestHandInClaim(record, words, place) }
            else
                words, described = Sentence(episode, place)
            end
            lines[#lines + 1] = words
            for _, claim in ipairs(described or {}) do claims[#claims + 1] = claim end
        end
        if #lines == 2 then break end
    end
    if #lines > 0 then return table.concat(lines, " "), nil, claims end
end

local function TurnInCompany(entry, record)
    if record.state ~= "turnedIn" then return end
    local seen, people = {}, {}
    for _, milestone in ipairs(entry.partyTurnIns or {}) do
        if milestone.questID == record.questID and milestone.t == record.t then
            for guid, role in pairs(milestone.participants or {}) do
                if role == "nearby" and not seen[guid] then
                    seen[guid] = Text.Who(guid)
                    if seen[guid] then people[#people + 1] = guid end
                end
            end
        end
    end
    if #people == 0 then return end
    table.sort(people)
    return people
end

local function WitnessNames(people)
    local names = {}
    for _, guid in ipairs(people) do
        names[#names + 1] = Text.Written(Text.Who(guid))
    end
    return ns.UI.Format.List(names, Text.PEOPLE)
end

local function HandInContinuation(place, recipient)
    if recipient then
        return place and Fmt(L["I handed it in to %1$s %2$s.##zone"], recipient, place)
            or Fmt(L["I handed it in to %s."], recipient)
    end
    return place and Fmt(L["I turned it in %s.##zone"], place) or L["I turned it in."]
end

local function LaterPart(a, b)
    return a.id ~= b.id and a.arc and b.arc and a.arc.chapterID
        and a.arc.chapterID == b.arc.chapterID and a.arc.step and b.arc.step
        and a.arc.step < b.arc.step
end

local function PlayRange(entry, at)
    for _, range in ipairs(entry.chapterRanges or {}) do
        if at >= range.from and at < range.to then return range.from, range.to end
    end
    return entry.from, entry.to
end

local function RecordedProgress(record)
    local objective = record.objective
    return record.state == "progress" and type(objective) == "table" and type(objective.from) == "number"
        and type(objective.to) == "number" and objective.to > objective.from
end

local function SameAttempt(record, other)
    return record.questID == other.questID and record.cycle == other.cycle
        and not (record.me and other.me and record.me ~= other.me)
        and not (record.acceptedAt and other.acceptedAt and record.acceptedAt ~= other.acceptedAt)
end

local function EndsAttempt(state)
    return state == "turnedIn" or state == "failed" or state == "unknown"
end

local function ObservedDevelopment(owner, record)
    if record.outcome and not record.state then
        local ref = ns.History.Ref(record, "questObjectiveObservations")
        if ref and not (record.custom or record.customOf or record.inserted or ns.History.IsErased(owner, ref)) then
            return record.outcome
        end
    elseif (record.state ~= "progress" or RecordedProgress(record)) and Quests.ObservedQuestStep(owner, record) then
        return record.state
    end
end

-- A later passage can only recall what was known about this attempt at
-- that point. A reversal supersedes readiness, and a terminal event ends it.
local function EarlierWork(journey, owner, record)
    local work
    for _, step in ipairs(ns.Journey.RangeByKey(journey, "questEpisodes", record.questID, record.acceptedAt or 0, record.t)) do
        if SameAttempt(record, step) then
            if EndsAttempt(step.state) then
                work = nil
            elseif (step.state == "objectivesMet" or step.state == "progress") and ObservedDevelopment(owner, step) then
                work = step
            end
        end
    end
    local milestone = work
    for _, reading in ipairs(ns.Journey.RangeByKey(journey, "questObjectiveObservations",
        record.questID, work and work.t or record.t, record.t)) do
        if SameAttempt(record, reading) and (reading.outcome == "reopened" or reading.outcome == "readyAgain") then
            -- A removed source cannot lend its words to a later passage,
            -- but deleting a reversal cannot establish that readiness lasted.
            if reading.outcome == "reopened" or ObservedDevelopment(owner, reading) then work = reading end
        end
    end
    return work, milestone
end

local function RecordedStart(journey, owner, record)
    if not Quests.ObservedQuestStep(owner, record) then return end
    local start = Quests.FindStart(journey, record.questID, record.cycle, record.acceptedAt)
    if not (start and start.title and start.t < record.t and SameAttempt(record, start)
        and Quests.ObservedQuestStep(owner, start)) then return end
    for _, other in ipairs(ns.Journey.RangeByKey(journey, "questEpisodes", record.questID, start.t, record.t)) do
        if SameAttempt(record, other) and EndsAttempt(other.state) then return end
    end
    return start
end

local function QuestContinuation(journey, scope, record)
    local owner = scope.me or ns.ownGUID
    local state = record.state
    if not (journey and record.questID and Quests.ObservedQuestStep(owner, record)) then return end
    local from, to = PlayRange(scope, record.t)
    if (state == "turnedIn" or state == "unknown") and from then
        local work = EarlierWork(journey, owner, record)
        if work and work.t < from and work.outcome ~= "reopened" then return work end
    elseif to and (state == "accepted" or state == "objectivesMet" or RecordedProgress(record)) then
        for _, other in ipairs(ns.Journey.RangeByKey(journey, "questEpisodes", record.questID, record.t, math.huge)) do
            if other.t > record.t and SameAttempt(record, other) then
                if EndsAttempt(other.state) then
                    if (other.state == "turnedIn" or other.state == "unknown" and state ~= "accepted") and other.t >= to
                        and Quests.ObservedQuestStep(owner, other) then return other end
                    return
                end
                if state == "progress" and other.state == "objectivesMet" and other.t > record.t and other.t >= to
                    and Quests.ObservedQuestStep(owner, other) then return other end
            end
        end
    end
end

local function LinkQuestContinuation(beat, journey, scope, record, destination)
    if not destination then return end
    beat.relatedAt = destination.t
    beat.automatic, beat.priority = true, math.max(52, beat.priority)
    beat.detailsOnly = nil
    if destination.state == "objectivesMet" or destination.outcome == "readyAgain" then
        beat.relatedLabel = L["Read where you finished the objectives"]
    elseif destination.state == "progress" then
        beat.relatedLabel = L["Read the earlier progress"]
    else
        beat.relatedLabel = L["Read how the quest ended"]
    end
    beat.relatedAvailable = function()
        if journey ~= ns.Journey.Mine() or QuestContinuation(journey, scope, record) ~= destination then return false end
        for _, saved in ipairs(ns.Journey.Range(journey, "questEpisodes", record.t, record.t + 1)) do
            if saved == record then return true end
        end
        return false
    end
end

function Text.LinkQuestOutcome(beat, journey, scope, record)
    LinkQuestContinuation(beat, journey, scope, record, QuestContinuation(journey, scope, record))
end

local function CanJoin(first, next)
    local a, b = first.quest, next.quest
    if first.finaleStory or next.finaleStory or not (a and b and a.turnedIn and b.turnedIn) or a.id == b.id or b.share
        or a.recipient or b.recipient or a.startedEarlier or b.startedEarlier or a.earlierStep or b.earlierStep then
        return false
    end
    if a.title == b.title and (a.reward or b.reward) then return false end
    if not (a.finale or b.finale) and (a.place or b.place)
        and (not (a.place and b.place) or a.record.mapID ~= b.record.mapID or a.record.subZone ~= b.record.subZone) then
        return false
    end
    local chain = LaterPart(a, b)
    local nearby = next.at - first.at <= 10 * 60
    if a.singleWitness then return a.singleWitness == b.singleWitness and (chain or nearby) end
    return (chain or nearby and a.title == b.title)
        and not (a.witnesses or b.witnesses or a.companion or b.companion)
end

local function TurnIns(handIns, lines, claims, witness, introduced)
    if #handIns == 0 then return introduced end
    local common, other = {}, {}
    for _, label in ipairs(handIns) do
        local titles = label.held and common or other
        titles[#titles + 1] = label.title
    end
    local quests, sharedQuests = ns.UI.Format.List(other), ns.UI.Format.List(common)
    if sharedQuests then
        lines[#lines + 1] = introduced and Fmt(L["We both had %s in our quest logs."], sharedQuests)
            or Fmt(L["%1$s and I both had %2$s in our quest logs."], witness, sharedQuests)
        introduced = true
    end
    local sharedCount = #common
    local place = handIns[1].place
    if sharedCount == 0 then
        lines[#lines + 1] = place and Fmt(L["I turned in %1$s %2$s.##zone"], quests, place)
            or Fmt(L["I turned in %s."], quests)
    elseif place then
        lines[#lines + 1] = quests and ns.Plural(sharedCount,
            L["%1$s, I turned it in and also handed in %2$s.|%1$s, I turned those in and also handed in %2$s.##plural"],
            Text.Capital(place), quests) or ns.Plural(sharedCount,
            L["I turned it in %s.|I turned those in %s.##plural"], place)
    elseif quests then
        lines[#lines + 1] = ns.Plural(sharedCount,
            L["I turned it in and also handed in %s.|I turned those in and also handed in %s.##plural"], quests)
    else
        lines[#lines + 1] = sharedCount == 1 and L["I turned it in."] or L["I turned those in."]
    end
    -- A pronoun for an earlier shared quest has other evidence dependencies.
    if sharedCount == 0 then
        local unit = {}
        for _, label in ipairs(handIns) do
            claims[#claims + 1] = QuestClaim(label.record, lines[#lines], "grouped-recorded-hand-ins", place, unit)
        end
    end
    return introduced
end

-- Consecutive stages with the same title can lead with the verified ending.
-- An authored or explicitly kept stage still belongs in the main account.
local function RecordedRouteEndsHere(group, count)
    local finale = group[count].quest.finale
    local chain = ns.QuestFinales.CHAINS[finale.questID]
    for _, route in ipairs(chain and chain.routes or {}) do
        if #route == finale.chainLength then
            local first, matched = #route - count, true
            for i = 1, count do
                if route[first + i] ~= group[i].quest.id then matched = false; break end
            end
            if matched then return true end
        end
    end
    return false
end

local function FinalePrefix(group, owner)
    local previous, consecutive
    for i, item in ipairs(group) do
        local quest = item.quest
        if item.manuallyChosen or item.authored or quest.share or quest.reward
            or item.id and ns.JournalMemories.GetEncounterNote(owner, item.id) then return 0 end
        if previous and quest.title ~= previous.title then return 0 end
        consecutive = not previous or consecutive and LaterPart(previous, quest) and quest.arc.step == previous.arc.step + 1
        if quest.finale then
            return (quest.finale.chainLength or 0) > 1 and (consecutive or RecordedRouteEndsHere(group, i)) and i - 1 or 0
        end
        previous = quest
    end
    return 0
end

local function Compose(group, owner, opening)
    local first = group[1].quest
    if #group == 1 then return group[1].text end
    local witness = first.singleWitness and Text.Written(Text.Who(first.singleWitness))
    local lines, handIns, claims, previous = {}, {}, {}, nil
    local prefix, details = not opening and FinalePrefix(group, owner) or 0, {}
    for i = 1, prefix do details[i] = group[i] end
    local finaleAlone = prefix > 0 and prefix + 1 == #group
    local introduced
    for i = prefix + 1, #group do
        local beat = group[i].quest
        local repeated = previous and previous.title == beat.title
        local continued = repeated and LaterPart(previous, beat)
        if beat.finale or repeated then
            local subjectIsClear = #handIns == 1
            introduced = TurnIns(handIns, lines, claims, witness, introduced)
            handIns = {}
            if beat.finale then
                local words, certificates = ns.QuestFinales.Reading(beat.finale, not finaleAlone)
                lines[#lines + 1] = words
                for _, claim in ipairs(certificates) do claims[#claims + 1] = claim end
            elseif continued and subjectIsClear and beat.arc.step == previous.arc.step + 1 then
                lines[#lines + 1] = L["I turned in the next part, too."]
            elseif continued and beat.arc.step == previous.arc.step + 1 then
                lines[#lines + 1] = Fmt(L["I turned in the next part of %s."], beat.quoted)
            elseif continued then
                lines[#lines + 1] = Fmt(L["I later turned in another part of %s."], beat.quoted)
            else
                lines[#lines + 1] = Fmt(L["I turned in another quest titled %s."], beat.quoted)
            end
            if beat.companion and not finaleAlone then
                if continued and not beat.finale then
                    lines[#lines + 1] = introduced and L["They had that part in their quest log, too."]
                        or Fmt(L["%s had that part in their quest log, too."], witness)
                else
                    lines[#lines + 1] = introduced and L["They had that quest in their log, too."]
                        or Fmt(L["%s had that quest in their log, too."], witness)
                end
                introduced = true
            end
        else
            handIns[#handIns + 1] = { title = beat.quoted, held = beat.companion ~= nil, place = beat.place,
                record = beat.record }
        end
        previous = beat
    end
    TurnIns(handIns, lines, claims, witness, introduced)
    return table.concat(lines, " "), claims, details
end

local function DeliveryLine(item, recipient, place)
    if item then
        return place and Fmt(L["I brought %1$s to %2$s %3$s.##zone"], item, recipient, place)
            or Fmt(L["I brought %1$s to %2$s."], item, recipient)
    end
    return place and Fmt(L["I brought it to %1$s %2$s.##zone"], recipient, place)
        or Fmt(L["I brought it to %s."], recipient)
end

local function DeliveryObject(delivery)
    local name = Text.ItemWord(delivery.count, delivery.name)
    local bare = ns.Locale.Is("enUS") and name:match("^[Tt]he (.+)$") or name
    return Fmt(L["the %s"], bare)
end
Quests.DeliveryObject = DeliveryObject

local function WriteRecordedDelivery(quest, delivery)
    local record, acceptance = quest.record, delivery.acceptance
    local words = DeliveryLine(DeliveryObject(delivery), quest.recipient, quest.place)
    local unit = {}
    local claim = QuestClaim(record, words, "recorded-required-item-delivery", quest.place, unit, true)
    local fields = claim.sources[1].fields
    fields[#fields + 1], fields[#fields + 2], fields[#fields + 3] = "handInItem.name", "handInItem.count", "handInItem.id"
    local claims = { claim }
    if acceptance then
        -- A repair can still tell acceptance and the ordinary hand-in together.
        claims[#claims + 1] = QuestClaim(acceptance, words, "recorded-quest-acceptance", nil, unit)
    end
    if quest.reward then
        -- The ordinary hand-in may tell the reward inline after a factual
        -- correction. Keep its independently verified source available.
        local _, reward = quest.reward(quest.quoted)
        claims[#claims + 1] = Text.Narrative.Claim(
            reward.predicate, reward.form, reward.at, words, reward.sources, reward.arguments, unit)
    end
    return words, claims
end

function Quests.RecordedDelivery(owner, record)
    if record.state ~= "turnedIn" then return end
    local item = record.handInItem
    if type(item) ~= "table" or type(item.name) ~= "string" or type(item.count) ~= "number"
        or item.count < 1 or item.count >= math.huge or item.count % 1 ~= 0
        or not Quests.ObservedQuestStep(owner, record) then return end
    local name = Text.Written(item.name)
    if name == "" then return end
    return { name = name, count = item.count }
end

local function ApplyRecordedDelivery(owner, candidate, acceptance, acceptanceInDetails)
    local quest = candidate.quest
    local record = quest.record
    local delivery = Quests.RecordedDelivery(owner, record)
    if not delivery then return end
    if acceptance and (acceptance.title ~= record.title or acceptance.t >= record.t) then acceptance = nil end
    delivery.acceptance = acceptance
    candidate.recordedDelivery = delivery
    candidate.outline = { { write = function() return WriteRecordedDelivery(quest, delivery) end } }
    candidate.text, candidate.claims = nil, nil
    candidate.join, candidate.compose, candidate.routineTurnIn = nil, nil, nil
    quest.handIn, quest.afterProgress, quest.observedDelivery = nil, nil, true

    candidate.sources, candidate.sourceClaims = candidate.sources or {}, candidate.sourceClaims or {}
    if acceptance and not acceptanceInDetails then
        local accepted = Fmt(WORDS.accepted, quest.title)
        candidate.sources[#candidate.sources + 1] = accepted
        candidate.sourceClaims[#candidate.sources] = { QuestClaim(acceptance, accepted, "recorded-quest-acceptance") }
    end
    if not quest.reward then
        local label = Fmt(L["Turned in “%1$s” at %2$s"], quest.title, ns.UI.Format.Clock(record.t))
        candidate.sources[#candidate.sources + 1] = label
        candidate.sourceClaims[#candidate.sources] = { QuestClaim(record, label, "recorded-quest-milestone") }
    end
end

local function ApplyQuestStage(candidate, prior, accepted, objectives, objectivePlace, owner)
    local quest = candidate.quest
    local record, place, recipient = quest.record, quest.place, quest.recipient
    local part = Fmt(L["the next part of %s"], quest.quoted)
    local words = recipient and Text.NamedQuestHandIn(record, part, place)
        or place and Fmt(L["I turned in %1$s %2$s.##zone"], part, place)
        or Fmt(L["I turned in %s."], part)
    local function Claims(line)
        local unit = {}
        local stage = QuestClaim(record, line, "next-recorded-quest-stage", place, unit, recipient)
        stage.sources[#stage.sources + 1] = { record = prior, fields = { "questID", "cycle", "state", "title", "t" } }
        if accepted and accepted.prerequisiteHandIn == prior.diaryRecordID
            and accepted.prerequisiteQuestID == prior.questID then
            stage.sources[#stage.sources + 1] = { record = accepted,
                fields = { "questID", "cycle", "state", "t", "prerequisiteHandIn", "prerequisiteQuestID" } }
        end
        local claims = { stage }
        if accepted and accepted.title == record.title and accepted.t < record.t then
            claims[2] = QuestClaim(accepted, line, "recorded-quest-acceptance", nil, unit)
        end
        return claims, unit
    end
    candidate.text, candidate.claims = words, Claims(words)
    candidate.join, candidate.compose, candidate.routineTurnIn = nil, nil, nil
    quest.handIn, quest.namedHandIn, quest.afterProgress = nil, nil, nil
    if not recipient and objectives and (not (place or objectivePlace)
        or place and objectivePlace and record.mapID == objectives.mapID and record.subZone == objectives.subZone) then
        candidate.follow = function(previous)
            local claim = previous.claims and #previous.claims == 1 and previous.claims[1]
            if previous.objectiveCompletion ~= objectives or not claim or claim.form ~= "recorded-objective-state"
                or claim.words ~= previous.text or previous.manuallyChosen or previous.authored or candidate.manuallyChosen
                or #ns.JournalMemories.EncounterNotes(owner, previous.at, record.t + 1) > 0 then return end
            local combined = place and Fmt(L["I finished %1$s %2$s, then turned it in.##zone"], part, place)
                or Fmt(L["I finished %s and turned it in."], part)
            local claims, unit = Claims(combined)
            table.insert(claims, 1, QuestClaim(objectives, combined, "recorded-objective-state", objectivePlace, unit))
            return combined, "", nil, nil, claims
        end
    end
end

local function RealizeCompletion(candidate, passage, sources, facts, context, contextSources)
    local quest = candidate.quest
    local record, recipient, place = quest.record, quest.recipient, quest.place
    local words, claim
    if facts.delivery and recipient then
        words = DeliveryLine(facts.delivery.item, recipient, place)
        claim = QuestClaim(record, words, "canonical-item-delivery", place, nil, recipient)
    elseif facts.rewardItem and recipient then
        local name, key, receipt = Text.FeaturedQuestReward(record, facts.rewardItem)
        if name then
            words = place and Fmt(L["I received %1$s from %2$s %3$s.##zone"], name, recipient, place)
                or Fmt(L["I received %1$s from %2$s."], name, recipient)
            local handIn = QuestClaim(record, words, "quest-reward-from-recipient", place, nil, recipient)
            local evidence = handIn.sources
            evidence[#evidence + 1] = receipt
            claim = Text.Narrative.Claim("quest.reward", "quest-reward-from-recipient", record.t, words, evidence,
                { quest = record.questID, cycle = record.cycle, item = key })
            quest.reward = Text.QuestReward(record, key)
        end
    end
    if not words then
        words = Text.NamedQuestHandIn(record, quest.quoted, place)
            or (place and Fmt(L["I turned in %1$s %2$s.##zone"], quest.quoted, place) or Fmt(WORDS.turnedIn, quest.title))
        claim = QuestClaim(record, words, "recorded-quest-milestone", place, nil, recipient)
    end
    for _, source in ipairs(sources) do claim.sources[#claim.sources + 1] = source end
    local claims = { claim }
    if context and (not facts.prior or recipient) then
        words = words .. " " .. context
        claims[2] = Text.Narrative.Claim("quest.completion-context", facts.prior and "recorded-prior-delivery" or "quest-canon",
            record.t, context, contextSources, { quest = record.questID, cycle = record.cycle,
                passage = passage.id, variant = passage.variant })
    end
    return words, claims
end

local function ApplyPassage(owner, record, candidate, passage, sources, combat)
    if not passage then return end

    if candidate.actors and not candidate.people then
        candidate.sources, candidate.sourceClaims = candidate.sources or {}, candidate.sourceClaims or {}
        candidate.sources[#candidate.sources + 1] = candidate.text
        candidate.sourceClaims[#candidate.sources] = candidate.claims
    end
    local words, form = passage.prose, "research-passage"
    local arguments = { quest = record.questID, cycle = record.cycle, passage = passage.id, variant = passage.variant }
    if combat then
        local lines = {}
        local function Kills(count, template)
            if count > 0 then
                local number = count == 1 and L["one"] or Text.WORDS[count] or tostring(count)
                local targets = ns.Plural(count, combat.words, number)
                lines[#lines + 1] = Fmt(template, targets)
            end
        end
        Kills(combat.own, L["I brought down %s."])
        Kills(combat.party, L["My party brought down %s."])
        lines[#lines + 1] = passage.combatEnding
        words, form = table.concat(lines, " "), "research-passage-with-combat"
        arguments.ownKills, arguments.partyKills = combat.own, combat.party
    end
    local claims
    local facts, context, contextSources = ns.QuestPassages.Completion(owner, record, passage, sources)
    if facts then
        words, claims = RealizeCompletion(candidate, passage, sources, facts, context, contextSources)
        candidate.quest.delivery = facts.delivery
    else
        claims = { Text.Narrative.Claim("quest.authored-passage", form, record.t, words, sources, arguments) }
    end
    candidate.researchPassage, candidate.arcPassage = true, passage.promote

    -- Keep the separately recorded credit for a shared hand-in.
    if candidate.people then
        candidate.text = words .. " " .. candidate.text
        candidate.claims = candidate.claims or {}
        for i = #claims, 1, -1 do table.insert(candidate.claims, 1, claims[i]) end
        return
    end

    candidate.text, candidate.claims = words, claims
    if passage.promote then
        candidate.automatic, candidate.priority = true, math.max(candidate.priority, 56)
        candidate.routineTurnIn = nil
    end
    candidate.supporting, candidate.finaleScene = nil, nil
    candidate.join, candidate.compose, candidate.follow = nil, nil, nil
    local quest = candidate.quest
    quest.handIn, quest.namedHandIn, quest.afterProgress = nil, nil, nil
end

local function DescribeCombat(candidate, entry, record)
    if not (candidate.text and entry.kind == "day" and record.state == "turnedIn") then return end
    local combat = ns.QuestPassages.RecordedCombat(entry.me or ns.ownGUID, record)
    if not (combat and combat[1]) then return end

    local function Number(n)
        return n == 1 and L["one"] or Text.WORDS[n] or tostring(n)
    end
    local function Targets(n, name)
        return Text.Count(Number(n), n == 1 and name or Text.Plural(name))
    end

    local own, party = {}, {}
    local sources = { { record = record, fields = { "questID", "cycle", "state", "t", "title", "gameBuild" } } }
    for _, target in ipairs(combat) do
        local name = Text.Written(target.name)
        if name ~= "" then
            if target.own > 0 then own[#own + 1] = Targets(target.own, name) end
            if target.party > 0 then party[#party + 1] = Targets(target.party, name) end
            for _, source in ipairs(target.sources) do sources[#sources + 1] = source end
        end
    end
    if not (own[1] or party[1]) then return end
    local words
    if own[1] and party[1] and #combat == 1 then
        words = Fmt(L["I’d brought down %1$s for the quest. My party had brought down %2$s more."],
            own[1], Number(combat[1].party))
    elseif own[1] and party[1] then
        words = Fmt(L["I’d brought down %1$s for the quest. My party had brought down %2$s."],
            Text.List(own), Text.List(party))
    elseif own[1] then
        words = Fmt(L["I’d brought down %s for the quest."], Text.List(own))
    else
        words = Fmt(L["My party had brought down %s for the quest."], Text.List(party))
    end
    local claim = Text.Narrative.Claim("quest.combat", "recorded-killing-blows", record.t, words, sources,
        { quest = record.questID, cycle = record.cycle })
    if not own[1] then
        local owner = entry.me or ns.ownGUID
        for _, rec in ipairs(entry.chapterEvidence or {}) do
            if rec.kind == "partyQuestWork" and rec.questID == record.questID and rec.cycle == record.cycle
                and rec.t < record.t and ns.Characters.FullName(rec.guid)
                and ns.ChapterEvidence.QuestWorkStep(ns.Journey.For(owner), owner, rec) then
                candidate.sources, candidate.sourceClaims = candidate.sources or {}, candidate.sourceClaims or {}
                candidate.sources[#candidate.sources + 1] = words
                candidate.sourceClaims[#candidate.sources] = { claim }
                return
            end
        end
    end
    candidate.text = candidate.text .. " " .. words
    candidate.claims = candidate.claims or {}
    candidate.claims[#candidate.claims + 1] = claim
    candidate.automatic, candidate.priority = true, math.max(candidate.priority, 56)
    candidate.routineTurnIn, candidate.supporting, candidate.finaleScene = nil, nil, nil
    candidate.join, candidate.compose, candidate.follow = nil, nil, nil
    local quest = candidate.quest
    quest.handIn, quest.namedHandIn, quest.afterProgress, quest.stopLead, quest.withoutPlace = nil, nil, nil, nil, nil
end

local function ItemHandInSentence(item, withPickupPlace, handInPlace, there)
    local where = withPickupPlace and item.place
    local pickup
    if item.last then
        pickup = where and Fmt(L["I got the last %1$s I needed %2$s##zone"], item.item, where)
            or Fmt(L["I got the last %s I needed"], item.item)
    else
        pickup = where and Fmt(L["I picked up %1$s %2$s##zone"], item.item, where)
            or Fmt(L["I picked up %s"], item.item)
    end
    local joined = there and Fmt(L["%s and turned the quest in there."], pickup)
        or handInPlace and Fmt(L["%1$s and turned the quest in %2$s.##zone"], pickup, handInPlace)
        or Fmt(L["%s and turned the quest in."], pickup)
    return joined, pickup
end

local function ContinueAfterItem(candidate, objective, item, itemWording, acceptance, owner, authoredHandIn, journey)
    local quest = candidate.quest
    local handIn, place, recipient = quest.record, quest.place, quest.recipient
    if handIn.title ~= objective.title then return end
    local stop = item and item.stop
    local sameStop = stop and place and handIn.mapID == stop.mapID and handIn.subZone == stop.subZone
        and handIn.t < stop.to
    local there = sameStop and not recipient and ns.Locale.Is("enUS")
    local delivery = quest.delivery and recipient and not candidate.people and itemWording
        and quest.delivery.objective == itemWording.index and not itemWording.last
    local recorded = candidate.recordedDelivery
    local pickup = {
        record = objective,
        sameItem = recorded and recorded.count == 1 and itemWording.need == 1
            and recorded.name == itemWording.item and EarlierWork(journey, owner, handIn) == objective,
    }
    candidate.questPickup = pickup
    pickup.write = function(previous, index, guest)
        local evidence, collected = previous.claims, previous.claims[index]
        local setup = collected.words .. (guest and " " .. guest.words or "")
        if previous.text:sub(-#setup) ~= setup then return end
        local ending = delivery and DeliveryLine(nil, recipient, place)
            or (authoredHandIn or recorded) and candidate.text
            or recipient and HandInContinuation(place, recipient)
            or there and L["I turned in the quest there."]
            or place and Fmt(L["I turned in the quest %s.##zone"], place) or L["I turned in the quest."]
        local accepted = acceptance and Fmt(WORDS.accepted, quest.title)
        local omitted = accepted and { QuestClaim(acceptance, accepted, "recorded-quest-acceptance") }
        local function Receipt(words, form, unit, named)
            local claim = QuestClaim(handIn, words, form, place, unit, named)
            for _, source in ipairs(collected.sources) do claim.sources[#claim.sources + 1] = source end
            return claim
        end
        if authoredHandIn and not delivery then
            local passage = candidate.claims[1]
            local words, unit = passage.words, {}
            -- The manuscript and the receipt occupy the same words. Retain the
            -- ordinary hand-in's bindings so a later correction can restore it.
            local claims = { Text.Narrative.Claim(passage.predicate, passage.form, passage.at, words,
                passage.sources, passage.arguments, unit), Receipt(words, "hand-in-after-final-item", unit, recipient) }
            if recipient then
                claims[#claims + 1] = Receipt(words, "recorded-quest-milestone", unit)
            end
            for i = 2, #candidate.claims do claims[#claims + 1] = candidate.claims[i] end
            return ending, nil, nil, accepted, claims, omitted
        end
        local wording = setup .. " " .. ending
        local lookup, scenePlan
        if pickup.sameItem and not guest then
            local where = collected.form ~= "final-item-at-established-place" and itemWording.place
            local object = DeliveryObject(recorded)
            local opening = where and Fmt(L["I collected %1$s %2$s.##zone"], object, where)
                or Fmt(L["I collected %s."], object)
            local destination = place
            if sameStop and where then destination = nil end
            wording = opening .. " " .. DeliveryLine(nil, recipient, destination)
        elseif delivery and guest then
            wording = setup .. " " .. HandInContinuation(place, recipient)
        elseif delivery then
            local where = collected.form ~= "final-item-at-established-place" and itemWording.place
            local pickup = where and Fmt(L["I collected %1$s %2$s.##zone"], itemWording.item, where)
                or Fmt(L["I collected %s."], itemWording.item)
            wording = pickup .. " " .. ending
        elseif not (recipient or guest) and itemWording then
            local pickup
            wording, pickup = ItemHandInSentence(itemWording, collected.form ~= "final-item-at-established-place", place, there)
            scenePlan = { joined = wording, actions = {
                { record = objective, at = objective.t, predicate = collected.predicate,
                    write = function() return Fmt(L["%s."], pickup) end },
                { record = handIn, at = handIn.t, predicate = "quest.turned-in", write = function()
                    return place and Fmt(L["I turned in the quest %s.##zone"], place) or L["I turned in the quest."]
                end },
            } }
            local label = Fmt(L["Turned in “%1$s” at %2$s"], quest.title, ns.UI.Format.Clock(handIn.t))
            lookup = { text = label, claims = { QuestClaim(handIn, label, "recorded-quest-milestone") },
                key = "quest-hand-in:" .. candidate.id, at = handIn.t }
        end
        -- Both actions support one wording so a factual repair keeps it intact.
        local unit = {}
        local claims = {}
        for i, claim in ipairs(evidence) do
            claims[i] = i < index and claim or Text.Narrative.Claim(claim.predicate, claim.form, claim.at,
                wording, claim.sources, claim.arguments, unit)
        end
        local handInClaim = Receipt(wording, there and "hand-in-at-established-place" or "hand-in-after-final-item", unit, recipient)
        claims[#claims + 1] = handInClaim
        if delivery or recorded then
            for _, source in ipairs(candidate.claims[1].sources) do handInClaim.sources[#handInClaim.sources + 1] = source end
            for i = 2, #candidate.claims do
                local claim = candidate.claims[i]
                if recorded then
                    claim = Text.Narrative.Claim(claim.predicate, claim.form, claim.at, wording, claim.sources, claim.arguments, unit)
                else
                    wording = wording .. " " .. claim.words
                end
                claims[#claims + 1] = claim
            end
        end
        return previous.text:sub(1, #previous.text - #setup) .. wording, "", nil, accepted, claims, omitted, lookup, scenePlan
    end
end

local function RecordedDevelopment(owner, record)
    local state = ObservedDevelopment(owner, record)
    if state == "turnedIn" or state == "objectivesMet" or state == "progress" or state == "unknown"
        or state == "reopened" or state == "readyAgain" then
        return state
    end
end

-- Tell what happened within one observed stop. A counter sampled at the
-- stop can include earlier work, so both reads must belong to that stop.
local function ProgressObjective(entry, journey, record, title, cutoff)
    if entry.kind ~= "day" or record.encounter then return end
    local monsterTemplate = Quests.MonsterTemplate()
    local function Select(observations)
        local readings = {
            monster = { names = {}, seen = {}, sources = {} },
            item = { names = {}, seen = {}, sources = {} },
        }
        for _, observation in ipairs(observations) do
            if observation.outcome then break end
            local ref = ns.History.Ref(observation, "questObjectiveObservations")
            local erased = ref and ns.History.IsErased(entry.me or ns.ownGUID, ref)
            if not (observation.custom or observation.customOf or observation.inserted or erased) then
                for _, change in ipairs(observation.changes or {}) do
                    local name, pluralItem
                    -- A collection state comes from one read. Gains from
                    -- separate reads can have an intervening item loss.
                    local itemRead = readings.item.observation
                    if CountedGain(change) and change.kind == "item" and not change.done
                        and (not itemRead or itemRead == observation) then
                        local item = Text.Written(change.key)
                        if item ~= "" then
                            name = Text.ItemWord(change.need, item)
                            pluralItem = name ~= item
                        end
                    elseif monsterTemplate and type(change) == "table" and change.kind == "monster" then
                        local combat = change.combat
                        local partyOnly = type(combat) == "table" and combat.own == 0
                            and type(combat.party) == "number" and combat.party > 0
                        if not partyOnly then name = HuntTarget(monsterTemplate, change) end
                    end
                    local reading = name and readings[change.kind]
                    if reading and not reading.seen[name] then
                        reading.names[#reading.names + 1], reading.seen[name] = name, true
                        local source = ObjectiveChangeSource(observation, change)
                        if change.kind == "monster" then
                            local fields = source.fields
                            fields[#fields + 1], fields[#fields + 2] = "combat.own", "combat.party"
                        end
                        reading.sources[#reading.sources + 1] = source
                        reading.at = observation.t
                        reading.observation = observation
                        -- The removal closes the scene. Ordinary collecting
                        -- can continue past the comparison used for its prose.
                        reading.one = cutoff and pluralItem and #observation.changes == 1 and change.to == 1
                    end
                end
            end
        end
        -- An observed hunt can tell what I did. Item counters support the
        -- state of my collection, without identifying how I got the items.
        if readings.monster.at then return readings.monster, "monster" end
        if readings.item.at then return readings.item, "item" end
    end

    local stop = ns.Journey.At(journey, record.t)
    local reading, kind
    local inStop = stop and stop.kind == "stop" and stop.mapID == record.mapID
        and (not record.subZone or record.subZone == stop.subZone)
    if inStop then
        local from, through = PlayRange(entry, record.t)
        from, through = from or record.t, through or (record.t + 1)
        through = math.min(through, stop.to + 1, cutoff or math.huge)
        local notes = ns.JournalMemories.EncounterNotes(entry.me or ns.ownGUID, record.t, through)
        if notes[1] then through = notes[1].at end
        local observations = {}
        for _, observation in ipairs(ns.Journey.Range(journey, "questObjectiveObservations", record.t, through)) do
            if SameAttempt(record, observation) and observation.mapID == stop.mapID
                and (not observation.subZone or observation.subZone == stop.subZone) and type(observation.from) == "number"
                and math.max(from, stop.from) <= observation.from and observation.from < observation.t then
                observations[#observations + 1] = observation
            end
        end
        reading, kind = Select(observations)
    end
    local placed = reading ~= nil
    if not reading then
        reading, kind = Select({ Quests.ObjectiveObservation(journey, record) })
    end
    if not reading then return end

    local names = Text.List(reading.names)
    local hunt = kind == "monster"
    local function AtPlace(template, english, ...)
        local where = placed and Text.Narrative.Place(stop, template == english)
        if where then return Text.Capital(Fmt(template, where, ...)), where end
    end
    local words, where
    if hunt then
        words, where = AtPlace(L["%1$s, I hunted %2$s for “%3$s”.##zone"],
            "%1$s, I hunted %2$s for “%3$s”.", names, title)
        words = words or Fmt(L["I hunted %1$s for “%2$s”."], names, title)
    elseif names == title then
        -- Some quests are named after the very items they ask for.
        words, where = AtPlace(L["%1$s, I had some of what I needed for “%2$s”.##zone"],
            "%1$s, I had some of what I needed for “%2$s”.", title)
        words = words or Fmt(L["I had some of what I needed for “%s”."], title)
    elseif reading.one then
        words, where = AtPlace(L["%1$s, I had one of the %2$s I needed for “%3$s”.##zone"],
            "%1$s, I had one of the %2$s I needed for “%3$s”.", names, title)
        words = words or Fmt(L["I had one of the %1$s I needed for “%2$s”."], names, title)
    else
        words, where = AtPlace(L["%1$s, I had some of the %2$s I needed for “%3$s”.##zone"],
            "%1$s, I had some of the %2$s I needed for “%3$s”.", names, title)
        words = words or Fmt(L["I had some of the %1$s I needed for “%2$s”."], names, title)
    end
    local unit = {}
    local claim = QuestClaim(record, words, hunt and "recorded-hunt-progress" or "recorded-item-progress", nil, unit)
    local fields = claim.sources[1].fields
    fields[#fields + 1] = "objective"
    claim.at = reading.at
    for _, source in ipairs(reading.sources) do claim.sources[#claim.sources + 1] = source end
    if where then
        claim.sources[#claim.sources + 1] = { record = stop, fields = { "kind", "from", "to", "mapID", "subZone" } }
        return words, { claim, Text.Narrative.PlaceClaim("quest.place",
            hunt and "recorded-hunt-place" or "recorded-collection-place", record, stop, stop, reading.at, words, unit) }, reading.at
    end
    return words, { claim }, reading.at
end

local function ProgressAt(record, title)
    return function(place, segment)
        local template = L["I made progress on “%1$s” %2$s.##zone"]
        local where = Text.Narrative.Place(place, template == "I made progress on “%1$s” %2$s.")
        if not where then return end
        local words, unit = Fmt(template, title, where), {}
        local progress = QuestClaim(record, words, "recorded-quest-state", nil, unit)
        local fields = progress.sources[1].fields
        fields[#fields + 1] = "objective"
        return words, { progress, Text.Narrative.PlaceClaim("quest.place", "recorded-progress-place",
            record, place, segment, record.t, words, unit) }
    end
end

local function RecalledWork(prior, record, title)
    local progress = prior.state == "progress"
    if ns.DayStart(prior.t) == ns.DayStart(record.t) then
        return Fmt(progress and L["I’d made progress on “%s” earlier that day."]
            or L["I’d finished the work for “%s” earlier that day."], title)
    end
    local day = ns.UI.Format.DayMonth(prior.t, record.t)
    return Fmt(progress and L["I’d made progress on “%1$s” on %2$s."]
        or L["I’d finished the work for “%1$s” on %2$s."], title, day)
end

local function RemovalStory(entry, journey, episode, owner, add)
    local record = episode.current
    if entry.kind ~= "day" or record.state ~= "unknown" or not record.title
        or RecordedDevelopment(owner, record) ~= "unknown" then return end
    local stateAtRemoval, earlier = EarlierWork(journey, owner, record)
    if not stateAtRemoval then return end
    local title = Text.Written(record.title)
    local words = Fmt(L["“%s” was gone from my quest log."], title)
    local id = ("quest:%s:%s"):format(record.questID, record.cycle)
    local ending = { id = id, at = record.t, title = title, text = words, priority = 52,
        questDevelopment = "unknown", questContinuity = true, records = { record },
        claims = { QuestClaim(record, words, "recorded-quest-removal") } }
    LinkQuestContinuation(ending, journey, entry, record, QuestContinuation(journey, entry, record))
    local start = episode.start
    if start and start.title == record.title and ObservedDevelopment(owner, start) == "accepted" then
        local acceptance = Fmt(WORDS.accepted, title)
        ending.sources = { acceptance }
        ending.sourceClaims = { { QuestClaim(start, acceptance, "recorded-quest-acceptance") } }
    end
    if earlier.t >= PlayRange(entry, record.t) and earlier.state and earlier.title == record.title then
        local state = earlier.state
        local work, claims, at
        if state == "objectivesMet" then
            work, claims = Text.FinalQuestItem(entry, journey, earlier)
            if not work then work, claims = FinalQuestHunt(entry, journey, earlier) end
            if not work then
                work = ObjectivesLine(title, Landmark(entry, earlier))
                claims = { QuestClaim(earlier, work, "recorded-objective-state", Landmark(entry, earlier)) }
            end
        else
            work, claims, at = ProgressObjective(entry, journey, earlier, title, record.t)
            if not work then
                work = Fmt(WORDS.progress, title)
                local claim = QuestClaim(earlier, work, "recorded-quest-progress")
                local fields = claim.sources[1].fields
                fields[#fields + 1] = "objective"
                claims = { claim }
            end
        end
        local workID = "quest-work:" .. id
        local function Follow(previous)
            if previous.id == workID and not (previous.manuallyChosen or ending.manuallyChosen) then
                local continuation = L["Later, the quest was gone from my log."]
                local claim = QuestClaim(record, continuation, "recorded-quest-removal")
                claim.sources[2] = { record = earlier, fields = { "questID", "cycle", "t", "title" } }
                return continuation, nil, nil, nil, { claim }
            end
        end
        ending.follow = Follow
        add(Text.Story({ id = workID, at = at or earlier.t, title = title, text = work,
            claims = claims, priority = 52, records = { earlier }, questDevelopment = state, questContinuity = true }))
    end
    add(Text.Story(ending))
    return true
end

local function ItemReading(owner, observation)
    if not observation or (observation.me and observation.me ~= owner)
        or observation.custom or observation.customOf or observation.inserted then return end
    local ref = ns.History.Ref(observation, "questObjectiveObservations")
    if not ref or ns.History.IsErased(owner, ref) then return end
    local changes = observation.changes
    local change = changes and #changes == 1 and changes[1]
    if change and change.kind == "item" then return change end
end

-- A verified later count can be a development of its own. The comparison
-- establishes a state on this date, including when it spans travel.
local function DatedItemAdvance(owner, journey, dates, record)
    if record.encounter or not record.title or RecordedDevelopment(owner, record) ~= "progress" then return end
    local observation = Quests.ObjectiveObservation(journey, record)
    local change = ItemReading(owner, observation)
    if not (CountedGain(change) and change.from > 0 and not change.done
        and change.to < change.need and type(observation.from) == "number" and observation.from < observation.t
        and ns.JourneyDays.DateOf(dates, observation.from) < ns.JourneyDays.DateOf(dates, observation.t)) then return end
    local objective = record.objective
    if change.index ~= objective.index or change.from ~= objective.from
        or change.to ~= objective.to or change.need ~= objective.need then return end
    local name, title = Text.Written(change.key), Text.Written(record.title)
    if name == "" or title == "" then return end
    local english = ns.Locale.Is("enUS")
    local numbers = english and Text.WORDS or {}
    local head, rest
    if english then head, rest = name:match("^(.-)( of .+)$") end
    local item = head and Text.ItemWord(change.need, head) .. rest or Text.ItemWord(change.need, name)
    local words = Fmt(L["I had %1$s of the %2$s %3$s I needed for “%4$s”."],
        numbers[change.to] or tostring(change.to), numbers[change.need] or tostring(change.need),
        item, title)
    local claim = QuestClaim(record, words, "recorded-dated-item-progress")
    claim.sources[1].fields[#claim.sources[1].fields + 1] = "objective"
    claim.sources[2] = ObjectiveChangeSource(observation, change)
    local id = ("quest-progress:%s"):format(record.diaryRecordID)
    return { id = id, text = words, at = record.t, title = title, priority = 50,
        claims = { claim }, records = { record, observation }, questDevelopment = "progress", questContinuity = true }
end

-- An opening with recorded work can give a quiet date a subject. The work
-- changes selection; the acceptance sentence still claims only the opening.
local function WorkedOnOpening(owner, journey, dates, record)
    if ObservedDevelopment(owner, record) ~= "accepted" then return end
    local day = ns.JourneyDays.DateOf(dates, record.t)
    for _, observation in ipairs(ns.Journey.Range(journey, "questObjectiveObservations", record.t + 1,
        record.t + 2 * ns.DAY)) do
        if SameAttempt(record, observation) and ns.JourneyDays.DateOf(dates, observation.t) == day then
            local change = ItemReading(owner, observation)
            if change and change.done == false and type(change.to) == "number" and change.to > 0
                and type(change.need) == "number" and change.to < change.need then return true end
        end
    end
end

local function QuestEpisode(entry, journey, episode, dates, add)
        local record = episode.current
        local cycle = ns.JourneyID(record.cycle)
        local owner = entry.me or ns.ownGUID
        if RemovalStory(entry, journey, episode, owner, add) then return end
        local turnedIn = record.state == "turnedIn"
        local reward = Text.QuestReward(record)
        local start
        if turnedIn and record.acceptedAt then
            local from = PlayRange(entry, record.t)
            if record.acceptedAt < (from or -math.huge) then
                start = RecordedStart(journey, owner, record)
                if start then episode.start = nil end
            end
        end
        local continuation = QuestContinuation(journey, entry, record)
        local later = continuation and continuation.t > record.t
        local accepted, nativePrior, stagePrior = start or episode.start
        local nativeHandIn = entry.kind == "day" and turnedIn and Quests.ObservedQuestStep(owner, record)
        if nativeHandIn and accepted and accepted.title == record.title and accepted.t < record.t then
            local prior = Quests.PreviousHandIn(owner, accepted)
            if prior and prior.title then
                if prior.t < PlayRange(entry, record.t) then nativePrior = prior
                elseif prior.title == record.title then stagePrior = prior end
            end
        end
        local previousStep = turnedIn and not nativePrior and ns.StoryChapters.EarlierQuestStep(entry, record)
        local earlierStep = not start and previousStep
        local earlierLine = earlierStep and ns.StoryChapters.EarlierHandIn(earlierStep, record)
        local finale = Curated(entry, record)
        local witnesses = TurnInCompany(entry, record) or {}
        local witnessNames = WitnessNames(witnesses)
        local companionFact = Companion(journey, record, (start or episode.records[1]).t)
        local share = companionFact and companionFact.state == "acceptedShare" and companionFact or nil
        local shared = turnedIn and share ~= nil
        -- The share has its own story and receipt. The hand-in can use the
        -- relation when the planner has selected both facts.
        if share then companionFact = nil end
        if companionFact and entry.kind == "day" then
            for _, step in ipairs(episode.records) do
                local company = Text.PartyQuestCompany(entry, journey, step)
                if company and company[companionFact.guid] then
                    companionFact = nil
                    break
                end
            end
        end
        local objectives = turnedIn and episode.metObjectives
        local earlierItem, earlierItemClaims, itemScene, itemWording
        if entry.kind == "day" and objectives and objectives.t < record.t and not finale then
            earlierItem, earlierItemClaims, itemScene, itemWording = Text.FinalQuestItem(entry, journey, objectives)
        end
        local passage, passageSources, researchedTitle, passageCombat
        if entry.kind == "day" then
            passage, passageSources, researchedTitle, passageCombat =
                ns.QuestPassages.Select(entry.me or ns.ownGUID, record, entry.from, earlierItem ~= nil)
        end
        local rawTitle = record.title or finale and finale.title or researchedTitle
        local title = rawTitle and Text.Written(rawTitle)
        local quoted = title and Fmt(L["“%s”"], title)
        local arc = turnedIn and title and ns.ChronicleBridge.Quest(ns.ownGUID, record.questID)
        local finishedChain = arc and arc.total and arc.total > 1 and arc.step == arc.total
        local place = Landmark(entry, record)
        local handInPlace = turnedIn and not finale and place
        local recipient = Recipient(record)
        local retry = record.retryCount and not (record.custom or record.customOf or record.inserted)
        local batchable = not (finale or start or finishedChain or retry) and (handInPlace or recipient and record.mapID)
        local objectivePlace = episode.metObjectives and Landmark(entry, episode.metObjectives)
        local standout = reward or recipient or shared or later or earlierStep or finishedChain or record.state == "objectivesMet"
            or record.state == "failed" or retry and (turnedIn or record.state == "accepted")
            or turnedIn and (start or episode.metObjectives)
        local line, beat, statedStart, statedCompanion, sourceLines, finaleClaims, namedLine
        local handInWords, acceptanceWords, shareCanJoin
        if title then
            beat = { id = record.questID, cycle = record.cycle, arc = arc,
                turnedIn = turnedIn, share = shared and share or nil,
                companion = companionFact, title = title, quoted = quoted,
                witnesses = witnessNames and witnesses, place = handInPlace, recipient = not finale and recipient or nil,
                singleWitness = #witnesses == 1 and (not companionFact or companionFact.guid == witnesses[1])
                    and (not share or share.guid == witnesses[1]) and witnesses[1],
                startedEarlier = start, earlierStep = earlierStep, finale = finale, record = record, reward = reward }
        end
        if finale then
            -- The curated ending and the ordinary turn-in are one fact.
            line, finaleClaims = ns.QuestFinales.Reading(finale)
        else
            line = record.state == "objectivesMet" and title and ObjectivesLine(title, place) or Sentence(episode, handInPlace)
            namedLine = recipient and line
            statedStart = turnedIn and episode.start
                or record.state == "unknown" and episode.start
        end
        if not line and passage then line = passage.prose end
        if line and beat then
            local guestStep, guests, guestNames
            if not (shared or finale or record.custom or record.customOf or record.inserted)
                and (not passage or earlierItem) then
                guestStep, guests, guestNames = QuestGuests(entry, episode)
                if passage and guestStep ~= objectives then guestStep, guests, guestNames = nil, nil, nil end
            end
            local chapterFrom = start and start.t or earlierStep and earlierStep.t
            if turnedIn and not finale then
                -- Keep the acceptance in Details when the objectives lead
                -- straight to the hand-in or the hand-in stands on its own.
                local separateObjectives = objectives and objectives.t < record.t and (earlierItem or not objectives.encounter)
                local guestAtItem = earlierItem and guestStep == objectives
                local standalone = separateObjectives and (not companionFact or guestAtItem) or witnessNames
                shareCanJoin = not statedStart or standalone
                if statedStart and (shared or standalone) then
                    sourceLines = { Fmt(WORDS.accepted, title) }
                    namedLine = recipient and Text.NamedQuestHandIn(record, quoted, handInPlace)
                    line = namedLine or (handInPlace and Fmt(L["I turned in %1$s %2$s.##zone"], quoted, handInPlace)
                        or Fmt(WORDS.turnedIn, title))
                end
                if not (recipient or shared or start or companionFact and not witnessNames) then
                    local samePlace = handInPlace and objectives
                        and record.mapID == objectives.mapID and record.subZone == objectives.subZone
                    beat.afterProgress = function(progress)
                        if progress.preferOutcome and not (witnessNames or beat.beforeProgress)
                            and (samePlace or not (objectivePlace or handInPlace)) then
                            local result = handInPlace and Text.Capital(Fmt(L["%1$s, I finished the work for “%2$s” and turned it in.##zone"], handInPlace, title))
                                or Fmt(L["I finished the work for “%s” and turned it in."], title)
                            return earlierLine and (result .. " " .. earlierLine) or result, ""
                        end
                        local handIn = HandInContinuation(handInPlace)
                        return earlierLine and (handIn .. " " .. earlierLine) or handIn
                    end
                    if statedStart and not sourceLines then
                        local words = Fmt(WORDS.accepted, title)
                        beat.beforeProgress = { at = statedStart.t, text = words,
                            claims = statedStart.title == record.title
                                and { QuestClaim(statedStart, words, "recorded-quest-acceptance") } or nil }
                        if not earlierLine and beat.beforeProgress.claims then
                            beat.handInAfterNote = function()
                                local ending = handInPlace and Fmt(L["I turned in %1$s %2$s.##zone"], quoted, handInPlace)
                                    or Fmt(WORDS.turnedIn, title)
                                return ending, { QuestClaim(record, ending, "recorded-quest-milestone", handInPlace) }
                            end
                        end
                    end
                end
            end
            if start and not finale then
                handInWords = line
                if ns.DayStart(start.t) == ns.DayStart(record.t) then
                    acceptanceWords = L["I’d taken it on earlier that day."]
                else
                    acceptanceWords = Fmt(L["I’d taken it on %s."],
                        ns.UI.Format.DayMonth(start.t, record.t))
                end
                line = handInWords .. " " .. acceptanceWords
            end
            if companionFact and not guests and #witnesses == 0 and (standout or finale) then
                line = line .. " " .. Fmt(L["%s had the same quest."],
                    Text.Written(ns.Characters.FullName(companionFact.guid)))
                statedCompanion = true
            end
            if earlierLine then line = line .. " " .. earlierLine end
            if batchable and not statedCompanion and (not statedStart or sourceLines) then
                beat.handIn = record
            end
            local records = { record }
            if finale then records[#records + 1] = finale end
            if statedStart and statedStart ~= record then records[#records + 1] = statedStart end
            if statedCompanion then records[#records + 1] = companionFact end
            local evidence = {}
            if earlierStep then evidence[#evidence + 1] = earlierStep end
            if companionFact and not (statedCompanion or guests) then evidence[#evidence + 1] = companionFact end
            local function StillThere()
                if ns.Journey.Mine() ~= journey then return false end
                return RecordedStart(journey, owner, record) == start
            end
            local development = RecordedDevelopment(owner, record)
            local candidate = { text = line, at = record.t, records = records, title = title,
                evidence = evidence, sources = sourceLines,
                sourceClaims = sourceLines and statedStart and statedStart.title == record.title
                    and { { QuestClaim(statedStart, sourceLines[1], "recorded-quest-acceptance") } } or nil,
                claims = finaleClaims, sharedOutcome = finale,
                objectiveCompletion = record.state == "objectivesMet" and not (statedCompanion or finale) and record or nil,
                id = cycle and ("quest:%s:%s"):format(record.questID, cycle) or nil,
                chapterFrom = chapterFrom, chapterTo = chapterFrom and record.t,
                person = statedCompanion and companionFact.guid or nil,
                automatic = not not (standout or finale or turnedIn and witnessNames), detailsOnly = not standout and not turnedIn,
                priority = finale and 61 or start and 57 or standout and 52 or witnessNames and 50 or 46,
                quest = beat, join = CanJoin, compose = Compose, questClimax = finishedChain,
                questDevelopment = development,
                arrivalAction = record.mapID and (development == "turnedIn" or development == "objectivesMet"),
                routineTurnIn = turnedIn and not (reward or recipient or finale or shared or earlierStep or finishedChain or retry),
                supporting = turnedIn and not standout and not finale
                    and (beat.singleWitness and companionFact ~= nil or arc and arc.chapterID ~= nil),
                relatedAt = chapterFrom,
                relatedLabel = start and L["Read the quest’s beginning"] or earlierStep and L["Read the earlier chapter"],
                relatedAvailable = start and StillThere,
            }
            if witnessNames then
                candidate.sources = candidate.sources or {}
                candidate.sources[#candidate.sources + 1] = ns.Plural(#witnesses,
                    L["%1$s, %2$s was nearby for the hand-in of %3$s.|%1$s, %2$s were nearby for the hand-in of %3$s.##plural"],
                    ns.UI.Format.Clock(record.t), witnessNames, quoted)
            end
            if start and previousStep then
                candidate.sources = candidate.sources or {}
                candidate.sources[#candidate.sources + 1] = ns.StoryChapters.EarlierHandIn(previousStep, record)
            end
            if acceptanceWords and start.title == record.title and line == handInWords .. " " .. acceptanceWords then
                candidate.claims = { QuestClaim(record, handInWords, "recorded-quest-milestone", handInPlace, nil, recipient),
                    QuestClaim(start, acceptanceWords, "recorded-quest-acceptance") }
            elseif beat.handIn and not earlierLine then
                candidate.claims = { QuestClaim(record, line, "hand-in-at-recorded-place", handInPlace, nil, recipient) }
            elseif not (statedCompanion or finale or start or statedStart or earlierStep or finishedChain) then
                candidate.claims = { QuestClaim(record, line, record.state == "objectivesMet" and "recorded-objective-state"
                    or "recorded-quest-state", record.state == "objectivesMet" and place or handInPlace, nil, recipient) }
            elseif statedStart and not (companionFact or finale or start or earlierStep or finishedChain)
                and statedStart.title == record.title and line == Sentence(episode, handInPlace) then
                local unit = {}
                candidate.claims = { QuestClaim(statedStart, line, "recorded-quest-sequence", nil, unit),
                    QuestClaim(record, line, "recorded-quest-sequence", handInPlace, unit, recipient) }
            elseif namedLine then
                local unit = {}
                candidate.claims = { Text.NamedQuestHandInClaim(record, namedLine, handInPlace, unit) }
                if statedStart and not sourceLines then
                    candidate.claims[#candidate.claims + 1] = QuestClaim(statedStart, namedLine,
                        "recorded-quest-acceptance", nil, unit)
                end
            end
            local resumedCompletion
            local objectiveDeed
            if record.state == "objectivesMet" and not (finale or statedCompanion) then
                local claims
                if not record.encounter then resumedCompletion, claims = ResumedLine(entry, journey, record) end
                if resumedCompletion then
                    candidate.text, candidate.claims = resumedCompletion, claims
                elseif entry.kind == "day" then
                    objectiveDeed, claims = Text.FinalQuestItem(entry, journey, record)
                    if not objectiveDeed then objectiveDeed, claims = FinalQuestHunt(entry, journey, record) end
                    if objectiveDeed then candidate.text, candidate.claims = objectiveDeed, claims end
                end
                candidate.chainMilestone = not (resumedCompletion or objectiveDeed or record.encounter or companionFact or witnessNames)
            end
            LinkQuestContinuation(candidate, journey, entry, record, continuation)
            local relatedOutcome = turnedIn and continuation
            if turnedIn then
                local accepted = statedStart and Fmt(WORDS.accepted, title)
                local acceptance = accepted and statedStart.title == record.title
                    and QuestClaim(statedStart, accepted, "recorded-quest-acceptance")
                Text.PartyQuestHandIns(entry, record, candidate, accepted, acceptance)
                if finale and candidate.text == line and not (companionFact or witnessNames
                    or record.custom or record.customOf or record.inserted) then
                    candidate.finaleScene = { finale = finale, handIn = record, recipient = recipient,
                        place = place, callback = earlierLine }
                end
                if recipient and (passage and place or finale and not candidate.finaleScene or candidate.text ~= line) then
                    local detail = Text.NamedQuestHandIn(record, quoted, place)
                    candidate.sources, candidate.sourceClaims = candidate.sources or {}, candidate.sourceClaims or {}
                    candidate.sources[#candidate.sources + 1] = detail
                    candidate.sourceClaims[#candidate.sources] = { Text.NamedQuestHandInClaim(record, detail, place) }
                end
                Text.QuestRegroup(entry, record, candidate)
                local acceptance = start or statedStart
                if entry.kind == "day" and recipient and record.mapID and candidate.text == line
                    and not (finale or finishedChain or previousStep or companionFact or candidate.people or episode.metObjectives
                        or record.custom or record.customOf or record.inserted)
                    and (not acceptance or acceptance.title == record.title and acceptance.t < record.t
                        and ns.DayStart(acceptance.t) == ns.DayStart(record.t)) then
                    beat.namedHandIn = true
                    if acceptance and not sourceLines then
                        local words = Fmt(L["I took on “%s” earlier that day."], title)
                        beat.acceptanceDetail = { text = words,
                            claims = { QuestClaim(acceptance, words, "recorded-quest-acceptance") } }
                    end
                end
            end
            local resumed, resumedClaims
            if objectives and objectives.t < record.t and not finale and objectives.title == rawTitle and not objectives.encounter then
                resumed, resumedClaims = ResumedLine(entry, journey, objectives)
            end
            local objectivesID = cycle and ("quest-objectives:%s:%s"):format(record.questID, cycle) or nil
            if resumed and candidate.text == line and not (statedCompanion or witnessNames or previousStep or finishedChain) then
                local handIn = HandInContinuation(handInPlace, recipient)
                beat.afterProgress = nil
                candidate.follow = function(previous)
                    if previous.id ~= objectivesID or candidate.manuallyChosen or previous.manuallyChosen
                        or ns.JournalMemories.GetEncounterNote(entry.me or ns.ownGUID, candidate.id)
                        or ns.JournalMemories.GetEncounterNote(entry.me or ns.ownGUID, previous.id) then return end
                    return handIn, nil, nil, nil,
                        { QuestClaim(record, handIn, "recorded-quest-milestone", handInPlace, nil, recipient) }
                end
            end
            local synced = Text.PartyQuestObjectives(entry, record)
            local earlierObjectives = episode.metObjectives
            local syncedEarlier = earlierObjectives and earlierObjectives ~= record
                and Text.PartyQuestObjectives(entry, earlierObjectives)
            local describeGuests = guests and not (candidate.people or candidate.follow or synced
                or syncedEarlier and guestStep == earlierObjectives)
            local guestsAtEarlierCompletion = describeGuests and objectives and guestStep == objectives
                and objectives.t < record.t and objectives.title == rawTitle and not resumed
            if describeGuests and not guestsAtEarlierCompletion then
                local completionScope = guestStep == record and record.state == "objectivesMet"
                    and not (resumedCompletion or objectiveDeed) and entry
                DescribeGuests(candidate, guestStep, guests, guestNames, entry, completionScope)
            end
            if synced then ApplySyncedObjectives(candidate, synced) end
            ApplyPassage(owner, record, candidate, passage, passageSources, passageCombat)
            if handInPlace and not recipient and not (record.custom or record.customOf or record.inserted)
                and candidate.claims and #candidate.claims == 1
                and candidate.claims[1].predicate == "quest.turned-in"
                and candidate.text == Fmt(L["I turned in %1$s %2$s.##zone"], quoted, handInPlace) then
                beat.stopLead = Text.Capital(Fmt(L["%1$s, I turned in “%2$s”.##zone"], handInPlace, title))
                beat.withoutPlace = Fmt(WORDS.turnedIn, title)
            end
            if retry and turnedIn and candidate.text == line and not (finale or candidate.people or candidate.follow
                or statedCompanion or witnessNames or previousStep or finishedChain) then
                local words = RetryEnding(title, handInPlace, recipient)
                candidate.text = words
                candidate.claims = { QuestClaim(record, words, "hand-in-after-recorded-retry", handInPlace, nil, recipient) }
                candidate.join, candidate.compose = nil, nil
                beat.namedHandIn, beat.stopLead, beat.withoutPlace = nil, nil, nil
            end
            local retries, retryClaim = RetryDetail(record, title)
            if retries then
                candidate.sources, candidate.sourceClaims = candidate.sources or {}, candidate.sourceClaims or {}
                candidate.sources[#candidate.sources + 1] = retries
                candidate.sourceClaims[#candidate.sources] = { retryClaim }
            end
            if not passageCombat then DescribeCombat(candidate, entry, record) end
            if nativeHandIn and candidate.text == line and not (passage or finale or retry or record.handInItem
                or previousStep or start or candidate.follow or candidate.people or statedCompanion or earlierItem) then
                local prior = stagePrior or ns.StoryChapters.PreviousQuestStage(entry, journey, record, function(other)
                    return Quests.ObservedQuestStep(owner, other)
                end)
                if prior and prior.t >= (entry.from or record.t) then
                    ApplyQuestStage(candidate, prior, statedStart, objectives, objectivePlace, owner)
                end
            end
            if earlierItem and not candidate.follow then
                local acceptance = statedStart and statedStart.title == record.title and statedStart.t < objectives.t
                local ordinary = not passage and candidate.text == line and not (candidate.people or statedCompanion
                    or witnessNames or guests and not guestsAtEarlierCompletion or syncedEarlier or start or previousStep or arc
                    or retry or record.custom or record.customOf or record.inserted) and (not statedStart or acceptance)
                if passage or ordinary then
                    if ordinary and recipient and not guests then
                        ApplyRecordedDelivery(owner, candidate, statedStart, sourceLines ~= nil)
                    end
                    local detail = acceptance and not (sourceLines or candidate.people) and statedStart
                    ContinueAfterItem(candidate, objectives, itemScene, itemWording, detail, owner, passage, journey)
                end
            end
            if entry.kind == "day" and turnedIn and candidate.text == line
                and not (finale or passage or retry or statedCompanion or witnessNames or guests
                    or previousStep or finishedChain or candidate.follow or candidate.questPickup or candidate.people) then
                local reminder, proof, prior
                if relatedOutcome and (not objectives or objectives.t == relatedOutcome.t)
                    and relatedOutcome.title == record.title then
                    reminder = RecalledWork(relatedOutcome, record, title)
                elseif not relatedOutcome and nativePrior then
                    prior = nativePrior
                    if prior.title == record.title then
                        reminder = Fmt(L["I’d finished the previous part of “%s” before taking on the next."], title)
                    else
                        reminder = Fmt(L["I’d finished “%1$s” before taking on “%2$s”."], Text.Written(prior.title), title)
                    end
                end
                if reminder then
                    local words = reminder .. " " .. HandInContinuation(handInPlace, recipient)
                    local unit = {}
                    if prior then
                        proof = Text.Narrative.Claim("quest.accepted", "recorded-prerequisite-continuation", accepted.t, words, {
                            { record = accepted, fields = { "questID", "cycle", "state", "title", "t", "prerequisiteQuestID", "prerequisiteHandIn" } },
                            { record = prior, fields = { "questID", "cycle", "state", "title", "t" } },
                        }, { quest = accepted.questID, cycle = accepted.cycle }, unit)
                        candidate.automatic, candidate.priority = true, math.max(55, candidate.priority)
                        candidate.relatedAt, candidate.relatedLabel = prior.t, L["Read the earlier chapter"]
                        candidate.relatedAvailable = function() return Quests.PreviousHandIn(owner, accepted) ~= nil end
                    else
                        local progress = relatedOutcome.state == "progress"
                        if relatedOutcome.outcome == "readyAgain" then
                            proof = Text.Narrative.Claim("quest.ready-again", "earlier-recorded-objectives", relatedOutcome.t, words,
                                { { record = relatedOutcome, fields = { "questID", "cycle", "t", "title", "outcome" } } },
                                { quest = record.questID, cycle = record.cycle }, unit)
                        else
                            proof = QuestClaim(relatedOutcome, words,
                                progress and "earlier-recorded-progress" or "earlier-recorded-objectives", nil, unit)
                        end
                        if progress then
                            local fields = proof.sources[1].fields
                            fields[#fields + 1] = "objective"
                        end
                    end
                    candidate.text = words
                    candidate.claims = { proof, QuestClaim(record, words, "recorded-quest-milestone", handInPlace, unit, recipient) }
                    if prior then
                        -- Keep the ordinary acceptance proof available if the earlier link is erased.
                        candidate.claims[#candidate.claims + 1] = QuestClaim(accepted, words, "recorded-quest-acceptance", nil, unit)
                    end
                    candidate.join, candidate.compose, candidate.routineTurnIn = nil, nil, nil
                    beat.handIn, beat.namedHandIn, beat.stopLead, beat.withoutPlace = nil, nil, nil, nil
                end
            end
            if entry.kind == "day" and turnedIn and recipient and candidate.text == line
                and not (passage or finale or retry or statedCompanion or witnessNames or guests or start
                    or previousStep or finishedChain or earlierItem or candidate.follow or candidate.people) then
                ApplyRecordedDelivery(owner, candidate, statedStart, sourceLines ~= nil)
            end
            if candidate.questDevelopment == "progress" and not (candidate.outline or candidate.people)
                and candidate.text == Fmt(WORDS.progress, title) and candidate.claims and #candidate.claims == 1 then
                local development, claims, ended = ProgressObjective(entry, journey, record, title)
                if development then
                    candidate.text, candidate.claims, candidate.at = development, claims, ended
                else
                    local advance = dates and DatedItemAdvance(owner, journey, dates, record)
                    if advance then
                        candidate.text, candidate.claims, candidate.records = advance.text, advance.claims, advance.records
                        candidate.priority, candidate.questContinuity = advance.priority, true
                        candidate.automatic, candidate.detailsOnly = true, nil
                    else
                        candidate.placeReading = { record = record, write = ProgressAt(record, title) }
                    end
                end
            end
            if nativeHandIn and candidate.routineTurnIn and not (candidate.questPickup or candidate.follow or candidate.outline) then
                candidate.sceneHandIn = { record = record, title = title, words = Fmt(WORDS.turnedIn, title),
                    claim = function(words, unit, place)
                        return QuestClaim(record, words, "recorded-quest-milestone", place, unit)
                    end }
            end
            if nativeHandIn and recipient then
                local work = EarlierWork(journey, owner, record)
                if work and work.state == "objectivesMet" and work.title == record.title then
                    candidate.endsQuestWork = work
                end
            end
            local supplies = nativeHandIn and ns.AuctionSales.ApplyQuestPurchases(owner, record, candidate)
            if supplies then
                -- Hand-in shortcuts supply their own wording. Keep the
                -- complete scene when the hand-in has itemised spending.
                beat.handIn, beat.namedHandIn, beat.afterProgress, beat.stopLead, beat.withoutPlace = nil, nil, nil, nil, nil
                candidate.follow, candidate.join, candidate.sceneHandIn, candidate.arrivalHandIn = nil, nil, nil, nil
                candidate.routineTurnIn, candidate.questPickup, candidate.finaleScene = nil, nil, nil
            end
            if shared and shareCanJoin and not (finale or start or earlierLine or candidate.follow or candidate.outline)
                and candidate.text == line and candidate.claims and #candidate.claims == 1
                and candidate.claims[1].predicate == "quest.turned-in" then
                candidate.follow = function(previous)
                    if Text.Narrative.Source(previous.questShare) ~= Text.Narrative.Source(share)
                        or previous.at >= record.t or previous.manuallyChosen or candidate.manuallyChosen
                        or #ns.JournalMemories.EncounterNotes(owner, previous.at, record.t + 1) > 0 then return end
                    -- The two sentences keep separate claims so erasing
                    -- the share leaves a self-contained hand-in.
                    return candidate.text, nil, nil, nil, candidate.claims
                end
            end
            if dates and candidate.detailsOnly and record.state == "accepted"
                and WorkedOnOpening(owner, journey, dates, record) then
                candidate.automatic, candidate.detailsOnly = true, nil
                candidate.priority = math.max(candidate.priority, 52)
            end
            add(Text.Story(candidate))
            if syncedEarlier then
                local completion = { id = objectivesID, at = earlierObjectives.t, title = title,
                    priority = 52, records = { earlierObjectives }, followsStory = candidate.id,
                    questDevelopment = RecordedDevelopment(owner, earlierObjectives) }
                ApplySyncedObjectives(completion, syncedEarlier)
                add(Text.Story(completion))
            elseif objectives and objectives.t < record.t and not finale then
                local hunt, huntClaims
                if not (resumed or earlierItem) then hunt, huntClaims = FinalQuestHunt(entry, journey, objectives) end
                local words = resumed or earlierItem or hunt or ObjectivesLine(title, objectivePlace, true)
                local readinessDetail = (beat.observedDelivery or supplies) and not (resumed or earlierItem or hunt
                    or objectives.encounter or guestsAtEarlierCompletion)
                    and not ns.JournalMemories.GetEncounterNote(owner, objectivesID)
                    and (supplies or Text.Narrative.RecordedStop(journey, objectives, objectives.t, record, record.t, true))
                local completion = { id = objectivesID,
                    at = objectives.t, title = title, text = words, priority = 52, objectiveCompletion = objectives,
                    detailsOnly = not not readinessDetail,
                    questDevelopment = RecordedDevelopment(owner, objectives),
                    questItem = not resumed and earlierItem and objectives or nil,
                    chainMilestone = not (resumed or earlierItem or hunt or companionFact or witnessNames),
                    claims = resumedClaims or earlierItemClaims or huntClaims or objectives.title == rawTitle
                        and { QuestClaim(objectives, words, "recorded-objective-state", objectivePlace) } or nil,
                    records = { objectives }, followsStory = candidate.id,
                    questProgress = not (resumed or earlierItem or hunt) and { id = record.questID, cycle = record.cycle,
                        started = objectives.t, afterSetup = words, preferOutcome = true } }
                if guestsAtEarlierCompletion then
                    DescribeGuests(completion, guestStep, guests, guestNames, entry, not (earlierItem or hunt) and entry)
                end
                add(Text.Story(completion))
            end
        end
end

local function Episodes(entry, journey, add, checkpoint)
    local owner = entry.me or ns.ownGUID
    local dates = entry.kind == "day" and journey and { sittings = ns.Sittings.List(journey) }
    for _, episode in ipairs(EpisodesOf(entry)) do
        if checkpoint then checkpoint(true) end
        local current = episode.current
        QuestEpisode(entry, journey, episode, dates, add)
        if dates and #episode.records > 1 then
            local day = ns.JourneyDays.DateOf(dates, current.t)
            for _, record in ipairs(episode.records) do
                if record.state == "progress" and ns.JourneyDays.DateOf(dates, record.t) < day then
                    local earlier = DatedItemAdvance(owner, journey, dates, record)
                    if earlier then add(Text.Story(earlier)) end
                end
            end
        end
    end
end

Text.RegisterLines("quest", { at = 51, outing = false, lines = Lines, episodes = Episodes })

local function LaterObjectiveChange(entry, record, dates)
    if not ns.JourneyID(record.cycle) then return end
    local owner = entry.me or ns.ownGUID
    local date = dates and ns.JourneyDays.DateOf(dates, record.t)
    local function WithinReading(later)
        local at = later.t
        if type(at) ~= "number" or at <= record.t or entry.to and at >= entry.to then return false end
        local known = entry.knowledgeAt
        if known and (at > known or type(later.observedAt) == "number" and later.observedAt > known) then return false end
        return not date or ns.JourneyDays.DateOf(dates, at) == date
    end
    for _, later in ipairs(entry.questEpisodes or {}) do
        if (later.state == "objectivesMet" or EndsAttempt(later.state))
            and WithinReading(later) and SameAttempt(record, later) and ObservedDevelopment(owner, later) then
            return later, "state"
        end
    end
    for _, later in ipairs(entry.questObjectiveObservations or {}) do
        if later.outcome == "readyAgain" and WithinReading(later) and SameAttempt(record, later)
            and ObservedDevelopment(owner, later) then
            return later, "outcome"
        end
    end
end

local function ObjectiveReading(entry, record, passage, dates)
    if record.outcome == "stillReady" then
        if entry.kind ~= "day" then return end
        local owner = entry.me or ns.ownGUID
        local receipt = ObservedDevelopment(owner, record)
        local row = receipt and type(record.readySource) == "string" and ns.History.Resolve(owner, record.readySource)
        local prior = row and not row.hidden and row.record
        local state = prior and ObservedDevelopment(owner, prior)
        if (state ~= "objectivesMet" and state ~= "readyAgain") or prior.questID ~= record.questID
            or prior.title ~= record.title or prior.t >= record.t then return end
        local title = Text.Written(record.title)
        if title == "" then return end
        local words = Fmt(L["I was still ready to turn in “%s”."], title)
        return words, Text.Narrative.Claim("quest.still-ready", "readable-quest-at-new-scene", record.t, words, {
            { record = prior, fields = { "questID", "title", "t", prior.outcome and "outcome" or "state" } },
            { record = record, fields = { "questID", "title", "t", "outcome", "readySource" } },
        }, { quest = record.questID }), title
    end
    if record.outcome == "reopened" or record.outcome == "readyAgain" then
        local title = Text.Written(record.title)
        if title == "" then return end
        local place = Landmark(entry, record)
        local words, predicate
        if record.outcome == "reopened" then
            words = place and Text.Capital(Fmt(L["%1$s, I was no longer ready to turn in “%2$s”.##zone"], place, title))
                or Fmt(L["I was no longer ready to turn in “%s”."], title)
            predicate = "quest.objectives-reopened"
        else
            words = place and Fmt(L["I was %1$s, ready once more to turn in “%2$s”.##zone"], place, title)
                or Fmt(L["I was ready once more to turn in “%s”."], title)
            predicate = "quest.ready-again"
        end
        local fields = { "questID", "cycle", "t", "from", "title", "outcome" }
        if place then fields[7], fields[8] = "mapID", "subZone" end
        return words, Text.Narrative.Claim(predicate, "compared-quest-objectives", record.t, words,
            { { record = record, fields = fields } }, { quest = record.questID, cycle = record.cycle }), title
    end
    local title, remaining = Text.Written(record.title), Text.Written(record.lastObjective)
    if title == "" or remaining == "" then return end
    local count = record.lastObjectiveCount
    local fields = { "questID", "cycle", "t", "title", "lastObjective" }
    local resolution, field = LaterObjectiveChange(passage or entry, record, dates)
    local words
    if type(count) == "number" and count > 0 and count % 1 == 0 then
        local amount = ns.Locale.Is("enUS") and Text.WORDS[count] or tostring(count)
        -- Observe stores this count only for a typed item objective. It is
        -- the amount still needed, not evidence that I found or looted it.
        local item = Text.ItemWord(count, remaining)
        words = Fmt(resolution and L["Earlier, I still needed %1$s %2$s for “%3$s”."]
            or L["I still needed %1$s %2$s for “%3$s”."], amount, item, title)
        fields[#fields + 1] = "lastObjectiveCount"
    else
        words = Fmt(resolution and L["Earlier, I still had to finish the “%2$s” objective for “%1$s”."]
            or L["I still had to finish the “%2$s” objective for “%1$s”."], title, remaining)
    end
    local sources = { { record = record, fields = fields } }
    if resolution then
        sources[2] = { record = resolution, fields = { "questID", "cycle", "t", field } }
    end
    local claim = Text.Narrative.Claim("quest.last-objective", "recorded-last-objective", record.t, words,
        sources, { quest = record.questID, cycle = record.cycle })
    return words, claim, title, resolution
end

local function ObjectiveLines(entry, _, _, _, passage)
    local blocks, includedLast = {}, false
    for _, record in ipairs(entry.questObjectiveObservations or {}) do
        if record.outcome or not includedLast then
            local words, claim = ObjectiveReading(entry, record, passage)
            if words then
                blocks[#blocks + 1] = { key = tostring(record.diaryRecordID), text = words, claims = { claim } }
                if record.lastObjective then includedLast = true end
            end
        end
    end
    if #blocks == 1 then return blocks[1].text, nil, blocks[1].claims end
    if #blocks > 1 then return blocks end
end

local function LastObjectiveEpisodes(entry, journey, add)
    local owner = entry.me or ns.ownGUID
    local dates = entry.kind == "day" and journey and { sittings = ns.Sittings.List(journey) }
    for _, record in ipairs(entry.questObjectiveObservations or {}) do
        local words, claim, title, resolution = ObjectiveReading(entry, record, nil, dates)
        if words then
            add(Text.Story({ id = ("quest-last-objective:%s:%s"):format(record.questID, record.diaryRecordID),
                at = record.t, title = title, text = words, priority = 50,
                records = { record }, claims = { claim },
                questDevelopment = RecordedDevelopment(owner, record),
                questContinuity = record.outcome == "stillReady" or nil,
                automatic = record.outcome ~= nil or not resolution }))
        end
    end
end

Text.RegisterLines("lastQuestObjective", { at = 51.5, outing = false,
    lines = ObjectiveLines, episodes = LastObjectiveEpisodes })
