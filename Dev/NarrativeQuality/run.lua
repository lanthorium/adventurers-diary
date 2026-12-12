-- Run from the repository root with LuaJIT.
local mode, addon, variant = arg[1] or "report", arg[2] or ".", arg[3] or "main"
local here = (arg[0] or ""):match("^(.*)[/\\]") or "."
local root = here .. "/../.."
local History = dofile(here .. "/History.lua")
local Cases = dofile(here .. "/ReplayCases.lua")
local mock = dofile(root .. "/tests/wowmock.lua")
local VARIANTS = {
    main = { repair = true },
    reverse = { reverse = true },
    duplicate = { duplicates = true },
    routine = { noise = true },
    renamed = { rename = true },
    ["other-owner"] = { otherOwner = true },
    reordered = { reorder = true },
    extended = { extend = true },
    ["offer-only"] = { offerOnly = true },
    ["count-only"] = { countOnly = true },
    ["recipient-conflict"] = { conflict = true },
}

local function Reading(label, words)
    io.write("### ", label, "\n\n")
    if words and words ~= "" then io.write("~~~text\n", words, "\n~~~\n\n")
    else io.write("*No text was emitted.*\n\n") end
end

local function Report()
    if variant == "held-out" then
        local result = Cases.HeldOut(root, addon, mock)
        io.write("# Westfall held-out replay\n\n",
            "The fixed trace offers a quest without a hand-in, outdoor activities and a recorded dungeon retry.\n\n",
            "## Retained quest steps and encounter outcomes\n\n")
        for _, row in ipairs(result.quests) do io.write("- ", row.title or "?", " / ", row.state, "\n") end
        for _, visit in ipairs(result.scenarioEvidence.instances) do
            for _, pull in ipairs(visit.pulls) do
                io.write("- ", visit.name, " / ", pull.name, " / ", pull.outcome, "\n")
            end
        end
        io.write("\n")
        for i, outing in ipairs(result.outings) do
            Reading("Outing " .. i .. " main Copy", outing.main)
            Reading("Outing " .. i .. " expanded Copy", outing.expanded)
        end
        return
    end
    if variant == "archive" then
        local full, gap = Cases.Archive(root, addon, mock)
        io.write("# The archived Westfall chain\n\n")
        for index, result in ipairs({ full, gap }) do
            io.write(index == 1 and "## Dated hand-ins present\n\n" or "## Mine hand-in absent\n\n")
            for i, outing in ipairs(result.outings) do
                Reading("Outing " .. i .. " main Copy", outing.main)
                Reading("Outing " .. i .. " expanded Copy", outing.expanded)
                for _, link in ipairs(outing.links) do
                    io.write("- ", link.label, " / ", link.opened and "opened" or "unavailable", "\n")
                end
                if #outing.links > 0 then io.write("\n") end
            end
        end
        return
    end
    local result = History.Run(root, addon, mock, assert(VARIANTS[variant], "unknown history variant: " .. variant))
    local readings = result.readings
    io.write("# The signal at the ford\n\n",
        "Fictional history replayed through the loaded addon with enUS and a fixed UTC calendar. ",
        "Each text block contains the complete output of its named surface.\n\n")
    io.write("## Retained evidence summary\n\n",
        "NPC milestones list NPC ID, action and quest. Purchases list NPC ID, item and copper paid.\n\n")
    for _, row in ipairs(result.receipts.milestones) do io.write("- ", row, "\n") end
    for _, row in ipairs(result.receipts.purchases) do io.write("- ", row, "\n") end
    for _, row in ipairs(result.receipts.fights) do io.write("- ", row, "\n") end
    for _, row in ipairs(result.receipts.questStates) do io.write("- ", row, "\n") end
    io.write("- Companion kill interaction rows: ", result.receipts.peerKills, "\n",
        "- Companion trade rows: ", result.receipts.trades, "\n")
    if result.receipts.discovery then io.write("- Observed discovery: ", result.receipts.discovery.name, "\n") end
    io.write("- Resurrection recovered: ", tostring(result.receipts.resurrection and result.receipts.resurrection.recovered), "\n\n")
    io.write("## At the time\n\n")
    Reading("Outing 4 before the hand-in", result.checkpoints.openQuest.main)
    Reading("Outing 4 expanded Copy before the hand-in", result.checkpoints.openQuest.expanded)
    Reading("Companion tooltip just after the retry", result.checkpoints.afterRetry)
    io.write("## After the month\n\n")
    for _, day in ipairs(result.days) do
        local outing = readings.outings[day]
        Reading("Outing " .. day .. " main Copy", outing.main)
        Reading("Outing " .. day .. " expanded Copy", outing.expanded)
    end
    Reading("Companion tooltip", readings.companion)
    Reading("Roster-only tooltip", readings.rosterOnly)
    Reading("Elin tooltip", readings.npc)
    Reading("Same-named NPC tooltip", readings.namesake)
    Reading("Memoir Copy", readings.memoir)
    if readings.repairedHandIn then
        io.write("## After hand-in source erasure\n\n")
        Reading("Elin tooltip after erasure", readings.repairedNpc)
        Reading("Outing 32 main Copy after erasure", readings.repairedHandIn.main)
        Reading("Outing 32 expanded Copy after erasure", readings.repairedHandIn.expanded)
        Reading("Outing 11 main Copy after erasure", readings.repairedRetry.main)
        Reading("Outing 11 expanded Copy after erasure", readings.repairedRetry.expanded)
        Reading("Memoir Copy after erasure", readings.repairedMemoir)
    end
end

local function Check(strict)
    local Checks = dofile(here .. "/Checks.lua")
    local known = dofile(here .. "/KnownFailures.lua")
    local totals = { PASS = 0, FAIL = 0, KNOWN = 0, XPASS = 0 }
    local seen = {}
    local function Record(id, dimension, ok, description)
        assert(not seen[id], "duplicate check ID: " .. id)
        seen[id] = true
        local status = ok and (known[id] and "XPASS" or "PASS") or (known[id] and "KNOWN" or "FAIL")
        totals[status] = totals[status] + 1
        print(("%-5s %s [%s] %s"):format(status, id, dimension, description))
    end
    Checks.Run(function(name) return History.Run(root, addon, mock, VARIANTS[name]) end, Record)
    Cases.Check(root, addon, mock, Record)
    for id in pairs(known) do assert(seen[id], "unknown tracked check: " .. id) end
    print(("\n%d passed, %d unexpected failures, %d known failures, %d unexpected passes."):format(
        totals.PASS, totals.FAIL, totals.KNOWN, totals.XPASS))
    if totals.KNOWN > 0 then print("Open known failures block narrative acceptance. See Findings.md.") end
    if totals.FAIL > 0 or totals.XPASS > 0 or (strict and totals.KNOWN > 0) then os.exit(1) end
end

if mode == "report" then Report()
elseif mode == "check" then Check(false)
elseif mode == "strict" then Check(true)
else error("usage: run.lua report|check|strict [addon checkout or export] [report variant]", 0) end
