local _, ns = ...
local Companions = { list = "companionMilestones" }
ns.CompanionMilestones = Companions

ns.Journey.RegisterList(Companions.list, { retain = true })
ns.JourneyRecap.RegisterMoment("companion-milestones", { order = 63.5, list = Companions.list, readingOnly = true,
    searchTerms = function(record, add) add(record.name) end })

ns.Milestones.RegisterList(Companions.list, ns.L["Companions"], function(record)
    local name = ns.Diary.Clean(record.name, 160)
    if name then return ns.Fmt(ns.L["%s joined an empty pet collection"], name) end
end)
