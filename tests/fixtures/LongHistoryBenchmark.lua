-- Offline benchmark using generated histories. No addon or save path is discovered.
-- Usage: luajit tests/fixtures/LongHistoryBenchmark.lua <test checkout> <addon root> [samples] [matrix|quiet|mixed|dense] [one day count] [cold budget ms] [incremental budget ms] [full live budget ms]
local root, addon = assert(arg[1], "supply the test checkout"), assert(arg[2], "supply an offline addon root")
local samples, workload = tonumber(arg[3]) or 3, arg[4] or "matrix"
assert(samples >= 1 and samples <= 20 and samples % 1 == 0, "samples must be an integer from 1 to 20")
local onlyDays = arg[5] and tonumber(arg[5])
assert(not arg[5] or (onlyDays and onlyDays >= 1 and onlyDays <= 1000 and onlyDays % 1 == 0),
    "day count must be an integer from 1 to 1000")
local checkpointBudget = arg[6] and tonumber(arg[6])
local incrementalBudget = arg[7] and tonumber(arg[7])
local traversalBudget = arg[8] and tonumber(arg[8])
assert(not arg[6] or (onlyDays and checkpointBudget and checkpointBudget > 0),
    "supply a positive checkpoint budget in milliseconds for a single workload")
assert(not arg[7] or (onlyDays and incrementalBudget and incrementalBudget > 0),
    "supply a positive incremental checkpoint budget in milliseconds for a single workload")
assert(not arg[8] or (onlyDays and traversalBudget and traversalBudget > 0),
    "supply a positive full live traversal budget in milliseconds for a single workload")
local mock = dofile(root .. "/tests/wowmock.lua")
local F = dofile(root .. "/tests/fixtures.lua")
local DAY = 86400
local START = os.time({ year = 2023, month = 11, day = 1, hour = 14, min = 0, sec = 0 })
local LIMIT = 100

local clock, clockName = os.clock, "os.clock"
if jit and jit.os == "Windows" then
    local ok, ffi = pcall(require, "ffi")
    if ok then
        ffi.cdef[[int QueryPerformanceCounter(int64_t *); int QueryPerformanceFrequency(int64_t *);]]
        local stamp, frequency = ffi.new("int64_t[1]"), ffi.new("int64_t[1]")
        if ffi.C.QueryPerformanceFrequency(frequency) ~= 0 then
            local hz = tonumber(frequency[0])
            clockName = "Windows QueryPerformanceCounter elapsed time"
            clock = function()
                ffi.C.QueryPerformanceCounter(stamp)
                return tonumber(stamp[0]) / hz
            end
        end
    end
end

