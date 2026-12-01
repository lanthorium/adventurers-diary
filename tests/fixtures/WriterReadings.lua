-- Replay one addon's reader against the fictional captures and real Copy action.
-- texluajit --luaonly tests/fixtures/WriterReadings.lua [addonRoot]
local Fixtures = {}

local function Capture(mock, run, beforeReading)
    local loadAddon, readings = mock.LoadAddon, {}
    mock.LoadAddon = function(...)
        local ns = loadAddon(...)
        local diary = ns.UI.YourDiary
        if beforeReading then
            local open = diary.OpenOutingAt
            diary.OpenOutingAt = function(...)
                beforeReading(ns)
                return open(...)
            end
        end
        local copyItem = diary.OutingCopyItem
        diary.OutingCopyItem = function(page, entry)
            local item = copyItem(page, entry)
            if item then
                local copy = item.action
                item.action = function()
                    local reading = { rows = {} }
                    for _, row in ipairs(page.items) do
                        if row.text and (row.note or row.readBlock and not row.action or row.publishedHeading) then
                            if row.expandedDetail and not reading.detailsStart then
                                reading.detailsStart = #reading.rows + 1
                            end
                            reading.rows[#reading.rows + 1] = row.text
                        end
                    end
                    readings[#readings + 1] = reading
                    return copy()
                end
            end
            return item
        end
        return ns
    end
    local ok, result = pcall(run)
    mock.LoadAddon = loadAddon
    assert(ok, result)
    return result, readings
end

local CASES = {
    { key = "inCombat", label = "Wetlands with a linked objective and turn-in", turnedIn = true },
    { key = "lateObjective", label = "Wetlands with a late objective and turn-in", turnedIn = true },
    { key = "noHandIn", label = "Wetlands with a linked objective and no turn-in", turnedIn = false },
    { key = "lateNoHandIn", label = "Wetlands with a late objective and no turn-in", turnedIn = false },
}

local function Quest(root, mock, beforeReading, addonRoot, progressAt)
    local Trace = dofile(root .. "/Dev/Replay/Trace.lua")
    local Replay = dofile(root .. "/Dev/Replay/Replay.lua")
    local trace = Trace.Read(root .. "/Dev/Replay/Examples/QuestOuting.sdr")
    if progressAt then
        -- Move only the objective observations. Completion follows the fight
        -- in both variants so the scene can only be supported by partial progress.
        for i, frame in ipairs(trace.frames) do
            frame.order = i
            if frame.at == 50000 then frame.at = progressAt end
            if frame.at == 65000 then frame.at = 101000 end
        end
        table.sort(trace.frames, function(a, b)
            if a.at ~= b.at then return a.at < b.at end
            return a.order < b.order
        end)
    end
    local replay, readings = Capture(mock, function()
        return Replay.Run(trace, addonRoot or root, root, mock)
    end, beforeReading)
    local outing = assert(#replay.outings == 1 and replay.outings[1], "expected the one Thorn Hill outing")
    return {
        key = "quest", label = "Surveying the Ridge", turnedIn = true,
        main = outing.main, expanded = outing.expanded, facts = Replay.Facts(replay), readings = readings,
        quests = replay.quests,
    }
end

function Fixtures.Quest(root, mock, beforeReading, addonRoot)
    return Quest(root, mock, beforeReading, addonRoot)
end

function Fixtures.PartialProgress(root, mock, addonRoot)
    local linked = Quest(root, mock, nil, addonRoot, 62000)
    -- The log event arrives 100 ms before the fight ends. Its delayed read
    -- happens 100 ms after the end, with no in-fight evidence for the change.
    local late = Quest(root, mock, nil, addonRoot, 69900)
    linked.key, linked.label = "partialInCombat", "Surveying the Ridge with partial progress read during the fight"
    late.key, late.label = "partialLate", "Surveying the Ridge with partial progress read after the fight"
    return linked, late
end

function Fixtures.QuestStopScenes(root, mock, addonRoot)
    local recipient = { id = 91900, name = "Sella Marsh" }
    local named = Fixtures.Quest(root, mock, function(ns)
        local records = ns.Journey.Mine().questEpisodes
        local handIn = records[#records]
        assert(handIn.state == "turnedIn")
        handIn.handInNpcID, handIn.handInNpcName = recipient.id, recipient.name
        ns.Journey.Touch()
        ns.UI.RefreshJourneyPage(false)
    end, addonRoot)
    named.label = "A named hand-in and a level-up"
    local pair = Fixtures.Quest(root, mock, function(ns)
        local journey = ns.Journey.Mine()
        local at = journey.levels[11].at
        ns.Quests.TurnIn(journey, 90101, at + 20, "The Watch Reports", 50, 0, recipient)
        ns.Quests.TurnIn(journey, 90102, at + 50, "Supplies for the Watch", 50, 0, recipient)
        ns.UI.RefreshJourneyPage(false)
    end, addonRoot)
    pair.label = "Two hand-ins to one recipient at a recorded stop"
    return named, pair
end

function Fixtures.Run(root, mock, addonRoot)
    mock = mock or dofile(root .. "/tests/wowmock.lua")
    local Wetlands = dofile(root .. "/tests/fixtures/WetlandsCopy.lua")
    local output = { Fixtures.Quest(root, mock, nil, addonRoot) }
    for _, case in ipairs(CASES) do
        local result, copied = Capture(mock, function()
            return Wetlands.Run(mock, addonRoot or root, root, case.key)
        end)
        output[#output + 1] = {
            key = case.key, label = case.label, turnedIn = case.turnedIn,
            main = result.main, expanded = result.expanded, facts = result.facts, readings = copied,
        }
    end
    mock.Reset()
    return output
end

local script = arg and arg[0] and arg[0]:gsub("\\", "/")
local here = script and script:match("^(.*[/])WriterReadings%.lua$")
if here then
    local root = here .. "../.."
    local mock = dofile(root .. "/tests/wowmock.lua")
    local results = Fixtures.Run(root, mock, arg[1])
    results[#results + 1], results[#results + 2] = Fixtures.PartialProgress(root, mock, arg[1])
    results[#results + 1], results[#results + 2] = Fixtures.QuestStopScenes(root, mock, arg[1])
    io.write("# Dated diary readings\n\n")
    for _, result in ipairs(results) do
        io.write("## ", result.label, "\n\n", result.main, "\n\n",
            "### Expanded Copy\n\n", result.expanded, "\n\n")
    end
end

return Fixtures
