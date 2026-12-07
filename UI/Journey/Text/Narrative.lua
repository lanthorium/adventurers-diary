-- Put recorded actions in reading order before joining them into paragraphs.
-- A scene may carry several actions from the same identified encounter.
local _, ns = ...
local Narrative = {}
local Text, L = ns.UI.JourneyText, ns.L
Text.Narrative = Narrative
local MAX_GROUP = 4
local HAND_IN_WINDOW = 15
local NAMED_HAND_IN_WINDOW = 5 * 60
local RECIPIENT_SIGHTING_WINDOW = 30
local ROUTINE_HAND_IN_WINDOW = 90
local STOP_SCENE_WINDOW = 90
local REPEATED_FATAL_WINDOW = 10 * 60
local CROWD_KILLS = 4

function Narrative.Source(value)
    if type(value) ~= "table" then return value end
    local record = type(value.rec) == "table" and value.rec or type(value.row) == "table" and value.row or value
    return record.customOf or record
end

-- The construction which emits the words declares their claim. Several
-- predicates may share one indivisible localized construction.
function Narrative.Claim(predicate, form, at, words, sources, arguments, unit)
    return { predicate = predicate, form = form, at = at, words = words, sources = sources,
        arguments = arguments, unit = unit }
end

local function AddClaims(into, claims)
    for _, claim in ipairs(claims or {}) do into[#into + 1] = claim end
end

local function Sentence(unit, context)
    if unit.write then return unit.write(context) end
    return unit.text, unit.claims
end

-- Turn a story outline into paragraphs. A sentence can supply its words
-- and claims together once the outline has chosen where it belongs.
function Narrative.Write(outline, context, claimSpans)
    local lines, claims = {}, {}
    for _, paragraph in ipairs(outline) do
        local sentences, evidence, bytes = {}, {}, 0
        for _, unit in ipairs(paragraph) do
            local words, supports = Sentence(unit, context)
            if words and words ~= "" then
                sentences[#sentences + 1] = words
                if claimSpans then
                    local span = { first = bytes + 1, last = bytes + #words }
                    for _, claim in ipairs(supports or {}) do
                        local located = {}
                        for key, value in pairs(claim) do located[key] = value end
                        located.span = span
                        evidence[#evidence + 1] = located
                    end
                    bytes = span.last + 1 -- The space before the next sentence.
                else
                    AddClaims(evidence, supports)
                end
            end
        end
        if #sentences > 0 then
            local line = table.concat(sentences, " ")
            if claimSpans then
                -- A later rewrite must never reuse positions from different bytes.
                for _, claim in ipairs(evidence) do claim.span.text = line end
            end
            lines[#lines + 1] = line
            claims[#lines] = #evidence > 0 and evidence or nil
        end
    end
    return lines, claims
end

function Narrative.Words(beat, context)
    local outline = beat.outline
    if not outline then return beat.text, beat.claims end
    if #outline == 1 and not outline.claimSpans then return Sentence(outline[1], context) end
    local lines, claims = Narrative.Write({ outline }, context, outline.claimSpans)
    return lines[1], claims[1]
end

-- A reunion anchors the paragraph. An earlier deed is an optional sentence
-- with its own evidence, so a factual repair can keep the reunion on its own.
function Narrative.ReunionOutline(recall, name)
    local path = "participants." .. recall.guid
    local reunion = { record = recall.session, fields = { "me", "source",
        path .. ".reunion.time", path .. ".reunion.joinedAt" } }
    local outline = { { write = function()
        local words = ns.Fmt(L["I grouped with %s again."], Text.Written(name))
        return words, { Narrative.Claim("party.reunited", "recorded-party-reunion", recall.at, words,
            { reunion }, { companion = recall.guid }) }
    end } }
    outline.claimSpans = true
    local deed = recall.deed
    if deed then
        local link = { record = recall.session, fields = { path .. ".reunion.priorAt" } }
        local earlier = { record = recall.priorSession, collection = path .. ".rares",
            match = { time = deed.time, npcID = deed.npcID, confirmation = deed.confirmation,
                actorGUID = deed.actorGUID, role = deed.role }, fields = { "name", "kind" } }
        outline[2] = { write = function()
            local template = deed.actorGUID == recall.guid and L["%1$s had brought down %2$s on an earlier outing."]
                or L["%1$s had been there when I brought down %2$s."]
            local words = ns.Fmt(template, Text.Written(Text.Short(recall.guid) or name), Text.Written(deed.name))
            return words, { Narrative.Claim("party.recalled-deed", "recorded-earlier-rare", deed.time, words,
                { reunion, link, earlier }, { companion = recall.guid, actor = deed.actorGUID, creature = deed.npcID }) }
        end }
    end
    return outline
end

local function Realized(beat, context)
    if not beat.outline then return beat end
    local written = {}
    for key, value in pairs(beat) do written[key] = value end
    written.text, written.claims = Narrative.Words(beat, context)
    return written
end

function Narrative.Earlier(a, b)
    if a.at ~= b.at then return a.at < b.at end
    return a.order < b.order
end

function Narrative.CanJoin(previous, next, group, owner)
    return previous.compose and previous.compose == next.compose
        and previous.join and previous.join(previous, next, group, owner)
end

function Narrative.Location(beat)
    if beat.mapID then return beat.mapID end
    for _, value in ipairs(beat.records or {}) do
        local record = Narrative.Source(value)
        if type(record) == "table" and record.mapID
            and (record.t == beat.at or record.time == beat.at or record.gatheredAt == beat.at) then
            return record.mapID
        end
    end
end

function Narrative.Place(record, english)
    if not record then return end
    local zone = Text.MapName(record.mapID) or record.zone
    local landmark = record.subZone
    if landmark and landmark ~= "" and landmark ~= zone then
        local capital, name = ns.CapitalMap(record.mapID, landmark, zone)
        return ns.ZoneIn(nil, Text.Written(name or landmark), capital and "in" or "at", english)
    end
    if zone and zone ~= "" then return ns.ZoneIn(record.mapID, Text.Written(zone), "in", english) end
end

-- A landmark picked up from the route is a separate observation. Bind the
-- action and its wording to the same recorded interval that located it.
function Narrative.PlaceClaim(predicate, form, record, place, segment, at, words, unit)
    local sources = { { record = record, fields = { "mapID", "subZone", "t" } } }
    if segment then
        sources[2] = { record = segment, fields = { "mapID", "subZone", "from", "to" } }
    end
    return Narrative.Claim(predicate, form, at, words, sources, { map = place.mapID, subzone = place.subZone }, unit)
end

local function SameArrival(beat, arrival)
    local map = Narrative.Location(beat)
    if not map or not arrival.t or beat.at < arrival.t or beat.at - arrival.t > 5 * 60 then return false end
    local zone = ns.ZoneOf(map) or map
    return arrival.mapID and ((ns.ZoneOf(arrival.mapID) or arrival.mapID) == zone)
        or arrival.zone and ns.MapName(zone) == arrival.zone
end

function Narrative.Mentioned(beats)
    local people = {}
    for _, beat in ipairs(beats) do
        if beat.person then people[beat.person] = true end
        for _, guid in ipairs(beat.people or {}) do people[guid] = true end
    end
    return people
end

local function Events(beats)
    local events = {}
    for _, beat in ipairs(beats) do
        for _, fact in ipairs(beat.events or { beat }) do
            local encounter = fact.encounter or beat.encounter
            events[#events + 1] = { fact = fact, beat = beat, at = fact.at, order = beat.order, sequence = #events + 1,
                encounter = encounter, scene = encounter and encounter.id or fact.series }
        end
    end
    table.sort(events, function(a, b)
        if a.at ~= b.at or a.order ~= b.order then return Narrative.Earlier(a, b) end
        return a.sequence < b.sequence
    end)
    return events
end

local function HasNote(beat, owner)
    return beat.noteAnchor or beat.id and ns.JournalMemories.GetEncounterNote(owner, beat.id)
end

local function Protected(beat, owner)
    return beat.manuallyChosen or beat.authored or HasNote(beat, owner)
end

function Narrative.IsRoutineActivity(beat, owner)
    return beat.routineActivity and not Protected(beat, owner)
end

function Narrative.RecordedStop(journey, first, from, last, to, allowUnnamed)
    if not (journey and first.mapID and first.subZone and first.subZone ~= ""
        and first.mapID == last.mapID and first.subZone == last.subZone) then return end
    local seg = ns.Journey.At(journey, from)
    if seg and seg.kind == "stop" and seg.mapID == first.mapID and to <= seg.to
        and (seg.subZone == first.subZone or allowUnnamed and (not seg.subZone or seg.subZone == "")) then
        return seg
    end
end

-- A cluster of confirmed personal hand-ins can share one sentence. Keep
-- same-titled stages, different landmarks and any intervening beat distinct.
local function HandInBatch(beats, index, owner, journey)
    local first = beats[index]
    local a = first and first.quest
    if not (a and a.handIn) or Protected(first, owner) then return end
    local group, titles, ids, seen = { first }, { a.quoted }, { [a.id] = true }, { [a.title] = true }
    for i = index + 1, math.min(#beats, index + MAX_GROUP - 1) do
        local next = beats[i]
        local b = next.quest
        if not (b and b.handIn) or ids[b.id] or seen[b.title]
            or a.handIn.mapID ~= b.handIn.mapID or a.handIn.subZone ~= b.handIn.subZone
            or a.handIn.handInNpcID ~= b.handIn.handInNpcID or a.recipient ~= b.recipient
            or Protected(next, owner) then break end
        local elapsed = next.at - first.at
        if elapsed > HAND_IN_WINDOW and not (owner and a.recipient and elapsed <= STOP_SCENE_WINDOW
            and Narrative.RecordedStop(journey, a.handIn, first.at, b.handIn, next.at)
            and #ns.JournalMemories.EncounterNotes(owner, first.at, next.at + 1) == 0) then break end
        group[#group + 1], titles[#titles + 1] = next, b.quoted
        ids[b.id], seen[b.title] = true, true
    end
    if #group > 1 then
        local titlesText = ns.UI.Format.List(titles)
        local place = a.place
        local words = a.recipient and Text.NamedQuestHandIn(a.handIn, titlesText, place)
            or ns.Fmt(L["I turned in %1$s %2$s.##zone"], titlesText, Narrative.Place(a.handIn))
        local lines = { words }
        local unit, claims = {}, {}
        for _, beat in ipairs(group) do
            local quest = beat.quest
            local fact = { record = quest.handIn, fields = { "questID", "cycle", "state", "title", "t", "mapID", "subZone" } }
            claims[#claims + 1] = a.recipient and Text.NamedQuestHandInClaim(quest.handIn, words, place, unit)
                or Narrative.Claim("quest.turned-in", "hand-in-at-shared-place", beat.at, words, { fact },
                { quest = quest.id, cycle = quest.cycle, map = quest.handIn.mapID, subzone = quest.handIn.subZone }, unit)
            if quest.earlierStep then
                lines[#lines + 1] = ns.StoryChapters.EarlierHandIn(quest.earlierStep, quest.handIn, true)
            end
        end
        return group, table.concat(lines, " "), claims
    end
end

local function SameQuest(a, b)
    return a and b and a.id == b.id and a.cycle == b.cycle
end

local function PlainCompletion(beat)
    local record, claims = beat.objectiveCompletion, beat.claims
    return record and claims and #claims == 1 and claims[1].form == "recorded-objective-state"
        and claims[1].words == beat.text and record
end

local function FinishAndHandIn(group, outcomes, claims, owner, journey)
    if not owner or #group ~= 2 or #outcomes ~= 2 or #claims ~= 4 then return end
    local first, second = PlainCompletion(group[1]), PlainCompletion(group[2])
    local handIn, last = outcomes[1].quest, outcomes[2].quest
    if not (first and second and second.t < handIn.handIn.t) or handIn.recipient
        or handIn.earlierStep or last.earlierStep
        or first.mapID ~= second.mapID or first.subZone ~= second.subZone
        or not Narrative.RecordedStop(journey, first, first.t, last.handIn, last.handIn.t)
        or #ns.JournalMemories.EncounterNotes(owner, first.t, last.handIn.t + 1) > 0 then return end
    local place = Narrative.Place(first)
    if not place then return end
    local firstTitle, secondTitle = handIn.quoted, last.quoted
    if not SameQuest(group[1].questProgress, handIn) then firstTitle, secondTitle = secondTitle, firstTitle end
    local titles = ns.UI.Format.List({ firstTitle, secondTitle })
    local words = Text.Capital(ns.Fmt(L["%2$s, my objectives for %1$s were complete. I turned both in.##zone"], titles, place))
    local joined, unit = {}, {}
    for i, claim in ipairs(claims) do
        joined[i] = Narrative.Claim(claim.predicate, claim.form, claim.at, words, claim.sources, claim.arguments, unit)
    end
    return words, joined
end

-- Keep the chronological lead-in when its story beats all belong to the
-- same hand-in stop. An independent incident still gets its own paragraph.
local function HandInStory(beats, index, owner, journey)
    local stop = index
    while beats[stop] and beats[stop].questProgress and stop - index < MAX_GROUP
        and not Protected(beats[stop], owner) do
        stop = stop + 1
    end
    local outcomes, closing, closingClaims = HandInBatch(beats, stop, owner, journey)
    if not outcomes or stop == index then return outcomes, closing, closingClaims end
    if #outcomes + stop - index > MAX_GROUP then return end
    local group, lines, claims = {}, {}, {}
    for i = index, stop - 1 do
        local beat = beats[i]
        local linked
        for _, outcome in ipairs(outcomes) do
            if SameQuest(beat.questProgress, outcome.quest) then linked = true; break end
        end
        if not linked then return end
        for _, member in ipairs(beat.members or {}) do
            if Protected(member, owner) then return end
        end
        group[#group + 1], lines[#lines + 1] = beat, beat.text
        AddClaims(claims, beat.claims)
    end
    AddClaims(claims, closingClaims)
    local words, joined = FinishAndHandIn(group, outcomes, claims, owner, journey)
    for _, outcome in ipairs(outcomes) do group[#group + 1] = outcome end
    lines[#lines + 1] = closing
    return group, words or table.concat(lines, " "), joined or claims
end

-- Two different recipients at one recorded place make one sentence. Each
-- title keeps its own recipient and any acceptance stays in Details.
local function NamedHandInPair(first, second, owner, journey, details, detailClaims)
    local a, b = first.quest, second and second.quest
    if not (owner and a and b and a.namedHandIn and b.namedHandIn)
        or a.observedDelivery or b.observedDelivery
        or a.id == b.id or a.title == b.title or a.recipient == b.recipient
        or a.record.handInNpcID == b.record.handInNpcID
        or second.at - first.at > NAMED_HAND_IN_WINDOW
        or Protected(first, owner) or Protected(second, owner)
        or not Narrative.RecordedStop(journey, a.record, first.at, b.record, second.at, true)
        or #ns.JournalMemories.EncounterNotes(owner, first.at, second.at + 1) > 0 then return end
    local words = a.place and Text.Capital(ns.Fmt(L["%1$s, I handed in %2$s to %3$s and %4$s to %5$s.##zone"],
        a.place, a.quoted, a.recipient, b.quoted, b.recipient))
        or ns.Fmt(L["I handed in %1$s to %2$s and %3$s to %4$s."], a.quoted, a.recipient, b.quoted, b.recipient)
    for _, quest in ipairs({ a, b }) do
        local detail = quest.acceptanceDetail
        if detail then
            details[#details + 1] = detail.text
            detailClaims[#details] = detail.claims
        end
    end
    local unit = {}
    return { first, second }, words, {
        Text.NamedQuestHandInClaim(a.record, words, a.place, unit),
        Text.NamedQuestHandInClaim(b.record, words, b.place, unit),
    }
end

-- A brief look at the same NPC during this visit is setup for the hand-in.
-- Retain it with the scene so its encounter and source remain available.
local function RecipientSighting(beat, next, owner, journey)
    local sighting, quest = beat.recipientSighting, next and next.quest
    if not (owner and sighting and quest and quest.recipient and quest.place
        and sighting.npcID == quest.record.handInNpcID and next.at - beat.at <= RECIPIENT_SIGHTING_WINDOW)
        or Protected(beat, owner) or Protected(next, owner) then return end
    -- A hand-in can name the recipient even when its story is too
    -- consequential to group with unrelated quest receipts.
    local named = quest.namedHandIn or quest.observedDelivery
    if not named then
        for _, claim in ipairs(next.claims or {}) do
            if claim.predicate == "quest.turned-in" and claim.arguments and claim.arguments.npc == sighting.npcID then
                named = true
                break
            end
        end
    end
    if not named then return end
    return Narrative.RecordedStop(journey, sighting, beat.at, quest.record, next.at, true)
        and #ns.JournalMemories.EncounterNotes(owner, beat.at, next.at + 1) == 0
end

local function DirectedPairAt(events, i, owner)
    local event = events[i]
    local pair = event.fact.pair
    if not (pair and pair.directed and event.encounter and not Protected(event.beat, owner)) then return end
    local k = i + 1
    while events[k] and events[k].scene == event.scene and events[k].fact.backgroundKill
        and not Protected(events[k].beat, owner) do k = k + 1 end
    if events[k] and events[k].beat == event.beat and events[k].fact == pair.next then return pair end
end

-- A full outing can give a witnessed scene the foreground. The surrounding
-- hand-ins and ordinary actions still belong to their original Details.
local function TurnInSource(beat, phase)
    local record = Narrative.Source(beat.records and beat.records[1])
    if not record then return end
    if record.mapID and record.subZone and record.subZone ~= "" then return record end
    for _, stop in ipairs(phase.stops or {}) do
        local segment = stop.seg
        if segment and segment.mapID and (not record.mapID or segment.mapID == record.mapID)
            and segment.subZone and segment.subZone ~= ""
            and segment.from <= beat.at and beat.at < segment.to then return segment end
    end
end

local function SameWitnesses(a, b)
    local seen = {}
    for _, guid in ipairs(a.quest.witnesses or {}) do seen[guid] = true end
    for _, guid in ipairs(b.quest.witnesses or {}) do
        if not seen[guid] then return false end
        seen[guid] = nil
    end
    return next(seen) == nil
end

function Narrative.OutingBackground(phases, stories, owner, levelLog)
    if not owner or not (levelLog or ns.Locale.Is("enUS")) then return end
    local focus
    for _, phase in ipairs(phases) do
        local events = Events(stories[phase])
        for i, event in ipairs(events) do
            if DirectedPairAt(events, i, owner) then
                focus = event.beat
                break
            end
        end
        if focus then break end
    end
    if not (focus or levelLog) then return end

    local skip, summaries = {}, {}
    local summary = levelLog and L["I handed in several quests."]
        or focus.questProgress and L["I handed in several other quests along the way."]
        or L["I handed in several quests along the way."]
    for _, phase in ipairs(phases) do
        local run, first = {}, nil
        local function FinishRun()
            if #run >= 3 then
                local records = {}
                for _, beat in ipairs(run) do
                    skip[beat] = true
                    for _, record in ipairs(beat.records or {}) do records[#records + 1] = record end
                end
                local entries = ns.ListFor(summaries, phase)
                entries[#entries + 1] = { records = records, text = summary, at = run[#run].at }
            end
            run, first = {}, nil
        end
        local notes = levelLog and ns.JournalMemories.EncounterNotes(owner, phase.from, phase.to) or {}
        local noteIndex = 1
        for _, entry in ipairs(Events(stories[phase])) do
            while notes[noteIndex] and notes[noteIndex].at <= entry.at do
                FinishRun()
                noteIndex = noteIndex + 1
            end
            local beat = entry.beat
            local source = entry.fact == beat and beat.routineTurnIn and beat.quest.id and beat.quest.cycle
                and TurnInSource(beat, phase)
            if Protected(beat, owner) or focus and SameQuest(focus.questProgress, beat.quest) then source = nil end
            if not source or first and (source.mapID ~= first.mapID or source.subZone ~= first.subZone
                or beat.at - run[1].at > ROUTINE_HAND_IN_WINDOW or not SameWitnesses(run[1], beat)) then
                FinishRun()
            end
            if source then
                first = first or source
                run[#run + 1] = beat
            end
        end
        FinishRun()
    end
    if not next(summaries) then return end
    return { skip = skip, summaries = summaries }
end

-- A named action can carry the fighting at a place. Keep a representative
-- credited kill when routine kills are the only combat evidence there.
-- Without a recorded place, only actions in the same encounter can compete.
local function CombatPlace(encounter)
    if encounter.mapID and encounter.subZone and encounter.subZone ~= "" then
        return encounter.mapID .. ":" .. encounter.subZone
    end
    return encounter.id or encounter
end

-- A long player-group fight can have many supported finishing blows. Each
-- still belongs to its own Details, but the encounter needs one subject.
local function CrowdedFights(events, owner)
    local fights = {}
    for _, event in ipairs(events) do
        if event.encounter and event.scene then
            local fight = fights[event.scene]
            if not fight then
                fight = { count = 0 }
                fights[event.scene] = fight
            end
            local fact = event.fact
            if Protected(event.beat, owner) then fight.protected = true end
            if fact.groupedKill then
                fight.count = fight.count + 1
                fight.first = fight.first or event
                if fact.opening then fight.named = event end
                if fact.focus then fight.focus = event end
            else
                fight.hasOtherAction = true
            end
        end
    end
    for id, fight in pairs(fights) do
        if fight.count < CROWD_KILLS or fight.protected then
            fights[id] = nil
        else
            fight.keep = fight.focus or not fight.hasOtherAction and (fight.named or fight.first)
        end
    end
    return fights
end

local function CompactRoutine(events, details, detailClaims, owner)
    local representative, routine, paired, omitted = {}, {}, {}, {}
    local crowded = CrowdedFights(events, owner)
    if ns.Locale.Is("enUS") then
        for i, event in ipairs(events) do
            local pair = DirectedPairAt(events, i, owner)
            if pair then paired[event.encounter.id] = { [event.fact] = true, [pair.next] = true } end
        end
    end
    for _, event in ipairs(events) do
        if event.encounter then
            local beat, place = event.beat, CombatPlace(event.encounter)
            local fight, pair = crowded[event.scene], paired[event.encounter.id]
            if fight and event.fact.groupedKill then
                if pair and pair[event.fact] or not pair and fight.keep == event then
                    representative[place] = false
                else
                    omitted[event] = true
                end
            elseif (event.fact.routineKill or event.fact.backgroundKill and pair) and not Protected(beat, owner) then
                routine[event] = place
                if representative[place] == nil then representative[place] = event end
            elseif (event.fact.fightContext and not event.fact.progress) or event.fact.routineKill then
                -- A more specific action or a reader's choice tells this part.
                representative[place] = false
            end
        end
    end

    local kept = {}
    for _, event in ipairs(events) do
        local place = routine[event]
        if omitted[event] or place and representative[place] ~= event then
            details[#details + 1] = event.fact.text
            detailClaims[#details] = event.fact.claims
        else
            kept[#kept + 1] = event
        end
    end
    return kept
end

local function RecallDeath(scene, current, previous, owner)
    local later, earlier = current.record, previous.record
    if earlier.id == later.id or earlier.t >= later.t
        or earlier.mapID ~= later.mapID or earlier.subZone ~= later.subZone
        or #ns.JournalMemories.EncounterNotes(owner, earlier.t, later.t + 1) > 0 then return end
    local words = ns.Fmt(L["Later, I died again %s.##zone"], current.place)
    scene.text = words
    scene.claims = { Narrative.Claim("death.died", "repeated-death-at-recorded-place", later.t,
        words, { current.source, previous.source }, { death = later.id, map = later.mapID }) }
end

local function DeathAfterPlace(event, previous)
    local death = event.fact.deathPlace
    local place = previous and previous.fact.placeMention
    if not (death and place) or previous.at >= event.at
        or death.mapID ~= place.mapID or death.subZone ~= place.subZone then return end
    local words = L["Then I died there."]
    return words, Narrative.Claim("death.died", "death-at-established-place", death.t, words, {
        { record = death, fields = { "id", "t", "mapID", "subZone" } },
        { record = place, fields = { "questID", "cycle", "t", "mapID", "subZone" } },
    }, { death = death.id, map = death.mapID })
end

local function Scenes(beats, details, detailClaims, owner)
    local scenes, events, i = {}, Events(beats), 1
    local compose = owner and ns.Locale.Is("enUS")
    if owner then events = CompactRoutine(events, details, detailClaims, owner) end
    for _, event in ipairs(events) do
        local anchor = owner and event.fact.noteAnchor
        local note = anchor and ns.JournalMemories.GetEncounterNote(owner, anchor.ref)
        if note and note.at == anchor.at then event.noteAnchor = anchor end
    end
    local previousFight, previousDeath
    while i <= #events do
        local first = events[i]
        if not first.scene and first.fact == first.beat then
            scenes[#scenes + 1] = first.beat
            if first.beat.arrival or first.beat.key == "time" or first.beat.crossing
                or owner and Protected(first.beat, owner) then previousDeath = nil end
            i = i + 1
        else
            local lines, afterSetup, members, seen, claims = {}, {}, {}, {}, {}
            local lead, progress, last, mentionedFight, openingStop = first.beat
            local backgroundCombat, routineCombat = first.encounter ~= nil, first.encounter ~= nil
            local laterFight = first.encounter and previousFight and first.encounter.id ~= previousFight.id
                and first.encounter.started > previousFight.ended
            repeat
                local event = events[i]
                local fact, beat = event.fact, event.beat
                routineCombat = routineCombat and not not fact.routineKill
                backgroundCombat = backgroundCombat and not not (fact.groupedKill or fact.backgroundKill
                    or fact.fightContext and not fact.progress)
                if not seen[beat] then
                    members[#members + 1], seen[beat] = beat, true
                    if (beat.interestScore or beat.priority) > (lead.interestScore or lead.priority) then lead = beat end
                end
                -- A construction may say two adjacent actions in one sentence.
                -- An intervening beat keeps both actions in their original order.
                local pair, following = fact.pair, events[i + 1]
                local joined = pair and following and following.beat == beat and following.fact == pair.next
                    and not (event.noteAnchor or following.noteAnchor)
                    and (pair.directed and compose and not Protected(beat, owner)
                        or not pair.directed and not mentionedFight and (not previousFight or previousFight.id ~= event.scene))
                local deathWords, deathClaim = DeathAfterPlace(event, last)
                local opening = compose and not mentionedFight and fact.opening
                local words = deathWords or joined and pair.text or opening
                    or (fact.words and fact.words(mentionedFight, laterFight) or fact.text)
                if joined and pair.directed or opening and words == opening then openingStop = fact.openingStop end
                local item = fact.itemScene
                local itemClaims
                if item and openingStop == item.stop and not Protected(beat, owner) then
                    words, itemClaims = item.withoutPlace()
                end
                if itemClaims then
                    AddClaims(claims, itemClaims)
                elseif deathClaim then
                    claims[#claims + 1] = deathClaim
                elseif joined then
                    AddClaims(claims, pair.claims)
                elseif words == fact.text then
                    AddClaims(claims, fact.claims)
                end
                mentionedFight = mentionedFight or fact.fightContext or joined and following.fact.fightContext
                lines[#lines + 1] = words
                afterSetup[#afterSetup + 1] = (joined and pair.afterSetup) or fact.afterSetup or words
                progress = fact.progress or progress
                last, i = event, i + 1
                if joined then last, i = following, i + 1 end
            until not (first.scene and events[i] and events[i].scene == first.scene
                and not (last.fact.endsScene or first.noteAnchor or events[i].noteAnchor)
                and (events[i].beat == last.beat
                    or not (HasNote(last.beat, owner) or HasNote(events[i].beat, owner))))
            local scene = {}
            for key, value in pairs(lead) do scene[key] = value end
            scene.at, scene.endAt = first.at, last.at
            scene.text, scene.members, scene.claims = table.concat(lines, " "), members, claims
            if first.noteAnchor then
                scene.noteAnchor, scene.separateFromArrival = first.noteAnchor, true
            end
            scene.fatal = first == last and first.fact.fatal or nil
            scene.localDeed = first == last and first.fact.localDeed and #lead.events == 1 and first.fact.localDeed or nil
            scene.objectiveCompletion = first == last and first.fact.objectiveCompletion or nil
            scene.backgroundCombat = backgroundCombat
            scene.routineCombat = routineCombat
            scene.meaningfulCombat = first.encounter ~= nil and not (routineCombat or progress or last.fact.objectiveCompletion)
            scene.questItem = last.fact.itemScene and last.fact.itemScene.record
            scene.questProgress = progress and { id = progress.id, cycle = progress.cycle,
                started = progress.started, afterSetup = table.concat(afterSetup, " ") }
            local focus = compose and first.fact.focus
            if focus and #lines == 2 and last.fact == focus.next and not Protected(lead, owner)
                and (not first.fact.pair or not first.fact.pair.directed or lines[1] == first.fact.pair.text) then
                scene.text = focus.opening .. " " .. focus.completion
                scene.claims = focus.claims
                scene.questProgress.afterSetup = focus.opening .. " " .. focus.afterSetup
                scene.questProgress.focus = focus
            end
            local plain = first == last and first.fact.plainDeath
            if owner and (scene.noteAnchor or Protected(lead, owner)) then
                previousDeath = nil
            elseif owner and plain then
                if previousDeath then RecallDeath(scene, plain, previousDeath, owner) end
                previousDeath = plain
            elseif scene.fatal then
                previousDeath = nil
            end
            scenes[#scenes + 1] = scene
            if mentionedFight and first.encounter then previousFight = first.encounter end
        end
    end
    return scenes
end

-- The second fatality can refer back to the first one's place. Keep both
-- encounters in the paragraph so their sources and notes stay independent.
local function FatalPair(first, second, owner)
    local a, b = first.fatal, second and second.fatal
    if not (owner and a and b) or Protected(first, owner) or Protected(second, owner) then return end
    local earlier, later = a.record, b.record
    if earlier.id == later.id or earlier.encounterID == later.encounterID
        or second.at <= first.at or second.at - first.at > REPEATED_FATAL_WINDOW
        or earlier.mapID ~= later.mapID or earlier.subZone ~= later.subZone
        or #ns.JournalMemories.EncounterNotes(owner, first.at, second.at + 1) > 0 then return end
    local claims = {}
    AddClaims(claims, first.claims)
    claims[#claims + 1] = Narrative.Claim("death.killed", "repeated-fatal-fight", second.at, b.text, {
        b.source, { record = earlier, fields = { "id", "t", "mapID", "subZone" } },
    }, { death = later.id, creature = later.npcID, map = later.mapID })
    return { first, second }, first.text .. " " .. b.text, claims
end

local function ItemCompletionPair(first, second, owner)
    if not (second and first.at == second.at) or Protected(first, owner) or Protected(second, owner) then return end
    local find, outcome = first, second
    if second.itemCompletion then find, outcome = second, first end
    local completion = find.itemCompletion
    if completion and completion.record == outcome.objectiveCompletion then
        return { first, second }, completion.text, completion.claims
    end
end

-- A nearby level-up can close a quest stop. Keep story choices, authored
-- passages and notes intact, and use both records to locate the scene.
local function RewordClaim(claim, words, unit)
    return Narrative.Claim(claim.predicate, claim.form, claim.at, words, claim.sources, claim.arguments, unit)
end

local TRIP_SCENE = {
    flight = {
        flight = L["I flew %1$s, then on %2$s.##zone"],
        boat = L["I flew %1$s, then took the boat %2$s.##zone"],
    },
    boat = {
        flight = L["I took the boat %1$s, then flew %2$s.##zone"],
        boat = L["I went by boat %1$s and on %2$s.##zone"],
    },
    hearth = {
        flight = L["I used my Hearthstone to return to %1$s, then flew %2$s.##zone"],
        boat = L["I used my Hearthstone to return to %1$s, then took the boat %2$s.##zone"],
    },
}

-- Transport records can share a paragraph at a recorded transfer. For combat,
-- each deed still belongs to its own encounter even when both share one stop.
local function ContinueActivity(first, next, owner, journey)
    if not (owner and journey and next) then return end
    local a, b = first.transport, next.transport
    local mode, arrival
    if b and b.destination and type(b.record.from) == "number" and b.record.from < next.at then
        if a and a.destination and a.record.mapID2 == b.record.mapID1 and type(a.record.to) == "number"
            and b.record.from >= a.record.to and b.record.from - a.record.to <= STOP_SCENE_WINDOW then
            mode, arrival = a.record.kind, a.destination
        elseif first.transferFromHearth and b.record.from > first.at and b.record.from - first.at <= STOP_SCENE_WINDOW then
            mode, arrival = "hearth", first.transferFromHearth(b.record)
        end
    end
    local one, two = first.localDeed, next.localDeed
    local combat = one and two and one.recipient == two.recipient and one.record ~= two.record
        and two.record.started > one.record.ended and two.record.started - one.record.ended <= STOP_SCENE_WINDOW
        and Narrative.RecordedStop(journey, one.record, one.record.started, two.record, two.record.ended)
    if not (arrival or combat) or Protected(first, owner) or Protected(next, owner)
        or #ns.JournalMemories.EncounterNotes(owner, first.at, next.at + 1) > 0 then return end
    if arrival then
        local words = ns.Fmt(TRIP_SCENE[mode][b.record.kind], arrival, b.destination)
        local unit = {}
        return words, { RewordClaim(first.claims[1], words, unit), RewordClaim(next.claims[1], words, unit) }
    end
    return one.lead .. " " .. two.follow, {
        Narrative.Claim(one.predicate, "local-fight-deed", one.record.ended, one.lead, { one.source }),
        Narrative.Claim(two.predicate, "later-local-fight-deed", two.record.ended, two.follow, { two.source }),
    }
end

local function CloseQuestStop(group, next, line, claims, owner, journey)
    local last = group[#group]
    if not (owner and journey and next and line) then return end
    -- Both captures use server seconds. Preserve reading order when the clocks tie.
    local levelFirst = #group == 1 and last.levelMilestone and last.at == next.at
    local handIn, level = last, next
    if levelFirst then handIn, level = next, last end
    local quest, milestone = handIn.quest, level.levelMilestone
    if not (milestone and quest and quest.turnedIn and quest.place) or handIn.researchPassage then return end
    local record = quest.record
    if record.custom or record.customOf or record.inserted or record.t ~= (handIn.endAt or handIn.at)
        or level.at < record.t or level.at - record.t > STOP_SCENE_WINDOW
        or not Narrative.RecordedStop(journey, record, record.t, milestone.pin, level.at)
        or Protected(next, owner) then return end
    for _, beat in ipairs(group) do
        if beat.researchPassage or Protected(beat, owner) then return end
        for _, member in ipairs(beat.members or {}) do
            if member.researchPassage or Protected(member, owner) then return end
        end
    end
    if #ns.JournalMemories.EncounterNotes(owner, group[1].at, next.at + 1) > 0 then return end

    local joined = {}
    if levelFirst then
        AddClaims(joined, claims)
        if quest.withoutPlace then
            joined[#joined + 1] = RewordClaim(handIn.claims[1], quest.withoutPlace)
            return line .. " " .. quest.withoutPlace, joined
        end
        AddClaims(joined, handIn.claims)
        return line .. " " .. handIn.text, joined
    end
    -- Separate sentences let a later note sit next to its action in the settled book.
    local located
    if #group == 1 and quest.stopLead and line == handIn.text then
        line, joined[1] = quest.stopLead, RewordClaim(claims[1], quest.stopLead)
        located = true
    else
        AddClaims(joined, claims)
        for _, claim in ipairs(joined) do
            local args = claim.arguments
            if claim.predicate == "quest.turned-in" and args and args.quest == record.questID
                and args.cycle == record.cycle and args.subzone == record.subZone
                and claim.words:find(quest.place, 1, true) then
                located = true
                break
            end
        end
    end
    local words = located and (level.at > record.t and milestone.later or milestone.words) or level.text
    -- Finish the hand-in (including its receipts) before this separate event.
    return line, joined, words
end

local function WithQuestRewards(line, claims, members, rewardDetail, grouped)
    local handIns, rewards = 0, nil
    for _, member in ipairs(members) do
        local quest = member.quest
        if quest and quest.turnedIn then
            handIns = handIns + 1
            if quest.reward then
                rewards = rewards or {}
                rewards[#rewards + 1] = quest
            end
        end
    end
    if not rewards then return line, claims end
    local joined = {}
    AddClaims(joined, claims)
    for _, quest in ipairs(rewards) do
        local detail = grouped or quest.observedDelivery
        local time = quest.observedDelivery and ns.UI.Format.Clock(quest.record.t)
        local words, claim = quest.reward((detail or handIns > 1) and quest.quoted or nil, time)
        if detail then
            rewardDetail(quest, words, claim)
        else
            line = line .. " " .. words
            joined[#joined + 1] = claim
        end
    end
    return line, joined
end

local function QuestBackground(beat, owner, outdoor)
    if not ((beat.routineLoot or outdoor and beat.routineCombat)
        and not (beat.arrival or Protected(beat, owner))) then return end
    for _, member in ipairs(beat.members or {}) do
        if Protected(member, owner) then return end
    end
    return true
end

local function QuestItemFollower(beats, index, item, owner, roadOpening, outdoor)
    if not (owner and item.questItem) then return index end
    local following = index
    while beats[following] and QuestBackground(beats[following], owner, outdoor) do
        following = following + 1
    end
    local handIn = beats[following]
    if not handIn or handIn.followsQuestItem ~= item.questItem then return index end
    if roadOpening then
        for i = index, following do
            if roadOpening(beats[i], item.endAt or item.at) then return end
        end
    end
    return following
end

local function ArrivalAction(landing, action, owner, phase)
    local arrival = landing and landing.arrival
    return phase and owner and arrival and action and action.arrivalAction
        and not (action.supportingOnly or action.separateFromArrival)
        and ns.DayStart(landing.at) == ns.DayStart(action.at)
        and SameArrival(action, arrival) and Text.UninterruptedArrival(phase, arrival, action.at)
        and not (Protected(landing, owner) or Protected(action, owner))
        and #ns.JournalMemories.EncounterNotes(owner, landing.at, action.at + 1) == 0
end

function Narrative.Compose(beats, owner, context, journey, roadOpening, phase)
    for i, beat in ipairs(beats) do beats[i] = Realized(beat, context and context[beat]) end
    local routineDetails, detailClaims, detailMetadata = {}, {}, {}
    beats = Scenes(beats, routineDetails, detailClaims, owner)
    local function RewardDetail(quest, words, claim)
        local detail = #routineDetails + 1
        routineDetails[detail], detailClaims[detail] = words, { claim }
        detailMetadata[detail] = { key = "quest-reward:" .. quest.id .. ":" .. tostring(quest.cycle), at = quest.record.t }
    end
    local paragraphs, i, previousAt = {}, 1, -math.huge
    while i <= #beats do
        local opening, beat = nil, beats[i]
        local primary, scenePlan
        i = i + 1
        local following, after = beats[i], beats[i + 1]
        if following and following.transport and ArrivalAction(following, after, owner, phase) then
            local words, evidence = ContinueActivity(beat, following, owner, journey)
            if words then
                opening = { text = words, claims = evidence, arrival = following.arrival, at = beat.at,
                    key = "time", records = { beat.records[1], following.records[1] } }
                beat, i = after, i + 2
            end
        end
        if not opening and beat.arrival and following
            and not (following.key or following.separateFromArrival or following.supportingOnly
                or HasNote(beat, owner) or HasNote(following, owner)) and SameArrival(following, beat.arrival)
            and (not (phase and following.arrivalAction) or ArrivalAction(beat, following, owner, phase)) then
            opening, beat = beat, following
            i = i + 1
        end
        local sighting
        if RecipientSighting(beat, beats[i], owner, journey) then
            sighting, beat = beat, beats[i]
            i = i + 1
        end
        local group, line, claims = HandInStory(beats, i - 1, owner, journey)
        local routineHandIns
        if not group then
            group, line, claims = NamedHandInPair(beat, beats[i], owner, journey, routineDetails, detailClaims)
            routineHandIns = group ~= nil
        end
        if not group then group, line, claims = FatalPair(beat, beats[i], owner) end
        if not group then group, line, claims = ItemCompletionPair(beat, beats[i], owner) end
        if group then
            i = i + #group - 1
        else
            group = { beat }
            while #group < (beat.groupLimit or MAX_GROUP) and beats[i]
                and not (HasNote(group[#group], owner) or HasNote(beats[i], owner))
                and Narrative.CanJoin(group[#group], beats[i], group, owner) do
                group[#group + 1] = beats[i]
                i = i + 1
            end
            if beat.compose and #group > 1 then
                local background
                line, claims, background = beat.compose(group, owner, opening)
                if beat.individualDetail then
                    for _, part in ipairs(group) do
                        local detail = #routineDetails + 1
                        routineDetails[detail], detailClaims[detail] = beat.individualDetail(part)
                        detailMetadata[detail] = { key = "observation:" .. (part.id or part.order), at = part.at }
                    end
                end
                for _, part in ipairs(background or {}) do
                    routineDetails[#routineDetails + 1] = part.text
                    detailClaims[#routineDetails] = part.claims
                    table.remove(group, 1)
                end
                beat = group[1]
            end
            local quest, noted = beat.quest, paragraphs[#paragraphs]
            if not line and #group == 1 and quest and quest.afterProgress and quest.handInAfterNote
                and noted and noted.noteAnchor then
                local previous = paragraphs[#paragraphs - 1]
                if previous and previous.beat.id == noted.beat.id and SameQuest(previous.beat.questProgress, quest) then
                    line, claims = quest.handInAfterNote()
                    routineDetails[#routineDetails + 1] = quest.beforeProgress.text
                    detailClaims[#routineDetails] = quest.beforeProgress.claims
                end
            end
            if not line then line, claims = beat.text, beat.claims end
        end
        local next = beats[i]
        local followIndex
        if #group == 1 then followIndex = QuestItemFollower(beats, i, beat, owner, roadOpening, journey ~= nil) end
        local follower = followIndex and beats[followIndex]
        if #group == 1 and follower and follower.follow and not (HasNote(beat, owner) or HasNote(follower, owner)
            or HandInBatch(beats, followIndex, owner, journey)) then
            local continuation, earlier, setupAt, omittedSetup, continuationClaims, omittedClaims, lookup, plan = follower.follow(beat)
            if continuation and (not setupAt or setupAt >= (opening and opening.at or previousAt)) then
                local joined = {}
                if earlier == nil or earlier == line then AddClaims(joined, claims) end
                AddClaims(joined, continuationClaims)
                claims = joined
                line = earlier == "" and continuation or (earlier or line) .. " " .. continuation
                scenePlan = plan
                if omittedSetup then
                    routineDetails[#routineDetails + 1] = omittedSetup
                    detailClaims[#routineDetails] = omittedClaims
                end
                -- Intervening routine actions keep their own time in Details.
                for receiptIndex = i, followIndex - 1 do
                    local receipt = beats[receiptIndex]
                    local detail = #routineDetails + 1
                    routineDetails[detail], detailClaims[detail] = receipt.text, receipt.claims
                    detailMetadata[detail] = { key = "background:story:" .. (receipt.id or receipt.order), at = receipt.at }
                end
                if lookup then
                    local detail = #routineDetails + 1
                    routineDetails[detail], detailClaims[detail], detailMetadata[detail] = lookup.text, lookup.claims, lookup
                end
                group[2], i = follower, followIndex + 1
                if beat.questProgress and beat.questProgress.preferOutcome then primary = follower end
                local ending, from = beats[i], follower.at
                if owner and follower.sceneEnding and ending and not Protected(ending, owner)
                    and #ns.JournalMemories.EncounterNotes(owner, from, ending.at + 1) == 0 then
                    local words, endingClaims, inDetails = follower.sceneEnding(ending)
                    if words then
                        line = line .. " " .. words
                        AddClaims(claims, endingClaims)
                        if not inDetails then
                            group[3], i, from = ending, i + 1, ending.at
                            ending = beats[i]
                        end
                    end
                end
                while owner and follower.backgroundAfter and ending and not Protected(ending, owner)
                    and follower.backgroundAfter(ending)
                    and #ns.JournalMemories.EncounterNotes(owner, from, ending.at + 1) == 0 do
                    local detail = #routineDetails + 1
                    routineDetails[detail], detailClaims[detail] = ending.text, ending.claims
                    detailMetadata[detail] = { key = "background:story:" .. (ending.id or ending.order), at = ending.at }
                    from, i = ending.at, i + 1
                    ending = beats[i]
                end
            end
        end
        if #group == 1 and not opening and line == beat.text then
            -- Let a leg carry its own company before it is folded into a transfer.
            local after = beats[i + 1]
            local company = next and next.transport and after and after.followsTransport == next.transport.record
                and not Protected(after, owner)
            local continuation, evidence
            if not company then continuation, evidence = ContinueActivity(beat, next, owner, journey) end
            if continuation then
                line, claims = continuation, evidence
                group[2], i = next, i + 1
            end
        end
        local levelEnding
        if #group < MAX_GROUP then
            local closing, closingClaims
            closing, closingClaims, levelEnding = CloseQuestStop(group, beats[i], line, claims, owner, journey)
            if closing then
                line, claims = closing, closingClaims
                group[#group + 1], i = beats[i], i + 1
            end
        end
        if sighting then
            table.insert(group, 1, sighting)
            primary = primary or beat
        end
        if opening then
            local opened = {}
            AddClaims(opened, opening.claims)
            AddClaims(opened, claims)
            claims = opened
            line = opening.text .. " " .. line
            if not opening.key then
                table.insert(group, 1, opening)
                beat = opening
            end
        end
        local lead
        for _, member in ipairs(group) do
            if not member.supportingOnly or Protected(member, owner) then lead = true; break end
        end
        -- An intervening scene can separate a provisional companion from
        -- its lead. Its own sources still render in Details.
        if lead and line and line ~= "" then
            local members, seen = {}, {}
            for _, part in ipairs(group) do
                for _, member in ipairs(part.members or { part }) do
                    if not seen[member] then members[#members + 1], seen[member] = member, true end
                end
            end
            previousAt = group[#group].endAt or group[#group].at
            line, claims = WithQuestRewards(line, claims, members, RewardDetail,
                routineHandIns or sighting and #members == 2)
            if levelEnding then
                line = line .. " " .. levelEnding
                for _, claim in ipairs(group[#group].claims) do
                    claims[#claims + 1] = RewordClaim(claim, levelEnding, claim.unit)
                end
            end
            paragraphs[#paragraphs + 1] = { text = line, beat = primary or beat, group = members, opening = opening,
                claims = claims, scenePlan = scenePlan,
                startAt = (opening or group[1]).at, endAt = previousAt, noteAnchor = beat.noteAnchor,
                backgroundCombat = #group == 1 and beat.backgroundCombat,
                routineCombat = #group == 1 and beat.routineCombat,
                meaningfulCombat = #group == 1 and beat.meaningfulCombat }
        end
    end
    return paragraphs, routineDetails, detailClaims, detailMetadata
end

local BUSY_DATE, FOREGROUND_SCENES = 8, 6

local function ForegroundRank(paragraph)
    if paragraph.backgroundCombat then return 28 end
    local best, transport, companyOnTransport = 0, nil, nil
    for _, beat in ipairs(paragraph.group) do
        local score = beat.interestScore or beat.priority or 42
        if beat.backgroundGathering or beat.incidental or beat.backgroundAction then
            score = 30
        elseif beat.quest and not (beat.quest.finale or beat.sharedOutcome or beat.questClimax) then
            score = beat.quest.turnedIn and 48 or 37
        elseif beat.transport then
            transport, score = beat.transport, beat.transport.destination and 56 or 38
        elseif beat.travelCompany then
            companyOnTransport, score = true, 44
        elseif beat.partyJoin then
            score = 44
        elseif beat.outingMilestone then
            score = math.max(70, score)
        elseif beat.regularCompany or beat.companyOpening then
            score = 80
        elseif beat.key == "company" then
            score = 60
        end
        best = math.max(best, score)
    end
    local beat = paragraph.beat
    if transport and transport.destination and companyOnTransport then best = math.max(best, 69) end
    if beat.questItem then best = math.max(best, 72) end
    if beat.questProgress and #paragraph.group > 1 then best = math.max(best, 74) end
    return best
end

local function QuestInterlude(scene)
    return scene.questInterlude and not (scene.incidental or scene.routineLoot)
        and (scene.rank >= ns.StoryInterest.main or scene.paragraph.meaningfulCombat)
end

local function PlanQuestResult(scenes)
    local items, endings, plan, strength, resolved = {}, {}, nil, 0, false
    for _, scene in ipairs(scenes) do
        local confirmed = {}
        for _, beat in ipairs(scene.paragraph.group) do
            if beat.endsQuestWork then confirmed[beat.endsQuestWork] = true end
        end
        for _, claim in ipairs(scene.paragraph.claims or {}) do
            local facts = claim.arguments
            if facts and facts.quest and ns.JourneyID(facts.cycle) then
                local key = facts.quest .. ":" .. facts.cycle
                if claim.predicate == "quest.objectives-met" and facts.item then
                    items[key] = { scene = scene, claim = claim }
                elseif claim.predicate == "quest.turned-in" or claim.predicate == "quest.authored-passage"
                    and scene.paragraph.beat.followsQuestItem then
                    local earlier = items[key]
                    if earlier and earlier.claim.at < claim.at then
                        resolved = resolved or claim.predicate == "quest.turned-in"
                        if earlier.scene == scene then
                            scene.rank = math.max(88, scene.rank)
                        else
                            if claim.predicate == "quest.turned-in" then
                                for _, source in ipairs(earlier.claim.sources) do
                                    if confirmed[Narrative.Source(source.record)] then
                                        endings[#endings + 1] = { pickup = earlier.scene.paragraph, handIn = scene.paragraph }
                                        break
                                    end
                                end
                            end
                            local value = 1 + (earlier.claim.arguments.subzone and 2 or 0) + (facts.subzone and 1 or 0)
                            if value > strength then
                                strength = value
                                plan = { pickup = earlier.scene, handIn = scene, from = earlier.claim.at, to = claim.at }
                            end
                        end
                    end
                end
            end
        end
    end
    if plan then
        local first, last = plan.pickup, plan.handIn
        first.rank, last.rank = math.max(88, first.rank), math.max(88, last.rank)
        for i = first.order + 1, last.order - 1 do
            local scene = scenes[i]
            local paragraph = scene.paragraph
            if QuestInterlude(scene) and paragraph.startAt > plan.from and paragraph.endAt < plan.to
                and (not plan.interlude or scene.rank > plan.interlude.rank) then plan.interlude = scene end
        end
        first.questPlan, last.questPlan = plan, plan
    end
    return resolved, endings
end

local function Zone(map)
    return map and (ns.ZoneOf(map) or map)
end

local function PlainRoute(paragraph)
    if #paragraph.group ~= 1 or paragraph.opening or paragraph.roadOpening then return end
    local claims = paragraph.claims
    local claim = claims and #claims == 1 and claims[1]
    if not claim or not claim.arguments then return end
    local stop = claim.sources and claim.sources[1] and claim.sources[1].record
    if claim.predicate == "route.questing" then return claim end
    if claim.predicate == "route.stopped" and stop and stop.kind == "stop" and stop.to and stop.from then
        return claim, stop
    end
end

local function EndingPlace(scene)
    local paragraph = scene.paragraph
    for _, claim in ipairs(paragraph.claims or {}) do
        local place = claim.arguments
        if claim.at == paragraph.endAt and place and place.map and place.subzone and place.subzone ~= ""
            and (scene.rank >= 55 or claim.predicate == "quest.turned-in") then return place end
    end
end

-- Arrange route context around the next specific scene. An arrival explains
-- where the story takes place. It supplies no purpose for the trip or the stop.
local function OutlineRoute(scenes, displaced, stayedInZone, continuesPlace)
    local approach, stops, ending, afterEnding = nil, {}, nil, 1
    for _, scene in ipairs(scenes) do
        local paragraph = scene.paragraph
        local beat = paragraph.beat
        local route, record
        if not scene.protected then route, record = PlainRoute(paragraph) end
        if route and (not record or record.to - record.from < 15 * 60) then
            stops[#stops + 1] = { paragraph = paragraph, claim = route, record = record }
        elseif beat.transport and #paragraph.group == 1 then
            approach = { paragraph = paragraph, trip = beat.transport }
            if not displaced[paragraph] then ending = nil end
        elseif not displaced[paragraph] and not (scene.incidental or scene.companyOpening or paragraph.routineCombat)
            and scene.rank >= 55 then
            local opening = paragraph.opening and paragraph.opening.transport
            local trip = opening or approach and approach.trip
            local arrival = trip and trip.arrival
            local zone = Zone(Narrative.Location(beat))
            local linked = zone and arrival and Zone(arrival.mapID) == zone and arrival.t <= beat.at
                and stayedInZone(arrival, beat.at)
            if linked and not opening then displaced[approach.paragraph] = nil end
            for _, stop in ipairs(stops) do
                local claim = stop.claim
                local stopZone = Zone(claim.arguments.map)
                local visit = { mapID = claim.arguments.map, t = claim.at, transport = true }
                local sameVisit = stopZone and stopZone == zone and claim.at <= beat.at
                    and stayedInZone(visit, beat.at)
                local redundant = sameVisit and (claim.predicate == "route.stopped" or scene.questDevelopment)
                if not redundant and claim.predicate == "route.stopped" and linked and trip.record.from
                    and stopZone and stopZone == Zone(trip.record.mapID1) and claim.sources[1].record.to <= trip.record.from then
                    redundant = stayedInZone(visit, trip.record.from)
                end
                if stopZone and redundant then displaced[stop.paragraph] = "route" end
            end
            approach, stops, ending, afterEnding = nil, {}, scene, 1
        elseif not displaced[paragraph] then
            ending = not (scene.incidental or scene.companyOpening or paragraph.routineCombat) and scene
            afterEnding = #stops + 1
        end
    end
    -- Let the last action end the entry when the route only records more
    -- time at the same place. Keep any later independent stop or scene.
    local place = ending and EndingPlace(ending)
    if not place then return end
    local at = ending.paragraph.endAt
    for i = afterEnding, #stops do
        local stop = stops[i]
        local record = stop.record
        if not record or record.mapID ~= place.map or record.subZone ~= place.subzone
            or not continuesPlace(record, at) then break end
        displaced[stop.paragraph] = "route"
        at = record.to - 1
    end
end

local function ResumeQuest(paragraph, owner)
    local first = paragraph.claims and paragraph.claims[1]
    if not (first and first.at == paragraph.beat.at
        and (first.predicate == "quest.turned-in" or first.predicate == "quest.authored-passage")
        and first.words and first.words:sub(1, 2) == "I " and paragraph.text:sub(1, #first.words) == first.words
        and not Protected(paragraph.beat, owner)) then return end
    local words = ns.Fmt(L["Later, %s"], first.words)
    local claims = {}
    for i, claim in ipairs(paragraph.claims) do
        claims[i] = claim.words == first.words and RewordClaim(claim, words, claim.unit) or claim
    end
    paragraph.claims = claims
    paragraph.text = words .. paragraph.text:sub(#first.words + 1)
    return paragraph.text
end

-- Refer back to the last visible pickup only after the outline has kept a
-- distinct side scene between it and its verified hand-in. An unrelated
-- quest or author's note leaves the ending's standalone wording in place.
local function ResumeAfterInterludes(scenes, displaced, resumed, owner)
    local pickup, side
    for _, scene in ipairs(scenes) do
        local paragraph = scene.paragraph
        if not displaced[paragraph] then
            local beat = paragraph.beat
            if pickup and beat.followsQuestItem == pickup and side and side.endAt < beat.at
                and #ns.JournalMemories.EncounterNotes(owner, pickup.t, beat.at + 1) == 0 then
                resumed[paragraph] = ResumeQuest(paragraph, owner)
            end
            for _, member in ipairs(paragraph.group) do
                if member.quest or member.questDevelopment or member.questProgress then pickup, side = nil, nil end
            end
            if beat.questItem and not Protected(beat, owner) then
                pickup, side = beat.questItem, nil
            elseif pickup and paragraph.startAt > pickup.t and QuestInterlude(scene) then
                side = paragraph
            end
        end
    end
end

-- Outline a date in reading order, across route passage boundaries.
-- A line's evidence and its authored annotation travel with the line.
function Narrative.OutdoorOutline(phases, readings, owner, stayedInZone, continuesPlace, checkpoint)
    local dates, displaced, covered, quiet, resumed = {}, {}, {}, {}, {}
    for _, phase in ipairs(phases) do
        local reading = readings[phase]
        for _, paragraph in ipairs(reading and reading.lineEvidence or {}) do
            if checkpoint then checkpoint() end
            local date = ns.DayStart(paragraph.startAt)
            local scenes = ns.ListFor(dates, date)
            local protected, incidental, opening = paragraph.noteAnchor ~= nil, true, false
            local routineLoot, questDevelopment, questInterlude = true, false, paragraph.meaningfulCombat
            local closing, hunt, crossing = nil, false, true
            for _, beat in ipairs(paragraph.group) do
                if Protected(beat, owner) or beat.arcPassage or beat.closingScene then protected = true end
                closing = closing or beat.closingScene
                hunt = hunt or beat.huntScene
                crossing = crossing and beat.crossing == true
                if beat.key and beat.records and not protected then
                    local _, authored = ns.StoryInterest.Score(beat)
                    protected = authored
                end
                incidental = incidental and beat.incidental == true
                routineLoot = routineLoot and beat.routineLoot == true
                questDevelopment = questDevelopment or beat.questDevelopment ~= nil
                questInterlude = questInterlude or beat.questInterlude == true
                opening = opening or beat.regularCompany or beat.companyOpening
            end
            if (incidental or routineLoot or paragraph.routineCombat) and (paragraph.opening or paragraph.roadOpening) then
                protected = true
            end
            scenes[#scenes + 1] = { paragraph = paragraph, order = #scenes + 1,
                protected = protected, incidental = incidental, companyOpening = opening,
                routineLoot = routineLoot, questDevelopment = questDevelopment, questInterlude = questInterlude,
                closing = closing, hunt = hunt, crossing = crossing }
        end
    end
    for _, scenes in pairs(dates) do
        if checkpoint then checkpoint() end
        local hasLoot, hasQuest = false, false
        for _, scene in ipairs(scenes) do
            hasLoot = hasLoot or scene.routineLoot and not scene.protected
            hasQuest = hasQuest or scene.questDevelopment
        end
        local background, orientation, hunt, closing = 0, nil, nil, nil
        for _, scene in ipairs(scenes) do
            scene.rank = ForegroundRank(scene.paragraph)
            -- Apply the preference before a busy date limits its scenes.
            if hasLoot and hasQuest then
                if scene.routineLoot then scene.rank = 30
                elseif scene.questDevelopment then scene.rank = math.max(ns.StoryInterest.main, scene.rank) end
            end
            if not scene.protected and scene.rank < 50 then background = background + 1 end
            if scene.companyOpening and not orientation then orientation = scene end
            if scene.hunt and not scene.protected and (not hunt or scene.rank > hunt.rank) then hunt = scene end
            if scene.closing then closing = scene end
        end
        -- Keep a completed hunt with a known quarry on a crowded date.
        -- One such outcome can stand alongside the ordinary scene budget.
        if hunt then hunt.protected = true end
        if closing then
            for _, scene in ipairs(scenes) do
                if scene.crossing and not scene.protected and scene.order > closing.order
                    and scene.paragraph.startAt <= closing.closing.to then displaced[scene.paragraph] = true end
            end
        end
        local resolved, endings = PlanQuestResult(scenes)
        if #scenes > BUSY_DATE and background >= 3 then
            table.sort(scenes, function(a, b)
                if a.rank ~= b.rank then return a.rank > b.rank end
                return a.order < b.order
            end)
            local selected, company = orientation and not orientation.protected and 1 or 0, orientation ~= nil
            for _, scene in ipairs(scenes) do
                local paragraph = scene.paragraph
                local roster = scene.companyOpening or paragraph.beat.key == "company"
                local quest = scene.questPlan
                if not (scene.protected or scene == orientation or scene.kept or displaced[paragraph]) then
                    local linked = quest and (scene == quest.pickup and quest.handIn or quest.pickup)
                    local cost = linked and not (linked.protected or linked.kept) and 2 or 1
                    if selected + cost <= FOREGROUND_SCENES and (scene.rank >= 50 or selected < 2)
                        and not (roster and company) then
                        selected, company = selected + cost, company or roster
                        scene.kept = true
                        if linked then linked.kept = true end
                    else
                        displaced[paragraph] = true
                    end
                end
                -- Reserve one available place for the interlude once both
                -- actions are in. The paragraphs keep their reading order.
                local side = quest and quest.interlude
                if side and not (side.protected or side.kept) and selected < FOREGROUND_SCENES
                    and (quest.pickup.protected or quest.pickup.kept) and (quest.handIn.protected or quest.handIn.kept) then
                    side.kept, selected = true, selected + 1
                end
            end
            table.sort(scenes, function(a, b) return a.order < b.order end)
            -- The limit chooses what to set up. A named ending already
            -- proved by a visible pickup can keep its own chronological slot.
            local keep = {}
            for _, ending in ipairs(endings) do
                if not displaced[ending.pickup] then keep[ending.handIn] = true end
            end
            for paragraph in pairs(keep) do displaced[paragraph] = nil end
        end
        local hasScene, hasQuestDevelopment
        for _, scene in ipairs(scenes) do
            local paragraph = scene.paragraph
            if not (displaced[paragraph] or scene.incidental or scene.companyOpening or paragraph.beat.key == "company")
                and scene.rank >= 55 then
                hasScene = true
            end
            if not displaced[paragraph] and scene.questDevelopment then hasQuestDevelopment = true end
        end
        for _, scene in ipairs(scenes) do
            local paragraph = scene.paragraph
            if not scene.protected and (hasScene and scene.incidental or resolved and paragraph.routineCombat
                or hasQuestDevelopment and scene.routineLoot) then
                displaced[paragraph] = true
            end
            if not displaced[scene.paragraph] then
                for _, beat in ipairs(scene.paragraph.group) do
                    for record in pairs(beat.accumulation or {}) do covered[record] = true end
                end
            end
        end
        for _, scene in ipairs(scenes) do
            local paragraph = scene.paragraph
            if not (scene.protected or displaced[paragraph] or paragraph.opening) then
                local routine = true
                for _, beat in ipairs(paragraph.group) do
                    if not (beat.backgroundGathering and covered[Narrative.Source(beat.records[1])]) then
                        routine = false
                        break
                    end
                end
                if routine then displaced[paragraph] = true end
            end
        end
        OutlineRoute(scenes, displaced, stayedInZone, continuesPlace)
        ResumeAfterInterludes(scenes, displaced, resumed, owner)
        local only
        for _, scene in ipairs(scenes) do
            if not displaced[scene.paragraph] then
                if only or scene.protected then only = nil; break end
                only = scene.paragraph
            end
        end
        if only then
            local _, stop = PlainRoute(only)
            if stop then quiet[only] = stop end
        end
    end
    return displaced, quiet, resumed
end

-- Give the current reading a cue from its actual neighbour. The manuscript
-- keeps the independent sentences so either can still be read on its own.
function Narrative.SceneTransition(words, paragraph, block, group, previous, outing, owner)
    for _, beat in ipairs(group or paragraph and paragraph.group or {}) do
        if Protected(beat, owner) or beat.researchPassage then return words end
    end
    local current = paragraph and paragraph.claims
    local liveReturn = current and current[#current]
    if not (paragraph and paragraph.text == words and liveReturn and liveReturn.arguments
        and liveReturn.predicate == "battleground.outdoor-return" and liveReturn.words
        and words:sub(-#liveReturn.words) == liveReturn.words) then liveReturn = nil end
    if block and not block.claimsComplete then return words, liveReturn end
    local claims = block and block.claims or current
    local first = claims and claims[1]
    if not (first and first.arguments and first.at) then return words end
    if block then
        if first.first ~= 1 then return words end
    elseif not first.words or words:sub(1, #first.words) ~= first.words then
        return words
    end
    local wholeSentence = block and first.last == #words or not block and first.words == words
    local anchor = #claims == 1 and wholeSentence and first or liveReturn
    local last = claims[#claims]
    if last.arguments and last.predicate == "battleground.outdoor-return" then
        local endsHere = block and last.last == #words
            or not block and last.words and words:sub(-#last.words) == last.words
        if endsHere then anchor = last end
    end
    if not (previous and previous.at < first.at and ns.DayStart(previous.at) == ns.DayStart(first.at)) then
        return words, anchor
    end
    local prior, here = previous.arguments, first.arguments
    local elapsed = first.at - previous.at
    local cue
    if previous.predicate == "battleground.outdoor-return" and anchor == first
        and first.predicate == "character.leveled" and here.level and prior.map and prior.map == here.map
        and elapsed <= 2 * 60
        and Text.UninterruptedArrival(outing, { mapID = prior.map, t = previous.at, transport = true }, first.at) then
        if prior.subzone == here.subzone and (not prior.subzone or Text.UninterruptedArrival(outing,
            { mapID = prior.map, subZone = prior.subzone, t = previous.at }, first.at)) then
            cue = ns.Fmt(L["A little later, I reached level %d there."], here.level)
        else
            local template = L["A little later, I reached level %1$d %2$s.##zone"]
            local place = here.subzone and Narrative.Place({ mapID = here.map, subZone = here.subzone },
                template == "A little later, I reached level %1$d %2$s.")
            cue = place and ns.Fmt(template, here.level, place)
                or ns.Fmt(L["A little later, I reached level %d."], here.level)
        end
    elseif previous.predicate == "quest.objectives-met" and prior.item and anchor
        and first.predicate == "character.leveled" and here.level and prior.map and prior.map == here.map
        and prior.subzone and prior.subzone ~= "" and prior.subzone == here.subzone and elapsed <= 10 * 60 then
        cue = ns.Fmt(L["A little later, I reached level %d there."], here.level)
    elseif previous.predicate == "route.travelled" and prior.destination and elapsed > 5 * 60
        and first.predicate == "quest.objectives-met" and here.item and words:sub(1, 2) == "I "
        and here.map and Zone(prior.destination) == Zone(here.map)
        and Text.UninterruptedArrival(outing, { mapID = prior.destination, t = previous.at, transport = true }, first.at) then
        cue = ns.Fmt(L["Later, %s"], words)
    end
    if cue and #ns.JournalMemories.EncounterNotes(owner, previous.at, first.at + 1) == 0 then return cue, anchor end
    return words, anchor
end

-- A standalone statement about a named place can survive outside its source.
-- Take the whole statement and attribute it. A greeting, instruction or
-- mention in passing does not explain the place.
local LANDMARK_FACTS = {
    "is named for", "was named for", "takes its name from", "was known as",
    "was built", "was rebuilt", "was founded", "is home to", "was home to",
    "stands on", "stood on", "marks", "marked", "served as", "serves as",
}

local function LandmarkFact(source, landmark)
    if source.locale ~= "enUS" and source.locale ~= "enGB" then return end
    local name = Text.Written(source.kind == "page" and source.title or source.speaker)
    if name == "" or #name > 100 then return end
    local subject = Text.Written(landmark) .. " "
    for raw in source.text:gmatch("[^\r\n]+") do
        local line = Text.Written(raw)
        if #line <= 170 and line:sub(1, #subject) == subject and line:sub(-1) == "."
            and not line:sub(1, -2):find("[.!?;:]") then
            local description = line:sub(#subject + 1, -2):gsub("^once ", "")
            for _, relation in ipairs(LANDMARK_FACTS) do
                if description:sub(1, #relation + 1) == relation .. " " then
                    return source.kind == "page" and ns.Fmt(L["“%1$s” says %2$s"], name, line)
                        or ns.Fmt(L["%1$s had said %2$s"], name, line)
                end
            end
        end
    end
end

-- Preserve the visible wording, including any claim shared by several actions.
-- Only an earlier whole sentence can move the source past the paragraph start.
local function SourceBreak(words, at, block, paragraph)
    -- Older editions may have an unclaimed lead-in that predates the source.
    if block and not block.claimsComplete then return end
    local claims = paragraph and paragraph.claims
    if block then claims = block.claims end
    local earlierEnd, laterStart = 0, #words + 1
    local uncertain
    for _, claim in ipairs(claims or {}) do
        local first, last = claim.first, claim.last
        if not block and claim.words and claim.words ~= "" then
            first, last = words:find(claim.words, 1, true)
            if first and words:find(claim.words, first + 1, true) then first = nil end
        end
        if not first then
            if claim.at < at then return end
            uncertain = true
        elseif claim.at < at then
            earlierEnd = math.max(earlierEnd, last)
        else
            laterStart = math.min(laterStart, first)
        end
    end
    if earlierEnd == 0 then return laterStart == 1 and 1 or nil end
    if not uncertain and laterStart <= #words
        and words:sub(earlierEnd, earlierEnd):match("[.!?]") and laterStart > earlierEnd + 1
        and words:find("%S", earlierEnd + 1) == laterStart then return laterStart end
end

-- The feature supplies timed sentence units for a joined action. The joined
-- wording marks only the range to replace within the surrounding paragraph.
local function SourceInPlan(words, plan)
    local first, last = words:find(plan.joined, 1, true)
    if not first or words:find(plan.joined, last + 1, true) then return end
    local before = words:sub(1, first - 1) .. Sentence(plan.actions[1]) .. " "
    return before .. Sentence(plan.actions[2]) .. words:sub(last + 1), #before + 1
end

-- Only attach a fact to a visible scene from the very visit where the source
-- was acquired. The source must already have been available at that scene.
function Narrative.SourceFact(story, journey, sources)
    if not (journey and sources and #sources > 0) then return end
    for i, words in ipairs(story.lines) do
        -- Both the draft and the settled passage keep the group's reading
        -- order, even when the outcome supplies the draft's primary beat.
        local group = story.lineGroups and story.lineGroups[i]
        local beat = group and group[1]
        if beat and not (beat.fallback or beat.authored or HasNote(beat, ns.ownGUID)
            or story.lineNotes and story.lineNotes[i]) then
            local block = story.lineBlocks and story.lineBlocks[i]
            local paragraph = story.lineEvidence and story.lineEvidence[i]
            local plan
            if story.lineScenePlans then plan = story.lineScenePlans[i]
            elseif paragraph then plan = paragraph.scenePlan end
            local anchor = plan and plan.actions[1] or beat
            local map = anchor.record and anchor.record.mapID or Narrative.Location(beat)
            local stop = ns.Journey.At(journey, anchor.at)
            if stop and stop.kind == "stop" and stop.subZone and stop.subZone ~= ""
                and map == stop.mapID and anchor.at < stop.to
                and (not plan or anchor.record.subZone == stop.subZone)
                and words:find(Text.Written(stop.subZone), 1, true) then
                for _, source in ipairs(sources) do
                    local where = source.where
                    if source.at < anchor.at and source.at >= stop.from and not where.instanceID
                        and where.mapID == stop.mapID and where.subZone == stop.subZone then
                        local text = LandmarkFact(source, stop.subZone)
                        if text then
                            local line, at
                            if plan then line, at = SourceInPlan(words, plan)
                            else at = SourceBreak(words, source.at, block, paragraph) end
                            if at then return { index = i, at = at, text = text, id = source.id, line = line } end
                        end
                    end
                end
            end
        end
    end
end
