local T = ...
local Check, Eq, mock = T.Check, T.Eq, T.mock
local ns = T.Boot()
local Diary, Memories = ns.UI.YourDiary, ns.JournalMemories
local me = ns.ownGUID
local start = ns.DayStart(mock.now) + 10 * 3600
local route = ns.Journey.Begin(me, start, 12, 1412)
route.sittings = ns.Sittings.Lines({ { from = start, to = start + 600 } })
local where = { mapID = 1412, x = 0.44, y = 0.52 }
mock.now = start + 650

T.Section("a routine death keeps its details and can carry the player's own words")
local death = ns.Deaths.RecordOwn(start + 65, where, "world")
Check(death, "the observer recorded your death")
local encounter = { ref = "death:" .. death.id, at = death.t, mapID = death.mapID, death = true }
ns.UI.ShowJournal(nil, "journey")
Check(Diary.OpenOutingAt(death.t), "open the chapter from the durable death time")
local page = ns.UI.JourneyPage()
local function Find(predicate)
    for _, item in ipairs(page.items) do
        if predicate(item) then return item end
    end
end
Check(not Find(function(item) return item.text and item.text:find("I died", 1, true) end),
    "the ordinary death stays off the reading page")
local details = Find(function(item) return item.text == ns.L["Show details"] end)
Check(details and details.action, "the canonical death makes Details available")
details.action()
local function DeathDetails(item) return item.readKey == "encounter-detail:" .. encounter.ref end
Check(Find(DeathDetails), "the uncapped death is shown in Details")
local addNote = Find(function(item) return item.chapterKey == "encounter-note-action:" .. encounter.ref end)
Check(addNote and addNote.action, "the quiet death offers the note editor")
local popup = StaticPopup_Show
StaticPopup_Show = function(...)
    local dialog = popup(...)
    dialog.EditBox = { SetFocus = function() end, SetText = function(box, value) box.text = value end,
        GetText = function(box) return box.text end, SetMultiLine = function() end, HighlightText = function() end }
    return dialog
