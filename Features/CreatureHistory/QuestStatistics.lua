-- The hunt supplies the item objective and corroborated creature counts.
-- Combat objectives supply a different kind of evidence: credited changes
-- in this quest attempt's objective, with personal and party kills separate.
local _, ns = ...
local History, Journey = ns.CreatureHistory, ns.Journey

local cache

local function Collect(owner, journey, checkpoint)
    local byCreature, groups, titles, complete = {}, {}, {}, true
    local function Add(id, name, row)
        local creature = byCreature[id]
        if not creature then
            creature = { name = name, quests = {} }
            byCreature[id] = creature
        elseif not creature.name and name then
            creature.name = name
        end
        creature.quests[#creature.quests + 1] = row
    end

    local function Hunt(record)
        if type(record.title) ~= "string" or record.title == "" then return end
        ns.Hunts.EachRecordedCreature(record, function(id, kills, name)
            Add(id, name, { kind = "hunt", title = record.title, t = record.t, questID = record.questID,
                item = record.item, need = record.need, kills = kills, done = true, partial = record.partial,
                key = ns.History.Ref(record, "hunts"), diaryRecordID = record.diaryRecordID,
                hunt = id == record.npcID and record or nil })
        end)
    end

    local function AttemptKey(record)
        if ns.JourneyID(record.cycle) then return ("%d:%d"):format(record.questID, record.cycle) end
    end

    local function Title(record)
        local key = AttemptKey(record)
        local prior = key and titles[key]
        if key and type(record.title) == "string" and record.title ~= "" and (not prior or record.t > prior.t
            or (record.t == prior.t and (record.diaryRecordID or 0) > (prior.diaryRecordID or 0))) then
            titles[key] = record
        end
    end

    local function Objective(record)
        local attempt = AttemptKey(record)
        if not attempt then return end
        local prior = titles[attempt]
        local title = type(record.title) == "string" and record.title ~= "" and record.title or (prior and prior.title)
        ns.Quests.EachRecordedKillObjective(record, function(id, change, proof)
            local key = ("%d:%s:%d"):format(id, attempt, change.index)
            local row = groups[key]
            if not row then
                row = { kind = "objective", title = title, t = record.t, questID = record.questID,
                    key = key, objective = change.key, need = change.need, kills = 0, personalKills = 0, partyKills = 0 }
                groups[key] = row
                Add(id, proof.name, row)
            end
            row.title = row.title or title
            if record.t > row.t or (record.t == row.t and (record.diaryRecordID or 0) >= (row.diaryRecordID or 0)) then
                row.t, row.done, row.diaryRecordID = record.t, change.done, record.diaryRecordID
            end
            row.personalKills, row.partyKills = row.personalKills + proof.own, row.partyKills + proof.party
            row.kills = row.personalKills + row.partyKills
        end)
    end

    local function Read(record, offer)
        if type(record.t) == "number" and ns.JourneyID(record.questID) and (not record.me or record.me == owner)
            and not (record.hidden or record.custom or record.customOf or record.inserted) then
            offer(record)
        end
    end
    local function Domain(domain, offer)
        local skip = {}
        for _, record in ipairs(Journey.List(journey, domain)) do
            if checkpoint then checkpoint() end
            local ref = ns.History.Ref(record, domain)
            if not ref or not ns.History.IsErased(owner, ref) then Read(record, offer) end
            if ref then skip[ref] = true end
        end
        local archived, available = ns.History.RetainedDomain(owner, domain, { skip = skip, checkpoint = checkpoint })
        for _, row in ipairs(archived) do
            if checkpoint then checkpoint() end
            Read(row.record, offer)
        end
        complete = complete and available
    end
    Domain("hunts", Hunt)
    Domain("questEpisodes", Title)
    Domain("questObjectiveObservations", Objective)
    for _, creature in pairs(byCreature) do
        if checkpoint then checkpoint() end
        table.sort(creature.quests, function(a, b)
            if a.t ~= b.t then return a.t > b.t end
            if a.diaryRecordID ~= b.diaryRecordID then return (a.diaryRecordID or 0) > (b.diaryRecordID or 0) end
            return (a.objective or a.item or a.title or "") < (b.objective or b.item or b.title or "")
        end)
    end
    return byCreature, complete
end

function History.QuestStatistics(owner, checkpoint)
    local book, journey = ns.history, Journey.For(owner)
    local revision = ns.HistoryRevisions.CreatureStatisticsRevision(owner)
    if cache and cache.book == book and cache.journey == journey and cache.owner == owner
        and cache.revision == revision then return cache.rows, true end
    local rows, complete = Collect(owner, journey, checkpoint)
    if complete and ns.history == book and Journey.For(owner) == journey
        and ns.HistoryRevisions.CreatureStatisticsRevision(owner) == revision then
        cache = { book = book, journey = journey, owner = owner, revision = revision, rows = rows }
    end
    return rows, complete
end
