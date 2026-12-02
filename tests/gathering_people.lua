local T = ...
local mock, F, Check, Eq, Section = T.mock, T.F, T.Check, T.Eq, T.Section
local ns = T.Boot()
local G, J = ns.Gathering, ns.Journey
local miner, other = F.STRANGER.guid, F.FRIEND.guid
ns.Characters.Observe(miner, { first = "Nera", surname = "Reed" })
ns.Characters.Observe(other, { first = "Alder", surname = "Moss" })
mock.mapID, mock.zone, mock.subZone = 1412, "Mulgore", "Red Rocks"
mock.position, mock.world = { x = 0.45, y = 0.55 }, { x = 450, y = 550, inst = 1 }
mock.fire("PLAYER_ENTERING_WORLD")
local j, start = J.Mine(), mock.now
ERR_CHEST_IN_USE = "Occupied."

local function See(guid)
    ns.Sightings.Record(guid, { source = "unit" }, ns.Where(), mock.now)
end

local function Block(suffix)
    mock.now = mock.now + 5
    local node = "GameObject-0-10-0-22-1731-" .. suffix
    local cast = "mine-" .. suffix
    mock.SetUnit("softinteract", { name = { "Tin Vein" }, guid = node })
    mock.fire("UNIT_SPELLCAST_SENT", "player", "Tin Vein", cast, 2576)
    mock.fire("UNIT_SPELLCAST_FAILED", "player", cast, 2576)
    mock.fire("UI_ERROR_MESSAGE", nil, ERR_CHEST_IN_USE)
    return node, G.List(j)[#G.List(j)]
end

local function Stories(from)
    local scope = ns.JourneyRecap.Gather(j, from or start, mock.now + 1, {}, nil, true)
    return ns.UI.JourneyText.PlanOuting(scope, j).stories[scope]
end

local function Competition(from)
    for _, story in ipairs(Stories(from)) do
        if story.id and story.id:match("^gathering%-competition:") then return story end
    end
end

Section("a sighting suggests a name for explicit attribution")
See(miner)
local first, record = Block("01")
local second, secondRecord = Block("02")
local candidates = G.ContestCandidates(record, first)
Check(#candidates == 1 and candidates[1].guid == miner, "the nearby person is offered")
Check(not G.SetContestPlayer(record, first, other), "a different person was accepted without sighting evidence")
Check(not Competition().text:find("Nera", 1, true), "sightings automatically named the miner")
Check(G.SetContestPlayer(record, first, miner), "the eyewitness attribution was saved")
Check(Competition().text:find("Nera Reed", 1, true), "the observed miner was not named")
Eq(#G.EncountersWith(j, miner), 1, "one confirmation claimed multiple spawns")
Check(G.SetContestPlayer(secondRecord, second, miner), "the second spawn was independently confirmed")
mock.now = mock.now + 8
mock.SetUnit("softinteract", { name = { "Tin Vein" }, guid = "GameObject-0-10-0-22-1731-99" })
mock.fire("UNIT_SPELLCAST_SENT", "player", "Tin Vein", "own-later-vein", 2576)
mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "own-later-vein", 2576)
local repeatStory = Competition()
Check(repeatStory.text:find("Nera Reed", 1, true) and repeatStory.text:find("first too", 1, true),
    "the second confirmed vein did not extend the same miner's story")
Check(repeatStory.text:find("A little later, I mined Tin Vein.", 1, true),
    "the later verified harvest closes the story at the same place")
local localHarvest = repeatStory.records[1]
local harvestPlace = localHarvest.subZone
localHarvest.subZone = "Bloodhoof Village"
Check(not Competition().text:find("I mined Tin Vein.", 1, true),
    "an independent harvest at a different stop must not resolve the competition")
localHarvest.subZone = harvestPlace
Eq(#G.EncountersWith(j, miner), 2, "the person has two distinct linked spawns")
local recorded = ns.History.ResolveAt(ns.ownGUID, ns.History.Ref(record), ns.HistoryRevisions.Current(ns.ownGUID))
Check(recorded and recorded.record.contests[first].reason == "busy", "a retained revision lost the blocked node's outcome")
Eq(G.Details({ skill = "mining", contests = { [first] = { at = start } } }), nil,
    "an older revision without a reason can still be read")

Section("the outing links the miner and each vein through the rendered page")
j.segments[#j.segments + 1] = J.Pack({ kind = "stop", from = start, to = mock.now,
    mapID = mock.mapID, x = mock.position.x, y = mock.position.y, r = 20, seconds = mock.now - start,
    subZone = mock.subZone, levelFrom = 18, levelTo = 18 })
j.sittings = ns.Sittings.Lines({ { from = start, to = mock.now } })
J.Touch()
ns.UI.ShowJournal(nil, "journey")
Check(ns.UI.YourDiary.OpenOutingAt(start), "the named gathering outing opens")
local page = ns.UI.JourneyPage()
local name, details
for _, row in ipairs(page.items) do
    for _, person in ipairs(row.readingPeople or {}) do
        if person.guid == miner then name = person end
    end
    if row.chapterKey == "outing-details" then details = row.action end
end
Check(name and details, "the story links to the person and has expandable Details")
details()
local link, edit
for _, row in ipairs(page.items) do
    local key = row.chapterKey or ""
    if key:match("^gathering%-node:") and key:sub(-#second) == second then link = row.action end
    if key:match("^gathering%-witness:") and key:sub(-#second) == second then edit = row.action end
end
Check(link and edit, "the exact second vein has map and correction links")
Check(link() and page.mode == "full" and G.Card.View():IsShown(), "the Details link opens the vein on its map")
local placed = ns.UI.YourDiary.MomentsOf(ns.UI.YourDiary.OpenPieceOf(page.recap.entries[page.open]))
local found
for _, moment in ipairs(placed) do
    if moment.contestNode == second then found = moment end
end
Check(found, "the linked node has a distinct map mark")
Check(G.SetContestPlayer(secondRecord, second, nil), "the attribution can be removed")
Eq(#G.EncountersWith(j, miner), 1, "clearing the name removed its reciprocal link")

Section("a personal mark records who finished first without a cast")
mock.now = mock.now + ns.DAY
local nextDay = mock.now
See(miner)
Check(ns.JournalMemories.MarkMoment(), "the player can mark a moment without a cast")
local marker = ns.JournalMemories.EncounterNotes(ns.ownGUID, nextDay, nextDay + 1)[1]
Check(marker and marker.marker, "the personal mark was saved")
ns.UI.RefreshJourneyPage(false)
Check(ns.UI.YourDiary.OpenOutingAt(nextDay), "the marked outing can be read without a cast or road segment")
local report, openDetails
for _, row in ipairs(page.items) do
    if row.chapterKey == "outing-details" then openDetails = row.action end
end
Check(openDetails, "a personal mark can expose its Details")
openDetails()
for _, row in ipairs(page.items) do
    if row.chapterKey == "gathering-report:" .. marker.ref then report = row.action end
end
Check(report and report() and G.Card.View():IsShown(), "the mark offers the witnessed-gathering picker")
local witnessed, node = G.ReportContest(marker, "mining", miner)
Check(witnessed and node and G.ContestEntries(witnessed)[1].guid == miner, "the named witnessed vein was saved")
local repeated = Competition(nextDay)
Check(repeated and repeated.text:find("Nera Reed", 1, true) and repeated.relatedAt == record.contests[first].at,
    "the new outing linked back to the earlier confirmed encounter")
local before = #G.EncountersWith(j, miner)
Check(G.ReportContest(marker, "mining", miner), "the same mark can be reopened")
Eq(#G.EncountersWith(j, miner), before, "reporting the same mark created a second vein")
Check(G.SetContestPlayer(witnessed, node, nil), "the moment's attribution can be cleared")
Check(G.CanReportContest(marker) and not G.ContestForMarker(marker), "a cleared report is offered by the personal mark again")
local restored = G.ReportContest(marker, "mining", miner)
Eq(restored, witnessed, "reporting again reused the original witnessed gathering")

Section("visible suggestions belong to the blocked node")
ns.SightingCapture.SetEnabled(true)
mock.SetUnit("nameplate1", F.Like(F.FRIEND, { name = { "Alder", "Moss" } }))
mock.now = mock.now + 120
local lateNode, lateRec = Block("03")
mock.SetUnit("nameplate1", nil)
mock.now = mock.now + 45
local lateChoices = G.ContestCandidates(lateRec, lateNode)
Check(#lateChoices == 1 and lateChoices[1].guid == other,
    "a visible player remained a suggestion after they and the immediate window had gone")
ns.Sightings.DeleteAll()
Eq(#G.ContestCandidates(lateRec, lateNode), 0, "deleting sightings cleared suggestions that had not been chosen")

Section("forgetting a person clears surviving links")
ns.ForgetEverywhere(miner)
Eq(#G.EncountersWith(j, miner), 0, "the person is still linked after forgetting")
Check(not record.contests[first].guid, "the blocked node retained the forgotten identity")

Section("the later mine at another stop stays in expanded Copy")
mock.Reset()
ns = T.Boot()
J = ns.Journey
ns.Characters.Observe(other, { first = "Alder", surname = "Moss" })
local day = ns.DayStart(mock.now) + 10 * 3600
j = J.Begin(ns.ownGUID, day - ns.DAY, 18, 1412)
local redRocks = { mapID = 1412, x = 0.44, y = 0.52, subZone = "Red Rocks" }
local village = { mapID = 1412, x = 0.49, y = 0.60, subZone = "Bloodhoof Village" }
local function Stop(at, seconds, where)
    return { kind = "stop", from = at, to = at + seconds, seconds = seconds, mapID = where.mapID,
        x = where.x, y = where.y, subZone = where.subZone, levelFrom = 18, levelTo = 18 }
end
j.segments = { Stop(day, 150, redRocks), Stop(day + 160, 190, village) }
j.sittings = ns.Sittings.Lines({ { from = day, to = day + 350, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() } })
local node = "GameObject-0-10-0-22-1731-0011"
J.Append(j, "gathering", { t = day + 95, last = day + 95, skill = "mining", subject = "Tin Vein",
    attempts = 1, taps = 0, outcome = "interrupted", subZone = redRocks.subZone, contests = {
        [node] = { at = day + 95, reason = "busy", guid = other, mapID = redRocks.mapID, subZone = redRocks.subZone },
    } }, redRocks)
J.Append(j, "gathering", { t = day + 228, last = day + 228, gatheredAt = day + 228, skill = "mining",
    subject = "Tin Vein", attempts = 1, taps = 1, outcome = "gathered", subZone = village.subZone }, village)
mock.now = day + 355
J.Touch()
ns.UI.ShowJournal(nil, "journey")
local diary = ns.UI.YourDiary
Check(diary.OpenOutingAt(day + 95), "open the later outing at the contested vein")
page = ns.UI.JourneyPage()
local popup = StaticPopup_Show
StaticPopup_Show = function(...)
    local dialog = popup(...)
    dialog.EditBox = { SetFocus = function() end, SetMultiLine = function() end, HighlightText = function() end,
        SetText = function(box, words) box.text = words end }
    return dialog
end
local function Copy()
    assert(diary.OutingCopyItem(page, page.recap.entries[page.open])).action()
    return mock.popups[#mock.popups].EditBox.text
end
local main = Copy()
Check(main:find("I tried to mine a vein while Alder Moss was working it.", 1, true), "the witnessed event leads the mining account: " .. main)
Check(not main:find("I mined Tin Vein", 1, true), "the main passage cannot use a different place to close the first event")
for _, row in ipairs(page.items) do
    if row.chapterKey == "outing-details" then row.action(); break end
end
local expanded = Copy()
StaticPopup_Show = popup
local _, count = expanded:gsub("I mined Tin Vein at Bloodhoof Village%.", "")
Eq(count, 1, "expanded Copy keeps the independent result at the observed stop: " .. expanded)
