local T = ...
local mock, Check, Eq = T.mock, T.Check, T.Eq
local ns = T.Boot(true)
local J, DAY = ns.Journey, T.DAY
local MULGORE, BARRENS = 1412, 1413
local sequence = 0

local function Fresh()
    sequence = sequence + 1
    local owner = ("Player-0000-PACK%04d"):format(sequence)
    return J.Begin(owner, ns.Now(), 13, MULGORE), owner
end

T.Section("retained occurrences keep exact identity across years and indexed dates")
do
    local history = Fresh()
    local other = Fresh()
    local from = 1760000000
    local where = { mapID = MULGORE }
    local first
    for i = 1, 3240 do
        local rec = J.Append(history, "questEpisodes",
            { t = from + (i - 1) * DAY / 18, questID = i, state = "turnedIn" }, where)
        first = first or rec
    end
    Eq(#J.List(history, "questEpisodes"), 3240, "the admitted history exceeds the old cap without eviction")
    local page = J.Range(history, "questEpisodes", from, from + DAY)
    Eq(#page, 18, "the dated range excludes the next day's first occurrence")
    Eq(page[1], first, "the query returns the original canonical record")
    J.Append(other, "questEpisodes", { t = from, questID = 1, state = "turnedIn" }, where)
    Eq(#J.Range(other, "questEpisodes", from, from + DAY), 1, "another owner has its own dated history")
    local late = J.Append(history, "questEpisodes", { t = from, questID = 4000, state = "turnedIn" }, where)
    page = J.Range(history, "questEpisodes", from, from + 1)
    Eq(page[1], first, "the existing record keeps its identity and stable tie break")
    Eq(page[2], late, "late observations invalidate an already used index")
    Eq(first.diaryRecordID == late.diaryRecordID, false, "equal timestamps do not merge occurrences")
    local nextLate = J.Append(history, "questEpisodes", { t = from, questID = 4001, state = "turnedIn" }, where)
    Eq(J.Range(history, "questEpisodes", from, from + 1)[3], nextLate,
        "subsequent unordered appends update the ordered view without replacing its sources")
    Eq(#J.Range(history, "questEpisodes", from, from), 0, "empty intervals remain empty")
    local sparse = { questEpisodes = { [3] = first, [10] = late, invalid = nextLate } }
    local loaded = J.Range(sparse, "questEpisodes", from, from + 1)
    Eq(#loaded, 2, "valid legacy records after holes stay queryable without accepting malformed keys")
    Eq(loaded[2], late, "sparse source order still breaks equal-time ties")

    local work, batch = ns.Workmanship, { rows = {} }
    local active = Fresh()
    local function Craft(at, itemID)
        return work.Add(active, { kind = "craft", recipeID = 85, quantity = 1, quality = 1, itemID = itemID, t = at },
            where, batch)
    end
    Craft(from + 10, 70)
    local interior = Craft(from + 20, 71)
    Craft(from + 30, 72)
    Eq(J.Range(active, "workmanship", from + 20, from + 21)[1], interior, "the date index sees the batch product")
    Eq(Craft(from + 5, 71), interior, "the earlier completion updates the same occurrence")
    Eq(J.Range(active, "workmanship", from + 5, from + 6)[1], interior, "retiming refreshes the date index")
    Eq(#J.Range(active, "workmanship", from + 20, from + 21), 0, "the previous date window no longer sees the product")
end

T.Section("historical storage compacts without removing or moving observations")

local function HistoricalCompaction()
    local Storage = ns.JourneySegments
    local history, owner = Fresh()
    local raw = history.segments
    local firstAt = os.time({ year = 2025, month = 2, day = 4, hour = 12 })
    for i = 1, 1205 do
        local start = firstAt + math.floor((i - 1) / 60) * DAY + ((i - 1) % 60) * 30
        local seg = { kind = "stop", from = start, to = start + 20, mapID = MULGORE, levelFrom = 13, levelTo = 13,
            x = 0.301, y = 0.469, r = 24, sdx = 0.028, sdy = 0.055, rho = -0.3, seconds = 18,
            act = { combat = 11, questsIn = 2 }, subZone = "A; marked place", diaryRecordID = i }
        if i == 72 then
            seg.kind, seg.pts = "road", J.PackPoints({ 0.125, 0.151, 0.241, 0.266 })
        elseif i == 73 then
            seg.kind, seg.instanceID, seg.instanceType, seg.name = "dungeon", 43, "party", "Odd; Caverns"
        elseif i == 74 or i == 75 then
            seg.kind = i == 74 and "flight" or "boat"
            seg.mapID1, seg.x1, seg.y1, seg.mapID2, seg.x2, seg.y2 = MULGORE, 0.1, 0.2, BARRENS, 0.3, 0.4
            if i == 75 then seg.pts1, seg.pts2 = J.PackPoints({ 0.1, 0.2 }), J.PackPoints({ 0.3, 0.4 }) end
        elseif i == 150 then
            seg.subZone = "A name with\na line break"
        end
        raw[i] = i == 130 and seg or J.Pack(seg)
    end
    raw[131] = "an unrecognized saved row"
    local held = { index = #raw - 2 }
    history.open = { held = held }
    local cache = Storage.Read(history)
    local before = J.Size(history)
    local ctx = { now = firstAt + 40 * DAY, me = owner }
    local days = ns.JourneyDays.Build(history, ctx, { zones = {} })
    local work = Storage.PlanCompaction(history)
    Eq(work(), "more", "a longer history is staged across multiple turns")
    Eq(history.segments, raw, "a partially planned change leaves the saved route intact")
    local latest = { kind = "road", from = cache[#cache].to + 1, to = cache[#cache].to + 2,
        mapID = MULGORE, pts = "", diaryRecordID = 1206 }
    Storage.Append(history, latest)
    Eq(work(), "retry", "capture during a plan invalidates that plan")
    Eq(history.segments, raw, "an interrupted plan leaves the new observation intact")

    work = Storage.PlanCompaction(history)
    while work() == "more" do end
    Check(history.segments ~= raw and #history.segments < #raw, "history is saved in materially fewer entries")
    Check(J.Size(history) < before, "the replacement reduces saved bytes")
    Eq(Storage.Read(history), cache, "the current session keeps the same decoded history")
    Eq(held.index, #raw - 3, "the saved merge anchor remains a logical row index")
    Eq(history.segments[#history.segments - 1], raw[#raw - 1], "the previous live observation stays writable")
    Eq(history.segments[#history.segments], raw[#raw], "the newest live observation stays writable")
    local unstaged = history.segments
    work = Storage.PlanCompaction(history)
    while work and work() == "more" do end
    Eq(history.segments, unstaged, "repeating compaction is a no-op")

    local loaded = { segments = history.segments }
    local records = Storage.Read(loaded)
    Eq(#records, #cache, "the reloaded reader sees all understood observations")
    local same
    for i, seg in ipairs(records) do
        if J.Pack(seg) ~= J.Pack(cache[i]) then same = i; break end
    end
    Eq(same, nil, "reload retains every observation's fields and durable id")
    Eq(records[130], raw[130], "an old table record stays untouched")
    Check(history.segments[1]:sub(1, 1) == "@", "new blocks are represented as packed text")
    local after = ns.JourneyDays.Build(loaded, ctx, { zones = {} })
    Eq(#after.entries, #days.entries, "unkept days survive without a special keepsake")
    Eq(after.entries[1].outings[1].from, days.entries[1].outings[1].from, "the first outing retains its exact start")
    Eq(after.entries[1].outings[1].to, days.entries[1].outings[1].to, "the first outing retains its exact observed end")
    local located, map, x, y = J.At(loaded, firstAt + 5)
    Eq(located and located.from, firstAt, "the same timestamp opens the same observation")
    Eq(map, MULGORE, "the same timestamp keeps its mapped place")
    Eq(x, 0.301, "the point retains its horizontal coordinate")
    Eq(y, 0.469, "the point retains its vertical coordinate")
    Storage.RemoveLast(loaded)
    Eq(#Storage.Read(loaded), #cache - 1, "a mutable tail can still be shortened")
    Storage.Append(loaded, latest)
    Eq(#Storage.Read(loaded), #cache, "capture can append after compaction and reload")

    local malformed = { segments = { "@3\n" .. raw[1] .. "\nan invalid row\n" .. raw[2] } }
    Eq(#Storage.Read(malformed), 2, "one malformed observation cannot hide its neighbours")
    Check(not Storage.HasMutableTail(malformed, 1), "capture cannot take an archived observation back")

    local live = Fresh()
    for i = 1, 127 do live.segments[i] = raw[i] end
    local t = firstAt + 40 * DAY
    local function Stop()
        for _ = 1, 50 do
            J.Feed(live, { t = t, wx = 1000, wy = 1000, x = 0.2, y = 0.3, mapID = MULGORE, inst = 1, level = 13 })
            t = t + 5
        end
        J.Settle(live)
    end
    Stop()
    local count = #Storage.Read(live)
    local previous = Storage.Read(live)[count]
    work = Storage.PlanCompaction(live)
    while work() == "more" do end
    Check(#live.segments < count, "the active route now has a compact historical prefix")
    Stop()
    local both = Storage.Read(live)
    Eq(#both, count, "capture still merges another stop at a recent saved location")
    Eq(both[count].from, previous.from, "the merged stop keeps the earlier observed start")
    Eq(both[count].diaryRecordID, previous.diaryRecordID, "the merged stop keeps its durable source identity")
    Check(both[count].to > previous.to, "the merged stop includes the new observations")

    local alt = Fresh()
    alt.segments = { raw[1], raw[2], raw[3], raw[4], raw[5] }
    local uncompressed = alt.segments
    ns.SetSetting("keepRoute", false)
    mock.inCombat = true
    mock.fire("PLAYER_LOGIN")
    mock.RunTimers()
    Eq(alt.segments, uncompressed, "packing waits for combat to finish")
    mock.inCombat = false
    for _ = 1, 150 do
        if alt.segments ~= uncompressed then break end
        mock.RunTimers()
    end
    Eq(#alt.segments, 3, "login compacts an alt's route independently of the current capture preference")
    Eq(#Storage.Read(alt), 5, "the alt's observations remain intact")

    local erased = Fresh()
    erased.segments = { raw[1], raw[2], raw[3], raw[4] }
    local erasedRows = erased.segments
    Storage.CompactHistory(ns.history.journey)
    ns.WipeData()
    mock.RunTimers()
    mock.RunTimers()
    Eq(erased.segments, erasedRows, "a pending packing job cannot write into an erased book")
end
HistoricalCompaction()
