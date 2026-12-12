-- Own quest episodes, independent of Questie and its loot metadata.
-- An acceptance opens a quest cycle. A removal can precede a turn-in, so
-- it stays pending briefly and otherwise leaves the outcome unknown.
local _, ns = ...
local Journey = ns.Journey
local Quests = { REMOVAL_WAIT = 2 }
ns.Quests = Quests

local MAX_OPEN = 64
local DUPLICATE_WAIT = 3
local HISTORY = "questEpisodes"
local OBSERVATIONS = "questObjectiveObservations"

Journey.RegisterList(HISTORY, { cap = 384, retain = true, rangeKey = "questID", prune = function(j)
    if type(j.openQuests) ~= "table" then j.openQuests = nil end
    for id, cycle in pairs(j.openQuests or {}) do
        if type(id) ~= "number" or type(cycle) ~= "table" or type(cycle.seen) ~= "number" then
            j.openQuests[id] = nil
        end
    end
end })
Journey.RegisterList(OBSERVATIONS, { cap = 384, retain = true, rangeKey = "questID",
    historyCreatures = function(record, offer)
        Quests.EachRecordedKillObjective(record, function(npcID, _, proof) offer(npcID, proof.name) end)
    end,
})
Journey.RegisterList("questBriefs")
Journey.RegisterList("questRetryPending", { prune = function(j)
    if type(j.questRetryPending) ~= "table" then j.questRetryPending = nil end
end })

local function BriefKey(id)
    return (GetLocale and GetLocale() or "enUS") .. ":" .. id
end

