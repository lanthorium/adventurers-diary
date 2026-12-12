local T = ...
local Check, Eq = T.Check, T.Eq
local root = ((arg[0] or ""):match("^(.*)[/\\]") or "tests") .. "/.."
local Fixtures = dofile(root .. "/tests/fixtures/WriterReadings.lua")

local function Contains(text, phrase)
    return text:find(phrase, 1, true) ~= nil
end

local function PlainFixtureText(text)
    return (text:gsub("|H.-|h(.-)|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("||", "|"))
end

local function CopyMatchesReading(copy, observation, label)
    local body = assert(copy:match("^.-\n\n(.*)$"), "the Copy has no dated reading")
    observation = observation.dated or observation
    local rows = {}
    for i, row in ipairs(observation.rows) do rows[i] = PlainFixtureText(row) end
    if observation.detailsStart then table.insert(rows, observation.detailsStart, "Details") end
    Eq(body, table.concat(rows, "\n\n"), label)
end

T.Section("campfire company and the next regroup read in chronological order")
do
    local proof = dofile(root .. "/tests/fixtures/CampfireCopy.lua")
    local function Run(variant, settle) return proof.Run(root, T.mock, variant, nil, settle) end
    local first = Run("original", true)
    local shared = "Bram and I took a break by a campfire at Red Rocks."
    local regroup = "We grouped up again soon afterwards."
    Check(Contains(first.main, shared) and Contains(first.main, "sleeping bag") and Contains(first.main, regroup),
        "the recorded stop and regroup belong to one account: " .. first.main)
    Check(Contains(first.settled or "", regroup) and Contains(first.rewritten or "", regroup),
        "the bridge survives settlement and regeneration")
    Check(first.regroupClaim and #first.regroupClaim.sources == 5, "the settled regroup binds the precise stop, company and roster changes")
    Check(Contains(first.repaired or "", shared) and Contains(first.repaired or "", "I reached level 13")
        and not Contains(first.repaired or "", regroup), "repair leaves the rest and level after the regroup time changes: " .. tostring(first.repaired))
    local second = Run("second")
    Check(Contains(second.main, regroup), "ten minutes exactly still qualifies: " .. second.main)
    local regroupAt = second.main:find(regroup, 1, true)
    local travelAt = second.main:find("I followed Tullus", 1, true)
    Check(regroupAt and travelAt and regroupAt < travelAt, "observed travel carries the next part of the story: " .. second.main)
    for _, variant in ipairs({ "interrupted", "late" }) do
        local contrast = Run(variant)
        Check(Contains(contrast.main, shared) and not Contains(contrast.main, regroup),
            "the rest remains and the invalid bridge stays out of the story: " .. contrast.main)
        Check(Contains(contrast.details, "I grouped up with Bram again."),
            "the exact regroup remains in Details: " .. contrast.details)
    end
    local distant = Run("distant")
    Check(not Contains(distant.main, shared) and Contains(distant.main, "I grouped up with Bram again soon afterwards."),
        "a distant party member can regroup without being credited with the fire: " .. distant.main)
    Check(Contains(Run("soloBag").main, "I rested in a sleeping bag at Sentinel Hill."), "a bag alone has its own reading")
    Check(Contains(Run("bagRegroup").main,
        "I rested in a sleeping bag at Red Rocks. I grouped up with Bram again soon afterwards."),
        "a regroup can also continue a sleeping-bag stop")
    local midnight = Run("midnight")
    Check(Contains(midnight.main, shared .. " I rested in a sleeping bag. " .. regroup),
        "civil midnight does not split a rest within the same diary date: " .. midnight.main)
    Check(Contains(midnight.details, "00:01:00, I grouped up with Bram again."),
        "midnight preserves the regroup time in Details")
end

T.Section("A quest share stays visible in order through a fight and later hand-in")
do
    local proof = dofile(root .. "/tests/fixtures/QuestShareCopy.lua")
    local shared = "I shared “A Dispatch for Menethil” with Alder Moss, who took it on."
    local handIn = "I handed in “A Dispatch for Menethil” to Warden Rowan"
    local continuation = "I handed it in to Warden Rowan"
    for _, variant in ipairs({ "busy", "second" }) do
        local result = proof.Run(root, T.mock, variant)
        local title = variant == "second" and "“A Dispatch for Dun Modr”" or "“A Dispatch for Menethil”"
        local shareWords = "I shared " .. title .. " with Alder Moss, who took it on."
        local function Ordered(reading)
            local share = reading:find(shareWords, 1, true)
            local pickup = reading:find("Dispatch for " .. title, 1, true)
            local ending, endingLast = reading:find("I handed in " .. title .. " to Warden Rowan", 1, true)
            if not ending then ending, endingLast = reading:find(continuation, 1, true) end
            local fight = share and reading:find("I brought down", share, true)
            return share and fight and pickup and ending and fight < pickup and pickup < ending
                and not reading:find(shareWords, share + 1, true)
                and not reading:find("Warden Rowan", endingLast + 1, true)
        end
        Check(Ordered(result.main), variant .. " Copy keeps the share, combat, objective and hand-in once in order: " .. result.main)
        Check(Contains(result.details, result.shareClock .. ", Alder Moss accepted " .. title .. " after I shared it."),
            "Details keeps the exact acceptance time")
        if result.settled then
            Check(Ordered(result.settled), "settled Copy keeps the order: " .. result.settled)
            Check(Ordered(result.rewritten), "the built-in rewrite keeps the order: " .. result.rewritten)
        end
    end
    local adjacent = proof.Run(root, T.mock, "adjacent")
    Check(Contains(adjacent.main, shared .. " " .. handIn), "adjacent compatible beats share one paragraph")
    Check(Contains(adjacent.rewritten, shared .. " " .. handIn), "the rewrite preserves the adjacent pair")
    local shareClaim, endingClaim
    for _, part in ipairs(adjacent.parts) do
        for _, block in ipairs(part.blocks) do
            if Contains(block.text, shared .. " " .. handIn) then
                for _, claim in ipairs(block.claims or {}) do
                    if claim.predicate == "quest.accepted-share" then shareClaim = claim end
                    if claim.predicate == "quest.turned-in" then endingClaim = claim end
                end
            end
        end
    end
    Check(shareClaim and endingClaim and shareClaim.last < endingClaim.first, "settlement binds each sentence separately")
    Eq(shareClaim.at, adjacent.shareAt, "the shared paragraph retains the earlier acceptance time")
    Eq(endingClaim.at, adjacent.handInAt, "the shared paragraph retains the real hand-in time")
    Eq(shareClaim.sources[1].ref, adjacent.shareRef, "the share has its own evidence")
    Eq(endingClaim.sources[1].ref, adjacent.handInRef, "the hand-in has its own evidence")
    Check(Contains(adjacent.repaired, handIn) and not Contains(adjacent.repaired, shared),
        "erasing the share repairs the continuation without losing the hand-in: " .. adjacent.repaired)
    local wrongAttempt = proof.Run(root, T.mock, "differentAttempt")
    Check(Contains(wrongAttempt.main, shared .. "\n\n" .. handIn), "same title on a different attempt cannot make a pair")
    local noted = proof.Run(root, T.mock, "noted")
    Check(Contains(noted.main, shared .. "\n\nYour note\nI kept watch by the bridge.\n\n" .. handIn),
        "the player's note remains between the share and hand-in")
end

T.Section("A recorded battleground return leads into an outdoor milestone")
do
    local Scenario = dofile(root .. "/Dev/Replay/Scenario.lua")
    local Trace = dofile(root .. "/Dev/Replay/Trace.lua")
    local Replay = dofile(root .. "/Dev/Replay/Replay.lua")
    local input = Scenario.Generate({ level = "10", zone = "Loch Modan", seed = "61103", duration = "30",
        activities = "travel,loot,world-pvp,battleground,leveling" }, root)
    local trace = Trace.Parse(input)
    local replay = Replay.Run(trace, root, root, T.mock)
    local words = Replay.Diary(replay)
    Check(Contains(words, "My side lost in Warsong Gulch. I returned to Loch Modan."),
        "the match result is followed by the supported outdoor return: " .. words)
    Check(Contains(words, "I reached level 11 there."),
        "the outdoor milestone follows the return without suggesting its XP source: " .. words)

    local last
    for i, frame in ipairs(trace.frames) do
        if frame.observation and frame.observation.name == "match-complete" then last = i; break end
    end
    for i = last + 1, #trace.frames do trace.frames[i].at = trace.frames[i].at + 121000 end
    trace.duration = trace.duration + 121000
    local delayed = Replay.Diary(Replay.Run(trace, root, root, T.mock))
    Check(Contains(delayed, "My side lost in Warsong Gulch.")
        and not Contains(delayed, "I returned to Loch Modan."), "a late outdoor observation cannot establish an immediate return: " .. delayed)
end

T.Section("A same-name outdoor stop is distinguished from the raid")
do
    local Scenario = dofile(root .. "/Dev/Replay/Scenario.lua")
    local Trace = dofile(root .. "/Dev/Replay/Trace.lua")
    local Replay = dofile(root .. "/Dev/Replay/Replay.lua")
    local input = Scenario.Generate({ level = "60", zone = "Stranglethorn Vale", seed = "61601", duration = "34",
        activities = "raid,loot", raid = "Zul'Gurub", allowUnreleased = "true" }, root)
    local trace = Trace.Parse(input)
    local replay = Replay.Run(trace, root, root, T.mock)
    local main, details = Replay.Diary(replay), Replay.Diary(replay, true)
    Check(Contains(main, "I stayed a while outside Zul'Gurub."), "the quiet stay follows the raid exit: " .. main)
    Check(Contains(details, "I spent twenty minutes outside Zul'Gurub."), "the outdoor stop keeps its duration: " .. details)
    local afterRaid, startedInside = {}, false
    for _, frame in ipairs(trace.frames) do
        if frame.state and frame.state.instanceType == "raid" then startedInside = true end
        if #afterRaid > 0 or startedInside and frame.state and frame.state.instanceType == "none" then
            afterRaid[#afterRaid + 1] = frame
        end
    end
    trace.frames = afterRaid
    local outdoorOnly = Replay.Diary(Replay.Run(trace, root, root, T.mock), true)
    Check(Contains(outdoorOnly, "at Zul'Gurub.") and not Contains(outdoorOnly, "outside Zul'Gurub."),
        "a stay of the same name without a recorded exit remains an ordinary outdoor stop: " .. outdoorOnly)
end
T.Section("A battleground return keeps the surrounding raid entrance unambiguous")
do
    local Scenario = dofile(root .. "/Dev/Replay/Scenario.lua")
    local Trace = dofile(root .. "/Dev/Replay/Trace.lua")
    local Replay = dofile(root .. "/Dev/Replay/Replay.lua")
    local input = Scenario.Generate({ level = "60", zone = "Stranglethorn Vale", seed = "61607", duration = "120",
        activities = "travel,zone-changes,world-pvp,loot,raid,battleground", raid = "Zul'Gurub", allowUnreleased = "true",
        faction = "Horde", class = "WARLOCK", race = "Orc", priorOutings = "1", wipe = "true" }, root)
    local replay = Replay.Run(Trace.Parse(input), root, root, T.mock)
    local main, details = Replay.Diary(replay), Replay.Diary(replay, true)
    Check(Contains(main, "My side won in Warsong Gulch. I was back outside Zul'Gurub."),
        "the match is followed by the named outdoor scene: " .. main)
    Check(Contains(details, "I spent fifty minutes outside Zul'Gurub."),
        "expanded Copy attributes the stay to the outdoor map: " .. details)
end
T.Section("The same two outings preview a shipped quest passage with and without a recorded recipient")
local questPassage = "I brought Dughan a report from Jasperlode Mine, where he’d sent me to scout for kobolds."
local withRecipient = Fixtures.QuestPassageOutings(root, T.mock, true)
local withoutRecipient = Fixtures.QuestPassageOutings(root, T.mock, false)
Eq(#withRecipient.outings, 2, "the replay exposes two consecutive readings")
Eq(#withoutRecipient.outings, 2, "the contrasting replay exposes the same two dates")
Eq(withRecipient.outings[1].main, withoutRecipient.outings[1].main, "the later recipient leaves the first reading alone")
Eq(withRecipient.outings[1].expanded, withoutRecipient.outings[1].expanded, "the earlier details are also identical")
for _, result in ipairs({ withRecipient, withoutRecipient }) do
    for index, outing in ipairs(result.outings) do
        CopyMatchesReading(outing.main, result.readings[index * 2 - 1], "main Copy follows the dated reading")
        CopyMatchesReading(outing.expanded, result.readings[index * 2], "expanded Copy follows the dated reading")
    end
    Check(Contains(result.outings[1].main, "I was ready to turn in “The Jasperlode Mine”.")
        and not Contains(result.outings[1].main, questPassage),
        "the first outing tells the objective without the later hand-in")
end
Check(Contains(withRecipient.outings[2].main, questPassage) and Contains(withRecipient.outings[2].expanded, questPassage),
    "the recorded recipient unlocks the actual shipped passage in both views")
local ordinaryHandIn = withoutRecipient.outings[2].main
Check(Contains(ordinaryHandIn, "The Jasperlode Mine") and Contains(ordinaryHandIn, "I turned it in at Goldshire.")
    and not Contains(ordinaryHandIn, "Dughan"), "the ordinary reading keeps the hand-in without naming a recipient: " .. ordinaryHandIn)

T.Section("The full Westfall chain copies both outings and navigates to the matching hand-ins")
local westfall = Fixtures.WestfallChain(root, T.mock)
local wells, moonbrook = unpack(westfall.outings)
Eq(wells.estimate, "Level 11–13", "the first outing keeps its estimated level range")
Eq(moonbrook.estimate, "Level 14–18", "the later outing keeps its estimated level range")
Check(Contains(wells.main, "I brought Alba Fairmoon water samples") and Contains(wells.main, "The well samples had turned up toxic metals"),
    "the first outing tells both authored passages")
Check(Contains(moonbrook.main, "The search for what had poisoned Westfall’s wells took me on to Moonbrook"),
    "the second outing continues the authored account")
Check(Contains(moonbrook.main, "I reported back on signs of mining there.\n\nI turned in “Destruction in Deadmines”."),
    "the verified last hand-in closes the second outing after the Moonbrook report: " .. moonbrook.main)
Check(not Contains(wells.main, "Murloc Gills") and Contains(wells.expanded, "Murloc Gills at 14:01"),
    "an intervening hand-in stays in Details")
Check(Contains(wells.expanded, "Testing the Wells at 14:00\n\nMurloc Gills at 14:01\n\nThe State of the Mines at 14:03"),
    "selected and routine hand-ins share the same chronological detail list: " .. wells.expanded)
Check(Contains(moonbrook.expanded, "Moonbrook Espionage at 14:00\n\nExplosive Consultation at 14:05\n\n"
    .. "A Dynamite Plan at 14:15\n\nDetonation at a Distance at 14:20\n\nDetonation at a Distance at 14:25\n\n"
    .. "Explosive Consultation at 14:30\n\nDestruction in Deadmines at 14:40"),
    "the later reading keeps all seven hand-ins in order, even when titles repeat: " .. moonbrook.expanded)
Check(Contains(moonbrook.expanded, "The State of the Mines at 14:03 on 9 November"),
    "the earlier hand-in's source gives its date when read from the later outing: " .. moonbrook.expanded)
Check(not Contains(moonbrook.main, "Detonation at a Distance")
    and Contains(moonbrook.expanded, "Detonation at a Distance at 14:20")
    and Contains(moonbrook.expanded, "Detonation at a Distance at 14:25"),
    "Details retain each timestamp when two hand-ins share a title: " .. moonbrook.expanded)
Check(not Contains(wells.main, "took me on to Moonbrook") and not Contains(moonbrook.main, "I brought Alba Fairmoon water samples"),
    "each Copy is limited to its own outing")
Eq(#wells.handIns, 3, "the first outing supplies all three quest hand-ins to the bridge")
Eq(wells.handIns[2].title, "Murloc Gills", "the replay keeps the intervening hand-in")
Eq(#moonbrook.handIns, 7, "the second outing supplies the seven remaining hand-ins")
Eq(moonbrook.handIns[7].title, "Destruction in Deadmines", "the replay reaches the last step of the chapter")
for index, outing in ipairs(westfall.outings) do
    CopyMatchesReading(outing.main, westfall.readings[index * 2 - 1], "main Copy follows the archived outing")
    CopyMatchesReading(outing.expanded, westfall.readings[index * 2], "expanded Copy follows the archived outing")
end
local forward, back = wells.links[1] or {}, moonbrook.links[1] or {}
Eq(forward.label, "Read the later hand-in", "the first outing offers a forward link")
Eq(forward.target, moonbrook.at, "the forward link names the exact Moonbrook hand-in")
Eq(forward.opened, moonbrook.day, "clicking the forward link opens the second date")
Eq(back.label, "Read the earlier chapter", "Moonbrook offers a link back")
Eq(back.target, westfall.mine, "the return points to the exact mine hand-in")
Eq(back.opened, wells.day, "clicking the earlier link opens the first date")
local skippedMine = Fixtures.WestfallChain(root, T.mock, nil, true)
Check(Contains(skippedMine.outings[2].main, "I turned in “Moonbrook Espionage”."), "a missing step leaves the ordinary hand-in")
Check(#skippedMine.outings[1].links == 0 and #skippedMine.outings[2].links == 0,
    "chapter metadata alone cannot bridge the missing hand-in")

T.Section("Two archived chapters carry only the objective deeds supported by their own attempts")
do
    local forge = Fixtures.ArchiveClosure(root, T.mock, nil, "forge")
    local placing, firing = unpack(forge.outings)
    Check(Contains(placing.main, "With the explosives in place beside the forge in the Deadmines, I handed in the task."),
        "the first deed is supported by its matching objective transition: " .. placing.main)
    Check(not Contains(placing.main, "set off"), "the first hand-in does not tell the later detonation")
    Check(Contains(firing.main, "I handed in the task after the explosives by the forge in the Deadmines had been set off."),
        "the later deed recalls the exact earlier placement: " .. firing.main)
    Check(Contains(placing.expanded, "Destruction in Deadmines at 14:03")
        and Contains(firing.expanded, "Destruction in Deadmines at 14:01")
        and Contains(firing.expanded, "Destruction in Deadmines at 14:03 on 15 November"),
        "both hand-ins retain their own Details with a dated source for the callback: " .. firing.expanded)
    Check(Contains(placing.expanded, "Explosives placed at 14:02\n\nDestruction in Deadmines at 14:03")
        and Contains(firing.expanded, "Detonator used at 14:00\n\nDestruction in Deadmines at 14:01")
        and not Contains(placing.expanded, "gone from my quest log")
        and not Contains(firing.expanded, "gone from my quest log"),
        "the exact objective and hand-in stay in order without a second outcome in Details")
    local related
    for _, link in ipairs(firing.links) do
        if link.label == "Read the earlier chapter" then related = link end
    end
    Check(related and related.target == placing.handIns[2].t and related.opened == placing.day,
        "an older chapter index still links a verified follow-up to the exact earlier hand-in")
    for i, outing in ipairs(forge.outings) do
        CopyMatchesReading(outing.main, forge.readings[i * 2 - 1], "the chapter uses the normal dated diary")
        CopyMatchesReading(outing.expanded, forge.readings[i * 2], "the chapter uses the normal expanded reading")
    end
    local signal = Fixtures.ArchiveClosure(root, T.mock, nil, "signal")
    Check(Contains(signal.outings[1].main, "With the signal charge in place beside the watchtower, I handed in the task.")
        and Contains(signal.outings[2].main, "I handed in the task after the signal charge by the watchtower had been set off."),
        "the same chapter roles work with a distinct deed and place: " .. signal.outings[2].main)
    local broken = Fixtures.ArchiveClosure(root, T.mock, nil, "broken").outings[2]
    Check(Contains(broken.main, "I handed in the task after the fuse had been used.") and not Contains(broken.main, "the watchtower"),
        "without the preceding hand-in the second deed stands alone: " .. broken.main)
    for _, variant in ipairs({ "unrelated", "open", "incomplete", "otherTime", "wrongBuild" }) do
        local result = Fixtures.ArchiveClosure(root, T.mock, nil, variant).outings[2]
        Check(not Contains(result.main, "set off") and not Contains(result.main, "the fuse"),
            variant .. " cannot supply the finished chapter deed: " .. result.main)
    end
end
T.Section("A separate archived chapter earns a closing beat with a recorded preceding step")
local ferry = Fixtures.FerryChapter(root, T.mock)
local ferryGap = Fixtures.FerryChapter(root, T.mock, true)
local crossing = "I turned in “Reopen the Crossing”."
Check(Contains(ferry.main, "In The Foothills, I turned in “Count the Ferries”.\n\n" .. crossing)
    and not Contains(ferry.main, "Mend the Landing")
    and Contains(ferry.expanded, "Mend the Landing at 14:01"),
    "the last hand-in carries the chapter while its preceding errand stays in Details: " .. ferry.expanded)
Check(not Contains(ferryGap.main, crossing) and Contains(ferryGap.expanded, "Reopen the Crossing at 14:02"),
    "without the preceding step the last hand-in stays available as an ordinary detail: " .. ferryGap.expanded)
local noteAtLanding = "I left my spare line by the landing."
local ferryWithNote = Fixtures.FerryChapter(root, T.mock, false, noteAtLanding)
for _, outing in ipairs({ ferry, ferryWithNote }) do
    local count = 0
    for _, row in ipairs(outing.detailRows) do
        if Contains(row, "Mend the Landing") then count = count + 1 end
    end
    Eq(count, 1, "the routine hand-in has one journal detail row")
end
Check(Contains(ferryWithNote.main, noteAtLanding), "the author's own note stays visible in the main reading")
Check(Contains(ferryWithNote.expanded, "Mend the Landing at 14:01\n\nYour note\n" .. noteAtLanding),
    "expanded Copy keeps the note verbatim beside the hand-in: " .. ferryWithNote.expanded)

T.Section("Recorded quest developments outrank routine loot for the main reading")
for _, variant in ipairs({ "progress", "handIn", "busy", "mixed", "lootOnly", "accepted", "unverified", "lootNote" }) do
    local result = Fixtures.ActivityScene(root, T.mock, "questAndLoot", variant)
    local ore = "I saw Mira Reed pick up"
    local progress = "I made progress on “Supplies for the Crossing”"
    local turnedIn = "I turned in “Supplies for the Crossing”"
    CopyMatchesReading(result.main, result.readings[1], variant .. " main Copy follows the journal")
    if variant == "progress" or variant == "handIn" or variant == "busy" or variant == "mixed" then
        local expected = (variant == "progress" or variant == "busy") and (progress .. " at Red Rocks.") or turnedIn
        Check(Contains(result.main, expected) and not Contains(result.main, "Tin Ore"),
            "the confirmed quest development leads the outing: " .. result.main)
        Check(Contains(result.expanded, ore) and Contains(result.expanded, "Tin Ore"),
            "the companion loot and its details remain in expanded Copy")
        CopyMatchesReading(result.expanded, result.readings[2], variant .. " expanded Copy follows the journal")
        if variant == "mixed" then
            Check(not Contains(result.main, "Read the Road Signs") and Contains(result.expanded, "Read the Road Signs"),
                "the hand-in has priority over another quest's partial progress: " .. result.expanded)
        end
    elseif variant == "lootNote" then
        Check(Contains(result.main, ore) and Contains(result.main, "I kept a piece as a sample."),
            "an authored note keeps its loot passage in the main reading: " .. result.main)
    else
        Check(Contains(result.main, ore) and not (Contains(result.main, progress) or Contains(result.main, turnedIn)),
            "the observed loot can carry an outing without verified quest development: " .. result.main)
    end
end

T.Section("Confirmed required items tell the story of a named quest hand-in")
do
    local forge = Fixtures.QuestDelivery(root, T.mock, "ironforge")
    local delivery = "I brought the Copper Tablet to Warden Redstone in The High Seat."
    Eq(forge.tooltip, "I brought them the Copper Tablet.", "the recipient recalls what was delivered")
    Eq(forge.correctedTooltip, "I turned in “The Copper Accord” to them.",
        "only the hand-in survives removal of the delivery proof")
    Check(Contains(forge.main, delivery), "the treaty-shaped hand-in names the tablet from the quest dialog: " .. forge.main)
    Check(Contains(forge.main, "“Heirlooms of the Hall” to Harper Wick and “Rest for the Watch” to Tamsin Deepwell"),
        "the neighboring routine hand-ins still group: " .. forge.main)
    Check(not Contains(forge.main, "I spotted Warden Redstone"), "the delivery absorbs the same-stop sighting")
    Check(not Contains(forge.main, "A Reward") and Contains(forge.expanded, "14s"),
        "receipt details are separate from the item handed in")
    Check(Contains(forge.settled, delivery) and not Contains(forge.corrected, "Copper Tablet")
        and Contains(forge.corrected, "I took on “The Copper Accord” and handed it in to Warden Redstone"),
        "factual repair restores the generic hand-in if the item evidence is removed: " .. forge.corrected)
    CopyMatchesReading(forge.main, forge.readings[1], "the delivery follows the main reading")
    CopyMatchesReading(forge.expanded, forge.readings[2], "the delivery follows the expanded reading")
    local event = Fixtures.QuestDelivery(root, T.mock, "completedEvent")
    Check(Contains(event.main, delivery) and not Contains(event.main, "I finished the")
        and Contains(event.expanded, "I finished the objectives"),
        "readiness from the same stop supports the delivery from Details: " .. event.expanded)
    local supplies = Fixtures.QuestDelivery(root, T.mock, "supplies")
    Eq(supplies.tooltip, "I brought them the Watch Lanterns.", "a counted delivery recalls the goods in the plural")
    Check(Contains(supplies.main, "I brought the Watch Lanterns to Keeper Finch at Thelsamar."),
        "a different quest and counted stack use the same writer: " .. supplies.main)
    local pickup = Fixtures.QuestDelivery(root, T.mock, "pickup")
    Check(Contains(pickup.main, "I collected the Copper Tablet in The Commons. I brought it to Warden Redstone in The High Seat."),
        "pickup and matched delivery use one continuous account: " .. pickup.main)
    Check(Contains(pickup.expanded, "I turned in “The Copper Accord” at 14:06 and received 14s.")
        and not Contains(pickup.expanded, "For “The Copper Accord”, I received"),
        "the hand-in has one dated receipt in Details: " .. pickup.expanded)
    Check(Contains(pickup.settled, "I brought it to Warden Redstone")
        and Contains(pickup.corrected, "I collected Copper Tablet for “The Copper Accord”")
        and Contains(pickup.corrected, "I handed it in to Warden Redstone")
        and Contains(pickup.correctedDetails, "My reward was 14s."),
        "settled repair restores the objective and generic hand-in if the delivery proof is removed: " .. pickup.corrected)
    Eq(pickup.regenerated, pickup.settled, "explicit regeneration produces the same grounded scene")
    CopyMatchesReading(pickup.main, pickup.readings[1], "the joined scene follows the main reading")
    CopyMatchesReading(pickup.expanded, pickup.readings[2], "the joined scene follows the expanded reading")
    local function MainMoment(result, objective)
        for _, moment in ipairs(result.trace.moments) do
            local isObjective = moment.id:match("^quest%-objectives:") ~= nil
            if moment.kind == "quest" and moment.destination == "main" and isObjective == objective then return moment end
        end
        error("missing traced quest in " .. result.label)
    end
    local objective, handIn = MainMoment(pickup, true), MainMoment(pickup, false)
    Eq(handIn.reason, "combined-in-scene", "the decision trace identifies the joined hand-in")
    Eq(objective.lines[1], handIn.lines[1], "the trace places both actions in the same main paragraph")
    Check(objective.at < handIn.at and handIn.at == pickup.handInAt
        and objective.sources[1] and handIn.sources[1] and objective.sources[1] ~= handIn.sources[1],
        "the shared paragraph retains both recorded times and source identities")
    local row = pickup.trace.lines[handIn.lines[1]]
    Check(row.copied and row.section == "main" and Contains(row.text, "I brought it to Warden Redstone"),
        "the joined trace links to the actual copied paragraph")
    local removed = Fixtures.QuestDelivery(root, T.mock, "removedPickup")
    Check(Contains(removed.corrected, delivery) and not Contains(removed.corrected, "I collected"),
        "deleting pickup evidence makes the settled delivery name its item on its own: " .. removed.corrected)
    local separate = Fixtures.QuestDelivery(root, T.mock, "otherPickup")
    Check(Contains(separate.main, "I collected Vault Seal") and Contains(separate.main, delivery),
        "the objective cannot lend its item identity to a distinct delivery: " .. separate.main)
    local noted = Fixtures.QuestDelivery(root, T.mock, "interruptedPickup")
    Check(Contains(noted.main, "I checked the seal before leaving.") and Contains(noted.main, delivery)
        and not Contains(noted.main, "I brought it to"),
        "the player's note interrupts the flow and the resumed delivery states its object: " .. noted.main)
    CopyMatchesReading(noted.main, noted.readings[1], "Copy keeps the note verbatim in reading order")
    local notedPickup, notedHandIn = MainMoment(noted, true), MainMoment(noted, false)
    Check(notedPickup.lines[1] < notedHandIn.lines[1] and notedHandIn.reason ~= "combined-in-scene",
        "the trace keeps the noted pickup separate from the confirmed delivery")
    for _, variant in ipairs({ "briefOnly", "noSubmission", "differentNpc", "differentCycle", "cancelled", "unconfirmed" }) do
        local thin = Fixtures.QuestDelivery(root, T.mock, variant)
        Check(not Contains(thin.tooltip, "Copper Tablet"), variant .. " cannot prove a delivery on hover")
        Check(thin.brief and not thin.item and not Contains(thin.main, "I brought"),
            variant .. " cannot borrow a delivery from the brief or from another dialog: " .. thin.main)
        Eq(Contains(thin.main, "handed in “The Copper Accord”") or Contains(thin.main, "and handed it in"), variant ~= "unconfirmed",
            variant .. " needs a confirmed hand-in even for generic wording")
    end
end

T.Section("Witnessed hand-ins and quest endings keep their own evidence")
do
    local witnessed = Fixtures.QuestDelivery(root, T.mock, "witnessed")
    Check(Contains(witnessed.main, "“Heirlooms of the Hall” to Harper Wick and “Rest for the Watch” to Tamsin Deepwell")
        and not Contains(witnessed.main, "I spotted Warden Redstone"),
        "nearby witnesses neither split ordinary hand-ins nor repeat a verified recipient: " .. witnessed.main)
    Check(Contains(witnessed.expanded, "Mira Reed was nearby for the hand-in of “The Copper Accord”"),
        "the witnessed hand-in remains searchable in Details")
    local milestone = Fixtures.QuestDelivery(root, T.mock, "witnessedMilestone")
    Check(Contains(milestone.main, "I handed in “The Copper Accord” to Warden Redstone in The High Seat.")
        and not Contains(milestone.main, "I spotted Warden Redstone"),
        "a named quest milestone absorbs the sighting without becoming a routine receipt: " .. milestone.main)
    local joint = Fixtures.QuestDelivery(root, T.mock, "jointWitness")
    Check(Contains(joint.main, "Mira Reed and I handed in “The Copper Accord”."),
        "an independently confirmed shared hand-in keeps the shared action")
    local busy = Fixtures.QuestEndings(root, T.mock, "busy")
    for _, recipient in ipairs({ "Keeper Finch", "Ranger Mere", "Lookout Ash" }) do
        Check(Contains(busy.main, recipient), "the crowded passage closes each visible, verified quest: " .. busy.main)
    end
    local separate = Fixtures.QuestEndings(root, T.mock, "differentAttempt")
    Check(not Contains(separate.main, "Lookout Ash") and Contains(separate.expanded, "Lookout Ash"),
        "an independent attempt cannot borrow an earlier pickup's prominence: " .. separate.expanded)
    local stages = Fixtures.QuestEndings(root, T.mock, "stages")
    Check(Contains(stages.main, "I handed in the next part of “The Road Ledger” to Keeper Finch"),
        "an observed prerequisite distinguishes the later same-title hand-in: " .. stages.main)
    Check(Contains(stages.settled, "the next part") and not Contains(stages.corrected, "the next part")
        and Contains(stages.corrected, "I took on “The Road Ledger” and handed it in to Keeper Finch"),
        "erasing the earlier proof preserves the standalone hand-in in the repaired reading: " .. stages.corrected)
    local chronicle = Fixtures.QuestEndings(root, T.mock, "chronicleStages")
    Check(Contains(chronicle.main, "I handed in the next part of “The Road Ledger” to Keeper Finch"),
        "two matching own hand-ins can corroborate adjacent indexed stages: " .. chronicle.main)
    local unlinked = Fixtures.QuestEndings(root, T.mock, "unlinkedStages")
    Check(not Contains(unlinked.main, "next part") and Contains(unlinked.main, "and handed it in to Keeper Finch"),
        "two matching titles alone do not establish sequence: " .. unlinked.main)
end

T.Section("Separate outings follow recorded milestones of the same quest attempt")
local attempt = Fixtures.QuestAttempt(root, T.mock, "milestones")
local firstLink, nextLink, lastLink = attempt.opening.links[1] or {}, attempt.middle.links[1] or {}, attempt.closing.links[1] or {}
Check(#attempt.before.links == 0 and not Contains(attempt.before.main, "turned in"),
    "the first outing only knows the recorded progress before the later evidence arrives")
Eq(firstLink.target, attempt.second, "progress links to the next recorded milestone before the later hand-in")
Check(firstLink.opened and nextLink.opened and lastLink.opened, "the milestone links open their dated outings")
Eq(nextLink.target, attempt.last, "the completion links forward to the hand-in")
Eq(lastLink.target, attempt.second, "the hand-in recalls the latest recorded work on this attempt")
Check(not Contains(attempt.opening.main, "ready to turn in") and not Contains(attempt.middle.main, "turned in")
    and Contains(attempt.closing.main, "I’d finished the work for “Report from the Old Road”"),
    "the current prose follows the evidence available on each date")

local partial = Fixtures.QuestAttempt(root, T.mock, "progressOnly")
Eq((partial.closing.links[1] or {}).target, partial.first, "a hand-in can refer back to verified partial progress")
Check(Contains(partial.closing.main, "I’d made progress on “Report from the Old Road”")
    and not Contains(partial.closing.main, "finished the work"), "partial progress never becomes completed objectives")

for _, variant in ipairs({ "differentAttempt", "missingCycle", "noCycle", "failed" }) do
    local separate = Fixtures.QuestAttempt(root, T.mock, variant)
    Check(#separate.opening.links == 0 and #separate.closing.links == 0,
        variant .. " leaves the earlier work and later hand-in separate")
    Check(Contains(separate.closing.main, "I handed in “Report from the Old Road” to Keeper Rowan")
        and not Contains(separate.closing.main, "I’d "), "the standalone hand-in keeps its own evidence: " .. separate.closing.main)
end
local hidden = Fixtures.QuestAttempt(root, T.mock, "hidden")
Check((hidden.closing.links[1] or {}).target == hidden.first and not Contains(hidden.closing.main, "finished the work"),
    "a hidden completion cannot supply the link or the callback")

T.Section("Fictional captures run through the production dated reader and Copy")
local readings = Fixtures.Run(root, T.mock)
Eq(#readings, 5, "the replay covers the quest trace and four Wetlands variants")
for _, result in ipairs(readings) do
    T.Section(result.label)
    Eq(#result.readings, 2, "the reader offers main and expanded Copy")
    CopyMatchesReading(result.main, result.readings[1], "main Copy follows the dated reading")
    CopyMatchesReading(result.expanded, result.readings[2], "expanded Copy follows the dated reading")
    Eq(Contains(result.main, "turned in") or Contains(result.main, "turned the quest in"), result.turnedIn,
        "only a retained turn-in appears in the main Copy")
    Eq(Contains(result.expanded, "turned in") or Contains(result.expanded, "turned the quest in"), result.turnedIn,
        "only a retained turn-in appears in expanded Copy")
    if result.key == "quest" then
        Check(Contains(result.main, "At The Crossroads, I turned in “Surveying the Ridge”. A little later, I reached level 11."),
            "the hand-in and following level-up close the recorded stop together")
        Eq(result.quests[2].encounter, nil, "partial progress observed before combat stays separate")
        Check(Contains(result.main, "Then I died there."), "the observed death belongs to the established fight location")
    else
        local linked = result.key == "inCombat" or result.key == "noHandIn"
        local joined = false
        for _, row in ipairs(result.readings[1].rows) do
            if Contains(row, "Bram Ash") and Contains(row, "Dispatch") then joined = true; break end
        end
        Eq(joined, linked, "the named deed and quest item share a paragraph only inside the linked fight")
        Eq(select(2, result.main:gsub("A Dispatch for Menethil", "")), result.turnedIn and 0 or 1,
            "the resolved scene leads with the item and an open undertaking still has its name")
        if result.turnedIn then
            Check(Contains(result.expanded, "Turned in “A Dispatch for Menethil” at "),
                "the named and timed hand-in remains available in Details")
        end
        Eq(select(2, result.main:gsub("Saltspray Glen", "")), linked and 1 or 2,
            "the landmark is named once per independent paragraph")
        for _, reading in ipairs(result.readings) do
            local item, handIn
            for i, row in ipairs(reading.rows) do
                if Contains(row, "I collected Dispatch") or Contains(row, "I picked up Dispatch") then item = i end
                if Contains(row, "turned the quest in") then handIn = i end
            end
            Check(item and (result.turnedIn and handIn == item or not result.turnedIn and not handIn),
                "only a recorded hand-in closes the item paragraph")
        end
        Check(Contains(result.main, "Bram Ash") and Contains(result.main, "Mira Reed"),
            "the named deed and its recipient survive")
        Check(Contains(result.expanded, "Alder Moss") and Contains(result.expanded, "I grouped with Bram Ash."),
            "expanded Copy keeps the retained party join and routine activity")
        Eq(select(2, result.expanded:gsub("I took on", "")), 1, "expanded Copy tells the quest acceptance once")
    end
end

T.Section("A final item and a named hand-in give the outing one ending")
local pickup = "I collected the last Ridge Bloom I needed for “Supplies for the Watch” at Red Rocks."
local handIn = "I handed it in to Sella Marsh at Bloodhoof Village. My reward was Watchkeeper Boots."
local camp = "I set out my Camp Chair at Bloodhoof Village."
local wolf = "Mira Reed brought down a Prairie Wolf."
for _, variant in ipairs({ "solo", "guest", "open", "note", "quiet", "quietCompany", "campNote", "road" }) do
    local result = Fixtures.QuestWithAnEnding(root, T.mock, variant)
    CopyMatchesReading(result.main, result.readings[1], variant .. " main Copy follows the dated reading")
    if result.expanded then
        CopyMatchesReading(result.expanded, result.readings[2], variant .. " expanded Copy follows the dated reading")
    end
    if variant == "solo" or variant == "guest" or variant == "campNote" then
        local company = variant ~= "solo" and " Bram Ash was on it too." or ""
        Check(Contains(result.main, pickup .. company .. " " .. handIn),
            "the same quest resolves in one paragraph across two named stops: " .. result.main)
        Eq(select(2, result.main:gsub("Supplies for the Watch", "")), 1, "the story names the quest once")
        Check(Contains(result.expanded, "I took on “Supplies for the Watch”."), "the acceptance remains available")
        Check(not Contains(result.main, wolf) and Contains(result.expanded, wolf),
            "the independent routine kill remains in expanded Copy with its actor: " .. result.expanded)
    elseif variant == "open" then
        Check(Contains(result.main, pickup .. " Bram Ash was on it too.") and not Contains(result.main, "Sella Marsh"),
            "the quest remains unresolved without a hand-in")
    elseif variant == "note" then
        Check(Contains(result.main, pickup .. " Bram Ash was on it too.\n\nYour note\nI kept the empty basket.")
            and Contains(result.main, "“Supplies for the Watch”") and Contains(result.main, "Sella Marsh"),
            "an item note stays with the item and precedes its standalone hand-in")
    end
    if variant == "solo" or variant == "guest" then
        Check(not Contains(result.main, camp) and Contains(result.expanded, camp),
            "standalone setup stays available in expanded Copy: " .. result.expanded)
    elseif variant == "quiet" or variant == "quietCompany" or variant == "campNote" then
        Check(Contains(result.main, camp), "quiet and annotated campsite moments remain visible")
    end
    if variant == "quietCompany" then
        Check(not Contains(result.main, "Mira Reed") and Contains(result.expanded, "Mira Reed"),
            "the one activity leads while observed company remains available in expanded Copy: " .. result.main)
    end
    if variant == "road" then
        Check(Contains(result.main, "I reached Mulgore. " .. wolf),
            "the routine fight keeps a distinct recorded road arrival in the story: " .. result.main)
    end
    if variant == "guest" then
        CopyMatchesReading(result.settled, result.readings[3], "settled Copy follows the published reading")
        local body = result.main:match("^.-\n\n(.*)$")
        Eq(result.settled:sub(-#body), body, "the published reading preserves the quest arc and foreground selection")
        local block
        for _, saved in ipairs(result.blocks) do
            if Contains(saved.text, pickup) then block = saved; break end
        end
        local predicates = {}
        for _, claim in ipairs(block and block.claims or {}) do predicates[#predicates + 1] = claim.predicate end
        Check(block and block.claimsComplete, "settlement grounds the entire quest paragraph: " .. table.concat(predicates, ", "))
        local item, guest, ending, reward = unpack(block.claims)
        Eq(item.predicate, "quest.objectives-met", "the item has its own objective evidence")
        Eq(guest.predicate, "quest.same-quest", "the guest is credited only for the quest overlap")
        Eq(ending.predicate, "quest.turned-in", "the hand-in has its own recorded evidence")
        Eq(reward.predicate, "quest.reward", "the reward retains its independent receipt")
        Eq(item.last, ending.last, "the pronoun and its quest name remain together for later repairs")
    end
end

T.Section("A recorded approach puts the quest scene in context")
do
    local result = Fixtures.QuestWithAnEnding(root, T.mock, "flightApproach")
    local flight = result.main:find("I flew to Mulgore.", 1, true)
    local item = result.main:find("Ridge Bloom", 1, true)
    Check(flight and item and flight < item, "the flight into the scene's area introduces the quest: " .. result.main)
    Check(not Contains(result.main, "Old Camp") and not Contains(result.main, "The Landing")
        and Contains(result.expanded, "Old Camp") and Contains(result.expanded, "The Landing"),
        "routine stops stay available in Details without interrupting the scene's approach: " .. result.main)
    Eq(select(2, result.expanded:gsub("Old Camp", "")), 1, "the expanded reading keeps one account of the ordinary stop")
    CopyMatchesReading(result.main, result.readings[1], "the selected approach and scene read the same in the journal and Copy")
    local detour = Fixtures.QuestWithAnEnding(root, T.mock, "flightDetour")
    Check(Contains(detour.main, "Old Camp") and Contains(detour.main, "I flew to Wetlands.")
        and Contains(detour.main, "Ridge Bloom"), "an unrelated flight stays independent of the later quest: " .. detour.main)
    for _, variant in ipairs({ "flightReturn", "flightReturnOrigin" }) do
        local returned = Fixtures.QuestWithAnEnding(root, T.mock, variant)
        Check(Contains(returned.main, "Old Camp") and Contains(returned.main, "Ridge Bloom"),
            "leaving and coming back keeps the earlier visit separate: " .. returned.main)
    end
end

T.Section("A recorded source can add one fact to a specific outdoor scene")
do
    local detail = "Red Rocks once marked the southern edge of the old cattle road."
    local page = Fixtures.QuestWithAnEnding(root, T.mock, "bookLore")
    local passage = "“The Drover’s Ledger” says " .. detail
    local action = "I got the last Ridge Bloom I needed at Red Rocks and turned the quest in at Bloodhoof Village."
    local ending = action .. " My reward was Watchkeeper Boots."
    local pickup = "I got the last Ridge Bloom I needed at Red Rocks."
    local handIn = "I turned in the quest at Bloodhoof Village."
    local scene = pickup .. " " .. passage .. " " .. handIn .. " My reward was Watchkeeper Boots."
    Check(Contains(page.main, scene), "the book sits between the recorded pickup and hand-in: " .. page.main)
    Check(not Contains(page.main, "close the gate") and not Contains(page.main, "kept the key"),
        "neighbouring sentences from the page stay in the source")
    CopyMatchesReading(page.main, page.readings[1], "the reading and Copy weave the same book fact")
    CopyMatchesReading(page.expanded, page.readings[2], "expanded Copy follows the same order")
    Check(Contains(page.settled, scene), "the source line keeps the same position in a settled outing: " .. page.settled)
    CopyMatchesReading(page.settled, page.readings[3], "settled Copy follows the reading")
    Check(page.clearedCopy, "deleting the source clears the open Copy box that held its words")
    Check(not Contains(page.removedLore, "old cattle road") and Contains(page.removedLore, ending),
        "deleting the source removes its contribution from a settled outing while preserving the quest")

    local dialogue = Fixtures.QuestWithAnEnding(root, T.mock, "dialogueLore")
    Check(Contains(dialogue.main, pickup .. " Keeper Rowan had said " .. detail .. " " .. handIn),
        "the dialogue recalls the earlier speaker's words beside the pickup")
    local road = Fixtures.QuestWithAnEnding(root, T.mock, "roadLore")
    local arrival = "I reached Mulgore."
    Check(Contains(road.main, arrival .. " " .. scene),
        "the arrival stays before the pickup, source and hand-in: " .. road.main)
    Check(Contains(road.settled, arrival .. " " .. scene),
        "the same scene order survives settlement: " .. road.settled)
    CopyMatchesReading(road.main, road.readings[1], "the source at an interior break survives Copy")
    local legacy = Fixtures.QuestWithAnEnding(root, T.mock, "legacyLore")
    Check(Contains(legacy.main, arrival .. " " .. scene) and Contains(legacy.settled, arrival .. " " .. ending)
        and not Contains(legacy.settled, passage),
        "an older settled reading with no claims preserves the arrival and quest in order: " .. legacy.settled)
    local foraging = Fixtures.ActivityScene(root, T.mock, "gathering", "bookLore")
    Check(Contains(foraging.main, "“The Ferryman’s List” says Stonebrook Ford served as a crossing for mill carts. "
        .. "I picked Peacebloom and Silverleaf at Stonebrook Ford."),
        "a source can also introduce a different place and its local activity: " .. foraging.main)
    CopyMatchesReading(foraging.main, foraging.readings[1], "gathering Copy follows the source and local activity")
    local note = Fixtures.QuestWithAnEnding(root, T.mock, "notedLore")
    Check(Contains(note.main, "Your note\nI kept the empty basket.") and not Contains(note.main, "old cattle road"),
        "the player’s note keeps its wording and precedence at the anchor: " .. note.main)
    for _, variant in ipairs({ "unrelatedLore", "lateLore" }) do
        local contrast = Fixtures.QuestWithAnEnding(root, T.mock, variant)
        Check(Contains(contrast.main, "Ridge Bloom") and not Contains(contrast.main, "old cattle road"),
            "an unrelated or later source stays out of the quest scene: " .. contrast.main)
    end
end

T.Section("A final item and an unnamed hand-in join when adjacent in the main story")
local blooms = "I got the last Ridge Bloom I needed at Red Rocks and turned the quest in"
for _, example in ipairs({ { "unnamed", blooms .. " at Bloodhoof Village." }, { "unknownPlace", blooms .. "." },
    { "withLoot", blooms .. " at Bloodhoof Village." } }) do
    local result = Fixtures.QuestWithAnEnding(root, T.mock, example[1])
    Check(Contains(result.main, example[2]),
        "the concrete pickup leads into the hand-in using the available place evidence: " .. result.main)
    Check(not Contains(result.main, "Supplies for the Watch") and Contains(result.expanded, "Turned in “Supplies for the Watch” at "),
        "the exact quest name is available in Details beside its hand-in evidence: " .. result.expanded)
    CopyMatchesReading(result.main, result.readings[1], "the joined quest reads the same in the journal and Copy")
    CopyMatchesReading(result.expanded, result.readings[2], "the expanded Copy keeps the journal's chronological account")
    if example[1] == "withLoot" then
        Check(not Contains(result.main, "Tin Ore") and Contains(result.expanded, "I saw Mira Reed pick up 6"),
            "the intervening routine loot remains attributed in Details: " .. result.expanded)
    end
end
local interrupted = Fixtures.QuestWithAnEnding(root, T.mock, "intervening")
local pickupAt = interrupted.main:find(pickup, 1, true)
local levelAt = interrupted.main:find("I reached level 13", 1, true)
local receiptAt = interrupted.main:find("I turned in “Supplies for the Watch”", 1, true)
Check(pickupAt and levelAt and receiptAt and pickupAt < levelAt and levelAt < receiptAt,
    "an intervening milestone stays between the recorded pickup and the independently named hand-in: " .. interrupted.main)

T.Section("timed transitions between independently recorded outing scenes")
local localMilestone = Fixtures.QuestWithAnEnding(root, T.mock, "locatedMilestone")
local laterLevel = "A little later, I reached level 13 there."
for _, view in ipairs({ localMilestone.main, localMilestone.settled }) do
    Check(Contains(view, pickup .. "\n\n" .. laterLevel .. "\n\nI turned in “Supplies for the Watch”"),
        "the recorded pickup, local level and hand-in stay distinct and in order: " .. view)
end
CopyMatchesReading(localMilestone.main, localMilestone.readings[1], "the timed milestone reads the same in the diary and Copy")
local notedMilestone = Fixtures.QuestWithAnEnding(root, T.mock, "notedMilestone")
Check(Contains(notedMilestone.main, "I reached level 13 at Red Rocks.") and Contains(notedMilestone.main, "I kept the empty basket.")
    and not Contains(notedMilestone.main, laterLevel), "an authored beat keeps its own wording and place: " .. notedMilestone.main)
local studyMilestone = Fixtures.QuestWithAnEnding(root, T.mock, "studyMilestone")
Check(Contains(studyMilestone.main, pickup .. "\n\nI visited Winterhoof Water Well.\n\nI reached level 13 at Red Rocks."),
    "an intervening place study leaves the milestone's location explicit: " .. studyMilestone.main)

local delayedFlight = Fixtures.QuestWithAnEnding(root, T.mock, "flightLater")
local flightPickup = "I got the last Ridge Bloom I needed at Owl Ridge and turned the quest in at Bloodhoof Village."
local laterPickup = "Later, " .. flightPickup
for _, view in ipairs({ delayedFlight.main, delayedFlight.settled }) do
    Check(Contains(view, "I flew to Mulgore.\n\n" .. laterPickup),
        "later work starts after the recorded arrival without assigning a purpose to the trip: " .. view)
end
CopyMatchesReading(delayedFlight.main, delayedFlight.readings[1], "the timed travel transition is shared by the diary and Copy")
local flightAside = Fixtures.QuestWithAnEnding(root, T.mock, "flightAside")
local flightAt = flightAside.main:find("I flew to Mulgore.", 1, true)
local sideAt = flightAside.main:find("Prairie Wolf", 1, true)
local delayedItemAt = flightAside.main:find(flightPickup, 1, true)
Check(flightAt and sideAt and delayedItemAt and flightAt < sideAt and sideAt < delayedItemAt
    and not Contains(flightAside.main, laterPickup), "the travel cue does not skip a visible close call: " .. flightAside.main)
local differentArrival = Fixtures.QuestWithAnEnding(root, T.mock, "flightLaterDetour")
Check(Contains(differentArrival.main, "I flew to Wetlands.\n\n"
    .. "I collected the last Ridge Bloom I needed for “Supplies for the Watch” at Owl Ridge."),
    "an equally long gap after a flight to another region keeps both scenes independent: " .. differentArrival.main)
local lootNote = Fixtures.QuestWithAnEnding(root, T.mock, "annotatedLoot")
local itemAt = lootNote.main:find(pickup, 1, true)
local noteAt = lootNote.main:find("I marked the vein.", 1, true)
local handInAt = lootNote.main:find("I turned in “Supplies for the Watch”", 1, true)
Check(itemAt and noteAt and handInAt and itemAt < noteAt and noteAt < handInAt,
    "an authored intervening loot note keeps its place before the standalone hand-in: " .. lootNote.main)
local crossing = Fixtures.QuestWithAnEnding(root, T.mock, "roadBetween")
local crossingItem = crossing.main:find(pickup, 1, true)
local crossingArrival = crossing.main:find("I reached The Barrens.", 1, true)
local crossingHandIn = crossing.main:find("I turned in “Supplies for the Watch”", 1, true)
Check(crossingItem and crossingArrival and crossingHandIn and crossingItem < crossingArrival and crossingArrival < crossingHandIn,
    "a recorded road arrival keeps its place between the item and hand-in: " .. crossing.main)
local older = Fixtures.QuestWithAnEnding(root, T.mock, "olderLootEdition")
Check(Contains(older.settled, "Tin Ore") and select(2, older.corrected:gsub("Tin Ore", "")) == 1,
    "a published loot line does not also appear in Details: " .. older.corrected)

T.Section("An ordinary fight does not break an observed quest delivery")
do
    local ending = "I brought Sella Marsh the blooms she needed for the watch’s lamps."
    for _, variant in ipairs({ "namedFight", "anonymousFight" }) do
        local result = Fixtures.QuestWithAnEnding(root, T.mock, variant)
        Check(Contains(result.main, pickup .. " " .. ending), variant .. " leaves the quest joined: " .. result.main)
        Check(Contains(result.settled, pickup .. " " .. ending), variant .. " stays joined in settled Copy: " .. result.settled)
        CopyMatchesReading(result.main, result.readings[1], variant .. " Copy follows the dated reading")
        if variant == "namedFight" then
            Check(not Contains(result.main, wolf) and Contains(result.expanded, wolf) and Contains(result.settledDetails, wolf),
                "the credited fight is still available in Details before and after settlement")
        end
    end
end

T.Section("The dated story resumes a verified delivery after a meaningful side scene")
do
    local ending = "I brought Sella Marsh the blooms she needed for the watch’s lamps."
    for _, example in ipairs({
        { "closeFight", "Prairie Wolf" }, { "interveningGift", "I received Trail Staff from Mira Reed." },
        { "notedFight", "Your note\nI kept watch by the fence.", true },
        { "twoAttempts", "I took on “A Letter for the Watch” and handed it in to Alder Moss at Red Rocks.", true },
    }) do
        local result = Fixtures.QuestWithAnEnding(root, T.mock, example[1])
        for _, reading in ipairs({ result.main, result.expanded, result.settled, result.settledDetails }) do
            local itemAt = reading:find(pickup, 1, true)
            local sideAt = reading:find(example[2], 1, true)
            local receiptAt = reading:find((example[3] and "\n\n" or "\n\nLater, ") .. ending, 1, true)
            Check(itemAt and sideAt and receiptAt and itemAt < sideAt and sideAt < receiptAt,
                example[1] .. " keeps the intervening moment and supported ending in order: " .. reading)
            local endingAt = assert(reading:find(ending, receiptAt, true))
            Check(not reading:find(ending, endingAt + #ending, true), "the ending appears once")
        end
        CopyMatchesReading(result.main, result.readings[1], example[1] .. " Copy follows the dated reading")
        CopyMatchesReading(result.settled, result.readings[3], example[1] .. " Copy follows the settled reading")
    end
end

T.Section("The reviewed quest ending tells what happened at the hand-in")
local ending = "I brought Sella Marsh the blooms she needed for the watch’s lamps."
local tailored = Fixtures.QuestWithAnEnding(root, T.mock, "manuscript")
local passage = pickup .. " Bram Ash was on it too. " .. ending .. " My reward was Watchkeeper Boots."
CopyMatchesReading(tailored.main, tailored.readings[1], "tailored passage follows dated Copy")
CopyMatchesReading(tailored.expanded, tailored.readings[2], "tailored passage follows expanded Copy")
Check(Contains(tailored.main, passage), "the item and credited companion lead into the authored ending: " .. tailored.main)
Check(not Contains(tailored.main, "I handed it in") and not Contains(tailored.main, wolf)
    and Contains(tailored.expanded, wolf), "the manuscript resolves the quest and the unrelated fight goes to Details")
Check(Contains(tailored.expanded, "I handed in “Supplies for the Watch” to Sella Marsh at Bloodhoof Village."),
    "expanded Copy retains the recorded hand-in landmark")
Check(Contains(tailored.settled, passage), "the same quest story settles")
local authoredBlock
for _, saved in ipairs(tailored.blocks) do
    if Contains(saved.text, ending) then authoredBlock = saved; break end
end
Check(authoredBlock and authoredBlock.claimsComplete, "the settled manuscript and observations are all grounded")
local itemClaim, guestClaim, manuscriptClaim, receiptClaim = unpack(authoredBlock.claims)
Eq(itemClaim.predicate, "quest.objectives-met", "the recorded item keeps its claim")
Eq(guestClaim.predicate, "quest.same-quest", "the guest keeps their recorded role")
Eq(manuscriptClaim.arguments.passage, "quest:watch:completion", "settlement keeps the exact passage identity")
Eq(receiptClaim.predicate, "quest.turned-in", "the manuscript also binds the ordinary hand-in")
Eq(authoredBlock.claims[#authoredBlock.claims].predicate, "quest.reward", "the verified reward keeps its separate receipt")
Check(Contains(tailored.corrected, pickup .. " Bram Ash was on it too. I handed it in to Alder Moss at Bloodhoof Village."
    .. " My reward was Watchkeeper Boots.") and not Contains(tailored.corrected, ending),
    "repair replaces a contradicted manuscript and retains the other facts: " .. tailored.corrected)
local missing = Fixtures.QuestWithAnEnding(root, T.mock, "missingRecipient")
Check(Contains(missing.settled, passage) and Contains(missing.corrected, pickup .. " Bram Ash was on it too. "
    .. "I turned in the quest at Bloodhoof Village. My reward was Watchkeeper Boots.")
    and not Contains(missing.corrected, ending), "repair keeps an unnamed hand-in and its reward: " .. missing.corrected)
T.Section("A settled quest repairs the same facts as the draft")
for _, label in ipairs({ "recipient", "landmark", "deleted" }) do
    local draft = Fixtures.QuestWithAnEnding(root, T.mock, "campNote", nil, label, true)
    local book = Fixtures.QuestWithAnEnding(root, T.mock, "campNote", nil, label)
    if label == "recipient" then
        Check(Contains(book.settled, "Sella Marsh"), "the generic recipient was published")
    elseif label == "landmark" then
        Check(Contains(book.settled, ending) and Contains(book.settledDetails, "Bloodhoof Village"),
            "the manuscript was published and its hand-in has the recorded landmark")
    end
    for _, result in ipairs({ draft, book }) do
        local first = result.settled and 5 or 3
        CopyMatchesReading(result.corrected, result.readings[first], label .. " corrected Copy follows the reader")
        CopyMatchesReading(result.correctedDetails, result.readings[first + 1], label .. " expanded Copy follows the reader")
        Eq(result.reopened, result.corrected, label .. " survives reopening the diary")
        Eq(result.reopenedDetails, result.correctedDetails, label .. " survives reopening expanded Copy")
        Check(Contains(result.corrected, "Ridge Bloom") and Contains(result.corrected, "I mended a strap here."),
            label .. " keeps the pickup and verbatim unrelated note: " .. result.corrected)
        if label == "deleted" then
            Check(not Contains(result.correctedDetails, "Watchkeeper Boots") and not Contains(result.correctedDetails, "handed in")
                and not Contains(result.correctedDetails, "I turned in"),
                "deletion removes the unsupported outcome and its dependent reward: " .. result.correctedDetails)
        else
            Check(Contains(result.corrected, "Watchkeeper Boots"), label .. " keeps the verified reward: " .. result.corrected)
            if label == "landmark" then
                Check(Contains(result.corrected, ending)
                    and not Contains(result.correctedDetails, "to Sella Marsh at Bloodhoof Village."),
                    "the eligible manuscript survives and the obsolete hand-in landmark disappears from expanded Copy")
            elseif label == "recipient" then
                Check(Contains(result.corrected, "I turned in the quest at Bloodhoof Village."),
                    "the unnamed hand-in still names the supported place")
                Check(not Contains(result.correctedDetails, "Sella Marsh"), "the correction removes the recipient from expanded Copy")
            end
        end
    end
    for text, key in pairs(book.settledBlocks) do
        if not Contains(text, "Supplies for the Watch") and not Contains(text, "Ridge Bloom") then
            Eq(book.repairedBlocks[text], key, label .. " preserves unrelated sealed wording, key and anchor: " .. text)
        end
    end
end

local noted = Fixtures.QuestWithAnEnding(root, T.mock, "manuscriptNote")
Check(Contains(noted.main, pickup .. " Bram Ash was on it too.\n\nYour note\nI kept the empty basket.\n\n" .. ending),
    "an attached note keeps the two parts distinct and in order: " .. noted.main)
local different = Fixtures.QuestWithAnEnding(root, T.mock, "differentRecipient")
Check(not Contains(different.main, ending)
    and Contains(different.main, "I handed it in to Alder Moss at Bloodhoof Village."),
    "a different recipient keeps the evidence-backed fallback: " .. different.main)
local recap = Fixtures.QuestWithAnEnding(root, T.mock, "manuscriptRecap")
Check(Contains(recap.main, pickup .. " Bram Ash was on it too. " .. handIn)
    and not Contains(recap.main, "I gathered the blooms"), "the receipt closes a preparation-only passage: " .. recap.main)
Eq(select(2, recap.main:gsub("Ridge Bloom", "")), 1, "the final pickup appears once")
local body = recap.main:match("^.-\n\n(.*)$")
Eq(recap.settled:sub(-#body), body, "ordinary rereading preserves the settled ending")
local recapNote = Fixtures.QuestWithAnEnding(root, T.mock, "recapNote")
Check(Contains(recapNote.main, pickup .. " Bram Ash was on it too.\n\nYour note\nI kept the empty basket.\n\n"
    .. "I handed in “Supplies for the Watch” to Sella Marsh at Bloodhoof Village. My reward was Watchkeeper Boots."),
    "preparation preserves the note and a separate hand-in: " .. recapNote.main)
local object = Fixtures.QuestWithAnEnding(root, T.mock, "objectEnding")
local offering = "I placed the blooms in the watch’s offering bowl."
Check(Contains(object.main, pickup .. " Bram Ash was on it too. " .. offering .. " My reward was Watchkeeper Boots.")
    and not Contains(object.main, "I turned in"), "the object ending resolves the undertaking: " .. object.main)
Eq(select(2, object.main:gsub(offering, "")), 1, "the object ending appears once")
local open = Fixtures.QuestWithAnEnding(root, T.mock, "openManuscript")
Check(Contains(open.main, pickup) and not Contains(open.main, ending) and not Contains(open.main, "Watchkeeper Boots"),
    "a catalogue ending requires a recorded hand-in")

T.Section("Only an uninterrupted, unnoted stop shares a hand-in and level paragraph")
local ending = "I turned in “Surveying the Ridge” at The Crossroads.\n\nI reached level 11 at The Crossroads."
local interrupted = Fixtures.Quest(root, T.mock, function(ns)
    local journey = ns.Journey.Mine()
    local pin = journey.levels[11]
    local stop = assert(journey.open.c)
    Check(stop.stop and stop.since < pin.at, "the fixture records a stop around the level-up")
    stop.since = pin.at
    ns.Journey.Touch()
end)
Check(Contains(interrupted.main, ending), "matching place names alone cannot join the events: " .. interrupted.main)
local marked = Fixtures.Quest(root, T.mock, function(ns)
    local pin = ns.Journey.Mine().levels[11]
    ns.JournalMemories.SetEncounterNote(ns.ownGUID, { ref = "level-milestone:11", at = pin.at }, "I kept the rope offcuts.")
end)
Check(Contains(marked.main, ending) and Contains(marked.main, "I kept the rope offcuts."),
    "an attached note keeps the milestone at its own paragraph")
local simultaneous = Fixtures.Quest(root, T.mock, function(ns)
    local journey = ns.Journey.Mine()
    journey.levels[11].at = journey.questEpisodes[#journey.questEpisodes].t
    ns.Journey.Touch()
    ns.UI.RefreshJourneyPage(false)
end)
Check(Contains(simultaneous.main, "I reached level 11 at The Crossroads. I turned in “Surveying the Ridge”."),
    "same-second events share the stop in reading order without stating that one caused the other")

T.Section("A hand-in keeps its rewards before a later milestone")
do
    Check(not Contains(readings[1].expanded, "My reward was"), "the zero-copper hand-in has no reward sentence")
    local function RewardReading(variant)
        return Fixtures.Quest(root, T.mock, function(ns)
            local j = ns.Journey.Mine()
            local handIn = j.questEpisodes[#j.questEpisodes]
            local level = j.levels[11]
            handIn.moneyReward = 12345
            if variant == "item" then
                ns.Quests.RecordItemReward(j, { questID = handIn.questID, link = "|Hitem:91986|h[Watchkeeper Boots]|h" },
                    handIn.t, handIn.t)
            elseif variant == "tie" then
                level.at = handIn.t
            elseif variant == "note" then
                ns.JournalMemories.SetEncounterNote(ns.ownGUID, { ref = "quest:" .. handIn.questID .. ":" .. handIn.cycle,
                    at = handIn.t }, "I counted the coins twice.")
            elseif variant == "pair" then
                local npc = { id = 91900, name = "Sella Marsh" }
                handIn.handInNpcID, handIn.handInNpcName = npc.id, npc.name
                ns.Quests.TurnIn(j, 90101, handIn.t + 5, "The Watch Reports", 50, 75, npc)
            end
            ns.Journey.Revise(j, "questEpisodes", handIn)
            if variant == "repair" then
                T.mock.now = T.mock.now + ns.Sittings.GAP + 120
                ns.UI.YourDiary.BookText.Settle(T.mock.now)
                local found
                for _, edition in pairs(ns.PublishedBook.Editions(ns.ownGUID)) do
                    for _, part in ipairs(edition.parts) do
                        for _, block in ipairs(part.blocks) do
                            if Contains(block.text, "1g 23s 45c") then
                                found = block.claimsComplete and Contains(block.text, "level 11")
                            end
                        end
                    end
                end
                Check(found, "the settled stop keeps the payment and level as evidenced claims")
                handIn.moneyReward = 0
                ns.Journey.Revise(j, "questEpisodes", handIn)
            end
            ns.UI.RefreshJourneyPage(false)
        end)
    end
    for _, variant in ipairs({ "paid", "item", "tie", "note", "pair", "repair" }) do
        local result = RewardReading(variant)
        for i, mode in ipairs({ "main", "expanded" }) do
            local text = result[mode]
            CopyMatchesReading(text, result.readings[i], mode .. " paid reading")
            local cash = "My reward was 1g 23s 45c."
            local sequence = {
                paid = { "I turned in “Surveying the Ridge”", cash, "I reached level 11" },
                item = { "I turned in “Surveying the Ridge”", "My reward was 1g 23s 45c and Watchkeeper Boots.", "I reached level 11" },
                tie = { "I reached level 11", "I turned in “Surveying the Ridge”", cash },
                note = { "I turned in “Surveying the Ridge”", cash, "I counted the coins twice.", "I reached level 11" },
                pair = { "The Watch Reports” to Sella Marsh", "For “Surveying the Ridge”, I received 1g 23s 45c.",
                    "For “The Watch Reports”, I received 75c.", "I reached level 11" },
                repair = { "I turned in “Surveying the Ridge”", "I reached level 11" },
            }
            local pos = 0
            for _, words in ipairs(sequence[variant]) do
                pos = text:find(words, pos + 1, true)
                Check(pos, variant .. " expected " .. words .. " in order: " .. text)
                if not pos then break end
            end
            if variant == "repair" then Check(not Contains(text, "1g 23s 45c"), "the obsolete payment was removed") end
        end
    end
end
T.Section("A named recipient stays in the scene")
local named, handIns = Fixtures.QuestStopScenes(root, T.mock)
for _, result in ipairs({ named, handIns }) do
    CopyMatchesReading(result.main, result.readings[1], "main Copy follows the dated reading")
    CopyMatchesReading(result.expanded, result.readings[2], "expanded Copy follows the dated reading")
end
Check(Contains(named.main, "I handed in “Surveying the Ridge” to Sella Marsh at The Crossroads. A little later, I reached level 11."),
    "the recipient and location survive as the level closes the scene")
Check(Contains(handIns.main, "I handed in “The Watch Reports” and “Supplies for the Watch” to Sella Marsh at The Crossroads."),
    "two visits to the same recipient within the stop read as one paragraph: " .. handIns.main)

T.Section("Ordinary outing scenes use recorded connections")
for _, example in ipairs({
    { activity = "travel", words = "I flew to The Barrens, then took the boat to Stranglethorn Vale.",
        separate = "I flew to The Barrens.\n\nI took the boat to Stranglethorn Vale." },
    { activity = "gathering", words = "I picked Peacebloom and Silverleaf at Red Rocks.",
        separate = "I gathered herbs at Red Rocks." },
    { activity = "combat", words = "I healed Mira Reed during a fight at Red Rocks. In another fight, I shielded Mira.",
        separate = "I healed Mira Reed.\n\nI shielded Mira Reed." },
}) do
    local joined = Fixtures.ActivityScene(root, T.mock, example.activity)
    local separate = Fixtures.ActivityScene(root, T.mock, example.activity, "separate")
    CopyMatchesReading(joined.main, joined.readings[1], example.activity .. " Copy follows the dated reading")
    if joined.expanded then
        CopyMatchesReading(joined.expanded, joined.readings[2], "expanded Copy follows the dated reading")
    end
    Check(Contains(joined.main, example.words), example.activity .. " writes one grounded scene: " .. joined.main)
    Check(Contains(separate.main, example.separate) and not Contains(separate.main, example.words),
        example.activity .. " needs a recorded connection before it shares a scene: " .. separate.main)
    local noted = Fixtures.ActivityScene(root, T.mock, example.activity, "note")
    Check(Contains(noted.main, "I stopped to fix my boot.") and not Contains(noted.main, example.words),
        "a note between the events breaks the " .. example.activity .. " scene")
end
local flightConnection = Fixtures.ActivityScene(root, T.mock, "travel", "flightConnection")
Check(Contains(flightConnection.main, "I flew to The Barrens, then on to Stranglethorn Vale."),
    "two compatible flight legs need only one verb")
local ferryCompany = Fixtures.ActivityScene(root, T.mock, "travel", "ferryCompany")
CopyMatchesReading(ferryCompany.main, ferryCompany.readings[1], "the ferry copy follows the dated reading")
Check(Contains(ferryCompany.main, "I flew to The Barrens.\n\n"
    .. "I took the ferry to Stranglethorn Vale, with Mira Reed alongside me for part of the crossing."),
    "company belongs to the ferry leg, even after an earlier flight: " .. ferryCompany.main)
local ferryMixed = Fixtures.ActivityScene(root, T.mock, "travel", "ferryMixed")
Eq(ferryMixed.main, ferryCompany.main, "a passing traveller does not change the account of the saved companion")
CopyMatchesReading(ferryMixed.main, ferryMixed.readings[1], "mixed ferry Copy follows the dated reading")
Check(Contains(ferryMixed.settled, "On the ferry to Stranglethorn Vale, I saw Alder Moss, then Mira Reed."),
    "a crossing can name both permanent diary entries in observed order: " .. ferryMixed.settled)
Check(Contains(ferryMixed.rewritten, "I flew to The Barrens.\n\n"
    .. "I took the ferry to Stranglethorn Vale, with Mira Reed alongside me for part of the crossing.")
    and not Contains(ferryMixed.rewritten, "Alder Moss"),
    "rewriting the crossing applies current permanent diary membership: " .. ferryMixed.rewritten)
CopyMatchesReading(ferryMixed.rewritten, ferryMixed.readings[#ferryMixed.readings], "rewritten ferry Copy follows the dated reading")
local ferryStrangers = Fixtures.ActivityScene(root, T.mock, "travel", "ferryStrangers")
Check(Contains(ferryStrangers.main, "I flew to The Barrens, then took the boat to Stranglethorn Vale.")
    and not Contains(ferryStrangers.main, "Alder Moss") and not Contains(ferryStrangers.main, "Mira Reed"),
    "an all-stranger crossing keeps its route: " .. ferryStrangers.main)
CopyMatchesReading(ferryStrangers.main, ferryStrangers.readings[1], "all-stranger ferry Copy follows the dated reading")
T.Section("Recorded transfers and repeated follow observations share a scene")
do
    local ferry = "I used my Hearthstone to return to Booty Bay, then took the boat to Wetlands."
    local follow = "I followed Mira Reed for a stretch."
    local repeated = "I followed Mira Reed more than once."
    local function Scene(copy) return copy:match("I flew to The Barrens%..*") end
    local linked = Fixtures.TravelSequence(root, T.mock, "settled")
    Check(Contains(linked.main, ferry) and Contains(linked.main, repeated) and not Contains(linked.main, follow),
        "the return and boarding share a sentence and nearby follow observations share one account: " .. linked.main)
    Check(Contains(linked.expanded, "Followed Mira Reed at 14:02:20") and Contains(linked.expanded, "Followed Mira Reed at 14:03:10"),
        "Details preserve both follow observations: " .. linked.expanded)
    Check(Contains(linked.later, follow) and not Contains(linked.later, repeated), "the next outing keeps its own observation")
    Eq(Scene(linked.settled), Scene(linked.main), "settlement keeps the connected reading")
    Eq(linked.rewritten, linked.settled, "regeneration restores the connected reading")
    Eq(Scene(linked.rewrittenDetails), Scene(linked.expanded), "regeneration preserves the follow receipts")
    Check(Contains(linked.repaired, ferry) and Contains(linked.repaired, follow) and not Contains(linked.repaired, repeated)
        and not Contains(linked.repairedDetails, "Followed Mira Reed at 14:03:10"),
        "removing the second observation repairs the published claim without losing the transfer: " .. linked.repairedDetails)
    CopyMatchesReading(linked.main, linked.readings[1], "the connected Copy follows the dated reading")
    local flight = Fixtures.TravelSequence(root, T.mock, "flight")
    Check(Contains(flight.main, "I used my Hearthstone to return to Booty Bay, then flew to Wetlands."),
        "a flight can also depart from the recorded return zone: " .. flight.main)
    local separate = Fixtures.TravelSequence(root, T.mock, "differentPort")
    Check(Contains(separate.main, "I used my Hearthstone to return to Booty Bay.\n\nI took the boat to Wetlands."),
        "a different departure map keeps the return separate: " .. separate.main)
    Check(Contains(separate.expanded, "I took the boat to Wetlands."), "expanded Copy retains the standalone crossing")
    local leftPort = Fixtures.TravelSequence(root, T.mock, "leftPort")
    Check(not Contains(leftPort.main, ferry) and Contains(leftPort.main, "I took the boat to Wetlands."),
        "an observation away from the return zone breaks the transfer: " .. leftPort.main)
    local passenger = Fixtures.TravelSequence(root, T.mock, "ferryCompany")
    Check(not Contains(passenger.main, ferry)
        and Contains(passenger.main, "I took the ferry to Wetlands, with Alder Moss alongside me for part of the crossing."),
        "the ferry keeps its recorded passenger and attribution: " .. passenger.main)
    local company = Fixtures.TravelSequence(root, T.mock, "differentCompanion")
    Check(Contains(company.main, follow .. "\n\nI followed Alder Moss for a stretch."),
        "a change of companion remains visible: " .. company.main)
    local noted = Fixtures.TravelSequence(root, T.mock, "notes")
    Check(not Contains(noted.main, ferry) and Contains(noted.main, "I stopped to fix my boot.")
        and Contains(noted.main, follow .. "\n\nYour note\nI checked the road ahead.\n\n" .. follow),
        "notes stay verbatim and interrupt both joins: " .. noted.main)
    local sparse = Fixtures.TravelSequence(root, T.mock, "sparse")
    Check(Contains(sparse.main, follow) and not Contains(sparse.main, repeated)
        and select(2, sparse.main:gsub(follow:gsub("%.", "%%."), "")) == 1,
        "a follow with an unknown window adds no claim about separate stretches: " .. sparse.main)
    local many = Fixtures.TravelSequence(root, T.mock, "many")
    Eq(select(2, many.main:gsub(repeated:gsub("%.", "%%."), "")), 1, "a longer sequence needs only one summary")

    local errand = Fixtures.TravelSequence(root, T.mock, "errand")
    local handIn = "I handed in “Lanterns for the Harbour” to Alder Moss at Menethil Harbor."
    Check(errand.main:sub(-#handIn) == handIn and not Contains(errand.main, repeated),
        "the delivered errand closes the outing: " .. errand.main)
    Check(Contains(errand.expanded, "Followed Mira Reed at 14:02:20")
        and Contains(errand.expanded, "Followed Mira Reed at 14:03:10") and not Contains(errand.expanded, repeated),
        "expanded Copy keeps both timed observations once: " .. errand.expanded)
    Check(Contains(errand.later, follow), "a quiet return still remembers the follow")

    local exploring = Fixtures.TravelSequence(root, T.mock, "exploring")
    local discovery = "I discovered Menethil Harbor and Dun Modr."
    Check(exploring.main:sub(-#discovery) == discovery and not Contains(exploring.main, repeated),
        "discoveries close the outing: " .. exploring.main)
    Eq(Scene(exploring.settled), Scene(exploring.main), "settlement keeps the discovery ending")
    Eq(exploring.rewritten, exploring.settled, "regeneration keeps the discovery ending")
    Check(Contains(exploring.repaired, "I discovered Menethil Harbor.") and not Contains(exploring.repaired, "Dun Modr")
        and not Contains(exploring.repaired, repeated) and Contains(exploring.repairedDetails, "Followed Mira Reed at 14:04:10")
        and Contains(exploring.repairedDetails, "Followed Mira Reed at 14:05:00"),
        "repair withdraws the erased discovery and preserves independent follow receipts: " .. exploring.repairedDetails)

    local nextExploring = Fixtures.TravelSequence(root, T.mock, "nextExploring")
    Check(Contains(nextExploring.main, repeated) and Contains(nextExploring.later, "I discovered Dun Modr.")
        and not Contains(nextExploring.later, follow) and Contains(nextExploring.laterExpanded, "Followed Mira Reed at 14:00:20"),
        "the same follow on a date with a discovery has a timed receipt: " .. nextExploring.laterExpanded)
    CopyMatchesReading(nextExploring.later, nextExploring.readings[3], "the later discovery Copy follows the dated reading")
    CopyMatchesReading(nextExploring.laterExpanded, nextExploring.readings[4], "later Details Copy follows the dated reading")

    local notedErrand = Fixtures.TravelSequence(root, T.mock, "notedErrand")
    Check(Contains(notedErrand.main, handIn) and Contains(notedErrand.main, follow .. "\n\nYour note\nI checked the road ahead."),
        "a follow with an authored note keeps its place after the delivery: " .. notedErrand.main)
end
local quietRoad = Fixtures.ActivityScene(root, T.mock, "quietRoad", "covered")
local crossing = "I went from Red Rocks to Stonebrook Ford."
Eq(quietRoad.main:match("\n\n(.*)$"), crossing, "the only main paragraph remembers the distinct arrival")
Check(Contains(quietRoad.settled, crossing), "settlement and reopening keep the road sentence")
local roadBlock = assert(quietRoad.roadBlock, "the published road paragraph is missing")
Check(roadBlock.claimsComplete and #roadBlock.claims == 1, "the full published sentence has exact evidence")
local roadClaim = roadBlock.claims[1]
Eq(roadBlock.text:sub(roadClaim.first, roadClaim.last), crossing, "the claim spans both endpoints")
Eq(roadClaim.sources[1].ref, assert(quietRoad.roadRef), "the sentence opens the recorded road")
local legacyRoad = Fixtures.ActivityScene(root, T.mock, "quietRoad", "legacyGap")
Check(Contains(legacyRoad.settled, "I stopped at Red Rocks.") and not Contains(legacyRoad.settled, crossing),
    "the older stop remains in print when a road becomes eligible")
Check(Contains(legacyRoad.oldDetails, crossing .. " I passed near two hostile creatures on the way."),
    "the road stays complete in Details under an older printed stop")
Check(Contains(legacyRoad.rewritten, crossing .. "\n\nDetails") and select(2, legacyRoad.rewritten:gsub(crossing, "")) == 1,
    "an accepted rewrite moves the endpoints into main once")
CopyMatchesReading(quietRoad.expanded, quietRoad.readings[2], "road Details Copy follows the dated reading")
Check(Contains(quietRoad.expanded, "I reached Stonebrook Ford without a fight, passing near two hostile creatures along the way."),
    "a covered road tells the arrival and nearby creatures in one sentence: " .. quietRoad.expanded)
local roadGap = Fixtures.ActivityScene(root, T.mock, "quietRoad", "gap")
Eq(roadGap.main:match("\n\n(.*)$"), crossing, "a gap still supports the two recorded endpoints")
CopyMatchesReading(roadGap.expanded, roadGap.readings[2], "the gap's expanded Copy matches the reading")
local notedRoad = Fixtures.ActivityScene(root, T.mock, "quietRoad", "roadNote")
Check(Contains(notedRoad.main, crossing .. "\n\n14:01\n\nYour note\nI marked the shallow bank."),
    "the player's road note follows the arrival with its time and wording")
local busyRoad = Fixtures.ActivityScene(root, T.mock, "quietRoad", "busy")
Eq(busyRoad.main:match("\n\n(.*)$"), "I landed the killing blow on Ashfang at Red Rocks.",
    "an independent deed carries the busy outing")
Check(Contains(busyRoad.expanded, "I reached Stonebrook Ford without a fight"), "the busy outing keeps the road in Details")
local twoRoads = Fixtures.ActivityScene(root, T.mock, "quietRoad", "laterRoad")
Eq(twoRoads.main:match("\n\n(.*)$"), crossing, "a later road cannot supply or hide the endpoints of the departure")
Check(Contains(twoRoads.expanded, "I reached West Gate without a fight"), "the independently selected later road stays in Details")
for _, variant in ipairs({ "commute", "same" }) do
    local routine = Fixtures.ActivityScene(root, T.mock, "quietRoad", variant)
    Eq(routine.main:match("\n\n(.*)$"), "I stopped at Red Rocks.", "an ordinary or same-name road keeps its stop")
end
Check(Contains(roadGap.expanded, "I passed near two hostile creatures on the way.")
    and not Contains(roadGap.expanded, "without a fight"),
    "nearby creatures still belong to the road when combat coverage is incomplete: " .. roadGap.expanded)
local interleaved = Fixtures.ActivityScene(root, T.mock, "gathering", "interleaved")
Check(Contains(interleaved.main, "I picked Peacebloom at Red Rocks.\n\nI reached level 13.\n\nI picked Silverleaf at Red Rocks."),
    "a milestone between harvests keeps the diary in order: " .. interleaved.main)
local harvestFight = Fixtures.ActivityScene(root, T.mock, "gathering", "gatheringFight")
Eq(select(2, harvestFight.main:gsub("Silverleaf", "")), 1, "the combat-linked harvest appears once in the main diary")
Check(Contains(harvestFight.main, "\n\nI picked Silverleaf."), "the combat-linked harvest keeps its own paragraph")
local routineFight = Fixtures.ActivityScene(root, T.mock, "combat", "routine")
Check(Contains(routineFight.main, "I fought briefly at Red Rocks."),
    "a recorded combat stop can lead even without a retained deed: " .. routineFight.main)
local settledFight = Fixtures.ActivityScene(root, T.mock, "combat", "settled")
Check(Contains(settledFight.main, "I healed Mira Reed during a fight at Red Rocks.\n\nYour note\n"
    .. "I used my last bandage after that.\n\nIn another fight, I shielded Mira."),
    "a note added after settlement follows its own fight: " .. settledFight.main)

T.Section("Feature language in the dated diary and Copy")
local dungeonReturn = Fixtures.ActivityScene(root, T.mock, "dungeonReturn")
CopyMatchesReading(dungeonReturn.main, dungeonReturn.readings[1], "dungeon return Copy follows the dated reading")
CopyMatchesReading(dungeonReturn.expanded, dungeonReturn.readings[2], "dungeon return Details Copy follows the dated reading")
local victory = "I returned to The Hall of Thanes and was there for the victory over Faldrim Anvilmar."
local _, ending = dungeonReturn.expanded:find(victory, 1, true)
Check(Contains(dungeonReturn.main, victory) and ending and not dungeonReturn.expanded:find(victory, ending + 1, true),
    "the later victory supplies one diary account even with Details open: " .. dungeonReturn.expanded)
local backToMine = Fixtures.ActivityScene(root, T.mock, "miningReturn")
CopyMatchesReading(backToMine.main, backToMine.readings[1], "the mining copy follows the dated reading")
Check(Contains(backToMine.main, "After the fight, I went back to the same vein and came away with Copper Ore."),
    "the return scene ends with the ore: " .. backToMine.main)
local miningBetween = Fixtures.ActivityScene(root, T.mock, "miningReturn", "interleaved")
Check(Contains(miningBetween.main, "I went back to the same vein after the fight.\n\nI reached level 13.\n\nI came away with Copper Ore."),
    "an intervening event stays between the return and the harvest: " .. miningBetween.main)
local newRecipe = Fixtures.ActivityScene(root, T.mock, "craft")
CopyMatchesReading(newRecipe.main, newRecipe.readings[1], "the first craft copy follows the dated reading")
Check(Contains(newRecipe.main, "I made 3 × Linen Bandage from my new recipe."),
    "the diary leads with what was made and keeps the amount: " .. newRecipe.main)
local craftPair = Fixtures.ActivityScene(root, T.mock, "craftPair")
CopyMatchesReading(craftPair.main, craftPair.readings[1], "same-stop craft Copy follows the dated reading")
Check(Contains(craftPair.main, "I made Linen Bandages and Heavy Linen Bandages at Red Rocks.")
    and Contains(craftPair.expanded, "I made 3 × Linen Bandage.")
    and Contains(craftPair.expanded, "I made 2 × Heavy Linen Bandage."),
    "one stop connects the two crafts and their quantities stay in Details: " .. craftPair.expanded)
local tailoring = Fixtures.ActivityScene(root, T.mock, "craftPair", "tailoring")
Check(Contains(tailoring.main, "I made Bolts of Linen Cloth and Linen Bags at Red Rocks."),
    "tailoring names the bolts: " .. tailoring.main)
local largeBatch = Fixtures.ActivityScene(root, T.mock, "craftPair", "largeBatch")
Eq(largeBatch.main, craftPair.main, "batch size leaves the same story in the diary")
Check(Contains(largeBatch.expanded, "I made 11 × Linen Bandage."), "Details keeps the larger batch")
local differentStops = Fixtures.ActivityScene(root, T.mock, "craftPair", "separate")
Check(Contains(differentStops.main, "I made Linen Bandages at Red Rocks.")
    and not Contains(differentStops.main, "Heavy Linen Bandage")
    and Contains(differentStops.expanded, "I made 2 × Heavy Linen Bandage."),
    "two visits to the same named place keep the second craft in Details: " .. differentStops.expanded)
local cooking = Fixtures.ActivityScene(root, T.mock, "craftPair", "cooking")
Check(Contains(cooking.main, "I made Crocolisk Gumbo and Goblin Deviled Clams at Deepwater Tavern."),
    "a first craft and a repeat batch at the same stop share one sentence: " .. cooking.main)
Check(Contains(cooking.expanded, "I made Crocolisk Gumbo.") and Contains(cooking.expanded, "I made 4 × Goblin Deviled Clams."),
    "expanded Copy keeps both cooking receipts: " .. cooking.expanded)
local alchemy = Fixtures.ActivityScene(root, T.mock, "craftPair", "alchemy")
Check(Contains(alchemy.main, "I made Fire Oil and Lesser Mageblood Elixirs at Booty Bay."),
    "ordinary batches at the same stop share one sentence: " .. alchemy.main)
Check(Contains(alchemy.expanded, "I made 2 × Fire Oil.") and Contains(alchemy.expanded, "I made 3 × Lesser Mageblood Elixir."),
    "expanded Copy keeps both alchemy receipts: " .. alchemy.expanded)
local interruptedCraft = Fixtures.ActivityScene(root, T.mock, "craftPair", "interleaved")
Check(Contains(interruptedCraft.main, "I reached level 13.") and not Contains(interruptedCraft.main, "and Heavy Linen Bandages")
    and Contains(interruptedCraft.expanded, "I made 3 × Linen Bandage.")
    and select(2, interruptedCraft.expanded:gsub("I made 2 × Heavy Linen Bandage%.", "")) == 1,
    "a level between batches breaks the scene and keeps the unjoined receipt: " .. interruptedCraft.expanded)
local notedCraft = Fixtures.ActivityScene(root, T.mock, "craftPair", "note")
Check(Contains(notedCraft.main, "I stopped to fix my boot.") and not Contains(notedCraft.main, "and Heavy Linen Bandages")
    and Contains(notedCraft.expanded, "I made 3 × Linen Bandage."),
    "an authored note stays verbatim between independent crafts: " .. notedCraft.expanded)
local differentProfessions = Fixtures.ActivityScene(root, T.mock, "craftPair", "differentProfession")
Check(not Contains(differentProfessions.main, "and Heavy Linen Bandages")
    and Contains(differentProfessions.expanded, "I made 3 × Linen Bandage.")
    and Contains(differentProfessions.expanded, "I made 2 × Heavy Linen Bandage."),
    "different recorded professions keep independent receipts: " .. differentProfessions.expanded)
local lateBatch = Fixtures.ActivityScene(root, T.mock, "craftPair", "lateBatch")
Check(not Contains(lateBatch.main, "Heavy Linen Bandage") and Contains(lateBatch.expanded, "I made 2 × Heavy Linen Bandage."),
    "a batch that finishes beyond the recorded stop stays in Details: " .. lateBatch.expanded)
local hearth = Fixtures.ActivityScene(root, T.mock, "hearth")
CopyMatchesReading(hearth.main, hearth.readings[1], "Hearthstone Copy follows the dated reading")
Check(Contains(hearth.main, "I bound my Hearthstone to Pinehall Inn. Later, I used it to get back there."),
    "the recorded return to the exact binding continues its story: " .. hearth.main)
local otherBinding = Fixtures.ActivityScene(root, T.mock, "hearth", "unlinked")
Check(Contains(otherBinding.main,
    "I bound my Hearthstone to Pinehall Inn.\n\nI used my Hearthstone to return to Pinehall Inn."),
    "the same inn name does not link a return to a different binding: " .. otherBinding.main)
local interruptedHearth = Fixtures.ActivityScene(root, T.mock, "hearth", "interleaved")
Check(Contains(interruptedHearth.main, "I reached level 13.\n\nI used my Hearthstone to return to Pinehall Inn."),
    "a recorded milestone keeps the later arrival separate: " .. interruptedHearth.main)
local notedHearth = Fixtures.ActivityScene(root, T.mock, "hearth", "note")
Check(Contains(notedHearth.main, "I stopped to fix my boot.")
    and Contains(notedHearth.main, "I used my Hearthstone to return to Pinehall Inn."),
    "a note between the binding and return keeps both accounts readable: " .. notedHearth.main)
local firstCatch = Fixtures.ActivityScene(root, T.mock, "fish")
CopyMatchesReading(firstCatch.main, firstCatch.readings[1], "the fishing copy follows the dated reading")
Check(Contains(firstCatch.main, "I caught my first recorded Raw Longjaw Mud Snapper at Red Rocks."),
    "the catch locates the fishing without repeating the visit: " .. firstCatch.main)
Check(not Contains(firstCatch.main, "I fished at Red Rocks."), "the later catch at the same stop needs no second lead")
local looted = Fixtures.ActivityScene(root, T.mock, "firstFind")
CopyMatchesReading(looted.main, looted.readings[1], "the first item copy follows the dated reading")
Check(Contains(looted.main, "I looted Woven Pouch. That was my first recorded bag."),
    "the first bag names the looting action when the diary has its receipt: " .. looted.main)
local bagOnly = Fixtures.ActivityScene(root, T.mock, "firstFind", "window")
Check(Contains(bagOnly.main, "I had Woven Pouch in Mulgore. That was my first recorded bag."),
    "a nearby loot window establishes only that I had the bag: " .. bagOnly.main)
local received = Fixtures.ActivityScene(root, T.mock, "wearTrade")
CopyMatchesReading(received.main, received.readings[1], "the item copy follows the dated reading")
Check(Contains(received.main, "I equipped Given Blade, which I’d received from Mira Reed."),
    "the wear sentence recalls the receipt of the exact item: " .. received.main)
for _, variant in ipairs({ "contradiction", "unidentifiedWear", "correctedReceipt", "correctedQuantity", "correctedWear" }) do
    local wear = Fixtures.ActivityScene(root, T.mock, "wearTrade", variant)
    Check(Contains(wear.main, "I put on Given Blade.") and not Contains(wear.main, "Mira Reed"),
        variant .. " leaves the observed wear independent of the trade: " .. wear.main)
end
local interruptedWear = Fixtures.ActivityScene(root, T.mock, "wearTrade", "interleaved")
Check(Contains(interruptedWear.main,
    "I reached level 13.\n\nI equipped Given Blade, which I’d received from Mira Reed."),
    "the later wear does not move the receipt after an intervening level: " .. interruptedWear.main)
local paid = Fixtures.ActivityScene(root, T.mock, "wearTrade", "exchange")
Check(Contains(paid.main, "I equipped Given Blade from my trade with Mira Reed."),
    "a payment keeps the exchange wording: " .. paid.main)
local earlier = Fixtures.ActivityScene(root, T.mock, "wearTrade", "earlier")
Check(Contains(earlier.main, "I equipped Given Blade, which I’d received from Mira Reed.")
    and Contains(earlier.expanded, "I received Given Blade from Mira Reed on 24 November."),
    "the earlier transfer retains its date in Details: " .. earlier.expanded)
local barter = Fixtures.ActivityScene(root, T.mock, "trade")
CopyMatchesReading(barter.main, barter.readings[1], "trade Copy follows the dated reading")
Check(Contains(barter.main, "I gave Mira Reed 2 × Tin Bar for Trail Staff."),
    "the exchange names both sides and the partner in one sentence: " .. barter.main)
local outgoing = Fixtures.ActivityScene(root, T.mock, "trade", "anonymous")
CopyMatchesReading(outgoing.main, outgoing.readings[1], "anonymous trade Copy follows the dated reading")
Check(Contains(outgoing.main, "I gave Starfire Wand in a trade."),
    "an outgoing receipt with no known partner or return does not imply a giveaway: " .. outgoing.main)
local profession = Fixtures.ActivityScene(root, T.mock, "profession")
CopyMatchesReading(profession.main, profession.readings[1], "the profession copy follows the dated reading")
Check(Contains(profession.main, "I’d reached the limit of 150 in First Aid and could now work towards 225."),
    "the known cap and the new limit read together: " .. profession.main)
local independent = Fixtures.ActivityScene(root, T.mock, "profession", "independent")
Check(Contains(independent.main, "My skill limit in First Aid rose from 150 to 225.") and not Contains(independent.main, "I’d reached"),
    "a limit change alone gives no credit for reaching a rank: " .. independent.main)
local rare = Fixtures.ActivityScene(root, T.mock, "rare")
CopyMatchesReading(rare.main, rare.readings[1], "the rare encounter copy follows the dated reading")
Check(Contains(rare.main, "I landed the killing blow on Ashfang at Red Rocks."),
    "the rare encounter carries its own recorded place: " .. rare.main)
local zoneRare = Fixtures.ActivityScene(root, T.mock, "rare", "zoneOnly")
Check(Contains(zoneRare.main, "I landed the killing blow on Ashfang in Mulgore."),
    "an older record with only a map uses the zone: " .. zoneRare.main)
local unplacedRare = Fixtures.ActivityScene(root, T.mock, "rare", "unknownPlace")
Check(Contains(unplacedRare.main, "I landed the killing blow on Ashfang."),
    "an unplaced encounter does not borrow the nearest stop: " .. unplacedRare.main)

T.Section("Camp setup and small favours stay with their recorded stop")
local campsite = Fixtures.ActivityScene(root, T.mock, "campsite")
CopyMatchesReading(campsite.main, campsite.readings[1], "campsite Copy follows the dated reading")
Check(Contains(campsite.main, "At Red Rocks, I set up a campfire and brought out my Camp Chair."),
    "setup and contribution read as one campsite scene: " .. campsite.main)
local interruptedCamp = Fixtures.ActivityScene(root, T.mock, "campsite", "interleaved")
Check(Contains(interruptedCamp.main, "I set up a campfire.\n\nI reached level 13.\n\nI set out my Camp Chair at Red Rocks."),
    "the intervening milestone keeps the two campsite actions in order: " .. interruptedCamp.main)

local favors = Fixtures.ActivityScene(root, T.mock, "favor")
CopyMatchesReading(favors.main, favors.readings[1], "small favours Copy follows the dated reading")
Check(Contains(favors.main, "I gave Mira Reed and Alder Moss Unending Breath."),
    "one sentence names both confirmed recipients: " .. favors.main)
local separateFavors = Fixtures.ActivityScene(root, T.mock, "favor", "separate")
Check(Contains(separateFavors.main, "I gave Mira Reed Unending Breath.\n\nI gave Alder Moss Unending Breath."),
    "a break in the recorded stop keeps the two casts distinct: " .. separateFavors.main)
local notedFavors = Fixtures.ActivityScene(root, T.mock, "favor", "note")
Check(Contains(notedFavors.main, "I gave Mira Reed Unending Breath.\n\n14:01\n\nYour note\nI stopped to fix my boot.\n\nI gave Alder Moss Unending Breath."),
    "a note between the casts keeps its place: " .. notedFavors.main)

T.Section("Partial quest progress is linked only when read during combat")
local linked, late = Fixtures.PartialProgress(root, T.mock)
for _, result in ipairs({ linked, late }) do
    Eq(result.quests[2].state, "progress", "the update is retained as actual partial progress")
    Eq(result.quests[2].objective.to, 1, "both readings keep the same objective count")
    Eq(result.quests[3].encounter, nil, "the completion after recovery stays separate")
    Eq(result.quests[2].encounter ~= nil, result == linked, "only the in-fight read retains an encounter reference")
    CopyMatchesReading(result.main, result.readings[1], "main Copy follows the dated reading")
    CopyMatchesReading(result.expanded, result.readings[2], "expanded Copy follows the dated reading")
    Check(Contains(result.expanded, "I made progress on “Surveying the Ridge”."),
        "the account retains partial progress when it is expanded")
end

T.Section("An encounter note follows its event in the journal and Copy")
local note = "I ought to come back with help. | Bring a torch."
local function AnnotateDeath(ns)
    local death = assert(ns.Journey.DeathHistory(ns.ownGUID)[1], "the fixture retains its death")
    local encounter = { ref = "death:" .. death.id, at = death.t, mapID = death.mapID, death = true }
    ns.JournalMemories.SetEncounterNote(ns.ownGUID, encounter, note)
    return encounter.ref
end
local annotated = Fixtures.Quest(root, T.mock, AnnotateDeath)
for i, mode in ipairs({ "main", "expanded" }) do
    local text = annotated[mode]
    CopyMatchesReading(text, annotated.readings[i], mode .. " Copy follows the dated reading with the note")
    local died = text:find("I died at Thorn Hill.", 1, true) or text:find("Then I died there.", 1, true)
    local authored = text:find(note, 1, true)
    local handIn = text:find("I turned in", 1, true)
    Check(died and authored and handIn and died < authored and authored < handIn,
        "the exact death note follows the death and precedes the later hand-in: " .. text)
    Check(text:find("\n\nI died at Thorn Hill.\n\nYour note\n" .. note, 1, true),
        "a note on the exact death gives it its own paragraph: " .. text)
end

T.Section("An adjacent quest and death cannot absorb the noted event into one sentence")
local paired = Fixtures.Quest(root, T.mock, function(ns)
    for _, observation in ipairs(ns.Journey.List(ns.Journey.Mine(), "questObjectiveObservations")) do
        for _, change in ipairs(observation.changes) do change.kind = "monster" end
    end
    ns.Journey.Touch()
    AnnotateDeath(ns)
end)
for i, mode in ipairs({ "main", "expanded" }) do
    CopyMatchesReading(paired[mode], paired.readings[i], mode .. " Copy follows the split reading")
    Check(Contains(paired[mode], "I finished the objectives for “Surveying the Ridge”")
        and Contains(paired[mode], "\n\nI died at Thorn Hill.\n\nYour note\n" .. note),
        "the quest and the separately noted death both survive: " .. paired[mode])
    Check(Contains(paired[mode], note .. "\n\nI turned in “Surveying the Ridge” at The Crossroads."),
        "after the note, the quest continues with the hand-in: " .. paired[mode])
end
Check(not Contains(paired.main, "I took on “Surveying the Ridge”")
    and Contains(paired.expanded, "I took on “Surveying the Ridge”."),
    "the earlier acceptance remains in Details")

T.Section("A directly noted event keeps its paragraph when the edition settles")
local settled = Fixtures.Quest(root, T.mock, function(ns)
    local ref = AnnotateDeath(ns)
    T.mock.now = T.mock.now + ns.Sittings.GAP + 120
    ns.UI.YourDiary.BookText.Settle(T.mock.now)
    local found, closing
    for _, edition in pairs(ns.PublishedBook.Editions(ns.ownGUID)) do
        for _, part in ipairs(edition.parts) do
            for _, block in ipairs(part.blocks) do
                if block.key == "event:" .. ref then found = block.text end
                if Contains(block.text, "I turned in “Surveying the Ridge”. A little later, I reached level 11.") then closing = block end
            end
        end
    end
    Eq(found, "I died at Thorn Hill.", "the published paragraph retains its precise encounter key")
    Check(closing and closing.claimsComplete and #closing.claims == 2,
        "settlement keeps the hand-in and level-up as two source-backed claims")
    local records = ns.Journey.Mine().questEpisodes
    local handIn = records[#records]
    local questRef = ("quest:%s:%s"):format(handIn.questID, handIn.cycle)
    ns.JournalMemories.SetEncounterNote(ns.ownGUID, { ref = questRef, at = handIn.t }, "I kept the rope offcuts.")
    ns.UI.RefreshJourneyPage(false)
end)
for i, mode in ipairs({ "main", "expanded" }) do
    CopyMatchesReading(settled[mode], settled.readings[i], mode .. " Copy follows the sealed reading")
    Check(settled[mode]:find("\n\nI died at Thorn Hill.\n\nYour note\n" .. note, 1, true),
        "the sealed event and exact note stay together in " .. mode .. " Copy")
    Check(Contains(settled[mode], "At The Crossroads, I turned in “Surveying the Ridge”.\n\nYour note\nI kept the rope offcuts.\n\nA little later, I reached level 11."),
        "a later note can sit between the two recorded actions in the sealed paragraph: " .. settled[mode])
end
