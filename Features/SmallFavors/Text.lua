local _, ns = ...
local Favors, Text = ns.SmallFavors, ns.UI.JourneyText
local L, Fmt = ns.L, ns.Fmt
local KEY, SAME_STOP_WINDOW = "small-favor", 90

local function Claim(record, words, unit)
    return Text.Narrative.Claim("social.cast-favor", "confirmed-targeted-aura", record.t, words,
        { { record = record, fields = { "t", "guid", "spellID", "name", "mapID", "subZone" } } },
        { recipient = record.guid, spellID = record.spellID }, unit)
end

Text.RegisterLines(KEY, { at = 71.3, lines = function() end,
    episodes = Text.RecordEpisodes(Favors.list, 61, function(record, entry, journey)
        local person, name = Text.Who(record.guid), Text.Written(record.name)
        if not person or name == "" then return end
        local words = Fmt(L["I gave %2$s %1$s."], name, Text.Written(person))
        local beat = { text = words, title = name, actors = { [record.guid] = true }, claims = { Claim(record, words) },
            gestureRecipient = record.guid }
        beat.follow = function(previous)
            local first = previous.kind == KEY and previous.records[1]
            if not first or first.guid == record.guid or not record.spellID or first.spellID ~= record.spellID
                or first.name ~= record.name or first.t >= record.t or record.t - first.t > SAME_STOP_WINDOW
                or previous.manuallyChosen or beat.manuallyChosen
                or not Text.Narrative.RecordedStop(journey, first, first.t, record, record.t)
                or #ns.JournalMemories.EncounterNotes(entry.me or ns.ownGUID, first.t, record.t + 1) > 0 then return end
            local earlier = Text.Who(first.guid)
            if not earlier or earlier == person then return end
            local names = Text.List({ Text.Written(earlier), Text.Written(person) })
            local combined = Fmt(L["I gave %2$s %1$s."], name, names)
            local unit = {}
            return combined, "", nil, nil, { Claim(first, combined, unit), Claim(record, combined, unit) }
        end
        return beat
    end),
})
