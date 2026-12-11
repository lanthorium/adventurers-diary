local T = ...
local mock, Check, Eq, Section = T.mock, T.Check, T.Eq, T.Section
local ns = T.Boot()
local Journey, Days, Text = ns.Journey, ns.JourneyDays, ns.UI.JourneyText
local a = ns.DayStart(mock.now) + 10 * 3600
local b = a + T.DAY
local spot = { mapID = 1412, x = 0.44, y = 0.52 }
local j = Journey.Begin(ns.ownGUID, a, 12, spot.mapID)
j.sittings = ns.Sittings.Lines({ { from = a, to = a + 600 }, { from = b, to = b + 600 } })
mock.now = b + 650

local function Person(i, name)
    local guid = ("Player-1-000001%02X"):format(i)
    ns.Characters.Observe(guid, { first = name })
    return guid
end

local alder, ilya = Person(1, "Alder"), Person(2, "Ilya")
local fern, reed = Person(3, "Fern"), Person(4, "Reed")
local remote = Person(5, "Remote")
local other, raid = Person(6, "Other"), Person(7, "Raidmate")
local function Join(guid, at, ctx)
    return ns.Interactions.Add(guid, "group_join", { time = at, where = spot, context = ctx })
end

Join(fern, a + 8)
Join(reed, a + 8)
Join(raid, a + 8, { raid = true })
Join(other, a + 8).me = other
ns.Sessions.New({ source = "group", startedAt = a + 10, endedAt = a + 400, participants = {
    [alder] = { since = a + 10, last = a + 400, seconds = 390 },
    [ilya] = { since = a + 10, last = a + 400, seconds = 390 },
    [remote] = { since = a + 20, last = a + 100, seconds = 80, near = {} },
}, questTurnIns = {
    { t = a + 65, questID = 701, participants = { [alder] = "nearby", [ilya] = "nearby", [remote] = "grouped" } },
    { t = a + 66, questID = 701, participants = { [remote] = "nearby" } },
} })
Journey.Append(j, "questEpisodes", { t = a + 63, questID = 701, title = "The Lost Satchel", cycle = 1,
    state = "objectivesMet" }, spot)
