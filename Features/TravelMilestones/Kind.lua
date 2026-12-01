local _, ns = ...
local Journey = ns.Journey
local Travel = { list = "travelMilestones" }
ns.TravelMilestones = Travel

-- A bind is an occurrence, even if a character later sets home to the same
-- place again. The subsequent return refers to that exact saved binding.
Journey.RegisterList(Travel.list, { retain = true })
ns.JourneyRecap.RegisterMoment("travel-milestones", { order = 64, list = Travel.list, readingOnly = true,
    searchTerms = function(record, add) add(record.name) end })

function Travel.Find(journey, kind, field, value)
    local rows = Journey.List(journey, Travel.list)
    for i = #rows, 1, -1 do
        local row = rows[i]
        if row.kind == kind and (not field or row[field] == value)
            and not (row.custom or row.customOf or row.inserted) then return row end
    end
end
