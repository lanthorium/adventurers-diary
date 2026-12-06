local _, ns = ...
local Text, Chapters = ns.UI.JourneyText, ns.StoryChapters
local L, Fmt = ns.L, ns.Fmt

local function QuestLine(fact, recovered, before, returned)
    if fact.state ~= "turnedIn" or not fact.title then return end
    local title = Text.Written(fact.title)
    local place = recovered and fact.zone and ns.ZoneIn(nil, fact.zone)
    if before then
        local previous = Text.Written(before.title)
        return place and Fmt(L["After “%1$s”, I turned in “%2$s” %3$s.##zone"], previous, title, place)
            or Fmt(L["After “%1$s”, I turned in “%2$s”."], previous, title)
    end
    if place and returned then return Fmt(L["Back %1$s, I turned in “%2$s”.##zone"], place, title) end
    return place and Text.Capital(Fmt(L["%1$s, I turned in “%2$s”.##zone"], place, title))
        or Fmt(L["I turned in “%s”."], title)
end

local function ArchiveReturn(scope, journey)
    if scope.kind ~= "day" or scope.me ~= ns.ownGUID or scope.forEdition or not scope.chronicleHistory
        or not scope.chronicle or #scope.chronicle == 0
        or (journey and journey.startedAt and scope.from >= journey.startedAt) then return end
    local places, last, conflict = {}, nil, false
    for _, fact in ipairs(scope.chronicleHistory.dated) do
        if fact.t >= scope.from then break end
        if fact.zone and (fact.kind == "place" or fact.state == "turnedIn") then
            places[fact.zone] = fact
            if not last or fact.t > last.t then last, conflict = fact, false
            elseif fact.zone ~= last.zone then conflict = true end
        end
    end
    if not last or conflict then return end
    local day = ns.DayStart(scope.from)
    return function(fact)
        local earlier = places[fact.zone]
        if earlier and earlier.t < last.t and ns.DayStart(fact.t) == day then return { earlier, last } end
    end
end

local function ChronicleLine(fact)
    if fact.kind == "quest" then return QuestLine(fact) end
    local label = fact.subZone or fact.title or fact.zone
    if not label then return end
    label = Text.Written(label)
    if fact.kind == "place" then return Fmt(L["I reached %s."], label) end
    if fact.kind == "book" then return Fmt(L["I opened “%s”."], label) end
    if fact.kind == "tale" then return Fmt(L["A tale from %s played."], label) end
end

local function Source(fact, readingAt)
    local label = fact.title or fact.subZone or fact.zone
    if not label then return end
    local format = ns.UI.Format
    local line = Fmt(L["%1$s at %2$s"], Text.Written(label), format.Clock(fact.t))
    if readingAt and ns.DayStart(fact.t) ~= ns.DayStart(readingAt) then
        return Fmt(L["%1$s on %2$s"], line, format.DayMonth(fact.t, readingAt))
    end
    return line
end

local function AddArchivedArrivals(scope, journey, add)
    if scope.kind ~= "day" or scope.forEdition then return end
    local cutoff = journey and journey.startedAt or math.huge
    local zonesAt = {}
    for _, fact in ipairs(scope.chronicle or {}) do
        if fact.t < cutoff and fact.zone and (fact.kind == "place" or fact.state == "turnedIn") then
            local zone = zonesAt[fact.t]
            zonesAt[fact.t] = zone == nil and fact.zone or zone == fact.zone and zone
        end
    end

    local day, origin, previousPlace, visit, departure, arrival, proof
    local function AddArrival()
        if not arrival then return end
        local title = Text.Written(arrival.subZone)
        local from = Text.Written(departure.subZone)
        local line = from ~= "" and from ~= title and Fmt(L["I went from %1$s to %2$s."], from, title)
            or Fmt(L["I went to %s."], title)
        add("chronicle", Text.Story({ id = "arrival:" .. arrival.id, at = arrival.t,
            title = title, text = line, priority = 51, archivePlace = true,
            records = { arrival }, evidence = { departure, proof }, arrival = arrival,
            sources = { Source(arrival) }, sourceRecords = { arrival } }))
    end
    for _, fact in ipairs(scope.chronicle or {}) do
        local zone = zonesAt[fact.t]
        if zone and zone == fact.zone then
            local date = ns.DayStart(fact.t)
            if date ~= day then
                AddArrival()
                day, origin, previousPlace, visit = date, nil, nil, nil
                departure, arrival, proof = nil, nil, nil
            end
            if visit and visit.zone ~= zone then visit = nil end
            if origin and visit and visit.zone ~= origin.zone and fact.t > visit.t
                and (fact.state == "turnedIn" or (fact.subZone and fact.subZone ~= visit.subZone)) then
                departure, arrival, proof = origin, visit, fact
                origin = visit
            end
            if fact.kind == "place" and fact.subZone then
                origin = origin or fact
                -- A border area can appear under two zones. Wait for a new
                -- named place before treating the zone change as an arrival.
                if not visit and not (previousPlace and previousPlace.zone ~= zone
                    and previousPlace.subZone == fact.subZone) then visit = fact end
                previousPlace = fact
            end
        elseif zone == false then
            visit = nil
        end
    end
    AddArrival()
end

local function Repeat(fact, scope, journey)
    if fact.kind ~= "quest" then return false end
    local match, ambiguous
    for _, record in ipairs(journey and ns.Journey.Range(journey, "questEpisodes", fact.t - 3, fact.t + 4)
        or scope.questEpisodes or {}) do
        if record.questID == fact.questID and record.state == "turnedIn" and math.abs(record.t - fact.t) <= 3 then
            if record.t == fact.t then return record end
            ambiguous, match = match ~= nil, record
        end
    end
    if ambiguous or not match then return false end
    local distance = math.abs(match.t - fact.t)
    -- One native hand-in must not consume two differently dated imports.
    local dated = scope.chronicleHistory and scope.chronicleHistory.dated or scope.chronicle
    for _, other in ipairs(dated or {}) do
        if other.kind == "quest" and other.questID == fact.questID and other.t ~= fact.t
            and math.abs(other.t - match.t) <= distance then return false end
    end
    return match
end

