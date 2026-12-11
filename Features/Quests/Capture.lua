-- Acceptance and turn-in are direct signals. The readable own log can
-- support progress and a failed-state transition. Exact combat receipts
-- can attribute some kill progress to the adventurer or their party.
local _, ns = ...
local Journey, Quests = ns.Journey, ns.Quests
local LOG_LIMIT, OBJECTIVE_LIMIT = 128, 8
local REWARD_WINDOW, SUBMISSION_WINDOW = 120, 2
local worldReady, queued = false, nil
local readings = {}
local readyWork = {}
local activeJourney, progressDialog, rewardDialog, offerDialog

local function Read(fn, ...)
    if not fn then return end
    local ok, value = pcall(fn, ...)
    if ok then return ns.Plain(value) end
end

local function Nonnegative(value)
    value = ns.Plain(value)
    if type(value) == "number" and value >= 0 and value < math.huge and value % 1 == 0 then return value end
end

local function QuestID(value)
    local id = Nonnegative(value)
    return id and id > 0 and id or nil
end

local function Title(value)
    value = ns.Plain(value)
    if type(value) == "string" then return ns.Diary.Clean(value, 180) end
end

local function Objective(value)
    local objective = ns.Plain(value)
    if type(objective) ~= "table" then return end
    local kind, label = ns.Plain(objective.type), ns.Plain(objective.text)
    local done = ns.Plain(objective.finished)
    if type(kind) ~= "string" or #kind == 0 or #kind > 40 or type(label) ~= "string"
        or #label == 0 or #label > 256 or type(done) ~= "boolean" then return end
    local have, need = Nonnegative(objective.numFulfilled), Nonnegative(objective.numRequired)
    if (have == nil) ~= (need == nil) or (have and have > need) then return end
    local display = label
    if have and need > 0 then
        if done ~= (have == need) then return end
        -- Only strip a displayed counter agreeing with the structured
        -- values. A changed objective label breaks the comparison.
        label = Quests.ObjectiveKey(label, have, need)
    end
    if label == "" then return end
    return { kind = kind, key = label, have = have, need = need, done = done }, display
end

local function Objectives(questID)
    local Q = C_QuestLog
    local source = Q and Read(Q.GetQuestObjectives, questID)
    if type(source) ~= "table" or #source < 1 or #source > OBJECTIVE_LIMIT then return end
    local snapshot, displays = {}, {}
    for i = 1, #source do
        local objective, display = Objective(source[i])
        snapshot[i], displays[i] = objective or {}, display
    end
    return snapshot, displays
end

