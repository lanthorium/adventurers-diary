local T = ...
local mock, Check, Eq = T.mock, T.Check, T.Eq
local ns = T.Boot()
local Diary, Pad = ns.UI.YourDiary, ns.UI.Pad
local start = ns.DayStart(mock.now) + 10 * 3600
local journey = ns.Journey.Begin(ns.ownGUID, start, 12, 1412)
journey.sittings = ns.Sittings.Lines({ { from = start, to = start + 600 } })
local spot = { mapID = 1412, x = 0.44, y = 0.52 }
ns.Journey.Append(journey, "finales", { t = start + 65, title = "The Lost Courier", questID = 801 }, spot)
ns.Journey.Append(journey, "finales", { t = start + 70, title = "The Quiet Watch", questID = 802 }, spot)
mock.now = start + 650
ns.UI.ShowJournal(nil, "journey")
Check(Diary.OpenOutingAt(start + 65), "open the chapter containing both events")
local page = ns.UI.JourneyPage()

local function Choice(fragment)
    for i, row in ipairs(page.items) do
        if row.storyAnchor and row.text:find(fragment, 1, true) then return row, i end
    end
end

local function Click(fragment)
    local row, index = Choice(fragment)
    Check(row, "the book offers " .. fragment)
    page.entries:Reveal(index)
    page.entries:RowOf(index):Click()
end

local function IsStory(row)
    return row.readBlock == "story" or row.readBlock and row.readBlock:match("^story:")
end

local function Tells(title)
    local account = page.readHistory and Diary.EntryItems(page.recap, page.now, page.fights) or page.items
    for _, row in ipairs(account) do
        if IsStory(row) and row.text:find(title, 1, true) then return true end
    end
end

local function Manage()
    page.dayHistory:Click()
    page.archive.tools:Click()
    for i, row in ipairs(page.items) do
        if row.memoryKey == "manage-page" then
            page.entries:Reveal(i)
            page.entries:RowOf(i):Click()
            return
        end
    end
    Check(false, "History offers the current page's tools")
end

Check(not Choice("Edit this passage"), "the reader contains no passage editor")
for i, row in ipairs(page.items) do
    if IsStory(row) then
        page.entries:Reveal(i)
        local shown = page.entries:RowOf(i)
        Check(shown and not shown.actionLine:IsShown() and not Diary.Opens(row), "prose reads as plain text")
    end
end
Manage()
Check(not Choice("Tell “"), "the alternative stories open only on request")
local measuredHeight = page.measure.GetStringHeight
function page.measure:GetStringHeight()
    local font = self.recorded.calls.SetFontObject[1]
    if font == ns.Style.FONT.reading and self:GetText():find("The Quiet Watch", 1, true) then
        return measuredHeight(self) + 32
    end
    return measuredHeight(self)
