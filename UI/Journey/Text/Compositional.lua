-- SPDX-License-Identifier: GPL-3.0-or-later
-- A bounded, realization-aware microplanner in front of the existing writer.
-- The old writer still owns unsupported scenes, selection, Details and editions.
local _, ns = ...
local M, Text = ns.CompositionalMeaning, ns.UI.JourneyText
local N, E = Text.Narrative, M.English
M.enabled = true

local function CopyList(t)
    local out = {}
    for i, value in ipairs(t or {}) do out[i] = value end
    return out
end

local function Plain(beat, owner)
    return not (N.IsProtected(beat, owner) or beat.outline or beat.events or beat.encounter
        or beat.members or beat.detail or beat.detailsOnly or beat.supportingOnly
        or beat.researchPassage or beat.arrival or beat.extraStory or beat.accumulation
        or beat.closingScene or beat.arrivalHandIn or beat.huntEnding or beat.follow
        or beat.questProgress or beat.questContinuity or beat.itemAction or beat.person
        or beat.key or beat.crossing or beat.partyJoin or beat.sceneEnding
        or beat.backgroundAfter or beat.followsQuestItem or beat.followsTransport)
end
M.PlainBeat = Plain

local function English()
    return ns.Locale and ns.Locale.Is and ns.Locale.Is("enUS")
end

local function NewScope(owner, phase)
    if type(owner) ~= "string" or type(phase) ~= "table" or phase.me and phase.me ~= owner
        or not (M.Finite(phase.from) and M.Finite(phase.to) and phase.from < phase.to) then return end
    return { owner = owner, from = phase.from, to = phase.to,
        knowledgeAt = phase.knowledgeAt or phase.to, generation = ns.wipeGeneration }
end

