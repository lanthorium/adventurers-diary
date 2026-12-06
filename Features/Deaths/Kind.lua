-- Deaths: what killed you, kept on your route and drawn as a card beside
-- the plate it happened on (JRN-21), and the deaths in a together session
-- (SES-4). A feature in a folder of its own
-- (.claude/skills/new-feature/folder.md):
--
--   Kind.lua     what a death is to the route: its list of the user's
--                deaths with their killers, and the writing of it
--   Text.lua     its words: the card's ("killed you twice"), the card's
--                and the death cross's tooltips, the caption's deaths
--   Card.lua     the killer card (option A, "Cut in ink"), its pass over
--                the plate's death crosses (the killer chosen) and its
--                note in the margin; other features may wear the card
--                with a face of their own (RegisterFace: the close
--                calls', Features/CloseCalls/Card.lua)
--   Capture.lua  the deaths watched: the guess at the moment, the death
--                recap after combat, the killer's rank and display
--   Dev.lua      its part of /sd testdata: the made-up route's deaths with
--                their killers (never packaged)
--
-- Everything is registered into the core's and the UI's registries, or
-- reached through a core message, so no file outside this folder names the
-- killer card or the deaths list. Its own names are on ns.Deaths, made
-- here, the first of its files the TOC loads.
--
-- What stays core, because it is the diary's substrate and not this
-- feature's detection:
--   - the route's count of deaths where they happened (act.deaths,
--     Capture/Journey.lua's PLAYER_DEAD), the death crosses the plates draw
--     from it (their shape and place, UI/Journey/Plate.lua; the moment kind
--     "death" and its RANK, Core/JourneyRecap.lua), and which segment
--     counted a death (Journey.CountedOn), which this feature's pass reads
--     to find a death's cross;
--   - the session's deaths (Sessions.Death, SetKiller, DeathCount, the
--     session's deathLog, the timeline's death lines): Capture.lua writes
--     them, as World PvP writes the route's fight marks;
--   - the creature names read off units for a while (Core/
--     CreatureNames.lua: Note, Of, Clean, j.names): close calls and hunts
--     note and read them too. This list is registered `named`, so the
--     cache puts a recap's surname right on it (CreatureNames' Mend);
--   - a creature's name in a sentence (Text.KillerName: close calls,
--     witnesses and the timeline say theirs with it);
--   - the user's death told to whoever keeps it (SD_YOU_DIED,
--     SD_DEATH_RECAP, Core/Events.lua's header: World PvP's fights);
--   - the "death" art (UI/Style/Art.lua), shared with others.
--
-- This file: the route's list of the user's deaths, and its writers.

local addonName, ns = ...

local Deaths = {}
ns.Deaths = Deaths

local L, Fmt = ns.L, ns.Fmt