end
Click("Edit this passage")
local function Checklist()
    local keys = {}
    for _, row in ipairs(page.items) do
        if row.storyCheck then keys[#keys + 1] = row.chapterKey end
    end
    return table.concat(keys, "|")
end
local checklist = Checklist()
Check(checklist ~= "", "editing shows a checklist of the passage's stories")
local function Visibility(fragment, checked)
    local item, index = Choice(fragment)
    local row = page.entries:RowOf(index)
    Check(row and row.storyTick:IsShown() and item.storyChecked == checked, "the visibility row shows its box and state")
    return item, row.recorded.points[1].args[2]
end
Click("Tell “The Quiet Watch”")
Check(Tells("The Quiet Watch"), "the chosen story becomes the prose on the open page")
Eq(Checklist(), checklist, "choosing a story leaves the checklist open and in order")
local on, visibleY = Visibility("Hide “The Quiet Watch”", true)
Click("Hide “The Quiet Watch”")
Check(not Tells("The Quiet Watch"), "hiding immediately changes the chapter")
Eq(Checklist(), checklist, "hiding a story keeps its row in place")
local off, restoredY = Visibility("Restore “The Quiet Watch”", false)
Eq(off.height, on.height, "the same checklist row height accommodates either action")
Eq(restoredY, visibleY, "the clicked checkbox stays at the same place on screen when the prose changes height")
page.measure.GetStringHeight = measuredHeight
Click("Done")
local function Details()
    for _, row in ipairs(Diary.EntryItems(page.recap, page.now, page.fights)) do
        if row.chapterKey == "outing-details" then row.action(); return end
    end
end
local function Copy()
    local show = StaticPopup_Show
    local box = { SetMultiLine = function() end, SetFocus = function() end, HighlightText = function() end,
        SetText = function(self, words) self.words = words end }
    StaticPopup_Show = function() return { EditBox = box } end
    Diary.OutingCopyItem(page, page.recap.entries[page.open]).action()
    StaticPopup_Show = show
    return box.words
end
Details()
local hiddenEncounter
for _, row in ipairs(Diary.EntryItems(page.recap, page.now, page.fights)) do
    if row.expandedDetail and row.text == "The Quiet Watch" then
        hiddenEncounter = { ref = row.readKey:match("^encounter%-detail:(.+)$"), at = start + 70, mapID = spot.mapID }
        break
    end
end
Check(hiddenEncounter and hiddenEncounter.ref, "Details shows the hidden encounter title")
local plainDetails = Copy():match("\n\nDetails\n\n(.*)") or ""
Check(not ("\n\n" .. plainDetails .. "\n\n"):find("\n\nThe Quiet Watch\n\n", 1, true),
    "an unannotated title-only encounter stays out of the copied Details: " .. plainDetails)
local authoredNote = "My note about this |exact| encounter."
Check(ns.JournalMemories.SetEncounterNote(ns.ownGUID, hiddenEncounter, authoredNote),
    "write a note on the hidden encounter")
Check(Copy():find("The Quiet Watch\n\nYour note\n" .. authoredNote, 1, true),
    "expanded Copy keeps the note under its own encounter title")
Details()
Check(not Copy():find(authoredNote, 1, true), "collapsed Copy keeps the hidden encounter and note out of the account")
Check(ns.JournalMemories.SetEncounterNote(ns.ownGUID, hiddenEncounter, ""), "clear the fixture note")
Click("Undo hiding “The Quiet Watch”")
Check(Tells("The Quiet Watch"), "undo brings back the selected story")
Click("Edit this passage")
Click("Hide “The Quiet Watch”")
ns.InitDB()
ns.UI.RefreshJourneyPage(true)
Check(Diary.OpenOutingAt(start + 65), "reopen the saved chapter")
Check(not Tells("The Quiet Watch"), "a hidden story stays out after loading the book again")
Manage()
Click("Edit this passage")
Click("Restore “The Quiet Watch”")
Check(Tells("The Quiet Watch"), "the hidden story can be found and restored later")
Click("Done")

mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
Pad.Opened(ns.UI.JournalFrame())
local focus = Pad.Scope("yourdiary").focus
local catcher = Pad.Catcher(ns.UI.JournalFrame())
local function Press(key)
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end
local anchor = assert(Choice("Edit this passage")).chapterKey
Check(focus:Focus(anchor, "left"), "the gamepad can reach the passage editor")
Press("PAD1")
Check(focus:Focus(assert(Choice("Tell “The Lost Courier”")).chapterKey, "left"), "the gamepad can reach another story")
Press("PAD2")
Eq(focus:Current().key, anchor, "Back returns to the originating passage")
Check(Tells("The Quiet Watch"), "browsing and backing out preserves the choice")
Press("PAD1")
Check(focus:Focus(assert(Choice("Use the diary’s choice")).chapterKey, "left"), "the saved selection can be cleared")
Press("PAD1")
Eq(focus:Current().key, anchor, "clearing an action returns focus to the passage")
Check(not Choice("Use the diary’s choice") and Checklist() ~= "", "automatic selection leaves the checklist open")
local quiet = assert(Choice("Hide “The Quiet Watch”"))
Check(focus:Focus(quiet.chapterKey, "left"), "the gamepad reaches a visibility checkbox")
Press("PAD1")
Eq(focus:Current().key, quiet.chapterKey, "the gamepad stays on the checkbox after hiding its story")
Press("PAD1")
Eq(focus:Current().key, quiet.chapterKey, "the gamepad stays on the checkbox after restoring its story")

T.Section("removing the last story leaves a way to recover it")
Click("Done")
local first = Tells("The Lost Courier") and "The Lost Courier" or "The Quiet Watch"
local second = first == "The Lost Courier" and "The Quiet Watch" or "The Lost Courier"
Click("Edit this passage")
Click("Hide “" .. first .. "”")
Click("Hide “" .. second .. "”")
Check(not Tells("The Lost Courier") and not Tells("The Quiet Watch"), "the passage can have every story hidden")
Click("Restore “" .. first .. "”")
Check(Tells(first), "a hidden chapter retains its restore action")
Click("Done")
Press("PAD2")
Check(page.readHistory and not page.readHistory.manage, "Back returns to the History list")
Eq(focus:Current().key, "memory:manage-page", "Back restores focus to the management link")
Press("PAD2")
Check(Diary.ArchiveOpen(page), "Back returns from the diary tools to the archive")
Eq(focus:Current().key, "archive-tools", "Back restores focus to Diary tools")
Press("PAD2")
Check(not page.readHistory and Tells(first), "Back returns to the same chapter with the edited story")

T.Section("an invitation and later meeting establish no motive")
local nextDay = start + T.DAY
local guid = T.F.STRANGER.guid
local guest = { since = nextDay + 10, last = nextDay + 500, seconds = 490,
    near = { { nextDay + 120, nextDay + 500 } } }
ns.Characters.Observe(guid, { first = "Alda", surname = "Reed" })
local j = ns.Journey.Mine()
local sittings = ns.Sittings.List(j)
sittings[#sittings + 1] = { from = nextDay, to = nextDay + 600 }
j.sittings = ns.Sittings.Lines(sittings)
j.segments[#j.segments + 1] = { kind = "stop", from = nextDay + 100, to = nextDay + 600,
    mapID = 1413, x = 0.4, y = 0.5, seconds = 500, subZone = "The Crossroads", levelFrom = 12, levelTo = 12 }
local invite = ns.Journey.Append(j, "chapterEvidence", { t = nextDay, kind = "invite", guid = guid }, spot)
ns.Sessions.New({ source = "group", startedAt = nextDay + 10, endedAt = nextDay + 500,
    participants = { [guid] = guest } })
mock.now = nextDay + 650
ns.Journey.Touch()
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(nextDay + 120), "the reader opens the later meeting")
Check(not Tells("invited me"), "an invitation and a legacy session span cannot place the inviter at the destination")
guest.nearbyZones = { { mapID = 1413, first = nextDay + 90, last = nextDay + 120 } }
ns.Journey.Touch()
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(nextDay + 120), "the reader opens with the destination sighting recorded")
Check(Tells("invited me") and not Tells("the trip to meet them") and not Tells("It looks as though"),
    "an invite and meeting establish events even without a clue about purpose")
