local _, ns = ...
local Progression, Text = ns.ProgressionMilestones, ns.UI.JourneyText
local L, Fmt = ns.L, ns.Fmt

local function Rank(value)
    if type(value) == "number" and value >= 0 and value < math.huge and value % 1 == 0 then return value end
end

Text.RegisterLines("progression-milestones", { at = 64.5, lines = function() end,
    episodes = Text.RecordEpisodes(Progression.list, 59, function(record)
        local words, title, predicate, fields
        if record.kind == "rank" then
            local rank, before = Rank(record.rank), Rank(record.before)
            if not rank then return end
            title = Fmt(L["PvP rank %d"], rank)
            local promoted = before and before < rank
            if promoted and before > 0 and rank - before > 1 then
                words = Fmt(L["My PvP rank rose from %1$d to %2$d."], before, rank)
            else
                words = Fmt(promoted and L["I was promoted to PvP rank %d."] or L["I reached PvP rank %d."], rank)
            end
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
