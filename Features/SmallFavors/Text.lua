local _, ns = ...
local Favors, Text = ns.SmallFavors, ns.UI.JourneyText
local L, Fmt = ns.L, ns.Fmt

Text.RegisterLines("small-favor", { at = 71.3, lines = function() end,
    episodes = Text.RecordEpisodes(Favors.list, 61, function(record)
        local person, name = Text.Who(record.guid), Text.Written(record.name)
        if not person or name == "" then return end
        local words = Fmt(L["I cast %1$s on %2$s."], name, Text.Written(person))
        local claim = Text.Narrative.Claim("social.cast-favor", "confirmed-targeted-aura", record.t, words,
            { { record = record, fields = { "t", "guid", "spellID", "name" } } },
            { recipient = record.guid, spellID = record.spellID })
        return { text = words, title = name, actors = { [record.guid] = true }, claims = { claim } }
    end),
})
