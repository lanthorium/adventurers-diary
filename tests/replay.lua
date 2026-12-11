local T = ...
local root = ((arg[0] or ""):match("^(.*)[/\\]") or "tests") .. "/.."
local Trace = dofile(root .. "/Dev/Replay/Trace.lua")
local Replay = dofile(root .. "/Dev/Replay/Replay.lua")
local Check, Eq = T.Check, T.Eq

local source = assert(io.open(root .. "/Dev/Replay/Examples/QuestOuting.sdr", "rb"))
local input = source:read("*a")
source:close()
input = input:gsub("\r\n", "\n")

T.Section("data-only import")
local save = { "AdventurersDiaryRecorderTrace = {" }
for line in input:gmatch("[^\n]+") do
    save[#save + 1] = ('  [%d] = "%s", -- [%d]'):format(#save, line, #save)
end
save[#save + 1] = "}"
local trace = Trace.Parse(input)
local wrapped = Trace.Parse(table.concat(save, "\r\n"))
Eq(wrapped.epoch, trace.epoch, "native SavedVariables form preserves the recording clock")
Eq(#wrapped.frames, #trace.frames, "native and plain fixtures have the same inputs")
save[1] = "SocialDiaryRecorderTrace = {"
local legacy = Trace.Parse(table.concat(save, "\r\n"))
Eq(#legacy.frames, #trace.frames, "recordings saved before the addon rename still import")
Check(trace.complete, "normal stop supplies an end marker")
Check(not Trace.Parse(input:gsub("END|435000\n", "")).complete, "cutoff is reported as incomplete")
Check(not pcall(Trace.Parse, table.concat(save, "\n") .. '\nerror("must never execute")'), "reject executable Lua after the table")
Check(not pcall(Trace.Parse, input:gsub("QUEST_ACCEPTED", "CHAT_MSG_WHISPER")), "reject events outside the recording contract")
Check(not pcall(Trace.Parse, input:gsub("435000", "1")), "reject a reversed clock")
Check(not pcall(Trace.Parse, input:gsub("Dry%%20Rope", "Dry%%z0Rope")), "reject malformed percent escapes")

T.Section("actual capture, reconciliation, and book copy")
local result = Replay.Run(wrapped, root, root, T.mock)
local main, details = Replay.Markdown(result), Replay.Markdown(result, true)
Eq(#result.quests, 4, "production captured all four quest transitions")
Eq(result.quests[1].state, "accepted", "native quest acceptance reached the lifecycle")
Eq(result.quests[2].state, "progress", "the deferred quest log read recorded progress")
Eq(result.quests[3].state, "objectivesMet", "production saw the completed objectives")
Check(result.quests[3].encounter ~= nil, "completion bound to the active encounter")
Eq(result.quests[3].subZone, "Thorn Hill", "the objectives keep the landmark observed when they finished")
Eq(result.quests[4].state, "turnedIn", "turn-in won over an earlier removal signal")
Eq(result.quests[4].xpReward, 500, "the captured trace carries the original turn-in XP through production")
Eq(result.quests[4].moneyReward, 0, "the captured trace retains explicit zero copper")
Eq(result.quests[4].subZone, "The Crossroads", "the hand-in keeps its own observed landmark")
Eq(result.quests[1].cycle, result.quests[4].cycle, "the same quest cycle closes")
Check(#result.route > 0 and #result.outings == 1, "capture produced retained travel and a readable outing")
local itemAction = "I collected the last Dry Rope I needed for “Surveying the Ridge” at Thorn Hill."
local handIn = "At The Crossroads, I turned in “Surveying the Ridge”. A little later, I reached level 11."
Check(main:find(itemAction, 1, true) and main:find(handIn, 1, true),
    "the native copy action describes the actual acquisition, the later hand-in, and the level-up")
Check(details:find("I made progress on", 1, true) and not main:find("I made progress on", 1, true),
    "actual detail toggle exposes independent lower-priority prose")
Eq(Replay.Markdown(Replay.Run(trace, root, root, T.mock)), main, "both inputs reproduce the same book")

T.Section("route hand-ins follow quest attempts")
local function AfterHandIn(events)
    local changed, n = input:gsub("(E|200100|QUEST_TURNED_IN[^\n]+)", function(line)
        return line .. "\n" .. events(line)
    end, 1)
    assert(n == 1)
    return Replay.Run(Trace.Parse(changed), root, root, T.mock)
end
local function PluralQuestWork(reading)
    return Replay.Markdown(reading, true):find("I worked on some quests at The Crossroads.", 1, true)
end
local duplicate = AfterHandIn(function(line) return line end)
Eq(Replay.Markdown(duplicate), main, "retransmitting the hand-in preserves main Copy")
Eq(Replay.Markdown(duplicate, true), details, "retransmitting the hand-in preserves expanded Copy")
Eq(#duplicate.quests, #result.quests, "one hand-in remains in the retained history")
Eq(duplicate.quests[4].xpReward, 500, "the repeated hand-in retains the original XP")
Eq(duplicate.quests[4].moneyReward, 0, "the repeated hand-in retains explicit zero copper")
Check(not PluralQuestWork(duplicate), "the route describes only the confirmed attempt")
Check(PluralQuestWork(AfterHandIn(function() return "E|200100|QUEST_TURNED_IN|90101|500|0|Another%20Errand" end)),
    "two quest IDs handed in at the same instant both count")
local unnamed = AfterHandIn(function() return "E|200100|QUEST_TURNED_IN|~|500|0|~" end)
Check(PluralQuestWork(unnamed), "an unreadable ID still contributes anonymous activity")
Eq(#unnamed.quests, #result.quests, "an unreadable ID adds no identified quest")
local invalid = AfterHandIn(function() return "E|200100|QUEST_TURNED_IN|0|500|0|~" end)
Check(PluralQuestWork(invalid), "a rejected numeric ID still contributes anonymous activity")
Eq(#invalid.quests, #result.quests, "a rejected numeric ID adds no identified quest")

local rows = Replay.Facts(result)
Check(rows:find("\t1\tturnedIn\t\tSurveying the Ridge\n", 1, true), "TSV exposes the retained transition and six columns")

T.Section("the copied scene keeps the acquisition before the death")
Check(main:find(itemAction .. " Then I died there.\n\n" .. handIn, 1, true),
    "the copied passage tells the acquisition and the death without repeating the shared landmark")
Check(not main:find("I took on “Surveying the Ridge”", 1, true)
    and details:find("I took on “Surveying the Ridge”", 1, true), "the earlier acceptance remains in Details")

T.Section("completion observed after death stays independent in copy")
local lateUpdate = "Q|65000|1\nL|90100|Surveying%20the%20Ridge|1\n"
    .. "O|item|Dry%20Rope%3A%202%2F2|2|2|1\nE|65000|QUEST_LOG_UPDATE|~|~|~|~\n"
local first, last = assert(input:find(lateUpdate, 1, true))
local withoutCompletion = input:sub(1, first - 1) .. input:sub(last + 1)
local afterDeath = assert(withoutCompletion:find("S|75000", 1, true))
local delayed = withoutCompletion:sub(1, afterDeath - 1) .. lateUpdate:gsub("65000", "72500")
    .. withoutCompletion:sub(afterDeath)
local separate = Replay.Run(Trace.Parse(delayed), root, root, T.mock)
local separateCopy = Replay.Markdown(separate)
Eq(separate.quests[3].state, "objectivesMet", "the later observation remains in the quest history")
Eq(separate.quests[3].encounter, nil, "the later observation has no binding to the fatal fight")
Check(separateCopy:find("I died at Thorn Hill.\n\nI got the last Dry Rope I needed at Thorn Hill"
    .. " and turned the quest in at The Crossroads. A little later, I reached level 11.", 1, true),
    "the later acquisition stays separate from the death and leads into the hand-in and level-up in order")

T.Section("same observations with the final confirmation removed")
local noTurnIn = Trace.Parse(input:gsub("E|200100|QUEST_TURNED_IN[^\n]+\n", ""))
local variant = Replay.Run(noTurnIn, root, root, T.mock)
Eq(variant.quests[4].state, "unknown", "the removal timer expires without a verified turn-in")
local removedCopy = Replay.Markdown(variant)
local itemAt = removedCopy:find(itemAction, 1, true)
local removalAt = removedCopy:find("was gone from my quest log.", 1, true)
    or removedCopy:find("the quest was gone from my log.", 1, true)
Check(itemAt and removalAt and itemAt < removalAt,
    "the main account keeps the work and the later removal in order: " .. removedCopy)
local noTurnInCopy = Replay.Markdown(variant, true)
Check(not noTurnInCopy:find("turned it in", 1, true) and not noTurnInCopy:find("turned in", 1, true)
    and not noTurnInCopy:find("turned the quest in", 1, true),
    "no hand-in leaks into the output without its confirmation")
local function WithoutRemoval(followup)
    local changed = input:gsub("E|200000|QUEST_REMOVED[^\n]+", "E|200000|QUEST_LOG_UPDATE|~|~|~|~")
        :gsub("E|200100|QUEST_TURNED_IN[^\n]+\n", function() return followup or "" end)
    return Replay.Run(Trace.Parse(changed), root, root, T.mock)
end
local disappeared = WithoutRemoval()
Eq(disappeared.quests[4].state, "unknown", "a settled readable absence can record an unknown removal")
local confirmed = WithoutRemoval("E|200500|QUEST_TURNED_IN|90100|500|0|Surveying%20the%20Ridge\n")
Eq(confirmed.quests[4].state, "turnedIn", "confirmation arriving during the removal wait takes precedence")
Eq(confirmed.quests[4].cycle, confirmed.quests[3].cycle, "confirmation closes the same attempt")
local reappeared = WithoutRemoval("Q|200500|1\nL|90100|Surveying%20the%20Ridge|1\n"
    .. "O|item|Dry%20Rope%3A%202%2F2|2|2|1\nE|200500|QUEST_LOG_UPDATE|~|~|~|~\n")
Eq(#reappeared.quests, 3, "a readable reappearance during the wait cancels a provisional absence")

T.Section("a readable ready quest carries into one new scene")
local prefix = input:sub(1, assert(input:find("S|200000", 1, true)) - 1)
local function Cross(at, map, zone)
    return ("S|%d|%d|0.51|0.31|-3100|-1100|1|%s|%s|10|0|0|0|0|none|~|~|0|0|0\n"
        .. "E|%d|ZONE_CHANGED_NEW_AREA|~|~|~|~\n"):format(at, map, zone, zone, at)
end
local function CarryQuest(at, log, atMidnight, afterCapture)
    local tail = Cross(at, 1411, "Durotar") .. Cross(at + 120000, 1413, "The%20Barrens")
    local start = prefix
    if atMidnight then
        start = prefix:gsub("META|%d+", "META|" .. os.time({ year = 2026, month = 11, day = 11, hour = 23, min = 58 }))
            .. "E|115000|PLAYER_LEAVING_WORLD|~|~|~|~\n"
        tail = tail:gsub("^(S[^\n]+\n)", "%1E|" .. at .. "|PLAYER_ENTERING_WORLD|~|~|~|~\n")
    end
    local trace = Trace.Parse(start .. (log or "") .. tail .. "END|" .. (at + 240000) .. "\n")
    local loadAddon = T.mock.LoadAddon
    if afterCapture then
        T.mock.LoadAddon = function(...)
            local ns = loadAddon(...)
            local show = ns.UI.ShowJournal
            ns.UI.ShowJournal = function(...)
                ns.UI.ShowJournal = show
                afterCapture(ns)
                return show(...)
            end
            return ns
        end
    end
    local ok, result = pcall(Replay.Run, trace, root, root, T.mock)
    T.mock.LoadAddon = loadAddon
    assert(ok, result)
    return result
end
local pending = "I was still ready to turn in “Surveying the Ridge”."
local carried = Replay.Markdown(CarryQuest(200000))
Eq(select(2, carried:gsub("I was still ready to turn in", "")), 1,
    "two crossings carry one readable reminder: " .. carried)
local twoDates = CarryQuest(43200000, nil, true)
local datesCopy = Replay.Markdown(twoDates)
local laterDate = datesCopy:find("## 12 Nov 2026", 1, true)
local reminderAt = datesCopy:find(pending, 1, true)
Check(laterDate and reminderAt and laterDate < reminderAt,
    "only the later date can tell the state observed that day: " .. datesCopy)
Check(not Replay.Markdown(CarryQuest(200000, "Q|190000|~\n")):find(pending, 1, true),
    "an unreadable log cannot carry readiness across the seam")
local function SettledCarry(corrected)
    return CarryQuest(200000, nil, false, function(ns)
        T.mock.now = T.mock.now + ns.Sittings.GAP + 120
        ns.UI.YourDiary.BookText.Settle(T.mock.now)
        if corrected then
            local source = ns.Journey.Mine().questEpisodes[3]
            assert(source.state == "objectivesMet")
            assert(ns.History.EraseRevision(ns.ownGUID, ns.History.Ref(source, "questEpisodes")))
            ns.Journey.Touch()
        end
    end)
end
Check(Replay.Markdown(SettledCarry(false)):find(pending, 1, true), "settlement keeps the supported reminder")
Check(not Replay.Markdown(SettledCarry(true)):find(pending, 1, true),
    "erasing the earlier proof also removes the reminder from the settled reading")

T.Section("whole-quest readiness changes after the initial milestone")
local function RopeRead(at, have)
    return ("Q|%d|1\nL|90100|Surveying%%20the%%20Ridge|1\nO|item|Dry%%20Rope%%3A%%20%d%%2F2|%d|2|%d\nE|%d|QUEST_LOG_UPDATE|~|~|~|~\n")
        :format(at, have, have, have == 2 and 1 or 0, at)
end
local reversal = input:gsub("E|200100|QUEST_TURNED_IN[^\n]+\n", "")
local function WithReads(traceText, reads)
    return Replay.Run(Trace.Parse((traceText:gsub("S|200000", function() return reads .. "S|200000" end))), root, root, T.mock)
end
local lost = WithReads(reversal, RopeRead(150000, 0))
local lostCopy = Replay.Markdown(lost)
local lostWords = "At The Crossroads, I was no longer ready to turn in “Surveying the Ridge”."
Check(lostCopy:find(itemAction .. " Then I died there.\n\n" .. lostWords, 1, true)
    and Replay.Markdown(lost, true):find("gone from my quest log", 1, true),
    "Copy separates the observed reversal from the earlier milestone, death and later removal")
local repeated = WithReads(input, RopeRead(150000, 0) .. RopeRead(155000, 0) .. RopeRead(160000, 2))
local recoveredCopy = Replay.Markdown(repeated)
local readyWords = "ready once more to turn in “Surveying the Ridge”."
local _, reversals = recoveredCopy:gsub(lostWords, "")
Eq(reversals, 1, "an identical snapshot does not repeat the loss of readiness")
local lossAt, recoveryAt, handAt = recoveredCopy:find(lostWords, 1, true),
    recoveredCopy:find(readyWords, 1, true), recoveredCopy:find("I turned in", 1, true)
Check(lossAt and recoveryAt and handAt and lossAt < recoveryAt and recoveryAt < handAt,
    "the recovery and confirmed turn-in keep their own places in the account: " .. recoveredCopy)
Eq(repeated.quests[#repeated.quests].xpReward, 500, "the reward belongs to the confirmed hand-in")

T.Section("baseline and the native event shapes")
local early = Trace.Parse(input:gsub("|10000|", "|0|"):gsub("LEVEL_UP|11|~|~", "LEVEL_UP|11|24|7"))
local restored = Replay.Run(early, root, root, T.mock)
Eq(restored.quests[1].acceptedAt, early.epoch, "recording can accept a quest immediately after starting")
Eq(restored.quests[1].objectives[1].have, 0, "the first quest snapshot is usable at start")
Eq(#restored.quests, 4, "level-up deltas and early baseline are handled")

T.Section("a quest still unfinished at a death and resumed on a later outing")
local questReturn = assert(io.open(root .. "/Dev/Replay/Examples/QuestReturn.sdr", "rb"))
local returnInput = questReturn:read("*a"):gsub("\r\n", "\n"):gsub("META|%d+", "META|" ..
    os.time({ year = 2026, month = 11, day = 11, hour = 12 }))
questReturn:close()
local returned = Replay.Run(Trace.Parse(returnInput), root, root, T.mock)
local unfinished = "I still had enemies to kill for “Surveying the Ridge”."
local resumed = "I went back to “Surveying the Ridge” and finished the objectives."
Eq(returned.quests[1].cycle, returned.quests[#returned.quests].cycle, "the return uses the original acceptance")
local returnCopy = Replay.Markdown(returned)
Check(returnCopy:find(unfinished, 1, true), "the first part tells what was still unfinished")
Check(returnCopy:find(resumed, 1, true) and returnCopy:find("turned it in", 1, true),
    "the later part tells the return and confirmed hand-in")
local firstCopy, laterCopy = returned.outings[1].expanded, returned.outings[2].expanded
local _, firstDivider = firstCopy:gsub("\n\nDetails\n\n", "")
local _, laterDivider = laterCopy:gsub("\n\nDetails\n\n", "")
Check(firstDivider == 1 and laterDivider == 1 and firstCopy:find("I was alive again", 1, true)
    and not firstCopy:find(resumed, 1, true) and not laterCopy:find("I was alive again", 1, true)
    and laterCopy:find(resumed, 1, true), "each dated Copy includes its own story and Details")
local endFirst = assert(returnInput:find("S|79245000", 1, true))
local firstPart = Replay.Run(Trace.Parse(returnInput:sub(1, endFirst - 1) .. "END|120000\n"), root, root, T.mock)
Check(Replay.Markdown(firstPart):find(unfinished, 1, true) and not Replay.Markdown(firstPart):find(resumed, 1, true),
    "the at-death line is supported before the return occurs")
local beforeReading = assert(returnInput:find("Q|72000", 1, true))
local firstReading = Replay.Run(Trace.Parse(returnInput:sub(1, beforeReading - 1) .. "END|71000\n"), root, root, T.mock)
local firstCopy = Replay.Markdown(firstReading)
Check(firstCopy:find("I died", 1, true) and not firstCopy:find(unfinished, 1, true),
    "an earlier reading cannot use the post-death observation before it arrives")

local function HasBoundClaim(result, predicate)
    for _, outing in ipairs(result.outings) do
        for _, block in ipairs(outing.evidence) do
            for _, claim in ipairs(block.claims) do
                if claim.predicate == predicate and claim.bound then return true end
            end
        end
    end
    return false
end

Check(HasBoundClaim(returned, "quest.unfinished-at-death"), "the at-death claim links to retained facts")
Check(HasBoundClaim(returned, "quest.resumed-after-death"), "the return links to retained facts")

local function Gap(before, from, to)
    local gap = ("E|%d|PLAYER_LEAVING_WORLD|~|~|~|~\nE|%d|PLAYER_ENTERING_WORLD|~|~|~|~\n"):format(from, to)
    return (returnInput:gsub(before, gap .. "%0", 1))
end

local broken = Replay.Run(Trace.Parse(Gap("Q|72000", 70500, 71000)), root, root, T.mock)
local brokenCopy = Replay.Markdown(broken)
Check(not brokenCopy:find(unfinished, 1, true) and not brokenCopy:find(resumed, 1, true),
    "a world gap through the proof window suppresses both connections")
Check(brokenCopy:find("I died", 1, true) and brokenCopy:find("I turned in “Surveying the Ridge”", 1, true),
    "the independent death and hand-in remain in the copy")
Check(brokenCopy:find("I finished hunting Ridge scouts for “Surveying the Ridge”.", 1, true),
    "the later quest completion names the recorded targets and keeps their existing plural")
Check(broken.quests[1].cycle ~= broken.quests[#broken.quests].cycle, "the gap splits the observed quest cycle")

local laterGap = Replay.Run(Trace.Parse(Gap("S|79245000", 120000, 79240000)), root, root, T.mock)
Check(laterGap.outings[1].main:find(unfinished, 1, true)
    and not Replay.Markdown(laterGap):find(resumed, 1, true), "a later gap preserves the earlier state but breaks the return")

local unreadable = "Q|71000|1\nL|90100|Surveying%20the%20Ridge|~\nE|71000|QUEST_LOG_UPDATE|~|~|~|~\n"
local sameCycleGap = Replay.Run(Trace.Parse((returnInput:gsub("Q|72000", function() return unreadable .. "Q|72000" end, 1))),
    root, root, T.mock)
local sameCycleCopy = Replay.Markdown(sameCycleGap)
Eq(sameCycleGap.quests[1].cycle, sameCycleGap.quests[#sameCycleGap.quests].cycle, "the unreadable objective keeps the cycle")
Check(not sameCycleCopy:find(unfinished, 1, true) and not sameCycleCopy:find(resumed, 1, true),
    "the same cycle cannot bridge an unreadable objective")

local items = Replay.Run(Trace.Parse((returnInput:gsub("|monster|", "|item|"))), root, root, T.mock)
local itemCopy = Replay.Markdown(items)
Check(not itemCopy:find(unfinished, 1, true) and not itemCopy:find(resumed, 1, true),
    "reversible objective counts cannot determine what remained at the death")

T.Section("dense Wetlands outing through Copy")
local Wetlands = dofile(root .. "/tests/fixtures/WetlandsCopy.lua")
T.Section("adjacent accounts of routine party fights")
do
    local function Count(text, phrase)
        local n, at = 0, 1
        while true do
            local _, last = text:find(phrase, at, true)
            if not last then return n end
            n, at = n + 1, last + 1
        end
    end
    local shared = "I fought Dark Iron Dwarves alongside Bram Ash and Alder Moss."
    local other = "I fought Dark Iron Guards alongside Bram Ash and Alder Moss."
    local repeated = Wetlands.Run(T.mock, root, root, "recurringHunt")
    Eq(Count(repeated.main, shared), 1, "adjacent fights with the same quarry and companions need one foreground account")
    Eq(Count(repeated.expanded, shared), 1, "expanded Copy keeps one summary")
    Eq(Count(repeated.expanded, "Bram Ash brought down a Dark Iron Dwarf."), 2,
        "both encounters retain individually credited deeds")
    Eq(Count(repeated.expanded, "I brought down a Dark Iron Dwarf with Alder Moss in the party."), 2,
        "both encounters retain the diarist's own individual deeds")
    Check(repeated.main:find("turned the quest in there", 1, true), "the following quest result still closes the outing")

    local comparable = Wetlands.Run(T.mock, root, root, "recurringHuntGuard")
    Eq(Count(comparable.main, other), 1, "the same rule applies to another quarry")

    local discovery = Wetlands.Run(T.mock, root, root, "recurringHuntDiscovery")
    Check(discovery.main:find(shared .. "\n\nI discovered The Marsh Path.\n\n" .. shared, 1, true),
        "a discovery keeps each fight in its own place in the reading")
    local contrast = Wetlands.Run(T.mock, root, root, "recurringHuntDifferentFoe")
    Check(contrast.main:find(shared .. "\n\n" .. other, 1, true), "a different quarry keeps its own account")
    local companion = Wetlands.Run(T.mock, root, root, "recurringHuntDifferentCompanion")
    Check(companion.main:find(shared .. "\n\nI fought Dark Iron Dwarves alongside Bram Ash.", 1, true),
        "a change in individual combat credit keeps its own account")

    local capture = Wetlands.Capture(T.mock, root, root, "recurringHunt")
    local ns, at = capture.ns, capture.start
    for _, guid in ipairs(capture.observations.people) do ns.Diary.Add(guid, { quiet = true }) end
    T.mock.now = at + 230 + ns.Sittings.GAP + 120
    local diary = ns.UI.YourDiary
    diary.BookText.Settle(T.mock.now)
    local settled, page = Wetlands.Copy(ns, at, false)
    Eq(Count(settled, shared), 1, "settled Copy also tells the recurring fight once")
    local proposal = diary.BookRewritePreview(page, page.recap.entries[page.open])
    Check(proposal and Count(proposal.after, shared) == 1, "the built-in rewrite preview also uses the dated foreground rule")
end
T.Section("one fight tells who fought the same foes and who was grouped")
do
    local company = Wetlands.Run(T.mock, root, root, "partyCompany")
    local grouped = "I brought down Dark Iron Dwarves while grouped with Bram Ash and Alder Moss."
    Check(company.main:find(grouped, 1, true), "one sentence tells the owner's kills and company: " .. company.main)
    Check(company.expanded:find("I brought down a Dark Iron Dwarf with Bram Ash in the party.", 1, true)
        and company.expanded:find("I brought down a Dark Iron Dwarf with Alder Moss in the party.", 1, true),
        "expanded Copy retains the separate attributed observations")

    local hunt = Wetlands.Run(T.mock, root, root, "partyHunt")
    local shared = "I fought Dark Iron Dwarves alongside Bram Ash and Alder Moss."
    Check(hunt.main:find(shared, 1, true), "the two credited companions share the hunt: " .. hunt.main)
    Check(hunt.expanded:find("Bram Ash brought down a Dark Iron Dwarf.", 1, true)
        and hunt.expanded:find("Alder Moss brought down a Dark Iron Dwarf.", 1, true),
        "expanded Copy preserves their individual deeds")
    Check(hunt.main:find("Dispatch", 1, true) and hunt.main:find("turned", 1, true),
        "the quest still reaches its recorded outcome")
    local earlier = hunt.expanded:find("Mira Reed brought down a Dark Iron Tunneler.", 1, true)
    local during = hunt.expanded:find("Bram Ash brought down a Dark Iron Dwarf.", 1, true)
    local ending = hunt.expanded:find("Turned in “A Dispatch for Menethil” at", 1, true)
    Check(earlier and during and ending and earlier < during and during < ending,
        "expanded receipts follow encounter and quest chronology: " .. hunt.expanded)

    local withoutObjective = Wetlands.Run(T.mock, root, root, "partyOnlyHunt")
    Check(withoutObjective.main:find(shared, 1, true),
        "same-target killing blows also support a hunt without an attached objective: " .. withoutObjective.main)

    local contrast = Wetlands.Run(T.mock, root, root, "partyContrast")
    Check(not contrast.main:find(grouped, 1, true) and not contrast.main:find(shared, 1, true)
        and contrast.expanded:find("Dark Iron Saboteur", 1, true),
        "different foes do not become one hunt: " .. contrast.expanded)
    local changed = Wetlands.Run(T.mock, root, root, "partyChanged")
    Check(not changed.main:find(grouped, 1, true) and changed.main:find("with Bram Ash in the party.", 1, true)
        and changed.main:find("with Alder Moss in the party.", 1, true),
        "observed departure keeps the actions with their original company: " .. changed.main)
    local overlap = Wetlands.Run(T.mock, root, root, "partyOverlap")
    Check(not overlap.main:find("Dark Iron Dwarves while grouped", 1, true)
        and overlap.main:find("Dark Iron Dwarf with Bram Ash in the party.", 1, true),
        "same-second receipts with an ambiguous source keep the ordinary wording: " .. overlap.main)

    local note = "The dispatch was still dry."
    local function Settle(variant, form, receipts)
        local capture = Wetlands.Capture(T.mock, root, root, variant)
        local ns, at = capture.ns, capture.start
        local entry, position = ns.JourneyDays.OutingAt(ns.JourneyDays.Build(capture.journey,
            ns.JourneyRecap.Context(ns.ownGUID, T.mock.now)), at + 1)
        local key = ns.JourneyDays.OutingRef(entry.outings[position])
        Check(ns.JournalMemories.SetOutingNote(ns.ownGUID, entry.day, at, note, key), "retain the author's own words")
        for _, guid in ipairs(capture.observations.people) do ns.Diary.Add(guid, { quiet = true }) end
        T.mock.now = at + 230 + ns.Sittings.GAP + 120
        ns.UI.YourDiary.BookText.Settle(T.mock.now)
        local edition = assert(ns.PublishedBook.Get(ns.ownGUID, key))
        local bound = 0
        for _, part in ipairs(edition.parts) do
            for _, block in ipairs(part.blocks) do
                for _, claim in ipairs(block.claims or {}) do
                    if claim.form == form then bound = bound + #claim.sources end
                end
            end
        end
        Eq(bound, receipts, "settled Copy binds the combined sentence to the recorded kills")
        return capture, ns, at
    end
    local capture, ns, at = Settle("partyCompany", "recorded-kills-with-party", 2)
    local fight = capture.observations.fights[#capture.observations.fights]
    local before = Wetlands.Copy(ns, at, false)
    Check(before:find(grouped, 1, true) and before:find(note, 1, true), "settled Copy keeps the scene and authored note")
    for _, kill in ipairs(fight.aids) do kill.name = "Dark Iron Guard" end
    ns.Journey.Revise(capture.journey, "combatEncounters", fight)
    local repaired = Wetlands.Copy(ns, at, false)
    Check(not repaired:find(grouped, 1, true) and repaired:find("Dark Iron Guards while grouped", 1, true)
        and repaired:find(note, 1, true) and repaired:find("turned the quest in there", 1, true),
        "factual repair corrects the quarry and keeps the author's note and independent ending: " .. repaired)
    table.remove(fight.aids, 1)
    ns.Journey.Revise(capture.journey, "combatEncounters", fight)
    local reduced = Wetlands.Copy(ns, at, true)
    Check(not reduced:find("Dark Iron Guards while grouped", 1, true) and reduced:find("a Dark Iron Guard", 1, true)
        and reduced:find(note, 1, true) and reduced:find("turned the quest in there", 1, true),
        "removing a receipt retracts the combined claim and keeps the remaining deed and quest: " .. reduced)

    capture, ns, at = Settle("partyHunt", "recorded-party-kills", 3)
    local bram = capture.observations.people[3]
    local correctedRow, ref
    for _, row in ipairs(ns.Interactions.For(bram)) do
        if row.type == capture.observations.witnessAid and row.context.name == "Dark Iron Dwarf" then
            correctedRow, ref = row, ns.History.RefFor(ns.ownGUID, row)
            row.context.name = "Dark Iron Guard"
        end
    end
    Check(ref and ref:match("^party%-kill:%x+$"), "an erasure key can identify the old row without storing its player GUID")
    ns.Journey.Touch()
    local correctedWitness = Wetlands.Copy(ns, at, false)
    Check(not correctedWitness:find(shared, 1, true) and correctedWitness:find("Bram Ash brought down a Dark Iron Guard.", 1, true)
        and correctedWitness:find("alongside Alder Moss.", 1, true) and correctedWitness:find(note, 1, true),
        "a correction to one companion's kill repairs the shared hunt: " .. correctedWitness)
    Check(ns.Interactions.Remove(bram, correctedRow) and ns.History.IsErased(ns.ownGUID, ref),
        "removing the witness row erases its exact durable source")
end
do
    local fixture = Wetlands.Capture(T.mock, root, root, "lateNoHandIn")
    local ns, j, at = fixture.ns, fixture.journey, fixture.start
    local met = j.questEpisodes[#j.questEpisodes]
    local objective = { key = "Dispatch", kind = "item", need = 1, have = 0, done = false }
    local _, lost = ns.Quests.Observe(j, met.questID, at + 180, met.title, { objective })
    objective = { key = "Dispatch", kind = "item", need = 1, have = 1, done = true }
    local _, regained = ns.Quests.Observe(j, met.questID, at + 190, met.title, { objective })
    Eq(lost.outcome, "reopened", "the comparison retains the lost readiness")
    Eq(regained.outcome, "readyAgain", "the later observation retains the new readiness")

    -- Seal with the older observation shape. Objective deltas alone cannot
    -- establish whether every objective was complete.
    lost.outcome, regained.outcome = nil, nil
    T.mock.now = at + 230 + ns.Sittings.GAP + 120
    local diary = ns.UI.YourDiary
    diary.BookText.Settle(T.mock.now)
    local before = Wetlands.Copy(ns, at, false)
    Check(not before:find("ready to turn in", 1, true), "old-shaped changes cannot establish readiness")
    lost.outcome, regained.outcome = "reopened", "readyAgain"
    ns.Journey.Revise(j, "questObjectiveObservations", lost)
    ns.Journey.Revise(j, "questObjectiveObservations", regained)
    local ordinary, page = Wetlands.Copy(ns, at, false)
    Eq(ordinary, before, "the ordinary sealed reading stays stable")
    local proposal = assert(diary.BookRewritePreview(page, page.recap.entries[page.open]))
    Check(proposal.after:find("no longer ready", 1, true) and proposal.after:find("ready once more", 1, true),
        "the explicit rewrite offers both supported changes")
    Check(diary.BookRewriteAccept(proposal), "accept the revised reading")
    local revised = Wetlands.Copy(ns, at, false)
    Check(revised:find("no longer ready", 1, true), "the accepted reading appears in normal Copy")
    local supported = {}
    for _, edition in pairs(ns.PublishedBook.Editions(ns.ownGUID)) do
        for _, part in ipairs(edition.parts) do
            for _, block in ipairs(part.blocks) do
                for _, claim in ipairs(block.claims or {}) do
                    local source = claim.sources[1]
                    supported[claim.predicate] = source and source.ref
                end
            end
        end
    end
    Eq(supported["quest.objectives-reopened"], assert(ns.History.RefFor(ns.ownGUID, lost)),
        "the reversal binds to the whole-quest observation")
    Eq(supported["quest.ready-again"], assert(ns.History.RefFor(ns.ownGUID, regained)),
        "the recovery binds to its later observation")
end
local wetlands = Wetlands.Run(T.mock, root, root)
local scene = "A Dark Iron Saboteur went for Mira Reed at Saltspray Glen. Bram Ash brought it down. "
local work = "I collected Dispatch for “A Dispatch for Menethil”."
local pickup = "I picked up Dispatch"
local pickupAtPlace = pickup .. " at Saltspray Glen"
local delivered = " and turned the quest in there."
local _, text = wetlands.main:match("^(.-)\n\n(.*)$")
Eq(text, scene .. pickup .. delivered,
    "the complete copied entry gives both actions and closes on the confirmed hand-in")
local ownKill = "I brought down a Dark Iron Dwarf with Alder Moss in the party."
Check(wetlands.expanded:find("Mira Reed brought down a Dark Iron Tunneler.", 1, true)
    and wetlands.expanded:find("Alder Moss brought down a Dark Iron Dwarf.", 1, true)
    and wetlands.expanded:find(ownKill, 1, true), "expanded Copy keeps the credited routine kills")
Check(wetlands.expanded:find("I grouped with Mira Reed.", 1, true)
    and wetlands.expanded:find("I grouped with Bram Ash.", 1, true),
    "expanded Copy still shows individual confirmed joins")

Check(wetlands.expanded:find("I took on “A Dispatch for Menethil”.", 1, true),
    "the acceptance omitted from the fight paragraph is still readable")
local detailHeading = wetlands.expanded:find("\n\nDetails\n\n", 1, true)
local accepted = wetlands.expanded:find("I took on “A Dispatch for Menethil”.", 1, true)
local join = wetlands.expanded:find("I grouped with Mira Reed.", 1, true)
local kill = wetlands.expanded:find("Mira Reed brought down a Dark Iron Tunneler.", 1, true)
Check(detailHeading and detailHeading < accepted and join < kill,
    "the expanded Copy labels the extra facts and puts the earlier party join before the kill")

local unconfirmed = Wetlands.Run(T.mock, root, root, "noHandIn")
local _, withoutHandIn = unconfirmed.main:match("^(.-)\n\n(.*)$")
Eq(withoutHandIn, scene .. work, "without a hand-in, the scene ends with the recorded acquisition")

local late = Wetlands.Run(T.mock, root, root, "lateObjective")
local _, laterAccount = late.main:match("^(.-)\n\n(.*)$")
Eq(laterAccount, scene:match("^(.-) $") .. "\n\n" .. pickupAtPlace .. delivered,
    "an acquisition observed outside the fight starts a separate quest paragraph")
Check(late.expanded:find("I took on “A Dispatch for Menethil”.", 1, true)
    and late.expanded:find("I grouped with Alder Moss.", 1, true)
    and late.expanded:find(ownKill, 1, true), "the earlier acceptance, join and routine kill remain in expanded Copy")

local moved = Wetlands.Run(T.mock, root, root, "movedHandIn")
Check(moved.main:find(pickup .. " and turned the quest in at Greenwarden’s Grove.", 1, true)
    and not moved.main:find(delivered, 1, true),
    "an uninterrupted hand-in closes the quest at its own recorded stop: " .. moved.main)

T.Section("The outdoor scene plans the source between pickup and hand-in")
do
    local replay = Wetlands.Run(T.mock, root, root, "sourcePlan")
    local aside = "Keeper Maren had said Saltspray Glen once served as a watch post for boats headed to Menethil."
    local story = pickupAtPlace .. ". " .. aside .. " I turned in the quest at Saltspray Glen."
    Check(replay.main:find(story, 1, true) and replay.expanded:find(story, 1, true),
        "the recorded pickup, local source and outcome stay in order after the fight: " .. replay.main)
end

T.Section("The joined quest paragraph settles with evidence for both actions")
local capture = Wetlands.Capture(T.mock, root, root, "lateObjective")
local ns = capture.ns
local owner = ns.ownGUID
T.mock.now = capture.start + 230 + ns.Sittings.GAP + 120
ns.UI.YourDiary.BookText.Settle(T.mock.now)
local block
for _, edition in pairs(ns.PublishedBook.Editions(owner)) do
    for _, part in ipairs(edition.parts) do
        for _, saved in ipairs(part.blocks) do
            if saved.text:find(delivered, 1, true) then block = saved end
        end
    end
end
Check(block ~= nil, "the joined paragraph settles")
Check(block.claimsComplete and #block.claims == 2,
    "both actions in the published sentence have evidence (claims: " .. #(block.claims or {}) .. ")")
if block and block.claims then
    local itemClaim, handInClaim = block.claims[1], block.claims[2]
    Eq(itemClaim.predicate, "quest.objectives-met", "the item keeps its objective evidence")
    Eq(handInClaim.predicate, "quest.turned-in", "the conclusion keeps its separate hand-in evidence")
    Eq(#handInClaim.sources, #itemClaim.sources + 1, "the contextual wording binds to the item and stop")
    for i, support in ipairs(itemClaim.sources) do
        Eq(handInClaim.sources[i + 1].ref, support.ref, "the hand-in has the same preceding evidence")
    end
end
local published = Wetlands.Copy(ns, capture.start, false)
Eq(published:sub(-#laterAccount), laterAccount, "settling and reading back the outing preserves both paragraphs")

local objective
for _, record in ipairs(capture.journey.questEpisodes) do
    if record.state == "objectivesMet" then objective = record; break end
end
local note = "I also had a different quest to finish in the harbour."
local target = { ref = ("quest-objectives:%s:%s"):format(objective.questID, objective.cycle),
    at = objective.t, mapID = objective.mapID }
Check(ns.JournalMemories.SetEncounterNote(owner, target, note), "the player can note the objective after publication")
local annotated = Wetlands.Copy(ns, capture.start, false)
Check(annotated:find(pickupAtPlace .. delivered, 1, true) and annotated:find(note, 1, true),
    "a later authored note preserves the item and its dependent conclusion together")
