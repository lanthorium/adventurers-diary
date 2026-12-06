local T = ...
local Check, Eq, mock = T.Check, T.Eq, T.mock
local ns = T.Boot()
local Diary, Book = ns.UI.YourDiary, ns.PublishedBook
local owner = ns.ownGUID
local day = ns.DayStart(Book.StartedAt()) + T.DAY
local start = day + 10 * 3600
local other = start + T.DAY
local spot = { mapID = 1436, zone = "Westfall", subZone = "Sentinel Hill", x = 0.54, y = 0.51 }
local journey = ns.Journey.Begin(owner, start, 12, spot.mapID)
local sitting = { from = start, to = start + 600, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
local later = { from = other, to = other + 600, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
local key = ("e:%.0f"):format(sitting.entryID)
local laterKey = ("e:%.0f"):format(later.entryID)
local function Stop(at)
    return { kind = "stop", from = at, to = at + 600, seconds = 600, mapID = spot.mapID,
        subZone = spot.subZone, x = spot.x, y = spot.y, r = 20, levelFrom = 12, levelTo = 12 }
end
local first, second = Stop(start), Stop(start + 300)
first.diaryRecordID = ns.NewJourneyID()
first.to, first.seconds = start + 300, 300
second.to, second.seconds, second.mapID, second.subZone = start + 600, 300, 1412, "Red Rocks"
journey.segments, journey.sittings = { first, second }, ns.Sittings.Lines({ sitting })
local firstOpponent, opponent = T.F.STRANGER.guid, T.F.FRIEND.guid
ns.Characters.Observe(firstOpponent, { first = "Alder", surname = "Moss" })
ns.Characters.Observe(opponent, { first = "Mira", surname = "Reed" })
ns.Diary.Add(firstOpponent, { quiet = true })
ns.Diary.Add(opponent, { quiet = true })
local earlier = ns.Journey.Append(journey, "duels", { t = start + 45, ended = start + 65,
    guid = firstOpponent, lost = 1, last = "lost", subZone = spot.subZone }, spot)
ns.Journey.Append(journey, "duels", { t = start + 221, ended = start + 246,
    guid = firstOpponent, won = 1, last = "won", subZone = spot.subZone }, spot)
local link = "|Hitem:4496|h[Small Brown Pouch]|h"
local item = ns.Workmanship.Add(journey, { t = start + 398, kind = "craft", itemID = 4496,
    name = "Small Brown Pouch", quantity = 1, itemGUID = "Item-1-0-97", link = link }, spot)
local trade = ns.Interactions.Add(opponent, "trade", { time = start + 470, where = spot,
    context = { tradeId = 97, given = { { name = item.name, link = link, count = 1, slot = 1,
        itemGUID = item.itemGUID } } } })
ns.Workmanship.Transfer(journey, item.itemGUID, opponent, trade, 1)
ns.Journey.Touch()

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

local function Open(at)
    ns.UI.ShowJournal(nil, "journey")
    ns.UI.RefreshJourneyPage(false)
    Check(Diary.OpenOutingAt(at), "open the retained dated chapter")
    local page = ns.UI.JourneyPage()
    return page, page.recap.entries[page.open]
end

local function Copy(at)
    local page, entry = Open(at)
    local action = assert(Diary.OutingCopyItem(page, entry), "the dated chapter supports Copy")
    action.action()
    return assert(mock.popups[#mock.popups].EditBox.text, "Copy fills the real edit box"), page, entry
end

local function Has(text, words)
    return text:find(words, 1, true) ~= nil
end

T.Section("first seal uses retained facts with the book closed")
mock.now = sitting.to
ns.Fire("SD_WORLD_SETTLED")
mock.RunTimers()
Check(Book.Draft(owner, key), "normal work prepares the open draft before logout")
local beforeLogout = Book.Draft(owner, key)
mock.fire("PLAYER_LOGOUT")
Eq(Book.Draft(owner, key), beforeLogout, "logging out keeps the prepared draft without rendering it again")
Check(AdventurersDiaryCharDB.data.publishedBook.owners[owner].draft, "the open draft travels through SavedVariables")
Eq(Book.Get(owner, key), nil, "logout only saves the draft")
mock.now = sitting.to + ns.Sittings.GAP + 119
Diary.BookText.Settle(mock.now)
Eq(Book.Get(owner, key), nil, "a sitting remains a draft during the settlement allowance")
mock.now = mock.now + 1
Diary.BookText.Settle(mock.now)
local sealed = Book.Get(owner, key)
Check(sealed and #sealed.parts > 0, "settlement publishes without opening the diary")
Eq(Book.Draft(owner, key), nil, "sealing replaces the matching draft")
local before, page, entry = Copy(start)
Check(Has(before, "I lost a duel to Alder and won the rematch."), "the actual copy includes settled prose: " .. before)
Check(Has(before, "Mira"), "the unrelated trade is present: " .. before)
local tradeRef = assert(ns.History.RefFor(owner, trade), "the retained receipt has an exact source")
local receiptSupport, printedDuelResults, tradeLineClaim = nil, {}, nil
for _, part in ipairs(sealed.parts) do
    for _, block in ipairs(part.blocks) do
        if Has(block.text, "Mira") then receiptSupport = block.support[tradeRef] or receiptSupport end
        for _, claim in ipairs(block.claims or {}) do
            Check(block.text:sub(claim.first, claim.last) ~= "", "the claim licenses a literal range")
            for _, source in ipairs(claim.sources) do
                local recorded = ns.History.ResolveAt(owner, source.ref, claim.knowledge)
                Check(recorded, "every certified source is available at its declared knowledge time")
                Eq(recorded.knownFrom, source.version, "the certificate names that exact historical version")
            end
            if claim.predicate == "duel.result" then printedDuelResults[claim.arguments.result] = claim.sources[1].ref end
            if claim.predicate == "item.transferred" then tradeLineClaim = claim.sources[2].ref end
        end
    end
end
Check(receiptSupport, "the dated trade passage depends on the same retained receipt as subject history")
Eq(printedDuelResults.lost, ns.History.Ref(earlier), "the duel loss belongs to the earlier occurrence")
Check(printedDuelResults.won and printedDuelResults.won ~= printedDuelResults.lost, "the victory binds to the separate rematch")
Eq(tradeLineClaim, ns.History.TradeLineRef(trade, "given", 1), "transfer wording binds to the exact outgoing trade item")
local heading = sealed.titleClaims[1].arguments.label
Check(before:find(ns.UI.Format.ShortDate(entry.day, true) .. "\n\n" .. heading .. "\n\n", 1, true) == 1,
    "Copy starts with the date and recorded place")
Check(not Has(before, sealed.title), "the old clock heading stays in the edition without interrupting the reading")
Check(sealed.titleClaimsComplete, "the sealed heading still certifies its place and time")
Eq(sealed.titleClaims[1].predicate, "heading.subject", "the title records a specific place claim")
Eq(sealed.titleClaims[1].sources[1].fields[1], "subZone", "the venue comes from its retained stop label")
Eq(sealed.titleClaims[2].predicate, "heading.started-at", "the stored clock is supported independently")
Eq(sealed.titleClaims[2].sources[1].fields[1], "from", "the recorded stop start licenses that clock")
local read = {}
for _, item in ipairs(page.items) do
    if item.publishedHeading or item.readBlock and not item.action then
        read[#read + 1] = Diary.PlainOutingText(item.text)
    end
end
Eq(before:match("^.-\n\n(.*)$"), table.concat(read, "\n\n"), "the sealed dated reading and Copy share every displayed paragraph")

T.Section("an older outing keeps its dated place without repeating its clock")
local headingClaims, claimsComplete = sealed.titleClaims, sealed.titleClaimsComplete
sealed.titleClaims, sealed.titleClaimsComplete = nil, nil
local legacyCopy = Copy(start)
Eq(legacyCopy, before, "the native copy still has the recorded place without the old clock heading")
sealed.titleClaims, sealed.titleClaimsComplete = headingClaims, claimsComplete

T.Section("literal paragraph search uses the exact published block")
local hits = Book.FindPassages(owner, "won the rematch", Diary.PlainOutingText)
Eq(#hits, 1, "search finds literal phrasing absent from fact labels")
Eq(hits[1].scope, key, "the hit keeps the exact published outing identity")
page.dayHistory:Click()
page.archive.tools:Click()
page.memorySearch = { query = "won the rematch", owner = owner, diary = ns.db }
Diary.RefreshMemoryItems()
local hit
for _, row in ipairs(page.items) do
    if row.memoryKey == "published-result:" .. hits[1].id then hit = row end
end
Check(hit and hit.action(), "the actual History search opens a literal manuscript match")
local target
for _, row in ipairs(page.items) do if row.publishedBlock == hits[1].block then target = row end end
Check(target ~= nil, "the result opens the exact displayed paragraph")
Check(Diary.ReturnToOuting(), "Back returns to the search position")

T.Section("stable wording, explicit rewrites and later seals")
local form = "I lost a duel to %s and won the rematch."
ns.L[form] = "%s won our first duel. I won the rematch."
ns.Touch()
Eq(Copy(start), before, "a change in wording does not rewrite a sealed reading")
page, entry = Open(start)
local proposal = assert(Diary.BookRewritePreview(page, entry))
Check(Has(proposal.before, "I lost a duel to Alder") and Has(proposal.after, "Alder won our first duel"),
    "the review compares the two literal wordings")
Eq(Copy(start), before, "reviewing a rewrite does not publish it")
journey.segments[3] = Stop(other)
journey.sittings = ns.Sittings.Lines({ sitting, later })
ns.Campfire.Add(journey, other + 45, spot)
ns.Journey.Touch()
mock.now = later.to + ns.Sittings.GAP + 120
Diary.BookText.Settle(mock.now)
local newer = assert(Book.Get(owner, laterKey), "a later sitting publishes while a rewrite awaits approval")
Check(Diary.BookRewriteAccept(proposal), "independent later play does not invalidate the earlier rewrite")
Check(Has(Copy(start), "Alder won our first duel"), "the accepted rewrite appears in Copy")
Eq(Book.Get(owner, laterKey), newer, "approval preserves the newer seal")
page, entry = Open(start)
Check(Diary.BookRewriteUndo(page, entry), "the last accepted rewrite can be undone")
Eq(Copy(start), before, "undo restores the original words")
Eq(Book.Get(owner, laterKey), newer, "undo preserves the newer seal")

T.Section("a date selection and whole-book review use the same authored Copy")
local secondBefore = Copy(other)
local fireForm = "I rested by a campfire %s.##zone"
local fireBefore = ns.L[fireForm]
ns.L[fireForm] = "I paused by the warm fire %s."
ns.Touch()
page, entry = Open(start)
local range = assert(Diary.BookRewriteBatchPreview(page, entry, day, day))
Eq(#range.scopes, 1, "a one-date selection reviews only its own chapter")
Check(Diary.BookRewriteAccept(range), "accept the date selection")
Check(Has(Copy(start), "Alder won our first duel"), "the selected day's Copy uses the accepted edition")
Eq(Copy(other), secondBefore, "the day outside the selection is unchanged")
page, entry = Open(other)
Check(Diary.BookRewriteBatchUndo(page, entry), "undo the last rewrite from a different date")
Eq(Copy(start), before, "range undo restores the earlier wording")

page, entry = Open(start)
mock.RunTimers()
local whole, completed
Diary.StartBookRewriteBatchPreview(page, entry, nil, nil, function() return true end, function(proposal)
    whole, completed = proposal, true
end)
Eq(whole, nil, "whole-book preview does not run in the invoking frame")
mock.RunTimers()
Eq(whole, nil, "staging yields after the first chapter")
mock.RunTimers()
Eq(whole, nil, "staging yields after the second chapter")
for _ = 1, 40 do
    if completed then break end
    mock.RunTimers()
end
Check(whole, "the complete preview appears after dated and connected readings are staged")
Eq(#whole.scopes, 2, "whole-book review finds both dated changes")
Check(Has(whole.after, "paused by the warm fire"), "whole-book review contains the other chapter's proposed words")
local secondDay = ns.DayStart(other)
Check(ns.JournalMemories.SetOutingNote(owner, secondDay, later.from, "These | marks are mine.", laterKey),
    "add a new note to the last chapter while the review waits")
Check(not Diary.BookRewriteAccept(whole), "editing an authored record invalidates the whole proposed transaction")
Eq(Copy(start), before, "a changed later note cannot partly rewrite the earlier day")
page, entry = Open(start)
whole = assert(Diary.BookRewriteBatchPreview(page, entry))
Check(Has(whole.before, "These | marks are mine.") and Has(whole.after, "These | marks are mine."),
    "both sides of the review show the original note")
Check(Diary.BookRewriteAccept(whole), "accept a fresh preview of the whole book")
Check(Has(Copy(start), "Alder won our first duel"), "whole-book acceptance publishes the first chapter")
local secondAfter = Copy(other)
Check(Has(secondAfter, "I paused by the warm fire"), "the second chapter publishes at the same time")
Check(Has(secondAfter, "These | marks are mine."), "whole-book acceptance preserves the exact note in Copy")
page, entry = Open(other)
Check(Diary.BookRewriteBatchUndo(page, entry), "undo the whole-book change")
Eq(Copy(start), before, "whole-book undo restores the first chapter")
local secondUndo = Copy(other)
Check(not Has(secondUndo, "I paused by the warm fire") and Has(secondUndo, "These | marks are mine."),
    "undo restores the literal second chapter without changing authored words")
ns.L[fireForm] = fireBefore
ns.Touch()

T.Section("narrow correction and authored notes")
page, entry = Open(start)
Check(ns.JournalMemories.SetOutingNote(owner, day, sitting.from, "My words | stay.", key), "attach an authored note")
local stale = assert(Diary.BookRewritePreview(page, entry))
Check(ns.JournalMemories.SetOutingNote(owner, day, sitting.from, "My corrected words | stay.", key), "edit the authored note")
Check(not Diary.BookRewriteAccept(stale), "a changed authored anchor requires a fresh preview")
earlier.last, earlier.lost, earlier.won = "won", nil, 1
ns.Journey.Touch()
local after = Copy(start)
Check(not Has(after, "I lost a duel to Alder"), "correction withdraws the contradicted result")
Check(Has(after, "Mira"), "correction preserves the unrelated named paragraph")
Check(Has(after, "My corrected words | stay."), "the authored words are read verbatim from their owner")
Check(not Has(after, "My words | stay."), "an old authored note is not copied into the manuscript")
local late = ns.Journey.Append(journey, "finales", {
    t = start + 520, title = "Finding the Marker", questID = 989,
}, spot)
Check(ns.JournalMemories.SetEncounterNote(owner, {
    ref = "finale:" .. late.diaryRecordID, at = late.t, mapID = spot.mapID,
}, "I remember the scratch on the marker."), "attach a note to a late fact in the sealed range")
local withLateNote = Copy(start)
Check(Has(withLateNote, "I remember the scratch on the marker."), "a late authored note is readable in the sealed chapter")
Check(not Has(withLateNote, "Finding the Marker"), "the independent late fact does not rewrite the sealed prose")

T.Section("the dated heading is repaired from the same place in the reader and Copy")
local sourceRef = ns.History.Ref(first)
Check(Book.Get(owner, key).titleSupport and Book.Get(owner, key).titleSupport[sourceRef],
    "the exact opening place supports the published heading")
local stableTitleClaims = Book.Get(owner, key).titleClaims
first.r = first.r + 5
ns.Journey.Touch()
Copy(start)
Eq(Book.Get(owner, key).titleClaims, stableTitleClaims, "changing a stop's radius does not rewrite its heading")
local hidden, hide = false, StaticPopup_Hide
StaticPopup_Hide = function(which) if which == "ADVENTURERS_DIARY_COPY_OUTING" then hidden = true end end
first.subZone = "Three Paths"
ns.Journey.Touch()
local fixedHeading = Copy(start)
StaticPopup_Hide = hide
Check(hidden, "repair dismisses the previously opened Copy popup")
Check(Has(fixedHeading, "Three Paths"), "a corrected place reaches the copied heading")
Check(Has(Book.Get(owner, key).title, "Three Paths"), "the stored heading is repaired from the same source")
Check(Has(fixedHeading, "My corrected words | stay."), "changing the heading preserves the exact authored note")

ns.Characters.Forget(opponent)
Check(not Has(Copy(start), "Mira"), "forgetting erases published names in the reader and Copy")
Check(ns.Journey.Delete(owner), "delete the character's road")
Eq(Book.Get(owner, key), nil, "deleting the road removes its published editions")
Eq(Book.Get(owner, laterKey), nil, "deleting the road also erases newer editions")

T.Section("a settled quiet stay can fall back to its corrected place")
do
    local at = other + T.DAY
    local route = ns.Journey.Begin(owner, at, 12, spot.mapID)
    local stay = Stop(at)
    stay.diaryRecordID = ns.NewJourneyID()
    local sitting = { from = at, to = stay.to, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
    route.segments, route.sittings = { stay }, ns.Sittings.Lines({ sitting })
    mock.now = at
    ns.Journey.Touch()
    mock.now = sitting.to + ns.Sittings.GAP + 120
    Diary.BookText.Settle(mock.now)
    Check(Book.Get(owner, ("e:%.0f"):format(sitting.entryID)), "the quiet outing is settled")
    Check(Has(Copy(at), "I stayed a while at Sentinel Hill."), "the sealed quiet stay is readable")

    stay.to, stay.seconds, stay.subZone = at + 120, 120, "Three Paths"
    ns.Journey.Touch()
    local corrected = Copy(at)
    Check(Has(corrected, "I stopped at Three Paths.") and not Has(corrected, "I stayed a while"),
        "the settled sentence keeps the corrected place with its shorter visit")
    Check(ns.Journey.Delete(owner), "remove the isolated test outing")
end

T.Section("a date-range rewrite edits a continuation and preserves the chapter's other date")
local firstDate, laterDate = start + 4 * T.DAY, start + 5 * T.DAY
mock.mapNames[spot.mapID], mock.mapNames[1453] = "Westfall", "Stormwind City"
local dateRoute = ns.Journey.Begin(owner, firstDate, 12, spot.mapID)
dateRoute.sittings = ns.Sittings.Lines({
    { from = firstDate, to = firstDate + 5400, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() },
    { from = laterDate, to = laterDate + 5400, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() },
})
ns.Journey.Append(dateRoute, "questEpisodes", { t = firstDate + 500, questID = 121, cycle = 121,
    state = "progress", title = "Across Two Days" }, spot)
local delivery = { mapID = 1453, x = 0.45, y = 0.45 }
ns.Journey.Append(dateRoute, "questEpisodes", { t = laterDate + 900, questID = 121, cycle = 121,
    state = "turnedIn", title = "Across Two Days" }, delivery)
mock.now = laterDate + 5400 + ns.Sittings.GAP + 120
ns.Journey.Touch()
local index = ns.JourneyDays.Build(dateRoute, ns.JourneyRecap.Context(owner))
local earlierEntry, earlierIndex = ns.JourneyDays.OutingAt(index, firstDate + 500)
local continuedEntry, continuedIndex = ns.JourneyDays.OutingAt(index, laterDate + 900)
local multi = earlierEntry.outings[earlierIndex]
Eq(continuedEntry.outings[continuedIndex], multi, "both dates open the same chapter")
local dateKey = ns.JourneyDays.OutingRef(multi)
local left = ns.JourneyDays.ChapterDate(earlierEntry, multi)
local right = ns.JourneyDays.ChapterDate(continuedEntry, multi)
local function Part(from, to, text)
    return { from = from, to = to, blocks = {
        { at = from, text = text, key = "story", support = {}, people = {}, stories = {} },
    } }
end
local protected = Part(left.from, left.to, "Earlier words stay exactly here.")
local oldContinuation = Part(right.from, right.to, "The original continuation.")
local twoDates = { title = "Two dates", through = right.to, parts = { protected, oldContinuation } }
Check(Book.Write(owner, dateKey, twoDates), "prepare a chapter with a separate literal part for each date")
page, entry = Open(laterDate + 900)
local laterRange = assert(Diary.BookRewriteBatchPreview(page, entry, continuedEntry.day, continuedEntry.day))
Check(Diary.BookRewriteAccept(laterRange), "approve a rewrite of the continuation date")
Eq(Book.Get(owner, dateKey).parts[1], protected, "the earlier date retains the exact same part")
Eq(Book.Get(owner, dateKey).title, twoDates.title, "a date selection leaves the shared heading unchanged")
Check(not Has(Copy(laterDate + 900), "The original continuation."), "the continuation is rewritten through Copy")
local joined = { title = "One older block", through = right.to,
    parts = { Part(left.from, right.to, "A single inseparable reading.") } }
Check(Book.Write(owner, dateKey, joined), "prepare older text that cannot safely be split by date")
page, entry = Open(laterDate + 900)
local unavailable, outside = Diary.BookRewriteBatchPreview(page, entry, continuedEntry.day, continuedEntry.day)
Check(not unavailable and outside, "an inseparable part is reported and omitted from a partial date review")
Eq(Book.Get(owner, dateKey), joined, "a range cannot change text that spans an unselected date")

T.Section("a curated finale certifies hand-in, verified length and recorded beginning separately")
local finish = laterDate + 1000
local finale = ns.Journey.Append(dateRoute, "finales", { t = finish, questID = 997, title = "The High Ridge",
    chainLength = 3, started = { t = firstDate + 200, mapID = spot.mapID } }, spot)
local ref = assert(ns.History.Ref(finale, "finales"))
local support = Book.Dependencies(owner, { ref })
local words, descriptions = ns.QuestFinales.Reading(finale)
local function Ref(record) return ns.History.RefFor(owner, record) end
local claims, complete = Book.Claims(owner, words, descriptions, support, Ref)
Check(complete and #claims == 3, "all three aspects of the composed finale have durable evidence")
Eq(claims[1].predicate, "quest.turned-in", "the personal hand-in has a distinct predicate")
Eq(claims[2].predicate, "quest.chain-completed", "the printed chain length has a distinct predicate")
Eq(claims[3].predicate, "quest.accepted", "the earlier start has a distinct predicate")
Check(claims[1].last < claims[3].first, "the beginning has its own literal sentence span")
local sequence, sequenceClaims = ns.QuestFinales.Reading(finale, true)
local composed, sequenceComplete = Book.Claims(owner, sequence, sequenceClaims, support, Ref)
Check(sequenceComplete and #composed == 3, "a finale composed into a sequence retains all three claims")

T.Section("the whole-book review publishes and undoes dated, subject and memoir editions together")
local subject = Diary.SubjectHistory
local quest = { kind = "quest", id = 121, cycle = 121 }
local memoir = { kind = "memoir", id = owner }
local discovered = { kind = "quest", id = 763, cycle = 763 }
local questKey, memoirKey, discoveredKey = subject.Key(quest), subject.Key(memoir), subject.Key(discovered)
local function Discover(t, state)
    return ns.Journey.Append(dateRoute, "questEpisodes", { t = t, questID = 763, cycle = 763,
        state = state, title = "The Lost Lantern" }, delivery)
end
Discover(finish + 1, "accepted")
local completion = Discover(finish + 2, "turnedIn")
local horizon = mock.now + 1
local oldQuest = { title = "Across Two Days", through = horizon,
    parts = { Part(firstDate + 500, firstDate + 501, "The old quest manuscript.") } }
local oldMemoir = { title = "Memoir", through = horizon,
    parts = { Part(firstDate + 500, firstDate + 501, "The old memoir manuscript.") } }
Check(Book.SubjectWrite(owner, questKey, oldQuest) and Book.SubjectWrite(owner, memoirKey, oldMemoir),
    "prepare existing subject and memoir editions")
local exactNote = "Keep | my words exactly."
Check(ns.JournalMemories.SetNote(owner, ns.DayStart(finish), spot.mapID, exactNote), "keep an authored memoir note")
page, entry = Open(laterDate + 900)
local mixed = assert(Diary.BookRewriteBatchPreview(page, entry))
Check(Has(mixed.before, "The old quest manuscript.") and Has(mixed.before, "The old memoir manuscript."),
    "the preview includes both existing non-dated manuscripts")
Check(Has(mixed.after, "The Lost Lantern"), "the preview includes a useful unwritten quest history")
Check(Has(mixed.before, exactNote) and Has(mixed.after, exactNote), "both memoir snapshots retain the author's words")
Eq(Book.SubjectGet(owner, questKey), oldQuest, "preview does not replace the current subject")
Eq(Book.SubjectGet(owner, discoveredKey), nil, "preview does not publish discovered histories")

completion.title = "The Silver Lantern"
ns.Journey.RecordRevision(dateRoute, completion, "questEpisodes")
ns.Journey.Touch()
Check(not Diary.BookRewriteAccept(mixed), "an in-horizon subject correction invalidates the entire approval")
Eq(Book.Get(owner, dateKey), joined, "subject correction cannot partially publish the dated replacement")
page, entry = Open(laterDate + 900)
mixed = assert(Diary.BookRewriteBatchPreview(page, entry))

mock.now = horizon + 12
ns.Journey.Append(dateRoute, "questEpisodes", { t = mock.now - 1, questID = 121, cycle = 121,
    state = "accepted", title = "Across Two Days Again" }, delivery)
Check(subject.Write(owner, quest), "independent play appends to an existing subject while review waits")
local livePart = Book.SubjectGet(owner, questKey).parts[2]
Check(Diary.BookRewriteAccept(mixed), "approve all selected perspectives despite the independent live tail")
Check(not Has(Copy(laterDate + 900), "A single inseparable reading."), "the dated reading was accepted")
local acceptedQuest = Book.SubjectGet(owner, questKey)
Eq(acceptedQuest.parts[#acceptedQuest.parts], livePart, "acceptance preserves the exact newer subject part")
Check(not Has(subject.Copy(subject.Reading(owner, quest)), "The old quest manuscript."), "subject Copy uses the accepted edition")
Check(not Has(subject.Copy(subject.Reading(owner, memoir)), "The old memoir manuscript."), "memoir Copy uses the accepted edition")
Check(subject.Copy(subject.Reading(owner, discovered)), "the discovered history is reachable as a named reading")

mock.now = mock.now + 20
Discover(mock.now - 1, "objectivesMet")
Check(subject.Write(owner, discovered), "append independent play to a newly written history")
local discoveredTail = Book.SubjectGet(owner, discoveredKey).parts[#Book.SubjectGet(owner, discoveredKey).parts]
page, entry = Open(laterDate + 900)
Check(Diary.BookRewriteBatchUndo(page, entry), "one undo restores the selected perspectives")
Eq(Book.Get(owner, dateKey).parts[1], joined.parts[1], "undo restores the literal dated part")
Eq(Book.SubjectGet(owner, memoirKey), oldMemoir, "undo restores the prior memoir")
Eq(Book.SubjectGet(owner, questKey).parts[1], oldQuest.parts[1], "undo restores the original subject prefix")
Eq(Book.SubjectGet(owner, questKey).parts[2], livePart, "undo preserves the existing subject's independent tail")
local remaining = Book.SubjectGet(owner, discoveredKey)
Check(remaining and #remaining.parts == 1 and remaining.parts[1] == discoveredTail,
    "undo removes a newly written history's preview prefix but preserves its independent tail")
local tailSource = discoveredTail.blocks[1].source
Check(remaining.titleSupport[tailSource] and not remaining.titleSupport[ns.History.Ref(completion)],
    "the surviving heading uses its independent tail source")
Check(Has(subject.Copy(subject.Reading(owner, memoir)), exactNote), "one book undo keeps the authored memoir note")

T.Section("a deleted source clears pending cross-view staging and cannot return through saved undo")
local function Disposable(label)
    return ns.Journey.Append(dateRoute, "questEpisodes", { t = finish + 20, questID = 121, cycle = 121,
        state = "accepted", title = label }, delivery)
end
local function BindPrior(source, phrase)
    local identity = ns.History.Ref(source)
    local prefix = Part(source.t, source.t + 1, phrase)
    prefix.blocks[1].source = identity
    prefix.blocks[1].support = Book.Dependencies(owner, { identity })
    for _, subjectKey in ipairs({ questKey, memoirKey }) do
        Check(Book.SubjectWrite(owner, subjectKey, { title = "Old " .. subjectKey, through = mock.now + 1,
            parts = { prefix } }), "prepare a prior exact source in both perspectives")
    end
    return identity
end
local pendingFact = Disposable("Erase this pending source")
local pendingRef = BindPrior(pendingFact, "The pending era should disappear.")
page, entry = Open(laterDate + 900)
local pending = assert(Diary.BookRewriteBatchPreview(page, entry))
Check(Has(pending.after, pendingFact.title), "the pending review contains the source about to be erased")
Book.InvalidateSource(owner, pendingRef, true)
Check(not Diary.BookRewriteAccept(pending), "deletion invalidates the entire pending review")
Check(not Has(subject.Copy(subject.Reading(owner, memoir)) or "", "The pending era should disappear."),
    "the erased source disappears from the current memoir")

local archivedFact = Disposable("Erase this published source")
local archivedRef = BindPrior(archivedFact, "The archived era should disappear.")
page, entry = Open(laterDate + 900)
local saved = assert(Diary.BookRewriteBatchPreview(page, entry))
Check(Diary.BookRewriteAccept(saved), "publish a combined revision with a prior exact source available to undo")
Check(Has(subject.Copy(subject.Reading(owner, quest)), archivedFact.title), "the accepted subject contains that source")
Book.InvalidateSource(owner, archivedRef, true)
ns.SaveDB()
ns.InitDB()
page, entry = Open(laterDate + 900)
Check(Diary.BookRewriteBatchUndo(page, entry), "combined undo survives a real mock save and reopen")
for _, kind in ipairs({ quest, memoir }) do
    local restored = subject.Copy(subject.Reading(owner, kind)) or ""
    Check(not Has(restored, "The archived era should disappear.") and not Has(restored, archivedFact.title),
        "undo cannot restore the erased wording in either connected reading")
end

T.Section("historical repair keeps match results and loot on their side of the slice")
do
    local root = ((arg[0] or ""):match("^(.*)[/\\]") or "tests") .. "/.."
    local result = dofile(root .. "/Dev/WriterProof/RepairSlices.lua").Run(root, T.mock)
    local flag, win, loss = "I brought our flag back.", "My side won in Warsong Gulch.", "My side lost in Warsong Gulch."
    local match = result.match
    Check(Has(match.before, flag) and Has(match.before, loss), "the originally sealed match has the flag and result")
    Check(Has(match.after, win) and not Has(match.after, loss), "the repaired result stays in the later slice: " .. match.after)
    Eq(match.early.blocks[1].text, match.priorEarly.blocks[1].text, "repair preserves the earlier flag wording")
    Eq(match.early.blocks[1].at, match.priorEarly.blocks[1].at, "repair preserves the earlier flag anchor")
    Check(Has(match.continuation, flag) and Has(match.continuation, loss),
        "a late draft after a sealed prefix can tell the result without absorbing the early flag: " .. match.continuation)
    local _, flags = match.continuation:gsub("I brought our flag back%.", "")
    Eq(flags, 1, "the live continuation does not repeat the sealed flag passage")
    Eq(match.late.blocks[1].at, match.finished, "the later result is anchored at match completion")
    Check(not Has(match.late.blocks[1].text, flag), "the later match slice never repeats the flag play")
    local _, wins = match.after:gsub("My side won in Warsong Gulch%.", "")
    Eq(wins, 1, "the corrected result is copied once")

    local loot = result.loot
    local first, stale, current = "I received Warden's Hammer.", "I received Weathered Axe.", "I received Taskmaster Axe."
    Check(Has(loot.expanded, first) and Has(loot.expanded, stale), "ordinary expanded Copy contains both receipts")
    Check(loot.details[loot.earlierAt] and loot.details[loot.earlierAt].from < loot.cut
        and loot.details[loot.laterAt] and loot.details[loot.laterAt].from == loot.cut,
        "ordinary receipts are each displayed in the slice that contains their time")
    Check(Has(loot.before, stale) and Has(loot.after, current) and not Has(loot.after, stale),
        "a selected receipt can be repaired in the later slice: " .. loot.after)
    Eq(loot.early, loot.priorEarly, "repair preserves the sealed prefix")
    Eq(loot.late.blocks[1].at, loot.laterAt, "the repaired receipt stays at the recorded receipt time")
    Check(not Has(loot.late.blocks[1].text, first), "the later raid or dungeon slice never brings forward earlier loot")
    local _, copies = loot.after:gsub("Taskmaster Axe", "")
    Eq(copies, 1, "expanded Copy reads the repaired item only once")
    local older = result.oldLoot
    Check(Has(older.before, stale) and Has(older.after, current) and #older.late.blocks == 1,
        "an older certified item link repairs when history identifies the same receipt: " .. older.after)
    local ambiguous = result.ambiguousLoot
    Check(Has(ambiguous.before, stale) and not Has(ambiguous.after, current) and #ambiguous.late.blocks == 0,
        "a formerly ambiguous item ID cannot transfer an old certificate to another receipt")
end
