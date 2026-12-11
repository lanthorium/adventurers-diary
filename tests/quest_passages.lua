local T = ...
local Check, Eq, mock = T.Check, T.Eq, T.mock
local ns = T.Boot()
local Text, Diary, Book = ns.UI.JourneyText, ns.UI.YourDiary, ns.PublishedBook
local owner = ns.ownGUID
local day = ns.DayStart(Book.StartedAt()) + T.DAY + 10 * 3600
local later = day + T.DAY
local spot = { mapID = 1436, zone = "Westfall", subZone = "Sentinel Hill", x = 0.54, y = 0.51 }
local journey = ns.Journey.Begin(owner, day, 12, spot.mapID)
local bell, clue, ending, recurring = 990001, 990002, 990003, 990004
local base = "I carried the cracked bell back to the ferry."
local branch = "I brought the cracked bell to the ferryman who had rung it."
local alternative = "I gave the cracked bell to someone other than the ferryman."
local conclusion = "I set the old bell beside its clapper.\n\nThere was enough left to ring it again."
local genericEnding = "I returned the clapper to the ferry."
local repetition = "I brought another rope to the ferry and left it with the spare lines."
local ordinaryRope = "I brought a length of rope to the ferry."

local root = ((arg[0] or ""):match("^(.*)[/\\]") or "tests") .. "/.."

T.Section("quest combat capture can start before the reading catalogue is built")
mock.fire("PLAYER_ENTERING_WORLD", true, false)
Eq(ns.QuestPassageData, nil, "login and entering the world leave the reading catalogue cold")
local objective = assert(ns.QuestPassages.CombatObjective(7, 71139))
Eq(objective.npc, 6, "the live catalogue identifies the original combat target")
Eq(ns.QuestPassages.CombatObjective(7, 71138), nil, "combat objectives still require the matching build")
Eq(ns.QuestPassages.CombatObjective(6, 71139), nil, "other quests lack a catalogue combat objective")
Eq(ns.QuestPassageData, nil, "live combat lookups leave the reading catalogue cold")

local function Stop(at)
    return { kind = "stop", from = at, to = at + 600, seconds = 600, mapID = spot.mapID,
        subZone = spot.subZone, x = spot.x, y = spot.y, r = 20, levelFrom = 12, levelTo = 12 }
end

