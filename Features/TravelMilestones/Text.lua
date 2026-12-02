local _, ns = ...
local Travel, Text, L, Fmt = ns.TravelMilestones, ns.UI.JourneyText, ns.L, ns.Fmt

local stories = {
    flight = { template = L["I learned a new flight path at %s."], source = "flight-path-unlocked",
        fields = { "t", "kind", "name", "nodeID", "mapID" } },
    bind = { template = L["My Hearthstone would now take me back to %s."], source = "hearthstone-bound",
        fields = { "t", "kind", "name", "mapID" } },
    ["return"] = { template = L["I went back to %s with my Hearthstone."], source = "hearthstone-arrival",
        fields = { "t", "kind", "name", "bindID", "spellID", "mapID" } },
}

Text.RegisterLines("travel-milestones", { at = 64, lines = function() end,
    episodes = Text.RecordEpisodes(Travel.list, 57, function(record)
        local spec, name = stories[record.kind], Text.Written(record.name)
        if not spec or name == "" then return end
        local words = Fmt(spec.template, name)
        return { text = words, title = name, claims = {
            Text.Narrative.Claim("travel." .. spec.source, spec.source, record.t, words,
                { { record = record, fields = spec.fields } }),
        } }
    end),
})