local function StopFor(facts, journey)
    local a, b = facts[1], facts[#facts]
    local stop = N.RecordedStop(journey, a.location, a.startAt, b.location, b.at)
    if not stop then return end
    for _, fact in ipairs(facts) do
        if fact.location.mapID ~= stop.mapID or fact.location.subZone ~= a.location.subZone
            or fact.startAt < stop.from or fact.at >= stop.to
            or ns.Journey.At(journey, fact.startAt) ~= stop
            or ns.DayStart(fact.at) ~= ns.DayStart(a.startAt) then return end
    end
    return stop
end

local function InsertBest(list, candidate, width)
    -- Future cost depends only on the prefix and last construction form.
    -- Keep one best state per form: this is exact dominance pruning for
    -- the declared objective, not a wider speculative beam.
    local form = candidate.sentences[#candidate.sentences].form
    for i, prior in ipairs(list) do
        if prior.sentences[#prior.sentences].form == form then
            if prior.cost < candidate.cost or prior.cost == candidate.cost and prior.key <= candidate.key then return end
            table.remove(list, i)
            break
        end
    end
    list[#list + 1] = candidate
    table.sort(list, function(a, b)
        if a.cost ~= b.cost then return a.cost < b.cost end
        return a.key < b.key
    end)
    while #list > width do table.remove(list) end
end

-- A small prefix planner considers grammatical alternatives and sentence
-- boundaries jointly. The shipped path keeps one state at each boundary:
-- wider search gave identical prose on the frozen corpus at additional cost.
-- fullSearch keeps one state per last form and is exact for this additive
-- objective (not a proof of literary optimality).
function M.Plan(facts, stop, options)
    options = options or {}
    local unique, why = M.Deduplicate(facts)
    if not unique then return nil, why end
    if options.requireGrouping and #unique < 2 then return nil, "single-assertion" end
    local units
    units, why = M.Aggregate(unique, not options.noAggregation)
    if not units then return nil, why end
    local place = N.Place(unique[1].location)
    if not place then return nil, "missing-place-grammar" end
    local states = { [1] = { { sentences = {}, cost = 0, key = "" } } }
    local considered, maximum = 0, 0
    for i = 1, #units do
        local active = states[i] or {}
        maximum = math.max(maximum, #active)
        for _, state in ipairs(active) do
            local group = {}
            for last = i, math.min(#units, i + M.limits.sentenceClauses - 1) do
                group[#group + 1] = units[last]
                if not options.noFusion or #group == 1 then
                    local candidates = E.Candidates(group, i == 1 and place or nil, M.Licenses(group, stop), options)
                    for _, candidate in ipairs(candidates) do
                        considered = considered + 1
                        if considered > M.limits.candidates then return nil, "candidate-budget" end
                        local sentences = CopyList(state.sentences)
                        -- Candidate units must not alias the growing local group.
                        candidate.units = CopyList(group)
                        sentences[#sentences + 1] = candidate
                        local previous = state.sentences[#state.sentences]
                        local rhythm = previous and previous.form == candidate.form and 2 or 0
                        local nextState = { sentences = sentences, cost = state.cost + candidate.cost + rhythm,
                            key = state.key .. ":" .. last .. "/" .. candidate.form }
                        states[last + 1] = states[last + 1] or {}
                        InsertBest(states[last + 1], nextState, options.fullSearch and not options.greedy and M.limits.beam or 1)
                    end
                end
            end
        end
    end
    local best = states[#units + 1] and states[#units + 1][1]
    if not best then return nil, "unrealizable" end
    best.facts, best.units = unique, units
    best.trace = { assertions = #facts, unique = #unique, units = #units,
        candidates = considered, beamPeak = maximum, plan = best.key,
        search = options.fullSearch and "last-form-dp" or "single-state-prefix" }
    return best
end

local stopFields = { "kind", "from", "to", "mapID", "subZone" }
function M.Realize(plan, stop)
    local words, claims, bytes = {}, {}, 0
    for _, sentence in ipairs(plan.sentences) do
        words[#words + 1] = sentence.text
        local span = { first = bytes + 1, last = bytes + #sentence.text }
        local unit = {}
        for _, phrase in ipairs(sentence.units) do
            for _, fact in ipairs(phrase.facts) do
                local sources = CopyList(fact.sources)
                -- Every sentence is independently repairable and can retain
                -- its orientation when a preceding sentence is removed.
                sources[#sources + 1] = { record = stop, fields = stopFields }
                local arguments = M.Copy(fact.arguments)
                arguments.actor, arguments.map, arguments.subzone = fact.actor, fact.location.mapID, fact.location.subZone
                -- A bounded repair capsule belongs to this published claim, not
                -- to a second history. It is usable only while every surviving
                -- source projection has exactly its certified digest.
                arguments.cmVersion, arguments.cmID = fact.recipient and 2 or 1, fact.id
                arguments.cmRecipientID = fact.recipient and fact.recipient.id or nil
                arguments.cmRecipientLabel = fact.recipient and fact.recipient.label or nil
                arguments.cmVerb, arguments.cmObject, arguments.cmLabel = fact.verb, fact.object.id, fact.object.label
                arguments.cmQuantity, arguments.cmMode = fact.object.quantity, fact.object.mode
                arguments.cmStart, arguments.cmRole = fact.startAt, fact.role
                arguments.cmSalience, arguments.cmAggregate = fact.salience or 0, fact.aggregate
                arguments.cmSalient = fact.salient or nil
                arguments.cmBeat = fact.beat and fact.beat.id or nil
                local claim = N.Claim(fact.predicate, "compositional-" .. sentence.form,
                    fact.at, sentence.text, sources, arguments, unit)
                claim.span = span
                claims[#claims + 1] = claim
            end
        end
        bytes = span.last + 1
    end
    local text = table.concat(words, " ")
    for _, claim in ipairs(claims) do claim.span.text = text end
    return text, claims
end

local function Boundary(left, right, endsAt, startsAt, owner)
    return not (left and right)
        or endsAt <= startsAt and not N.CanJoin(left, right, { left }, owner)
end

local function Replace(run, facts, stop, options)
    local plan, why = M.Plan(facts, stop, options)
    if not plan then return nil, why end
    -- Preserve the most significant existing beat as the scene's lead.
    local lead = run[1]
    for _, beat in ipairs(run) do
        if (beat.interestScore or beat.priority or 0) > (lead.interestScore or lead.priority or 0) then lead = beat end
    end
    local out = M.Copy(lead)
    out.text, out.claims = M.Realize(plan, stop)
    out.members, out.records, out.evidence = CopyList(run), {}, { stop }
    local seen = {}
    for _, beat in ipairs(run) do
        for _, record in ipairs(beat.records or {}) do
            if not seen[record] then out.records[#out.records + 1], seen[record] = record, true end
        end
        for _, record in ipairs(beat.evidence or {}) do
            if not seen[record] then out.evidence[#out.evidence + 1], seen[record] = record, true end
        end
    end
    out.at, out.endAt = run[1].at, plan.facts[#plan.facts].at
    out.order = run[1].order
    -- Existing pair-specific rules cannot safely reinterpret a new shared span.
    out.compose, out.join, out.outline, out.levelMilestone, out.quest = nil, nil, nil, nil, nil
    out.separateFromArrival, out.arrivalAction = true, nil
    out.backgroundGathering, out.recipePlace, out.craftPlace, out.previousWork = nil, nil, nil, nil
    out.routineActivity = true
    for _, beat in ipairs(run) do out.routineActivity = out.routineActivity and not not beat.routineActivity end
    out.compositionalTrace = plan.trace
    return out
end

-- A complete local run is the transactional unit. A conflicting identity or
-- exhausted budget falls back without dropping records or changing the history.
function M.Prepare(beats, owner, journey, phase, options)
    local scope = NewScope(owner, phase)
    local trace = { groups = {}, rejected = {}, input = #beats, transformed = 0 }
    if not scope or not journey then trace.reason = "missing-reading-scope"; return beats, trace end
    if #beats > M.limits.beats then trace.reason = "beat-budget"; return beats, trace end
    local result, i, work = {}, 1, 0
    while i <= #beats do
        if work >= M.limits.preparedAssertions then
            trace.deferred = #beats - i + 1
            for at = i, #beats do result[#result + 1] = beats[at] end
            break
        end
        local beat = beats[i]
        local facts, reason
        if Plain(beat, owner) then facts, reason = M.Project(beat, scope) end
        local stop = facts and StopFor(facts, journey)
        if not facts or not stop then
            result[#result + 1] = beat
            trace.rejected[#trace.rejected + 1] = { index = i, reason = reason or "protected-or-no-stop" }
            i = i + 1
        else
            local run, collected, nextIndex = { beat }, CopyList(facts), i + 1
            while nextIndex <= #beats do
                local nextBeat = beats[nextIndex]
                if not Plain(nextBeat, owner) then break end
                local more = M.Project(nextBeat, scope)
                if not more or #collected + #more > M.limits.assertions
                    or more[1].startAt < collected[#collected].at then break end
                local proposed = CopyList(collected)
                for _, fact in ipairs(more) do proposed[#proposed + 1] = fact end
                if StopFor(proposed, journey) ~= stop
                    or #ns.JournalMemories.EncounterNotes(owner, collected[1].startAt, more[#more].at + 1) > 0 then break end
                run[#run + 1], collected, nextIndex = nextBeat, proposed, nextIndex + 1
            end
            -- Charge attempted work even if grammar or consistency rejects it.
            -- Do not repeatedly search dense passages after the budget is spent.
            if work + #collected > M.limits.preparedAssertions then
                trace.deferred = #beats - i + 1
                for at = i, #beats do result[#result + 1] = beats[at] end
                break
            end
            work = work + #collected
            local replacement, why
            local previous, following = beats[i - 1], beats[nextIndex]
            if options and options.requireGrouping
                and (not Boundary(previous, run[1], previous and (previous.endAt or previous.at), collected[1].startAt, owner)
                    or not Boundary(run[#run], following, collected[#collected].at, following and following.at, owner)) then
                why = "scene-boundary"
            else
                replacement, why = Replace(run, collected, stop, options)
            end
            if replacement then
                result[#result + 1] = replacement
                trace.groups[#trace.groups + 1] = replacement.compositionalTrace
                trace.transformed = trace.transformed + #run
            else
                for _, originalBeat in ipairs(run) do result[#result + 1] = originalBeat end
                trace.rejected[#trace.rejected + 1] = { index = i, reason = why }
            end
            i = nextIndex
        end
    end
    -- This code does not yield. The fence also covers a future provider that
    -- calls code capable of changing the selected book during preparation.
    if scope.generation ~= ns.wipeGeneration then return nil, { reason = "invalidated" } end
    trace.attemptedAssertions = work
    return result, trace
end

-- Called after the narrative has put selected actions and timed context in order.
function M.PrepareForNarrative(beats, owner, journey, phase)
    if not M.enabled or #beats < 2 or not (journey and phase and English()) then return beats end
    local ok, prepared = pcall(M.Prepare, beats, owner, journey, phase, { requireGrouping = true })
    if not ok then
        M.failures = (M.failures or 0) + 1
        return beats
    end
    if not prepared then return end
    -- Road context may be prepended after composition. Let publication bind
    -- the sentence units against the final paragraph.
    for _, beat in ipairs(prepared) do
        if beat.compositionalTrace then
            for _, claim in ipairs(beat.claims) do claim.span = nil end
        end
    end
    return prepared
end

-- Selection has finished before this pass. It may combine adjacent visible
-- facts, but cannot pull a receipt out of Details or change a scene's rank.
-- In particular, a busy date no longer disables local sentence composition.
function M.ComposeSelectedReading(reading, owner, journey, phase)
    if not M.enabled or not English() or not (reading and journey and phase)
        or reading.lineBlocks or reading.lineScenePlans then return false end
    local paragraphs, lines, keys = reading.lineEvidence, reading.lines, reading.keys
    if not (paragraphs and lines and keys) or #paragraphs < 2 or #paragraphs > M.limits.beats
        or #lines ~= #paragraphs or #keys ~= #paragraphs then return false end

    local inputs, positions = {}, {}
    for i, paragraph in ipairs(paragraphs) do
        local group, beat = paragraph.group, paragraph.beat
        local eligible = group and #group == 1 and group[1] == beat and beat
            and Plain(beat, owner) and lines[i] == paragraph.text and paragraph.text == beat.text
            and not (paragraph.opening or paragraph.roadOpening or paragraph.noteAnchor or paragraph.scenePlan
                or reading.lineNotes and reading.lineNotes[i])
        -- Preserve the boundary at every unsupported or already-composed scene.
        -- Do not try to reverse-engineer its meaning from the displayed words.
        local input = eligible and beat or { authored = true, at = paragraph.startAt,
            endAt = paragraph.endAt, order = i }
        if positions[input] then return false end
        inputs[i], positions[input] = input, i
    end
    local ok, prepared, trace = pcall(M.Prepare, inputs, owner, journey, phase, { requireGrouping = true })
    if not ok then
        M.failures = (M.failures or 0) + 1
        return false, "preparation-error"
    end
    if not prepared then return false, trace end

    local fields = { "lines", "keys", "lineStories", "lineGroups", "lineEvidence", "lineNotes" }
    local nextReading, cursor, count, changed = {}, 1, 0, false
    for _, field in ipairs(fields) do nextReading[field] = {} end
    local function Keep(index)
        count = count + 1
        for _, field in ipairs(fields) do
            nextReading[field][count] = reading[field] and reading[field][index]
        end
    end
    for _, beat in ipairs(prepared) do
        local index = positions[beat]
        local members = not index and beat.compositionalTrace and beat.members
        if index then
            if index ~= cursor then return false, "changed-selection" end
            Keep(index)
            cursor = cursor + 1
        elseif members and #members > 0 then
            -- Verify exact ordered coverage before committing any changed arrays.
            for i, member in ipairs(members) do
                if positions[member] ~= cursor + i - 1 then return false, "changed-selection" end
            end
            if #members == 1 then
                Keep(cursor)
            else
                local first, last = paragraphs[cursor], paragraphs[cursor + #members - 1]
                local paragraph = { text = beat.text, beat = beat, group = members, claims = beat.claims,
                    startAt = first.startAt, endAt = last.endAt }
                count, changed = count + 1, true
                nextReading.lines[count], nextReading.keys[count] = beat.text, keys[cursor]
                nextReading.lineStories[count], nextReading.lineGroups[count] = beat, members
                nextReading.lineEvidence[count] = paragraph
            end
            cursor = cursor + #members
        else
            return false, "unrecognised-replacement"
        end
    end
    if cursor ~= #paragraphs + 1 then return false, "changed-selection" end
    if not changed then return false, trace end
    for _, field in ipairs(fields) do reading[field] = nextReading[field] end
    return true, trace
end
