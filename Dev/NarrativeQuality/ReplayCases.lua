local Cases = {}

-- A deliberately different place, cast, and challenge. Keep these inputs
-- fixed for qualification. The scenario tool supplies the actual API stream.
function Cases.HeldOut(root, addon, mock)
    local Scenario = dofile(root .. "/Dev/Replay/Scenario.lua")
    local Trace = dofile(root .. "/Dev/Replay/Trace.lua")
    local Replay = dofile(root .. "/Dev/Replay/Replay.lua")
    local raw = Scenario.Generate({
        zone = "Westfall", character = "Sorrel", level = "18", seed = "991",
        priorOutings = "1", group = "3", wipe = "true", questOutcome = "unreadable",
        activities = "questing,zone-changes,gathering,dungeon,loot,leveling",
    }, root)
    local result = Replay.Run(Trace.Parse(raw), addon, root, mock)
    return result
end

function Cases.Archive(root, addon, mock)
    local Writer = dofile(root .. "/tests/fixtures/WriterReadings.lua")
    return Writer.WestfallChain(root, mock, addon), Writer.WestfallChain(root, mock, addon, true)
end

function Cases.Check(root, addon, mock, check)
    local held = Cases.HeldOut(root, addon, mock)
    local failures, victories = {}, {}
    for _, visit in ipairs(held.scenarioEvidence.instances) do
        for _, pull in ipairs(visit.pulls) do
            if pull.outcome == "failure" then failures[pull.id] = true end
            if pull.outcome == "success" and failures[pull.id] then victories[pull.id] = true end
        end
    end
    local handIn
    for _, step in ipairs(held.quests) do
        if step.state == "turnedIn" then handIn = true end
    end
    check("F12", "fact", #held.outings >= 2 and next(victories) and not handIn and #held.deaths > 0,
        "the held-out input qualifies with two boss outcomes and an open quest")
    local returnedAfterDeath, unsupportedHandIn
    for _, outing in ipairs(held.outings) do
        local main = (outing.main or ""):lower()
        local all = (outing.expanded or main):lower()
        local death = main:find("i died", 1, true) or main:find("i fell", 1, true)
        local recovery = main:find("back on our feet", 1, true) or main:find("returned", 1, true)
            or main:find("came back", 1, true) or main:find("got back", 1, true)
        if death and recovery and death < recovery and main:find("rhahk'zor", recovery, true) then
            returnedAfterDeath = true
        end
        if all:find("turned in", 1, true) or all:find("handed in", 1, true)
            or all:find("handed it in", 1, true) or all:find("turned it in", 1, true) then
            unsupportedHandIn = true
        end
    end
    check("F14", "fact", returnedAfterDeath and not unsupportedHandIn,
        "held-out Copy keeps the observed setback and later attempt in order without completing the open quest")

    local full, gap = Cases.Archive(root, addon, mock)
    local function Links(case)
        local count = 0
        for _, reading in ipairs(case.outings) do
            for _, link in ipairs(reading.links) do
                if link.opened then count = count + 1 end
            end
        end
        return count
    end
    check("F13", "fact", #full.outings[1].handIns == 3 and #gap.outings[1].handIns == 2
        and Links(full) >= 2 and Links(gap) < Links(full),
        "a legacy archive gap removes its exact hand-in and cross-outing links")
end

return Cases