Journey.Append(j, "questEpisodes", { t = a + 65, questID = 701, title = "The Lost Satchel", cycle = 1, state = "turnedIn" }, spot)
local turnIn = j.questEpisodes[#j.questEpisodes]
turnIn.subZone = "Red Rocks"

Section("hand-ins keep incidental company in Details")
ns.UI.ShowJournal(nil, "journey")
local reader = ns.UI.YourDiary
Check(reader.OpenOutingAt(a + 65), "the quest's dated outing opens")
local story, company, expand
for _, row in ipairs(ns.UI.JourneyPage().items) do
    if row.readBlock and row.readBlock:match("^story") and row.text:find("The Lost Satchel", 1, true) then story = row.text end
    if row.readBlock == "company" and row.text:find("Fern", 1, true) then company = row.text end
    if row.chapterKey == "outing-details" then expand = row.action end
end
Check(story and story:find("I turned it in at Red Rocks.", 1, true),
    "the linked hand-in keeps its recorded landmark: " .. (story or "no quest story"))
Check(not story:find("Alder", 1, true) and not story:find("Ilya", 1, true),
    "passive companions stay out of the main quest paragraph")
Eq(company, nil, "an unrelated join does not interrupt the quest account")
Check(expand, "the reading offers Details")
expand()
local details, related, handInCompany = {}, nil, nil
for _, row in ipairs(ns.UI.JourneyPage().items) do
    if row.readKey and row.readKey:match("^detail:") then details[#details + 1] = row.text end
    if row.chapterKey == "chapter-person:" .. fern then related = row end
    if row.expandedDetail and row.text:find("nearby for the hand-in", 1, true) then handInCompany = row.text end
end
local group = table.concat(details, " ")
Eq(handInCompany, ns.UI.Format.Clock(a + 65) .. ", Alder and Ilya were nearby for the hand-in of “The Lost Satchel”.",
    "Details names the exact companions without counting roster membership or a different second")
Check(group:find("grouped with Fern", 1, true) and group:find("grouped with Reed", 1, true),
    "uninked group members are named in Details")
Check(not group:find("Raidmate", 1, true) and not group:find("Other", 1, true), "raid and other character joins are excluded")
Check(related and type(related.action) == "function", "a temporary party member has the usual related reading link")

Section("the party can be the subject of the story")
local rare = { time = b + 70, name = "Shadowclaw", actorGUID = alder, role = "actor" }
local witnessed = { time = rare.time, name = rare.name, actorGUID = alder, role = "nearby" }
ns.Sessions.New({ source = "group", startedAt = b + 10, endedAt = b + 300, participants = {
    [alder] = { since = b + 10, last = b + 300, seconds = 290, rares = { rare } },
    [ilya] = { since = b + 10, last = b + 300, seconds = 290, rares = { witnessed } },
}, deathLog = { { guid = ilya, time = b + 88, zone = "Zone shown to the user" } } })
local recap, ctx = ns.JourneyRecap.For(ns.ownGUID)
local days = Days.Build(j, ctx, recap)
local day = Days.DateOf(days, b)
local entry = Days.Prepare(days, days.dates[day], j, ctx)
local outing = entry.pieces[1]
local phases = Days.Passages(outing, j, ctx)
local plan = Text.PlanOuting(outing, j, phases)
local options = plan.options[phases[1]]
Eq(#options, 2, "a witness copy does not create another kill")
Eq(options[1].text, "Alder brought down Shadowclaw.", "the person who landed the kill gets the deed")
Eq(options[2].text, "Ilya died during the outing.", "a companion death avoids assigning the user's location to their fall")
local chosen = Text.OutingStory(phases[1], mock.now, nil, plan)
Check(not table.concat(chosen.lines, " "):find("Fern", 1, true), "a join from the previous outing does not establish a later party")
local changed = Text.PlanOuting(outing, j, phases, { hidden = { [options[1].id] = true } })
local changedStory = Text.OutingStory(phases[1], mock.now, nil, changed)
Check(not table.concat(changedStory.lines, " "):find(options[2].text, 1, true),
    "hiding the rare kill does not promote a companion's unexplained death")
Check(table.concat(changedStory.details, " "):find(options[2].text, 1, true),
    "the companion's death remains readable in Details")
Check(not table.concat(changedStory.details, " "):find("Shadowclaw", 1, true), "the hidden kill stays out of the details")

Section("a roster member can first appear in the later passage where they were seen")
local c = b + T.DAY
local sittings = ns.Sittings.List(j)
sittings[#sittings + 1] = { from = c, to = c + 600 }
j.sittings = ns.Sittings.Lines(sittings)
for i, mapID in ipairs({ 1412, 1413 }) do
    local from = c + (i - 1) * 300
    j.segments[#j.segments + 1] = { kind = "stop", from = from, to = from + 300, mapID = mapID,
        x = 0.44, y = 0.52, seconds = 300, levelFrom = 12, levelTo = 12 }
end
ns.Sessions.New({ source = "group", startedAt = c, endedAt = c + 600, participants = {
    [alder] = { since = c, last = c + 600, seconds = 600, near = { { c + 350, c + 500 } } },
} })
mock.now = c + 650
Journey.Touch()
recap, ctx = ns.JourneyRecap.For(ns.ownGUID)
days = Days.Build(j, ctx, recap)
entry = Days.Prepare(days, days.dates[Days.DateOf(days, c)], j, ctx)
outing = entry.pieces[1]
phases = Days.Passages(outing, j, ctx)
Eq(#phases, 2, "the outing has distinct places to tell")
plan = Text.PlanOuting(outing, j, phases)
Check(not table.concat(Text.OutingStory(phases[1], mock.now, nil, plan).lines, " "):find("Alder", 1, true),
    "roster time does not pull proximity into the first passage")
Check(table.concat(Text.OutingStory(phases[2], mock.now, nil, plan).lines, " "):find("Alder", 1, true),
    "the first actual company belongs to the place where it was seen")

Section("a companion story after the day boundary can still be managed")
local d = ns.DayStart(c) + T.DAY + ns.JourneyRecap.DAY_TURNS * 3600
ns.Sessions.New({ source = "group", startedAt = d - 15, endedAt = d + 15, participants = {
    [ilya] = { since = d - 15, last = d + 15, seconds = 30 },
}, deathLog = { { guid = ilya, time = d + 5 } } })
mock.now = d + 60
recap, ctx = ns.JourneyRecap.For(ns.ownGUID)
days = Days.Build(j, ctx, recap)
local index
entry, index = Days.OutingAt(days, d + 5)
Check(entry and index, "the dated companion moment opens without a route observation")
outing = Days.Prepare(days, entry, j, ctx).pieces[index]
Check(ns.StoryChapters.Key(outing), "the companion moment has a retained anchor for the story chooser")

Section("an ongoing companion frames a quest with a short-term guest")
local e = d + T.DAY
sittings = ns.Sittings.List(j)
sittings[#sittings + 1] = { from = e, to = e + 1200, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
j.sittings = ns.Sittings.Lines(sittings)
for i, mapID in ipairs({ 1412, 1413 }) do
    local from = e + (i - 1) * 600
    j.segments[#j.segments + 1] = { kind = "stop", from = from, to = from + 600, mapID = mapID,
        subZone = i == 1 and "Red Rocks" or "Dry Gulch", x = 0.44, y = 0.52, seconds = 600, levelFrom = 12, levelTo = 12 }
end
local guest, quiet, alreadyGrouped = Person(8, "Marlen"), Person(9, "Tobin"), Person(10, "Neris")
local regular = ns.Sessions.New({ source = "group", startedAt = e - 50, endedAt = e + 1200, participants = {
    [alder] = { since = e - 50, last = e + 1200, seconds = 1250, near = { { e - 50, e + 250 }, { e + 650, e + 1200 } } },
    [quiet] = { since = e + 201, last = e + 230, seconds = 29, near = { { e + 201, e + 230 } } },
    [alreadyGrouped] = { since = e - 50, last = e + 960, seconds = 1010, near = { { e + 900, e + 960 } } },
    [remote] = { since = e - 50, last = e + 1200, seconds = 1250, near = {} },
} })
Join(guest, e + 195, { observed = true })
ns.Interactions.Add(quiet, "group_join", { time = e + 201, where = spot, session = regular.id,
    context = { observed = true } })
Join(remote, e + 10)
local errandSpot = { mapID = spot.mapID, x = spot.x, y = spot.y, subZone = "Red Rocks" }
local errand = { questID = 702, cycle = 1, title = "Tools for the Mill", t = e + 235 }
Journey.Append(j, "questEpisodes", { questID = errand.questID, cycle = errand.cycle,
    title = errand.title, t = errand.t, state = "progress", subZone = errandSpot.subZone }, errandSpot)
for _, guid in ipairs({ alder, guest }) do
    ns.ChapterEvidence.Append(j, { kind = "partyQuest", state = "held", guid = guid, me = ns.ownGUID,
        questID = errand.questID, cycle = errand.cycle, t = errand.t, title = errand.title, nearby = true }, errandSpot)
end
ns.ChapterEvidence.Append(j, { kind = "partyQuest", state = "held", guid = quiet, me = ns.ownGUID,
    questID = errand.questID, cycle = errand.cycle, t = errand.t - 1, title = errand.title, nearby = true }, errandSpot)
mock.now = e + 1250
Journey.Touch()
ns.UI.RefreshJourneyPage(false)
Check(reader.OpenOutingAt(e + 235), "the mixed party outing opens in the normal reader")
local function ReadParty()
    local prose, details
    local lines = {}
    for _, row in ipairs(ns.UI.JourneyPage().items) do
        if row.readBlock and not row.action then lines[#lines + 1] = row.text end
        if row.chapterKey == "outing-details" then details = row.action end
    end
    prose = ns.UI.YourDiary.PlainOutingText(table.concat(lines, "\n"))
    return prose, details
end
local prose, showDetails = ReadParty()
local regularLine = "At Red Rocks, I had Alder for company when I made headway on “Tools for the Mill”."
local guestLine = "Marlen was there on the same errand."
Check(prose:find(regularLine .. " " .. guestLine, 1, true), "steady company is introduced before the supported guest quest: " .. prose)
local _, mentions = prose:gsub("Alder", "")
Eq(mentions, 1, "changing places does not reintroduce the companion")
Check(not prose:find("Tobin", 1, true) and not prose:find("Remote", 1, true), "unmatched activity and remote roster time stay out of the account")
Check(showDetails, "the outing retains Details")
if showDetails then
    showDetails()
    prose = ReadParty()
    Check(prose:find("Tobin", 1, true) and prose:find("Remote", 1, true), "the dated group joins remain readable in Details")
    Check(prose:find("I saw Neris nearby.", 1, true), "a brief sighting also survives in Details without a join in the outing")
    showDetails()
end

Section("the outing copies the complete scene as it appears in the journal")
local showPopup = StaticPopup_Show
StaticPopup_Show = function(...)
    local popup = showPopup(...)
    popup.EditBox = {
        SetText = function(self, text) self.text = text end,
        SetMultiLine = function() end,
        SetFocus = function() end,
        HighlightText = function() end,
    }
    return popup
end
local page = ns.UI.JourneyPage()
reader.OutingCopyItem(page, page.recap.entries[page.open]).action()
local copied = mock.popups[#mock.popups].EditBox.text
StaticPopup_Show = showPopup
Check(copied:find(regularLine .. " " .. guestLine, 1, true), "Copy uses the same first-person account as the journal")

Section("a later shared crossing can still earn its own line")
regular.participants[alder].near[1][2] = e + 475
regular.participants[alder].nearbyZones = {
    { mapID = 1412, first = e + 15, last = e + 475 }, { mapID = 1413, first = e + 650, last = e + 1200 },
}
Journey.Touch()
ns.UI.RefreshJourneyPage(false)
prose = ReadParty()
Check(prose:find(regularLine, 1, true), "later travel does not erase the introduction")
Check(prose:find("I was with Alder in Mulgore and later in The Barrens.", 1, true),
    "the shared crossing still gets its own recorded event")

Section("brief guests alone do not imply a companion for most of the outing")
regular.participants[alder].near = { { e + 180, e + 300 } }
regular.participants[alder].nearbyZones = nil
Journey.Touch()
ns.UI.RefreshJourneyPage(false)
prose = ReadParty()
Check(not prose:find(regularLine, 1, true) and not prose:find("I was with Alder.", 1, true),
    "a short spell nearby cannot frame the whole outing")

Section("the recorded crossing carries company without a duration report")
-- This case exercises the company summary independently of the quest scene.
for i, step in ipairs(j.questEpisodes) do
    if step.questID == errand.questID then table.remove(j.questEpisodes, i); break end
end
ns.Sessions.New({ source = "group", startedAt = e + 100, endedAt = e + 600, participants = {
    [alder] = { since = e + 100, last = e + 600, seconds = 500, near = { { e + 100, e + 600 } } },
    [ilya] = { since = e + 100, last = e + 600, seconds = 500, near = { { e + 100, e + 600 } } },
} })
regular.participants[alder].near = { { e - 50, e + 600 }, { e + 630, e + 1200 } }
regular.participants[alder].nearbyZones = {
    { mapID = 1412, first = e + 15, last = e + 599 }, { mapID = 1413, first = e + 630, last = e + 1199 },
}
regular.participants[ilya] = {
    since = e + 100, last = e + 975, seconds = 875, near = { { e + 100, e + 975 } },
}
Journey.Touch()
ns.UI.RefreshJourneyPage(false)
prose = ReadParty()
local crossing = "I was with Alder in Mulgore and later in The Barrens."
Check(prose:find(crossing, 1, true) and not prose:find("of the outing with", 1, true),
    "the recorded crossing names the companion without a duration estimate: " .. prose)

regular.participants[alder].near = { { e - 50, e + 100 }, { e + 600, e + 1200 } }
Journey.Touch()
ns.UI.RefreshJourneyPage(false)
prose = ReadParty()
Check(prose:find(crossing, 1, true) and not prose:find("of the outing with", 1, true),
    "closing a sampling gap leaves the recorded crossing as the account of company: " .. prose)

local latestRecap, latestCtx = ns.JourneyRecap.For(ns.ownGUID)
local latestDays = Days.Build(j, latestCtx, latestRecap)
local latestEntry, latestIndex = Days.OutingAt(latestDays, e + 235)
local full = Days.Prepare(latestDays, latestEntry, j, latestCtx).pieces[latestIndex]
local slice = Days.ReadingSlice(full, full, j, latestCtx, e + 100, e + 600, true)
local partial = table.concat(Text.OutingStory(slice, mock.now).lines, " ")
Check(partial:find("I was with Ilya and Alder.", 1, true) and not partial:find("of the outing with", 1, true)
    and not partial:find("the whole outing with", 1, true),
    "a passage rewrite describes company without extrapolating to the entire outing: " .. partial)

Section("same-quest companions can lead the recorded completion")
local sable = Person(11, "Sable")
Join(sable, e + 270, { observed = true })
local completedAt = e + 290
local manor = { mapID = spot.mapID, x = spot.x, y = spot.y, subZone = "Red Rocks" }
Journey.Append(j, "questEpisodes", { questID = errand.questID, cycle = errand.cycle, title = errand.title,
    t = completedAt, state = "objectivesMet", subZone = manor.subZone }, manor)
for _, guid in ipairs({ guest, sable }) do
    ns.ChapterEvidence.Append(j, { kind = "partyQuest", state = "held", guid = guid, me = ns.ownGUID,
        questID = errand.questID, cycle = errand.cycle, t = completedAt, title = errand.title, nearby = true }, manor)
end
Journey.Touch()
ns.UI.RefreshJourneyPage(false)
Check(reader.OpenOutingAt(completedAt), "the recorded completion opens in the diary")
prose = ReadParty()
local completed = "Marlen and Sable were with me when I finished my objectives for “Tools for the Mill” at Red Rocks."
Check(prose:find(completed, 1, true), "the companion-led sentence keeps the quest, place and recorded role: " .. prose)

Journey.Append(j, "questEpisodes", { questID = errand.questID, cycle = errand.cycle, title = errand.title,
    t = e + 330, state = "turnedIn", subZone = "Bloodhoof Village" }, spot)
Journey.Touch()
ns.UI.RefreshJourneyPage(false)
prose = ReadParty()
local objectivesAt = prose:find(completed, 1, true)
local handInAt = prose:find("I turned in “Tools for the Mill” at Bloodhoof Village.", 1, true)
Check(objectivesAt and handInAt and objectivesAt < handInAt,
    "a later hand-in in the same cycle keeps the named company at the completion: " .. prose)

Section("recorded errands lead on consecutive dates with the same companion")
local firstErrand = e + T.DAY
local activeSittings = ns.Sittings.List(j)
for i, title in ipairs({ "A Letter for the Watch", "A Parcel for the Mill" }) do
    local from = firstErrand + (i - 1) * T.DAY
    activeSittings[#activeSittings + 1] = { from = from, to = from + 600 }
    j.segments[#j.segments + 1] = { kind = "stop", from = from, to = from + 600, mapID = spot.mapID,
        subZone = "Red Rocks", levelFrom = 12, levelTo = 12 }
    local close = i == 1 and from + 580 or from + 600
    ns.Sessions.New({ source = "group", startedAt = from, endedAt = from + 600, participants = {
        [alder] = { since = from, last = from + 600, seconds = 600, near = { { from, close } } },
    } })
    Journey.Append(j, "questEpisodes", { questID = 94040 + i, cycle = i, title = title, t = from + 200,
        state = "turnedIn", subZone = "Red Rocks", handInNpcID = 94050, handInNpcName = "Renn Reed" }, spot)
end
local quietCompany = firstErrand + 2 * T.DAY
activeSittings[#activeSittings + 1] = { from = quietCompany, to = quietCompany + 600 }
j.segments[#j.segments + 1] = { kind = "stop", from = quietCompany, to = quietCompany + 600, mapID = spot.mapID,
    subZone = "Red Rocks", levelFrom = 12, levelTo = 12 }
ns.Sessions.New({ source = "group", startedAt = quietCompany, endedAt = quietCompany + 600, participants = {
    [alder] = { since = quietCompany, last = quietCompany + 600, seconds = 600,
        near = { { quietCompany, quietCompany + 580 } } },
} })
j.sittings = ns.Sittings.Lines(activeSittings)
mock.now = quietCompany + 650
Journey.Touch()
ns.UI.RefreshJourneyPage(false)
local CopyOuting = dofile("tests/fixtures/WetlandsCopy.lua").Copy
for i, title in ipairs({ "A Letter for the Watch", "A Parcel for the Mill" }) do
    local at = firstErrand + (i - 1) * T.DAY + 200
    prose = CopyOuting(ns, at, false)
    Check(prose:find("I handed in “" .. title .. "”", 1, true) and not prose:find("Alder", 1, true),
        "an individual errand leads even when the companion was nearby throughout or nearly throughout: " .. prose)
    local expanded = CopyOuting(ns, at, true)
    Check(expanded:find("Alder", 1, true), "dated Details retain the observed company: " .. expanded)
end
prose = CopyOuting(ns, quietCompany + 100, false)
Check(prose:find("I was with Alder.", 1, true) and not prose:find("of the outing with", 1, true),
    "a quiet outing can still tell who was there without inferring any separation: " .. prose)

Section("two brief quest parties with a two-hour gap")
local Meetings = dofile("tests/fixtures/PartyQuestMeetings.lua")
local meetings, heldCase = Meetings.Run(".", ".", mock)
local again = "I grouped with Anwen Brook again."
local main = meetings[1].main
local firstWork = main:find("I was on “A Letter for the Watch” with Anwen Brook.", 1, true)
local reunion = main:find(again, 1, true)
local secondWork = main:find("I was on “A Parcel for the Mill” with Anwen Brook.", 1, true)
Check(firstWork and reunion and firstWork < reunion and secondWork
    and reunion < secondWork,
    "the reunion follows the first quest and leads into the second: " .. main)
local samples = heldCase.ns.ChapterEvidence.List(heldCase.journey)
Eq(#samples, 4, "two objective samples survive close to their acceptances")
Check(samples[2].step and samples[4].step and samples[2].step ~= samples[4].step,
    "each quest's objective retains its exact party observation")
local dates = Meetings.Run(".", ".", mock, "nextDay")
Check(#dates == 2 and not dates[1].main:find(again, 1, true)
    and dates[2].main:find(again, 1, true) and dates[2].main:find("A Parcel for the Mill", 1, true),
    "an earlier dated meeting can support the new day's reunion")
for _, variant in ipairs({ "continuous", "unrelated", "unmatchedKill" }) do
    local contrast = Meetings.Run(".", ".", mock, variant)
    Check(not contrast[1].main:find(again, 1, true), variant .. " lacks evidence for a new quest party")
end

Section("a party kill earns quest credit even with no shared quest-log answer")
local combatMeetings, combatCase = Meetings.Run(".", ".", mock, "combat")
local combatReading = combatMeetings[1]
local firstHelp = "Anwen Brook helped me with “A Letter for the Watch”."
local secondHelp = "Anwen Brook helped me with “A Parcel for the Mill”."
local before = combatReading.main:find(firstHelp, 1, true)
local returned = combatReading.main:find(again, 1, true)
local after = combatReading.main:find(secondHelp, 1, true)
Check(before and returned and after and before < returned and returned < after,
    "the companion earns credit at each exact progression: " .. combatReading.main)
Check(not combatReading.main:find("My party had brought down", 1, true)
    and combatReading.expanded:find("My party had brought down", 1, true), "the kill breakdown belongs in Details")
local partyNS, meetingAt = combatCase.ns, combatCase.start + 40
partyNS.Diary.Add(combatCase.companion, { quiet = true })
mock.now = mock.now + partyNS.Sittings.GAP + 320
local diary = partyNS.UI.YourDiary
diary.BookText.Settle(mock.now)
local settled, page = CopyOuting(partyNS, meetingAt, false)
Check(settled:find(again, 1, true), "settled Copy preserves the reunion")
local outing = page.recap.entries[page.open].outings[page.piece]
local edition = assert(partyNS.PublishedBook.Get(partyNS.ownGUID, partyNS.JourneyDays.OutingRef(outing)))
local evidenceCount
for _, part in ipairs(edition.parts) do
    for _, block in ipairs(part.blocks) do
        for _, claim in ipairs(block.claims or {}) do
            if claim.form == "recorded-quest-party-reunion" then evidenceCount = #claim.sources end
        end
    end
end
Eq(evidenceCount, 7, "the settled named claim binds the three roster changes, two quest steps and two companion observations")
for _, row in ipairs(partyNS.Interactions.For(combatCase.companion)) do
    if row.type == "group_leave" then
        Check(partyNS.Interactions.Remove(combatCase.companion, row), "withdraw the first observed departure")
        break
    end
end
local repaired
repaired, page = CopyOuting(partyNS, meetingAt, false)
Check(not repaired:find(again, 1, true) and repaired:find(secondHelp, 1, true),
    "factual repair withdraws the reunion and preserves the new quest activity: " .. repaired)
local rewrite = assert(diary.BookRewritePreview(page, page.recap.entries[page.open]))
Check(diary.BookRewriteAccept(rewrite), "accept a regenerated edition")
local rewritten = CopyOuting(partyNS, meetingAt, false)
Check(not rewritten:find(again, 1, true) and rewritten:find(firstHelp, 1, true)
    and rewritten:find(secondHelp, 1, true) and rewritten:find("turned it in at Greenwarden’s Grove", 1, true),
    "the rewrite preserves both quest scenes and their independent outcomes")
Check(partyNS.Characters.Forget(combatCase.companion), "forget the fictional helper")
local anonymous = CopyOuting(partyNS, meetingAt, false)
Check(not anonymous:find("Anwen Brook", 1, true) and anonymous:find("finished the objectives for “A Letter for the Watch”", 1, true)
    and anonymous:find("finished the objectives for “A Parcel for the Mill”", 1, true)
    and anonymous:find("turned it in at Greenwarden’s Grove", 1, true),
    "forgetting the helper preserves the diarist's settled quest work and outcome: " .. anonymous)

local _, heldForget = Meetings.Run(".", ".", mock)
local heldNS, heldAt = heldForget.ns, heldForget.start + 40
mock.now = mock.now + heldNS.Sittings.GAP + 320
heldNS.UI.YourDiary.BookText.Settle(mock.now)
Check(heldNS.Characters.Forget(heldForget.companion), "forget the uninked quest companion")
local heldAnonymous = CopyOuting(heldNS, heldAt, false)
Check(not heldAnonymous:find("Anwen Brook", 1, true)
    and heldAnonymous:find("I collected Sealed letter for “A Letter for the Watch”", 1, true)
    and heldAnonymous:find("I collected Sealed letter for “A Parcel for the Mill”", 1, true)
    and heldAnonymous:find("I turned in “A Parcel for the Mill”", 1, true),
    "forgetting a stranger keeps independent settled pickups and hand-ins: " .. heldAnonymous)

Section("travel company in Copy requires range evidence in each zone")
local readings = dofile("tests/fixtures/NearbyCompany.lua").Run(".", ".", mock)
Eq(#readings[1].samples, 1, "checked out-of-range distance overrides the fallback interaction check")
Eq(readings[1].samples[1].mapID, 1444, "only the confirmed zone is retained")
Eq(#readings[2].samples, 2, "interaction range can confirm proximity when distance is unavailable")
Eq(#readings[3].samples, 0, "an invisible member or one with unreadable range earns no proximity credit")
local unsupported = "I was with Bram Ash in Feralas and later in Thousand Needles."
for _, dayIndex in ipairs({ 1, 3 }) do
    local reading = readings[dayIndex]
    Check(not reading.main:find(unsupported, 1, true) and not reading.expanded:find(unsupported, 1, true),
        "Copy withheld the unsupported company claim: " .. reading.expanded)
end
Check(readings[2].main:find("I was with Bram Ash in Mulgore and later in The Barrens.", 1, true),
    "Copy tells the two recorded sightings: " .. readings[2].main)
Check(not readings[3].expanded:find("I was with Bram Ash", 1, true)
    and not readings[3].expanded:find("I spent some time with Bram Ash", 1, true),
    "unconfirmed range does not turn grouping into company: " .. readings[3].expanded)
local supported = "I was with Bram Ash in Mulgore and later in The Barrens."
Check(readings[2].settled and readings[2].settled:find(supported, 1, true), "settlement keeps the supported passage")
Check(not readings[2].repaired:find(supported, 1, true) and not readings[2].rewritten:find(supported, 1, true),
    "repair and regeneration withdraw the passage when its second sighting is retracted: " .. readings[2].rewritten)