-- Reference text belongs to the quest and client language. Keep it once,
-- independently of the dates and objective progress of each attempt.
function Quests.RememberBrief(j, id, description, summary, snapshot)
    if not (j and id) or ns.dbReadOnly then return end
    local briefs, key = j.questBriefs or {}, BriefKey(id)
    local brief = briefs[key] or {}
    description = not brief.description and ns.Diary.Clean(ns.Plain(description), 4096) or nil
    summary = not brief.summary and ns.Diary.Clean(ns.Plain(summary), 2048) or nil
    local objectives
    if not brief.objectives and snapshot and snapshot[1] then
        objectives = {}
        for _, objective in ipairs(snapshot) do
            local text = ns.Diary.Clean(objective.key, 256)
            if not text then objectives = nil; break end
            objectives[#objectives + 1] = { text = text, required = objective.need }
        end
    end
    if not (description or summary or objectives and #objectives > 0) then return end
    brief.description = brief.description or description
    brief.summary = brief.summary or summary
    brief.objectives = brief.objectives or objectives
    briefs[key], j.questBriefs = brief, briefs
    ns.Touch()
    ns.Fire("SD_QUEST_BRIEF_CHANGED", id)
end

function Journey.QuestBrief(j, id)
    if not (j and id) then return end
    local brief = j.questBriefs and j.questBriefs[BriefKey(id)]
    if brief and brief.summary then return brief end
    local dialogue = j.chapterEvidence or {}
    for i = #dialogue, 1, -1 do
        local row = dialogue[i]
        if row.kind == "dialogue" and row.questID == id and type(row.objective) == "string" and row.objective ~= "" then
            return { summary = row.objective, description = brief and brief.description, objectives = brief and brief.objectives }
        end
    end
    return brief
end

local function NewCycle(j, questID, at, title)
    local open = j.openQuests or {}
    j.openQuests = open
    j.questCycleSequence = (j.questCycleSequence or 0) + 1
    local cycle = { id = j.questCycleSequence, seen = at, title = title }
    local n, oldestID, oldest = 0
    for id, pending in pairs(open) do
        if id ~= questID then
            n = n + 1
            if not oldest or pending.seen < oldest.seen or (pending.seen == oldest.seen and id < oldestID) then
                oldestID, oldest = id, pending
            end
        end
    end
    if n >= MAX_OPEN then open[oldestID] = nil end
    open[questID] = cycle
    return cycle
end

local function Open(j, questID)
    return j.openQuests and j.openQuests[questID]
end

function Quests.ObservedQuestStep(owner, record)
    if not ns.JourneyID(record.cycle) or record.me and record.me ~= owner
        or record.custom or record.customOf or record.inserted then return end
    local ref = ns.History.Ref(record, HISTORY)
    return ref and not ns.History.IsErased(owner, ref)
end

local function PrerequisiteHandIn(j, questID, at)
    local owner = ns.ownGUID
    if not owner or j ~= Journey.Mine() or j.test then return end
    local prerequisite = ns.QuestieBridge.QuestPrerequisite(questID)
    if not prerequisite then return end
    local prior
    for _, entry in ipairs(Journey.Range(j, HISTORY, 0, at + 1)) do
        if entry.questID == prerequisite and entry.state == "turnedIn" and entry.t <= at
            and Quests.ObservedQuestStep(owner, entry) then
            if prior then return end
            prior = entry
        end
    end
    return prior
end

local function Record(j, questID, cycle, state, at, where, objective, outcome)
    local record = { questID = questID, cycle = cycle.id, state = state, t = at,
        title = cycle.title, acceptedAt = cycle.acceptedAt, objective = objective, retryCount = cycle.retryCount }
    if state == "accepted" then
        -- Only a hand-in already observed at this acceptance can explain it.
        local prior = PrerequisiteHandIn(j, questID, at)
        if prior then record.prerequisiteQuestID, record.prerequisiteHandIn = prior.questID, prior.diaryRecordID end
        record.giverNPCID, record.giverName = cycle.giverNPCID, cycle.giverName
    end
    if outcome or state == "objectivesMet" then
        local build = GetBuildInfo and select(2, GetBuildInfo())
        record.gameBuild = tonumber(build)
    end
    if outcome then
        record.curated, record.xpReward, record.moneyReward = outcome.curated, outcome.xp, outcome.money
        record.handInInstanceID = (where or ns.Where()).instanceID
        local npc = outcome.npc
        if npc then
            record.handInNpcID, record.handInNpcName = npc.id, npc.name
            record.handInItem = npc.item
            if npc.requirements and ns.AuctionSales then
                record.questPurchases = ns.AuctionSales.MatchQuest(j, questID, cycle, at, npc.requirements)
                if record.questPurchases then record.handInRequirements = npc.requirements end
            end
        end
    end
    Journey.Append(j, HISTORY, record, where)
    -- Keep the landmark where the diary read the objectives or saw the
    -- hand-in. A deferred removal keeps its own earlier spot instead.
    if not where and record.mapID and (state == "objectivesMet" or state == "turnedIn") then
        local subZone = ns.Plain(GetSubZoneText and GetSubZoneText())
        if type(subZone) == "string" and subZone ~= "" then record.subZone = subZone end
    end
    -- An unknown outcome keeps the time the removal was observed, even
    -- when another quest was recorded while the confirmation was pending.
    local history = j[HISTORY]
    local i = #history
    while i > 1 and history[i - 1].t > at do
        history[i] = history[i - 1]
        i = i - 1
    end
    history[i] = record
    return record
end

function Quests.FindStart(j, questID, cycleID, at)
    if type(at) ~= "number" then return end
    local history = Journey.Range(j, HISTORY, at, at + 1)
    for i = #history, 1, -1 do
        local record = history[i]
        if record.questID == questID and record.cycle == cycleID and record.t == at and record.state == "accepted" then
            return ns.Custom.Read(record)
        end
    end
end

function Quests.PreviousHandIn(owner, accepted)
    local id = ns.JourneyID(accepted.prerequisiteHandIn)
    if not id or accepted.state ~= "accepted" or not Quests.ObservedQuestStep(owner, accepted) then return end
    local row = ns.History.Resolve(owner, ("r:%.0f"):format(id))
    local prior = row and row.domain == HISTORY and not row.hidden and row.record
    if prior and prior.state == "turnedIn" and prior.questID == accepted.prerequisiteQuestID
        and prior.questID ~= accepted.questID and Quests.ObservedQuestStep(owner, prior)
        and (prior.t < accepted.t or prior.t == accepted.t and id < accepted.diaryRecordID) then return prior end
end

function Quests.ObjectiveObservation(j, milestone)
    if not (j and (milestone.state == "objectivesMet" or milestone.state == "progress") and milestone.cycle)
        or milestone.custom or milestone.customOf or milestone.inserted then return end
    local observation
    for _, record in ipairs(Journey.Range(j, OBSERVATIONS, milestone.t, milestone.t + 1)) do
        if record.t == milestone.t and record.questID == milestone.questID and record.cycle == milestone.cycle then
            if observation then return end
            observation = record
        end
    end
    return observation
end

function Quests.EachRecordedKillObjective(record, offer)
    local catalog = record.combat and ns.QuestPassages
    local objective = catalog and catalog.CombatObjective(record.questID, record.combat.build)
    local catalogChange = objective and catalog.CombatChange(record, objective)
    for _, change in ipairs(record.changes or {}) do
        local proof = change.combat or (change == catalogChange and record.combat)
        if proof and ns.JourneyID(proof.npc) and ns.JourneyID(change.index) and change.kind == "monster"
            and type(change.from) == "number" and type(change.to) == "number"
            and type(proof.own) == "number" and type(proof.party) == "number" and proof.own >= 0 and proof.party >= 0
            and proof.own % 1 == 0 and proof.party % 1 == 0
            and proof.own + proof.party > 0 and proof.own + proof.party == change.to - change.from then
            offer(proof.npc, change, proof)
        end
    end
end

-- The comparable reading identifies the acquisition even when no hunt is
-- surfaced. It supplies an item and amount independently of its provenance.
function Quests.FinalItem(j, completion)
    local observation = completion.state == "objectivesMet" and Quests.ObjectiveObservation(j, completion)
    local changes = observation and observation.changes
    local change = changes and #changes == 1 and changes[1]
    if change and change.kind == "item" and type(change.key) == "string" and change.key ~= ""
        and change.done == true and change.wasDone == false
        and type(change.need) == "number" and change.need > 0
        and change.to == change.need and change.from == change.to - 1 then
        return change, observation
    end
end

function Quests.ObjectiveKey(label, have, need)
    local counter = have .. "%s*/%s*" .. need
    return (label:gsub("%s*:?%s*" .. counter .. "%s*$", ""):gsub("^%s*" .. counter .. "%s*:?%s*", ""))
end

function Quests.MonsterTemplate()
    local template = ns.Plain(QUEST_MONSTERS_KILLED)
    if type(template) == "string" and template ~= "" then return template end
    local locale = GetLocale and GetLocale() or "enUS"
    if locale == "enUS" or locale == "enGB" then return "%s slain: %d/%d" end
end

-- A dated hunt can share a quest attempt's exact recorded completion.
function Quests.HuntCompletion(j, hunt)
    local completion
    for _, record in ipairs(Journey.Range(j, HISTORY, hunt.t, hunt.t + 1)) do
        if record.t == hunt.t and record.questID == hunt.questID and record.state == "objectivesMet"
            and record.title == hunt.title and record.cycle and not (record.custom or record.customOf or record.inserted) then
            if completion then return end
            completion = record
        end
    end
    return completion
end

-- Describing the item as the last thing needed requires the actual item delta.
function Quests.ItemCompletion(j, hunt)
    local completion = Quests.HuntCompletion(j, hunt)
    local change, observation
    if completion then change, observation = Quests.FinalItem(j, completion) end
    if change and change.key == hunt.item and change.need == hunt.need then
        return completion, observation
    end
end

local function Unlink(j, questID)
    if j.openQuests then j.openQuests[questID] = nil end
end

local function RememberRemoval(j, questID, cycle)
    if cycle.acceptedAt or cycle.progress or cycle.objectivesMet then
        return Record(j, questID, cycle, "unknown", cycle.removedAt, cycle.removedWhere)
    end
end

function Quests.CloseUnknown(j, questID, cycle, now)
    if Open(j, questID) ~= cycle or not cycle.removedAt or now < cycle.removedAt + Quests.REMOVAL_WAIT then return end
    Unlink(j, questID)
    return RememberRemoval(j, questID, cycle)
end

-- Only comparisons at or after this first eligible record can be recalled.
-- An observed break retires the live reminder without changing the old outing.
local function ForgetWork(j, id)
    if j.questReturnSince then j.questReturnSince[id] = nil end
end

function Quests.Accept(j, questID, at, title, snapshot, giver)
    local old = Open(j, questID)
    if old and old.acceptedAt and not (old.removedAt or old.failedAt)
        and at >= old.acceptedAt and at - old.acceptedAt <= DUPLICATE_WAIT then return end
    ForgetWork(j, questID)
    local removedAt = old and old.removedAt
    if removedAt then RememberRemoval(j, questID, old) end

    local cycle = NewCycle(j, questID, at, title)
    local pending = j.questRetryPending and j.questRetryPending[questID]
    if type(pending) == "number" and pending >= 0 then
        -- The failed attempt's objectives can outlast the new acceptance.
        cycle.retryCount, cycle.needsRetryBaseline = pending + 1, true
        j.questRetryPending[questID], snapshot = nil, nil
    end
    cycle.acceptedAt, cycle.snapshot = at, snapshot
    if giver then cycle.giverNPCID, cycle.giverName = giver.id, giver.name end
    if removedAt and at < removedAt + Quests.REMOVAL_WAIT then
        -- A quick reacquisition before the event pair settles leaves a
        -- later turn-in in that window ambiguous between the two cycles.
        cycle.unlinkedUntil = removedAt + Quests.REMOVAL_WAIT
    end
    local record = Record(j, questID, cycle, "accepted", at)
    if snapshot then
        record.objectives = {}
        for i, objective in ipairs(snapshot) do
            record.objectives[i] = { have = objective.have, need = objective.need, done = objective.done }
        end
    end
    return record
end

function Quests.Remove(j, questID, at, absent)
    ForgetWork(j, questID)
    local cycle = Open(j, questID)
    if not cycle then return end
    if cycle.removedAt then
        if not absent then cycle.logAbsent = nil end
        return
    end
    if cycle.failedAt or cycle.needsRetryBaseline then
        Unlink(j, questID)
        return
    end
    cycle.removedAt, cycle.removedWhere = at, Journey.Spot()
    cycle.logAbsent = absent
    return cycle
end

local function SupplyTitle(j, questID, cycle, title)
    if not title or cycle.title then return end
    cycle.title = title
    local start = cycle.acceptedAt and Quests.FindStart(j, questID, cycle.id, cycle.acceptedAt)
    if start and not start.title then
        start.title = title
        Journey.Touch()
    end
end

-- IsFailed is only evidence after a healthy reading of this same attempt.
-- In particular, a stale failed flag can outlast an immediate reacceptance.
function Quests.ObserveFailure(j, questID, at, title, failed)
    local cycle = Open(j, questID)
    if failed == true then ForgetWork(j, questID) end
    if failed == false then
        if not cycle or cycle.failedAt then
            -- A healthy entry after failure without a captured acceptance
            -- starts a baseline and ends the verified retry sequence.
            if j.questRetryPending then j.questRetryPending[questID] = nil end
            cycle = NewCycle(j, questID, at, title)
        end
        if not cycle.removedAt then
            cycle.failureReady, cycle.needsRetryBaseline = true, nil
        end
    elseif failed == true and cycle and cycle.failureReady and not cycle.failedAt then
        SupplyTitle(j, questID, cycle, title)
        cycle.failedAt, cycle.snapshot, cycle.removedAt, cycle.removedWhere = at, nil, nil, nil
        j.questRetryPending = j.questRetryPending or {}
        j.questRetryPending[questID] = cycle.retryCount or 0
        return Record(j, questID, cycle, "failed", at)
    end
end

function Quests.TurnIn(j, questID, at, title, xpReward, moneyReward, npc)
    ForgetWork(j, questID)
    local cycle = Open(j, questID)
    if cycle and (cycle.failedAt or cycle.needsRetryBaseline) then cycle, npc = nil, nil end
    if cycle and cycle.removedAt and at >= cycle.removedAt + Quests.REMOVAL_WAIT then
        Quests.CloseUnknown(j, questID, cycle, at)
        cycle, npc = nil, nil
    end
    if not cycle or not cycle.acceptedAt then
        local history = Journey.Range(j, HISTORY, at - DUPLICATE_WAIT, at + 1)
        for i = #history, 1, -1 do
            local event = history[i]
            if event.questID == questID and event.state == "turnedIn" and at >= event.t
                and event.xpReward == xpReward and event.moneyReward == moneyReward then return end
        end
    end
    if cycle and cycle.unlinkedUntil and at < cycle.unlinkedUntil then cycle, npc = nil, nil end
    if not cycle then cycle = NewCycle(j, questID, at, title) end
    SupplyTitle(j, questID, cycle, title)
    cycle.title = title or cycle.title
    Unlink(j, questID)
    if j.questRetryPending then j.questRetryPending[questID] = nil end
    -- The curated entry owns prose for its special ending; keep the
    -- lifecycle fact so deduplication and saved acceptance stay available.
    local curated
    for i = #(j.finales or {}), 1, -1 do
        local finale = j.finales[i]
        if at - finale.t > 1 then break end
        if finale.questID == questID and at >= finale.t then
            curated = true
            break
        end
    end
    return Record(j, questID, cycle, "turnedIn", at, nil, nil,
        { curated = curated, xp = xpReward, money = moneyReward, npc = npc })
end

local function Compare(before, after)
    if not before or not after or #before ~= #after then return end
    local improved, changes, compatible, wasReady, ready = nil, {}, true, true, true
    local previouslyOpen, open, last = 0, 0
    for i, current in ipairs(after) do
        local prior = before[i]
        if not current.key or prior.kind ~= current.kind or prior.need ~= current.need or prior.key ~= current.key
            or type(prior.done) ~= "boolean" or type(current.done) ~= "boolean" then
            compatible = false
        else
            wasReady, ready = wasReady and prior.done, ready and current.done
            if not prior.done then previouslyOpen = previouslyOpen + 1 end
            if not current.done then open, last = open + 1, current end
            if prior.have ~= current.have or prior.done ~= current.done then
                changes[#changes + 1] = { index = i, key = current.key, kind = current.kind, need = current.need,
                    from = prior.have, to = current.have, wasDone = prior.done, done = current.done }
            end
            if not improved and current.have and prior.have and current.have > prior.have then
                improved = { index = i, from = prior.have, to = current.have, need = current.need }
            end
        end
    end
    local lastObjective = compatible and previouslyOpen > 1 and open == 1 and last or nil
    return compatible and ready and not wasReady, compatible and improved, changes, lastObjective, compatible,
        compatible and wasReady and not ready
end

function Quests.Unambiguous(snapshot)
    for i, current in ipairs(snapshot or {}) do
        if not current.key then return false end
        for k = 1, i - 1 do
            local prior = snapshot[k]
            if prior.kind == current.kind and prior.key == current.key and prior.need == current.need then return false end
        end
    end
    return snapshot ~= nil
end

function Quests.SameReadyObjectives(before, after)
    local _, _, changes, _, compatible = Compare(before, after)
    if not compatible or not Quests.Unambiguous(after) or #changes ~= 0 then return end
    for _, objective in ipairs(after) do
        if not objective.done then return end
    end
    return true
end

function Quests.RememberReady(j, source, at, where)
    return Journey.Append(j, OBSERVATIONS, {
        questID = source.questID, title = source.title, t = at, outcome = "stillReady",
        readySource = ns.History.Ref(source, source.outcome and OBSERVATIONS or HISTORY),
    }, where)
end

local function Partial(change)
    return change.wasDone == false and change.done == false and type(change.from) == "number"
        and type(change.to) == "number" and type(change.need) == "number"
        and change.from >= 0 and change.from < change.to and change.to < change.need
end

function Quests.Observe(j, questID, at, title, snapshot, sameVisit)
    local cycle = Open(j, questID) or NewCycle(j, questID, at, title)
    if cycle.removedAt or cycle.failedAt or cycle.needsRetryBaseline then return end
    local from = cycle.seen
    local ready, improved, changes, lastObjective, compatible, reopened
    if from <= at then
        ready, improved, changes, lastObjective, compatible, reopened = Compare(cycle.snapshot, snapshot)
    end
    if not compatible or cycle.objectivesMet or sameVisit and not Quests.Unambiguous(snapshot) then sameVisit = nil end
    cycle.seen, cycle.snapshot = at, snapshot
    SupplyTitle(j, questID, cycle, title)
    local detail
    if changes and #changes > 0 then
        local remaining = lastObjective and lastObjective.kind == "item" and lastObjective.need and lastObjective.have
            and lastObjective.need - lastObjective.have
        -- The first completion has its own lifecycle milestone. Later reversals
        -- belong to the observation where both whole snapshots were readable.
        local outcome = reopened and "reopened" or ready and cycle.objectivesMet and "readyAgain" or nil
        local landmark = outcome and ns.Plain(GetSubZoneText and GetSubZoneText())
        detail = Journey.Append(j, OBSERVATIONS, { questID = questID, cycle = cycle.id,
            t = at, from = from, changes = changes, settledMap = sameVisit, settledTitle = sameVisit and cycle.title or nil,
            lastObjective = lastObjective and lastObjective.key or nil,
            lastObjectiveCount = remaining and remaining > 0 and remaining or nil,
            outcome = outcome, subZone = type(landmark) == "string" and landmark ~= "" and landmark or nil,
            title = (lastObjective or outcome) and cycle.title or nil })
    end
    if ready then
        ForgetWork(j, questID)
    elseif detail and sameVisit and detail.mapID == sameVisit and from < at then
        for _, change in ipairs(changes) do
            if Partial(change) then
                j.questReturnSince = j.questReturnSince or {}
                j.questReturnSince[questID] = j.questReturnSince[questID] or detail.diaryRecordID
                break
            end
        end
    end
    if ready and not cycle.objectivesMet then
        cycle.objectivesMet = true
        return Record(j, questID, cycle, "objectivesMet", at), detail
    elseif improved and not cycle.progress and not cycle.objectivesMet then
        cycle.progress = true
        return Record(j, questID, cycle, "progress", at, nil, improved), detail
    end
    return nil, detail
end

-- The first readable snapshot after loading establishes a new baseline.
-- A quest could have advanced before or during the unobserved interval.
function Quests.Rebaseline(j)
    for _, cycle in pairs(j.openQuests or {}) do cycle.snapshot = nil end
end

-- No provider cycle key spans a reload, logout or lost world coverage.
-- A recorded removal keeps its own observed time and older cycle.
-- Reopen a captured retry only after a healthy reading of its log entry.
function Quests.BreakContinuity(j, discardRetries)
    local retryCycles = {}
    for id, cycle in pairs(j.openQuests or {}) do
        if cycle.removedAt then
            RememberRemoval(j, id, cycle)
        elseif not discardRetries and (cycle.retryCount or cycle.failedAt) then
            cycle.failureReady, cycle.snapshot, cycle.needsRetryBaseline = nil, nil, true
            retryCycles[id] = cycle
        end
    end
    j.openQuests = next(retryCycles) and retryCycles or nil
    if discardRetries then j.questRetryPending, j.questReturnSince = nil, nil end
end

-- A settled readable log can break continuity if a tracked quest is no
-- longer present. It cannot establish why it left.
function Quests.Settle(j, now, present, complete, removed)
    if complete then
        for id in pairs(j.questReturnSince or {}) do
            if not present[id] then ForgetWork(j, id) end
        end
    end
    for id, cycle in pairs(j.openQuests or {}) do
        if cycle.removedAt then
            Quests.CloseUnknown(j, id, cycle, now)
        elseif present and not present[id] then
            if complete then
                if removed and (cycle.progress or cycle.objectivesMet) then
                    removed(j, id, now, true)
                else
                    Unlink(j, id)
                end
            else cycle.snapshot = nil end
        end
    end
end

-- Find the newest comparable partial increase inside this dated outing.
-- The live attempt may have a different cycle after a reload.
function Quests.ReturnWork(j, active, mapID, from, to)
    local observations = Journey.Range(j, OBSERVATIONS, from, to)
    for i = #observations, 1, -1 do
        local row = observations[i]
        local live = active[row.questID]
        if live and row.settledTitle == live.title and row.settledMap == mapID and row.mapID == mapID and not (row.custom or row.inserted)
            and row.diaryRecordID and row.diaryRecordID >= j.questReturnSince[row.questID]
            and type(row.from) == "number" and from <= row.from and row.from < row.t then
            for _, change in ipairs(row.changes or {}) do
                local objective = live.objectives[change.index]
                if Partial(change) and objective and objective.kind == change.kind and objective.key == change.key
                    and objective.need == change.need and objective.done == false and objective.have >= change.to then
                    return { at = row.t, source = row.diaryRecordID, index = change.index, title = row.settledTitle,
                        label = change.key, thenHave = change.to, nowHave = objective.have, need = change.need }
                end
            end
        end
    end
end

function ns.DiaryRecall.ReadPlaceWorkSource(j, work)
    for _, row in ipairs(Journey.Range(j, OBSERVATIONS, work.at, work.at + 1)) do
        if row.diaryRecordID == work.source and not (row.custom or row.inserted) and row.settledTitle then
            for _, change in ipairs(row.changes or {}) do
                if change.index == work.index and Partial(change) then return row.settledTitle, change end
            end
        end
    end
end

local function SameCycle(a, b)
    return a.questID ~= nil and a.questID == b.questID and a.cycle ~= nil and a.cycle == b.cycle
end

local function SameObjective(a, b)
    return a.index == b.index and a.key == b.key and a.kind == b.kind and a.need == b.need
end

local function KillProgress(change)
    return change.kind == "monster" and type(change.key) == "string" and type(change.from) == "number"
        and type(change.to) == "number" and type(change.need) == "number"
        and change.from >= 0 and change.from < change.to and change.to <= change.need
end

local function UnfinishedKill(before, after)
    for _, change in ipairs(after.changes or {}) do
        if KillProgress(change) and change.to < change.need then
            for _, earlier in ipairs(before.changes or {}) do
                if KillProgress(earlier) and SameObjective(change, earlier) and earlier.to == change.from then
                    return change
                end
            end
        end
    end
end

-- The retained comparison must straddle the death, start at the end of
-- the observed in-fight advance and still fall short at both ends. The
-- kill count bounds the claim without placing either new kill at the death.
-- Item counters can fall and do not support this inference.
function Quests.UnfinishedAtDeath(j, death, through, quest)
    if not death or not death.id or not death.encounterID or not ns.Custom.Read(death) then return end
    for _, card in ipairs(Journey.Range(j, "deaths", death.t, death.t + 1)) do
        if card.deathID == death.id and not ns.Custom.Read(card) then return end
    end
    local proof
    for _, after in ipairs(Journey.Range(j, OBSERVATIONS, death.t + 1, through)) do
        if type(after.from) == "number" and after.from < death.t and (not quest or SameCycle(after, quest))
            and ns.Custom.Read(after) then
            for _, lead in ipairs(Journey.Range(j, HISTORY, after.from, after.from + 1)) do
                if lead.state == "progress" and lead.encounter == death.encounterID and lead.title
                    and SameCycle(lead, after) and not lead.custom then
                    for _, before in ipairs(Journey.Range(j, OBSERVATIONS, lead.t, lead.t + 1)) do
                        if before.encounter == death.encounterID and type(before.from) == "number" and before.from < before.t
                            and SameCycle(before, lead) and ns.Custom.Read(before) then
                            local objective = UnfinishedKill(before, after)
                            if objective then
                                if proof then return end
                                proof = { lead = lead, before = before, after = after, death = death, objective = objective }
                            end
                        end
                    end
                end
            end
        end
    end
    return proof
end

function Quests.ResumedAfterDeath(j, owner, finished)
    if not (finished and finished.state == "objectivesMet" and type(finished.acceptedAt) == "number") then return end
    local sitting = ns.Sittings.At(j, finished.t)
    if not sitting then return end
    local deaths
    for _, work in ipairs(Journey.Range(j, OBSERVATIONS, finished.t, finished.t + 1)) do
        if SameCycle(work, finished) and type(work.from) == "number" and work.from >= sitting.from and work.from < work.t
            and ns.Custom.Read(work) then
            deaths = deaths or Journey.DeathHistory(owner, finished.acceptedAt, work.t)
            for i = #deaths, 1, -1 do
                local death = deaths[i]
                local earlierSitting = death.t < sitting.from
                -- A completed comparison must start after the observed recovery. A delayed
                -- update spanning the death or another death before it arrives is ambiguous.
                local recovered = not earlierSitting and i == #deaths and death.mode == "world"
                    and type(death.mapID) == "number" and type(death.aliveAt) == "number"
                    and death.t < death.aliveAt and death.aliveAt < work.from
                local proof = (earlierSitting or recovered) and Quests.UnfinishedAtDeath(j, death, work.from, finished)
                if proof then
                    for _, change in ipairs(work.changes or {}) do
                        if KillProgress(change) and SameObjective(change, proof.objective) and change.done then
                            proof.work, proof.finished, proof.recovered = work, finished, recovered or nil
                            return proof
                        end
                    end
                end
            end
        end
    end
end

ns.JourneyRecap.RegisterMoment("quest", { order = 51, list = HISTORY, readingOnly = true,
    contextOnly = function(rec) return not rec.title end,
    chapterEvidence = function(rec, journey)
        local state = rec.state
        if state ~= "accepted" and state ~= "progress" and state ~= "objectivesMet" and state ~= "turnedIn" then return end
        local event = ns.WorldMoments.FishingChapter(rec, journey)
        return event or { kind = "quest", id = rec.questID, cycle = rec.cycle, topic = rec.title, accepted = state == "accepted",
            progress = state == "progress" or state == "objectivesMet",
            minorProgress = state == "progress", handIn = state == "turnedIn" }
    end,
    excerpt = function(rec) if rec.state == "turnedIn" then return "quest", rec.title end end,
    searchTerms = function(rec, add)
        add(rec.title)
        add(rec.handInNpcName)
        local eventName = ns.WorldMoments.EventNames[rec.worldEvent]
        if eventName then add(eventName) end
    end })

local function ReadableObjective(record)
    return record.title and (record.lastObjective or record.outcome == "reopened" or record.outcome == "readyAgain"
        or record.outcome == "stillReady")
end

ns.JourneyRecap.RegisterMoment("lastQuestObjective", { order = 51.5, list = OBSERVATIONS, readingOnly = true,
    contextOnly = function(record) return not ReadableObjective(record) end,
    gather = function(journey, from, to, entry)
        for _, observation in ipairs(Journey.Range(journey, OBSERVATIONS, from, to)) do
            if ReadableObjective(observation) then
                local record = ns.Custom.Read(observation)
                if record then entry[OBSERVATIONS][#entry[OBSERVATIONS] + 1] = record end
            end
        end
    end })
