-- Where you see the people in your diary, as a coarse heat map per map.
--
-- Each diary entry's character record carries heat[mapID][cell] = count on a
-- GRID x GRID grid of the map (50 x 50: a cell is roughly 100 yards on a
-- zone the size of Mulgore). A count is added every time "last seen" reads
-- the location again (Characters.Seen, at most once per 15 seconds per
-- person), so time spent near someone -- questing together, a grouped friend
-- checked every 30 seconds -- builds up heat, and a passing sighting leaves a
-- dot.
--
-- Someone is usually added after you met them, so adding them folds in the
-- sightings already kept of them (Heat.Backfill): one count where each row
-- began, the zone-hour's first position (SIG-4). `record.heatFrom` is when
-- that was last done, or when they left the diary: rows from before it are
-- counted already, live or folded in, and are not counted twice.
--
-- Deliberately coarse and unordered: no timestamps, no routes, only counts.
-- The position is the user's own, as everywhere else in the addon. Instances
-- have no coordinates (ns.Where), so they never appear here.

local addonName, ns = ...

local Heat = {}
ns.Heat = Heat

Heat.GRID = 50

local function Cell(x, y)
    local grid = Heat.GRID
    local col = math.max(0, math.min(grid - 1, math.floor(x * grid)))
    local row = math.max(0, math.min(grid - 1, math.floor(y * grid)))
    return row * grid + col
end

function Heat.Add(record, where)
    if not (record and where and where.mapID and where.x and where.y) then return end

    record.heat = record.heat or {}
    local map = record.heat[where.mapID]
    if not map then
        map = {}
        record.heat[where.mapID] = map
    end

    local cell = Cell(where.x, where.y)
    map[cell] = (map[cell] or 0) + 1
end

-- Folds `guid`'s sighting rows from before `before` into their heat, the
-- ones since record.heatFrom only. Returns how many were added.
function Heat.Backfill(guid, before)
    local record = ns.Characters.Get(guid)
    if not (record and before) then return 0 end
    local from, added = record.heatFrom or -math.huge, 0
    for _, row in ipairs(ns.Sightings.For(guid)) do
        if row.time and row.time >= from and row.time < before and row.mapID and row.x and row.y then
            Heat.Add(record, row)
            added = added + 1
        end
    end
    record.heatFrom = math.max(from, before)
    return added
end

-- The records a view covers: one person, or everyone in the diary (guid nil).
local function Records(guid)
    local list = {}
    if guid then
        local record = ns.Characters.Get(guid)
        if record then list[1] = record end
    else
        for diaryGUID in ns.Diary.Each() do
            local record = ns.Characters.Get(diaryGUID)
            if record then list[#list + 1] = record end
        end
    end
    return list
end

-- Every map with heat, most-visited first: { { mapID, total }, ... }.
function Heat.Maps(guid)
    local totals = {}
    local records = Records(guid)
    for i = 1, #records do
        for mapID, cells in pairs(records[i].heat or {}) do
            for _, count in pairs(cells) do
                totals[mapID] = (totals[mapID] or 0) + count
            end
        end
    end

    local list = {}
    for mapID, total in pairs(totals) do
        list[#list + 1] = { mapID = mapID, total = total }
    end
    table.sort(list, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
        return a.mapID < b.mapID
    end)
    return list
end

-- One map's cells and total, summed across the records.
function Heat.Cells(guid, mapID)
    local cells, total = {}, 0
    local records = Records(guid)
    for i = 1, #records do
        local map = records[i].heat and records[i].heat[mapID]
        if map then
            for cell, count in pairs(map) do
                cells[cell] = (cells[cell] or 0) + count
                total = total + count
            end
        end
    end
    return cells, total
end
