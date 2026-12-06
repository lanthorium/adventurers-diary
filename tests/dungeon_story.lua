local T = ...
local mock, Check, Eq = T.mock, T.Check, T.Eq
local ns = T.Boot()
local Diary, Text = ns.UI.YourDiary, ns.UI.JourneyText
local day = ns.DayStart(ns.PublishedBook.StartedAt()) + T.DAY
local start = day + 10 * 3600
local owner = ns.ownGUID
local journey = ns.Journey.Begin(owner, start, 26, 1436)
local sitting = { from = start, to = start + 2100, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
local place = { mapID = 1436 }
local visit = ns.Instances.New({ me = owner, instanceID = 36, instanceType = "party", name = "Salt Grotto",
    startedAt = start + 40, endedAt = start + 1600, bossTotal = 3,
    bossesKilled = { "First Warden", "Old Shade", "Ash Keeper" },
    members = { { guid = owner, joined = start + 40, first = "Wren" },
        { guid = T.F.FRIEND.guid, joined = start + 40, first = "Asha", surname = "Vale" } },
    spans = { { from = start + 40, to = start + 600, ghost = true }, { from = start + 660, to = start + 1600 } },
    pulls = { { id = 171, name = "First Warden", start = start + 70, stop = start + 170, killed = true },
        { id = 172, name = "Old Shade", start = start + 350, stop = start + 440, killed = true },
        { id = 173, name = "Ash Keeper", start = start + 1200, stop = start + 1560, killed = true } },
    loot = {
        { guid = owner, item = "|Hitem:5187|h[Warden's Hammer]|h", itemID = 5187, time = start + 174 },
        { guid = T.F.FRIEND.guid, item = "|Hitem:5194|h[Weathered Axe]|h", itemID = 5194, time = start + 444 },
    },
    deathLog = { { guid = owner, time = start + 570, deathID = 1,
        killer = { source = "recap", name = "Goblin Guard", npcID = 84 } } } })
journey.segments = { { kind = "dungeon", from = visit.startedAt, to = visit.endedAt,
    seconds = visit.endedAt - visit.startedAt, instanceID = visit.instanceID, visitID = visit.id,
    mapID = 1436, name = visit.name, levelFrom = 26, levelTo = 26 } }
journey.sittings = ns.Sittings.Lines({ sitting })
local gear = ns.Journey.Append(journey,"upgrades",
    { t = start + 195, link = "|Hitem:4496|h[Small Brown Pouch]|h", slot = 20 },place)
ns.Journey.Append(journey,"deaths",
    { t = start + 570, deathID = 1, name = "Goblin Guard", npcID = 84 },place)
mock.now = sitting.to + ns.Sittings.GAP + 121
ns.Journey.Touch()

local scope = { kind = "day", me = owner, from = start, to = sitting.to }
local story = assert(Text.DungeonStory(visit, scope, journey))
local plain = Diary.PlainOutingText(story.text)
Check(plain:find("I went into Salt Grotto. I was in a group with Asha Vale.", 1, true),
    "an opening roster names the group without placing a companion at the doorway")
Check(plain:find("After Old Shade went down, a Goblin Guard killed me.", 1, true),
    "the recorded death follows the earlier boss")
Check(plain:find("\n\nAfter I made it back inside, Ash Keeper fell.", 1, true), "re-entry opens the second paragraph")
Check(not plain:find("last boss", 1, true) and not plain:find("victories", 1, true),
    "the recorded outcome closes the run without a tally or a complete-roster claim")
Check(story.text:find("|Hsditem:item:4496|h", 1, true)
    and story.text:find(("|Hsdrunenemy:%d:death:1|h"):format(visit.id), 1, true),
    "item and recap links follow the evidence")
Check(story.records[1] == visit and story.records[2] == gear, "the story retains visit and equipment dependencies")
local recovery, victory
for _, claim in ipairs(story.claims or {}) do
    if claim.predicate == "encounter.ghost-return" then recovery = claim end
    if claim.predicate == "encounter.outcome" and claim.arguments.encounter == 173 then victory = claim end
end
Check(recovery and victory and recovery.unit == victory.unit and recovery.at < victory.at,
    "the resumed sentence has separate, adjacent support for the return and the later encounter")

-- A replay supplies its own journey. Candidate collection must keep that
-- input even when the same owner has a different stored journey.
local replayGear = { t = gear.t, link = "|Hitem:4498|h[Brown Leather Satchel]|h", slot = gear.slot }
local replayStory
scope.runs = { visit }
ns.StoryChapters.AddCandidates(scope, { upgrades = { replayGear } }, function(kind, candidate)
    if kind == "dungeon-story" then replayStory = candidate end
end)
Check(replayStory and replayStory.text:find("|Hsditem:item:4498|h", 1, true),
    "the selected run uses the equipment evidence supplied by the replay")
Check(replayStory and not replayStory.text:find("|Hsditem:item:4496|h", 1, true),
    "the selected run does not borrow evidence from the stored journey")

local prior = StaticPopup_Show
StaticPopup_Show = function(...)
    local dialog = prior(...)
    dialog.EditBox = {
        SetMultiLine = function() end,
        SetText = function(self, text) self.text = text end,
        SetFocus = function() end,
        HighlightText = function() end,
    }
    return dialog
end
ns.UI.ShowJournal(nil,"journey")
Check(Diary.OpenOutingAt(start + 40), "open the retained dungeon outing")
local page = ns.UI.JourneyPage()
local copy = assert(Diary.OutingCopyItem(page,page.recap.entries[page.open]))
copy.action()
local words = mock.popups[#mock.popups].EditBox.text
Check(words:find(plain, 1, true), "native Copy receives the complete coherent story")
Check(not words:find("|H", 1, true), "native Copy strips the item and enemy markup")
Eq(select(2, words:gsub("Goblin Guard", "")), 1, "the same death is not told twice")
Check(words:find("\n\nAfter I made it back inside, Ash Keeper fell.", 1, true),
    "the recorded return leads directly into the next named victory: " .. words)
Diary.BookText.Settle(mock.now)
local firstOuting = page.recap.entries[page.open].outings[page.piece]
local firstEdition = assert(ns.PublishedBook.Get(owner, ns.JourneyDays.OutingRef(firstOuting)))
local sealedReturn, sealedVictory
for _, part in ipairs(firstEdition.parts) do
    for _, block in ipairs(part.blocks) do
        for _, claim in ipairs(block.claims or {}) do
            if claim.predicate == "encounter.ghost-return" then sealedReturn = claim end
            if claim.predicate == "encounter.outcome" and claim.arguments.encounter == 173 then sealedVictory = claim end
        end
    end
end
Check(sealedReturn and sealedVictory and sealedReturn.first == sealedVictory.first and sealedReturn.last == sealedVictory.last,
    "the published visit binds both claims to the same sentence")

T.Section("run receipts stay in attributed, chronologically ordered Details")
local ownLoot, companionLoot = "I received Warden's Hammer.", "Asha Vale received Weathered Axe."
Check(not words:find(ownLoot, 1, true) and not words:find(companionLoot, 1, true),
    "ordinary receipts stay outside the main dungeon account")
local function ToggleRunDetails()
    for _, row in ipairs(page.items) do
        if row.chapterKey == "outing-details" then row.action(); return end
    end
    error("missing outing Details toggle")
end
ToggleRunDetails()
assert(Diary.OutingCopyItem(page, page.recap.entries[page.open])).action()
local receiptCopy = mock.popups[#mock.popups].EditBox.text
local ownAt, companionAt = receiptCopy:find(ownLoot, 1, true), receiptCopy:find(companionLoot, 1, true)
Check(ownAt and companionAt and ownAt < companionAt, "Copy gives both recorded recipients in order: " .. receiptCopy)
local boundReceipts = 0
for _, row in ipairs(page.items) do
    for _, claim in ipairs(row.detailEvidence and row.detailEvidence.claims or {}) do
        if claim.predicate == "instance.loot-received" then boundReceipts = boundReceipts + 1 end
    end
end
Eq(boundReceipts, 1, "the owner receipt binds without archiving a companion's identity")
local receiptScope = { me = owner, from = start, to = visit.endedAt }
local receiptChoices = ns.UI.JourneyText.RunLootDetails(visit, receiptScope)
local remainingVisit = T.F.Like(visit, { loot = { visit.loot[2] } })
local remainingChoice = ns.UI.JourneyText.RunLootDetails(remainingVisit, receiptScope)[1]
Check(remainingChoice and remainingChoice.id == receiptChoices[2].id,
    "removing another player's receipt cannot redirect a saved story choice")
Eq(remainingChoice.title, "Weathered Axe", "the passage editor labels the receipt by item")
local attemptReceipt
ns.StoryChapters.AddCandidates({ kind = "day", me = owner, from = start, to = visit.endedAt,
    attempts = { remainingVisit } }, journey, function(kind, option)
    if kind == "run-loot" then attemptReceipt = option end
end)
Check(attemptReceipt and attemptReceipt.id == remainingChoice.id,
    "a retained receipt remains eligible even when the visit has no confirmed run outcome")
ToggleRunDetails()

local other = T.F.FRIEND.guid
local otherJourney = ns.Journey.Begin(other, start, 26, 1436)
ns.Journey.Append(otherJourney, "upgrades", replayGear, place)
local otherRun = {}
for key, value in pairs(visit) do otherRun[key] = value end
otherRun.id, otherRun.me = ns.NewJourneyID(), other
local otherScope = ns.JourneyRecap.Gather(otherJourney, start, sitting.to,
    { me = other, sessions = {}, notes = {}, visits = {} }, nil, true)
otherScope.kind, otherScope.runs = "day", { otherRun }
local otherWords = table.concat(Text.OutingStory(otherScope, mock.now).lines, " ")
Check(otherWords:find("|Hsditem:item:4498|h", 1, true) and not otherWords:find("|Hsditem:item:4496|h", 1, true),
    "a reading without a precomputed plan uses its owner's journey")

scope.to = visit.endedAt
Eq(Text.DungeonStory(visit,scope,journey),nil,"a clipped reading cannot use a later exit")
scope.to = sitting.to
local returnSpan = visit.spans[2]
visit.spans[2] = { from = returnSpan.from, to = start + 900 }
visit.spans[3] = { from = start + 1100, to = returnSpan.to }
local separated = Diary.PlainOutingText(Text.DungeonStory(visit, scope, journey).text)
Check(separated:find("I made it back inside. Ash Keeper fell before the run ended.", 1, true),
    "a subsequent gap prevents the return from carrying into the later fight")
visit.spans[2], visit.spans[3] = returnSpan, nil
visit.spans[1].ghost = nil
Check(not Text.DungeonStory(visit,scope,journey).text:find("back inside",1,true),
    "an unmarked exit does not become a ghost return")
visit.pulls[2].outcome = "unknown"
Eq(Text.DungeonStory(visit,scope,journey),nil,"an uncertain pull cannot supply a success story")
visit.pulls[2].outcome = nil

T.Section("a recorded raid keeps its visit type and the sequence of victories")
local raidAt = start + T.DAY
local raid = ns.Instances.New({ me = owner, instanceID = 409, instanceType = "raid", name = "The Ember Vault",
    startedAt = raidAt, endedAt = raidAt + 500, bossTotal = 3,
    bossesKilled = { "Ember Guard", "Marrow Keeper", "Vault Warden" },
    spans = { { from = raidAt, to = raidAt + 500 } },
    pulls = { { id = 181, name = "Ember Guard", start = raidAt + 30, stop = raidAt + 100, killed = true },
        { id = 182, name = "Marrow Keeper", start = raidAt + 150, stop = raidAt + 230, killed = true },
        { id = 183, name = "Vault Warden", start = raidAt + 290, stop = raidAt + 370, killed = true } } })
journey.segments[#journey.segments + 1] = { kind = "dungeon", from = raidAt, to = raid.endedAt,
    seconds = raid.endedAt - raidAt, instanceID = raid.instanceID, visitID = raid.id,
    mapID = place.mapID, name = raid.name, levelFrom = 26, levelTo = 26 }
local raidSitting = { from = raidAt, to = raid.endedAt }
journey.sittings = ns.Sittings.Lines({ sitting, raidSitting })
mock.now = raid.endedAt + 1
ns.Journey.Touch()
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(raidAt), "open the retained raid outing")
assert(Diary.OutingCopyItem(page, page.recap.entries[page.open])).action()
local raidCopy = mock.popups[#mock.popups].EditBox.text
Check(raidCopy:find("I entered the raid at The Ember Vault.", 1, true)
    and raidCopy:find("Ember Guard, Marrow Keeper and Vault Warden fell before the run ended.", 1, true),
    "Copy retains the recorded visit type and the sequence without inferring a full clear")
raid.bossesKilled = {}
local raidScope = { kind = "day", me = owner, from = raidAt, to = raid.endedAt + 1 }
Eq(Text.DungeonStory(raid, raidScope, journey), nil, "missing outcomes cannot turn a short raid visit into a complete run")

T.Section("a linked death and confirmed retry share a sealed Copy paragraph")
local retryAt = start + 7 * T.DAY
local deathAt = retryAt + 115
local victoryAt = retryAt + 220
local endAt = retryAt + 300
local where = { mapID = 1436, instanceID = 36, name = "The Deadmines", subZone = "The Deadmines" }
local loss = { id = 2741, name = "Rhahk'Zor", start = retryAt + 80, stop = retryAt + 120, outcome = "failure" }
local win = { id = 2741, name = loss.name, start = retryAt + 180, stop = victoryAt, outcome = "success",
    startObserved = true, confirmation = "ENCOUNTER_END", confirmedAt = victoryAt }
local retry = ns.Instances.New({ me = owner, instanceID = 36, instanceType = "party", name = where.name,
    startedAt = retryAt, endedAt = endAt, spans = { { from = retryAt, to = endAt } },
    pulls = { loss, win }, bossesKilled = { loss.name } })
local fatalFight = ns.Journey.Append(journey, "combatEncounters", { t = loss.start, started = loss.start,
    ended = deathAt, result = "died", subZone = where.subZone }, where)
ns.SetSetting("keepRoute", true)
local death = assert(ns.Deaths.RecordOwn(deathAt, where, "instance", retry, nil, fatalFight.diaryRecordID))
local routeDeath = assert(ns.Deaths.Died(deathAt, where, death))
local runDeath = { guid = owner, time = deathAt, deathID = death.id }
retry.deathLog = { runDeath }
journey.segments[#journey.segments + 1] = { kind = "dungeon", from = retryAt, to = endAt,
    seconds = endAt - retryAt, instanceID = retry.instanceID, visitID = retry.id,
    mapID = where.mapID, name = retry.name, levelFrom = 26, levelTo = 26 }
journey.sittings = ns.Sittings.Lines({ sitting, raidSitting, { from = retryAt, to = endAt } })
mock.now = endAt + 1

local function RetryCopy(expanded, at)
    ns.Journey.Touch()
    ns.UI.RefreshJourneyPage(false)
    assert(Diary.OpenOutingAt(at or retryAt))
    if expanded then
        for _, row in ipairs(page.items) do
            if row.chapterKey == "outing-details" then row.action(); break end
        end
    end
    assert(Diary.OutingCopyItem(page, page.recap.entries[page.open])).action()
    return mock.popups[#mock.popups].EditBox.text
end

local together = "I died during a failed attempt against Rhahk'Zor. A later attempt ended in victory."
local apart = "An earlier attempt against Rhahk'Zor failed. This time the encounter ended in victory."
local copyWithoutLink = RetryCopy()
Check(copyWithoutLink:find("I died at The Deadmines.", 1, true) and copyWithoutLink:find(apart, 1, true),
    "a death at the right time is not enough to join the stories: " .. copyWithoutLink)
runDeath.pull = 1
win.confirmation = nil
Check(RetryCopy():find(apart, 1, true), "legacy success without a confirming signal keeps the old account")
win.confirmation = "ENCOUNTER_END"
loss.groupDown = true
local wipe = "I died in The Deadmines during the fight with Rhahk'Zor. None of us was left standing."
local recovered = wipe .. " I got back on my feet, and this time Rhahk'Zor fell."
local groupRecovered = wipe .. " We got back on our feet, and this time Rhahk'Zor fell."
local noRecovery = wipe .. " Rhahk'Zor fell on the retry."
local combinedWipe = RetryCopy()
Eq(combinedWipe:sub(-#noRecovery), noRecovery,
    "the wipe accounts for the exact linked death and joins the later victory")
Check(not combinedWipe:find("I died at The Deadmines.", 1, true), "the linked death is told once")
death.aliveAt = win.start - 10
Check(RetryCopy():find(recovered, 1, true), "recorded recovery before the new pull connects the wipe to the retry")
win.groupRecovery = { wipeIndex = 1, wipeStart = loss.start, wipeEnd = loss.stop + 1 }
Check(RetryCopy():find(recovered, 1, true), "a recovery linked to another wipe leaves the personal account")
win.groupRecovery.wipeEnd = loss.stop
death.aliveAt = nil
Check(RetryCopy():find(groupRecovered, 1, true), "the saved group observation includes the narrator's recovery")
win.groupRecovery, death.aliveAt = nil, win.start - 10
local noteAtRecovery = { ref = "fixture:between-attempts", at = death.aliveAt, mapID = where.mapID }
local noteText = "I checked my bags before we tried again."
Check(ns.JournalMemories.SetEncounterNote(owner, noteAtRecovery, noteText), "record a note within the retry interval")
local notedWipe = RetryCopy()
local noteAt = notedWipe:find(noteText, 1, true)
local resultAt = notedWipe:find("The encounter ended in victory on a later attempt.", 1, true)
Check(noteAt and resultAt and noteAt < resultAt, "the note stays before the later outcome: " .. notedWipe)
Check(ns.JournalMemories.SetEncounterNote(owner, noteAtRecovery, ""), "remove the fixture note")
death.aliveAt = win.start + 1
Check(not RetryCopy():find("back on my feet", 1, true), "a recovery during the retry cannot establish a recovery beforehand")
death.aliveAt, runDeath.pull = nil, nil
local unlinkedWipe = RetryCopy()
Check(unlinkedWipe:find("I died at The Deadmines.", 1, true)
    and not unlinkedWipe:find(wipe, 1, true), "the separate death stays visible when its recorded pull is missing")
runDeath.pull = 1
loss.groupDown = nil
win.confirmation, win.confirmedAt = "BOSS_KILL", victoryAt + 2
Check(RetryCopy():find(together, 1, true), "a second signal can confirm an already stopped pull")
win.confirmation, win.confirmedAt = "ENCOUNTER_END", victoryAt
Check(RetryCopy():find(together, 1, true), "the live Copy joins the exact death and retry")

local returned = "I died during a failed attempt against Rhahk'Zor. I made it back inside. A later attempt ended in victory."
retry.spans = { { from = retryAt, to = retryAt + 125, ghost = true }, { from = retryAt + 155, to = endAt } }
Check(RetryCopy():find(returned, 1, true), "the linked death, return and victory form one scene")
retry.spans[1].ghost = nil
Check(RetryCopy():find(together, 1, true), "an ordinary exit does not establish a ghost return")
retry.spans[1].ghost = true
retry.spans[2].from = win.start + 1
Check(RetryCopy():find(together, 1, true), "re-entry after the later pull starts cannot connect to that retry")
retry.spans[2].from = retryAt + 155

loss.groupDown, death.aliveAt = true, win.start - 10
win.groupRecovery = { wipeIndex = 1, wipeStart = loss.start, wipeEnd = loss.stop }
retry.pulls[3] = { id = 2742, name = "Sneed", start = victoryAt + 10, stop = victoryAt + 40, outcome = "success",
    startObserved = true, confirmation = "ENCOUNTER_END", confirmedAt = victoryAt + 40 }
local laterVictory = "The encounter with Sneed ended in victory."
local continuation = "I went on to face Sneed, who fell too."
local wipeReturned = wipe .. " I made it back inside, and this time Rhahk'Zor fell."
local sneedTurn = { ref = ("run-turn:%s:2742:%s"):format(retry.id, retry.pulls[3].stop),
    at = retry.pulls[3].stop, mapID = where.mapID }
local sneedNote = "We stopped to mend our gear."
Check(ns.JournalMemories.SetEncounterNote(owner, sneedTurn, sneedNote), "attach a note to a later victory")
Check(RetryCopy():find(laterVictory, 1, true), "a noted victory keeps its place in the main diary")
Check(ns.JournalMemories.SetEncounterNote(owner, sneedTurn, ""), "clear the fixture's later note")
local spans = retry.spans
retry.spans = { spans[1], { from = spans[2].from, to = victoryAt + 1 }, { from = victoryAt + 8, to = endAt } }
Check(not RetryCopy():find(continuation, 1, true), "a gap between the fights prevents joining them")
retry.spans = spans
local hammer = { guid = owner, itemID = 5187, item = "|Hitem:5187|h[Rhahk'Zor's Hammer]|h", time = victoryAt + 4 }
local lateHammer = { guid = owner, itemID = hammer.itemID, item = hammer.item, time = victoryAt + 45 }
local withHammer = "I got Rhahk'Zor's Hammer before going on to face Sneed, who fell too."
retry.loot = { hammer, lateHammer }
mock.now = endAt + ns.Sittings.GAP + 121
ns.Journey.Touch()
Diary.BookText.Settle(mock.now)
local sealed = RetryCopy()
local fullComeback = groupRecovered .. " " .. withHammer
Eq(sealed:sub(-#fullComeback), fullComeback, "published main Copy follows the confirmed group recovery into the next fight")
local entry = page.recap.entries[page.open].outings[page.piece]
local edition = assert(ns.PublishedBook.Get(owner, ns.JourneyDays.OutingRef(entry)))
local block = edition.parts[1].blocks[1]
Check(block.support["v:" .. retry.id] and block.support[Diary.BookText.Source(fatalFight.diaryRecordID)],
    "the sealed wording depends on both the visit and the fatal fight")
Check(block.support[Diary.BookText.Source(routeDeath.diaryRecordID)],
    "the associated death edit can invalidate the sealed combined paragraph")
Check(not RetryCopy(true):find(laterVictory, 1, true), "expanded Copy does not repeat the victory in the comeback")
local timedDeath
for _, row in ipairs(page.items) do
    if row.readKey == "encounter-detail:death:" .. death.id then timedDeath = row.text; break end
end
Check(timedDeath and timedDeath:find(ns.UI.Format.Clock(deathAt), 1, true),
    "the timed death remains available in Details")

retry.loot = { lateHammer }
local withoutHammer = RetryCopy()
Check(withoutHammer:find(groupRecovered .. " " .. continuation, 1, true) and not withoutHammer:find(withHammer, 1, true),
    "repair keeps the next victory and does not use a receipt recorded after it: " .. withoutHammer)

win.groupRecovery = nil
local correctedGroup = RetryCopy()
Check(correctedGroup:find(wipeReturned, 1, true) and not correctedGroup:find(groupRecovered, 1, true),
    "removing the group observation repairs the sealed paragraph using the recorded personal return: " .. correctedGroup)

retry.spans[1].ghost = nil
local corrected = RetryCopy()
Check(corrected:find(recovered, 1, true) and not corrected:find("back inside", 1, true),
    "correcting the visit's span keeps the established recovery: " .. corrected)

local sneed = retry.pulls[3]
sneed.outcome = "unknown"
local withoutEnding = RetryCopy()
Check(withoutEnding:find(recovered, 1, true) and not withoutEnding:find("Sneed", 1, true),
    "correcting the later result preserves the comeback: " .. withoutEnding)

runDeath.pull = nil
local repaired = RetryCopy()
Check(repaired:find("The encounter ended in victory on a later attempt.", 1, true) and not repaired:find(recovered, 1, true),
    "correcting the link repairs the sealed passage and keeps the independent retry")

T.Section("clean victories belong to the passage in which they resolved")
local split = raidAt + 240 -- the second encounter was confirmed after this boundary
local ctx = ns.JourneyRecap.Context(owner, mock.now)
local earlyScope = ns.JourneyRecap.Gather(journey, raidAt, split, ctx, nil, true)
local laterScope = ns.JourneyRecap.Gather(journey, split, raid.endedAt + 1, ctx, nil, true)
earlyScope.kind, earlyScope.runs = "day", { raid }
laterScope.kind, laterScope.runs, laterScope.specialistSource = "day", {}, earlyScope
raid.pulls[2].confirmedAt, raid.pulls[2].confirmation = split + 1, "BOSS_KILL"
raid.pulls[3].outcome = "unknown"
local function CleanStory(slice)
    local index = ns.Journey.FightIndex()
    local plan = Text.PlanOuting(slice, journey, { slice }, nil, mock.now, index)
    local reading = Text.OutingStory(slice, mock.now, index, plan)
    return Diary.PlainOutingText(table.concat(reading.lines, "\n")), Diary.PlainOutingText(table.concat(reading.details, "\n"))
end
local early, late = CleanStory(earlyScope), CleanStory(laterScope)
Check(early:find("I entered the raid at The Ember Vault. Ember Guard fell.", 1, true)
    and not early:find("Marrow Keeper", 1, true), "the first slice ends with what it knew")
Check(late:find("Marrow Keeper fell", 1, true) and not late:find("Ember Guard", 1, true)
    and not late:find("Vault Warden", 1, true) and not late:find("I entered", 1, true),
    "a result can land in the later slice without repeating entry or inferring the unknown result: " .. late)

T.Section("the first substantive dungeon visit gets the fuller account")
local cavernAt = retryAt + T.DAY
local function Caverns(at, me, substantive)
    local finish = at + (substantive and 200 or 10)
    local boss = "Lady Anacondra"
    return ns.Instances.New({ me = me, instanceID = 43, instanceType = "party", name = "Wailing Caverns",
        startedAt = at, endedAt = finish, spans = { { from = at, to = finish } },
        members = { { joined = at, guid = T.F.FRIEND.guid, first = "Mira" } },
        bossesKilled = substantive and { boss } or {},
        pulls = substantive and { { id = 585, name = boss, start = at + 50, stop = at + 85,
            outcome = "success", startObserved = true, confirmation = "ENCOUNTER_END", confirmedAt = at + 85 } } or {} })
end
Caverns(cavernAt - 600, T.F.STRANGER.guid, true)
Caverns(cavernAt - 300, owner, false)
local firstCaverns = Caverns(cavernAt, owner, true)
local againCaverns = Caverns(cavernAt + T.DAY, owner, true)
local function CavernsReading(run)
    local at, finish = run.startedAt, run.endedAt
    local date = ns.JourneyRecap.Gather(journey, at, finish + 1, ns.JourneyRecap.Context(owner), nil, true)
    date.kind, date.runs = "day", { run }
    return CleanStory(date)
end
mock.now = againCaverns.endedAt + 1
local firstReading = CavernsReading(firstCaverns)
local returnReading, returnDetails = CavernsReading(againCaverns)
Check(firstReading:find("I was in a group with Mira. Lady Anacondra fell.", 1, true),
    "another character and a doorway do not displace the first substantive account: " .. firstReading)
Check(returnReading:find("I ran Wailing Caverns again.", 1, true) and not returnReading:find("Lady Anacondra", 1, true),
    "an actual earlier attempt makes the later visit a short return even if the earlier one never cleared: " .. returnReading)
Check(returnDetails:find("Lady Anacondra fell.", 1, true), "the repeat encounter remains available in Details")

againCaverns.members[1].sharedEncounterAt = againCaverns.pulls[1].stop
Check(CavernsReading(againCaverns):find("I ran Wailing Caverns again.", 1, true),
    "a companion recorded only on the current fight does not establish a shared return")
firstCaverns.members[1].sharedEncounterAt = firstCaverns.pulls[1].stop
Check(CavernsReading(againCaverns):find("We ran Wailing Caverns again.", 1, true),
    "the recorded shared encounters support a shared return")
againCaverns.members[2] = { guid = T.F.PUG.guid, joined = againCaverns.startedAt, sharedEncounterAt = againCaverns.pulls[1].stop }
Check(CavernsReading(againCaverns):find("I ran Wailing Caverns again.", 1, true),
    "a changed party keeps the narrator's own return")
againCaverns.members[2] = nil

local notedCaverns = { ref = "fixture:return-caverns", at = againCaverns.pulls[1].stop }
Check(ns.JournalMemories.SetEncounterNote(owner, notedCaverns, "I remembered this fight."), "save an encounter note")
local notedReturn = CavernsReading(againCaverns)
Check(notedReturn:find("Lady Anacondra fell.", 1, true) and not notedReturn:find("ran Wailing Caverns again", 1, true),
    "a noted encounter can still carry the return's fuller story")

T.Section("a sealed raid comeback follows corrections to its exact attempt")
do
    local at = cavernAt + 2 * T.DAY
    local finish = at + 300
    local location = { mapID = 233, instanceID = 309, name = "Zul'Gurub", subZone = "Zul'Gurub" }
    local failed = { id = 785, name = "High Priestess Jeklik", start = at + 40, stop = at + 80,
        outcome = "failure", groupDown = true }
    local victory = { id = 785, name = failed.name, start = at + 120, stop = at + 170, outcome = "success",
        startObserved = true, confirmation = "ENCOUNTER_END", confirmedAt = at + 170,
        groupRecovery = { wipeIndex = 1, wipeStart = failed.start, wipeEnd = failed.stop } }
    local following = { id = 784, name = "High Priest Venoxis", start = at + 190, stop = at + 230,
        outcome = "success", startObserved = true, confirmation = "ENCOUNTER_END", confirmedAt = at + 230 }
    local run = ns.Instances.New({ me = owner, instanceID = 309, instanceType = "raid", name = location.name,
        startedAt = at, endedAt = finish, spans = { { from = at, to = finish } },
        pulls = { failed, victory, following }, bossesKilled = { failed.name, following.name },
        loot = { { guid = owner, itemID = 19918, item = "|Hitem:19918|h[Jeklik's Crusher]|h", time = at + 180 } } })
    local fight = ns.Journey.Append(journey, "combatEncounters", { t = failed.start, started = failed.start,
        ended = failed.stop, result = "died", subZone = location.subZone }, location)
    local fatality = assert(ns.Deaths.RecordOwn(failed.stop, location, "instance", run, nil, fight.diaryRecordID))
    ns.Deaths.Died(fatality.t, location, fatality)
    fatality.aliveAt = at + 100
    run.deathLog = { { guid = owner, time = fatality.t, deathID = fatality.id, pull = 1 } }
    journey.segments[#journey.segments + 1] = { kind = "dungeon", from = at, to = finish, seconds = finish - at,
        instanceID = run.instanceID, visitID = run.id, mapID = location.mapID, name = run.name, levelFrom = 60, levelTo = 60 }
    journey.sittings = ns.Sittings.Lines({ { from = at, to = finish } })
    mock.now = finish + ns.Sittings.GAP + 121
    ns.Journey.Touch()
    Diary.BookText.Settle(mock.now)

    local reading = RetryCopy(false, at)
    Check(reading:find("We got back on our feet, and this time High Priestess Jeklik fell. "
        .. "I received Jeklik's Crusher before High Priest Venoxis fell.", 1, true), reading)
    local outing = page.recap.entries[page.open].outings[page.piece]
    local published = assert(ns.PublishedBook.Get(owner, ns.JourneyDays.OutingRef(outing)))
    local predicates = {}
    for _, part in ipairs(published.parts) do
        for _, block in ipairs(part.blocks) do
            for _, claim in ipairs(block.claims or {}) do predicates[claim.predicate] = true end
        end
    end
    Check(predicates["encounter.death-linked"] and predicates["encounter.group-recovered"]
        and predicates["instance.loot-received"], "the sealed raid paragraph binds its death, group recovery and loot")

    victory.groupRecovery.wipeEnd = failed.stop + 1
    local repaired = RetryCopy(false, at)
    Check(repaired:find("I got back on my feet, and this time High Priestess Jeklik fell.", 1, true)
        and not repaired:find("We got back", 1, true), "another wipe cannot support group recovery: " .. repaired)
    run.deathLog[1].pull = 2
    local separate = RetryCopy(true, at)
    Check(separate:find("The encounter ended in victory on a later attempt.", 1, true)
        and separate:find("I died in Zul'Gurub.", 1, true) and not separate:find("I died in Zul'Gurub during", 1, true),
        "repair keeps the distinct retry and death evidence when their attempt link is removed: " .. separate)
end
