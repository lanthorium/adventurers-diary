-- A small favor records a confirmed personal cast on one other player.
local _, ns = ...
local Journey = ns.Journey
local Favors = { list = "smallFavors", unendingBreath = 5697 }
ns.SmallFavors = Favors

local function Remove(journey, matches)
    local records = Journey.List(journey, Favors.list)
    for i = #records, 1, -1 do
        if matches(records[i]) then table.remove(records, i) end
    end
end

Journey.RegisterList(Favors.list, { cap = 160,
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
ns.JourneyRecap.RegisterMoment("small-favor", { order = 27.5, list = Favors.list, readingOnly = true })

function Favors.Save(journey, guid, spellID, name, where)
    local now = ns.Now()
    for _, record in ipairs(Journey.Range(journey, Favors.list, ns.DayStart(now), now + 1)) do
        if record.guid == guid and record.spellID == spellID then return end
    end
    return Journey.Append(journey, Favors.list, { t = now, guid = guid, spellID = spellID,
        name = name, subZone = where.subZone, zone = where.zone }, where)
end
