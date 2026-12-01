-- Public-event announcements describe what the character heard. A personal
-- hand-in adds what they did only when the quest has an event-specific sort.
local _, ns = ...
local Journey, Text, L, Fmt = ns.Journey, ns.UI.JourneyText, ns.L, ns.Fmt
local QUESTS = "questEpisodes"

-- QuestSort ID from the Forever quest data. A generic seasonal sort does
-- not identify an event, even when an announcement was recently heard.
local WORDS = { [-364] = L["I turned in “%s” for the Darkmoon Faire."] }

ns.On("SD_OWN_QUEST_HAND_IN_RECORDED", function(_, journey, record)
    if ns.dbReadOnly or Journey.Kept() ~= journey or record.state ~= "turnedIn" then return end
    local sort = ns.QuestieBridge.QuestSort(record.questID)
    if not sort or not WORDS[sort] then return end
    record.eventQuestSort = sort
    Journey.Revise(journey, QUESTS, record)
end)

Text.RegisterLines("world-participation", { at = 83.5, lines = function() end,
    episodes = Text.RecordEpisodes(QUESTS, 50, function(record)
        local words = WORDS[record.eventQuestSort]
        if not words or record.state ~= "turnedIn" or record.custom or record.customOf or record.inserted then return end
        local title = Text.Written(record.title)
        if title == "" then return end
        local line = Fmt(words, title)
        local claim = Text.Narrative.Claim("quest.event-hand-in", "recorded-event-quest-sort", record.t, line,
            { { record = record, fields = { "t", "questID", "cycle", "title", "state", "eventQuestSort" } } },
            { quest = record.questID, cycle = record.cycle, questSort = record.eventQuestSort })
        -- Use the ordinary quest's story ID and source. The event version
        -- can lead on a quiet hand-in; richer quest beats retain priority.
        return { id = ("quest:%s:%s"):format(record.questID, record.cycle), text = line, title = title,
            claims = { claim } }
    end),
})
