-- Personal records use the same owner-bound creature encounters as the
-- history page. A PARTY_KILL corpse counts once even if two receipts remain.
local _, ns = ...
local History, Format = ns.CreatureHistory, ns.UI.Format
local L, Fmt, Plural = ns.L, ns.Fmt, ns.Plural

local function Defeated(row, owner)
    if row.kind == "kill" and row.partyKill == true and row.me == owner
        and not (row.hidden or row.custom or row.customOf or row.inserted) then
        return ns.NpcID(row.source)
    end
end

local function At(row) return row.defeatedAt or row.time end

local rankCache

local function RecordedRanks(owner, checkpoint)
    local book = ns.history
    local revision = ns.HistoryRevisions.MemoryRevision(owner)
    local archive = ns.History.InvalidationRevision()
    if rankCache and rankCache.book == book and rankCache.owner == owner
        and rankCache.revision == revision and rankCache.archive == archive then
        return rankCache.counts, rankCache.kinds
    end

    local seen, counts, skip, kinds = {}, {}, {}, 0
    local function Count(row)
        local id = Defeated(row, owner)
        if not (id and row.personal == true) or seen[row.source] then return end
        if not counts[id] then kinds = kinds + 1 end
        counts[id], seen[row.source] = (counts[id] or 0) + 1, true
    end
    for _, profile in pairs(book.creatureHistory.profiles) do
        if checkpoint then checkpoint() end
        for _, row in ipairs(profile.encounters) do
            if checkpoint then checkpoint() end
            if Defeated(row, owner) and row.personal == true then
                local ref = ns.History.Ref(row, "creatures")
                if not ref or not ns.History.IsErased(owner, ref) then Count(row) end
                if ref then skip[ref] = true end
            end
        end
    end
    local retained, complete = ns.History.RetainedDomain(owner, "creatures", { skip = skip, checkpoint = checkpoint })
    if not complete or book ~= ns.history or revision ~= ns.HistoryRevisions.MemoryRevision(owner)
        or archive ~= ns.History.InvalidationRevision() then return end
    for _, row in ipairs(retained) do
        if checkpoint then checkpoint() end
        Count(row.record)
    end
    if book ~= ns.history or revision ~= ns.HistoryRevisions.MemoryRevision(owner)
        or archive ~= ns.History.InvalidationRevision() then return end
    rankCache = { book = book, owner = owner, revision = revision, archive = archive, counts = counts, kinds = kinds }
    return counts, kinds
end

local function Rank(owner, id, own, checkpoint)
    if type(id) ~= "number" or own == 0 then return end
    local counts, kinds = RecordedRanks(owner, checkpoint)
    if not counts or kinds < 2 or counts[id] ~= own then return end
    local rank, tied = 1, false
    for other, count in pairs(counts) do
        if checkpoint then checkpoint() end
        if count > own then rank = rank + 1 end
        if count == own and other ~= id then tied = true end
    end
    return rank, kinds, tied
end

local function Counts(own, party)
    local personal = Plural(own, L["%d personal defeat|%d personal defeats##plural"])
    local shared = Plural(party, L["%d party defeat|%d party defeats##plural"])
    if own == 0 then return shared end
    if party == 0 then return personal end
    return Fmt(L["%1$s, %2$s"], personal, shared)
end

local function Duration(seconds)
    if seconds < 60 then return Plural(seconds, L["%d second|%d seconds##plural"]) end
    return ns.UI.JourneyText.RunDuration(seconds)
end

local function Health(pct)
    if pct < 0.1 then return L["less than 0.1%"] end
    local value = Format.Decimal(pct, pct % 1 == 0 and 0 or 1)
    return Fmt(L["%s%%"], value)
end

local function Comeback(wins, deaths, latest, checkpoint)
    if not latest then return end
    local setback
    for _, death in ipairs(deaths) do
        if checkpoint then checkpoint() end
        if death.time < latest and (not setback or death.time > setback.time) then setback = death end
    end
    if not setback then return end
    local victory, conflictingLevels
    for _, win in pairs(wins) do
        if checkpoint then checkpoint() end
        local at = At(win)
        if win.personal and at > setback.time then
            if not victory or at < At(victory) then
                victory, conflictingLevels = win, false
            elseif at == At(victory) and win.playerLevel ~= victory.playerLevel then
                conflictingLevels = true
            end
        end
    end
    if not conflictingLevels then return setback, victory end
end

