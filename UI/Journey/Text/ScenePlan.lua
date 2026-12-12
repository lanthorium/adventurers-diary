-- Choose complete dated scenes from the paragraphs the passage composer prepared.
-- Return placement and callback decisions separately from the rendered words.
local _, ns = ...
local Text, Interest = ns.UI.JourneyText, ns.StoryInterest
local Narrative = Text.Narrative
local Protected, Zone = Narrative.IsProtected, Narrative.Zone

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
        and (scene.rank >= Interest.main or scene.paragraph.meaningfulCombat)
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

-- Density is the number of independent paragraphs left after joining their
-- evidence. Even a crowded date full of worthwhile scenes needs a budget.
local DENSE_DATE, FOREGROUND_SCENES = 8, 6

function Text.FitsDatedSceneBudget(count)
    return count <= DENSE_DATE
end

-- A selected outcome must not lose the specific earlier observation needed
-- to understand it. These edges change placement, never invent a connection.
local function ExperienceRequirements(scenes, endings)
    local required, byParagraph, deaths = {}, {}, {}
    local function Need(scene, context)
        if scene == context then return end
        local list = required[scene]
        if not list then list = {}; required[scene] = list end
        for _, existing in ipairs(list) do if existing == context then return end end
        list[#list + 1] = context
    end
    local function BoundDeath(claim)
        local id = claim.arguments and ns.JourneyID(claim.arguments.death)
        if not id then return end
        local ref = ns.History.Ref({ id = id }, "deathHistory")
        for _, source in ipairs(claim.sources or {}) do
            local hasID, hasTime
            for _, field in ipairs(source.fields or {}) do
                hasID, hasTime = hasID or field == "id", hasTime or field == "t"
            end
            if hasID and hasTime then
                local record = source.record and Narrative.Source(source.record)
                if (source.ref or ns.History.Ref(record, "deathHistory")) == ref then return ref end
            end
        end
    end
    for _, scene in ipairs(scenes) do
        byParagraph[scene.paragraph] = scene
        for _, claim in ipairs(scene.paragraph.claims or {}) do
            local fatal = claim.predicate == "death.died" or claim.predicate == "death.killed"
                or claim.predicate == "death.environment"
            local ref = fatal and BoundDeath(claim)
            if ref then
                local previous = deaths[ref]
                if previous and previous.scene ~= scene then
                    deaths[ref] = false -- ambiguous placement is not a new account
                elseif previous == nil then
                    deaths[ref] = { scene = scene, at = claim.at }
                end
            end
        end
    end
    -- Keep every exactly bound collection/hand-in pair available as a unit,
    -- not only the one preferred quest thread chosen for an interlude.
    for _, ending in ipairs(endings) do
        local first, last = byParagraph[ending.pickup], byParagraph[ending.handIn]
        if first and last then Need(first, last); Need(last, first) end
    end
    for _, scene in ipairs(scenes) do
        for _, claim in ipairs(scene.paragraph.claims or {}) do
            local resumed = claim.predicate == "quest.finished-after-recovery"
                or claim.predicate == "quest.resumed-after-death"
            local death = resumed and deaths[BoundDeath(claim)]
            if death and death.scene.order < scene.order and type(death.at) == "number"
                and type(claim.at) == "number" and death.at < claim.at then
                Need(scene, death.scene)
            end
        end
    end
    return required
end

local function RequiredBundle(scene, required, orientation, displaced)
    local list, seen, cost, index = { scene }, { [scene] = true }, 0, 1
    local function Add(other)
        if other and not seen[other] then list[#list + 1], seen[other] = other, true end
    end
    while index <= #list do
        local member = list[index]
        if displaced[member.paragraph] and displaced[member.paragraph] ~= "dated-budget" then return end
        if not (member.protected or member == orientation or member.kept) then cost = cost + 1 end
        local quest = member.questPlan
        if quest then Add(member == quest.pickup and quest.handIn or quest.pickup) end
        for _, other in ipairs(required[member] or {}) do Add(other) end
        index = index + 1
    end
    return list, cost
end

local function SelectForeground(scenes, orientation, endings, displaced)
    local ranked = {}
    for _, scene in ipairs(scenes) do
        if not displaced[scene.paragraph] then ranked[#ranked + 1] = scene end
    end
    if Text.FitsDatedSceneBudget(#ranked) then return end

    table.sort(ranked, function(a, b)
        if a.rank ~= b.rank then return a.rank > b.rank end
        return a.order < b.order
    end)
    local selected, company = orientation and not orientation.protected and 1 or 0, orientation ~= nil
    local required = ExperienceRequirements(scenes, endings)
    local function Keep(bundle)
        for _, member in ipairs(bundle) do
            member.kept = true
            member.requiredContext = #bundle > 1 or member.requiredContext
            if displaced[member.paragraph] == "dated-budget" then displaced[member.paragraph] = nil end
        end
    end
    -- Reader-kept scenes and notes retain their verified context even when
    -- it needs room outside the soft automatic scene budget.
    for _, scene in ipairs(ranked) do
        if scene.protected then
            local bundle, cost = RequiredBundle(scene, required, orientation, displaced)
            if bundle then Keep(bundle); selected = selected + cost end
        end
    end
    for _, scene in ipairs(ranked) do
        local paragraph = scene.paragraph
        local roster = scene.companyOpening or paragraph.beat.key == "company"
        local quest = scene.questPlan
        if not (scene.protected or scene == orientation or scene.kept) then
            local bundle, cost = RequiredBundle(scene, required, orientation, displaced)
            if bundle and selected + cost <= FOREGROUND_SCENES and (scene.rank >= Interest.main or selected < 2)
                and not (roster and company) then
                selected, company = selected + cost, company or roster
                Keep(bundle)
            else
                displaced[paragraph] = "dated-budget"
            end
        end
        local side = quest and quest.interlude
        if side and not (side.protected or side.kept or displaced[side.paragraph])
            and (quest.pickup.protected or quest.pickup.kept) and (quest.handIn.protected or quest.handIn.kept) then
            local bundle, cost = RequiredBundle(side, required, orientation, displaced)
            if bundle and selected + cost <= FOREGROUND_SCENES then
                Keep(bundle)
                selected = selected + cost
            end
        end
    end
end

-- A visible hand-in can make its recorded share worth keeping at the
-- earlier point in the same dated reading, even on a crowded day.
local function KeepQuestShares(scenes, displaced)
    local shares = {}
    for _, scene in ipairs(scenes) do
        if not displaced[scene.paragraph] then
            for _, beat in ipairs(scene.paragraph.group) do
                local quest = beat.quest
                local share = quest and quest.share
                if share and share.t < beat.at then shares[Narrative.Source(share)] = true end
            end
        end
    end
    if not next(shares) then return end
    for _, scene in ipairs(scenes) do
        if displaced[scene.paragraph] == "dated-budget" then
            for _, beat in ipairs(scene.paragraph.group) do
                if beat.questShare and shares[Narrative.Source(beat.questShare)] then
                    displaced[scene.paragraph] = nil
                    break
                end
            end
        end
    end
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
                resumed[paragraph] = true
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

local function SamePeople(first, second)
    for guid in pairs(first) do if not second[guid] then return false end end
    for guid in pairs(second) do if not first[guid] then return false end end
    return true
end

local function RepeatedPartyHunt(previous, paragraph, owner, sittings, stayedInZone)
    local first, second = previous.partyHunt, paragraph.partyHunt
    if not first or previous.endAt >= paragraph.startAt
        or first.npc ~= second.npc or first.foe ~= second.foe
        or not first.mapID or Zone(first.mapID) ~= Zone(second.mapID)
        or not SamePeople(first.company, second.company) or not SamePeople(first.fighters, second.fighters) then return end
    for _, sitting in ipairs(sittings) do
        if sitting.to >= previous.endAt and sitting.from <= paragraph.startAt
            and (sitting.from > previous.endAt or sitting.to < paragraph.startAt) then return end
    end
    return stayedInZone({ t = previous.endAt, mapID = first.mapID, transport = true }, paragraph.startAt)
        and #ns.JournalMemories.EncounterNotes(owner, previous.endAt, paragraph.startAt + 1) == 0
end

-- Only compare neighbours in the selected reading. Each fight has already
-- supplied its own timed, attributed kills to Details.
local function PlaceRecurringPartyHunts(scenes, displaced, owner, sittings, stayedInZone)
    local previous
    for _, scene in ipairs(scenes) do
        local paragraph = scene.paragraph
        if not displaced[paragraph] then
            if previous and paragraph.partyHunt and not (scene.protected or scene.requiredContext or paragraph.roadOpening)
                and RepeatedPartyHunt(previous, paragraph, owner, sittings, stayedInZone) then
                displaced[paragraph] = "recurring-party-hunt"
            else
                previous = paragraph
            end
        end
    end
end

-- A routine follow can carry a quiet outing. After a discovery or delivery,
-- the timed observations suffice when the follow is the final visible beat.
local function PlaceClosingFollow(scenes, displaced, sittings)
    local ending, last
    for i = #scenes, 1, -1 do
        local scene = scenes[i]
        if not displaced[scene.paragraph] then
            if last then ending = scene.paragraph; break end
            last = scene
        end
    end
    if not ending or last.protected or last.requiredContext then return end
    local paragraph = last.paragraph
    if paragraph.opening or paragraph.roadOpening or ending.endAt >= paragraph.startAt then return end
    for _, beat in ipairs(paragraph.group) do
        local claim = beat.claims and #beat.claims == 1 and beat.claims[1]
        if not (beat.individualDetail and claim and claim.predicate == "social.travelled-together"
            and claim.arguments and claim.arguments.activity == "follow") then return end
    end
    local outcome
    for _, claim in ipairs(ending.claims or {}) do
        if claim.predicate == "travel.discovered" or claim.predicate == "quest.turned-in" then
            outcome = true
            break
        end
    end
    if not outcome then return end
    for _, sitting in ipairs(sittings) do
        if sitting.from <= ending.startAt and paragraph.endAt <= sitting.to then
            displaced[paragraph] = "closing-follow"
            return
        end
    end
end

-- If the visible hunt already tells the objective completion, bind the
-- verified hand-in to it. An intervening scene keeps both paragraphs distinct.
local function PlanHuntEndings(phases, readings, displaced)
    local foregroundHunts, objectiveParagraphs, endings, previous = {}, {}, {}, nil
    for _, phase in ipairs(phases) do
        for _, paragraph in ipairs(readings[phase].lineEvidence) do
            local beat = paragraph.beat
            if #paragraph.group == 1 and not paragraph.noteAnchor
                and not (beat.manuallyChosen or beat.authored or paragraph.meaningfulCombat) and beat.objectiveCompletion then
                objectiveParagraphs[beat.objectiveCompletion] = paragraph
            end
            if not displaced[paragraph] then
                for _, member in ipairs(paragraph.group) do
                    if member.huntCompletion then foregroundHunts[member.id] = paragraph end
                end
            end
        end
    end
    for _, phase in ipairs(phases) do
        for _, paragraph in ipairs(readings[phase].lineEvidence) do
            local beat = paragraph.beat
            local hunt = beat.huntEnding
            local opening = hunt and foregroundHunts[hunt.id]
            if opening and #paragraph.group == 1 and not paragraph.opening then
                local objective = objectiveParagraphs[hunt.huntCompletion]
                if objective then displaced[objective] = true end
                local adjacent = previous == opening or objective and previous == objective
                local join = adjacent and opening.endAt < beat.at
                endings[paragraph] = { hunt = hunt, opening = join and opening or nil }
                if join then displaced[opening] = "joined-hunt" end
                displaced[paragraph] = nil
            end
            if not displaced[paragraph] then previous = paragraph end
        end
    end
    return endings
end

-- Outline a date in reading order, across route passage boundaries.
-- A line's evidence and its authored annotation travel with the line.
function Text.PlanDatedScenes(phases, readings, owner, sittings, stayedInZone, continuesPlace, checkpoint)
    local dates, displaced, quiet, resumed = {}, {}, {}, {}
    local dateIndex = { sittings = sittings }
    for _, phase in ipairs(phases) do
        local reading = readings[phase]
        for _, paragraph in ipairs(reading and reading.lineEvidence or {}) do
            if checkpoint then checkpoint() end
            local date = ns.JourneyDays.DateOf(dateIndex, paragraph.startAt)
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
                    local _, authored = Interest.Score(beat)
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
        local covered, hasLoot, hasQuest = {}, false, false
        for _, scene in ipairs(scenes) do
            hasLoot = hasLoot or scene.routineLoot and not scene.protected
            hasQuest = hasQuest or scene.questDevelopment
        end
        local orientation, hunt, closing
        for _, scene in ipairs(scenes) do
            scene.rank = ForegroundRank(scene.paragraph)
            -- Apply the preference before a busy date limits its scenes.
            if hasLoot and hasQuest then
                if scene.routineLoot then scene.rank = 30
                elseif scene.questDevelopment then scene.rank = math.max(Interest.main, scene.rank) end
            end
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
        SelectForeground(scenes, orientation, endings, displaced)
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
            if not (scene.protected or scene.requiredContext) and (hasScene and scene.incidental or resolved and paragraph.routineCombat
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
            if not (scene.protected or scene.requiredContext or displaced[paragraph] or paragraph.opening) then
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
        KeepQuestShares(scenes, displaced)
        PlaceRecurringPartyHunts(scenes, displaced, owner, sittings, stayedInZone)
        ResumeAfterInterludes(scenes, displaced, resumed, owner)
        PlaceClosingFollow(scenes, displaced, sittings)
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
    local huntEndings = PlanHuntEndings(phases, readings, displaced)
    return { displaced = displaced, quiet = quiet, resumed = resumed, huntEndings = huntEndings }
end