invite.friend = true
ns.Journey.Touch()
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(nextDay + 120), "the reader opens the meeting with the recorded friend clue")
Check(Tells("invited me") and not Tells("the trip to meet them") and not Tells("looks as though"),
    "a recorded friendship adds no motive to the observed sequence")
local entry, position = Diary.OutingAt(nextDay + 120)
local key = ns.StoryChapters.Key(entry.outings[position])
local id = ("meeting:%s:%s"):format(invite.diaryRecordID or invite.t, guid)
Check(ns.StoryChapters.Set(ns.ownGUID, key, "confirm", id), "simulate a reason the player previously confirmed")
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(nextDay + 120), "the earlier answer remains attached to the meeting")
Check(Tells("I remember making the trip"), "an existing answer reads as the player’s recollection")
Manage()
Click("Edit this passage")
local stale = assert(Choice("Clear my answer")).action
Click("Clear my answer")
Check(Tells("invited me") and not Tells("the trip to meet them"),
    "clearing the answer returns to the observed events")
ns.WipeData()
stale()
Check(not page.storyPicker and not page.storyUndo and not next(ns.db.storyChoices), "wiping discards open edits and stale actions")

T.Section("the player can confirm the outcome of a recorded resurrection cast")
local resurrectionAt = nextDay + T.DAY
local castEnd = resurrectionAt + 660
mock.now = resurrectionAt
local castRoute = ns.Journey.Begin(ns.ownGUID, resurrectionAt, 12, 1412)
castRoute.sittings = ns.Sittings.Lines({ { from = resurrectionAt, to = castEnd,
    id = ns.NewJourneyID(), entryID = ns.NewJourneyID() } })
castRoute.segments[#castRoute.segments + 1] = { kind = "stop", from = resurrectionAt, to = resurrectionAt + 330,
    mapID = spot.mapID, x = spot.x, y = spot.y, seconds = 330, levelFrom = 12, levelTo = 12 }
castRoute.segments[#castRoute.segments + 1] = { kind = "stop", from = resurrectionAt + 330, to = castEnd,
    mapID = 1413, subZone = "The Crossroads", x = spot.x, y = spot.y, seconds = 330, levelFrom = 12, levelTo = 12 }
