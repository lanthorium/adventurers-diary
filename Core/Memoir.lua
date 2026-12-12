-- Select a finite character history directly from retained developments.
-- Candidates arrive in history order and carry the source of their wording.
local _, ns = ...
local Memoir = {}
ns.Memoir = Memoir

local function Subject(row, kind)
    for _, subject in ipairs(row.subjects or {}) do
        if subject.kind == kind then return subject end
    end
end

local function Quest(row)
    local q = Subject(row, "quest")
    if q and q.cycle then return ns.History.SubjectKey(q) end
end

local function Place(row)
    local place = Subject(row, "place")
    return place and (ns.ZoneOf(place.id) or place.id)
end

function Memoir.Admit(row)
    local domain, kind = row.domain, row.kind
    if domain == "questEpisodes" then return Quest(row) ~= nil end
    if domain == "interactions" then return kind == "trade" or kind == "given" end
    if domain == "workmanship" then return kind == "craft" or kind == "learn" or kind == "fish" end
    if domain == "gathering" then return row.record.outcome == "gathered" and Subject(row, "profession") ~= nil end
    return domain == "levels" or domain == "visits" or domain == "matches" or domain == "tames"
        or domain == "skillTraining" or domain == "skillCaps" or domain == "upgrades"
        or domain == "ownRares" or domain == "campfires" or domain == "reputationChanges"
end

local function VisitContrast(row)
    local outcomes = {}
    for _, pull in ipairs(row.record.pulls or {}) do
        local outcome, id = ns.Instances.PullOutcome(pull), pull.id
        if id and (outcome == "failure" or outcome == "success") then
            if outcomes[id] and outcomes[id] ~= outcome then return true end
            outcomes[id] = outcome
        end
    end
end

local function Boundaries(candidates)
    local boundaries, undertakings, pets, recipes = {}, {}, {}, {}
    local region, arrival, arrivedDay, activityDays, sinceBoundary
    for i, candidate in ipairs(candidates) do
        local row, day = candidate.row, ns.DayStart(candidate.row.at)
        local q, map = Quest(row), Place(row)
        if q then
            undertakings[q] = undertakings[q] or day
            if row.record.state == "turnedIn" and day > undertakings[q]
                and candidates[i + 1] and candidates[i + 2]
                and Quest(candidates[i + 1].row) ~= q and Quest(candidates[i + 2].row) ~= q then
                boundaries[i + 1] = true
            end
        end
        if map then
            if not region then region = map end
            if map == region then
                arrival, arrivedDay, activityDays = nil, nil, nil
            elseif not arrival or Place(candidates[arrival].row) ~= map then
                arrival, arrivedDay, activityDays = i, day, 1
            elseif day ~= arrivedDay then
                activityDays = activityDays + 1
                if activityDays >= 2 then
                    boundaries[arrival], region = true, map
                    arrival, arrivedDay, activityDays = nil, nil, nil
                end
            end
        end
        local companion = row.domain == "tames" and Subject(row, "companion")
        if companion and not pets[companion.id] then
            if next(pets) then boundaries[i] = true end
            pets[companion.id] = true
        end
        local recipe = row.domain == "workmanship" and Subject(row, "recipe")
        if recipe and row.kind == "learn" then recipes[recipe.id] = i end
        if recipe and row.kind == "craft" and recipes[recipe.id] then
            boundaries[recipes[recipe.id]], recipes[recipe.id] = true, nil
        end
        if row.domain == "visits" and VisitContrast(row) and candidates[i + 2] then boundaries[i + 1] = true end
    end

    local kept = {}
    for i = 2, #candidates do
        if boundaries[i] then
            local at = candidates[i].row.at
            if at > candidates[i - 1].row.at and (not sinceBoundary or at > sinceBoundary + 7 * ns.DAY) then
                kept[i], sinceBoundary = true, at
            end
        end
    end
    return kept
end

local function RepeatKey(row)
    local quest = Quest(row)
    if quest then return quest .. ":" .. row.record.state end
    if row.domain == "visits" or row.domain == "matches" or row.domain == "upgrades"
        or row.domain == "tames" or row.domain == "levels" or row.domain == "ownRares" then return end
    if row.domain == "interactions" and row.kind == "given" then return end
    local skill = Subject(row, "profession")
    local item = Subject(row, "item")
    local person = Subject(row, "person")
    if row.domain == "gathering" and skill then return row.domain .. ":" .. skill.id end
    if row.domain == "workmanship" then
        if row.kind == "fish" then return "workmanship:fishing" end
        if row.record.itemGUID and (row.record.wear or row.record.tradeId and row.record.recipient) then return end
        local recipe = Subject(row, "recipe")
        if item or recipe then return row.domain .. ":" .. (item or recipe).id .. ":" .. (row.kind or "") end
    end
    if skill then return row.domain .. ":" .. skill.id .. ":" .. (row.record.rank or row.record.limit or row.kind or "") end
    if item then return row.domain .. ":" .. item.id .. ":" .. (row.kind or "") end
    if person then return row.domain .. ":" .. person.id end
    if row.domain == "campfires" then return row.domain .. ":" .. (Place(row) or "") end
