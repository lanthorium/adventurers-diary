-- Dated milestones for a permanent class ability learned while recording
-- and a later use with an independently observed context.
local _, ns = ...
local Journey = ns.Journey
local Learning = { list = "classAbilities" }
ns.ClassLearning = Learning

-- Begin with one exact cast and aura pair. Other abilities need their own
-- observable use context before they can be added to this feature.
Learning.divingSpell = { WARLOCK = 5697 }

Journey.RegisterList(Learning.list, { cap = 32 })
ns.JourneyRecap.RegisterMoment("class-learning", { order = 62, list = Learning.list, readingOnly = true,
    searchTerms = function(record, add) add(record.name) end })

function Learning.Records(journey, spellID)
    local lesson, use
    for _, record in ipairs(Journey.List(journey, Learning.list)) do
        if record.spellID == spellID then
            if record.kind == "learn" then lesson = record end
            if record.kind == "dive" then use = record end
        end
    end
    return lesson, use
end