function History.CombatInsights(owner, id, encounters, checkpoint)
    local wins, deaths, zoneByKey, zones = {}, {}, {}, {}
    local speedCount, quickest, lowest, first, latest = 0
    for _, row in ipairs(encounters) do
        if checkpoint then checkpoint() end
        if not (row.hidden or row.custom or row.customOf or row.inserted) and row.me == owner then
            local npc = Defeated(row, owner)
            if npc and (type(id) ~= "number" or id == npc) and type(At(row)) == "number" then
                local previous = wins[row.source]
                if not previous or row.personal and not previous.personal
                    or row.personal == previous.personal and At(row) < At(previous) then wins[row.source] = row end
            elseif row.kind == "death" and type(row.time) == "number" then
                deaths[#deaths + 1] = row
            end
            local health, maximum = row.survivalHealth, row.survivalMaximum
            if (row.kind == "kill" or row.kind == "attempt") and type(health) == "number" and type(maximum) == "number"
                and health > 0 and health <= maximum then
                local pct = 100 * health / maximum
                if not lowest or pct < lowest then lowest = pct end
            end
        end
    end

    local own, party = 0, 0
    for _, row in pairs(wins) do
        if checkpoint then checkpoint() end
        local zone = row.zone or (row.mapID and ns.MapName(row.mapID)) or L["Unknown place"]
        local key = tostring(row.mapID or row.zone or "unknown")
        local entry = zoneByKey[key]
        if not entry then
            entry = { key = "combat-zone:" .. key, zone = zone, own = 0, party = 0 }
            zoneByKey[key], zones[#zones + 1] = entry, entry
        end
        if row.personal then
            own, entry.own = own + 1, entry.own + 1
            latest = not latest and At(row) or math.max(latest, At(row))
            if ns.JourneyID(row.playerLevel) then
                if not first or At(row) < At(first) then first = row end
            end
            local seconds = ns.JourneyID(row.soloSeconds)
            if seconds then
                speedCount = speedCount + 1
                if not quickest or seconds < quickest then quickest = seconds end
            end
        else
            party, entry.party = party + 1, entry.party + 1
        end
    end

    local rows, sections = {}, {}
    local function Add(key, title, detail) rows[#rows + 1] = { key = key, title = title, detail = detail } end
    if own > 0 then Add("combat-personal", Counts(own, 0)) end
    if party > 0 then Add("combat-party", Counts(0, party)) end
    local rank, kinds, tied
    if not checkpoint or own >= 10 then rank, kinds, tied = Rank(owner, id, own, checkpoint) end
    if rank then
        Add("combat-rank", tied and L["Tied rank in my diary"] or L["Rank in my diary"],
            Fmt(L["%1$d of %2$d creatures with personal defeats"], rank, kinds))
    end
    if first then Add("combat-first", L["Earliest recorded victory level"], Fmt(L["Level %d"], first.playerLevel)) end
    if quickest then Add("combat-speed", L["Shortest ungrouped victory"], Fmt(L["About %s"], Duration(quickest))) end
    if lowest then
        Add("combat-health", L["Lowest recorded health after combat"], Fmt(L["%s health left"], Health(lowest)))
    end
    local setback, victory = Comeback(wins, deaths, latest, checkpoint)
    local cameBackAtHigherLevel = victory and ns.JourneyID(setback.playerLevel) and ns.JourneyID(victory.playerLevel)
        and victory.playerLevel > setback.playerLevel
    if cameBackAtHigherLevel then
        Add("combat-comeback", L["Comeback"], Fmt(L["Died at level %1$d, won at level %2$d"], setback.playerLevel, victory.playerLevel))
    end
    if #rows > 0 then sections[1] = { key = "combat", title = L["Combat records"], rows = rows } end
    if #zones > 0 then
        table.sort(zones, function(a, b)
            local totalA, totalB = a.own + a.party, b.own + b.party
            if totalA ~= totalB then return totalA > totalB end
            if a.zone ~= b.zone then return a.zone < b.zone end
            return a.key < b.key
        end)
        local places = {}
        for _, entry in ipairs(zones) do
            if checkpoint then checkpoint() end
            places[#places + 1] = { key = entry.key, title = entry.zone, detail = Counts(entry.own, entry.party) }
        end
        sections[#sections + 1] = { key = "combat-zones", title = L["Defeats by zone"], rows = places }
    end

    local line, highlight
    if cameBackAtHigherLevel then
        line = Fmt(L["One killed me at level %1$d. I brought one down at level %2$d."], setback.playerLevel, victory.playerLevel)
        highlight = "comeback"
    elseif lowest and lowest <= 15 then
        line = Fmt(L["I survived a fight with one of these at %s health."], Health(lowest))
        highlight = "survival"
    elseif rank == 1 and not tied and own >= 10 then
        line = Fmt(L["I brought down %d of these, more than any other creature in my diary."], own)
        highlight = "rank"
    elseif speedCount > 1 then
        line = Fmt(L["My shortest ungrouped victory over one of these took about %s."], Duration(quickest))
        highlight = "speed"
    end
    return { sections = sections, line = line, highlight = highlight }
end
