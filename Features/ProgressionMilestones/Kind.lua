local _, ns = ...
local Journey = ns.Journey
local Progression = { list = "progressionMilestones" }
ns.ProgressionMilestones = Progression

-- A PvP promotion or a Legacy challenge won by this character belongs to
-- the outing in which it was observed and survives diary compaction.
Journey.RegisterList(Progression.list, { retain = true })
ns.JourneyRecap.RegisterMoment("progression-milestones", { order = 64.5, list = Progression.list, readingOnly = true,
    searchTerms = function(record, add) add(record.name) end })

function Progression.HasChallenge(journey, id)
    for _, record in ipairs(Journey.List(journey, Progression.list)) do
        if record.kind == "legacy" and record.achievementID == id
            and not (record.custom or record.customOf or record.inserted) then return true end
    end
    return false
end
