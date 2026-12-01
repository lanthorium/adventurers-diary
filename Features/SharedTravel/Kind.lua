-- One fact per companion, joined by the first fact's ID for that trip.
local _, ns = ...
local Journey = ns.Journey
local Travel = { list = "sharedTravel", row = "shared_travel" }
ns.SharedTravel = Travel

local function Remove(journey, matches)
    local records = Journey.List(journey, Travel.list)
    for i = #records, 1, -1 do
        if matches(records[i]) then table.remove(records, i) end
    end
end

Travel.history = Journey.RegisterList(Travel.list, {
    cap = 200,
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
ns.JourneyRecap.RegisterMoment(Travel.row, { order = 28.5, list = Travel.list, readingOnly = true })

function Travel.Save(journey, mode, at, companions)
    local ids = {}
    for guid in pairs(companions) do ids[#ids + 1] = guid end
    table.sort(ids)

    local gathering
    -- Transport is dated at landing and a follow at confirmation. Keep
    -- these memories without a map pin for the companion.
    local where = {}
    for _, guid in ipairs(ids) do
        local proof = companions[guid]
        if proof.lastAt <= at then
            local record = Journey.Append(journey, Travel.list, { t = at, guid = guid, kind = mode,
                seenFrom = proof.firstAt, seenTo = proof.lastAt, gathering = gathering }, where)
            gathering = gathering or record.diaryRecordID
            ns.Interactions.Add(guid, Travel.row, { time = at, where = where,
                context = { kind = mode, id = gathering, source = record.diaryRecordID } })
        end
    end
end