local function ReadLog()
    local Q = C_QuestLog
    if not (Q and Q.GetNumQuestLogEntries and Q.GetInfo) then return end
    local count = Nonnegative(Read(Q.GetNumQuestLogEntries))
    if not count or count > LOG_LIMIT then return end
    local entries, complete = {}, true
    for i = 1, count do
        local info = Read(Q.GetInfo, i)
        if type(info) ~= "table" then
            complete = false
        elseif ns.Plain(info.isHeader) ~= true then
            local id = QuestID(info.questID)
            if id then
                entries[#entries + 1] = { id = id, title = Title(info.title) }
            else
                complete = false
            end
        end
    end
    return entries, complete
end

-- Read again when the reader opens or follows a link. A cached cycle or
-- an objective query by ID alone cannot establish active log membership.
function ns.DiaryRecall.ReadPlaceWork(j)
    if not worldReady or j ~= activeJourney or not next(j.questReturnSince or {}) then return end
    local entries, complete = ReadLog()
    if not complete then return end
    local active, seen = {}, {}
    for _, entry in ipairs(entries) do
        local id = entry.id
        if seen[id] then return end
        seen[id] = true
        if entry.title and j.questReturnSince[id] and Read(C_QuestLog.IsFailed, id) == false then
            local objectives = Objectives(id)
            if Quests.Unambiguous(objectives) then active[id] = { title = entry.title, objectives = objectives } end
        end
    end
    if next(active) then
        return function(mapID, from, to) return Quests.ReturnWork(j, active, mapID, from, to) end
    end
end

-- Keep the physical visit identity only for the life of its snapshot.
-- Neither half of a comparison can borrow a position across a zone change.
local visits = setmetatable({}, { __mode = "k" })
local function MarkVisit(snapshot, place)
    if snapshot and place then visits[snapshot] = place.visit end
end

local function Name(id)
    local Q = C_QuestLog
    local title = Q and Title(Read(Q.GetTitleForQuestID, id))
    if title then return title end
    for _, entry in ipairs(ReadLog() or {}) do
        if entry.id == id then return entry.title end
    end
end

local function Observed(record, contributors)
    if record then ns.Fire("SD_QUEST_EPISODE_OBSERVED", record, contributors) end
end

local function ObserveFailure(j, id, now, title)
    local Q = C_QuestLog
    local state = Q and Read(Q.IsFailed, id)
    if state == true then readyWork[id] = nil end
    Observed(Quests.ObserveFailure(j, id, now, title, state))
    return state
end

local function EnsureActive(j)
    if j and j ~= activeJourney then
        Quests.BreakContinuity(j)
        activeJourney, readings, readyWork, progressDialog, rewardDialog, offerDialog = j, {}, {}, nil, nil, nil
    end
    return j
end

local function RewardNPC()
    if Read(UnitExists, "questnpc") ~= true or Read(UnitIsPlayer, "questnpc") ~= false then return end
    local guid = Read(UnitGUID, "questnpc")
    local id = ns.NpcID(guid)
    if id and id > 0 then return guid, id end
end

local function ClearReward()
    progressDialog, rewardDialog = nil, nil
end

local function ReadSelectedBrief(j, id)
    local Q = C_QuestLog
    if not (j and id and Q and id == Read(Q.GetSelectedQuest) and Read(Q.IsOnQuest, id) == true
        and type(GetQuestLogQuestText) == "function") then return end
    local ok, description, summary = pcall(GetQuestLogQuestText)
    if ok then Quests.RememberBrief(j, id, description, summary) end
end

-- The stock reward panel names the questnpc. Target and mouseover can be
-- other creatures, and opening the panel does not finish the quest.
ns.On("QUEST_COMPLETE", function()
    local progress = progressDialog
    ClearReward()
    local j = not ns.dbReadOnly and EnsureActive(Journey.Kept())
    local quest = j and QuestID(Read(GetQuestID))
    local guid, npc = RewardNPC()
    local name = npc and ns.Diary.Clean(Read(UnitName, "questnpc"), 120)
    if not (quest and name) or name == (UNKNOWNOBJECT or "Unknown") or name == UNKNOWN then return end
    local cycle, now = j.openQuests and j.openQuests[quest], ns.Now()
    rewardDialog = { journey = j, quest = quest, cycle = cycle,
        guid = guid, id = npc, name = name, opened = now }
    if progress and progress.journey == j and progress.quest == quest and progress.guid == guid
        and progress.cycle == cycle and now >= progress.opened and now - progress.opened <= REWARD_WINDOW then
        rewardDialog.requirements = progress.requirements
        if #progress.requirements == 1 then
            rewardDialog.item = progress.requirements[1]
        end
    end
end)

ns.On("QUEST_FINISHED", function()
    if offerDialog and offerDialog.submitted then offerDialog.closed = true else offerDialog = nil end
    if rewardDialog and rewardDialog.submitted then
        rewardDialog.closed = true
    else
        ClearReward()
    end
end)
ns.On("QUEST_GREETING", ClearReward)
ns.On("QUEST_DETAIL", function()
    ClearReward()
    offerDialog = nil
    local j, id = EnsureActive(Journey.Kept()), QuestID(Read(GetQuestID))
    if j and id then Quests.RememberBrief(j, id, Read(GetQuestText), Read(GetObjectiveText)) end
    local guid, npc = RewardNPC()
    local name = npc and Title(Read(UnitName, "questnpc"))
    if j and id and name and name ~= UNKNOWN and name ~= UNKNOWNOBJECT then
        offerDialog = { journey = j, quest = id, guid = guid, id = npc, name = name,
            title = Title(Read(GetTitleText)), opened = ns.Now() }
    end
end)
ns.On("QUEST_PROGRESS", function()
    ClearReward()
    local j = not ns.dbReadOnly and EnsureActive(Journey.Kept())
    local quest = j and QuestID(Read(GetQuestID))
    local guid = RewardNPC()
    local count = QuestID(Read(GetNumQuestItems))
    if not (quest and guid and count and count <= OBJECTIVE_LIMIT and type(GetQuestItemInfo) == "function") then return end
    local requirements = {}
    for i = 1, count do
        local ok, name, _, quantity, _, _, id = pcall(GetQuestItemInfo, "required", i)
        if not ok then return end
        name, quantity = ns.Diary.Clean(ns.Plain(name), 120), QuestID(quantity)
        if not (name and name ~= (UNKNOWNOBJECT or "Unknown") and name ~= UNKNOWN and quantity) then return end
        requirements[i] = { name = name, count = quantity, id = QuestID(id) }
    end
    progressDialog = { journey = j, quest = quest, cycle = j.openQuests and j.openQuests[quest],
        guid = guid, opened = ns.Now(), requirements = requirements }
end)
ns.On("GOSSIP_SHOW", ClearReward)
ns.On("ZONE_CHANGED_NEW_AREA", ClearReward)
for _, event in ipairs({ "QUEST_COMPLETE", "QUEST_PROGRESS", "QUEST_GREETING", "GOSSIP_SHOW", "MERCHANT_SHOW",
    "TRAINER_SHOW", "ZONE_CHANGED_NEW_AREA", "PLAYER_LEAVING_WORLD" }) do
    ns.On(event, function() offerDialog = nil end)
end

ns.On("PLAYER_LOGIN", function()
    if type(hooksecurefunc) ~= "function" then return end
    local Q = C_QuestLog
    if Q and type(Q.SetSelectedQuest) == "function" then
        hooksecurefunc(Q, "SetSelectedQuest", function(id)
            if worldReady then ReadSelectedBrief(Journey.Kept(), QuestID(id)) end
        end)
    end
    if type(AcceptQuest) == "function" then
        hooksecurefunc("AcceptQuest", function()
            local dialog = offerDialog
            if dialog and not dialog.closed and dialog.journey == Journey.Kept()
                and dialog.quest == QuestID(Read(GetQuestID)) and dialog.guid == RewardNPC() then
                dialog.submitted = ns.Now()
            end
        end)
    end
    if type(GetQuestReward) ~= "function" then return end
    hooksecurefunc("GetQuestReward", function()
        local dialog = rewardDialog
        if dialog and not dialog.closed and dialog.journey == Journey.Kept()
            and dialog.quest == QuestID(Read(GetQuestID)) and dialog.guid == RewardNPC() then
            dialog.submitted = ns.Now()
        end
    end)
end)

local function TakeOffer(j, quest, now)
    local dialog = offerDialog
    offerDialog = nil
    if not (dialog and dialog.journey == j and dialog.quest == quest) then return end
    local currentQuest, currentNPC = QuestID(Read(GetQuestID)), RewardNPC()
    if (currentQuest and currentQuest ~= quest) or (currentNPC and currentNPC ~= dialog.guid) then return end
    if dialog.submitted and now >= dialog.submitted and now - dialog.submitted <= SUBMISSION_WINDOW then return dialog end
    if not dialog.closed and now >= dialog.opened and now - dialog.opened <= REWARD_WINDOW
        and currentQuest == quest and currentNPC == dialog.guid then return dialog end
end

local function TakeRewardNPC(j, quest, now)
    local dialog = rewardDialog
    ClearReward()
    if not dialog or dialog.journey ~= j or dialog.quest ~= quest
        or dialog.cycle ~= (j.openQuests and j.openQuests[quest]) then return end
    local currentQuest, currentNPC = QuestID(Read(GetQuestID)), RewardNPC()
    if currentQuest and currentQuest ~= quest or currentNPC and currentNPC ~= dialog.guid then return end
    if dialog.submitted and now >= dialog.submitted and now - dialog.submitted <= SUBMISSION_WINDOW then
        return dialog
    end
    if not dialog.closed and now >= dialog.opened and now - dialog.opened <= REWARD_WINDOW
        and currentQuest == quest and currentNPC == dialog.guid then
        dialog.item, dialog.requirements = nil, nil
        return dialog
    end
end

local function Caption(text)
    return (text:gsub(" ", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end

local function MatchMonster(template, display, current, name)
    local ok, words = pcall(ns.Fmt, template, name, current.have, current.need)
    return ok and Caption(words) == Caption(display)
end

local function MatchCombat(j, id, fight, first, detail, snapshot, displays)
    local build = tonumber(GetBuildInfo and select(2, GetBuildInfo()))
    if not build then return end

    local proofs, contributors, template = {}, {}, Quests.MonsterTemplate()
    local function Include(actors)
        for guid, at in pairs(actors) do contributors[guid] = math.max(contributors[guid] or 0, at) end
    end
    local objective = ns.QuestPassages.CombatObjective(id, build)
    for _, change in ipairs(detail.changes) do
        if template and change.kind == "monster" and change.from and change.to and change.to > change.from then
            local index = change.index
            local function Matches(name)
                if not MatchMonster(template, displays[index], snapshot[index], name) then return false end
                for other, objective in ipairs(snapshot) do
                    if other ~= index and objective.kind == "monster" and objective.need and objective.need > 0
                        and MatchMonster(template, displays[other], objective, name) then return false end
                end
                return true
            end
            local own, party, npc, name, actors = ns.CombatStories.QuestKills(fight, first, Matches, change.to - change.from)
            local known = objective and objective.index == index and objective.count == change.need
            if npc and (not known or objective.npc == npc) then
                proofs[change] = { own = own, party = party, npc = npc, name = name, build = build }
                Include(actors)
            end
        end
    end

    local catalogProof
    local change = objective and ns.QuestPassages.CombatChange(detail, objective)
    if change then
        local own, party, _, _, actors = ns.CombatStories.QuestKills(fight, first, objective.npc, change.to - change.from)
        if own then
            catalogProof = { own = own, party = party, npc = objective.npc, build = build }
            Include(actors)
        end
    end
    if not (catalogProof or next(proofs)) then return end
    local encounter = detail.encounter or ns.CombatStories.Reference(fight)
    if not encounter then return end
    detail.encounter, detail.combat = encounter, catalogProof
    for changed, proof in pairs(proofs) do changed.combat = proof end
    Journey.Revise(j, "questObjectiveObservations", detail)
    return not fight.where.instanceID and next(contributors) and contributors or nil
end

local function Scene(where, at)
    local place = where.instanceID and ("instance:" .. where.instanceID) or ns.ZoneOf(where.mapID)
    return place and (ns.DayStart(at) .. ":" .. place)
end

local function QueueRemoval(j, id, now, absent)
    readyWork[id] = nil
    local cycle = Quests.Remove(j, id, now, absent)
    if not cycle then return end
    ns.After(Quests.REMOVAL_WAIT, function()
        if Journey.Kept() == j then Quests.CloseUnknown(j, id, cycle, ns.Now()) end
    end)
end

local function Scan(j, fight)
    EnsureActive(j)
    local now, entries, complete = ns.Now(), ReadLog()
    local present = {}
    local place = ns.JourneyCapture.RecallPlace()
    local where = next(readyWork) and ns.Where()
    local scene = where and Scene(where, now)
    local crossed, reminder = {}, nil
    for id, work in pairs(readyWork) do
        if scene and scene ~= work.scene then
            crossed[id], readyWork[id] = work, nil
        end
    end
    for _, entry in ipairs(entries or {}) do
        if present[entry.id] then complete = false end
        present[entry.id] = true
        local cycle = j.openQuests and j.openQuests[entry.id]
        -- A fresh readable entry cancels a provisional absence. An explicit
        -- removal still closes the old attempt through the lifecycle.
        if cycle and cycle.logAbsent then
            cycle.removedAt, cycle.removedWhere, cycle.logAbsent, cycle.snapshot = nil, nil, nil, nil
        end
        local prior = readings[entry.id]
        local failed = ObserveFailure(j, entry.id, now, entry.title)
        local snapshot, displays = Objectives(entry.id)
        Quests.RememberBrief(j, entry.id, nil, nil, snapshot)
        MarkVisit(snapshot, place)
        local before = cycle and cycle.snapshot
        local sameVisit = place and place.visit and before and visits[before] == place.visit
        local record, detail = Quests.Observe(j, entry.id, now, entry.title, snapshot, sameVisit and place.mapID or nil)
        local work = crossed[entry.id]
        if work and failed ~= true and entry.title == work.source.title and Quests.SameReadyObjectives(work.snapshot, snapshot)
            and (not reminder or work.source.diaryRecordID > reminder.diaryRecordID) then
            reminder = work.source
        end
        if readyWork[entry.id] and not Quests.SameReadyObjectives(readyWork[entry.id].snapshot, snapshot) then
            readyWork[entry.id] = nil
        end
        if (record and record.state == "objectivesMet") or (detail and detail.outcome == "readyAgain") then
            local source = record or detail
            local origin = scene or Scene(ns.Where(), now)
            if source.title and origin and Quests.Unambiguous(snapshot) then
                readyWork[entry.id] = { source = source, snapshot = snapshot, scene = origin }
            end
        end
        local contributors
        if fight and prior and prior.fight == fight and cycle == prior.cycle and (record or detail) then
            -- A late read can corroborate an exact kill receipt. Its ordinary
            -- progress still belongs after the fight in the diary.
            local encounter = not fight.ended and ns.CombatStories.Reference(fight) or nil
            if record then record.encounter = encounter end
            if detail then
                detail.encounter = encounter
                contributors = MatchCombat(j, entry.id, fight, prior.kills, detail, snapshot, displays)
            end
        end
        readings[entry.id] = fight and {
            fight = fight, cycle = j.openQuests and j.openQuests[entry.id], kills = fight.killCount or 0,
        } or nil
        Observed(record, contributors)
    end
    if complete and reminder then Quests.RememberReady(j, reminder, now, where) end
    for id in pairs(readyWork) do
        if not present[id] then readyWork[id] = nil end
    end
    ReadSelectedBrief(j, QuestID(Read(C_QuestLog and C_QuestLog.GetSelectedQuest)))
    for id in pairs(readings) do if not present[id] then readings[id] = nil end end
    Quests.Settle(j, now, present, complete, QueueRemoval)
end

ns.On("SD_QUEST_ACCEPTED", function(_, id)
    local j = EnsureActive(Journey.Kept())
    id = QuestID(id)
    if j and id then
        if (rewardDialog and rewardDialog.quest == id) or (progressDialog and progressDialog.quest == id) then
            ClearReward()
        end
        local snapshot = worldReady and Objectives(id) or nil
        Quests.RememberBrief(j, id, nil, nil, snapshot)
        local now = ns.Now()
        local giver = TakeOffer(j, id, now)
        local title = Name(id) or (giver and giver.title)
        MarkVisit(snapshot, snapshot and ns.JourneyCapture.RecallPlace())
        local accepted = Quests.Accept(j, id, now, title, snapshot, giver)
        if accepted then readyWork[id] = nil end
        Observed(accepted)
        if accepted and worldReady then ObserveFailure(j, id, now, title) end
    end
end)

ns.On("SD_QUEST_TURNED_IN", function(_, id, xpReward, moneyReward, at)
    local j = EnsureActive(Journey.Kept())
    id = QuestID(id)
    if not (j and id) then
        -- The raw numeric ID may be invalid. The event still establishes
        -- anonymous activity on a kept route.
        if j then Journey.Act(j, "questsOut", 1) end
        ClearReward()
        return
    end
    local now = at or ns.Now()
    readyWork[id] = nil
    local npc = TakeRewardNPC(j, id, now)
    local record = Quests.TurnIn(j, id, now, Name(id), Nonnegative(xpReward), Nonnegative(moneyReward), npc)
    if record then ns.Fire("SD_OWN_QUEST_HAND_IN_RECORDED", j, record) end
end)

ns.On("QUEST_REMOVED", function(_, id)
    local j = EnsureActive(Journey.Kept())
    id = QuestID(id)
    if not (j and id) then return end
    local now = ns.Now()
    -- Check before the quest drops out of the next settled log snapshot.
    -- A false value here cannot establish a healthy baseline.
    local Q = C_QuestLog
    if worldReady and Q and Read(Q.IsFailed, id) == true then
        Observed(Quests.ObserveFailure(j, id, now, Name(id), true))
    end
    QueueRemoval(j, id, now)
end)

local function ChangingWorld()
    worldReady, queued = false, nil
    ClearReward()
    readings = {}
end

ns.On("PLAYER_LEAVING_WORLD", function()
    ChangingWorld()
    local j = Journey.Kept()
    if j then Quests.BreakContinuity(j) end
end)
ns.On("PLAYER_ENTERING_WORLD", function(_, initial, reload)
    ChangingWorld()
    if ns.Plain(initial) == true or ns.Plain(reload) == true then
        activeJourney, readyWork = nil, {}
    end
end)

ns.On("ZONE_CHANGED_NEW_AREA", function()
    local j = worldReady and next(readyWork) and Journey.Kept()
    if j then Scan(j) end
end)

ns.On("PLAYER_REGEN_DISABLED", function()
    readings = {}
    local fight = worldReady and ns.CombatStories.Current()
    if fight then Scan(fight.journey, fight) end
end)

ns.On("QUEST_LOG_UPDATE", function()
    if not worldReady then return end
    local j = Journey.Kept()
    if not j or (queued and queued.journey == j) then return end
    local ticket = { journey = j, fight = ns.CombatStories.Current() }
    queued = ticket
    ns.After(0.2, function()
        if queued ~= ticket then return end
        queued = nil
        if Journey.Kept() == j then
            local fight = ticket.fight
            local sameFight = fight and (fight == ns.CombatStories.Current() or ns.CombatStories.RecentlyClosed(fight))
            Scan(j, sameFight and fight or nil)
        end
    end)
end)

ns.On("SD_WORLD_SETTLED", function()
    worldReady = true
    local j = Journey.Kept()
    if j then
        EnsureActive(j)
        Quests.Rebaseline(j)
        Scan(j)
    end
end)

ns.On("SD_SETTING_CHANGED", function(_, key)
    if key ~= "keepRoute" then return end
    ClearReward()
    queued, readings, readyWork = nil, {}, {}
    local j = Journey.Mine()
    if j then Quests.BreakContinuity(j, true) end
    activeJourney = nil
end)
