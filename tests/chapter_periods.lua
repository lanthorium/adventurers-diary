local T = ...
local ns, mock = T.Boot(), T.mock
local Check, Eq = T.Check, T.Eq
local J, Days, Diary = ns.Journey, ns.JourneyDays, ns.UI.YourDiary
local me = ns.ownGUID
local duskwood, stranglethorn, city = 1431, 1434, 1453
mock.mapNames[duskwood], mock.mapNames[stranglethorn], mock.mapNames[city] = "Duskwood", "Stranglethorn Vale", "Stormwind City"
local first = os.time({ year = 2026, month = 11, day = 12, hour = 12 })
local second, third, fourth = first + T.DAY, first + 2 * T.DAY, first + 3 * T.DAY
local j = J.Begin(me, first, 25, duskwood)

local function Sitting(at)
    local sitting = { from = at, to = at + 5400, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
    local sittings = ns.Sittings.List(j)
    sittings[#sittings + 1] = sitting
    j.sittings = ns.Sittings.Lines(sittings)
    return "e:" .. sitting.entryID
end

local function Quest(at, zone, id, state, untitled)
    return J.Append(j, "questEpisodes", { t = at, questID = id, cycle = id, state = state,
        title = not untitled and ("Field notes " .. id) or nil }, { mapID = zone, x = 0.4, y = 0.4 })
end

local function Stop(at, to, zone)
    local stop = { kind = "stop", from = at, to = to, seconds = to - at, levelFrom = 25,
        levelTo = 25, mapID = zone, x = 0.4, y = 0.4, r = 20, act = { combat = 200 } }
    j.segments[#j.segments + 1] = stop
    return stop
end

local function Build()
    J.Touch()
    local recap, ctx = ns.JourneyRecap.For(me)
    return Days.Build(j, ctx, recap), ctx
end

local function At(index, at)
    local day, k = Days.OutingAt(index, at)
    Check(day and k, "each retained quest has a dated destination")
    return day.outings[k], day, k
end

T.Section("one chapter covers a recurring pursuit and a detour")
mock.now = second + 6000
local openingRef = Sitting(first)
Stop(first, first + 600, duskwood)
Quest(first + 100, duskwood, 201, "accepted")
Quest(first + 300, stranglethorn, 301, "accepted")
Quest(first + 500, stranglethorn, 301, "progress")
Quest(first + 700, stranglethorn, 301, "turnedIn")
Quest(first + 1100, duskwood, 201, "progress")
Quest(first + 1400, duskwood, 202, "progress")
local secondSitting = Sitting(second)
local arrival = second + 800
local departure = Stop(second, arrival, duskwood)
Quest(second + 500, duskwood, 203, "progress")
local change = second + 1400
local rest = second + 1100
local arrivalStop = Stop(arrival, rest, stranglethorn)
arrivalStop.act = nil
local restingStop = Stop(rest, second + 1800, stranglethorn)
restingStop.act = { resting = 600 }
local camp = J.Append(j, "campfires", { t = rest + 60 },
    { mapID = stranglethorn, subZone = "Scouts' Camp" })
Quest(change, stranglethorn, 302, "accepted")
Quest(change + 400, stranglethorn, 302, "progress")
J.Append(j, ns.JourneyRecap.MOMENTS.workmanship.list, { t = change + 450, kind = "craft", profession = "Tailoring",
    name = "Linen Pouch" }, { mapID = city, x = 0.4, y = 0.4 })
local index = Build()
local original, day1 = At(index, first + 500)
local pending, day2 = At(index, change)
Eq(original.focusZone, duskwood, "evidenced Duskwood work establishes the pursuit before a single foreign quest")
Eq(pending, original, "one destination quest is still a passage, even with several lifecycle events")
Eq(day1.outings[1].ref, day2.outings[1].ref, "both dates share one chapter identity")
Eq(Days.ReferenceAt(index, change), secondSitting, "an exact link keeps the source sitting of the pending quest")
local exactRef = Days.ReferenceAt(index, change)
Check(ns.JournalMemories.SetOutingNote(me, day1.day, original.from, "A note on the Duskwood chapter.", original.ref),
    "attach an authored note before later evidence confirms the move")
local choices = ns.StoryChapters
Check(choices.Set(me, openingRef, "hide", "first-story"), "keep a first-sitting story choice")
Check(choices.Set(me, secondSitting, "hide", "second-story"), "keep a second-sitting story choice")
Days.Prepare(index, day2, j, select(2, ns.JourneyRecap.For(me)))
local combined = choices.ReadingPreferences(me, day2.pieces[1], openingRef)
Check(combined.hidden["first-story"] and combined.hidden["second-story"], "both former sittings keep their story choices")
Eq(choices.ChoiceSource(combined, "restore", "second-story"), secondSitting, "restoring opens the original choice for editing")
ns.UI.ShowJournal(nil, "journey")
ns.UI.RefreshJourneyPage()
local page = ns.UI.JourneyPage()
if not page.daily then Diary.ToggleOrder() end
local pendingLink = Diary.OutingDestination(change, true)
Check(pendingLink, "an exact link can be saved while the new pursuit is unconfirmed")

T.Section("continuing the new pursuit opens it at its recorded arrival")
mock.now = third + 6000
Sitting(third)
Stop(third, third + 1200, stranglethorn)
Quest(third + 900, stranglethorn, 303, "progress", true)
local ctx
departure.mapID = nil
index, ctx = Build()
local bookmarked, bookmarkDay, bookmarkChapter = At(index, change)
local bookmarkedPiece = Days.Prepare(index, bookmarkDay, j, ctx).pieces[bookmarkChapter]
local opening = Days.Passages(bookmarkedPiece, j, ctx)[1]
Eq(opening.from, change, "without a documented departure the chapter opens at the first quest")
local openingPassageRef = Days.PassageRef(bookmarkedPiece, opening)
Check(openingPassageRef, "the opening already has a permanent reading reference")
departure.mapID = duskwood
index, ctx = Build()
local old = At(index, first + 500)
local after, middle, secondChapter = At(index, change)
local later, day3, thirdChapter = At(index, third + 900)
Eq(old.ref, openingRef, "the earlier chapter retains its reference")
Check(old ~= after and later == after, "the two periods are distinct, with the second spanning two dates")
Eq(after.focusZone, stranglethorn, "titleless recorded quest progress can confirm a new pursuit")
Eq(after.ref, bookmarked.ref, "earlier arrival keeps the existing chapter identity")
Eq(after.from, arrival, "confirmed work starts its chapter at the recorded arrival")
Eq(At(index, camp.t), after, "the camp on arrival belongs to the destination chapter")
Eq(At(index, arrival - 1), old, "the preceding chapter retains the approach to the destination")
Eq(#middle.outings, 2, "History date contains both chapters on the transition day")
Eq(Days.PlaceAt(Days.ChapterDate(middle, after), duskwood), nil,
    "an outgoing route segment ending at arrival leaves no origin visit in the destination chapter")
Eq(Days.ChapterDate(day3, later).from, third, "the next date has its own starting point")
Eq(Days.PlaceAt(Days.ChapterDate(day3, later), city), nil, "a location on an earlier date does not leak into this day map")
Eq(Days.OutingAt(index, second + 7200), nil, "the offline interval does not acquire a timed destination")
local redirected, redirectedChapter = Days.ResolveOuting(index, exactRef, change)
Eq(redirected, middle, "an earlier exact link resolves after the work separates")
Eq(redirectedChapter, secondChapter, "the exact link follows its evidence into the new chapter")
Eq(ns.JournalMemories.OutingAttachments(me, index.entries[1], 1)[1].memory.note, "A note on the Duskwood chapter.",
    "earlier writing remains with the chapter where it was saved")
Days.Prepare(index, middle, j, ctx)
Days.Prepare(index, day3, j, ctx)
local piece = day3.pieces[thirdChapter]
Eq(piece, middle.pieces[secondChapter], "both dates prepare the same complete chapter")
local previous = middle.pieces[secondChapter - 1]
Eq(#previous.campfires, 0, "the preceding chapter cannot tell the destination campfire")
Eq(piece.campfires[1], camp, "the destination chapter gathers the campfire from its own time range")
local phases = Days.Passages(piece, j, ctx)
Eq(phases[2].from, rest, "a sustained rest can have its own passage after the arrival")
local restored = Days.ResolvePassage(piece, j, ctx, openingPassageRef)
Check(restored and restored.from <= change and restored.to > change,
    "the bookmarked quest opening stays with the passage containing the quest")
Check(phases[1].passageRef and phases[1].passageRef ~= openingPassageRef,
    "the newly included arrival has a distinct reading reference")
Eq(phases[#phases].from, third, "the new sitting supplies a distinct dated passage inside the chapter")

T.Section("History resumes the selected date and arrows turn entire chapters")
ns.UI.RefreshJourneyPage()
Check(Diary.OpenOutingDestination(pendingLink), "open the exact earlier link after the detour becomes a chapter")
Eq(page.recap.entries[page.open].outings[page.piece].from, arrival, "the old link reaches the new chapter")
Check(Diary.OpenDay(day3.index), "the later date opens from History")
Eq(page.recap.entries[page.open].day, day3.day, "the chapter stays on the chosen History date")
Check(Diary.TurnChapter(-1), "the previous chapter is reachable from the second date")
local turn = page.recap.entries[page.open].outings[page.piece]
Eq(turn.ref, openingRef, "chapter turns skip a duplicate view of the same pursuit")
Check(Diary.TurnChapter(1), "the next chapter is reachable from the earlier chapter")
Eq(page.recap.entries[page.open].outings[page.piece].from, arrival, "forward turn reaches the arrival of the new pursuit")

T.Section("a substantial return starts a later chapter")
mock.now = fourth + 6000
Sitting(fourth)
Quest(fourth + 500, duskwood, 204, "progress")
Quest(fourth + 1000, duskwood, 205, "progress")
index = Build()
local returned = At(index, fourth + 500)
Eq(returned.focusZone, duskwood, "the later return has its own Duskwood chapter")
Check(returned.ref ~= old.ref and returned.ref ~= after.ref, "the return neither reopens the first period nor extends the second")

T.Section("a batch of hand-ins stays an errand, sustained work can change the chapter in place")
Quest(fourth + 1250, city, 304, "turnedIn")
Quest(fourth + 1250, city, 305, "turnedIn")
Quest(fourth + 1500, duskwood, 206, "progress")
local work = fourth + 1800
for n = 0, 2 do
    J.Append(j, ns.JourneyRecap.MOMENTS.workmanship.list, { t = work + 400 * n, kind = "craft",
        profession = "Tailoring", name = "Travel Pouch" }, { mapID = duskwood, x = 0.4, y = 0.4 })
end
index = Build()
local errands = At(index, fourth + 1250)
Eq(errands.ref, returned.ref, "two simultaneous hand-ins stay with the existing work")
local tailoring = At(index, work)
Eq(tailoring.focusName, "Tailoring", "sustained crafting establishes a different pursuit in the same zone")
Eq(tailoring.from, work, "the new activity opens at its first recorded work")
Days.Prepare(index, index.dates[returned.day], j, select(2, ns.JourneyRecap.For(me)))
local _, _, questChapter = At(index, fourth + 500)
local _, _, craftChapter = At(index, work)
local chapters = index.dates[returned.day].pieces
Check(Diary.ChapterLabel(chapters[questChapter]):find("Field notes 204", 1, true),
    "a quest chapter names the recorded work that opened it")
Check(Diary.ChapterLabel(chapters[craftChapter]):find("Tailoring in Duskwood", 1, true),
    "the adjacent profession chapter identifies the change of activity and its place")

T.Section("an exact quest hand-in elsewhere can close the original pursuit on a later date")
j = { segments = {}, marks = {}, test = true }
Sitting(first)
Quest(first + 500, duskwood, 401, "progress")
Sitting(second)
Quest(second + 900, city, 401, "turnedIn")
index = Build()
local started = At(index, first + 500)
local delivered = At(index, second + 900)
Eq(delivered, started, "the same quest cycle links the later delivery to the work in Duskwood")
Eq(delivered.focusZone, duskwood, "the hand-in does not make the destination the main pursuit")

T.Section("one dungeon with a known encounter outcome gets its own chapter")
j = J.For(me)
local day = fourth + 30 * T.DAY
mock.now = day + 6000
Sitting(day)
Stop(day, day + 700, duskwood)
Quest(day + 100, duskwood, 501, "progress")
Quest(day + 200, duskwood, 502, "progress")
local function Visit(at, id, name, kills)
    return ns.Instances.New({ instanceID = id, instanceType = "party", name = name,
        startedAt = at, endedAt = at + 600, bossesKilled = kills,
        members = { { guid = me, joined = at } } })
end
Visit(day + 700, 43, "Wailing Caverns", {})
local run = Visit(day + 1600, 36, "The Deadmines", { "Rhahk'Zor" })
Stop(day + 2200, day + 2500, stranglethorn)
Quest(day + 2300, stranglethorn, 503, "progress")
local index, ctx = Build()
local outdoor, entry = At(index, day + 100)
Eq(At(index, day + 750), outdoor, "an unresolved visit remains in the outdoor account")
local dungeon, _, k = At(index, run.startedAt)
Eq(dungeon.focusName, run.name, "a single evidenced dungeon establishes a named chapter")
Eq(dungeon.from, run.startedAt, "the dungeon chapter starts at the visit")
Eq(At(index, day + 2300).focusZone, stranglethorn, "recorded work after the completed run gets its own zone chapter")
Days.Prepare(index, entry, j, ctx)
Eq(entry.pieces[k].runs[1], run, "the chapter retains its recorded dungeon run")

T.Section("recorded outdoor stops stay outside the dungeon chapter")
local later = day + 30 * T.DAY
mock.now = later + 6000
local outdoorRef = Sitting(later)
Stop(later, later + 300, duskwood)
local isolated = Visit(later + 1100, 43, "Wailing Caverns", { "Kresh" })
Stop(later + 1700, later + 2500, duskwood)
index = Build()
local approach = At(index, later + 100)
local cavern = At(index, isolated.startedAt)
local exit = At(index, isolated.endedAt)
Eq(approach.focusZone, duskwood, "the opening stop remains an outdoor chapter without quest evidence")
Eq(approach.ref, outdoorRef, "the opening keeps the sitting's reference")
Eq(cavern.focusName, isolated.name, "the known encounter still establishes the dungeon chapter")
Eq(cavern.from, isolated.startedAt, "the chapter begins when the dungeon visit starts")
Eq(cavern.to, isolated.endedAt, "the dungeon stops at the recorded return outdoors")
Eq(exit.focusZone, duskwood, "the return to the same zone is outside the dungeon even without a new quest")

local repeatRun = Visit(later + 3100, 43, "Wailing Caverns", { "Kresh" })
index = Build()
cavern = At(index, isolated.startedAt)
Eq(At(index, later + 1900).focusZone, duskwood, "a second run does not absorb the outdoor stop between visits")
local secondRun = At(index, repeatRun.startedAt)
Check(secondRun ~= cavern and secondRun.focusName == repeatRun.name, "separate visits open separate chapters for the same dungeon")

T.Section("a resumed run uses its current span for the chapter boundary")
local nextDay = later + 30 * T.DAY
mock.now = nextDay + 6000
Sitting(nextDay)
local resumed = Visit(nextDay + 500, 43, "Wailing Caverns", { "Kresh" })
local reentry = resumed.endedAt + 500
resumed.spans = { { from = resumed.startedAt, to = resumed.endedAt }, { from = reentry } }
Stop(resumed.endedAt, reentry - 1, duskwood)
j.segments[#j.segments + 1] = { kind = "dungeon", from = reentry, to = reentry + 200, name = resumed.name,
    levelFrom = 25, levelTo = 25 }
index = Build()
local active = At(index, resumed.startedAt)
Eq(At(index, reentry + 100), active, "the previous exit cannot close the chapter of a visit currently inside")

local function Herbs(at, zone)
    return J.Append(j, "gathering", { t = at, gatheredAt = at, skill = "herbalism", outcome = "gathered",
        subject = "Peacebloom", yield = { { itemID = 2447, name = "Peacebloom", count = 1 } } },
        { mapID = zone, x = 0.4, y = 0.4 })
end

T.Section("gathering along the way stays in the quest outing")
local mixed = nextDay + 30 * T.DAY
mock.now = mixed + 6000
Sitting(mixed)
Stop(mixed, mixed + 2700, duskwood)
Quest(mixed + 100, duskwood, 601, "progress")
Quest(mixed + 300, duskwood, 602, "progress")
local oldOpening = Herbs(mixed + 500, duskwood)
local oldID = ns.NewJourneyID()
j.looseEntryRefs = j.looseEntryRefs or {}
j.looseEntryRefs["card:" .. oldOpening.diaryRecordID] = oldID
for _, offset in ipairs({ 900, 1300, 1630, 2100, 2450 }) do Herbs(mixed + offset, duskwood) end
Quest(mixed + 1400, duskwood, 603, "progress")
Quest(mixed + 1500, duskwood, 602, "progress")
local mixedIndex, mixedContext = Build()
local questing, mixedDate, mixedChapter = At(mixedIndex, mixed + 100)
Eq(At(mixedIndex, mixed + 1300), questing, "three pickups across several minutes do not interrupt local questing")
Eq(At(mixedIndex, mixed + 2450), questing, "later pickups on the same outing do not start a separate chapter")
Eq(#mixedDate.outings, 1, "the date has one readable quest outing")
local savedDate, savedChapter = Days.ResolveOuting(mixedIndex, "e:" .. oldID, oldOpening.t)
Eq(savedDate, mixedDate, "the former gathering chapter reference stays readable")
Eq(savedChapter, mixedChapter, "the reference follows the recorded pickup into the quest chapter")
local piece = Days.Prepare(mixedIndex, mixedDate, j, mixedContext).pieces[mixedChapter]
Eq(#piece.gathering, 6, "all pickups remain available within the chapter")

T.Section("a gathering outing still has its own focus")
local gathering = mixed + T.DAY
mock.now = gathering + 6000
Sitting(gathering)
Stop(gathering, gathering + 1700, duskwood)
Quest(gathering + 100, duskwood, 604, "accepted")
for _, offset in ipairs({ 250, 660, 1080 }) do Herbs(gathering + offset, duskwood) end
local gatheringIndex, gatheringContext = Build()
local gathered, gatheringDate, gatheringChapter = At(gatheringIndex, gathering + 660)
Eq(gathered.focusName, "Herbalism", "a quest accepted in passing does not hide a sustained gathering outing")
Check(gathered ~= At(gatheringIndex, mixed + 100), "gathering the next day can carry its own chapter")
local gatheredPiece = Days.Prepare(gatheringIndex, gatheringDate, j, gatheringContext).pieces[gatheringChapter]
Eq(Diary.ChapterLabel(gatheredPiece, true), "Herbalism in Duskwood", "the work's own date names the activity and place")

T.Section("a later date does not inherit the earlier gathering as its heading")
local quiet = gathering + T.DAY
local resumedGathering = quiet + T.DAY
mock.now = resumedGathering + 6000
Sitting(quiet)
Stop(quiet, quiet + 900, stranglethorn)
Sitting(resumedGathering)
Stop(resumedGathering, resumedGathering + 1700, duskwood)
for _, offset in ipairs({ 250, 660, 1080 }) do Herbs(resumedGathering + offset, duskwood) end
local quietIndex, quietContext = Build()
local quietOuting, quietDate, quietChapter = At(quietIndex, quiet + 100)
Eq(quietOuting, At(quietIndex, gathering + 660), "the quiet date still belongs to the same chapter")
local quietPiece = Days.Prepare(quietIndex, quietDate, j, quietContext).pieces[quietChapter]
Eq(Diary.ChapterLabel(quietPiece, true, quietDate.chapterHeadings and quietDate.chapterHeadings[quietChapter]),
    "Stranglethorn Vale", "the quiet reading uses the place recorded on its own date")

T.Section("the quest chapter includes the arrival through a transit zone")
local crossing = resumedGathering + T.DAY
mock.now = crossing + 6000
Sitting(crossing)
Stop(crossing, crossing + 500, city)
Quest(crossing + 100, city, 701, "progress")
Quest(crossing + 300, city, 702, "progress")
Stop(crossing + 500, crossing + 700, duskwood)
Herbs(crossing + 610, duskwood)
Stop(crossing + 700, crossing + 1700, stranglethorn)
local arrivalHerbs = Herbs(crossing + 760, stranglethorn)
Quest(crossing + 850, stranglethorn, 703, "progress")
Quest(crossing + 1200, stranglethorn, 704, "progress")
index = Build()
local destination = At(index, crossing + 850)
Eq(destination.from, crossing + 700, "the intermediate zone does not obscure the recorded arrival")
Eq(At(index, arrivalHerbs.t), destination, "picking herbs after arrival stays with the destination outing")

T.Section("confirmed stages of a local Chronicle chain can name a mixed reading")
local chain = crossing + T.DAY
mock.now = chain + 6000
Sitting(chain)
Stop(chain, chain + 1800, duskwood)
for _, offset in ipairs({ 100, 550, 1080 }) do Herbs(chain + offset, duskwood) end
local bridge = ns.ChronicleBridge
local history, quest = bridge.History, bridge.Quest
bridge.History = function()
    return { dated = {
        { kind = "quest", questID = 801, t = chain + 200, mapID = duskwood, zone = "Duskwood",
            id = "chronicle:quest:801:" .. (chain + 200), title = "The Crossing", state = "turnedIn" },
        { kind = "quest", questID = 802, t = chain + 1500, mapID = duskwood, zone = "Duskwood",
            id = "chronicle:quest:802:" .. (chain + 1500), title = "The Far Bank", state = "turnedIn" },
    } }
end
bridge.Quest = function(_, id)
    if id == 801 or id == 802 then return { chapterID = "crossing", step = id - 800 } end
end
local chainIndex, chainContext = Build()
local chainOuting, chainDate, chainChapter = At(chainIndex, chain + 100)
local chainPiece = Days.Prepare(chainIndex, chainDate, j, chainContext).pieces[chainChapter]
bridge.History, bridge.Quest = history, quest
Eq(chainOuting.focusKind, "profession", "a supported heading does not repartition the chapter")
Eq(Diary.ChapterLabel(chainPiece, true, chainDate.chapterHeadings and chainDate.chapterHeadings[chainChapter]),
    "Duskwood, “The Crossing”", "the mixed reading names the recorded local quest and place")

T.Section("sustained gathering and a single quest update share one reading")
local Copy = dofile("tests/fixtures/WetlandsCopy.lua").Copy
local clock = date("*t", chain + 30 * T.DAY)
clock.hour, clock.min, clock.sec, clock.isdst = 23, 40, 0, nil
local overlap = os.time(clock)
local returnToGather = overlap + T.DAY
mock.now = returnToGather + 6000
Sitting(overlap)
Stop(overlap, overlap + 2800, stranglethorn)
Quest(overlap + 40, stranglethorn, 901, "accepted")
for _, offset in ipairs({ 100, 550, 1080, 1570, 2040, 2510 }) do Herbs(overlap + offset, stranglethorn) end
Quest(overlap + 760, stranglethorn, 901, "progress")
Sitting(returnToGather)
Stop(returnToGather, returnToGather + 2100, stranglethorn)
for _, offset in ipairs({ 100, 550, 1080 }) do Herbs(returnToGather + offset, stranglethorn) end
Quest(returnToGather + 770, duskwood, 902, "progress")
Quest(returnToGather + 1500, stranglethorn, 903, "turnedIn")
local overlapIndex, overlapContext = Build()
local overlapOuting, overlapDate, overlapChapter = At(overlapIndex, overlap + 550)
local returnOuting, returnDate, returnChapter = At(overlapIndex, returnToGather + 550)
local overlapPiece = Days.Prepare(overlapIndex, overlapDate, j, overlapContext).pieces[overlapChapter]
local returnPiece = Days.Prepare(overlapIndex, returnDate, j, overlapContext).pieces[returnChapter]
local overlapTitle = Diary.ChapterLabel(overlapPiece, true, overlapDate.chapterHeadings and overlapDate.chapterHeadings[overlapChapter])
local returnTitle = Diary.ChapterLabel(returnPiece, true, returnDate.chapterHeadings and returnDate.chapterHeadings[returnChapter])
local main, expanded = Copy(ns, overlap + 550, false), Copy(ns, overlap + 550, true)
if os.getenv("DIARY_CHAPTER_COPY") then
    for _, sample in ipairs({
        { "Local quest pursued with repeated gathering", mixed + 100 },
        { overlapTitle, overlap + 550 },
        { returnTitle, returnToGather + 550 },
    }) do
        print("\n## " .. sample[1] .. "\n\n" .. Copy(ns, sample[2], false)
            .. "\n\n### Expanded Copy\n\n" .. Copy(ns, sample[2], true))
    end
end
Eq(overlapTitle, "Herbalism in Stranglethorn Vale", "a single local quest progress signal does not displace a gathering focus")
Eq(returnTitle, "Herbalism in Stranglethorn Vale", "an unrelated quest update and a local hand-in preserve the local gathering focus")
Eq(#overlapDate.outings, 1, "overlapping work stays in one readable dated chapter")
Eq(At(overlapIndex, overlap + 760), overlapOuting, "the quest update remains reachable from the gathering chapter")
Eq(returnOuting, overlapOuting, "gathering on the following date continues the same evidenced pursuit")
Check(main:find("I gathered herbs in Stranglethorn Vale.", 1, true), "Copy includes the activity behind the gathering heading")
Check(expanded:find("Field notes 901", 1, true), "expanded Copy retains the recorded quest development")
local gatheringLine = "I gathered herbs in Stranglethorn Vale."
local _, firstStatements = main:gsub("I gathered herbs in Stranglethorn Vale%.", "")
Eq(firstStatements, 1, "civil midnight does not start a second gathering account during the same diary date")
Check(Copy(ns, returnToGather + 550, false):find(gatheringLine, 1, true),
    "a sustained harvest on another date still tells its own activity in the same chapter")
local returnMain = Copy(ns, returnToGather + 550, false)
mock.now = mock.now + ns.Sittings.GAP + 120
Diary.BookText.Settle(mock.now)
local settledMain, settledPage = Copy(ns, overlap + 550, false)
local settled = ns.PublishedBook.Get(me, overlapOuting.ref)
Check(settled and #settled.parts > 0, "the shared chapter is published through the normal settling path")
Eq(settledMain, main, "settling preserves the opening's dated Copy")
Eq(Copy(ns, returnToGather + 550, false), returnMain, "settling preserves the following date's separate Copy")
Copy(ns, overlap + 550, false)
local rewrite = Diary.BookRewritePreview(settledPage, settledPage.recap.entries[settledPage.open])
Check(rewrite and Diary.BookRewriteAccept(rewrite), "regenerate the published chapter through the existing review workflow")
Eq(Copy(ns, overlap + 550, true), expanded, "regeneration leaves the quest update and its expanded chronology in place")