--------------------------------------------------------------------------
-- The user's deaths, and what killed them
--------------------------------------------------------------------------
--
-- A death on the route is only a count where it happened (act.deaths).
-- This keeps each one too: when, where on the zone map, and the creature
-- or the world that did it, as Capture.lua tells it -- the NPC id, the
-- name, the killing spell, and the display the creature wore, so the
-- diary can draw it after the creature cache has forgotten it, and its
-- rank when above the common run ("elite", "rare", "rareelite",
-- "worldboss"). `probable` while it rests on the guess at the moment of
-- death.
--
-- A player who killed you is a fight (marks), where whom stays under the
-- diary's rules; here that death keeps no killer. Nothing here names a
-- person, so forgetting has nothing to take.
--
-- j.deaths, oldest first, the newest 500 kept a character. `named`: a
-- recap's made-up surname on a killer is put right once the creature's
-- name is read off a unit (Core/Journey.lua's name cache).

local LIST = "deaths"
ns.Journey.RegisterList(LIST, { cap = 500, named = true, prune = function(route, now)
    local cutoff = ns.Cutoff(now)
    for _, deaths in pairs(route.deathHistory or {}) do
        for _, death in ipairs(deaths) do
            if death.killerGUID and death.t < cutoff and not ns.Diary.IsDiary(death.killerGUID) then
                death.killerGUID, death.spell = nil, nil
            end
        end
    end
end })

-- The detailed route marks remain bounded. This smaller history is owned by
-- the same route, so deleting that route also deletes the durable entries.
local function Day(at)
    if type(at) == "number" and at > -math.huge and at < math.huge then
        return date("%Y-%m-%d", at)
    end
end

local function Bucket(route, at)
    route.deathHistory = route.deathHistory or {}
    local day = Day(at)
    local deaths = route.deathHistory[day] or {}
    route.deathHistory[day] = deaths
    return deaths
end

function Deaths.RecordOwn(at, where, mode, visit, match, encounterID)
    local route = not ns.dbReadOnly and ns.Journey.Kept()
    if not route then return end
    local id = ns.NewJourneyID()
    if not id then return end
    local death = {
        id = id, t = at, mode = mode, encounterID = encounterID,
        mapID = where.mapID, x = where.x, y = where.y,
        zone = not where.mapID and where.zone or nil, subZone = where.subZone,
        instanceID = where.instanceID or (match and match.map), visitID = visit and visit.id, matchID = match and match.id,
    }
    local list = Bucket(route, at)
    list[#list + 1] = death
    ns.Journey.RecordRevision(route, death, "deathHistory")
    ns.Journey.Touch()
    return death
end

function Deaths.Confirm(death, killer)
    if not (death and killer and killer.source == "recap") then return end
    local guid = killer.player and ns.SafeGUID(killer.guid)
    local list = C_FriendList
    if guid and (ns.AutoAdd.Declined(guid)
        or (list and list.IsIgnoredByGuid and ns.Plain(list.IsIgnoredByGuid(guid)) == true)) then return end
    death.killerGUID = guid
    death.npcID, death.name = killer.npcID, not killer.player and killer.name or nil
    death.spell, death.environment = killer.spell, killer.environment
    death.attackerCount, death.fatalAt, death.periodic = killer.attackers, killer.fatalAt, killer.periodic
    death.prior = killer.prior
    local route = ns.Journey.Kept()
    -- Confirmation can be delivered after combat. Use the exact retained
    -- record rather than attaching a stale recap to the selected book.
    for _, stored in ipairs(route and route.deathHistory and route.deathHistory[Day(death.t)] or {}) do
        if stored == death then ns.Journey.RecordRevision(route, death, "deathHistory"); break end
    end
    ns.Journey.Touch()
end

-- Range bounds mirror the outing reader's half-open intervals.
local function History(route, from, to)
    local history = route and route.deathHistory
    local list = {}
    if not history then return list end
    local first, last = from and Day(from), to and Day(to)
    local function Add(deaths)
        for _, death in ipairs(deaths or {}) do
            if (not from or death.t >= from) and (not to or death.t < to) then
                list[#list + 1] = death
            end
        end
    end
    if first and first == last then
        Add(history[first])
    else
        for day, deaths in pairs(history) do
            if (not first or day >= first) and (not last or day <= last) then Add(deaths) end
        end
    end
    table.sort(list, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return a.id < b.id
    end)
    return list
end

function Deaths.History(owner, from, to)
    return History(ns.Journey.For(owner), from, to)
end

function Deaths.HistoryDays(owner)
    local route, days = ns.Journey.For(owner), {}
    for day, deaths in pairs(route and route.deathHistory or {}) do
        for _, death in ipairs(deaths) do days[day] = math.min(days[day] or death.t, death.t) end
    end
    return days
end

ns.Journey.DeathHistory = Deaths.History
ns.Journey.DeathHistoryDays = Deaths.HistoryDays

-- Older sources can supply individual deaths, never a timeline from a
-- count. Merge simultaneous world records only when each store has one
-- observation. A battleground has its own clock and owner.
function Deaths.MigrateHistory(db)
    local routes = type(db.journey) == "table" and db.journey
    if not routes then return end
    local grouped = {}
    local function Add(owner, at, kind, data, run, match, index)
        if type(routes[owner]) ~= "table" or type(at) ~= "number" or at <= 0 or at >= math.huge then return end
        grouped[owner] = grouped[owner] or {}
        local key = (match and "m:" .. tostring(match.id) or "w") .. ":" .. at
        local group = grouped[owner][key] or { t = at, entries = {}, kinds = {} }
        grouped[owner][key] = group
        group.entries[#group.entries + 1] = { kind = kind, data = data, run = run, match = match, index = index }
        group.kinds[kind] = (group.kinds[kind] or 0) + 1
    end
    for owner, route in pairs(routes) do
        if type(route) == "table" then
            for _, data in ipairs(route.deaths or {}) do Add(owner, data.t, "route", data) end
        end
    end
    for _, run in pairs(db.instances or {}) do
        for _, data in ipairs(run.deathLog or {}) do
            if data.guid == run.me then Add(run.me, data.time, "instance", data, run) end
        end
    end
    for _, session in pairs(db.sessions or {}) do
        for _, data in ipairs(session.deathLog or {}) do
            if data.guid == session.me then Add(session.me, data.time, "session", data) end
        end
    end
    for _, match in pairs(db.matches or {}) do
        for i, at in ipairs(match.deaths or {}) do Add(match.me, at, "match", {}, nil, match, i) end
    end
    if type(db.meta) ~= "table" then db.meta = {} end
    local nextID = ns.JourneyID(db.meta.nextJourneyID) or 1
    local owners = {}
    for owner in pairs(grouped) do owners[#owners + 1] = owner end
    table.sort(owners)
    for _, owner in ipairs(owners) do
        local groups = grouped[owner]
        local route = routes[owner]
        local existing = {}
        for _, deaths in pairs(route.deathHistory or {}) do
            for _, rec in ipairs(deaths) do existing[rec.id] = rec end
        end
        local keys = {}
        for key in pairs(groups) do keys[#keys + 1] = key end
        table.sort(keys)
        for _, key in ipairs(keys) do
            local group = groups[key]
            local merge = true
            for _, count in pairs(group.kinds) do if count > 1 then merge = false end end
            local shared
            for _, entry in ipairs(group.entries) do
                local data, run, match = entry.data, entry.run, entry.match
                local matchIDs = match and match.deathIDs
                local id = matchIDs and matchIDs[entry.index] or data.deathID
                local death = existing[id] or (merge and shared)
                if not death then
                    death = { id = nextID, t = group.t, mode = "world" }
                    nextID = nextID + 1
                    local list = Bucket(route, group.t)
                    list[#list + 1] = death
                    existing[death.id] = death
                end
                if merge then shared = death end
                if match then
                    match.deathIDs = matchIDs or {}
                    match.deathIDs[entry.index] = death.id
                    death.matchID, death.instanceID, death.mode = match.id, match.map, "battleground"
                else
                    data.deathID = death.id
                    death.zone, death.subZone = death.zone or data.zone, death.subZone or data.subZone
                    death.mapID, death.x, death.y = death.mapID or data.mapID, death.x or data.x, death.y or data.y
                    if run then
                        death.visitID, death.instanceID, death.mode = run.id, run.instanceID, "instance"
                    end
                    local cause = entry.kind == "route" and not data.probable and data or data.killer
                    if cause and (entry.kind == "route" or cause.source == "recap") then
                        death.npcID = death.npcID or cause.npcID
                        death.name = death.name or (cause.npcID and cause.name)
                        death.environment, death.spell = death.environment or cause.environment, death.spell or cause.spell
                        death.attackerCount = death.attackerCount or cause.attackers
                    end
                end
            end
        end
    end
    db.meta.nextJourneyID = nextID
end
ns.RegisterDiaryMigration(10, Deaths.MigrateHistory)

local function RepairLoggedKillers(record)
    for _, death in ipairs(record.deathLog or {}) do
        local killer = death.killer
        if killer and killer.player then
            if killer.source == "target" then
                death.killer = nil
            elseif killer.guid and killer.guid == death.guid then
                killer.guid, killer.player, killer.name = nil, nil, nil
            end
        end
    end
end

local function InvalidFight(mark, owner, ids)
    return mark.kind == "fight" and mark.outcome == "lost"
        and (mark.guid == owner or (ids and ids[ns.JourneyID(mark.diaryRecordID)]))
end

-- Restrict player attribution in earlier saves to supported opponents.
-- The death, its spell, and any earlier hit remain in the death history.
ns.RegisterDiaryMigration(20, function(book)
    local graph = book.graph
    local revisions = ns.HistoryRevisions.Prepare(graph.revisions.historyRevisions)
    graph.revisions.historyRevisions = revisions
    local removedMarks = {}
    for subject, rows in pairs(graph.relationships.interactions) do
        for i = #rows, 1, -1 do
            local row = rows[i]
            if ns.Rows.Get(row.type).fight == "death" and (row.me == subject or (row.context and row.context.probable)) then
                local markID = ns.JourneyID(row.fightMarkID)
                if markID and row.me then
                    local ids = ns.ListFor(removedMarks, row.me)
                    ids[markID] = true
                end
                table.remove(rows, i)
            end
        end
        if #rows == 0 then graph.relationships.interactions[subject] = nil end
    end

    local occurrences = graph.occurrences
    for owner, route in pairs(occurrences.journey) do
        local ids, marks = removedMarks[owner], route.marks or {}
        for i = #marks, 1, -1 do
            if InvalidFight(marks[i], owner, ids) then table.remove(marks, i) end
        end
        for _, deaths in pairs(route.deathHistory or {}) do
            for _, death in ipairs(deaths) do
                if death.killerGUID == owner then death.killerGUID = nil end
            end
        end
    end

    for _, records in ipairs({ occurrences.sessions, occurrences.instances }) do
        for _, record in pairs(records) do RepairLoggedKillers(record) end
    end
    for owner, journal in pairs(revisions.owners or {}) do
        for ref, fact in pairs(journal.facts) do
            for _, version in ipairs(fact.versions or {}) do
                local state = version.state
                if state then
                    local record = state.record
                    if state.domain == "deathHistory" and record.killerGUID == owner then
                        record.killerGUID = nil
                    elseif state.domain == "sessions" or state.domain == "visits" then
                        RepairLoggedKillers(record)
                    elseif state.domain == "marks" and InvalidFight(record, owner, removedMarks[owner]) then
                        ns.HistoryPostings.Remove(journal, ref)
                        journal.facts[ref] = { redacted = true }
                        break
                    end
                end
            end
        end
    end
end)

ns.RegisterStore("death history identities", function(guid)
    for _, route in pairs(ns.history.journey or {}) do
        for _, deaths in pairs(route.deathHistory or {}) do
            for _, death in ipairs(deaths) do
                if death.killerGUID and (guid == nil or death.killerGUID == guid) then
                    death.killerGUID, death.spell = nil, nil
                end
            end
        end
    end
end)

local KILLER = { "npcID", "name", "spell", "display", "displayVerified", "environment", "rank", "probable" }

-- A death of the user's, here and now (`where` in ns.Where's shape, as
-- Journey.Fought takes it). Returns the record Killer and Display fill in,
-- or nil while the route is not kept.
function Deaths.Died(t, where, history)
    return ns.Journey.Append(ns.Journey.Kept(), LIST, { t = t or ns.Now(), deathID = history and history.id }, where)
end

-- What killed `death`: Capture.lua's killer, a creature or the world; a
-- player or nothing leaves it without one. A display already read stays
-- while the creature is the same.
function Deaths.Killer(death, killer)
    if not death then return end
    local display, verified = death.display, death.displayVerified
    local same = killer and killer.npcID and killer.npcID == death.npcID
    for _, key in ipairs(KILLER) do death[key] = nil end
    if killer and not killer.player then
        death.npcID, death.name, death.spell = killer.npcID, killer.name, killer.spell
        death.environment, death.rank = killer.environment, killer.rank
        death.probable = killer.source ~= "recap" or nil
        if same then death.display, death.displayVerified = display, verified end
    end
    ns.Journey.Touch()
end

-- The display creature `npcID` wore, once it has been read (Capture.lua's
-- LookUp; a close call's record takes its creature's the same way).
-- Dropped when the record has been put down to another creature since.
function Deaths.Display(death, npcID, display)
    if not (death and npcID and death.npcID == npcID) then return end
    death.display, death.displayVerified = display, true
    ns.Journey.Touch()
end

-- A character's deaths, oldest first.
function Deaths.List(j)
    return ns.Journey.List(j, LIST)
end

--------------------------------------------------------------------------
-- What the player says happened (Core/Custom.lua)
--------------------------------------------------------------------------

-- A detected death as the page reads it: as the player left it, nil when
-- hidden. Its name emptied on the form is its detected creature again, picture
-- and all, where a close call's would be a cross with no card. A close call's
-- cross is its own mark and still opens the form; a detected death's is the
-- route's, so its card is the only way back to the form, and a death with no
-- name has no card. Without this the player could lose the way to their own edit.
function Deaths.Read(rec)
    local read = ns.Custom.Read(rec)
    if read and read ~= rec then
        if not read.name and rec.name then
            read.name, read.npcID, read.display = rec.name, rec.npcID, rec.display
        end
        if read.npcID ~= rec.npcID or read.display ~= rec.display then read.displayVerified = nil end
    end
    return read
end

-- A death the player inserted, or the card of one detected that they changed.
-- A moment of its own rather than the core's "death" because a death's cross
-- comes of the route's count (act.deaths, Journey.CountedOn) and the moment of
-- that kind is its segment: an inserted one on that road would be counted by
-- what reads the route. So `killedBy` has only the inserted cards in its entry
-- (Gather adds them to e.killedBy, from j.custom), its own mark in the death's
-- shape (Card.lua), and writes nothing to the route. Its rank is a death's,
-- though Rank puts any custom card above everything anyway.
--
-- The detected deaths stay on their list and on the route's crosses: the killer
-- pass (Card.lua) reads the list itself, through Deaths.Read, so Gather's list
-- branch would only put them on the page twice. That leaves this gather one job,
-- the one the list branch would have done: to list those hidden, which have no
-- card left to open them by, so the map's menu can bring them back.
--
-- The fields are all the card shows: the creature (with its picture, where this
-- character's records know the name), its type (which its name's article and
-- the tooltip go by) and what it killed you with (the tooltip). No level: the
-- killer's card has no tag, unlike the close call's. No count: "killed you
-- twice" is the plate's merging of detected deaths, and an inserted card is
-- one death.
ns.JourneyRecap.RegisterMoment("killedBy", { order = 15, entry = "killedBy", field = "killedBy", rank = 3,
    list = LIST,
    passage = function(rec, authored)
        if not authored then return { kind = "death", deathMap = rec.mapID } end
    end,
    gather = function(j, a, b, e)
        e.deathDetails = History(j, a, b)
        e.observedDeaths = {}
        for _, rec in ipairs(Deaths.List(j)) do
            if rec.t >= a and rec.t < b then
                if rec.custom and rec.custom.hidden then
                    e.hidden[#e.hidden + 1] = { kind = "killedBy", rec = rec }
                elseif not rec.custom and not rec.probable and rec.name then
                    e.observedDeaths[#e.observedDeaths + 1] = rec
                end
            end
        end
    end,
    custom = {
        creature = "name",
        label = L["Death"],
        heading = L["A death"],
        group = "combat",
        -- A line of a menu, as the cross's tooltip says it.
        describe = function(d)
            if not d.name then return L["A death"] end
            return d.spell and Fmt(L["%1$s, with %2$s"], d.name, d.spell) or d.name
        end,
        fields = {
            { key = "name", type = "text", label = L["Killed by"] },
            -- The close call's two, for the same reason (Features/CloseCalls/Kind.lua).
            { key = "rank", type = "choice", values = { "rare", "elite" }, label = L["Type"],
                names = { rare = L["Rare"], elite = L["Elite"] } },
        },
    } })