local sitting = { from = later, to = later + 600, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
journey.sittings = ns.Sittings.Lines({ { from = day, to = day + 600 }, sitting })
journey.segments = { Stop(day), Stop(later) }

local function Record(id, cycle, at, title, build, npc, state)
    return ns.Journey.Append(journey, "questEpisodes", { t = at, questID = id, cycle = cycle,
        title = title, state = state or "turnedIn", gameBuild = build, handInNpcID = npc }, spot)
end

local function Plan(record, asLead)
    local scope = ns.JourneyRecap.Gather(journey, record.t, record.t + 1,
        { me = owner, sessions = {}, notes = {}, visits = {} }, nil, true)
    scope.kind = "day"
    if asLead then scope.passage = { kind = "quest", t = record.t, name = record.title, record = record } end
    local plan = Text.PlanOuting(scope, journey)
    if asLead then return plan.episodes[scope] end
    for _, episode in ipairs(plan.options[scope]) do
        if episode.quest and episode.quest.record == record then return episode end
    end
end

T.Section("a research-only manuscript cannot appear in the dated diary")
local draftProse = "I found a silver bell beneath the old ferry."
Eq(ns.QuestPassages.Research("quest", bell), nil, "the public addon starts without a research manuscript")
ns.LoadQuestResearch = function()
    return { quest = { [bell] = { passages = { { prose = draftProse, review_status = "draft" } } } } }
end
local manuscript = assert(ns.QuestPassages.Research("quest", bell))
Eq(manuscript.passages[1].prose, draftProse, "a development manuscript can still be read")
local draftHandIn = Record(bell, 100, later + 1, "The Ferry Bell", 69893)
local generic = assert(Plan(draftHandIn))
Check(not generic.researchPassage and generic.text ~= draftProse, "a draft is unavailable to the writer")

local shippedCatalog = assert(ns.QuestPassageData, "the first dated quest reading loaded the catalogue")
Eq(shippedCatalog.quests[7].combat, objective, "capture and reading share one combat objective")
local fixture = { L = ns.L }
assert(loadfile(root .. "/tests/fixtures/QuestPassages.lua"))("AdventurersDiary", fixture)
ns.QuestPassageData = fixture.LoadQuestPassageData()

T.Section("conditions choose one passage and require recorded evidence")
local known = Record(bell, 1, day + 20, "The Ferry Bell", 69893, 41)
Eq(Plan(known).text, branch, "the observed recipient chooses the matching variant")
local unknown = Record(bell, 2, day + 30, "The Ferry Bell", 69893)
Eq(Plan(unknown).text, base, "an unknown recipient supports neither branch")
local other = Record(bell, 3, day + 40, "The Ferry Bell", 69893, 42)
Eq(Plan(other).text, alternative, "a known different recipient proves exclusion")
local legacy = Record(bell, 4, day + 50, "The Ferry Bell")
Check(Plan(legacy).text ~= base, "unversioned hand-ins need author-approved compatibility")
local changed = Record(bell, 5, day + 60, "The Ferry Bell", 69894)
Check(Plan(changed).text ~= base, "a different build stays with generic wording")
local titleMissing = Record(bell, 19, day + 65, nil, 69893)
Eq(Plan(titleMissing).title, "The Ferry Bell", "an observed hand-in can use its researched title when the client missed it")
Eq(Plan(titleMissing).text, base, "the canonical quest ID still selects the story")
local onlyObjectives = Record(bell, 6, day + 70, "The Ferry Bell", 69893, nil, "objectivesMet")
Check(Plan(onlyObjectives).text ~= base, "objective completion cannot publish hand-in prose")
local first = Record(recurring, 7, day + 80, "Ferry Rope", 69893)
local repeatVisit = Record(recurring, 8, day + 90, "Ferry Rope", 69893)
Eq(Plan(first).text, ordinaryRope, "the base entry can stand alone")
Eq(Plan(first).automatic, false, "routine standalone prose preserves the diary's selection rules")
Eq(Plan(first, true).text, ordinaryRope, "the authored wording can replace a quiet quest lead already chosen by the diary")
Eq(Plan(repeatVisit).text, repetition, "a prior observed cycle can support repetition")

local title = "Ferry Rope"
Record(recurring, 20, day + 91, title, nil, nil, "accepted")
Record(recurring, 21, day + 92, title, nil, nil, "accepted")
Record(recurring, 21, day + 93, title, nil, nil, "objectivesMet")
local partial = Record(recurring, 20, day + 94, title, 69893)
Eq(Plan(partial).text, repetition, "the other cycle cannot supply objective completion")
local full = Record(recurring, 21, day + 95, title, 69893)
Eq(Plan(full).text, "I took on the work for the ferry and finished it before I brought the rope in.",
    "acceptance and completed objectives in the same cycle support the richer version")

T.Section("earlier own history supports an arc while future or simultaneous knowledge cannot")
local alternate = ns.Journey.Begin(T.F.FRIEND.guid, day, 12, spot.mapID)
ns.Journey.Append(alternate, "questEpisodes", { t = day + 110, questID = clue, cycle = 1,
    title = "The Ferry Ledger", state = "turnedIn", gameBuild = 69893 }, spot)
local withoutClue = Record(ending, 9, day + 120, "The Bell Clapper")
local learned = Record(clue, 10, day + 120, "The Ferry Ledger", 69893)
Eq(Plan(withoutClue).text, genericEnding, "another owner or a same-second event cannot establish earlier knowledge")
local withClue = Record(ending, 11, later + 40, "The Bell Clapper")
local candidate = Plan(withClue)
Eq(candidate.text, conclusion, "observations from a previous outing support the conclusion")
local itemEnding = ns.QuestPassages.Select(owner, withClue, later, true)
Eq(itemEnding.prose, genericEnding, "after a final pickup the same history selects the quest delivery over an arc conclusion")
Eq(#candidate.claims[1].sources, 3, "the authored claim binds the anchor and both past hand-ins")
Eq(candidate.claims[1].arguments.passage, "arc:ferry:ending", "published claims identify the exact authored passage")

T.Section("the dated reading and Copy preserve one authored memory")
local original = StaticPopup_Show
StaticPopup_Show = function(...)
    local dialog = original(...)
    dialog.EditBox = {
        SetMultiLine = function() end,
        SetText = function(self, value) self.text = value end,
        SetFocus = function() end,
        HighlightText = function() end,
    }
    return dialog
end

local function Copy(at)
    ns.UI.ShowJournal(nil, "journey")
    ns.UI.RefreshJourneyPage(false)
    Check(Diary.OpenOutingAt(at or later), "the recorded quest opens its dated outing")
    local page = ns.UI.JourneyPage()
    local action = assert(Diary.OutingCopyItem(page, page.recap.entries[page.open]))
    action.action()
    return assert(mock.popups[#mock.popups].EditBox.text)
end

mock.now = later + 600 + ns.Sittings.GAP + 121
Diary.BookText.Settle(mock.now)
local copied = Copy()
Check(not copied:find(draftProse, 1, true), "Copy cannot publish the disabled manuscript")
local where = copied:find(conclusion, 1, true)
Check(where and not copied:find(conclusion, where + 1, true), "Copy prints the arc conclusion once")
Check(not copied:find(genericEnding, 1, true), "Copy omits the competing standalone entry")
local edition = Book.Get(owner, ("e:%.0f"):format(sitting.entryID))
Check(edition, "the normal dated writer settles the authored edition")
local published
for _, part in ipairs(edition.parts) do
    for _, block in ipairs(part.blocks) do
        for _, claim in ipairs(block.claims or {}) do
            if claim.arguments.passage == "arc:ferry:ending" then published = claim end
        end
    end
end
Check(published and #published.sources == 3, "the settled arc retains each exact evidence binding")
ns.QuestPassageData.passages[ending][1].prose = "I have a different story to tell about the bell."
Eq(Copy(), copied, "a later wording change leaves the settled diary intact")
Check(ns.History.EraseRevision(owner, ns.History.Ref(learned, "questEpisodes")), "the earlier clue is erased")
Eq(Plan(withClue).text, genericEnding, "an erased source cannot support a new version")

T.Section("the Northshire catalog uses native quest hand-ins and the dated Copy action")
ns.QuestPassageData = shippedCatalog
local northshire = os.time({ year = 2026, month = 11, day = 29, hour = 10 })
local northshireStop = Stop(northshire)
northshireStop.mapID, northshireStop.subZone = 1429, "Northshire Valley"
journey.segments[#journey.segments + 1] = northshireStop
journey.sittings = ns.Sittings.Lines({ { from = day, to = day + 600 }, sitting,
    { from = northshire, to = northshire + 600, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() } })
mock.now, mock.mapID, mock.zone, mock.subZone = northshire, 1429, "Elwynn Forest", "Northshire Valley"
mock.position = { x = 0.48, y = 0.42 }
mock.mapNames[1429], mock.mapNames[1436] = "Elwynn Forest", "Westfall"
local report = { id = 197, name = "Marshal McBride" }
local deputy = { id = 823, name = "Deputy Willem" }
local cases = {
    { id = 783, title = "A Threat Within", npc = report, words = "I reported to Marshal McBride at Northshire Abbey." },
    { id = 7, title = "Kobold Camp Cleanup", npc = report,
        words = "With ten kobold vermin down, I went to Marshal McBride to finish the job." },
    { id = 18, title = "Brotherhood of Thieves", npc = deputy,
        words = "I handed Deputy Willem the red bandanas he’d asked for.", item = "Red Burlap Bandana" },
}
local kobolds = cases[2]
local selectedQuest
_G.GetQuestID = function() return selectedQuest and selectedQuest.id end
C_QuestLog = setmetatable({
    GetTitleForQuestID = function(id)
        if selectedQuest and selectedQuest.id == id then return selectedQuest.title end
    end,
}, { __index = C_QuestLog })
local function HandIn(scenario, build, npc)
    selectedQuest = scenario
    _G.GetBuildInfo = function() return "1.60.1", build, "Nov 25 2026", 16001 end
    mock.now = mock.now + 30
    mock.SetUnit("questnpc", npc and {
        name = { npc.name }, guid = ("Creature-0-0-0-0-%d-00000001"):format(npc.id), isPlayer = false,
    })
    mock.fire("QUEST_COMPLETE")
    mock.fire("QUEST_TURNED_IN", scenario.id, 50, 0)
    local record = journey.questEpisodes[#journey.questEpisodes]
    Eq(record.questID, scenario.id, "the native hand-in captures the quest ID")
    Eq(record.handInNpcID, npc and npc.id, "the reward dialog supplies the exact recipient")
    return record
end
for _, scenario in ipairs(cases) do
    if scenario.item then
        local function Snapshot(have)
            return { { kind = "item", key = scenario.item, need = 12, have = have, done = have == 12 } }
        end
        mock.now = mock.now + 2
        ns.Quests.Accept(journey, scenario.id, mock.now, scenario.title, Snapshot(11))
        mock.now = mock.now + 15
        ns.Quests.Observe(journey, scenario.id, mock.now, scenario.title, Snapshot(12))
    end
    local record = HandIn(scenario, "71139", scenario.npc)
    Eq(record.gameBuild, 71139, "the recorded build matches the verified catalog")
    Eq(record.mapID, 1429, "the native hand-in captures the Elwynn Forest map")
    Eq(Plan(record).text, scenario.words, "the normal writer selects the verified passage")
end
local northshireCopy = Copy(northshire)
for _, scenario in ipairs(cases) do
    local start = northshireCopy:find(scenario.words, 1, true)
    Check(start and not northshireCopy:find(scenario.words, start + 1, true),
        "the main Copy reads each distinct hand-in once: " .. scenario.title)
    if scenario.item then
        Check(northshireCopy:find("I collected the last Red Burlap Bandana I needed for “Brotherhood of Thieves” at Northshire Valley. "
            .. scenario.words, 1, true), "a shipped passage provides the outcome of the observed collection: " .. northshireCopy)
    end
end

T.Section("unproven Northshire hand-ins use the ordinary diary writer")
local scenario = cases[1]
for _, contrast in ipairs({
    { build = "71140", npc = report },
    { build = "71139", npc = deputy },
    { build = "71139" },
    { build = "71139", npc = report, mapID = 1436 },
}) do
    mock.mapID = contrast.mapID or 1429
    local option = Plan(HandIn(scenario, contrast.build, contrast.npc))
    Check(option and not option.researchPassage and option.text ~= scenario.words,
        "a build, recipient or required map without matching evidence uses generic wording")
end

T.Section("a verified dungeon hand-in can use its readable instance")
local instanceQuest = { id = 3982, title = "What Is Going On?" }
mock.inInstance, mock.instanceName, mock.instanceID = true, "Blackrock Depths", 230
local inside = HandIn(instanceQuest, "71139")
Eq(inside.handInInstanceID, 230, "a turn-in in a dungeon preserves its readable instance without a quest recipient")
local instancePassage = Plan(inside)
Check(instancePassage.researchPassage and instancePassage.text:find("Gor’shak", 1, true),
    "the verified dungeon hand-in uses that quest’s researched story")
local differentRecipient = Plan(HandIn(instanceQuest, "71139", deputy))
Check(differentRecipient and not differentRecipient.researchPassage,
    "a readable contradictory recipient blocks the location-only fallback")
for _, instanceID in ipairs({ 229, false }) do
    mock.instanceID = instanceID or nil
    local unsupported = Plan(HandIn(instanceQuest, "71139"))
    Check(unsupported and not unsupported.researchPassage, "a different or unreadable instance uses ordinary quest wording")
end
mock.inInstance, mock.instanceName, mock.instanceID = nil, nil, nil

T.Section("current receivers take precedence over inherited quest records")
for _, example in ipairs({
    { id = 5635, title = "Desperate Prayer", words = "High Priest Rohan taught me Desperate Prayer",
        current = { id = 11406, name = "High Priest Rohan" }, previous = { id = 376, name = "High Priestess Laurena" } },
    { id = 1794, title = "The Tome of Valor", words = "Tiza",
        current = { id = 6179, name = "Tiza Battleforge" }, previous = { id = 5149, name = "Brandur Ironhammer" } },
}) do
    local verified = Plan(HandIn(example, "71139", example.current))
    Check(verified and verified.researchPassage and verified.text:find(example.words, 1, true),
        "the recorded current recipient gives the tailored story for quest " .. example.id)
    local inherited = Plan(HandIn(example, "71139", example.previous))
    Check(inherited and not inherited.researchPassage,
        "a recipient from the inherited definition cannot give the tailored story for quest " .. example.id)
end

T.Section("Alterac Valley supplies can use the battlefield receipt")
local supplies = { id = 5892, title = "Irondeep Supplies" }
mock.inInstance, mock.instanceType, mock.instanceName, mock.instanceID = true, "pvp", "Alterac Valley", 30
local receipt = HandIn(supplies, "71139")
local supplyStory = Plan(receipt)
Check(supplyStory and supplyStory.researchPassage and supplyStory.text:find("Irondeep’s supplies", 1, true),
    "a matching battlefield hand-in supplies the mine story when the recipient is hidden")
mock.inInstance, mock.instanceType, mock.instanceName, mock.instanceID = nil, "party", nil, nil

T.Section("quest Copy attributes matching kills and keeps uncertain progress neutral")
local function CombatOuting(actors, credited, creature, split, scenario)
    scenario = scenario or kobolds
    local label = scenario.target or "Kobold Vermin"
    local format = scenario.bare and "%s" or QUEST_MONSTERS_KILLED or "%s slain: %d/%d"
    local at = ns.DayStart(mock.now) + T.DAY + 10 * 3600
    local stop = Stop(at)
    stop.mapID, stop.subZone = 1429, "Northshire Valley"
    journey.segments[#journey.segments + 1] = stop
    local ranges = ns.Sittings.List(journey)
    ranges[#ranges + 1] = { from = at, to = at + 600, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
    journey.sittings = ns.Sittings.Lines(ranges)
    mock.now, mock.mapID, selectedQuest = at, 1429, scenario
    local objective = { text = ns.Fmt(format, label, 0, 10), type = "monster", numFulfilled = 0,
        numRequired = 10, finished = false }
    local objectives = { objective }
    if scenario.second then
        objectives[2] = { text = ns.Fmt(format, scenario.second, 0, 3), type = "monster", numFulfilled = 0,
            numRequired = 3, finished = false }
    end
    mock.quests = { { questID = scenario.id, title = scenario.title, objectives = objectives } }
    ns.Fire("SD_WORLD_SETTLED")
    mock.now = at + 2
    mock.fire("QUEST_ACCEPTED", 1, scenario.id)
    mock.now, mock.inCombat = at + 4, true
    mock.fire("PLAYER_REGEN_DISABLED")
    for i, actor in ipairs(actors) do
        mock.now = at + 4 + i
        local npc = type(creature) == "table" and creature[i] or (creature or 6)
        local enemy = ("Creature-0-0-0-0-%d-%012X"):format(npc, i)
        if scenario.target then
            local name = (scenario.killNames and scenario.killNames[i]) or scenario.killName or label
            mock.SetUnit("target", { guid = enemy, name = { name }, isPlayer = false,
                hostile = true, visible = true })
        end
        mock.fire("PARTY_KILL", actor, enemy)
        mock.fire("PARTY_KILL", actor, enemy)
    end
    if split then
        mock.inCombat = false
        mock.fire("PLAYER_REGEN_ENABLED")
    end
    mock.now = at + 12
    objective.text = ns.Fmt(format, label, credited, 10)
    objective.numFulfilled, objective.finished = credited, credited == 10
    if scenario.second then
        objectives[2].text, objectives[2].numFulfilled = ns.Fmt(format, scenario.second, 1, 3), 1
    end
    mock.fire("QUEST_LOG_UPDATE")
    if scenario.closeQueued then
        mock.inCombat = false
        mock.fire("PLAYER_REGEN_ENABLED")
    end
    mock.RunTimers()
    mock.now, mock.inCombat = at + 17, false
    mock.fire("PLAYER_REGEN_ENABLED")
    if scenario.turnInLater then
        at = at + T.DAY
        local returnStop = Stop(at)
        returnStop.mapID, returnStop.subZone = stop.mapID, stop.subZone
        journey.segments[#journey.segments + 1] = returnStop
        ranges[#ranges + 1] = { from = at, to = at + 600, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
        journey.sittings = ns.Sittings.Lines(ranges)
        mock.now = at + 30
    end
    HandIn(scenario, "71139", report)
    mock.quests = {}
    if scenario.target then mock.SetUnit("target", nil) end
    -- Copy can include the other days from the same adventure.
    local account = Copy(at)
    return account:match(".*\n\n([^\n]+)$") or account, at
end

mock.SetUnit("party1", T.F.Like(T.F.FRIEND, { visible = true }))
mock.groupSize = 2
mock.fire("PLAYER_ENTERING_WORLD", true, false)
mock.RunTimers()
_G.GetBuildInfo = function() return "1.60.1", "71139", "Nov 25 2026", 16001 end
local other = T.F.FRIEND.guid
local function Has(account, sentence)
    return account:find(sentence, 1, true) ~= nil
end
local alone = CombatOuting({ owner, owner }, 2)
Check(Has(alone, "I brought down two kobold vermin."), "two distinct personal kills appear in Copy: " .. alone)
Check(not Has(alone, kobolds.words), "the neutral recap yields to the attributed account")
local party = CombatOuting({ other }, 1)
Check(Has(party, "My party brought down one kobold vermin.") and not Has(party, "I brought down"),
    "party credit stays with the party: " .. party)
local mixed, mixedAt = CombatOuting({ owner, other }, 2)
Check(Has(mixed, "I brought down one kobold vermin.") and Has(mixed, "My party brought down one kobold vermin."),
    "each role gets its own supported tally: " .. mixed)
local proof = journey.questObjectiveObservations[#journey.questObjectiveObservations]
local proofRef = ns.History.Ref(proof, "questObjectiveObservations")
mock.now = mixedAt + 600 + ns.Sittings.GAP + 121
Diary.BookText.Settle(mock.now)
local sealed
for _, edition in pairs(Book.Editions(owner)) do
    for _, part in ipairs(edition.parts) do
        for _, block in ipairs(part.blocks) do
            if block.text == mixed then sealed = block end
        end
    end
end
Check(sealed and sealed.claimsComplete and sealed.support[proofRef],
    "the settled paragraph retains the exact objective evidence")
Check(Has(Copy(mixedAt), mixed), "Copy rereads the settled attributed sentence")

mock.SetUnit("party1", T.F.Like(T.F.FRIEND, { visible = false }))
for _, fallback in ipairs({
    CombatOuting({ owner }, 2),
    CombatOuting({ owner, owner }, 2, 80),
    CombatOuting({ owner }, 1, 6, true),
    (CombatOuting({ other }, 1)),
}) do
    Check(Has(fallback, kobolds.words) and not Has(fallback, "I brought down"),
        "missing, wrong-creature, late or invisible party evidence preserves the neutral hand-in: " .. fallback)
end

T.Section("any quest can use an exact combat objective without a research entry")
mock.SetUnit("party1", T.F.Like(T.F.FRIEND, { visible = true }))
local wolves = { id = 990011, title = "A Wolf Hunt", target = "Forest Wolf" }
local previousFormat = QUEST_MONSTERS_KILLED
_G.QUEST_MONSTERS_KILLED = "%2$d/%3$d: %1$s"
local wolfCopy, wolfAt = CombatOuting({ owner, owner, other }, 3, 80, false, wolves)
Check(Has(wolfCopy, "I’d brought down two Forest Wolves for the quest. My party had brought down one more."),
    "quest Copy keeps the two roles clear without naming the same creature twice: " .. wolfCopy)
Check(Has(wolfCopy, "A Wolf Hunt") and Has(wolfCopy, "Marshal McBride"),
    "the hand-in is still in the attributed account: " .. wolfCopy)
local wolfProof = journey.questObjectiveObservations[#journey.questObjectiveObservations]
Check(wolfProof and wolfProof.changes[1].combat and wolfProof.changes[1].combat.npc == 80,
    "generic attribution is stored on the matching objective change")
local wolfStats = ns.CreatureHistory.Statistics and ns.CreatureHistory.Statistics(owner, 80).quests or {}
local wolfObjective
for _, quest in ipairs(wolfStats) do if quest.questID == wolves.id then wolfObjective = quest end end
Check(wolfObjective and wolfObjective.kills == 3 and wolfObjective.personalKills == 2 and wolfObjective.partyKills == 1,
    "creature quest statistics keep the precise scope and both credits for observed objective progress")
T.Eq(wolfObjective.title, "A Wolf Hunt", "the title can come from the same attempt's confirmed hand-in")
local wolfRef = ns.History.Ref(wolfProof, "questObjectiveObservations")
mock.now = wolfAt + 600 + ns.Sittings.GAP + 121
Diary.BookText.Settle(mock.now)
local wolfClaim
for _, edition in pairs(Book.Editions(owner)) do
    for _, part in ipairs(edition.parts) do
        for _, block in ipairs(part.blocks) do
            if block.text == wolfCopy then
                for _, claim in ipairs(block.claims or {}) do
                    if claim.predicate == "quest.combat" then wolfClaim = claim end
                end
            end
        end
    end
end
Check(wolfClaim and wolfClaim.sources[2] and wolfClaim.sources[2].ref == wolfRef
    and wolfClaim.sources[2].match.index == 1,
    "the settled generic paragraph binds its objective change as evidence")
Check(Has(Copy(wolfAt), wolfCopy), "the generic attribution survives settling")

local scouts = { id = 990012, title = "The Crossing", target = "Forest Wolf", second = "Riverpaw Scout",
    killNames = { "Forest Wolf", "Riverpaw Scout" } }
scouts.closeQueued = true
local two = CombatOuting({ owner, other }, 1, { 80, 82 }, false, scouts)
Check(Has(two, "I’d brought down one Forest Wolf for the quest. My party had brought down one Riverpaw Scout."),
    "distinct objectives keep their own credit when a read queued in combat settles at its end: " .. two)
scouts.closeQueued = nil
local laterWolves = { id = 990013, title = "The Valley Hunt", target = "Forest Wolf", turnInLater = true }
local returned = CombatOuting({ owner }, 1, 80, false, laterWolves)
Check(Has(returned, "The Valley Hunt") and Has(returned, "I’d brought down one Forest Wolf for the quest."),
    "a later outing can recount exact combat from the same quest attempt: " .. returned)
scouts.second, scouts.killNames = "Forest Wolf", nil
local duplicate = CombatOuting({ owner }, 1, 80, false, scouts)
Check(Has(duplicate, "The Crossing") and not Has(duplicate, "brought down"),
    "a single kill cannot identify two indistinguishable objectives: " .. duplicate)

wolves.killName = "Forest Lurker"
local wrongName = CombatOuting({ owner }, 1, 81, false, wolves)
wolves.killName = nil
local ambiguous = CombatOuting({ owner, other }, 2, { 80, 81 }, false, wolves)
local unequal = CombatOuting({ owner }, 2, 80, false, wolves)
wolves.bare = true
local bare = CombatOuting({ owner }, 1, 80, false, wolves)
for _, fallback in ipairs({ wrongName, ambiguous, unequal, bare }) do
    Check(Has(fallback, "A Wolf Hunt") and not Has(fallback, "brought down"),
        "an unproven kill objective preserves the neutral hand-in: " .. fallback)
end
_G.QUEST_MONSTERS_KILLED = previousFormat
local knownKobolds = T.F.Like(kobolds, { target = "Kobold Vermin" })
local impostor = CombatOuting({ owner }, 1, 80, false, knownKobolds)
Check(Has(impostor, kobolds.words) and not Has(impostor, "brought down"),
    "a generic same-name match cannot override a verified catalogue creature: " .. impostor)

T.Section("the dated diary recalls finished work from the same native quest attempt")
local firstDay = ns.DayStart(mock.now) + T.DAY + 10 * 3600
local returnDay = firstDay + T.DAY
local ranges = ns.Sittings.List(journey)
for _, at in ipairs({ firstDay, returnDay }) do
    journey.segments[#journey.segments + 1] = Stop(at)
    ranges[#ranges + 1] = { from = at, to = at + 600, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
end
journey.sittings = ns.Sittings.Lines(ranges)
mock.now, mock.mapID, mock.zone, mock.subZone = firstDay, spot.mapID, spot.zone, spot.subZone
selectedQuest = { id = 990090, title = "The Mill Ledger" }
local millQuest = selectedQuest
local objective = { text = "Mill Ledger: 0/1", type = "item", numFulfilled = 0, numRequired = 1, finished = false }
mock.quests = { { questID = millQuest.id, title = millQuest.title, objectives = { objective } } }
ns.Fire("SD_WORLD_SETTLED")
mock.now = firstDay + 2
mock.fire("QUEST_ACCEPTED", 1, millQuest.id)
mock.now = firstDay + 12
objective.text, objective.numFulfilled, objective.finished = "Mill Ledger: 1/1", 1, true
mock.fire("QUEST_LOG_UPDATE")
mock.RunTimers()
local finished = journey.questEpisodes[#journey.questEpisodes]
Eq(finished.state, "objectivesMet", "native capture records finished objectives")
local firstReading = assert(Copy(firstDay + 12):match(".*\n\n([^\n]+)$"))
Check(Has(firstReading, "I collected Mill Ledger for “The Mill Ledger” at Sentinel Hill."),
    "first date shows the observed objective work: " .. firstReading)
Check(not Has(firstReading, report.name), "first date cannot know the hand-in recipient")

mock.now = returnDay
HandIn(millQuest, "71139", report)
local handIn = journey.questEpisodes[#journey.questEpisodes]
Eq(handIn.cycle, finished.cycle, "native capture links the two dates to the same attempt")
local returnReading = assert(Copy(handIn.t):match(".*\n\n([^\n]+)$"))
local when = ns.UI.Format.DayMonth(finished.t, handIn.t)
Eq(returnReading, "I’d finished the work for “The Mill Ledger” on " .. when .. ". I handed it in to Marshal McBride at Sentinel Hill.",
    "return date recalls finished work and advances to the recorded recipient")
local cycle = finished.cycle
finished.cycle, handIn.cycle = 0, 0
local unlinked = assert(Plan(handIn)).text
Check(Has(unlinked, "I handed in “The Mill Ledger”") and not Has(unlinked, "finished the work"),
    "records without a valid attempt ID cannot establish the continued work")
finished.cycle, handIn.cycle = cycle, cycle
Check(ns.History.EraseRevision(owner, ns.History.Ref(finished, "questEpisodes")), "the earlier objective record is erased")
local repaired = assert(Plan(handIn)).text
Check(Has(repaired, "I handed in “The Mill Ledger” to Marshal McBride") and not Has(repaired, "finished the work"),
    "when the source is removed, an ordinary hand-in still reads on its own: " .. repaired)

T.Section("engineering hand-ins describe the errand and leave the reason to the author")
do
    local note = "I wanted to build a clock for my sister."
    for i, errand in ipairs({
        { id = 3632, title = "Gnome Engineering", npc = 7944, map = 1455, place = "Ironforge",
            words = "I took the Manual of Engineering Disciplines to Tinkmaster Overspark in Ironforge." },
        { id = 3633, title = "Goblin Engineering", npc = 8126, map = 1446, place = "Gadgetzan",
            words = "I brought the engineering manual to Nixx Sprocketspring in Gadgetzan." },
        { id = 3630, title = "Gnome Engineering", npc = 7944, map = 1455, place = "Ironforge",
            words = "I took the Manual of Engineering Disciplines to Tinkmaster Overspark in Ironforge." },
    }) do
        local at = returnDay + i * T.DAY
        local stop = Stop(at)
        stop.mapID, stop.subZone = errand.map, errand.place
        journey.segments[#journey.segments + 1] = stop
        local visits = ns.Sittings.List(journey)
        local visit = { from = at, to = at + 600, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
        visits[#visits + 1] = visit
        journey.sittings = ns.Sittings.Lines(visits)
        local record = ns.Journey.Append(journey, "questEpisodes", { t = at + 30, questID = errand.id,
            cycle = 1, title = errand.title, state = "turnedIn", gameBuild = 71139 }, stop)
        Check(not Plan(record).researchPassage, "an unknown recipient keeps the ordinary hand-in")
        record.handInNpcID = errand.npc
        ns.Journey.Touch()
        mock.now = at + 100
        local key = ("e:%.0f"):format(visit.entryID)
        ns.JournalMemories.SetOutingNote(owner, ns.DayStart(at), at, note, key)
        local account = Copy(at)
        Check(Has(account, errand.words) and Has(account, note), "Copy keeps the errand and the author's motive: " .. account)
        Eq(Plan(record).text, errand.words, "the recipient alone supports only the named errand")
        local page = ns.UI.JourneyPage()
        for _, row in ipairs(page.items) do
            if row.chapterKey == "outing-details" then row.action(); break end
        end
        local action = assert(Diary.OutingCopyItem(page, page.recap.entries[page.open]))
        action.action()
        local expanded = mock.popups[#mock.popups].EditBox.text
        local paragraphs = assert(account:match("^.-\n\n(.+)$"), "ordinary Copy has paragraphs after the date")
        Check(Has(expanded, paragraphs) and Has(expanded, "Details"), "expanded Copy keeps the account intact: " .. expanded)

        if errand.id == 3633 then
            local passage = shippedCatalog.passages[errand.id][1]
            local current = passage.prose
            passage.prose = current .. " I wanted to learn how goblin engineers worked with heavy gear and high explosives."
            mock.now = visit.to + ns.Sittings.GAP + 121
            Diary.BookText.Settle(mock.now)
            local sealed = Copy(at)
            Check(Has(sealed, passage.prose), "the previous manuscript is sealed in this edition")
            passage.prose = current
            Eq(Copy(at), sealed, "ordinary rereading preserves the previous edition")
            local preview = assert(Diary.BookRewritePreview(page, page.recap.entries[page.open]))
            Check(Diary.BookRewriteAccept(preview), "the reader accepts the explicit rewrite")
            local rewritten = Copy(at)
            Check(Has(rewritten, current) and Has(rewritten, note) and not Has(rewritten, "I wanted to learn how"),
                "rewriting corrects the errand and preserves the author's own words: " .. rewritten)
        end
    end
end

T.Section("fresh native quest chains retain the earlier hand-in at acceptance")
do
    local first = { id = 990101, title = "Repair the Ferry" }
    local nextQuest = { id = 990102, title = "The Crossing Ledger" }
    local unrelated = { id = 990103, title = "Another Errand" }
    local firstDate = ns.DayStart(mock.now) + T.DAY + 10 * 3600
    local secondDate = firstDate + T.DAY
    local visits = ns.Sittings.List(journey)
    for _, at in ipairs({ firstDate, secondDate }) do
        journey.segments[#journey.segments + 1] = Stop(at)
        visits[#visits + 1] = { from = at, to = at + 600, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
    end
    journey.sittings = ns.Sittings.Lines(visits)
    local previousDB = _G.LibQuestieDB
    _G.LibQuestieDB = { RequireContract = function(version) return version == 3 end,
        Quest = { Get = function(id, field)
            if id == nextQuest.id and field == "preQuestSingle" then return { first.id } end
        end } }
    mock.now, mock.mapID, mock.zone, mock.subZone = firstDate, spot.mapID, spot.zone, spot.subZone
    mock.quests = {}
    local prior = HandIn(first, "71139", report)
    selectedQuest = nextQuest
    local work = { text = "Inspect the ledger", type = "event", numFulfilled = 0, numRequired = 1, finished = false }
    mock.quests = { { questID = nextQuest.id, title = nextQuest.title, objectives = { work } } }
    mock.fire("QUEST_ACCEPTED", 1, nextQuest.id)
    local accepted = journey.questEpisodes[#journey.questEpisodes]
    Eq(accepted.t, prior.t, "two native events can share a timestamp")
    _G.LibQuestieDB = nil

    local beforeEnding = Copy(firstDate)
    Check(Has(beforeEnding, "I handed in “Repair the Ferry” to Marshal McBride"),
        "the earlier date tells its own hand-in")
    Check(not Has(beforeEnding, "I handed in “The Crossing Ledger”"), "the first outing cannot tell the later result")
    mock.now = secondDate
    work.numFulfilled, work.finished = 1, true
    mock.fire("QUEST_LOG_UPDATE")
    mock.RunTimers()
    Eq(journey.questEpisodes[#journey.questEpisodes].state, "objectivesMet", "the follow-up has normal objective capture")
    local laterHandIn = HandIn(nextQuest, "71139", report)
    local expected = "I’d finished “Repair the Ferry” before taking on “The Crossing Ledger”. I handed it in to Marshal McBride at Sentinel Hill."
    local laterReading = Copy(laterHandIn.t)
    Check(Has(laterReading, expected), "the next outing advances the native chain: " .. laterReading)
    Eq(accepted.prerequisiteHandIn, prior.diaryRecordID, "acceptance retains the exact earlier occurrence")
    local importedStep = ns.StoryChapters.EarlierQuestStep
    ns.StoryChapters.EarlierQuestStep = function(_, record)
        if record.questID == laterHandIn.questID then return prior end
    end
    Check(Has(Copy(laterHandIn.t), expected), "a simultaneous import does not displace the verified native relation")
    ns.StoryChapters.EarlierQuestStep = importedStep
    mock.now = secondDate + 600 + ns.Sittings.GAP + 121
    Diary.BookText.Settle(mock.now)
    local proof
    for _, edition in pairs(Book.Editions(owner) or {}) do
        for _, part in ipairs(edition.parts) do
            for _, block in ipairs(part.blocks) do
                for _, claim in ipairs(block.claims or {}) do
                    if claim.form == "recorded-prerequisite-continuation" then proof = claim end
                end
            end
        end
    end
    Check(proof and #proof.sources == 2, "the settled callback retains both recorded sources")
    Eq(proof.sources[1].ref, ns.History.Ref(accepted, "questEpisodes"), "the callback binds the captured acceptance edge")
    Eq(proof.sources[2].ref, ns.History.Ref(prior, "questEpisodes"), "the callback binds the exact earlier hand-in")
    Check(Has(Copy(laterHandIn.t), expected), "the future reading survives ordinary settled rereading")

    selectedQuest = unrelated
    mock.quests = { { questID = unrelated.id, title = unrelated.title } }
    mock.fire("QUEST_ACCEPTED", 1, unrelated.id)
    local noLink = journey.questEpisodes[#journey.questEpisodes]
    Eq(noLink.prerequisiteHandIn, nil, "missing metadata leaves a normal acceptance")
    _G.LibQuestieDB = { RequireContract = function(version) return version == 3 end,
        Quest = { Get = function(id, field)
            if id == unrelated.id and field == "preQuestSingle" then return { first.id } end
        end } }
    local noObservation = HandIn(unrelated, "71139", report)
    local neutral = assert(Plan(noObservation)).text
    Check(Has(neutral, "Another Errand") and not Has(neutral, "Repair the Ferry"),
        "metadata arriving after acceptance cannot retrofit a connection")
    Check(ns.History.EraseRevision(owner, ns.History.Ref(prior, "questEpisodes")), "the prerequisite source can be erased")
    local repaired = assert(Plan(laterHandIn)).text
    Check(not Has(repaired, "Repair the Ferry") and Has(repaired, "The Crossing Ledger"),
        "erasing the earlier proof preserves the later standalone hand-in: " .. repaired)
    local reread = Copy(laterHandIn.t)
    Check(Has(reread, "I handed in “The Crossing Ledger”") and not Has(reread, "I’d finished “Repair the Ferry”"),
        "settled Copy also removes the unsupported callback and keeps the later hand-in: " .. reread)
    _G.LibQuestieDB = previousDB
end

T.Section("typed quest endings bind each deed to its own evidence")
do
    local function occurrences(words, name)
        local _, n = words:gsub(name, "")
        return n
    end
    local function armourOuting(offset, receipt, earlier, seal)
        local at = ns.DayStart(mock.now) + 2 * T.DAY + offset
        local visits = ns.Sittings.List(journey)
        local visit = { from = at, to = at + 600, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
        local location = { mapID = 1453, zone = "Stormwind City", subZone = "Dwarven District", x = .60, y = .34 }
        local halt = Stop(at)
        halt.mapID, halt.subZone = location.mapID, location.subZone
        visits[#visits + 1], journey.segments[#journey.segments + 1] = visit, halt
        journey.sittings = ns.Sittings.Lines(visits)
        if earlier then
            ns.Journey.Append(journey, "questEpisodes", { t = at - 3600, questID = 1705, cycle = 71,
                state = "turnedIn", title = "Burning Blood", gameBuild = 71139, handInNpcID = 1416 }, location)
        end
        local handIn = ns.Journey.Append(journey, "questEpisodes", { t = at + 30, questID = 1706, cycle = 72,
            state = "turnedIn", title = "Grimand's Armor", gameBuild = 71139,
            handInNpcID = 1416, handInNpcName = "Grimand Elmore" }, location)
        if receipt then
            ns.Quests.RecordItemReward(journey, {
                questID = 1706, link = "|Hitem:6971|h[Fire Hardened Coif]|h",
            }, handIn.t, handIn.t)
            ns.Quests.RecordItemReward(journey, {
                questID = 1706, link = "|Hitem:990088|h[Smith's Hammer]|h",
            }, handIn.t, handIn.t)
        end
        mock.now = at + 100
        if seal then
            mock.now = visit.to + ns.Sittings.GAP + 121
            Diary.BookText.Settle(mock.now)
        end
        return Copy(at), handIn, at, ("e:%.0f"):format(visit.entryID)
    end

    local noReceipt = armourOuting(36000, false, false)
    Check(Has(noReceipt, "Grimand Elmore") and not Has(noReceipt, "Fire Hardened Coif")
        and not Has(noReceipt, "materials"), "the hand-in is all that survives without a receipt or earlier delivery: " .. noReceipt)
    local credited, handIn = armourOuting(36000, true, false)
    Eq(occurrences(credited, "Fire Hardened Coif"), 1, "the same receipt appears once in Copy")
    Check(Has(credited, "from Grimand Elmore") and Has(credited, "Smith's Hammer")
        and not Has(credited, "materials"), "the coif, recipient and different reward have independent evidence: " .. credited)
    Eq(#handIn.itemRewards, 2, "both original receipts survive writing")
    local withDelivery, _, at, key = armourOuting(36000, true, true, true)
    Check(Has(withDelivery, "burning blood and burning rock") and Has(withDelivery, "Furen"),
        "an earlier recorded hand-in can supply the materials: " .. withDelivery)
    Eq(occurrences(withDelivery, "Fire Hardened Coif"), 1, "adding context does not repeat the reward")
    local edition = assert(Book.Get(owner, key))
    local featured, callback, otherReward
    for _, part in ipairs(edition.parts) do
        for _, block in ipairs(part.blocks) do
            for _, claim in ipairs(block.claims or {}) do
                if claim.form == "quest-reward-from-recipient" then featured = claim end
                if claim.form == "recorded-prior-delivery" then callback = claim end
                if claim.form == "confirmed-quest-reward" then otherReward = claim end
            end
        end
    end
    Check(featured and featured.arguments.item == "6971:0", "the published reward names the receipt by item identity")
    local receipt
    for _, source in ipairs(featured and featured.sources or {}) do
        if source.collection == "itemRewards" then receipt = source.match.link end
    end
    Check(receipt and receipt:find("6971", 1, true), "the reward binds the exact receipt")
    local otherSource = otherReward and otherReward.sources[2]
    Check(otherSource and otherSource.collection == "itemRewards" and otherSource.match.link:find("990088", 1, true),
        "the other reward binds its own receipt independently of the featured item")
    Check(callback and callback.sources[1].ref ~= callback.sources[2].ref,
        "the personal callback binds both the present and earlier hand-ins")
    Eq(Copy(at), withDelivery, "settled Copy reads the same account again")

    local realize = ns.QuestPassages.Completion
    ns.QuestPassages.Completion = function() end
    local old, _, oldAt = armourOuting(36000, true, false, true)
    ns.QuestPassages.Completion = realize
    Check(occurrences(old, "Fire Hardened Coif") == 2, "the older manuscript and reward were both published")
    Eq(Copy(oldAt), old, "enabling the typed writer leaves an unmodified publication sealed")
end

T.Section("a delivery refers to a visible objective item and keeps both places")
do
    local at = ns.DayStart(mock.now) + 2 * T.DAY + 36000
    local stop = Stop(at)
    stop.mapID, stop.subZone = 1429, "Northshire Vineyards"
    stop.to, stop.seconds = at + 180, 180
    local destination = Stop(at + 200)
    destination.mapID, destination.subZone = 1429, "Northshire Abbey"
    journey.segments[#journey.segments + 1] = stop
    journey.segments[#journey.segments + 1] = destination
    local visits = ns.Sittings.List(journey)
    visits[#visits + 1] = { from = at, to = at + 800, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
    journey.sittings = ns.Sittings.Lines(visits)
    local quest = { id = 6, title = "Bounty on Garrick Padfoot" }
    local function snapshot(have)
        return { { kind = "item", key = "Garrick's Head", need = 1, have = have, done = have == 1 } }
    end
    mock.now, mock.mapID, mock.zone, mock.subZone = at + 20, 1429, "Elwynn Forest", stop.subZone
    ns.Quests.Accept(journey, quest.id, mock.now, quest.title, snapshot(0))
    mock.now = at + 80
    ns.Quests.Observe(journey, quest.id, mock.now, quest.title, snapshot(1))
    mock.now, mock.subZone = at + 220, destination.subZone
    HandIn(quest, "71139", deputy)
    local account = Copy(at)
    Check(Has(account, "I collected Garrick's Head at Northshire Vineyards.")
        and Has(account, "I brought it to Deputy Willem at Northshire Abbey."),
        "the pickup and delivery keep both established places with one item reference: " .. account)
    Check(not Has(account, "Garrick Padfoot’s head") and not Has(account, "I killed"),
        "the joined hand-in does not repeat the item or invent a kill")
    local page = ns.UI.JourneyPage()
    for _, row in ipairs(page.items) do
        if row.chapterKey == "outing-details" then row.action(); break end
    end
    assert(Diary.OutingCopyItem(page, page.recap.entries[page.open])).action()
    local expanded = mock.popups[#mock.popups].EditBox.text
    Check(Has(expanded, "I handed in “Bounty on Garrick Padfoot” to Deputy Willem at Northshire Abbey."),
        "the named hand-in remains available in expanded Copy: " .. expanded)
end