ns.Characters.Observe(guid, { first = "Alda", surname = "Reed" })
_G.C_Spell = { GetSpellName = function(id) if id == 2006 then return "Resurrection" end end }
local cast = ns.Resurrections.Save(castRoute, guid, true, nil, 2006)
mock.now = resurrectionAt + 8
ns.Resurrections.Save(castRoute, nil, true)
mock.now = resurrectionAt + 14
local laterCast = ns.Resurrections.Save(castRoute, guid, true)
mock.now = castEnd + 2
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(resurrectionAt), "the named cast opens in the dated reader")
local castChapter = Diary.OpenPieceOf(page.recap.entries[page.open])
local castKey = ns.JourneyDays.OutingRef(castChapter)
ns.Fire("SD_WORLD_SETTLED")
Check(not ns.PublishedBook.Draft(ns.ownGUID, castKey), "maintenance leaves draft writing for later frames")
mock.clockStep = 3
mock.RunTimers()
Check(not ns.PublishedBook.Draft(ns.ownGUID, castKey), "the first slice cannot publish an unfinished draft")
mock.clockStep = 0
for _ = 1, 4 do mock.RunTimers() end
local draft = ns.PublishedBook.Draft(ns.ownGUID, castKey)
Check(draft and #draft.parts == 2, "the unconfirmed sentence and the next passage are already in a stored draft")
ns.Journey.Touch()
ns.Fire("SD_WORLD_SETTLED")
mock.clockStep = 3
mock.RunTimers()
Eq(ns.PublishedBook.Draft(ns.ownGUID, castKey), draft, "the complete previous draft remains while its replacement is being built")
ns.Journey.Touch()
mock.RunTimers()
Eq(ns.PublishedBook.Draft(ns.ownGUID, castKey), draft, "an outing change prevents committing the interrupted result")
mock.clockStep = 0
for _ = 1, 4 do mock.RunTimers() end
local replacement = ns.PublishedBook.Draft(ns.ownGUID, castKey)
Check(replacement and replacement ~= draft, "the fresh pass finishes and replaces the previous draft")
Eq(ns.PublishedBook.Signature(replacement), ns.PublishedBook.Signature(draft), "slicing preserves the complete draft and its evidence")
draft = replacement
local observed = "I cast Resurrection on Alda Reed."
local confirmed = "I resurrected Alda Reed."
Check(Tells(observed) and Copy():find(observed, 1, true), "the reader and Copy name the observed spell")
Manage()
Click("Edit this passage")
local confirmation = date("%H:%M:%S", cast.t) .. ", Confirm I resurrected Alda Reed"
local laterConfirmation = date("%H:%M:%S", laterCast.t) .. ", Confirm I resurrected Alda Reed"
Check(Choice(confirmation) and Choice(laterConfirmation), "the time distinguishes matching recipients within the same minute")
Click(confirmation)
Check(Tells(confirmed) and Copy():find(confirmed, 1, true), "the reader and Copy reflect the confirmation over the draft")
Check(Copy():find("I cast a resurrection spell.", 1, true), "the separate unnamed cast keeps its own wording")
Check(cast.recovered == nil, "the player choice keeps the captured cast record intact")
local remaining = ns.PublishedBook.Draft(ns.ownGUID, castKey)
Check(remaining and #remaining.parts == 1 and remaining.parts[1] == draft.parts[2],
    "the unrelated passage retains its saved draft")
Click("Clear resurrection confirmation for Alda Reed")
Check(Tells(observed) and not Copy():find(confirmed, 1, true), "clearing the confirmation restores the recorded cast")

mock.now = castEnd + ns.Sittings.GAP + 120
Diary.BookText.Settle(mock.now)
Check(ns.PublishedBook.Get(ns.ownGUID, castKey), "the cast has also been published")
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(resurrectionAt), "the published outing can be opened again")
Manage()
Click("Edit this passage")
local confirmRow = assert(Choice(confirmation))
Check(focus:Focus(confirmRow.chapterKey, "left"), "the controller can reach the confirmation")
Press("PAD1")
Eq(focus:Current().key, confirmRow.storyAnchor, "confirming returns focus to the original passage")
Check(Copy():find(confirmed, 1, true), "the explicit choice updates published Copy")
Click("Clear resurrection confirmation for Alda Reed")
Check(not Copy():find(confirmed, 1, true), "clearing the choice also updates published Copy")
