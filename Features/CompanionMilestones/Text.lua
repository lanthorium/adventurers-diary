local _, ns = ...
local Text, L, Fmt = ns.UI.JourneyText, ns.L, ns.Fmt

Text.RegisterLines("companion-milestones", { at = 63.5, lines = function() end,
    episodes = Text.RecordEpisodes(ns.CompanionMilestones.list, 57, function(record)
        local name = Text.Written(record.name)
        if name == "" then return end
        local words = Fmt(L["My pet collection was empty when %s joined it."], name)
        return { text = words, title = name, claims = {
            Text.Narrative.Claim("companions.first-collection-pet", "collection-first", record.t, words,
                { { record = record, fields = { "t", "name", "speciesID" } } }),
        } }
    end),
})
