local _, ns = ...
local Mounts = ns.MountMilestones
local Text = ns.UI.JourneyText
local L, Fmt = ns.L, ns.Fmt

Text.RegisterLines("mount-milestones", { at = 63, lines = function() end,
    episodes = Text.RecordEpisodes(Mounts.list, 57, function(record)
        local name = Text.Written(record.name)
        if name == "" then return end

        local words, predicate, fields
        if record.kind == "learn" then
            words = Fmt(L["I learned %s."], name)
            predicate, fields = "riding.learned", { "t", "kind", "spellID", "name" }
        elseif record.kind == "ride" then
            words = Fmt(L["I rode %s."], name)
            predicate, fields = "riding.observed", { "t", "kind", "mountID", "name" }
        else
            return
        end

        return { text = words, title = name, claims = {
            Text.Narrative.Claim(predicate, record.kind, record.t, words, { { record = record, fields = fields } }),
        } }
    end),
})
