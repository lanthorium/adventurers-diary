-- The hunt supplies the item objective and corroborated creature counts.
-- Combat objectives supply a different kind of evidence: credited changes
-- in this quest attempt's objective, with personal and party kills separate.
local _, ns = ...
local History, Journey = ns.CreatureHistory, ns.Journey
local L, Fmt = ns.L, ns.Fmt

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

-- A hunt starts with none of the item. Date its first and last pickups only
-- when completed personal loot windows account for the whole collection.
function History.CollectionInsights(owner, quests, encounters, complete, checkpoint)
    local result, rows, items = { sections = {} }, {}, {}
    if not complete then return result end
    for _, quest in ipairs(quests) do
        local hunt = quest.hunt
        if hunt and type(hunt.collectionStart) == "number" and ns.JourneyID(hunt.itemID) then items[hunt.itemID] = true end
    end
    if not next(items) then return result end
    local seen, checks, journey = {}, {}, Journey.For(owner)
    for _, row in ipairs(encounters) do
        if checkpoint then checkpoint() end
        if row.source and not seen[row.source] and type(row.personalLootAt) == "number"
            and type(row.personalLootSample) == "table" then
            seen[row.source] = true
            local sample = {}
            for _, receipt in ipairs(row.personalLootSample) do
                if checkpoint then checkpoint() end
                local id = type(receipt.link) == "string" and tonumber(receipt.link:match("|Hitem:(%d+)"))
                if items[id] and type(receipt.count) == "number" and receipt.count > 0 then
                    local item = sample[id] or { count = 0, link = receipt.link }
                    item.count = item.count + receipt.count
                    sample[id] = item
                end
            end
            local check = History.TimedLootCheck(journey, row, sample)
            if check then checks[#checks + 1] = check end
        end
    end
    table.sort(checks, function(a, b) return a.at < b.at end)
    local Format, Text = ns.UI.Format, ns.UI.JourneyText
    for _, quest in ipairs(quests) do
        local hunt = quest.hunt
        if hunt and hunt.collectionStart and items[hunt.itemID] then
            local total, first, last, lastCount, link = 0
            local covered = {}
            for _, check in ipairs(checks) do
                if checkpoint then checkpoint() end
                if check.at > hunt.collectionStart and check.at <= hunt.t then
                    covered[#covered + 1] = check
                    local pickup = check.items[hunt.itemID]
                    if pickup then
                        total = total + pickup.count
                        first = first or check
                        lastCount = last == check.at and lastCount + pickup.count or pickup.count
                        last, link = check.at, pickup.link
                    end
                end
            end
            local name = link and History.LootName(link)
            if name and total == hunt.need then
                local title = Text.Written(quest.title)
                local detail = {}
                if first.at < last then
                    detail[1] = Fmt(L["First %1$s %2$s\nLast %1$s %3$s"], name, Format.At(first.at), Format.At(last))
                    local seconds = last - first.at
                    local elapsed = seconds < 60 and L["Under a minute"] or Text.RunDuration(seconds)
                    detail[#detail + 1] = Fmt(L["%s from first to last pickup"], elapsed)
                else
                    detail[1] = Fmt(L["Collection completed %s"], Format.At(last))
                end
                local opening = covered[1] == first and (not covered[2] or covered[2].at ~= first.at)
                    and first.items[hunt.itemID]
                if opening and opening.count >= 2 then
                    detail[#detail + 1] = Fmt(L["First recorded solo check yielded %d"], opening.count)
                end
                -- Once the requirement was met, later checks belong outside this collection.
                for i = #covered, 1, -1 do
                    if covered[i].at <= last then break end
                    covered[i] = nil
                end
                local _, dry = History.LootRuns(covered, hunt.itemID, checkpoint)
                if dry >= 2 then
                    detail[#detail + 1] = Fmt(L["%1$d solo checks without %2$s in one stretch"], dry, name)
                end
                rows[#rows + 1] = { key = quest.key or tostring(#rows + 1), title = title, detail = table.concat(detail, "\n") }
                if not result.line and lastCount == 1 and Format.DaysBack(first.at, last) == 1 then
                    result.line = Fmt(L["I found my first %1$s for “%2$s” on one of these, and the last the next day."],
                        name, title)
                elseif not result.line and opening and opening.count >= 2 then
                    result.line = Fmt(L["My first recorded loot for “%1$s” held %2$d %3$s."], title, opening.count,
                        Text.ItemWord(opening.count, name))
                elseif not result.line and dry >= 5 then
                    result.line = Fmt(L["I checked %1$d of these in one stretch without finding %2$s for “%3$s”."], dry, name, title)
                end
            end
        end
    end
    if #rows > 0 then result.sections[1] = { key = "quest-pickups", title = L["Quest pickups"], rows = rows } end
    return result
end
