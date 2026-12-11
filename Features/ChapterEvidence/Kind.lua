-- Small observations that add a reason, role or named place to a story.
-- Each record retains only the already readable identity and event evidence.
local _, ns = ...
local Journey = ns.Journey
local Evidence = {}
ns.ChapterEvidence = Evidence

local LIST = "chapterEvidence"

local function QuestReport(rec)
    return rec.kind == "partyQuestHandIn" or rec.kind == "partyQuestObjectives"
end

local function QuestCompany(rec)
    return rec.kind == "partyQuestWork" or rec.kind == "partyQuest" and rec.step
end

local function RetireSource(rec)
    local named = QuestReport(rec) or rec.kind == "questRegroup" or QuestCompany(rec) or rec.directContact == "in"
    local owner = named and ns.SafeGUID(rec.me)
    local id = ns.JourneyID(rec.diaryRecordID)
    if owner and id then
        local ref = ("r:%.0f"):format(id)
        ns.PublishedBook.InvalidateSource(owner, ref, true)
    end
end

local function Drop(j, discard)
    local list = j[LIST]
    if type(list) ~= "table" then return end
    local kept = 0
    for _, rec in ipairs(list) do
        if type(rec) == "table" and not discard(rec) then
            kept = kept + 1
            list[kept] = rec
        end
    end
    local count = #list
    for i = kept + 1, count do list[i] = nil end
    return kept < count
end

local function Prune(j, now)
    local cutoff = ns.Cutoff(now)
    return Drop(j, function(rec)
        if rec.guid and not ns.Diary.IsDiary(rec.guid) and (type(rec.t) ~= "number" or rec.t < cutoff) then
            RetireSource(rec)
            return true
        end
    end)
end

Journey.RegisterList(LIST, {
    cap = 384,
    -- Keep a saved companion's joint hand-in evidence with their other
    -- long-term history. Incidental observations stay in the shared cap.
    keepPastCap = function(rec)
        return ns.SafeGUID(rec.me) and ns.Diary.IsDiary(rec.guid)
            and ((rec.kind == "invite" and rec.directContact == "in")
                or (QuestReport(rec) and rec.joint and rec.nearby))
    end,
    onTrim = RetireSource,
    prune = Prune,
    forget = function(j, guid)
        Drop(j, function(rec)
            if not (rec.guid and (guid == nil or guid == rec.guid)) then return end
            if QuestReport(rec) or rec.kind == "questRegroup" or QuestCompany(rec) then RetireSource(rec) end
            return true
        end)
    end,
})

ns.On("SD_SETTING_CHANGED", function(_, key)
    if key ~= "bufferDays" then return end
    local changed, now = nil, ns.Now()
    for _, journey in pairs(ns.history.journey) do changed = Prune(journey, now) or changed end
    if changed then Journey.Touch() end
end)

function Evidence.List(j)
    return Journey.List(j, LIST)
end

function Evidence.MatchesQuestObjective(owner, report, step)
    return step.state == "objectivesMet" and step.title and step.cycle and step.mapID
        and not (step.custom or step.customOf or step.inserted)
        and report.kind == "partyQuestObjectives" and report.me == owner and report.nearby and report.joint
        and report.questID == step.questID and report.cycle == step.cycle
        and report.t == step.t and report.mapID == step.mapID
end

-- A report can outlive the own-character receipt to which capture attached it.
-- Recheck the exact match before using the report in a new reading.
function Journey.PartyQuestObjectiveFor(j, owner, report, checkpoint)
    local ref = ns.History.Ref(report, LIST)
    if not ref or report.hidden or report.custom or ns.History.IsErased(owner, ref) then return end
    local match
    local seen = checkpoint and {}
    for _, step in ipairs(Journey.Range(j, "questEpisodes", report.t, report.t + 1)) do
        if checkpoint then
            checkpoint()
            local ref = ns.History.Ref(step, "questEpisodes")
            if ref then seen[ref] = true end
        end
        if Evidence.MatchesQuestObjective(owner, report, step) and ns.Quests.ObservedQuestStep(owner, step) then
            if match then return end
            match = step
        end
    end
    if checkpoint and not match then
        local steps, complete = ns.History.RetainedSubject(owner,
            { kind = "quest", id = report.questID, cycle = report.cycle },
            { domains = { questEpisodes = true }, from = report.t, to = report.t + 1, skip = seen, checkpoint = checkpoint })
        for _, item in ipairs(steps) do
            if Evidence.MatchesQuestObjective(owner, report, item.record) then
                if match then return nil, complete end
                match = item.record
            end
        end
        return match, complete
    end
    return match
end

-- Holding the quest beside a recorded objective update shows that both
-- characters were on it. It does not establish who did the work.
function Journey.PartyQuestHeldAt(fact, step, owner)
    return (not fact.me or fact.me == owner) and fact.kind == "partyQuest" and fact.state == "held"
        and fact.nearby and fact.questID == step.questID and fact.cycle == step.cycle
        and fact.t == step.t and fact.mapID == step.mapID
        and (not fact.step or fact.step == step.diaryRecordID)
