local _, ns = ...
local Learning = ns.ClassLearning
local Text = ns.UI.JourneyText
local L, Fmt = ns.L, ns.Fmt
local Narrative = Text.Narrative
local KIND = "class-learning"

Text.RegisterLines(KIND, { at = 62, lines = function() end,
    episodes = Text.RecordEpisodes(Learning.list, 61, function(record, entry, journey)
        local name = Text.Written(record.name)
        if name == "" then return end

        local words, predicate, fields, continuation
        if record.kind == "learn" then
            words = Fmt(L["I learned %s."], name)
            predicate, fields = "ability.learned", { "t", "spellID", "name", "kind" }
        elseif record.kind == "dive" then
            words = Fmt(L["I cast %s on myself. It was still active underwater."], name)
            continuation = L["I cast it on myself, and it was still active underwater."]
            predicate, fields = "ability.cast-before-diving", { "t", "castAt", "spellID", "name", "kind", "lessonID" }
        elseif record.kind == "swim-in-form" then
            words = Fmt(L["I took %s and swam underwater."], name)
            continuation = L["I took that form and swam underwater."]
            predicate, fields = "ability.swam-in-form", { "t", "castAt", "spellID", "name", "kind", "lessonID" }
        elseif record.kind == "teleport" then
            local destination = Text.Written(record.destination)
            if destination == "" then return end
            words = Fmt(L["I teleported to %s."], destination)
            continuation = Fmt(L["I used it to reach %s."], destination)
            predicate, fields = "ability.teleported",
                { "t", "castAt", "spellID", "originMapID", "destinationMapID", "destination", "kind", "lessonID" }
        else
            return
        end

        local source = { record = record, fields = fields }
        local subject = { spellID = record.spellID }
        local claim = Narrative.Claim(predicate, record.kind, record.t, words, { source }, subject)
        local beat = { text = words, title = name, claims = { claim } }
        if continuation and record.lessonID then
            local lesson = Learning.Records(journey, record.spellID)
            if lesson and lesson.diaryRecordID == record.lessonID and not lesson.inserted then
                if lesson.t < entry.from then
                    Text.LinkEarlier(beat, journey, Learning.list, lesson, record.t, L["Read the earlier outing"])
                elseif type(record.castAt) == "number" and lesson.t < record.castAt then
                    beat.follow = function(previous)
                        local opening = previous.claims and previous.claims[1]
                        if beat.manuallyChosen or previous.manuallyChosen or previous.kind ~= KIND
                            or #previous.records ~= 1 or previous.records[1] ~= lesson
                            or not opening or opening.words ~= previous.text then return end

                        local scene, unit = previous.text .. " " .. continuation, {}
                        -- A later note or repair must keep the reference with the named lesson.
                        local intro = Narrative.Claim(opening.predicate, opening.form, opening.at,
                            scene, opening.sources, opening.arguments, unit)
                        local use = Narrative.Claim(predicate, record.kind, record.t,
                            scene, { source, opening.sources[1] }, subject, unit)
                        return scene, "", nil, nil, { intro, use }
                    end
                end
            end
        end
        return beat
    end),
})
