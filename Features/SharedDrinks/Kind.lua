-- Keep one fact per verified companion so the history can forget one
-- person without losing the other people at the gathering.
local _, ns = ...
local Journey = ns.Journey
local Drinks = { list = "sharedDrinks", row = "shared_drink", repeatWindow = 5 * 60 }
ns.SharedDrinks = Drinks

local function Remove(journey, matches)
    local records = Journey.List(journey, Drinks.list)
    for i = #records, 1, -1 do
        if matches(records[i]) then table.remove(records, i) end
    end
end

Drinks.history = Journey.RegisterList(Drinks.list, {
    cap = 160,
    forget = function(journey, guid)
        Remove(journey, function(record) return not guid or record.guid == guid end)
    end,
    prune = function(journey, now)
        local cutoff = ns.Cutoff(now)
        Remove(journey, function(record)
            return record.t < cutoff and not ns.Diary.IsDiary(record.guid)
        end)
    end,
})

ns.JourneyRecap.RegisterMoment("shared_drink", { order = 27, list = Drinks.list, readingOnly = true })

function Drinks.SamePlace(a, b)
    if a.mapID ~= b.mapID or a.subZone ~= b.subZone then return false end
    if a.x and a.y and b.x and b.y then
        return math.abs(a.x - b.x) <= 0.002 and math.abs(a.y - b.y) <= 0.002
    end
    return a.subZone ~= nil
end

function Drinks.Save(journey, guid, gathering, where)
    local now = ns.Now()
    local rows = ns.Interactions.For(guid) or {}
    for i = #rows, 1, -1 do
        local row = rows[i]
        if row.type == Drinks.row and row.me == ns.ownGUID then
            if row.time <= now and now - row.time < Drinks.repeatWindow and Drinks.SamePlace(row, where) then
                return
            end
            break
        end
    end
    local at = gathering.at or now
    local record = Journey.Append(journey, Drinks.list, {
        t = at, confirmedAt = now, guid = guid, gathering = gathering.id, subZone = where.subZone, zone = where.zone,
    }, Journey.Spot(where, true))
    gathering.at, gathering.id = at, gathering.id or record.diaryRecordID
    ns.Interactions.Add(guid, Drinks.row, {
        time = at, where = where, session = false,
        context = { id = record.diaryRecordID, gathering = gathering.id },
    })
end