end

-- A later, larger recorded batch can show a change of scale. Keep only the
-- largest such batch per product within a chapter, in its original order.
local function CraftPractice(candidates, cuts)
    local batches, learned, firsts, larger = {}, {}, {}, {}
    for i, candidate in ipairs(candidates) do
        if cuts[i] then batches = {} end
        local row = candidate.row
        local recipe = row.domain == "workmanship" and row.record.recipeID
        if row.kind == "learn" and recipe then learned[recipe] = true end
        if row.domain == "workmanship" and row.kind == "craft" then
            local key = RepeatKey(row)
            if key then
                local quantity = ns.JourneyID(row.record.quantity)
                local ordinary = not (row.record.itemGUID or recipe and learned[recipe])
                local batch = batches[key]
                if not batch then
                    batch = { day = ns.DayStart(row.at), initialQuantity = quantity, quantity = quantity }
                    batches[key] = batch
                    if ordinary and quantity == 1 then firsts[i] = batch end
                elseif batch.quantity and quantity and quantity > batch.quantity and ns.DayStart(row.at) > batch.day then
                    if batch.index then larger[batch.index] = nil end
                    batch.quantity, batch.index, larger[i] = quantity, i, { batch = batch, ordinary = ordinary }
                end
            end
        end
    end
    return firsts, larger
end

local function WorkshopStop(owner, through, row)
    if row.owner ~= owner then return end
    local record = row.record
    local stop = ns.Journey.At(ns.Journey.For(owner), row.at)
    local endedAt = type(record.endedAt) == "number" and math.max(row.at, record.endedAt) or row.at
    if stop and stop.kind == "stop" and not stop.open and stop.to < through
        and record.mapID and record.mapID == stop.mapID
        and (not record.subZone or not stop.subZone or record.subZone == stop.subZone)
        and endedAt < stop.to then return stop, endedAt end
end

local function WorkshopContinuations(owner, through, candidates, cuts, notes, firsts, larger)
    local continuations, previousStop, noteIndex = {}, nil, 1
    for i, candidate in ipairs(candidates) do
        local row, growth = candidate.row, larger[i]
        local stop, endedAt
        if firsts[i] or growth and growth.ordinary then stop, endedAt = WorkshopStop(owner, through, row) end
        if stop and stop == previousStop and not cuts[i] then
            while notes[noteIndex] and notes[noteIndex].at < candidates[i - 1].row.at do noteIndex = noteIndex + 1 end
            continuations[i] = not notes[noteIndex] or notes[noteIndex].at > endedAt
        end
        previousStop = stop
    end
    return continuations
end

-- Tell one ordinary first and one instance of a common increase per workshop
-- run. Where possible the first and later batch come from the same product.
local function WorkshopRepresentatives(firsts, larger, continues, count)
    local previousGrowth
    for i = 1, count do
        local growth = larger[i]
        if growth and previousGrowth and continues[i]
            and growth.batch.initialQuantity == previousGrowth.batch.initialQuantity
            and growth.batch.quantity == previousGrowth.batch.quantity then larger[i] = nil end
        previousGrowth = growth
    end
    local first, omitted = nil, {}
    for i = 1, count do
        if firsts[i] then
            if not (continues[i] and firsts[i - 1]) then
                first = i
            elseif firsts[i].index and larger[firsts[i].index]
                and not (firsts[first].index and larger[firsts[first].index]) then
                omitted[first], first = true, i
            else
                omitted[i] = true
            end
        end
    end
    return omitted
end

function Memoir.Chapters(owner, through, candidates, notes)
    local cuts = Boundaries(candidates)
    local firsts, larger = CraftPractice(candidates, cuts)
    local continues = WorkshopContinuations(owner, through, candidates, cuts, notes, firsts, larger)
    local omitted = WorkshopRepresentatives(firsts, larger, continues, #candidates)
    local chapters, chapter, seen = {}, nil, nil
    for i, candidate in ipairs(candidates) do
        if not chapter or cuts[i] then
            chapter, seen = { from = candidate.row.at, blocks = {}, chapter = true }, {}
            chapters[#chapters + 1] = chapter
        end
        local key = RepeatKey(candidate.row)
        if not omitted[i] and (not key or not seen[key] or larger[i]) then
            chapter.blocks[#chapter.blocks + 1] = candidate.block
        end
        if key then seen[key] = true end
        chapter.to = candidate.row.at + 1
    end
    return chapters
end
