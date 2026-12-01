-- Personal, standard faction standings observed in the current outing.
-- The capture baseline lives in memory, so loading a diary never reads
-- its old standing as a new achievement.
local _, ns = ...
local Journey = ns.Journey
local Reputation = {}
ns.Reputation = Reputation

local HISTORY = "reputationChanges"
Journey.RegisterList(HISTORY, { cap = 128 })
Reputation.points = "reputationPoints"
Reputation.pointHistory = Journey.RegisterList(Reputation.points, { cap = 512, historyLabel = ns.L["Reputation"] })

function Reputation.RecordPoints(j, title, delta, factionID)
    return Journey.Append(j, Reputation.points, { title = title, delta = delta, factionID = factionID })
end

function Reputation.Record(j, previous, current)
    return Journey.Append(j, HISTORY, { factionID = current.id, title = current.title,
        before = previous.reaction, after = current.reaction, observedSince = previous.at, t = current.at })
end

local function SearchTerms(record, add) add(record.title) end
ns.JourneyRecap.RegisterMoment("reputation", { order = 59, list = HISTORY, readingOnly = true, searchTerms = SearchTerms })
ns.JourneyRecap.RegisterMoment("reputation-points", { order = 59.1, list = Reputation.points, readingOnly = true,
    searchTerms = SearchTerms })
