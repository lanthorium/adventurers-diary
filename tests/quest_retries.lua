local T = ...
local mock, Eq, Check = T.mock, T.Eq, T.Check
local ns = T.Boot()
local start = os.time({ year = 2026, month = 11, day = 14, hour = 12 })
mock.now, mock.mapID = start, 1412
local journey = ns.Journey.Begin(ns.ownGUID, start, 10, mock.mapID)
local id, title = 91571, "The Road to Flint Hollow"
local failed = {}
local questLog = setmetatable({}, { __index = C_QuestLog })
_G.C_QuestLog = questLog
questLog.IsFailed = function(questID) return failed[questID] end
questLog.GetTitleForQuestID = function(questID) return questID == id and title or "A Timed Delivery" end
ns.Fire("SD_WORLD_SETTLED")

local function InLog(questID, state, have)
    failed[questID] = state
    local objective = have and { type = "item", text = "Road Supplies", numFulfilled = have,
        numRequired = 2, finished = have == 2 }
    mock.quests = { { questID = questID, title = C_QuestLog.GetTitleForQuestID(questID),
        objectives = objective and { objective } } }
end

local function Update(seconds)
    mock.now = mock.now + (seconds or 10)
    mock.fire("QUEST_LOG_UPDATE")
    mock.RunTimers()
end

local function Last(state, questID)
    local found, count = nil, 0
    for _, row in ipairs(ns.Journey.List(journey, "questEpisodes")) do
        if row.questID == (questID or id) and row.state == state then found, count = row, count + 1 end
    end
    return found, count
end

local function Reload()
    mock.fire("PLAYER_LEAVING_WORLD")
    ns.InitDB()
    mock.fire("PLAYER_ENTERING_WORLD", false, true)
    ns.Fire("SD_WORLD_SETTLED")
end

T.Section("confirmed failure, repeated log reads and two observed retries")
InLog(id, false)
mock.fire("QUEST_ACCEPTED", id)
local attempt = Last("accepted")
InLog(id, true)
Update()
local failure = Last("failed")
Check(failure, "readable transition to failure is a quest outcome")
Eq(failure.cycle, attempt.cycle, "failure closes the accepted attempt")
Update()
Eq(select(2, Last("failed")), 1, "a failed quest still in the log counts once")
Reload()
Eq(select(2, Last("failed")), 1, "an already failed log entry does not count again after reload")
mock.fire("QUEST_REMOVED", id)
mock.quests = {}
Update()
Eq(Last("unknown"), nil, "removing a confirmed failure does not add an unknown outcome")

InLog(id, true, 2) -- The old failed flag and completed objectives can survive acceptance.
mock.fire("QUEST_ACCEPTED", id)
local firstRetry = Last("accepted")
Eq(firstRetry.retryCount, 1, "the first explicit reacquisition increments the retry count")
Eq(firstRetry.objectives, nil, "a retry never inherits the failed attempt's objectives")
InLog(id, true, 0)
Update()
Eq(#ns.Journey.List(journey, "questObjectiveObservations"), 0,
    "an objective reset while the old failed flag is visible is outside the retry")
Update()
Eq(select(2, Last("failed")), 1, "a stale failed flag cannot fail a fresh attempt")
InLog(id, false)
Update()
InLog(id, true)
Update()
local retryFailure = Last("failed")
Eq(retryFailure.retryCount, 1, "a later failure keeps the count on that attempt")
mock.fire("QUEST_REMOVED", id)
InLog(id, false)
mock.fire("QUEST_ACCEPTED", id)
mock.fire("QUEST_ACCEPTED", id)
local secondRetry, acceptedCount = Last("accepted")
Eq(acceptedCount, 3, "duplicate acceptance is ignored")
Eq(secondRetry.retryCount, 2, "the second distinct retry is counted")
Reload()
local handedInAt = mock.now + 30
mock.now = handedInAt
mock.quests = {}
mock.fire("QUEST_REMOVED", id)
mock.fire("QUEST_TURNED_IN", id, 100, 0)
local done = Last("turnedIn")
Eq(done.cycle, secondRetry.cycle, "a readable active retry survives reload and normal removal ordering")
Eq(done.retryCount, 2, "the confirmed hand-in keeps the number of retries")

local function Outing(from, to)
    local entry = ns.JourneyRecap.Gather(journey, from, to,
        { me = ns.ownGUID, sessions = {}, notes = {}, visits = {} }, nil, true)
    entry.kind = "day"
    return ns.UI.JourneyText.OutingStory(entry, mock.now)
end

local story = Outing(secondRetry.t, done.t + 1)
local prose = table.concat(story.lines, " ")
local sourceLines = {}
for _, episode in ipairs(story.stories) do
    for _, line in ipairs(episode.sources or {}) do sourceLines[#sourceLines + 1] = line end
end
local details = table.concat(sourceLines, " ")
Check(prose:find("I came back to “The Road to Flint Hollow” and turned it in.", 1, true),
    "the normal outing writer tells the successful retry")
Check(details:find("2 retries", 1, true), "the exact count is readable in Details: " .. details)
local failedStory = Outing(failure.t, failure.t + 1)
Check(table.concat(failedStory.lines, " "):find("I failed “The Road to Flint Hollow”.", 1, true),
    "an actual failed attempt has its own diary sentence")

T.Section("repeatables, unknown removals and unreadable failure states")
mock.now = mock.now + 10
InLog(id, false)
mock.fire("QUEST_ACCEPTED", id)
Eq(Last("accepted").retryCount, nil, "another acceptance after success begins a fresh run")

local other = id + 1
InLog(other, false)
mock.fire("QUEST_ACCEPTED", other)
InLog(other, mock.secret(true))
Update()
mock.fire("QUEST_REMOVED", other)
mock.quests = {}
Update()
Check(Last("unknown", other), "a restricted result and a removal stay unknown")
Eq(Last("failed", other), nil, "a secret failure flag cannot establish a failure")
InLog(other, false)
mock.fire("QUEST_ACCEPTED", other)
Eq(Last("accepted", other).retryCount, nil, "reacceptance after an unknown outcome has no verified retry count")

T.Section("failure visible during removal before the debounced log scan")
failed[other] = true
mock.fire("QUEST_REMOVED", other)
mock.quests = {}
Update()
Check(Last("failed", other), "a directly readable failed flag at removal survives an emptied log")