local function Clone(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for key, field in pairs(value) do out[key] = Clone(field) end
    return out
end

local function Bytes(value)
    local kind = type(value)
    if kind == "table" then
        local size = 2
        for key, field in pairs(value) do size = size + Bytes(key) + Bytes(field) + 4 end
        return size
    end
    if kind == "string" then return #string.format("%q", value) end
    if kind == "number" or kind == "boolean" then return #tostring(value) end
    error("unsupported SavedVariables field: " .. kind)
end

local function Boot(now, account, character)
    mock.Reset()
    mock.now = now
    AdventurersDiaryDB, AdventurersDiaryCharDB = account, character
    mock.SetUnit("player", F.Like(F.SELF, { level = 18, faction = { "Alliance", "Alliance" } }))
    mock.mapNames[1436], mock.mapNames[1437] = "Westfall", "Wetlands"
    local ns = mock.LoadAddon(addon)
    local at = clock()
    mock.fire("ADDON_LOADED", ns.addonName)
    local loadMs = (clock() - at) * 1000
    ns.db.settings.introSeen, ns.db.settings.keepRoute = true, true
    mock.fire("PLAYER_LOGIN")
    assert(not ns.dbReadOnly and ns.ownGUID == F.SELF.guid, "fixture owner did not load")
    return ns, loadMs
end

local profiles = {
    -- Quests are registered with durable retention. Stops are distinct intervals with exact refs.
    quiet = { stops = 1, quests = 1 },
    mixed = { stops = 2, quests = 2 },
    dense = { stops = 4, quests = 10 },
}

local function Seed(ns, days, profile)
    local me = ns.ownGUID
    local route = assert(ns.Journey.Begin(me, START, 18, 1436))
    local sources = {}
    local at = clock()
    for day = 1, days do
        local start = START + (day - 1) * DAY
        mock.now = start
        local where = {
            mapID = day % 2 == 0 and 1437 or 1436,
            subZone = day % 2 == 0 and "Bluegill Marsh" or "Sentinel Hill",
            x = 0.53, y = 0.51,
        }
        for stop = 1, profile.stops do
            local time = start + stop * 300
            local segment = { kind = "stop", from = time, to = time + 180, seconds = 180, levelFrom = 18, levelTo = 18,
                mapID = where.mapID, subZone = where.subZone, x = where.x, y = where.y, r = 20,
                diaryRecordID = ns.NewJourneyID() }
            route.segments[#route.segments + 1] = segment
            ns.Journey.RecordRevision(route, segment, "route")
        end
        for quest = 1, profile.quests do
            local id = 92000 + quest % 17
            local title = "Travel Log " .. id
            for stage, state in ipairs({ "accepted", "objectivesMet", "turnedIn" }) do
                local source = assert(ns.Journey.Append(route, "questEpisodes", { t = start + 90 * quest + 20 * stage,
                    kind = state, state = state, cycle = day, questID = id, title = title, subZone = where.subZone }, where))
                if quest == 1 and stage == 3 then sources[day] = source end
            end
        end
    end
    ns.Journey.Touch()
    return route, sources, (clock() - at) * 1000
end

local function Pages(ns, cut, expected, scope)
    local options = { limit = LIMIT, asKnownAt = cut }
    if not cut then options.checkpoint = false end
    for field, value in pairs(scope or {}) do options[field] = value end
    local rows, pages = 0, 0
    repeat
        local result = ns.History.Query(ns.ownGUID, options)
        assert(result.status == "pending" or result.status == "complete", "query did not complete")
        if expected then
            for offset, row in ipairs(result.rows) do
                local source = assert(expected[rows + offset], "production returned an extra ref")
                assert(row.ref == source.ref and row.at == source.at and row.domain == source.domain
                    and row.record.state == source.state, "production differs from the direct fact walk at " .. (rows + offset))
            end
        end
        rows, pages = rows + #result.rows, pages + 1
        options.cursor = result.cursor
    until not options.cursor
    return rows, pages
end

local function Reference(ns, route)
    local rows = {}
    local function Add(record, at, to, domain)
        rows[#rows + 1] = { ref = assert(ns.History.Ref(record, domain)), at = at, to = to,
            domain = domain, state = record.state, questID = record.questID }
    end
    for _, segment in ipairs(route.segments) do Add(segment, segment.from, segment.to, "route") end
    for _, episode in ipairs(ns.Journey.List(route, "questEpisodes")) do Add(episode, episode.t, nil, "questEpisodes") end
    table.sort(rows, function(a, b)
        if a.at ~= b.at then return a.at < b.at end
        if a.domain ~= b.domain then return a.domain < b.domain end
        return a.ref < b.ref
    end)
    return rows
end

local function CheckWindow(ns, cut, direct, scope)
    local expected = {}
    for _, row in ipairs(direct) do
        if row.at < scope.to and (row.at >= scope.from or row.to and row.to > scope.from)
            and (not scope.domain or row.domain == scope.domain)
            and (not scope.subject or row.questID == scope.subject.id) then expected[#expected + 1] = row end
    end
    ns.History.Invalidate()
    assert(Pages(ns, nil, expected, scope) == #expected, "bounded live history differs from the direct fact walk")
    ns.History.Invalidate()
    assert(Pages(ns, cut, expected, scope) == #expected, "bounded archived history differs from the direct fact walk")
end

local function Median(values)
    table.sort(values)
    local i = math.floor((#values + 1) / 2)
    return #values % 2 == 1 and values[i] or (values[i] + values[i + 1]) / 2
end

local function Summary(values)
    local median = Median(values)
    return string.format("%.3f / %.3f / %.3f", median, values[1], values[#values])
end

local function Publication(ns, source)
    local book, owner, t = ns.PublishedBook, ns.ownGUID, source.t
    local ref = assert(ns.History.Ref(source, "questEpisodes"))
    local block = { text = "I turned in " .. source.title .. ".", at = t, key = "closing", stories = {}, people = {},
        support = { [ref] = book.SourceSignature(owner)(ref) } }
    block.claims, block.claimsComplete = book.Claims(owner, block.text, { {
        predicate = "quest.turned-in", form = "benchmark-quest-title", at = t, words = block.text,
        arguments = { title = source.title }, sources = { { ref = ref, fields = { "title", "questID", "state" } } },
    } }, block.support, nil, nil, t + 1)
    assert(block.claimsComplete, "the benchmark publication lost exact supporting evidence")
    return block, ref
end

local function Benchmark(days, name)
    local profile = profiles[name]
    local now, recent = START + days * DAY + 3600, START + (days - math.min(days, 7)) * DAY
    local ns = Boot(now)
    local route, sources, seedMs = Seed(ns, days, profile)
    mock.now = now
    local owner = ns.ownGUID
    local measures = {}
    local function Measure(key, run, repetitions)
        local at = clock()
        local result = run()
        local times = measures[key] or {}
        measures[key], times[#times + 1] = times, (clock() - at) * 1000 / (repetitions or 1)
        return result
    end
    for day, source in ipairs(sources) do
        local t = source.t
        local edition = { title = "Benchmark journey", through = t + 1, parts = {
            { from = t, to = t + 1, blocks = { (Publication(ns, source)) } },
        } }
        assert(ns.PublishedBook.Write(owner, "bench:" .. day, edition))
    end
    local revision, allRows, allPages, historicRows, historicPages, size, revisionSize, baselineHeap, historicHeap
    local expected = days * (profile.stops + 3 * profile.quests)
    for attempt = 1, samples do
        ns.History.Invalidate()
        collectgarbage("collect")
        baselineHeap = collectgarbage("count")
        local first = Measure("Live cold, first page", function()
            return ns.History.Query(owner, { from = recent, limit = LIMIT, checkpoint = false })
        end)
        assert(#first.rows > 0, "interactive live history unavailable")
        Measure("Live warm, first page", function()
            for _ = 1, 100 do ns.History.Query(owner, { from = recent, limit = LIMIT, checkpoint = false }) end
        end, 100)
        first = nil
        ns.History.Invalidate()
        collectgarbage("collect")
        local subjectPage = Measure("Live cold, quest subject page", function()
            return ns.History.Query(owner, { subject = { kind = "quest", id = 92001 }, limit = 80, checkpoint = false })
        end)
        assert(#subjectPage.rows == math.min(days * 3, 80), "quest subject history unavailable")
        for _, row in ipairs(subjectPage.rows) do
            assert(row.record.questID == 92001, "quest subject history contains another quest")
        end
        subjectPage = nil
        ns.History.Invalidate()
        collectgarbage("collect")
        Measure("Live cold, all pages", function() allRows, allPages = Pages(ns) end)
        assert(allRows == expected, "cold full live history changed")
        Measure("Live warm, all pages", function() allRows, allPages = Pages(ns) end)
        assert(allRows == expected, "wrong count of live rows: " .. tostring(allRows))

        ns.History.Invalidate()
        collectgarbage("collect")
        local checkpoint = Measure("Durable checkpoint, cold", function()
            return ns.History.Query(owner, { limit = 1 })
        end)
        assert(checkpoint.revision and #checkpoint.rows == 1, "durable checkpoint unavailable")
        revision = revision or checkpoint.revision
        checkpoint = nil

        ns.History.Invalidate()
        collectgarbage("collect")
        local old = Measure("As-of cold, first page", function()
            return ns.History.Query(owner, { from = recent, limit = LIMIT, asKnownAt = revision })
        end)
        assert(old.revision == revision and #old.rows > 0, "old checkpoint unavailable")
        Measure("As-of warm, first page", function()
            for _ = 1, 100 do ns.History.Query(owner, { from = recent, limit = LIMIT, asKnownAt = revision }) end
        end, 100)
        old = nil
        ns.History.Invalidate()
        collectgarbage("collect")
        Measure("As-of cold, all pages", function() historicRows, historicPages = Pages(ns, revision) end)
        assert(historicRows == expected, "cold full-history scope changed")
        Measure("As-of warm, all pages", function() historicRows, historicPages = Pages(ns, revision) end)
        assert(historicRows == expected, "old checkpoint changed")
        collectgarbage("collect")
        historicHeap = collectgarbage("count")

        -- This fact uses the same path as a native producer correction. Repair
        -- runs through the real publication engine on a one-block key.
        local source = sources[days]
        local ref = assert(ns.History.Ref(source, "questEpisodes"))
        local book, key = ns.PublishedBook, "bench:" .. days
        local before = assert(book.Get(owner, key))
        local priorKnowledge = ns.HistoryRevisions.Current(owner)
        local priorTitle = source.title
        local revisedTitle = "Corrected travel log " .. attempt
        local revisedKnowledge
        Measure("Commit source correction", function()
            source.title = revisedTitle
            revisedKnowledge = ns.Journey.RecordRevision(route, source, "questEpisodes")
            ns.Journey.Touch()
        end)
        assert(revisedKnowledge and revisedKnowledge ~= priorKnowledge, "correction did not advance exact knowledge")
        local repaired = Measure("Repair one block after correction", function()
            return book.RepairEdition(before, book.SourceSignature(owner), nil, function()
                return { (Publication(ns, source)) }
            end)
        end)
        local block = repaired.parts[1].blocks[1]
        assert(block.text == "I turned in " .. source.title .. "." and block.claimsComplete
            and book.Write(owner, key, repaired, "repair"))
        assert(ns.History.ResolveAt(owner, ref, revision).record.title ~= source.title, "old source was rewritten")
        Measure("Invalidate one published source", function() book.InvalidateSource(owner, ref) end)
        assert(#book.Get(owner, key).parts[1].blocks == 0 and book.Get(owner, "bench:1"))
        assert(book.Write(owner, key, repaired, "repair"))

        Measure("Prepare SavedVariables via SaveDB", function() ns.SaveDB() end)
        local account, character = Clone(AdventurersDiaryDB), Clone(AdventurersDiaryCharDB)
        if attempt == samples then
            size = Bytes(account) + Bytes(character)
            revisionSize = Bytes(ns.db.historyRevisions)
        end
        local loaded, loadMs = Boot(now, account, character)
        local times = measures["Reopen via ADDON_LOADED"] or {}
        measures["Reopen via ADDON_LOADED"], times[#times + 1] = times, loadMs
        ns = loaded
        route = assert(ns.Journey.For(owner))
        local episodes = ns.Journey.List(route, "questEpisodes")
        sources[days] = assert(episodes[#episodes - ((profile.quests - 1) * 3)])
        local original = ns.History.ResolveAt(owner, ref, revision)
        assert(original and original.record.title ~= revisedTitle, "reopen lost or rewrote the old revision")
        local prior = ns.History.ResolveAt(owner, ref, priorKnowledge)
        local revised = ns.History.ResolveAt(owner, ref, revisedKnowledge)
        assert(prior and prior.record.title == priorTitle and prior.knownUntil == revisedKnowledge,
            "reopen lost the exact pre-correction interval")
        assert(revised and revised.record.title == revisedTitle and revised.knownFrom == revisedKnowledge,
            "reopen lost the exact corrected revision")
    end

    local direct = Reference(ns, route)
    assert(#direct == expected and Pages(ns, nil, direct) == expected and Pages(ns, revision, direct) == expected,
        "production current and as-of rows must match the direct fact walk")
    CheckWindow(ns, revision, direct, { from = recent + 450, to = now })
    CheckWindow(ns, revision, direct, { from = recent, to = now, domain = "questEpisodes", subject = { kind = "quest", id = 92001 } })
    CheckWindow(ns, revision, direct, { from = now + 1, to = now + DAY })

    local baseline = assert(ns.History.Query(owner, { limit = 1 }).revision)
    local appended = {}
    for attempt = 1, samples do
        local ref, point
        Measure("Append and checkpoint, incremental", function()
            local source = assert(ns.Journey.Append(route, "questEpisodes", { t = now + attempt, questID = 99991,
                cycle = attempt, state = "accepted", title = "A New Page" }, { mapID = 1436, subZone = "Sentinel Hill" }))
            ref = assert(ns.History.Ref(source, "questEpisodes"))
            point = assert(ns.History.Query(owner, { limit = 1 }).revision)
        end)
        assert(not ns.History.ResolveAt(owner, ref, baseline), "a new fact leaked into the preceding checkpoint")
        local recorded = assert(ns.History.ResolveAt(owner, ref, point), "the incremental checkpoint missed its new fact")
        assert(recorded.knownFrom == point, "the incremental checkpoint minted a second revision for the append")
        appended[attempt] = { ref = ref, point = point }
    end
    ns.SaveDB()
    ns = Boot(now, Clone(AdventurersDiaryDB), Clone(AdventurersDiaryCharDB))
    for _, observation in ipairs(appended) do
        assert(ns.History.ResolveAt(owner, observation.ref, observation.point).knownFrom == observation.point,
            "a checkpoint after append lost its exact revision on reopen")
    end

    print(("\n### %d %s, %s\n\n%d live rows in %d pages, %d historical rows in %d pages. Generated in %.1f ms.")
        :format(days, days == 1 and "day" or "days", name, allRows, allPages, historicRows, historicPages, seedMs))
    print(("Estimated uncompressed Lua literal size %d bytes total, including %d revision bytes.")
        :format(size, revisionSize))
    print(("Last sample Lua heap %.1f MiB before querying and %.1f MiB after as-of traversal, both after collection.\n")
        :format(baselineHeap / 1024, historicHeap / 1024))
    print("| Operation | ms, median / min / max |\n| --- | ---: |")
    for _, key in ipairs({ "Live cold, first page", "Live warm, first page", "Live cold, quest subject page", "Live cold, all pages", "Live warm, all pages",
        "Durable checkpoint, cold", "Append and checkpoint, incremental",
        "As-of cold, first page", "As-of warm, first page", "As-of cold, all pages", "As-of warm, all pages", "Commit source correction",
        "Repair one block after correction", "Invalidate one published source", "Prepare SavedVariables via SaveDB", "Reopen via ADDON_LOADED" }) do
        print("| " .. key .. " | " .. Summary(measures[key]) .. " |")
    end
    local overBudget = {}
    local function CheckBudget(metric, budget)
        if not budget then return end
        local ms = Median(measures[metric])
        if ms > budget then
            overBudget[#overBudget + 1] = ("%s exceeded budget (%.1f ms, budget %.1f ms)"):format(metric, ms, budget)
        end
    end
    CheckBudget("Live cold, all pages", traversalBudget)
    CheckBudget("Durable checkpoint, cold", checkpointBudget)
    CheckBudget("Append and checkpoint, incremental", incrementalBudget)
    assert(#overBudget == 0, table.concat(overBudget, "\n"))
end

assert(workload == "matrix" or profiles[workload], "unknown workload profile")
print("# Long-history Lua benchmark\n")
print(("%s, %s, %s. %d samples per case. %s."):format(jit and jit.version or _VERSION,
    jit and jit.os or "unknown OS", jit and jit.arch or "unknown architecture", samples, clockName))
print("Measurements are from the offline WoW API mock. Cold means empty History caches in an already loaded addon.")
print("Interactive live calls request checkpoint=false. Baselines that predate the option still perform their original checkpoint work.")
print("The quest-subject metric opens one exact quest across all dates with the production browser's 80-row page size.")
print("The cold durable checkpoint requests the default global archive revision and one returned row with fresh caches.")
print("The incremental checkpoint prepends a settled watermark, then times the normal capture append and the next full-owner checkpoint together.")
print("Warm first pages average 100 calls per sample. Full runs traverse 100 rows per page and verify live and archived row identity, time and state against a direct fact walk outside timing.")
print("Off-clock parity also checks overlapping stops, a quest-specific date window, and an empty future window after reload.")
print("The full archive traversal starts with fresh caches, separately from the seven-day query. The second full traversal uses the warmed scope.")
print("First-page windows cover the latest seven days, or the entire history if shorter. Page counts are traversal work, not a frame scheduler backlog.")
print("SaveDB prepares Lua tables. Byte estimates use a Lua literal with quoted strings and explicit keys, excluding WoW's file and codec overhead.")
print("Reopen times ADDON_LOADED with a cloned in-memory SavedVariables input. Native game SaveVariables I/O and frame timing are outside this benchmark.")
print("Each day has a published one-block edition with an exact quest claim. A correction changes one retained quest title and repairs that block.")
print("Invalidation removes the dependent block, then the fixture restores it outside the timed step. Sizes include the publications and corrections.")
local horizons = { 1, 30, 180, 365, 1000 }
if onlyDays then
    Benchmark(onlyDays, workload == "matrix" and "mixed" or workload)
elseif workload == "matrix" then
    for _, profile in ipairs({ "quiet", "mixed", "dense" }) do
        for _, days in ipairs(horizons) do Benchmark(days, profile) end
    end
else
    for _, days in ipairs(horizons) do Benchmark(days, workload) end
end
