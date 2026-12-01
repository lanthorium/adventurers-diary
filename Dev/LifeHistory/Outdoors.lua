-- Read retained routes and objective lifecycles. Close timestamps alone
-- do not connect separate quests or turn an arrival into a motive.
local _, ns = ...
local History, Journey = ns.LifeHistory, ns.Journey
local L, Fmt = ns.L, ns.Fmt

local QUEST = {
    accepted = L["I took on “%s”."],
    objectivesMet = L["I finished the objectives for “%s”."],
    turnedIn = L["I turned in “%s”."],
    unknown = L["The diary did not see how “%s” ended."],
}

local function Written(text)
    return ns.UI.JourneyText.Written(text)
end

local function Name(text)
    text = ns.Plain(text)
    return type(text) == "string" and text ~= "" and text or nil
end

History.RegisterKind("quest-step", function(fact)
    local state, title = fact.data.state, fact.data.title
    return QUEST[state] and type(title) == "string" and Fmt(QUEST[state], Written(title))
end)

History.RegisterKind("travel-arrival", function(fact)
    local name = fact.data.destination
    if not name then return end
    return Fmt(fact.data.kind == "flight" and L["I flew to %s."] or L["I took a boat to %s."], Written(name))
end)

History.RegisterKind("player-note", function(fact)
    return type(fact.data.note) == "string" and Written(fact.data.note)
end)

History.RegisterSource(function(owner, emit)
    local journey = Journey.For(owner)
    if journey then
        for _, record in ipairs(Journey.List(journey, "questEpisodes")) do
            local source = ns.JourneyID(record.diaryRecordID)
            local quest, cycle = ns.JourneyID(record.questID), ns.JourneyID(record.cycle)
            local title = Name(record.title)
            if source and quest and cycle and title and QUEST[record.state] then
                local key = ("quest:%.0f:%.0f"):format(quest, cycle)
                local id = ("quest-step:%.0f"):format(source)
                local places = History.Place(record.mapID)
                emit({ id = id, source = id, kind = "quest-step", owner = owner,
                    experience = key, title = Written(title), scene = key, at = record.t, sequence = source,
                    places = places, data = { state = record.state, title = title } })
            end
        end
        for _, segment in ipairs(Journey.All(journey)) do
            local key = ns.JourneyID(segment.diaryRecordID)
            if key and (segment.kind == "flight" or segment.kind == "boat") then
                local places, destination = History.Place(segment.mapID2)
                if destination then
                    local startPlaces = History.Place(segment.mapID1)
                    for map, label in pairs(startPlaces) do places[map] = label end
                    local id = ("travel:%.0f"):format(key)
                    emit({ id = id, source = id, kind = "travel-arrival", owner = owner,
                        experience = id, title = Written(destination), scene = id, at = segment.to,
                        places = places, data = { kind = segment.kind, destination = destination } })
                end
            end
        end
    end
    for _, record in ipairs(ns.JournalMemories.EncounterNotes(owner)) do
        local key, written = ns.JourneyID(record.id), Name(record.note)
        if key and written then
            local id = ("note:%.0f"):format(key)
            emit({ id = id, source = id, kind = "player-note", owner = owner, experience = id,
                attachTo = Name(record.ref), title = L["My note"], scene = id, heading = L["My note"],
                at = record.at, places = History.Place(record.mapID), data = { note = written } })
        end
    end
end)
