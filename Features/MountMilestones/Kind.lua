local _, ns = ...
local Journey = ns.Journey
local Mounts = { list = "mountMilestones" }
ns.MountMilestones = Mounts

-- Keep the two riding ranks, the first observed ride and the first confirmed
-- collection addition with the diary that was open when they happened.
Journey.RegisterList(Mounts.list, { retain = true })
ns.JourneyRecap.RegisterMoment("mount-milestones", { order = 63, list = Mounts.list, readingOnly = true,
    searchTerms = function(record, add) add(record.name) end })

function Mounts.Record(journey, kind, spellID)
    for _, record in ipairs(Journey.List(journey, Mounts.list)) do
        if record.kind == kind and (not spellID or record.spellID == spellID)
            and not (record.custom or record.customOf or record.inserted) then
            return record
        end
    end
end