end

function Evidence.QuestWorkStep(j, owner, fact)
    local ref = ns.History.Ref(fact, LIST)
    if not ref or fact.hidden or fact.custom or ns.History.IsErased(owner, ref) then return end
    local matched
    for _, step in ipairs(Journey.Range(j, "questEpisodes", fact.t, fact.t + 1)) do
        local helped = fact.kind == "partyQuestWork" and fact.state == "helped" and fact.me == owner
            and fact.step and fact.step == step.diaryRecordID and fact.questID == step.questID
            and fact.cycle == step.cycle and fact.mapID == step.mapID
            and type(fact.actionAt) == "number" and fact.actionAt <= step.t
        if helped or Journey.PartyQuestHeldAt(fact, step, owner) then
            -- A legacy sample taken in the same second as acceptance
            -- could have been read before any work happened.
            if not (step.state == "progress" or step.state == "objectivesMet") or matched then return end
            if ns.Quests.ObservedQuestStep(owner, step) then matched = step end
        end
    end
    return matched
end

local function ObservedJoin(row)
    local context = row.context
    return row.type == "group_join" and context and context.observed and context.party
        and not context.raid and ns.JourneyID(row.diaryRecordID)
end

function Evidence.QuestPartyJoin(owner, fact)
    local rows = ns.Interactions.For(fact.guid) or {}
    local at = fact.actionAt or fact.t
    for i = #rows, 1, -1 do
        local row = rows[i]
        if row.me == owner and row.time <= at and (row.type == "group_join" or row.type == "group_leave") then
            if ObservedJoin(row) and not ns.History.IsErased(owner, ns.History.Ref(row, "interactions")) then return row end
            return
        end
    end
end

-- Use the actual party changes rather than treating a lapse in nearby
-- observations or a second quest as a departure.
function Evidence.QuestPartyReunion(j, owner, fact, current)
    if Evidence.QuestWorkStep(j, owner, fact) ~= current then return end
    local rows = ns.Interactions.For(fact.guid) or {}
    local joined, left, earlierJoin
    local activityAt = fact.actionAt or fact.t
    for i = #rows, 1, -1 do
        local row = rows[i]
        if row.me == owner and row.time <= activityAt and (row.type == "group_join" or row.type == "group_leave") then
            local ref = ns.History.Ref(row, "interactions")
            if not ref or ns.History.IsErased(owner, ref) then return end
            if not joined then
                if not ObservedJoin(row) then return end
                joined = row
            elseif not left then
                local context = row.context
                if row.type ~= "group_leave" or row.time >= joined.time or not (context and context.observed
                    and type(context.partyRemaining) == "number" and ns.JourneyID(row.diaryRecordID)) then return end
                left = row
            else
                if row.time >= left.time or not ObservedJoin(row) then return end
                earlierJoin = row
                break
            end
        end
    end
    if not earlierJoin then return end
    local evidence = Journey.Range(j, LIST, earlierJoin.time, left.time)
    for i = #evidence, 1, -1 do
        local earlier = evidence[i]
        if earlier.guid == fact.guid and (earlier.actionAt or earlier.t) >= earlierJoin.time then
            local step = Evidence.QuestWorkStep(j, owner, earlier)
            if step then
                return { earlierJoin = earlierJoin, left = left, joined = joined, company = earlier, step = step }
            end
        end
    end
end

ns.On("SD_CLEAR_PARTY_QUESTS", function()
    if ns.dbReadOnly then return end
    local journey = Journey.Mine()
    if not journey then return end
    if Drop(journey, function(rec)
        if not QuestReport(rec) or rec.me ~= ns.ownGUID then return end
        RetireSource(rec)
        return true
    end) then Journey.Touch() end
end)

-- The chapter planner uses this read-only route accessor. Capture owns
-- the write side, and the normal route stores own pruning and erasure.
Journey.ChapterEvidence = Evidence.List

function Evidence.Append(j, rec, where)
    local list = Evidence.List(j)
    for i = #list, 1, -1 do
        local last = list[i]
        if rec.t - last.t > 15 then break end
        if last.kind == rec.kind and last.guid == rec.guid and last.questID == rec.questID
            and last.state == rec.state and last.cycle == rec.cycle and last.npcID == rec.npcID and last.step == rec.step
            and last.directContact == rec.directContact
            and last.giver == rec.giver and last.zone == where.zone and last.subZone == where.subZone
            and last.friend == rec.friend and last.nearby == rec.nearby then return end
    end
    rec.zone, rec.subZone = where.zone, where.subZone
    return Journey.Append(j, LIST, rec, where)
end

ns.JourneyRecap.RegisterMoment("chapter-evidence", {
    order = 52, list = LIST, readingOnly = true,
    contextOnly = function(rec) return rec.kind ~= "dialogue" or not rec.title end,
    searchTerms = function(rec, add) add(rec.title); add(rec.giver) end,
})
