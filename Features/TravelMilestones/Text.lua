local _, ns = ...
local Travel, Text, L, Fmt = ns.TravelMilestones, ns.UI.JourneyText, ns.L, ns.Fmt

local stories = {
    flight = { template = L["%s was now on my flight map."], source = "flight-path-unlocked",
        fields = { "t", "kind", "name", "nodeID", "mapID" } },
    bind = { template = L["I bound my Hearthstone to %s."], source = "hearthstone-bound",
        fields = { "t", "kind", "name", "mapID" } },
    ["return"] = { template = L["I used my Hearthstone to return to %s."], source = "hearthstone-arrival",
        fields = { "t", "kind", "name", "bindID", "spellID", "mapID" } },
}

local KEY = "travel-milestones"

Text.RegisterLines(KEY, { at = 64, lines = function() end,
    episodes = Text.RecordEpisodes(Travel.list, 57, function(record, entry)
        local spec, name = stories[record.kind], Text.Written(record.name)
        if not spec or name == "" then return end
        local words = Fmt(spec.template, name)
        local beat = { text = words, title = name, claims = {
            Text.Narrative.Claim("travel." .. spec.source, spec.source, record.t, words,
                { { record = record, fields = spec.fields } }),
        } }
        if entry.kind == "day" and record.kind == "return" and record.mapID then
            local arrival = { mapID = record.mapID, t = record.t, transport = true }
            beat.transferFromHearth = function(trip)
                if record.mapID == trip.mapID1 and Text.UninterruptedArrival(entry, arrival, trip.from) then return name end
            end
        end
        if entry.kind == "day" and record.kind == "return" and ns.JourneyID(record.bindID) then
            beat.follow = function(previous)
                local bind = previous.kind == KEY and previous.records[1]
                if not bind or bind.kind ~= "bind" or bind.diaryRecordID ~= record.bindID or bind.name ~= record.name
                    or bind.t >= record.t or previous.manuallyChosen or beat.manuallyChosen
                    or #ns.JournalMemories.EncounterNotes(entry.me or ns.ownGUID, bind.t, record.t + 1) > 0 then return end
                local continuation = L["Later, I used it to get back there."]
                local claim = Text.Narrative.Claim("travel." .. spec.source, "return-to-recorded-binding", record.t, continuation,
                    { { record = record, fields = spec.fields }, { record = bind, fields = stories.bind.fields } })
                return continuation, nil, nil, nil, { claim }
            end
        end
        return beat
    end),
})
