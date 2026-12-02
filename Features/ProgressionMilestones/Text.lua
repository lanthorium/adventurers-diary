local _, ns = ...
local Progression, Text = ns.ProgressionMilestones, ns.UI.JourneyText
local L, Fmt = ns.L, ns.Fmt

Text.RegisterLines("progression-milestones", { at = 64.5, lines = function() end,
    episodes = Text.RecordEpisodes(Progression.list, 59, function(record)
        local words, title, predicate, fields
        if record.kind == "rank" and type(record.rank) == "number" then
            title = Fmt(L["PvP rank %d"], record.rank)
            local promoted = type(record.before) == "number" and record.before < record.rank
            words = Fmt(promoted and L["I was promoted to PvP rank %d."] or L["I reached PvP rank %d."], record.rank)
            predicate, fields = "progression.pvp-promotion", { "t", "kind", "factionID", "before", "rank" }
        elseif record.kind == "legacy" then
            title = Text.Written(record.name)
            if title == "" then return end
            words = Fmt(L["I completed the Legacy challenge “%s”."], title)
            predicate, fields = "progression.legacy-challenge", { "t", "kind", "achievementID", "categoryID", "name" }
        else
            return
        end
        return { text = words, title = title, claims = {
            Text.Narrative.Claim(predicate, record.kind, record.t, words, { { record = record, fields = fields } }),
        } }
    end),
})