end
addNote.action()
mock.popups[#mock.popups].EditBox:SetText("I should have taken the other road.")
Check(mock.AnswerPopup("accept"), "save through the note action")
Eq(Memories.GetEncounterNote(me, encounter.ref).note, "I should have taken the other road.", "save once by encounter reference")
Eq(Memories.GetEncounterNote(me, encounter.ref).writtenAt, mock.now, "the text save has its own time")
mock.now = mock.now + 1
local function Authored(item) return item.readKey == "encounter-note:" .. encounter.ref end
local authored = Find(Authored)
Check(authored, "the note gives the death a spot on the reading page")
Eq(authored and authored.text, ns.L["Your note"] .. "\nI should have taken the other road.", "the note keeps the author's words")
Check(authored and select(2, authored.font:GetFont()) >= 18, "the note is as large as the surrounding story")
if authored then
    local row
    for i, item in ipairs(page.items) do
        if item == authored then
            page.entries:Reveal(i)
            row = page.entries:RowOf(i)
            break
        end
    end
    Check(row and row.noteRule and row.noteRule:IsShown(), "the note has a visible margin rule")
end
local promote = Find(function(item) return item.chapterKey == "encounter-note-card:" .. encounter.ref end)
Check(promote and promote.action, "an authored note offers to keep it as a card")
promote.action()
Eq(Memories.GetEncounterNote(me, encounter.ref).writtenAt, mock.now - 1, "keeping a card preserves the writing date")
local card = Find(Authored)
Check(card and card.noteCard, "the note becomes a card in the same chapter")
Check(card.text:find("I should have taken the other road.", 1, true), "the card keeps the author's words")
for i, item in ipairs(page.items) do
    if item == card then
        page.entries:Reveal(i)
        local row = page.entries:RowOf(i)
        Check(row.noteCard:IsShown() and not row.noteRule:IsShown(), "the rendered card has its own paper backing")
        break
    end
end
Diary.OutingCopyItem(page, page.recap.entries[page.open]).action()
Check(mock.popups[#mock.popups].EditBox:GetText():find("Your card\nI should have taken the other road.", 1, true),
    "Copy includes the card's exact authored words")
ns.SaveDB()
ns.InitDB()
ns.UI.RefreshJourneyPage(false)
Check(Find(Authored).noteCard, "the card presentation survives reopening the diary")
Eq(Memories.GetEncounterNote(me, encounter.ref).writtenAt, mock.now - 1, "the saved annotation restores its text date")
do
    local savedNote = AdventurersDiaryCharDB.data.graph.annotations.journalEncounterNotes[me][encounter.ref]
    savedNote.writtenAt = nil -- A card saved before text-save dates existed.
    local earlier = mock.now
    mock.now = earlier + ns.DAY
    ns.InitDB()
    ns.UI.RefreshJourneyPage(false)
    Check(Diary.OpenOutingAt(encounter.at), "reopen the legacy card on a later date")
    Eq(Find(Authored).text, "Your card\nI should have taken the other road.", "the legacy card claims no writing date")
    mock.now = earlier
end
local demote = Find(function(item) return item.chapterKey == "encounter-note-card:" .. encounter.ref end)
demote.action()
Check(Find(Authored) and not Find(Authored).noteCard, "the card returns to a note without deleting it")
local accented = "Příště půjdu jinudy."
Check(Memories.SetEncounterNote(me, encounter, accented), "save accented words as written")
ns.UI.RefreshJourneyPage(false)
local accentedNote = Find(Authored)
Eq(accentedNote and accentedNote.text, ns.L["Your note"] .. "\n" .. accented, "the reading page keeps the accented words")
Check(accentedNote and ns.Style.IsGoodmountain(accentedNote.font), "the reading font can show the author's accented text")
Check(Find(DeathDetails), "the death itself remains in Details")
Check(Memories.SetEncounterNote(me, encounter, ""), "delete the encounter note")
ns.UI.RefreshJourneyPage(false)
Check(not Find(Authored), "deletion restores the ordinary reading page")
Check(Find(DeathDetails), "deleting the note keeps the death")

T.Section("switching reading order follows the opened encounter and its note")
local levelAt = start + 290
mock.SetUnit("player", T.F.Like(T.F.SELF, { level = 13 }))
ns.Journey.Level(route, 13, levelAt, where)
local laterDeath = ns.Deaths.RecordOwn(levelAt + 90, where, "world")
local laterRef = "death:" .. laterDeath.id
Check(Memories.SetEncounterNote(me, { ref = encounter.ref, at = encounter.at, mapID = where.mapID, death = true },
    "The earlier encounter."), "the earlier encounter has its own note")
Check(Memories.SetEncounterNote(me, { ref = laterRef, at = laterDeath.t, mapID = where.mapID, death = true },
    "The later encounter."), "the later encounter has its own note at the same place")
local originalSittings = route.sittings
local anotherDay = ns.DayStart(start) + 86400 + 10 * 3600
route.sittings = ns.Sittings.Lines({ { from = start, to = start + 1200 }, { from = anotherDay, to = anotherDay + 1200 } })
local originalSegments = route.segments
local function Stop(at, to)
    return { kind = "stop", from = at, to = to, seconds = to - at, levelFrom = 13, levelTo = 13,
        mapID = where.mapID, x = where.x, y = where.y, subZone = "Shared Place" }
end
route.segments = { Stop(levelAt, start + 1200), Stop(anotherDay, anotherDay + 1200) }
mock.now = anotherDay + 1250
Check(Memories.SetEncounterNote(me, { ref = "fixture:next-day", at = anotherDay + 60, mapID = where.mapID },
    "A different dated entry."), "the bookmark's date has its own recorded moment")
ns.Journey.Touch()
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(laterDeath.t), "open the dated outing")
local function NoteAction(ref)
    return Find(function(item) return item.chapterKey == "encounter-note-action:" .. ref end)
end
local laterAction = NoteAction(laterRef)
Check(laterAction and laterAction.action, "the later note can be opened from the dated page")
laterAction.action()
Eq(mock.popups[#mock.popups].EditBox:GetText(), "The later encounter.", "identify the encounter from its editor")
mock.AnswerPopup("cancel")
Eq(page.order:GetText(), "Level", "the edge tab names the other reading mode")
do
    local label = page.order.label
    local original = label.GetUnboundedStringWidth
    -- The client measures Level wider than the fixture's default six pixels per letter.
    label.GetUnboundedStringWidth = function(self)
        return select(2, self:GetFont()) >= 13 and 38 or 33
    end
    Diary.Rebuild(true)
    Check(not page.order.shortened, "the wider Level label still fits the inactive edge tab")
    Eq(page.order:GetText(), "Level", "fitting the tab keeps the whole label")
    label.GetUnboundedStringWidth = original
    Diary.Rebuild(true)
end
page.order:Click()
Check(not page.daily, "the Level edge tab opens the level reader")
Eq(page.recap.entries[page.open].level, 13, "the encounter selects its own level rather than the chapter's starting level")
local levelEntry = page.recap.entries[page.open]
Check(page.piece and page.piece < #levelEntry.pieces, "the encounter belongs to an earlier level sitting: " ..
    tostring(page.piece) .. " of " .. tostring(#(levelEntry.pieces or {})))
local sittingAt = levelEntry.pieces[page.piece].from
local dateline = Find(function(item) return item.readKey == "reading-dateline" end)
Eq(dateline and dateline.text, ns.UI.JourneyText.Day(ns.DayStart(start), mock.now), "the level reader opens with the sitting's date")
local place = Find(function(item) return item.readKey == "reading-place" end)
Eq(place and place.text, "Shared Place", "the level reader gives the sitting's place its own heading")
Check(place and dateline and select(2, place.font:GetFont()) > select(2, dateline.font:GetFont()),
    "the sitting's place leads the date visually")
local levelAction = NoteAction(laterRef)
Check(levelAction and levelAction.action, "the same encounter note is editable from the level reader")
if levelAction then
    levelAction.action()
    Eq(mock.popups[#mock.popups].EditBox:GetText(), "The later encounter.", "the level editor opens the same note")
    mock.popups[#mock.popups].EditBox:SetText("Edited from the level.")
    Check(mock.AnswerPopup("accept"), "save from the level reader")
    local dated = "Edited from the level.\nNote dated " .. ns.UI.Format.DayMonth(mock.now, mock.now)
    Eq(Find(function(item) return item.readKey == "encounter-note:" .. laterRef end).text,
        "Your note\n" .. dated, "Level dates the later edit outside the player's words")
    Eq(Diary.OpenPieceOf(page.recap.entries[page.open]).from, sittingAt, "saving keeps the earlier sitting selected")
    Check(NoteAction(laterRef), "the refreshed sitting still offers the same note")
    local saved = Memories.GetEncounterNote(me, laterRef)
    mock.now = mock.now + 60
    NoteAction(laterRef).action()
    Check(mock.AnswerPopup("accept"), "accept the same words through the editor")
    Eq(Memories.GetEncounterNote(me, laterRef), saved, "saving identical text leaves the same record")
    Eq(saved.writtenAt, mock.now - 60, "the later edit keeps its original save time")
    local function Toggle()
        Find(function(item) return item.chapterKey == "encounter-note-card:" .. laterRef end).action()
    end
    Toggle()
    Eq(Find(function(item) return item.readKey == "encounter-note:" .. laterRef end).text,
        "Your card\n" .. dated, "the card shows the same dated words")
    Toggle()
end
Diary.RememberReadingEncounter(laterAction.encounter)
Check(page.dayHistory:IsShown(), "earlier entries is available while reading by level")
local levelOffset = page.entries.offset
page.dayHistory:Click()
Check(page.readHistory and not page.daily, "the index does not change the current reading order")
local function SelectNextArchiveDay()
    for _, cell in ipairs(page.archive.grid) do
        if cell:IsShown() and cell.archiveKey == "day:" .. ns.DayStart(anotherDay) then cell:Click(); return true end
    end
end
Check(SelectNextArchiveDay(), "the level reader can browse the dated archive")
page.archive.back:Click()
Eq(page.entries.offset, levelOffset, "closing earlier entries restores the exact level page position")
Check(NoteAction(laterRef), "closing earlier entries keeps the same note in view")
page.dayHistory:Click()
Check(SelectNextArchiveDay(), "choose the dated chapter from the level reader")
page.archive.continue:Click()
Check(page.daily and Find(function(item) return item.chapterKey == "related-back" end), "opening an archived date keeps a way back")
Check(Diary.ReturnToOuting(), "return from an archived date")
Check(page.archive.right:IsShown() and page.archive.selected.day == ns.DayStart(anotherDay),
    "returning restores the archive and its selected date")
page.archive.back:Click()
Check(not page.daily and NoteAction(laterRef), "returning restores the level and the same encounter note")
Eq(page.entries.offset, levelOffset, "returning from another date restores the same position")
Eq(page.readingEncounter and page.readingEncounter.encounter.ref, laterRef,
    "returning from another date restores the same selected encounter")
local longNote = ("The same path.\n"):rep(16) .. "I turned back."
local fontHeight = page.measure.GetStringHeight
page.measure.GetStringHeight = function(self)
    local large = select(2, self:GetFont()) == 20
    if self:GetText():find(longNote, 1, true) then return large and 700 or 560 end
    return fontHeight(self) + (large and 11 or 0)
end
local original = Memories.GetEncounterNote(me, laterRef).note
Check(Memories.SetEncounterNote(me, laterAction.encounter, longNote), "save a long note within the editor limit")
ns.UI.RefreshJourneyPage(false)
local noteRow
for i, item in ipairs(page.items) do
    if item.readKey == "encounter-note:" .. laterRef then
        page.entries:Reveal(i)
        noteRow = page.entries:RowOf(i)
        page.entries:SetOffset(i - 1)
        break
    end
end
Check(noteRow and noteRow.text:GetText():find("I turned back.", 1, true), "a note taller than the Level page still renders")
local atLongNote = page.entries.pos
page.entries:Wheel(-1)
Check(page.entries.pos > atLongNote, "the reader can scroll within the note")
local noteOffset = page.entries.offset
page.entries:SetPosition(atLongNote + 4)
ns.SetSetting("largeStoryText", true)
Eq(page.entries.offset, noteOffset, "changing text size keeps the same note at the top of the Level reader")
local resized = page.entries.pos
page.entries:SetOffset(noteOffset)
Check(math.abs(resized - page.entries.pos - 5) <= 1, "changing text size retains the position inside the note")
local Pad = ns.UI.Pad
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
Pad.Opened(ns.UI.JournalFrame())
local focus = Pad.Scope("yourdiary").focus
Check(focus:Focus("encounter-note:" .. laterRef, "left"), "the controller can reach the oversize Level note")
local beforePad = page.entries.pos
local catcher = Pad.Catcher(ns.UI.JournalFrame())
mock.PadPress(catcher, "PADDDOWN", true)
mock.PadPress(catcher, "PADDDOWN", false)
Check(page.entries.pos > beforePad, "the controller can scroll within the note")
mock.pad.ui = false
mock.fire("GAME_PAD_ACTIVE_CHANGED", false)
ns.SetSetting("largeStoryText", false)
page.measure.GetStringHeight = fontHeight
Check(Memories.SetEncounterNote(me, laterAction.encounter, original), "restore the original fixture note")
ns.UI.RefreshJourneyPage(false)
Check(Diary.RevealReadingEncounter(laterAction.encounter), "return to the selected encounter after the long-note check")
local bookmarkedDay = Diary.OutingAt(anotherDay + 60)
Check(bookmarkedDay and bookmarkedDay.day ~= ns.DayStart(laterDeath.t), "the bookmark targets another existing date")
local book = ns.DayReading().books[ns.diaryShared and "shared" or "separate"]
book.day = bookmarkedDay.day
Eq(page.order:GetText(), "Chapter", "the Chapter edge tab is available on the level reader")
page.order:Click()
Check(page.daily, "the Chapter edge tab returns to the chronological reader")
Eq(page.recap.entries[page.open].day, ns.DayStart(laterDeath.t), "an unrelated bookmark cannot win over the chosen encounter")
local returnedAction = NoteAction(laterRef)
Check(returnedAction and returnedAction.action, "the dated page still exposes the same encounter's note")
if returnedAction then
    returnedAction.action()
    Eq(mock.popups[#mock.popups].EditBox:GetText(), "Edited from the level.", "returning opens the same saved note")
    mock.AnswerPopup("cancel")
end
Eq(Memories.GetEncounterNote(me, encounter.ref).note, "The earlier encounter.", "the same-place encounter keeps its own note")
route.sittings = originalSittings
route.segments = originalSegments
ns.Journey.Touch()

T.Section("a quick mark captures the current moment without opening an editor")
mock.now = start + 720
mock.mapID = where.mapID
local lastPopup = #mock.popups
SlashCmdList.ADVENTURERSDIARY("mark photo")
local marks = Memories.EncounterNotes(me, mock.now, mock.now + 1)
Eq(#marks, 1, "the slash action records one new marker")
local mark = marks[1]
Check(mark.marker and not mark.note, "a new marker has a timestamp and can be annotated later")
Eq(mark.mapID, where.mapID, "the moment retains the readable map")
Eq(#mock.popups, lastPopup, "quick marking leaves the player in control")
mock.RunTimers()
Check(Diary.OpenOutingAt(mark.at), "the marked moment opens in its outing")
local function MarkAction(item) return item.chapterKey == "encounter-note-action:" .. mark.ref end
local action = Find(MarkAction)
Check(action and action.action, "the mark is visible and can be annotated")
Eq(action.text, ns.L["Add note"], "a blank marker uses the add action")
local function Copy()
    local copy = Diary.OutingCopyItem(page, page.recap.entries[page.open])
    Check(copy and copy.action, "the moment's outing can be copied")
    copy.action()
    return mock.popups[#mock.popups].EditBox:GetText() or ""
end
Check(not Copy():find("Marked at", 1, true), "a blank marker does not add prose to Copy")
action.action()
mock.popups[#mock.popups].EditBox:SetText("We turned back at the bridge.")
Check(mock.AnswerPopup("accept"), "the marked moment accepts a note later")
local saved = Memories.GetEncounterNote(me, mark.ref)
Check(saved and saved.marker and saved.note == "We turned back at the bridge.", "the note stays on the original marker")
Eq(saved.id, mark.id, "annotation keeps the marker's stable source")
Eq(saved.writtenAt, mock.now, "annotation records when the marker's text was saved")
Check(saved.photoMark, "captioning preserves the photo mark")
Check(Copy():find("We turned back at the bridge.", 1, true), "Copy includes the marker's authored note")

mock.now = mock.now + 8
AdventurersDiary_MarkMoment()
local nextMark = Memories.EncounterNotes(me, mock.now, mock.now + 1)[1]
Check(nextMark and nextMark.ref ~= mark.ref, "the key binding creates another independently editable marker")
Check(Memories.GetEncounterNote(me, mark.ref) == saved, "another mark does not replace the earlier note")
Check(Memories.SetEncounterNote(me, saved, ""), "clear the annotation without deleting the marker")
local blank = Memories.GetEncounterNote(me, mark.ref)
Check(blank and blank.id == mark.id and blank.at == mark.at and blank.photoMark and not blank.writtenAt and not blank.note,
    "clearing the words leaves the original undated photo mark")
Check(Memories.SetEncounterNote(me, blank, saved.note), "annotate the same marker again before removing it")
ns.SetSetting("keepRoute", false)
mock.now = mock.now + 8
local lastSitting = route.sittings[#route.sittings]
SlashCmdList.ADVENTURERSDIARY("mark")
local pausedMark = Memories.EncounterNotes(me, mock.now, mock.now + 1)[1]
Check(pausedMark and pausedMark.marker, "the slash action records a deliberate mark while the route is off")
Eq(route.sittings[#route.sittings], lastSitting, "the explicit mark does not extend route recording")
Check(not ns.Journey.Kept(), "marking does not turn route recording back on")
ns.SetSetting("keepRoute", true)

action = Find(MarkAction)
Check(action and action.action, "the marker remains in the original outing after another action")
action.action()
local stalePopup = mock.popups[#mock.popups]
Check(mock.AnswerPopup("alt") and mock.AnswerPopup("accept"), "the marker and its note can be removed")
Eq(Memories.GetEncounterNote(me, mark.ref), nil, "removal deletes the selected marker")
Check(Memories.GetEncounterNote(me, nextMark.ref) ~= nil, "removal leaves the other marker")
stalePopup.EditBox:SetText("Old popup should not restore this.")
StaticPopupDialogs.ADVENTURERS_DIARY_JOURNEY_NOTE.OnAccept(stalePopup, stalePopup.data)
Eq(Memories.GetEncounterNote(me, mark.ref), nil, "an old editor cannot restore a removed marker")

T.Section("a first mark without a route or a map opens a dated diary entry")
ns.SetSetting("keepRoute", false)
ns.history.journey[me] = nil
mock.now = start + 86400
mock.mapID = nil
SlashCmdList.ADVENTURERSDIARY("mark")
local first = Memories.EncounterNotes(me, mock.now, mock.now + 1)[1]
Check(first and first.marker, "a mark is available before any route exists")
Eq(ns.Journey.Mine(), nil, "the explicit mark does not create a route")
if first then
    Eq(first.mapID, nil, "the mark does not invent a map")
    Eq(first.zone, mock.zone, "the mark keeps the available zone name")
    ns.UI.RefreshJourneyPage(false)
    Check(Diary.OpenOutingAt(first.at), "the marker opens from its original time")
    Check(Find(function(item) return item.chapterKey == "encounter-note-action:" .. first.ref end),
        "the dated reading offers the original mark's editor")
end
StaticPopup_Show = popup

T.Section("a note stays beside its event when two actions tell one story")
local day = start + 3 * 86400
mock.now = day + 120
ns.SetSetting("keepRoute", true)
route = ns.Journey.Begin(me, day, 12, where.mapID)
local firstAt, secondAt = day + 30, day + 60
local firstID, secondID = "note-fixture:first", "note-fixture:second"
local noteText = "I was down to my last potion."
local sittings = ns.Sittings.List(route)
sittings[#sittings + 1] = { from = day, to = day + 90, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
route.sittings = ns.Sittings.Lines(sittings)
route.segments[#route.segments + 1] = { kind = "stop", from = day, to = day + 90, seconds = 90,
    mapID = where.mapID, x = where.x, y = where.y, subZone = "Red Rocks" }
local function JoinGroup() return true end
local function ComposeGroup(group)
    return group[1].text .. " " .. group[2].text, { group[1].claims[1], group[2].claims[1] }
end
local Text = ns.UI.JourneyText
local aid = ns.ChapterEvidence.Append(route, { kind = "test-aid", t = firstAt }, where)
local objective = ns.ChapterEvidence.Append(route, { kind = "test-objective", t = secondAt }, where)
local function Action(id, record, title, words)
    return { id = id, at = record.t, title = title, text = words, records = { record },
        join = JoinGroup, compose = ComposeGroup, priority = 60,
        claims = { Text.Narrative.Claim(record.kind, "fixture-action", record.t, words, {
            { record = record, fields = { "kind", "t", "mapID" } },
        }) } }
end
Text.RegisterLines("test-note-boundary", { at = 69, lines = function() end,
    episodes = function(entry, _, add)
        if firstAt >= entry.from and secondAt < entry.to then
            add(Text.Story(Action(firstID, aid, "Aid", "Mira healed me in the fight.")))
            add(Text.Story(Action(secondID, objective, "An objective", "I finished the quest objectives.")))
        end
    end })
Check(Memories.SetEncounterNote(me, { ref = firstID, at = firstAt, mapID = where.mapID }, noteText),
    "attach my words to the heal")
ns.Journey.Touch()
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(firstAt), "open the fight and quest together")
local beforeNote, noteRow, afterNote
local shown = {}
for i, item in ipairs(page.items) do
    shown[#shown + 1] = (item.readKey or "") .. "|" .. tostring(item.text)
    if item.text == "Mira healed me in the fight." then beforeNote = i end
    if item.readKey == "encounter-note:" .. firstID then noteRow = i end
    if item.text == "I finished the quest objectives." then afterNote = i end
end
Check(beforeNote and noteRow and afterNote and beforeNote < noteRow and noteRow < afterNote,
    "the first action owns its paragraph and note before the later action: " .. table.concat(shown, "\n"))

T.Section("a later note uses the event's position in a sealed paragraph")
local noteTarget = { ref = firstID, at = firstAt, mapID = where.mapID }
Check(Memories.SetEncounterNote(me, noteTarget, ""), "prepare the original account without the note")
mock.now = day + 90 + ns.Sittings.GAP + 120
Diary.BookText.Settle(mock.now)
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(firstAt), "read the sealed account")
local originalRow = Find(function(item)
    return item.publishedBlock and item.text == "Mira healed me in the fight. I finished the quest objectives."
end)
Check(originalRow and originalRow.publishedBlock.claimsComplete,
    "the sealed paragraph contains both actions with exact source ranges")
local originalWords = originalRow.publishedBlock.text
mock.now = ns.DayStart(mock.now) + 86400 + 45
Check(Memories.SetEncounterNote(me, noteTarget, noteText), "add my note after publication")
ns.UI.RefreshJourneyPage(false)
beforeNote, noteRow, afterNote = nil, nil, nil
for i, item in ipairs(page.items) do
    if item.text == "Mira healed me in the fight." then beforeNote = i end
    if item.readKey == "encounter-note:" .. firstID then noteRow = i end
    if item.text == "I finished the quest objectives." then afterNote = i end
end
Check(beforeNote and noteRow and afterNote and beforeNote < noteRow and noteRow < afterNote,
    "the note appears after its own sentence in the sealed reading")
Eq(originalRow.publishedBlock.text, originalWords, "displaying a new note preserves the stored paragraph")
local datedNote = noteText .. "\nNote dated " .. ns.UI.Format.DayMonth(mock.now, mock.now)
Eq(page.items[noteRow].text, "Your note\n" .. datedNote, "Date dates the annotation beside the settled event")
local aidRef, objectiveRef = ns.History.RefFor(me, aid), ns.History.RefFor(me, objective)
local aidSupport, outcomeSupport = page.items[beforeNote].publishedBlock.support, page.items[afterNote].publishedBlock.support
Check(aidSupport[aidRef] and not aidSupport[objectiveRef] and outcomeSupport[objectiveRef] and not outcomeSupport[aidRef],
    "each part links only to its own recorded action")
StaticPopup_Show = function(...)
    local dialog = popup(...)
    dialog.EditBox = { SetFocus = function() end, SetText = function(box, value) box.text = value end,
        SetMultiLine = function() end, HighlightText = function() end }
    return dialog
end
Diary.OutingCopyItem(page, page.recap.entries[page.open]).action()
local copied = mock.popups[#mock.popups].EditBox.text
Check(copied:find(datedNote, 1, true), "Copy keeps the later date outside the literal note")
StaticPopup_Show = popup
local aidAt = copied:find("Mira healed me in the fight.", 1, true)
local savedAt = copied:find(noteText, 1, true)
local outcomeAt = copied:find("I finished the quest objectives.", 1, true)
Check(aidAt and savedAt and outcomeAt and aidAt < savedAt and savedAt < outcomeAt,
    "Copy keeps the sealed action, exact note, and the later action in order")

T.Section("a sealed paragraph may end in whitespace after its final event")
local finalTarget = { ref = secondID, at = secondAt, mapID = where.mapID }
local finalNote = "I checked my pack before leaving."
Check(Memories.SetEncounterNote(me, finalTarget, finalNote), "add my note to the last action")
for _, edition in pairs(ns.PublishedBook.Editions(me)) do
    for _, part in ipairs(edition.parts) do
        for _, block in ipairs(part.blocks) do
            if block.text == originalWords then block.text = originalWords .. " " end
        end
    end
end
ns.PublishedBook.RepairApplied(me)
Check(Diary.OpenOutingAt(secondAt), "reopen the edition with trailing whitespace")
local finalActionRow, finalNoteRow
for i, item in ipairs(page.items) do
    if item.text == "I finished the quest objectives. " then finalActionRow = i end
    if item.readKey == "encounter-note:" .. secondID and item.text:find(finalNote, 1, true) then finalNoteRow = i end
end
Check(finalActionRow and finalNoteRow and finalActionRow < finalNoteRow,
    "the final sentence and its authored note stay in order")
Check(Memories.SetEncounterNote(me, finalTarget, ""), "remove the last-event fixture note")

T.Section("an older paragraph keeps its words and gives an unpositioned note its own dated anchor")
for _, edition in pairs(ns.PublishedBook.Editions(me)) do
    for _, part in ipairs(edition.parts) do
        for _, block in ipairs(part.blocks) do
            if block.text == originalWords .. " " then
                block.text = originalWords
                block.claimsComplete = nil
            end
        end
    end
end
ns.PublishedBook.RepairApplied(me)
Check(Diary.OpenOutingAt(firstAt), "reopen the older edition")
local dated = Find(function(item) return item.readKey == "encounter:" .. firstID end)
local authoredLate = Find(function(item) return item.readKey == "encounter-note:" .. firstID end)
local sealed = Find(function(item) return item.publishedBlock and item.text == originalWords end)
local older = {}
for _, item in ipairs(page.items) do older[#older + 1] = (item.readKey or "") .. "|" .. tostring(item.text) end
Check(dated and authoredLate and sealed, "the older reading keeps its paragraph and shows the note with its dated event: "
    .. table.concat(older, "\n"))

T.Section("quest notes read as dated reflections, including Copy and Archive")
do
    local postedAt = ns.DayStart(mock.now) + 2 * T.DAY + 36000
    mock.now = postedAt
    local quest = { kind = "quest", id = 99201, cycle = 1 }
    local title = "The Lantern Road"
    local words = "  Příště vezmu  dvě lucerny.\nOne for me | one for Elin.  "
    local post = Memories.AddQuestNote(me, quest, title, words)
    Check(post and post.at == postedAt, "the quest reflection is dated when posted")
    local nextPost = Memories.AddQuestNote(me, quest, title, "Leave one lantern at the bridge.")
    Check(nextPost and nextPost.ref ~= post.ref, "a second post keeps the first")
    local all = { kind = "quest", id = quest.id }
    local retry = { kind = "quest", id = quest.id, cycle = 2 }
    local otherQuest = { kind = "quest", id = 99202 }
    Eq(Memories.QuestNotes(me, all)[1], post, "all attempts include the original post")
    Eq(Memories.QuestNotes(me, quest)[2], nextPost, "notes read in posting order even in the same second")
    Eq(#Memories.QuestNotes(me, retry), 0, "a new attempt does not inherit someone else's attempt-specific note")
    Eq(#Memories.QuestNotes(me, otherQuest), 0, "a separate quest has no matching note")
    Eq(Memories.AddQuestNote(me, quest, title, "  \n "), nil, "an empty post creates no note")

    ns.UI.RefreshJourneyPage(false)
    Check(Diary.OpenOutingAt(postedAt), "a quest note has a dated reading as soon as it is posted")
    local noteRow = Find(function(item) return item.readKey == "encounter-note:" .. post.ref end)
    Eq(noteRow and noteRow.text, "Note on “" .. title .. "”\n" .. words:gsub("|", "||"),
        "the diary shows the quest title and the author's words")

    local function CopyQuestDay()
        StaticPopup_Show = function(...)
            local dialog = popup(...)
            dialog.EditBox = { SetFocus = function() end, SetText = function(box, value) box.text = value end,
                GetText = function(box) return box.text end, SetMultiLine = function() end, HighlightText = function() end }
            return dialog
        end
        local copy = Diary.OutingCopyItem(page, page.recap.entries[page.open])
        Check(copy, "the dated reading offers Copy")
        copy.action()
        local result = mock.popups[#mock.popups].EditBox:GetText()
        StaticPopup_Show = popup
        return result
    end

    local copied = CopyQuestDay()
    local first = copied:find(words, 1, true)
    local second = copied:find(nextPost.note, 1, true)
    Check(first and second and first < second, "Copy keeps exact text and posting order: " .. copied)
    local catalog = Diary.ArchiveData.Build(page.recap, me, mock.now)
    local archived = catalog.byDay[ns.DayStart(postedAt)]
    Check(archived and archived.note == nextPost.note, "the Archive recognises the day as containing authored writing")

    mock.now = postedAt + T.DAY
    Diary.BookText.Settle(mock.now)
    local revised = "Two lamps | enough for the walk back."
    Check(Memories.SetEncounterNote(me, post, revised), "an author's edit can update an older note")
    ns.SaveDB()
    ns.InitDB()
    ns.UI.RefreshJourneyPage(false)
    Check(Diary.OpenOutingAt(postedAt), "the original dated reading survives save and reload")
    post = Memories.QuestNotes(me, quest)[1]
    Eq(post.at, postedAt, "editing preserves the posting date")
    copied = CopyQuestDay()
    Check(copied:find(revised, 1, true) and not copied:find(words, 1, true) and copied:find(nextPost.note, 1, true),
        "Copy reads the edited note once from its source: " .. copied)
    Check(Memories.SetEncounterNote(me, post, ""), "an author can delete an individual post")
    Eq(#Memories.QuestNotes(me, quest), 1, "delete leaves the other quest note")
    ns.UI.RefreshJourneyPage(false)
    Check(Diary.OpenOutingAt(nextPost.at), "reopen the date from its remaining note after removing the first anchor")
    copied = CopyQuestDay()
    Check(not copied:find(revised, 1, true) and copied:find(nextPost.note, 1, true),
        "the dated Copy removes only the deleted post: " .. copied)
end
