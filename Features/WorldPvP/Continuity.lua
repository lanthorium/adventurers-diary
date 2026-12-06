local _, ns = ...
local WorldPvP, Journey = ns.WorldPvP, ns.Journey
local MUTUAL_LIMIT = 2

local function Visible(record)
    return not record.hidden and not (type(record.custom) == "table" and record.custom.hidden)
        and ns.History.Ref(record) ~= nil
end

local function Time(value)
    return type(value) == "number" and value >= 0 and value < math.huge
end

local function Receipts(journey, person, before, killID, deathID)
    local rows = {}
    for _, row in ipairs(ns.Interactions.For(person) or {}) do
        local id = ns.JourneyID(row.fightMarkID)
        local context = row.context or {}
        if id and (not killID or id == killID or id == deathID)
            and (row.type == "pvp_kill" or row.type == "pvp_death")
            and Time(row.time) and (not before or row.time < before) and Journey.For(row.me) == journey then
            if rows[id] ~= nil or context.probable or context.by then
                rows[id] = false
            else
                rows[id] = row
            end
        end
    end
    return rows
end

local function Receipt(rows, mark, person)
    local expected = mark.outcome == "won" and "pvp_kill" or mark.outcome == "lost" and "pvp_death"
    local row = rows[mark.diaryRecordID]
    if row and mark.kind == "fight" and row.type == expected and row.time == mark.t and Visible(mark)
        and (not mark.guid or mark.guid == person) then return row end
end

-- A callback names an earlier completed exchange with this exact character.
-- Legacy outcomes with no captured window qualify only across a date boundary.
function WorldPvP.PriorEncounter(journey, person, at, before)
    person = ns.SafeGUID(person)
    if not journey or not person or not Time(at) then return end
    local day = ns.DayStart(at)
    local cutoff = Time(before) and before <= at and before or day
    local best, tied
    local function Offer(kind, record, row)
        if not best or record.t > best.record.t then
            best, tied = { kind = kind, record = record, row = row }, false
        elseif record.t == best.record.t and record ~= best.record then
            tied = true
        end
    end

    for _, record in ipairs(Journey.List(journey, WorldPvP.contacts)) do
        local started, ended = record.combatStartedAt, record.combatEndedAt
        if record.guid == person and Time(record.t) and Time(started) and Time(ended)
            and started <= record.t and record.t <= ended and ended < cutoff and Visible(record)
            and (record.incomingInterrupt or record.outgoingInterrupt
                or Time(record.damageTaken) and record.damageTaken > 0
                or Time(record.damageDealt) and record.damageDealt > 0) then
            Offer("contact", record)
        end
    end

    local receipts = Receipts(journey, person, math.min(day, cutoff))
    if next(receipts) then
        for _, mark in ipairs(journey.marks or {}) do
            local row = Receipt(receipts, mark, person)
            if row then Offer(row.type == "pvp_kill" and "kill" or "death", mark, row) end
        end
    end
    if not tied then return best end
end

-- A common captured combat window is necessary but it can last through
-- several skirmishes. Require both exact personal receipts close together.
function WorldPvP.MutualOutcome(journey, first, second, person)
    person = ns.SafeGUID(person)
    if not journey or not person or type(first) ~= "table" or type(second) ~= "table" then return end
    local kill, death = first, second
    if kill.outcome == "lost" then kill, death = death, kill end
    local id = ns.JourneyID(kill.encounterID)
    local killID, deathID = ns.JourneyID(kill.diaryRecordID), ns.JourneyID(death.diaryRecordID)
    if not id or not killID or not deathID or killID == deathID or id ~= death.encounterID
        or kill.outcome ~= "won" or death.outcome ~= "lost" or not Time(kill.t) or not Time(death.t)
        or math.abs(kill.t - death.t) > MUTUAL_LIMIT then return end
    local rows = Receipts(journey, person, nil, killID, deathID)
    local killRow, deathRow = Receipt(rows, kill, person), Receipt(rows, death, person)
    if not (killRow and deathRow) then return end
    local order = kill.t < death.t and "kill-first" or death.t < kill.t and "death-first" or nil
    return { kill = kill, death = death, killRow = killRow, deathRow = deathRow,
        opponent = person, encounterID = id, order = order }
end

function WorldPvP.MutualPairs(entry, journey)
    local groups, order = {}, {}
    local index
    for _, mark in ipairs(entry.fights or {}) do
        local id = ns.JourneyID(mark.encounterID)
        if id and not index then index = Journey.FightIndex() end
        local guid = id and Journey.FightWho(mark, index)
        if guid then
            local key = id .. ":" .. guid
            local group = groups[key]
            if not group then
                group = { guid = guid, marks = {} }
                groups[key] = group
                order[#order + 1] = group
            end
            group.marks[#group.marks + 1] = mark
        end
    end
    local pairs, single = {}, {}
    for _, group in ipairs(order) do
        local marks = group.marks
        local pair = #marks == 2 and WorldPvP.MutualOutcome(journey, marks[1], marks[2], group.guid)
        if pair then
            pairs[#pairs + 1] = pair
        else
            local rows = Receipts(journey, group.guid)
            for _, mark in ipairs(marks) do
                if Receipt(rows, mark, group.guid) then single[#single + 1] = { mark = mark, guid = group.guid } end
            end
        end
    end
    return pairs, single
end