local function AddChronicle(scope, journey, add, retold, anchors, cameBack)
    local places = {}
    for _, fact in ipairs(scope.chronicle or {}) do
        local recovered = scope.kind == "day"
            and (not (journey and journey.startedAt) or fact.t < journey.startedAt)
        local archivedQuest = recovered and scope.me == ns.ownGUID and not scope.forEdition and fact.kind == "quest"
        local returned = cameBack and archivedQuest and cameBack(fact)
        local anchor = anchors and anchors[fact]
        local namePlace = returned or not (anchor and anchor.samePlaceClosing)
        local line = not retold[fact] and not Repeat(fact, scope, journey)
            and (archivedQuest and QuestLine(fact, namePlace, nil, returned) or ChronicleLine(fact))
        if line then
            if fact.kind == "place" then places[#places + 1] = fact end
            local reading = fact.kind == "book" or fact.kind == "tale"
            local source = Source(fact)
            local details = { source }
            local context = fact.questID and ns.ChronicleBridge.Quest(ns.ownGUID, fact.questID)
            if context and context.objective then details[#details + 1] = Text.Written(context.objective) end
            local quest = fact.kind == "quest"
            local archivePlace = recovered and fact.kind == "place"
            -- A recovered date can have nothing but a source opening or playback.
            -- During a recorded outing, these observations remain supporting material.
            local archiveReading = reading and recovered and scope.chronicleHistory ~= nil
            local receipt = quest or archivePlace or reading
            add("chronicle", Text.Story({ id = fact.id, at = fact.t, text = line,
                priority = anchor and anchor.priority or (quest and 44 or reading and 23 or 24),
                automatic = quest or fact.kind == "place" or archiveReading,
                questDevelopment = quest and "turnedIn" or nil,
                detailText = reading and Fmt(L["%1$s, %2$s"], ns.UI.Format.Clock(fact.t), line)
                    or receipt and source or nil,
                archivePlace = archivePlace,
                title = Text.Written(fact.title or fact.subZone or fact.zone), records = { fact }, evidence = returned or nil, sources = details,
                sourceRecords = receipt and { fact } or nil,
                arrival = fact.kind == "place" and fact.subZone and fact.zone and fact or nil }))
        end
    end
    if #places < 2 then return end
    local first, last = places[1], places[#places]
    local beats = { first }
    if #places > 2 then beats[#beats + 1] = places[2] end
    beats[#beats + 1] = last
    local lines, details = {}, {}
    for _, fact in ipairs(beats) do
        lines[#lines + 1] = ChronicleLine(fact)
        details[#details + 1] = Source(fact)
    end
    for _, fact in ipairs(scope.chronicleHistory and scope.chronicleHistory.undated or {}) do
        if fact.kind == "dialogue" and fact.subZone == last.subZone and fact.zone == last.zone and fact.giver then
            details[#details + 1] = Fmt(L["I also opened “%1$s” with %2$s here. I have no date for it."],
                Text.Written(fact.title), Text.Written(fact.giver))
            break
        end
    end
    add("chronicle", Text.Story({ id = "chapter:" .. first.id, at = last.t, text = table.concat(lines, " "),
        priority = 24, automatic = false, records = beats, sources = details,
        title = Text.Written(last.title or last.subZone or last.zone) }))
end

local function QuestContext(history, id)
    local metadata = history.questMetadata
    if not metadata then
        metadata = {}
        history.questMetadata = metadata
    end
    if metadata[id] == nil then metadata[id] = ns.ChronicleBridge.Quest(ns.ownGUID, id) or false end
    return metadata[id]
end

-- Adjacent Chronicle steps give a story callback, even across dates.
-- A repeated or skipped step breaks that callback.
local function ChronicleLinks(history)
    if history.questLinks then return history.questLinks, history.handInsByQuest end
    local links, latest, handIns = {}, {}, {}
    for _, fact in ipairs(history.dated) do
        if fact.kind == "quest" then
            local completions = handIns[fact.questID] or {}
            completions[#completions + 1] = fact
            handIns[fact.questID] = completions
            local arc = QuestContext(history, fact.questID)
            if arc and arc.chapterID and arc.step then
                local previous = latest[arc.chapterID]
                if previous and previous.fact.t < fact.t and previous.step + 1 == arc.step
                    and previous.fact.questID ~= fact.questID then
                    local link = links[previous.fact] or {}
                    link.after = fact
                    links[previous.fact], links[fact] = link, { before = previous.fact }
                end
                latest[arc.chapterID] = { fact = fact, step = arc.step }
            end
        end
    end
    history.questLinks, history.handInsByQuest = links, handIns
    return links, handIns
end

local function ChronicleAnchors(scope, history, links)
    local anchors = {}
    for _, fact in ipairs(scope.chronicle or {}) do
        local previous = links[fact] and links[fact].before
        if previous and previous.t >= scope.from then
            local arc = QuestContext(history, fact.questID)
            if arc and arc.total and arc.step == arc.total then
                -- Keep the start and end of the recorded sequence. The
                -- intervening hand-ins can be looked up in Details.
                local first = previous
                while links[first].before and links[first].before.t >= scope.from do
                    first = links[first].before
                end
                anchors[first] = { priority = 52 }
                anchors[fact] = { priority = 54, samePlaceClosing = first.zone and first.zone == fact.zone }
            end
        end
    end
    return anchors
end

local function EarlierHandInFact(history, fact, from)
    local links, handIns = ChronicleLinks(history)
    local arc = QuestContext(history, fact.questID)
    local prerequisite = arc and arc.chapterID and ns.QuestieBridge.QuestPrerequisite(fact.questID)
    local completions = prerequisite and handIns[prerequisite]
    for i = completions and #completions or 0, 1, -1 do
        local earlier = completions[i]
        if earlier.t < fact.t then
            if earlier.t < from then return earlier end
            break
        end
    end
    local before = links[fact] and links[fact].before
    if before and before.t < from then return before end
end

function Chapters.EarlierQuestStep(scope, record)
    local history = scope.chronicleHistory
    if not history then return end
    for _, fact in ipairs(scope.chronicle or {}) do
        if fact.kind == "quest" and fact.questID == record.questID and math.abs(fact.t - record.t) <= 3 then
            local before = EarlierHandInFact(history, fact, scope.from)
            if before and before.title then return before end
        end
    end
end

function Chapters.PreviousQuestStage(scope, journey, record, observed)
    local history = scope.chronicleHistory
    if not history then return end
    local links = ChronicleLinks(history)
    local priorFact
    for _, fact in ipairs(scope.chronicle or {}) do
        if fact.kind == "quest" and fact.questID == record.questID and math.abs(fact.t - record.t) <= 3 then
            local previous = links[fact] and links[fact].before
            if priorFact or not (previous and previous.title == record.title) then return end
            priorFact = previous
        end
    end
    if not priorFact then return end
    local prior
    for _, other in ipairs(ns.Journey.Range(journey, "questEpisodes", priorFact.t - 3, priorFact.t + 4)) do
        if other.questID == priorFact.questID and other.state == "turnedIn" and other.t < record.t
            and other.title == record.title and observed(other) then
            if prior then return end
            prior = other
        end
    end
    return prior
end

function Chapters.EarlierHandIn(previous, record, nameCurrent)
    local days = math.floor((ns.DayStart(record.t) - ns.DayStart(previous.t)) / ns.DAY + 0.5)
    local when = L["earlier that day"]
    if days == 1 then
        when = L["the day before"]
    elseif days > 60 then
        when = Fmt(L["on %s"], ns.UI.Format.DayMonth(previous.t, record.t))
    elseif days > 1 then
        when = ns.Plural(days, L["%s day earlier|%s days earlier##plural"], Text.WORDS[days] or tostring(days))
    end
    if previous.title ~= record.title then
        if nameCurrent then
            return Fmt(L["I’d handed in “%1$s” %2$s, before “%3$s”."],
                Text.Written(previous.title), when, Text.Written(record.title))
        end
        return Fmt(L["I’d also handed in “%1$s” %2$s."], Text.Written(previous.title), when)
    end
    if ns.QuestieBridge.QuestPrerequisite(record.questID) == previous.questID then
        if nameCurrent then
            return Fmt(L["I’d handed in the previous part of “%1$s” %2$s."], Text.Written(record.title), when)
        end
        return Fmt(L["I’d handed in the previous part %s."], when)
    end
    if nameCurrent then
        return Fmt(L["I’d handed in another quest called “%1$s” %2$s."], Text.Written(record.title), when)
    end
    return Fmt(L["I’d handed in another quest by that name %s."], when)
end

local function ArchivedReading(scope, fact, handIns)
    if scope.forEdition or scope.me ~= ns.ownGUID or fact.state ~= "turnedIn" then return end
    local passage = ns.QuestPassages and ns.QuestPassages.Archived(fact.questID)
    local current = handIns[fact.questID]
    if not (passage and current and #current == 1 and current[1] == fact) then return end
    if not passage.earlier then return passage.text end
    local candidates = handIns[passage.earlier]
    local prior = candidates and #candidates == 1 and candidates[1]
    if prior and prior.state == "turnedIn" and prior.t < fact.t then return passage.text, prior end
end

local function ArchiveObjectiveEvidence(owner, journey, fact, handIns)
    local completions = handIns[fact.questID]
    if not completions or #completions ~= 1 then return end
    return ns.QuestPassages.MatchArchivedObjective(owner, journey, fact.questID, fact.t)
end

local function ArchiveOutcome(scope, journey, history, fact, handIns)
    if scope.forEdition or scope.me ~= ns.ownGUID or fact.state ~= "turnedIn" then return end
    local deed, current = ArchiveObjectiveEvidence(scope.me, journey, fact, handIns)
    if not deed then return end
    local evidence = { current.milestone, current.observation }
    local prior, priorDeed
    local previous = handIns[deed.predecessor]
    if previous and #previous == 1 and previous[1].t < current.removal.acceptedAt then
        local earlier = previous[1]
        local earlierArc, currentArc = QuestContext(history, earlier.questID), QuestContext(history, fact.questID)
        -- When both steps are indexed, respect the indexed chapter order.
        -- A verified predecessor can also extend an older chapter index.
        if not (earlierArc and earlierArc.chapterID and currentArc and currentArc.chapterID)
            or (earlierArc.chapterID == currentArc.chapterID and earlierArc.step + 1 == currentArc.step) then
            local priorEvidence
            priorDeed, priorEvidence = ArchiveObjectiveEvidence(scope.me, journey, earlier, handIns)
            if priorDeed and priorDeed.kind == "placedBeside" and priorEvidence.milestone.t < current.milestone.t then
                prior = earlier
                evidence[#evidence + 1] = earlier
                evidence[#evidence + 1] = priorEvidence.removal
                evidence[#evidence + 1] = priorEvidence.milestone
                evidence[#evidence + 1] = priorEvidence.observation
            else
                priorDeed = nil
            end
        end
    end
    return { words = ns.QuestPassages.ObjectiveDeedWords(deed, priorDeed), prior = prior,
        evidence = evidence, removal = current.removal, observation = current.observation }
end

local function UniqueHandIn(handIns, questID)
    local completions = handIns[questID]
    return completions and #completions == 1 and completions[1] or nil
end

local function RecordedPrerequisite(fact, handIns, from)
    if UniqueHandIn(handIns, fact.questID) ~= fact then return end
    local before = UniqueHandIn(handIns, ns.QuestieBridge.QuestPrerequisite(fact.questID))
    if before and before.title and before.title ~= fact.title and before.state == "turnedIn"
        and before.t < from and before.t < fact.t then return before end
end

local function SameTitlePredecessor(fact, links, handIns)
    if UniqueHandIn(handIns, fact.questID) ~= fact then return end
    local prerequisite = ns.QuestieBridge.QuestPrerequisite(fact.questID)
    local indexed = links[fact] and links[fact].before
    local prior = UniqueHandIn(handIns, prerequisite or indexed and indexed.questID)
    if prior and prior.state == "turnedIn" and prior.t < fact.t and prior.title == fact.title then return prior end
end

local function ArchivedProgression(scope, plain, links, handIns, hasSpecificStory, add)
    local groups, membership = {}, {}
    local strongest
    for _, fact in ipairs(scope.chronicle or {}) do
        if plain[fact] then
            local prior = SameTitlePredecessor(fact, links, handIns)
            if prior and plain[prior] and ns.DayStart(prior.t) == ns.DayStart(fact.t) then
                local group = membership[prior]
                if not group then
                    group = { prior }
                    groups[#groups + 1] = group
                    membership[prior] = group
                end
                if group[#group] == prior then
                    group[#group + 1], membership[fact] = fact, group
                    if not strongest or #group > #strongest then strongest = group end
                end
            end
        end
    end
    for _, group in ipairs(groups) do
        local first, last = group[1], group[#group]
        local title = Text.Written(last.title)
        local before = SameTitlePredecessor(first, links, handIns)
        if before and before.t >= scope.from then before = nil end
        local sources, sourceRecords = {}, {}
        if before then
            sources[1], sourceRecords[1] = Source(before, last.t), before
        end
        for _, fact in ipairs(group) do
            sources[#sources + 1], sourceRecords[#sourceRecords + 1] = Source(fact), fact
        end
        -- Bare hand-ins offer one lead. Additional undertakings remain
        -- available as receipts or choices when a recorded deed tells more.
        local lead = group == strongest and not hasSpecificStory
        add("chronicle-chain", Text.Story({ id = "progress:" .. last.id, at = last.t,
            priority = lead and 56 or 46, questDevelopment = "turnedIn", title = title, records = group,
            text = before and Fmt(L["I carried on with “%s”."], title)
                or Fmt(L["I worked through part of “%s”."], title),
            sources = sources, sourceRecords = sourceRecords, evidence = before and { before } or nil,
            relatedAt = before and before.t or nil, relatedLabel = before and L["Read the earlier chapter"] or nil }))
    end
    return strongest ~= nil
end

local function ChronicleChains(scope, journey, add, retold, cameBack)
    local history = scope.chronicleHistory
    if not history then return end
    local links, handIns = ChronicleLinks(history)
    local cutoff = scope.kind == "day" and scope.me == ns.ownGUID and not scope.forEdition
        and (journey and journey.startedAt or math.huge)
    local plain, callbacks, hasSpecificStory = {}, {}, false
    for _, fact in ipairs(scope.chronicle or {}) do
        if fact.kind == "quest" and not Repeat(fact, scope, journey) then
            local arc, link = QuestContext(history, fact.questID), links[fact]
            local before, after = EarlierHandInFact(history, fact, scope.from), link and link.after
            local outcome = ArchiveOutcome(scope, journey, history, fact, handIns)
            local words, prior
            if outcome then words, prior = outcome.words, outcome.prior
            else words, prior = ArchivedReading(scope, fact, handIns) end
            local recovered = cutoff and fact.t < cutoff
            if recovered and words then hasSpecificStory = true end
            if recovered and fact.state == "turnedIn" and fact.title and not words
                and not (ns.JournalMemories.GetEncounterNote(scope.me, fact.id)
                    or ns.JournalMemories.GetEncounterNote(scope.me, "chain:" .. fact.id)) then
                plain[fact] = true
            end
            local verified = recovered and plain[fact] and RecordedPrerequisite(fact, handIns, scope.from)
            before = verified or before
            local earlierChapter = before and before.title and fact.title
            local laterChapter = after and after.t >= scope.to
            if words then
                -- A saved story choice or note can refer to either existing option.
                local chain = earlierChapter or laterChapter
                if not chain then retold[fact] = true end
                local previousAt = prior and prior.t < scope.from and prior.t or nil
                local sources = prior and { Source(prior, fact.t), Source(fact) } or { Source(fact) }
                local sourceRecords = prior and { prior, fact } or { fact }
                local records = { fact }
                if outcome then
                    -- The dated hand-in resolves the matched disappearance.
                    -- Keep the underlying objective change available in Details.
                    records[#records + 1] = outcome.removal
                    local observation = outcome.observation
                    sources[#sources + 1] = Fmt(L["%1$s at %2$s"], Text.Written(observation.changes[1].key),
                        ns.UI.Format.Clock(observation.t))
                    sourceRecords[#sourceRecords + 1] = observation
                end
                add("chronicle-chain", Text.Story({ id = chain and ("chain:" .. fact.id) or fact.id,
                    at = fact.t, priority = 56, automatic = true,
                    questDevelopment = "turnedIn",
                    text = words, title = Text.Written(earlierChapter and arc and arc.chapterTitle or fact.title),
                    records = records,
                    evidence = outcome and outcome.evidence or prior and { Repeat(prior, scope, journey) or prior } or nil,
                    sources = sources, sourceRecords = sourceRecords,
                    relatedAt = previousAt or (laterChapter and after.t or nil),
                    relatedLabel = previousAt and L["Read the earlier chapter"]
                        or laterChapter and L["Read the later hand-in"] or nil }))
            elseif earlierChapter then
                local details = { Source(before, fact.t), Source(fact) }
                for _, other in ipairs(history.undated) do
                    local linked = other.kind == "quest" and QuestContext(history, other.questID)
                    if linked and arc and linked.chapterID == arc.chapterID then
                        details[#details + 1] = Fmt(L["I finished “%s”, but I have no date for it."], Text.Written(other.title))
                        break
                    end
                end
                local returned = not verified and recovered and cameBack and cameBack(fact)
                local line = QuestLine(fact, recovered, verified, returned)
                local evidence = { Repeat(before, scope, journey) or before }
                if returned then evidence[#evidence + 1], evidence[#evidence + 2] = returned[1], returned[2] end
                if not recovered then line = line .. " " .. Chapters.EarlierHandIn(before, fact) end
                local beat = Text.Story({ id = "chain:" .. fact.id, at = fact.t, priority = verified and 51 or recovered and 48 or 55,
                    questDevelopment = "turnedIn",
                    text = line,
                    title = Text.Written(arc and arc.chapterTitle or fact.title), records = { fact },
                    evidence = evidence, sources = details, sourceRecords = { before, fact },
                    chapterFrom = before.t, chapterTo = fact.t,
                    relatedAt = before.t, relatedLabel = L["Read the earlier chapter"] })
                if recovered then
                    if UniqueHandIn(handIns, fact.questID) == fact
                        and UniqueHandIn(handIns, ns.QuestieBridge.QuestPrerequisite(fact.questID)) == before then
                        beat.earlierHandInDetail = { text = details[1], record = before }
                    end
                    callbacks[#callbacks + 1] = beat
                else
                    add("chronicle-chain", beat)
                end
            elseif laterChapter then
                local returned = recovered and cameBack and cameBack(fact)
                add("chronicle-chain", Text.Story({ id = "chain:" .. fact.id, at = fact.t, priority = 45,
                    questDevelopment = "turnedIn",
                    text = QuestLine(fact, recovered, nil, returned), title = Text.Written(fact.title), records = { fact },
                    evidence = returned or nil,
                    sources = { Source(fact) }, sourceRecords = { fact },
                    relatedAt = after.t, relatedLabel = L["Read the later hand-in"] }))
            end
        end
    end
    local hasProgression = next(plain) and ArchivedProgression(scope, plain, links, handIns, hasSpecificStory, add)
    for _, beat in ipairs(callbacks) do
        if hasProgression or hasSpecificStory then beat.priority = 45 end
        add("chronicle-chain", beat)
    end
    return links
end

-- One recorded personal death can give a failed attempt its consequence.
-- A confirmed result supplies the second half, not the death or its cause.
local function ConfirmedVictory(turn, scope)
    local pull = turn.pull
    return turn.outcome == "success" and pull.startObserved and type(pull.confirmedAt) == "number"
        and pull.confirmedAt >= turn.at and pull.confirmedAt < scope.to
        and (pull.confirmation == "ENCOUNTER_END" or pull.confirmation == "BOSS_KILL")
end

local function RetryDeath(visit, turn, scope)
    local failed = turn.failures[1]
    if (visit.instanceType ~= "party" and visit.instanceType ~= "raid") or visit.me ~= (scope.me or ns.ownGUID)
        or not ConfirmedVictory(turn, scope) or #turn.failures ~= 1
        or type(failed.start) ~= "number" or failed.start < scope.from then return end
    local linked
    for _, death in ipairs(visit.deathLog or {}) do
        if death.guid == visit.me and death.pull and visit.pulls[death.pull] == failed
            and type(death.time) == "number" and death.time >= failed.start and death.time <= failed.stop then
            if linked then return end
            linked = death
        end
    end
    if not linked or not ns.JourneyID(linked.deathID) then return end
    for _, death in ipairs(scope.deathDetails or {}) do
        if death.id == linked.deathID and death.t == linked.time and death.visitID == visit.id then return death end
    end
end

-- A ghost exit and the next inside interval can place a return between
-- the linked death and the new pull. A gap on its own proves neither.
local function RetryReturn(visit, death, failed, won)
    local spans = visit.spans or {}
    for i = 1, #spans - 1 do
        local before, after = spans[i], spans[i + 1]
        if before.ghost == true and type(before.from) == "number" and type(before.to) == "number"
            and type(after.from) == "number" and before.from <= death.t and failed.stop <= before.to
            and before.to < after.from and after.from <= won.start and (not after.to or won.stop <= after.to) then
            return before, after
        end
    end
end

local function RoutineVictoryAfterRetry(visit, turn, scope, next)
    local following = next.runVisit == visit and next.runTurn
    return following and #following.failures == 0 and ConfirmedVictory(following, scope)
        and type(following.pull.start) == "number" and following.pull.start >= turn.at
        and following.pull.start < following.at and ns.JourneyID(following.pull.id)
        and following.pull.id ~= turn.pull.id
end

local function ContinuingVictory(visit, turn, scope, next)
    if not RoutineVictoryAfterRetry(visit, turn, scope, next) then return end
    local following = next.runTurn.pull
    if following.start < turn.pull.confirmedAt then return end
    for _, span in ipairs(visit.spans or {}) do
        if type(span.from) == "number" and span.from <= turn.pull.start
            and (not span.to or (type(span.to) == "number" and following.confirmedAt <= span.to)) then
            return following, span
        end
    end
end

local function AfterComeback(visit, turn, scope, next, inDetails)
    local following, inside = ContinuingVictory(visit, turn, scope, next)
    if not following then return end
    local receipt = Text.ComebackReceipt(visit, turn.pull, following)
    if inDetails then
        if receipt then
            local words = Fmt(L["I got %s."], receipt.itemLink)
            local proof = receipt.claims[1]
            return words, { Text.Narrative.Claim(proof.predicate, proof.form, proof.at, words,
                proof.sources, proof.arguments) }, true
        end
        return
    end
    local words
    if visit.instanceType == "raid" then
        words = receipt and Fmt(L["I received %1$s before %2$s fell."], receipt.itemLink, next.title)
            or Fmt(L["Then %s fell."], next.title)
    else
        words = receipt and Fmt(L["I got %1$s before going on to face %2$s, who fell too."], receipt.itemLink, next.title)
            or Fmt(L["I went on to face %s, who fell too."], next.title)
    end
    local form, unit = "recorded-victory-after-retry", {}
    local victory = Text.EncounterClaim(visit, following, "success", words, form, unit)
    local comeback = Text.EncounterClaim(visit, turn.pull, "success", words, form, unit)
    if not (victory and comeback) then return end
    victory.sources[#victory.sources + 1] = comeback.sources[1]
    victory.sources[#victory.sources + 1] = {
        record = visit, collection = "spans", match = { from = inside.from }, fields = { "to" },
    }
    local claims = { victory }
    if receipt then
        local proof = receipt.claims[1]
        claims[#claims + 1] = Text.Narrative.Claim(proof.predicate, proof.form, proof.at, words,
            proof.sources, proof.arguments, unit)
    end
    return words, claims
end

local function RecoveryParty(visit, pull, recovery)
    local count = recovery.memberCount
    if type(count) ~= "number" or count < 1 or count > 4 or type(recovery.members) ~= "table" then return end
    local names, seen = {}, {}
    local sources = { { record = visit, collection = "pulls", match = { id = pull.id, start = pull.start },
        fields = { "groupRecovery.members", "groupRecovery.memberCount" } } }
    for _, member in ipairs(visit.members or {}) do
        if recovery.members[member.guid] == true and member.guid ~= visit.me and not seen[member.guid]
            and type(member.first) == "string" and member.first ~= "" then
            seen[member.guid] = true
            names[#names + 1] = Text.Written(ns.JoinName(member.first, member.surname))
            sources[#sources + 1] = { record = visit, collection = "members",
                match = { guid = member.guid, joined = member.joined }, fields = { "first", "surname" } }
        end
    end
    if #names ~= count then return end
    table.sort(names)
    return ns.Plural(count, L["By the end, %s was down too.|By the end, %s were down too.##plural"],
        ns.UI.Format.List(names)), sources
end

local function RetryContinuation(visit, turn, scope, journey, episode, first, full, closing)
    local death = RetryDeath(visit, turn, scope)
    if not death or death.name or death.killerGUID or death.environment then return end
    local routeDeath
    for _, record in ipairs(ns.Journey.List(journey, "deaths")) do
        if record.deathID == death.id and record.t == death.t then
            if record.custom then return end
            routeDeath = record
            break
        end
    end
    local owner = scope.me or ns.ownGUID
    local notes = ns.JournalMemories.GetEncounterNote
    local failed, recovery = turn.failures[1], turn.pull.groupRecovery
    local sameGroupRecovered = turn.wipe and type(recovery) == "table"
        and visit.pulls[recovery.wipeIndex] == failed
        and recovery.wipeStart == failed.start and recovery.wipeEnd == failed.stop and failed.stop < turn.pull.start
    if routeDeath then episode.evidence[#episode.evidence + 1] = routeDeath end
    local raid = visit.instanceType == "raid"
    local condense = not raid and closing and turn.at < closing.at
    if turn.wipe and (raid or first or not full or condense) then
        episode.sceneEnding = function(next)
            if not next.dungeonFinale then
                return AfterComeback(visit, turn, scope, next, condense and next.runTurn ~= closing)
            end
        end
    end
    if turn.wipe and condense then
        episode.backgroundAfter = function(next)
            return next.runTurn ~= closing and ContinuingVictory(visit, turn, scope, next)
        end
    elseif turn.wipe and not (raid or first or full) then
        episode.backgroundAfter = function(next) return RoutineVictoryAfterRetry(visit, turn, scope, next) end
    end
    return function(previous)
        local events = previous.events
        local source = events and #events == 1 and events[1].record
        if turn.wipe and #ns.JournalMemories.EncounterNotes(owner, death.t, turn.at + 1) > 0 then return end
        if previous.kind == "combat-story" and (source == death or (routeDeath and source == routeDeath))
            and (not previous.members or #previous.members == 1)
            and not (previous.manuallyChosen or previous.authored or notes(owner, previous.id)
                or episode.manuallyChosen or episode.authored or notes(owner, episode.id)
                or notes(owner, "death:" .. death.id)) then
            local unit = {}
            local before, after = RetryReturn(visit, death, failed, turn.pull)
            local alive = turn.wipe and type(death.aliveAt) == "number" and death.aliveAt > death.t
                and death.aliveAt >= failed.stop and death.aliveAt < turn.pull.start and death.aliveAt or nil
            local words, place, partySources
            if turn.wipe then
                local name = type(visit.name) == "string" and visit.name ~= "" and Text.Written(visit.name)
                place = name and (raid and name or ns.DungeonIn(visit.instanceID, name, "in"))
                local party
                if not raid and sameGroupRecovered then party, partySources = RecoveryParty(visit, turn.pull, recovery) end
                local opening
                if raid then
                    opening = place and Fmt(L["I died in %1$s during the fight with %2$s."], place, turn.title)
                        or Fmt(L["I died in the fight with %s."], turn.title)
                    opening = opening .. " " .. L["By the end, the whole raid was down."]
                elseif party then
                    opening = place and Fmt(L["I died %1$s during the fight with %2$s.##dungeon"], place, turn.title)
                        or Fmt(L["I died in the fight with %s."], turn.title)
                    opening = opening .. " " .. party
                else
                    opening = place
                        and Fmt(L["I died %1$s during the fight with %2$s. None of us was left standing.##dungeon"], place, turn.title)
                        or Fmt(L["I died in the fight with %s. None of us was left standing."], turn.title)
                end
                local closing = sameGroupRecovered and L["We got back on our feet, and this time %s fell."]
                    or after and L["I made it back inside, and this time %s fell."]
                    or alive and L["I got back on my feet, and this time %s fell."]
                    or L["%s fell on the retry."]
                words = opening .. " " .. Fmt(closing, turn.title)
            else
                local wording = after and L["I died during a failed attempt against %s. I made it back inside. A later attempt ended in victory."]
                    or L["I died during a failed attempt against %s. A later attempt ended in victory."]
                words = Fmt(wording, turn.title)
            end
            local form = after and "recorded-death-return-and-distinct-retry" or "recorded-death-and-distinct-retry"
            local defeat = Text.EncounterClaim(visit, failed, "failure", words, form, unit)
            local victory = Text.EncounterClaim(visit, turn.pull, "success", words, form, unit)
            local claims
            if defeat and victory then
                claims = { Text.Narrative.Claim("encounter.death-linked", form, death.t, words, {
                    { record = death, fields = { "id", "t", "visitID", "name", "killerGUID", "environment" } },
                    { record = visit, collection = "deathLog", match = { deathID = death.id },
                        fields = { "guid", "time", "pull" } },
                    defeat.sources[1],
                }, { encounter = failed.id, attempt = failed.start, visit = visit.id, death = death.id }, unit),
                    defeat }
                if place then
                    claims[#claims + 1] = Text.Narrative.Claim("encounter.place", form, death.t, words, {
                        { record = visit, fields = { "name", "instanceID" } },
                    }, { visit = visit.id }, unit)
                end
                if after then
                    claims[#claims + 1] = Text.Narrative.Claim("encounter.ghost-return", form, after.from, words, {
                        { record = visit, collection = "spans", match = { from = before.from }, fields = { "to", "ghost" } },
                        { record = visit, collection = "spans", match = { from = after.from }, fields = { "to" } },
                    }, { visit = visit.id, death = death.id, returned = after.from }, unit)
                end
                -- A repair can still use the recorded recovery if the ghost return loses its support.
                if alive then
                    claims[#claims + 1] = Text.Narrative.Claim("death.alive", form, alive, words, {
                        { record = death, fields = { "id", "t", "aliveAt" } },
                    }, { death = death.id }, unit)
                end
                if sameGroupRecovered then
                    claims[#claims + 1] = Text.Narrative.Claim("encounter.group-recovered", form, turn.pull.start, words, {
                        defeat.sources[1],
                        { record = visit, collection = "pulls", match = { id = turn.pull.id, start = turn.pull.start },
                            fields = { "groupRecovery.wipeIndex", "groupRecovery.wipeStart", "groupRecovery.wipeEnd" } },
                    }, { visit = visit.id, encounter = turn.pull.id }, unit)
                end
                if partySources then
                    claims[#claims + 1] = Text.Narrative.Claim("encounter.recovery-party", "recorded-wipe-and-retry-roster",
                        failed.stop, words, partySources, { visit = visit.id, encounter = turn.pull.id }, unit)
                end
                claims[#claims + 1] = victory
            end
            return words, "", nil, nil, claims
        end
    end
end

-- Later encounters on a first run can share a passage while each keeps its
-- own dated record, story choice and note. A clear ends on its own result.
local function FirstRunFinale(visit, scope, turns, total)
    local tally = visit.bossesKilled or {}
    if #tally ~= total or next(visit.inferred or {}) or type(visit.endedAt) ~= "number"
        or scope.from > visit.startedAt or visit.endedAt >= scope.to then return end
    local counted, confirmedAt, last = 0, visit.startedAt
    for _, turn in ipairs(turns) do
        if turn.outcome == "success" then
            counted = counted + 1
            if not ConfirmedVictory(turn, scope) or type(turn.pull.start) ~= "number" or turn.pull.start < confirmedAt
                or turn.pull.confirmedAt <= confirmedAt or turn.pull.confirmedAt > visit.endedAt
                or tally[counted] ~= turn.pull.name then return end
            confirmedAt, last = turn.pull.confirmedAt, turn
        end
    end
    if counted == total and last == turns[#turns] then return last end
end

local function RunProgress(visit, scope, finale)
    local function Compose(group)
        local events = {}
        for i, episode in ipairs(group) do
            local turn = episode.runTurn
            events[i] = { at = turn.pull.confirmedAt, ref = turn.order, name = turn.pull.name }
        end
        local lastEpisode = group[#group]
        local closing = lastEpisode.dungeonFinale
        local kind = closing and "recordedFinale" or #group > 1 and "recordedProgress" or "recordedBosses"
        return Text.WriteDungeonScene(visit, nil, {}, { { { kind = kind, group = events } } })
    end
    local function Join(previous, following)
        return not (previous.dungeonFinale or following.dungeonFinale or previous.manuallyChosen
            or following.manuallyChosen or previous.authored or following.authored)
            and previous.runTurn.pull.confirmedAt < following.runTurn.pull.start
            and #ns.JournalMemories.EncounterNotes(visit.me, previous.at, following.at + 1) == 0
    end
    return function(episode, turn)
        if #turn.failures > 0 or not ConfirmedVictory(turn, scope) or type(turn.pull.start) ~= "number"
            or turn.pull.start < scope.from or not ns.JourneyID(turn.pull.id) then return end
        episode.compose, episode.join = Compose, Join
        episode.dungeonFinale = turn == finale or nil
        episode.text, episode.claims = Compose({ episode })
    end
end

local function RunReceipts(visits, scope, add)
    for _, visit in ipairs(visits or {}) do
        for _, detail in ipairs(Text.RunLootDetails(visit, scope)) do
            add("run-loot", detail)
        end
    end
end

local function MatchStories(scope, journey, phases, add)
    local source = scope.specialistSource or scope
    for _, session in ipairs(source.battlegrounds or {}) do
        for _, match in ipairs(session.matches or { session }) do
            local returnWords, returned = Text.MatchOutdoorReturn(match, journey)
            for _, phase in ipairs(phases) do
                local words, at, claims = Text.MatchTurningPoint(match, phase.to, phase.from)
                if words then
                    local id = "match:" .. match.id
                    local continued = match.startedAt < phase.from and Text.MatchTurningPoint(match, phase.from)
                    if continued then id = id .. ":" .. at end
                    -- A later slice can cite the same match without claiming
                    -- the earlier slice's separately selected action.
                    local endAt
                    local result = claims and claims[#claims]
                    if returned and result and result.predicate == "battleground.result"
                        and returned.at >= phase.from and returned.at < phase.to
                        and #ns.JournalMemories.EncounterNotes(scope.me or ns.ownGUID, result.at, returned.at + 1) == 0 then
                        words, endAt = words .. " " .. returnWords, returned.at
                        claims[#claims + 1] = returned
                    end
                    add("match", Text.Story({ id = id, title = Text.MatchMap(match), at = at, endAt = endAt,
                        text = words, records = not continued and { match } or nil,
                        evidence = continued and { match } or nil, claims = claims, priority = 58 }))
                end
            end
        end
    end
end

local function SpecialistStories(scope, journey, add, phases)
    phases = phases or { scope }
    local source = scope.specialistSource or scope
    RunReceipts(source.runs, scope, add)
    RunReceipts(source.attempts, scope, add)
    local storied, retries, shortened = {}, {}, {}
    for _, visit in ipairs(scope.runs or {}) do
        local older, pull, at = ns.Instances.EarlierUnresolved(visit, scope.from, scope.to)
        local first, prior = ns.Instances.IsFirstDungeonRun(visit)
        local short = not older and Text.DungeonReturn(visit, prior, scope)
        if short then
            add("dungeon-return", Text.Story(short))
            shortened[visit] = true
        end
        local story = not older and Text.DungeonStory(visit, scope, journey)
        if story then
            if short then story.automatic, story.detail = false, true end
            add("dungeon-story", Text.Story(story))
        end
        local turns = Text.RunTurningPoints and Text.RunTurningPoints(visit) or {}
        local full, finale, closing, progress
        if #turns > 0 then
            local _, total, cleared = ns.DungeonRun.Bosses(visit)
            full = cleared
            if full then finale = FirstRunFinale(visit, scope, turns, total) end
            -- A partial record can end on its last observed victory without
            -- calling it a full clear or reciting every preceding encounter.
            local last = turns[#turns]
            closing = finale or (#last.failures == 0 and scope.from <= last.at and ConfirmedVictory(last, scope) and last or nil)
            if first or finale then progress = RunProgress(visit, scope, finale) end
            storied[visit] = true
        elseif story then
            storied[visit] = true
        end
        local related
        if older and pull and pull.name then
            for _, turn in ipairs(turns) do
                if turn.pull == pull then related = turn; break end
            end
        end
        if older and pull and pull.name and not related then
            local name = Text.Written(pull.name)
            local words, claims = Text.InstanceRetryVictory(visit, pull, older, at)
            add("retry", Text.Story({ id = ("retry:%d:%d"):format(visit.id, pull.id), title = name,
                text = words, claims = claims,
                records = { pull }, priority = 78, at = pull.confirmedAt, chapterFrom = at, chapterTo = pull.confirmedAt,
                relatedAt = at, relatedLabel = L["Read the earlier attempt"] }))
            retries[visit] = pull
        end
        for _, turn in ipairs(turns) do
            local records = { turn.pull }
            for _, failure in ipairs(turn.failures or {}) do records[#records + 1] = failure end
            local episode = { id = ("run-turn:%s:%s:%s"):format(visit.id, turn.pull.id or turn.pull.name, turn.at),
                title = turn.title, text = turn.text, at = turn.at, records = records, priority = 77, claims = turn.claims,
                runVisit = visit, runTurn = turn,
                evidence = turn.outcome == "success" and #turn.failures > 0 and { visit } or nil,
                chapterFrom = turn == related and at or nil, chapterTo = turn == related and turn.at or nil,
                relatedAt = turn == related and at or nil, relatedLabel = turn == related and L["Read the earlier attempt"] or nil }
            if turn ~= related then
                episode.follow = RetryContinuation(visit, turn, scope, journey, episode, first, full, closing)
            end
            if progress then progress(episode, turn) end
            add("run-turn", Text.Story(episode))
        end
    end
    for _, visits in ipairs({ source.runs or {}, source.attempts or {} }) do
        for _, visit in ipairs(visits) do
            if not storied[visit] and visit.me == (scope.me or ns.ownGUID) then
                local first = ns.Instances.IsFirstDungeonRun(visit)
                for _, phase in ipairs(phases) do
                    local story = Text.DungeonVictories(visit, phase, retries[visit], first, scope.partyEntry == visit)
                    if story then
                        if shortened[visit] then story.automatic, story.detail = false, true end
                        add("dungeon-story", Text.Story(story))
                    end
                end
                storied[visit] = true
            end
        end
    end
    MatchStories(scope, journey, phases, add)
end

local function NamedPerson(guid)
    return ns.Characters.FullName(guid)
end

local function Meeting(scope, journey, add)
    local crossing = scope.passage
    if not crossing or crossing.kind ~= "crossing" then return end
    -- Both places have a local sighting. The route in between is the player's.
    local line = Text.DayPassage(scope)
    local name = NamedPerson(crossing.guid)
    if line and name and crossing.t and crossing.after then
        add("meeting", Text.Story({ id = ("crossing:%d:%s"):format(crossing.t, crossing.guid), at = crossing.after,
            text = line, title = Fmt(L["Meeting %s"], name), priority = 70,
            crossing = true, person = crossing.guid, records = { crossing }, evidence = { crossing.session } }))
    end
end

local INVITE_WINDOW = 90 * 60

local function MeetingPlace(journey, sighting, from, to)
    if not sighting then return end
    for _, at in ipairs({ sighting.first, sighting.last }) do
        if from <= at and at < to then
            local there = ns.Journey.At(journey, at)
            if there and ns.ZoneOf(there.mapID) == sighting.mapID then return at, there end
        end
    end
end

local function InvitedMeeting(scope, journey, add)
    if not journey or not ns.Journey.ChapterEvidence then return end
    local owner = ns.ownGUID
    for _, invite in ipairs(ns.Journey.ChapterEvidence(journey)) do
        if invite.kind == "invite" and invite.t < scope.to and invite.t >= scope.from - INVITE_WINDOW then
            local name = NamedPerson(invite.guid)
            local origin = invite.mapID and ns.ZoneOf(invite.mapID)
            if name and origin then
                for _, session in ipairs(ns.Sessions.For(invite.guid)) do
                    if session.me == owner and session.source == "group" and session.startedAt >= invite.t
                        and session.startedAt < invite.t + INVITE_WINDOW then
                        local prior = session.participants[invite.guid]
                        local sighting = prior and prior.nearbyZones and prior.nearbyZones[1]
                        local t, there = MeetingPlace(journey, sighting, session.startedAt, invite.t + INVITE_WINDOW)
                        local destination = there and sighting.mapID
                        local subZone = there and there.subZone
                        local namedStop = subZone and subZone ~= ""
                        local place = namedStop and subZone or destination and ns.MapName(destination)
                        if t and scope.from <= t and t < scope.to and destination ~= origin and place
                            and prior.since and prior.since <= t then
                            local observed = Fmt(L["%1$s invited me while I was %2$s. Later I was with them %3$s.##zone"],
                                name, ns.ZoneIn(origin, Text.Written(ns.MapName(origin))),
                                ns.ZoneIn(not namedStop and destination or nil, Text.Written(place)))
                            add("meeting", Text.Story({
                                id = ("meeting:%s:%s"):format(invite.diaryRecordID or invite.t, invite.guid),
                                title = Fmt(L["Meeting %s"], name), text = observed,
                                confirmed = observed .. " " .. L["I remember making the trip to meet them."],
                                observed = observed, at = t, records = { invite }, evidence = { session }, person = invite.guid,
                                priority = invite.friend == true and 76 or 71,
                                sources = { Fmt(L["Party invitation at %s"], ns.UI.Format.Clock(invite.t)),
                                    Fmt(L["Seen together at %s"], ns.UI.Format.Clock(t)) },
                                chapterFrom = invite.t, chapterTo = t,
                                relatedAt = invite.t < scope.from and invite.t or nil,
                                relatedLabel = L["Read where you set out"],
                            }))
                            break
                        end
                    end
                end
            end
        end
    end
end

function Chapters.AddCandidates(scope, journey, add, phases)
    local retold = {}
    local cameBack = ArchiveReturn(scope, journey)
    local links = ChronicleChains(scope, journey, add, retold, cameBack)
    local anchors = links and ChronicleAnchors(scope, scope.chronicleHistory, links)
    AddChronicle(scope, journey, add, retold, anchors, cameBack)
    AddArchivedArrivals(scope, journey, add)
    if scope.kind == "day" then
        Meeting(scope, journey, add)
        InvitedMeeting(scope, journey, add)
        SpecialistStories(scope, journey, add, phases)
    end
end
