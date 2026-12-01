local _, ns = ...
local Learning = ns.ClassLearning
local Text = ns.UI.JourneyText
local L, Fmt = ns.L, ns.Fmt

Text.RegisterLines("class-learning", { at = 62, lines = function() end,
    episodes = Text.RecordEpisodes(Learning.list, 61, function(record, entry, journey)
        local name = Text.Written(record.name)
        if name == "" then return end

        local words, predicate, fields
        if record.kind == "learn" then
            words = Fmt(L["I learned %s."], name)
            predicate, fields = "ability.learned", { "t", "spellID", "name", "kind" }
        elseif record.kind == "dive" then
            words = Fmt(L["I cast %s on myself before diving."], name)
            predicate, fields = "ability.cast-before-diving", { "t", "castAt", "spellID", "name", "kind" }
        elseif record.kind == "swim-in-form" then
            words = Fmt(L["I swam underwater in %s."], name)
            predicate, fields = "ability.swam-in-form", { "t", "castAt", "spellID", "name", "kind" }
        elseif record.kind == "teleport" then
            local destination = Text.Written(record.destination)
            if destination == "" then return end
            words = Fmt(L["I teleported myself to %s."], destination)
            predicate, fields = "ability.teleported",
                { "t", "castAt", "spellID", "originMapID", "destinationMapID", "destination", "kind" }
        else
            return
        end

        local beat = { text = words, title = name, claims = {
            Text.Narrative.Claim(predicate, record.kind, record.t, words, { { record = record, fields = fields } },
                { spellID = record.spellID }),
        } }
        if record.kind ~= "learn" then
            local lesson = Learning.Records(journey, record.spellID)
            if lesson and lesson.diaryRecordID == record.lessonID and not lesson.custom
                and lesson.t < entry.from then
                Text.LinkEarlier(beat, journey, Learning.list, lesson, record.t, L["Read the earlier outing"])
            end
        end
        return beat
    end),
})
