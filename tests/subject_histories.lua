local T = ...
local mock, Check, Eq = T.mock, T.Check, T.Eq
local ns = T.Boot(true)
local Diary, owner = ns.UI.YourDiary, ns.ownGUID
local History, Subject = Diary.MemoryHistory, Diary.SubjectHistory
local day = ns.DayStart(mock.now)
local start, map, questID = day + 9 * 3600, 1436, 91001
mock.mapNames[map] = "Westfall"
local journey = ns.Journey.Begin(owner, start, 12, map)
local where = { mapID = map, zone = "Westfall", subZone = "Sentinel Hill", x = 0.55, y = 0.5 }
journey.segments = { { kind = "stop", from = start, to = start + 900, seconds = 900,
    mapID = map, subZone = where.subZone, x = where.x, y = where.y, r = 20, levelFrom = 12, levelTo = 12 } }
journey.sittings = ns.Sittings.Lines({ { from = start, to = start + 900 } })
local function Record(offset, state, cycle, title)
    return ns.Journey.Append(journey, "questEpisodes", {
        t = start + offset, state = state, cycle = cycle, title = title, questID = questID,
    }, where)
end
local first = Record(30, "accepted", 1, "A Letter Home")
local last = Record(500, "turnedIn", 1, "A Letter Home")
Record(550, "accepted", 2, "A Letter Home")
local thing = { kind = "itemCopy", id = "Item-1-0-ABC", label = "Small Brown Pouch" }
local make = ns.Workmanship.Add(journey, { kind = "craft", t = start + 60, quantity = 1,
    itemID = 4496, itemGUID = thing.id, link = "|Hitem:4496|h[Small Brown Pouch]|h", profession = "Tailoring",
}, where)
ns.Workmanship.Wear(journey, thing.id, 12, start + 90)
ns.Workmanship.Add(journey, { kind = "craft", t = start + 120, quantity = 1,
    itemID = 4496, itemGUID = "Item-1-0-DEF", name = "Small Brown Pouch", profession = "Tailoring",
}, where)
local note = "My own words |Q| remain."
local occurrence = { ref = "work:" .. make.diaryRecordID, at = start + 60, mapID = map, subZone = where.subZone }
Check(ns.JournalMemories.SetEncounterNote(owner, occurrence, note), "write an author's note")
local companion = T.F.FRIEND.guid
ns.Characters.Observe(companion, { first = "Mira", surname = "Reed" })
ns.Diary.Add(companion, { source = "test" })
ns.Interactions.Add(companion, "trade", { time = start + 165, where = where, context = { tradeId = 51 } })
mock.now = start + 1000
ns.Journey.Touch()

local quest = { kind = "quest", id = questID, cycle = 1, label = "A Letter Home" }
local data = assert(Subject.Reading(owner, quest))
Eq(#data.rows, 2, "quest history keeps two phases of the exact cycle")
Check(not data.edition and data.writable, "viewing an unwritten history leaves its manuscript empty")
local bookKey = Subject.Key(quest)
Check(not ns.PublishedBook.SubjectGet(owner, bookKey), "opening a subject does not publish it")

ns.UI.ShowJournal(nil, "journey")
Check(Diary.OpenOutingAt(start), "open an actual dated outing")
local page = ns.UI.JourneyPage()
page.dayHistory:Click()
page.archive.tools:Click()
local index
for _, item in ipairs(page.items) do
    if item.memoryKey == "subject-histories" then index = item; break end
end
Check(index and index.action(), "Histories is reachable from the reader's History menu")
local function IndexWords(key)
    for _, item in ipairs(History.View().rows.data) do
        if item.key == key then return item.words end
    end
end
local personKey = Subject.Key({ kind = "person", id = companion })
local placeKey = Subject.Key({ kind = "place", id = map })
Eq(IndexWords(personKey), "Mira Reed\nI traded with Mira Reed.", "the person's index entry recalls a recorded moment")
Eq(IndexWords(placeKey), "Westfall\nI visited Sentinel Hill.", "the place's index entry recalls a distinct recorded landmark")
local function Choose(key)
    local view = assert(History.View())
    for i, item in ipairs(view.rows.data) do
        if item.key == key then
            view.rows:Reveal(i)
            view.rows:RowOf(i):Click()
            return true
        end
    end
    return false
end
Check(Choose(personKey), "the memory preview still opens the selected person")
Eq(History.View().heading:GetText(), "Mira Reed", "the preview preserves the original destination")
History.View().back:Click()
Eq(IndexWords(personKey), "Mira Reed\nI traded with Mira Reed.", "Back restores the index with its recognition line")
Check(Choose(bookKey), "open the precise quest subject from the index")
local shortHistory = History.View()
Check(shortHistory.rows.smooth < 226 and not shortHistory.rows.bar:IsShown(),
    "a short quest history fits its rows without opening an empty scroll area")
local dates = 0
for _, row in ipairs(shortHistory.rows.data) do
    if row.date == ns.UI.Format.DayMonth(first.t, mock.now) then dates = dates + 1 end
end
Eq(dates, 1, "the two memories share one date heading")
Check(Choose("write"), "an explicit write action publishes the history")
local edition = assert(ns.PublishedBook.SubjectGet(owner, bookKey))
Eq(#edition.parts[1].blocks, 2, "the written chapter contains only the requested cycle")
Check(edition.titleClaimsComplete and edition.titleClaims[1].predicate == "heading.subject",
    "the subject title is certified from the exact quest and cycle")
Eq(edition.titleClaims[1].arguments.cycle, 1, "the title excludes the other cycle")

local show = StaticPopup_Show
StaticPopup_Show = function(...)
    local dialog = show(...)
    dialog.EditBox = {
        SetMultiLine = function(self, value) self.multi = value end,
        SetText = function(self, value) self.text = value end,
        SetFocus = function() end,
        HighlightText = function(self) self.highlighted = true end,
    }
    return dialog
end
Check(Choose("copy"), "written subject history uses the native Copy action")
local popup = mock.popups[#mock.popups]
Eq(popup.which, "ADVENTURERS_DIARY_COPY_SUBJECT", "Copy is the subject reader's native edit field")
Eq(popup.EditBox.text, Subject.Copy(Subject.Reading(owner, quest)), "display and Copy use the same edition")
Check(popup.EditBox.multi and popup.EditBox.highlighted, "Copy selects the whole reading")

local opening = edition.parts[1].blocks[1]
Check(Choose("reading:" .. opening.key), "a written paragraph opens its original occurrence")
Check(Diary.ReturnToOuting() and History.View(), "Back returns to the subject history")
last.title = "Letters for Home"
ns.Journey.Touch()
local repaired = assert(Subject.Reading(owner, quest).edition)
Eq(repaired.parts[1].blocks[1], opening, "repair keeps independent literal blocks")
Check(repaired.parts[1].blocks[2].text:find("Letters for Home", 1, true), "repair renders the corrected wording")
first.title = "A Letter for Home"
ns.Journey.Touch()
Eq(Subject.Reading(owner, quest).edition.title, "A Letter for Home", "a corrected source repairs its subject heading")
Check(not Subject.Write(owner, quest), "ordinary reading and repeated writing cannot replace the edition")
local base = assert(Subject.Reading(owner, quest).edition)
local added = Record(700, "objectivesMet", 1, "A Letter for Home")
ns.Journey.Touch()
Eq(Subject.Reading(owner, quest).edition, base, "newly observed facts leave the published prefix unchanged while browsing")
History.Refresh()
Check(Choose("write"), "the reader can explicitly continue an existing history")
local continued = assert(Subject.Reading(owner, quest).edition)
Eq(continued.parts[1], base.parts[1], "continuation retains the exact earlier part")
Eq(continued.parts[2].blocks[1].source, ns.History.Ref(added), "continuation only appends the newer evidence")

local item = assert(Subject.Reading(owner, thing))
Eq(#item.rows, 1, "the exact copy excludes same-type copies")
Check(item.rows[1].words:find("put it on later", 1, true), "exact copy keeps the observed wear")
Check(History.OpenSubject(thing), "open the exact item's history")
local function PouchRow()
    for _, row in ipairs(History.View().rows.data) do
        if row.linked and row.linked:find("|Hsditem:item:4496|h", 1, true) then return row end
    end
end
Check(PouchRow(), "the exact item's factual history links its retained item")
Check(Choose("write"), "write the item's observed history")
local writtenPouch = PouchRow()
Check(writtenPouch and writtenPouch.key:find("^reading:"), "the written history keeps its source-backed item link")
Check(not writtenPouch.words:find("|H", 1, true), "the written history keeps the original words")

local place = { kind = "place", id = map }
Check(Subject.Write(owner, place), "a place can write its own history using the same facts")
Check(Subject.Copy(Subject.Reading(owner, place)):find(note, 1, true), "authored note words survive Copy unchanged")
for _, part in ipairs(Subject.Reading(owner, place).edition.parts) do
    for _, block in ipairs(part.blocks) do
        Check(not block.text:find(note, 1, true), "the authored note never enters the preserved manuscript")
    end
end
Check(History.OpenSubject(place) and Choose("copy"), "open place Copy with the current authored note")
local noteCopy = mock.popups[#mock.popups].EditBox
Check(noteCopy.text:find(note, 1, true), "the native Copy field includes the live note")
local newNote = "My updated memory."
local previousNow = mock.now
mock.now = mock.now + ns.DAY
Check(ns.JournalMemories.SetEncounterNote(owner, occurrence, newNote), "edit the actual encounter note")
Eq(noteCopy.text, "", "editing clears the already open Copy")
Check(Choose("copy"), "open a fresh Copy after editing")
local newCopy = mock.popups[#mock.popups].EditBox
Check(newCopy.text:find(newNote, 1, true) and not newCopy.text:find(note, 1, true), "fresh Copy uses the edited note only")
Check(newCopy.text:find(newNote .. "\nNote dated " .. ns.UI.Format.DayMonth(mock.now, mock.now), 1, true),
    "place history dates the later edit beside the player's words")
mock.now = previousNow
Check(ns.JournalMemories.SetEncounterNote(owner, occurrence, ""), "delete the actual encounter note")
Eq(newCopy.text, "", "deletion clears the already open Copy")
Check(Choose("copy"), "open a fresh Copy after deleting")
local lastCopy = mock.popups[#mock.popups].EditBox.text
Check(not lastCopy:find(note, 1, true) and not lastCopy:find(newNote, 1, true), "fresh Copy cannot expose the deleted note")

ns.PublishedBook.InvalidateSource(owner, opening.source)
local afterErase = Subject.Copy(Subject.Reading(owner, quest))
Check(afterErase and not afterErase:find(opening.text, 1, true), "explicit erasure removes the dependent subject paragraph")
Eq(Subject.Reading(owner, quest).edition.title, "Quests", "erasure removes the supported heading as well")

T.Section("subject histories keep identity and attribution")
local profession = assert(Subject.Reading(owner, { kind = "profession", id = "Tailoring", label = "Tailoring" }))
Eq(#profession.rows, 2, "a profession keeps both independently made copies")
local firstTame = ns.Journey.Append(journey, "tames", { t = start + 130, npcID = 1512, beast = "a wolf", name = "Blue" }, where)
local secondTame = ns.Journey.Append(journey, "tames", { t = start + 160, npcID = 1512, beast = "a wolf" }, where)
local tame = assert(Subject.Reading(owner, { kind = "companion", id = "tame:" .. firstTame.diaryRecordID }))
Eq(#tame.rows, 1, "two tames of the same species remain individual companion histories")
Eq(tame.rows[1].words, "I tamed a wolf. I came to know it as Blue.", "the companion history remembers the verified name")
local unnamed = assert(Subject.Reading(owner, { kind = "companion", id = "tame:" .. secondTame.diaryRecordID }))
Eq(unnamed.rows[1].words, "I tamed a wolf.", "a second wolf does not borrow the first wolf's name")
local beast = { key = 1512, npcID = 1512, name = "A wolf", rank = "rare" }
ns.CreatureHistory.Record(beast, { kind = "kill", time = start + 170, me = owner }, true)
ns.CreatureHistory.Record(beast, { kind = "kill", time = start + 180, me = owner, personal = true }, true)
local creature = assert(Subject.Reading(owner, { kind = "creature", id = 1512 }))
Eq(creature.rows[#creature.rows - 1].words, "A wolf was defeated.", "an observed kill leaves credit open")
Eq(creature.rows[#creature.rows].words, "I defeated A wolf.", "only confirmed personal credit uses first person")
ns.Rares.Add(journey, "Ashfang", 9512, "rare", start + 185, where)
local rare = assert(Subject.Reading(owner, { kind = "creature", id = 9512, label = "Ashfang" }))
Eq(rare.rows[1].words, "I landed the killing blow on Ashfang.", "the history describes the same credited rare kill")
ns.Instances.New({ me = owner, startedAt = start + 200, endedAt = start + 800, instanceType = "party",
    instanceID = 777, name = "A Cave", pulls = { { id = 31, name = "The Keeper", outcome = "unknown" } },
    members = { { guid = companion, joined = start + 235 } } })
ns.Touch()
local instance = assert(Subject.Reading(owner, { kind = "instance", id = 777 }))
Eq(instance.rows[1].words, "I went to A Cave.", "instance history comes from the recorded visit")
local person = assert(Subject.Reading(owner, { kind = "person", id = companion }))
local groupWords
for _, row in ipairs(person.rows) do
    if row.at == start + 235 then groupWords = row.words end
end
Eq(groupWords, "I was in A Cave while Mira Reed was in my group.",
    "membership in a group does not place a companion inside the dungeon")
local boss = assert(Subject.Reading(owner, { kind = "creature", id = "encounter:777:31", label = "The Keeper" }))
Eq(boss.rows[1].words, "I faced The Keeper.", "a named attempt with unknown outcome never claims victory")

T.Section("long histories publish atomically")
for i = 1, 81 do
    ns.Journey.Append(journey, "questEpisodes", { t = start + 600 + i, state = "accepted", cycle = 1,
        title = "A Wide Circuit " .. i, questID = questID + 1 }, where)
end
for _ = 1, 3 do mock.RunTimers() end
local wide = { kind = "quest", id = questID + 1 }
local wideKey = Subject.Key(wide)
local active, result = true, nil
local function Active() return active end
local function Done(success) result = success end
Check(Subject.Write(owner, wide, Active, Done), "a long subject starts writing in pages")
Check(not ns.PublishedBook.SubjectGet(owner, wideKey), "a partial manuscript never becomes visible")
active = false
mock.RunTimers()
Check(not ns.PublishedBook.SubjectGet(owner, wideKey) and result == nil, "closing cancels the uncommitted write")
active = true
Check(Subject.Write(owner, wide, Active, Done), "a cancelled history can be retried")
mock.RunTimers()
Check(result, "the retry completes")
Eq(#assert(ns.PublishedBook.SubjectGet(owner, wideKey)).parts[1].blocks, 81, "all pages publish once together")

T.Section("the memoir writes a finite independent reading through History")
journey.levels[13] = { at = start + 180, mapID = map, diaryRecordID = ns.NewJourneyID() }
Check(ns.JournalMemories.SetNote(owner, day, map, "My earlier note stays exactly |as| written."), "keep a live authored anchor")
ns.Journey.Touch()
local memoir = { kind = "memoir", id = owner }
Check(History.OpenMemoir() and not Subject.Reading(owner, memoir).edition, "opening the memoir does not publish it")
Check(Choose("write"), "explicitly write the memoir from the existing history sheet")
for _ = 1, 3 do mock.RunTimers() end
local memoirFirst = assert(Subject.Reading(owner, memoir).edition)
Check(#memoirFirst.parts >= 2 and memoirFirst.parts[1].chapter, "a supported companion change divides an independent reading")
local levelClaim
for _, part in ipairs(memoirFirst.parts) do
    for _, block in ipairs(part.blocks) do
        if block.text == "I reached level 13." then
            levelClaim = block.claimsComplete and block.claims[1]
        end
    end
end
Check(levelClaim and levelClaim.predicate == "character.leveled", "the memoir binds a typed level milestone")
local levelSource = levelClaim.sources[1]
Eq(ns.History.ResolveAt(owner, levelSource.ref, levelClaim.knowledge).level, 13,
    "the claimed level resolves from the archived history posting")
Check(Choose("copy"), "the memoir takes the native Copy route")
local memoirWords = mock.popups[#mock.popups].EditBox.text
Check(memoirWords:find("I reached level 13.", 1, true), "a native sparse level appears in the memoir")
Check(memoirWords:find("My earlier note stays exactly |as| written.", 1, true), "Copy preserves the exact author's bytes")
Check(memoirWords:find("My earlier note", 1, true) < memoirWords:find("I reached level", 1, true),
    "an earlier note appears before later events")
Check(Subject.Reading(T.F.GARRICK.guid, memoir) == nil, "the memoir request cannot be re-used on a different owner")
local futureDay = day + T.DAY
mock.now = mock.now + T.DAY
Check(ns.JournalMemories.SetNote(owner, futureDay, map, "A new day’s note."), "save a note outside the memoir horizon")
Check(not Subject.Copy(Subject.Reading(owner, memoir)):find("new day’s note", 1, true), "the published horizon remains finite")
History.Refresh()
Check(Choose("write"), "continue a memoir with an authored date and no new generated facts")
for _ = 1, 3 do mock.RunTimers() end
local memoirLater = assert(Subject.Reading(owner, memoir).edition)
Eq(memoirLater.parts[1], memoirFirst.parts[1], "continuation preserves the earlier chapter object")
Check(Subject.Copy(Subject.Reading(owner, memoir)):find("new day’s note", 1, true), "the continued horizon includes the authored date")
ns.JournalMemories.SetNote(owner, day, map, "The anchor has my corrected note.")
Check(Subject.Copy(Subject.Reading(owner, memoir)):find("my corrected note", 1, true), "an edit inside the horizon updates live wording")

T.Section("copy reads all authored anchors and drillback needs an exact original")
local firstPage = Subject.Reading(owner, place)
Check(firstPage.cursor and Subject.Reading(owner, place, firstPage.cursor), "the place spans pages of recorded facts")
Eq(Subject.Copy(firstPage), Subject.Copy(Subject.Reading(owner, place, firstPage.cursor)),
    "the complete manuscript and live notes copy identically from a later page")
local lonely = ns.CreatureHistory.Record(beast, { kind = "kill", time = first.t, me = owner }, true)
local loneRef = assert(ns.History.RefFor(owner, lonely))
Eq(Subject.OpenSource(owner, loneRef, { kind = "creature", id = 1512 }), false,
    "a creature observation does not jump to an unrelated event with the same timestamp")

T.Section("enrichment does not rewrite an already true sentence")
local laterCopy = { kind = "itemCopy", id = "Item-1-0-DEF" }
Check(Subject.Write(owner, laterCopy), "publish the documented craft before observing wear")
local madeOnly = Subject.Copy(Subject.Reading(owner, laterCopy))
Check(madeOnly:find("I made Small Brown Pouch.", 1, true), "the edition prints only the supported claim")
local oldForm = ns.L["I made %s."]
ns.L["I made %s."] = "I crafted %s."
ns.Workmanship.Wear(journey, laterCopy.id, 12, mock.now)
Eq(Subject.Copy(Subject.Reading(owner, laterCopy)), madeOnly, "later use preserves literal wording even after the form changes")
ns.L["I made %s."] = oldForm

T.Section("read a deliberately kept outing from Histories")
local stories = ns.JournalMemories
local function KeptLabel()
    for _, row in ipairs(History.View().rows.data) do
        if row.key == "kept-story" then return row.words end
    end
end
Check(History.OpenIndex(), "open the native Histories sheet")
Check(not KeptLabel(), "the link is hidden until an outing is kept")
History.View().back:Click()
Check(Diary.OpenOutingAt(start), "open the outing to keep")
local keptEntry, keptIndex = Diary.OutingAt(start)
ns.JourneyDays.Prepare(page.recap, keptEntry, journey, page.ctx)
Check(stories.KeepOuting(owner, keptEntry, keptIndex), "keep the outing using the reader's original entry")
local saved = stories.Outings(owner, day)[1]
Check(saved and saved.entryRef, "the kept outing can name its exact chapter")
Check(Diary.OpenDay(page.recap.dates[futureDay].index), "open a different date before opening Histories")
Check(History.OpenIndex(), "reopen Histories after keeping the outing")
Eq(KeptLabel(), "Read a kept outing", "Histories exposes a single kept outing action")
Check(Choose("kept-story"), "open the kept story from the index")
Eq(page.recap.entries[page.open].day, day, "the link opens the outing's day")
Eq(page.piece, keptIndex, "the link opens the exact chapter")
Check(Diary.ReturnToOuting() and History.View(), "Back restores the Histories sheet")
Eq(page.recap.entries[page.open].day, futureDay, "Back restores the original date")

local pad = ns.UI.Pad
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
pad.Opened(ns.UI.JournalFrame())
local catcher = pad.Catcher(ns.UI.JournalFrame())
local function Press(key)
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end
local historyScope = pad.Scope("memoryHistory")
Check(historyScope.focus:Focus("kept-story", "pages"), "the kept outing action is controller-reachable")
Press("PAD1")
Check(not History.View() and page.piece == keptIndex, "controller A opens the same exact chapter")
Press("PAD2")
Check(History.View(), "controller Back returns to Histories")
Eq(historyScope.focus:Current().key, "kept-story", "controller Back restores the kept outing focus")
mock.pad.ui = false
mock.fire("GAME_PAD_ACTIVE_CHANGED", false)

local detachedRef = "e:999999"
stories.GetOuting(owner, day, saved.ref, saved.entryRef).entryRef = detachedRef
ns.Touch()
Check(Choose("kept-story"), "the same link opens a detached excerpt")
Eq(page.piece, 0, "a detached reference does not jump to another chapter at the same time")
local excerpt
for i, item in ipairs(page.items) do
    if item.memoryKey == "outing:" .. detachedRef .. ":heading" then excerpt = page.entries:RowOf(i); break end
end
Check(excerpt, "the preserved excerpt is revealed on its own date")
Check(Diary.ReturnToOuting() and History.View(), "Back from the excerpt returns to Histories")
Check(stories.UnkeepOuting(owner, day, saved.ref, detachedRef), "remove the kept excerpt")
History.Refresh()
Check(not KeptLabel(), "the refreshed index hides the removed shortcut")

T.Section("quest details open beside the dated history")
local oldObjective = "Take the letter to the watch commander."
ns.ChapterEvidence.Append(journey, { kind = "dialogue", t = start + 23, questID = questID,
    title = quest.label, objective = oldObjective }, where)
local originalCopy = Subject.Copy(Subject.Reading(owner, quest))
Check(History.OpenSubject(quest), "open a completed quest with an older dialogue observation")
Eq(IndexWords("quest-details"), "Quest details", "older objective text gives the history a details action")
Check(not IndexWords("quest-details:summary"), "the dated entries are readable before opening details")
Check(Choose("quest-details"), "the details action opens the retained quest wording")
Eq(IndexWords("quest-details:summary"), oldObjective, "show the objective already retained in older diaries")
Check(not IndexWords("quest-details:description"), "show only the available text")

local description = ("The watch has long waited for word from the coast. "):rep(65)
    .. "\n\nThe final instructions are here."
ns.Quests.RememberBrief(journey, questID, description, nil, { { key = "Spare Parchment", need = 3 } })
Eq(IndexWords("quest-details:objective:1"), "Spare Parchment (3 required)",
    "an open history picks up newly retained requirements")
Check(History.View().rows.bar:IsShown(), "a longer history keeps the book's scrollbar")
local lastChunk, lastIndex
for i, item in ipairs(History.View().rows.data) do
    if item.key:match("^quest%-details:description") then
        Check(item.height <= 226, "each description chunk fits in the reading area")
        lastChunk, lastIndex = item, i
    end
end
Check(lastChunk and lastChunk.key ~= "quest-details:description"
    and lastChunk.words:find("The final instructions are here.", 1, true), "the full description is reachable")
mock.pad.ui = true
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
pad.Opened(ns.UI.JournalFrame())
Check(historyScope.focus:Focus(lastChunk.key, "pages"), "the controller can reach the last description chunk")
Check(History.View().rows:RowOf(lastIndex), "the controller reveals the focused description")
Press("PAD1")
Check(History.View(), "static quest wording does not open a source or close the sheet")
Check(Choose("quest-details"), "the details can be collapsed again")
Check(not IndexWords("quest-details:description"), "collapsing returns to dated history")
Check(History.View().rows.pos == 0 and not History.View().rows.bar:IsShown(),
    "collapsing a short history brings the reader back into the fitted sheet")
Eq(Subject.Copy(Subject.Reading(owner, quest)), originalCopy, "quest reference text leaves the written history intact")

T.Section("write and revisit a note in quest details")
Check(Choose("quest-details"), "reopen the quest details")
Check(historyScope.focus:Focus("quest-note:add", "pages"), "the controller can reach Add a note")
Press("PAD1")
local questEditor = History.View()
Check(questEditor.editorSpec and questEditor.editor:GetText() == "", "A opens an empty note editor")
Press("PAD2")
Check(not History.View().editorSpec and IndexWords("quest-details:summary"), "B returns to expanded quest details")
Eq(historyScope.focus:Current().key, "quest-note:add", "B restores the note action's focus")
Press("PAD1")
questEditor.save:Click()
Check(questEditor.editorSpec, "blank input leaves the editor open for correction")
local tooLong = ("é"):rep(141)
questEditor.editor:SetValue(tooLong)
Eq(questEditor.form.count:GetText(), "282 / 280", "the editor shows the actual byte allowance while writing")
questEditor.save:Click()
Check(questEditor.editorSpec and questEditor.editor:GetText() == tooLong, "an over-limit draft remains available to shorten")
local questNoteText = "  The captain's reply.\n|Q| Take the north road.  "
questEditor.editor:SetValue(questNoteText)
Check(historyScope.focus:Focus("save", "pages"), "the controller can reach Save")
Press("PAD1")
Check(not History.View().editorSpec and IndexWords("quest-details:summary"), "saving returns to expanded quest details")
local questNotes = ns.JournalMemories.QuestNotes(owner, quest)
local questNote = questNotes[1]
Check(questNote and #questNotes == 1, "posting records one note")
Check(Diary.OutingAt(questNote.at), "saving makes the note's dated reading available behind Details")
local noteKey = "quest-note:" .. questNote.ref
Eq(IndexWords(noteKey), questNoteText:gsub("|", "||"), "quest details display the saved note as literal text")
local visibleNotes = 0
for _, item in ipairs(History.View().rows.data) do
    if item.words == IndexWords(noteKey) then visibleNotes = visibleNotes + 1 end
end
Eq(visibleNotes, 1, "expanded details show the note once")
Check(Choose(noteKey), "the note opens its editor")
Eq(History.View().editor:GetText(), questNoteText, "the editor restores the original text verbatim")
History.View().editor:SetValue("The captain sent me north.")
History.View().save:Click()
Eq(IndexWords(noteKey), "The captain sent me north.", "saving an edit replaces the displayed text")
Check(Subject.Copy(Subject.Reading(owner, quest)):find("The captain sent me north.", 1, true),
    "Copy includes the edit in the published quest history")

Check(Choose(noteKey), "return to the same editor for a longer reflection")
local longNote = ("A\n"):rep(44) .. "  End of my note."
local probe = History.View().wordsMeasure
local oneLineHeight = probe.GetStringHeight
function probe:GetStringHeight()
    local _, breaks = self:GetText():gsub("\n", "")
    return oneLineHeight(self) * (breaks + 1)
end
History.View().editor:SetValue(longNote)
History.View().save:Click()
local parts = {}
for _, item in ipairs(History.View().rows.data) do
    if item.key == noteKey or item.key:sub(1, #noteKey + 1) == noteKey .. ":" then
        parts[#parts + 1] = item.words
        Check(item.height <= History.View().rows.smooth, "a controller stop can reveal its whole piece of a long note")
        Check(historyScope.focus:Focus(item.key, "pages"), "each piece of a long note is reachable on the controller")
    end
end
Check(#parts > 1, "a long multiline note has multiple controller stops")
Eq(table.concat(parts, "\n"), longNote, "the viewport split keeps every authored line and its spacing")
probe.GetStringHeight = oneLineHeight

local otherQuest = { kind = "quest", id = questID, cycle = 2, label = quest.label }
Check(History.OpenSubject(otherQuest), "open an attempt without notes")
Check(Choose("quest-details") and IndexWords("quest-note:add"), "other attempts can post their own notes")
Check(not IndexWords(noteKey), "the note belongs to its original attempt")

Check(History.OpenSubject(quest) and Choose("quest-details") and Choose(noteKey), "reopen the saved quest note to delete it")
History.View().remove:Click()
local deletion = mock.popups[#mock.popups]
Eq(deletion.which, "ADVENTURERS_DIARY_CONFIRM", "deleting requests confirmation")
Eq(#ns.JournalMemories.QuestNotes(owner, quest), 1, "the note remains until confirmed")
mock.AnswerPopup("accept")
Check(not IndexWords(noteKey) and IndexWords("quest-note:add"), "confirming removes the note and returns to details")
Check(not Subject.Copy(Subject.Reading(owner, quest)):find("End of my note.", 1, true),
    "the removed note also leaves the written quest history")

local noBriefID = questID + 1
ns.Journey.Append(journey, "questEpisodes", { t = start + 650, state = "accepted", cycle = 1,
    title = "Watch at the Ford", questID = noBriefID }, where)
local noBrief = { kind = "quest", id = noBriefID, cycle = 1, label = "Watch at the Ford" }
Check(History.OpenSubject(noBrief), "open a quest without retained objective text")
Check(Choose("quest-details") and IndexWords("quest-note:add"), "adding a note does not require a captured quest brief")
mock.pad.ui = false
mock.fire("GAME_PAD_ACTIVE_CHANGED", false)

T.Section("a known later wear continues the story of the same copy")
local craftedAt = mock.now + 100
local wornAt = craftedAt + T.DAY
local datedCopy = { kind = "itemCopy", id = "Item-1-0-GHI", label = "Brown Linen Vest" }
local datedCraft = ns.Workmanship.Add(journey, { kind = "craft", t = craftedAt, quantity = 1,
    itemID = 2566, itemGUID = datedCopy.id, name = datedCopy.label, profession = "Tailoring",
}, where)
ns.Workmanship.Wear(journey, datedCopy.id, 13, wornAt)
mock.now = wornAt + 100
ns.Journey.Touch()
local datedWords = "I made Brown Linen Vest. I wore it on " .. ns.UI.Format.DayMonth(wornAt, craftedAt) .. "."
Eq(Subject.Reading(owner, datedCopy).rows[1].words, datedWords,
    "the exact copy's history tells the wear as a linked action on its observed date")
Check(Subject.Write(owner, datedCopy), "publish the dated item history")
local datedEdition = assert(Subject.Reading(owner, datedCopy).edition)
Check(Subject.Copy(Subject.Reading(owner, datedCopy)):find(datedWords, 1, true), "Copy carries the later date")
local datedBlock = datedEdition.parts[1].blocks[1]
Check(datedBlock.claimsComplete and datedBlock.claims[1].predicate == "item.crafted"
    and datedBlock.claims[2].predicate == "item.worn", "the two actions retain both exact-copy claims")
-- This changes the source date, so preserving the original wording would preserve a false claim.
local correctedAt = craftedAt + 2 * T.DAY
mock.now = correctedAt + 100
datedCraft.wear.t = correctedAt
ns.Journey.Revise(journey, "workmanship", datedCraft)
local correctedWords = Subject.Copy(Subject.Reading(owner, datedCopy))
Check(correctedWords and correctedWords:find("I wore it on " .. ns.UI.Format.DayMonth(correctedAt, craftedAt) .. ".", 1, true)
    and not correctedWords:find(datedWords, 1, true), "repair replaces the contradicted date")

T.Section("the memoir connects a proved retry and leaves a distinct fight separate")
local known = { id = 71, name = "Flintkeeper", start = correctedAt + 130, stop = correctedAt + 140, outcome = "failure" }
local retry = { id = 71, name = "Flintkeeper", start = correctedAt + 150, stop = correctedAt + 160, outcome = "success" }
local separate = { id = 72, name = "Emberwatch", start = correctedAt + 170, stop = correctedAt + 180, outcome = "success" }
local laterVisit = ns.Instances.New({ me = owner, startedAt = correctedAt + 120, endedAt = correctedAt + 200, instanceType = "party",
    instanceID = 778, name = "Alder Tunnels", pulls = { known, retry, separate } })
mock.now = correctedAt + 250
ns.Touch()
Check(Subject.Write(owner, memoir), "continue the memoir with an independently recorded visit")
local visitSource, visitBlock = ns.History.RefFor(owner, laterVisit)
for _, part in ipairs(Subject.Reading(owner, memoir).edition.parts) do
    for _, block in ipairs(part.blocks) do
        if block.source == visitSource then visitBlock = block; break end
    end
end
Check(visitBlock, "the memoir retains the visit link")
Eq(visitBlock.text, "I went to Alder Tunnels. The encounter with Flintkeeper ended in defeat. "
    .. "A later attempt against Flintkeeper succeeded. The encounter with Emberwatch ended in victory.",
    "the later result resolves only the matching encounter")
Check(visitBlock.claimsComplete and #visitBlock.claims == 5,
    "the linked retry binds both attempts without absorbing the independent success")

T.Section("the memoir keeps distinct defeats and repairs their count")
do
    local at = mock.now + 100
    local function Pull(from, through, outcome)
        return { id = 73, name = "Stonewatcher", start = at + from, stop = at + through, outcome = outcome }
    end
    local visit = ns.Instances.New({ me = owner, startedAt = at, endedAt = at + 100, name = "Willow Vault",
        instanceType = "party", instanceID = 779, pulls = { Pull(10, 20, "failure"), Pull(11, 21, "failure"),
            Pull(30, 40, "failure"), Pull(50, 60, "success"),
            { id = 74, name = "Ash Keeper", start = at + 70, stop = at + 80, outcome = "success" } } })
    mock.now = at + 110
    ns.History.RecordRevision(owner, visit, "visits")
    Check(Subject.Write(owner, memoir), "publish the visit in the memoir")
    local reading = Subject.Reading(owner, memoir)
    local words = Subject.Copy(reading)
    local repeated = "Two attempts against Stonewatcher ended in defeat."
    local victory = "A later attempt against Stonewatcher succeeded."
    local independent = "The encounter with Ash Keeper ended in victory."
    local opening = "I went to Willow Vault."
    local before = opening .. " " .. repeated .. " " .. victory .. " " .. independent
    Check(words:find(before, 1, true), "Copy counts both distinct attempts, excluding the overlapping record: " .. words)
    local key = ns.History.RefFor(owner, visit)
    local counted
    for _, part in ipairs(reading.edition.parts) do
        for _, block in ipairs(part.blocks) do
            if block.source == key then
                for _, claim in ipairs(block.claims or {}) do
                    if block.text:sub(claim.first, claim.last) == repeated then counted = (counted or 0) + 1 end
                end
            end
        end
    end
    Eq(counted, 2, "the count has one certified claim per distinct failure")

    table.remove(visit.pulls, 3)
    ns.History.RecordRevision(owner, visit, "visits")
    ns.TouchRelationshipEvidence()
    local repaired = Subject.Copy(Subject.Reading(owner, memoir))
    local after = opening .. " The encounter with Stonewatcher ended in defeat. " .. victory .. " " .. independent
    Check(repaired:find(after, 1, true) and not repaired:find(repeated, 1, true),
        "removing the distinct second defeat leaves the first defeat, retry and independent victory: " .. repaired)
end

T.Section("the memoir keeps ordinary practice and a changed scale of work")
local practice = mock.now + 120
local function Gather(at, name)
    return ns.Journey.Append(journey, "gathering", { t = at, gatheredAt = at, skill = "herbalism",
        outcome = "gathered", subject = name }, where)
end
local firstHerb = Gather(practice, "Peacebloom")
local anotherHerb = Gather(practice + 300, "Silverleaf")
local firstFish = ns.Workmanship.Add(journey, { kind = "fish", t = practice + 500,
    name = "Raw Brilliant Smallfish", itemID = 6291, quantity = 1 }, where)
local function Make(at, quantity)
    return ns.Workmanship.Add(journey, { kind = "craft", t = at, quantity = quantity,
        name = "Linen Pouch", itemID = 4238, profession = "Tailoring" }, where)
end
local firstPouch = Make(practice + 700, 1)
local sameDayBatch = Make(practice + 1100, 3)
local laterBatch = Make(practice + T.DAY, 4)
local biggestBatch = Make(practice + 2 * T.DAY, 8)
local repeatBatch = Make(practice + 3 * T.DAY, 8)
mock.now = practice + 3 * T.DAY + 120
ns.Journey.Touch()
Check(Subject.Write(owner, memoir), "continue the published memoir with recorded ordinary work")
local practiceReading = Subject.Reading(owner, memoir)
local practiceWords = Subject.Copy(practiceReading)
if os.getenv("DIARY_MEMOIR_COPY") then print(practiceWords) end
local blocks = {}
for _, part in ipairs(practiceReading.edition.parts) do
    for _, block in ipairs(part.blocks) do blocks[block.source] = block end
end
local function BlockFor(record) return blocks[ns.History.RefFor(owner, record)] end
Check(BlockFor(firstHerb) and not BlockFor(anotherHerb), "one source-backed gathering example represents the skill")
Check(BlockFor(firstFish), "the recorded catch represents ordinary fishing")
Check(BlockFor(firstPouch) and BlockFor(biggestBatch), "the first craft and the later larger batch remain in the memoir")
Check(not (BlockFor(sameDayBatch) or BlockFor(laterBatch) or BlockFor(repeatBatch)),
    "ordinary repetitions do not crowd the finite memoir")
local function PlainSpaces(words) return (words:gsub("\194\160", " ")) end
Check(PlainSpaces(practiceWords):find("I made eight Linen Pouches.", 1, true),
    "Copy tells what changed about the later craft")
local batchClaim = BlockFor(biggestBatch).claims[1]
Check(BlockFor(biggestBatch).claimsComplete and batchClaim.arguments.quantity == 8,
    "the selected batch is bound to the exact recorded quantity")
biggestBatch.quantity = 7
ns.Journey.Revise(journey, "workmanship", biggestBatch)
local correctedPractice = PlainSpaces(Subject.Copy(Subject.Reading(owner, memoir)))
Check(correctedPractice:find("I made seven Linen Pouches.", 1, true)
    and not correctedPractice:find("I made eight Linen Pouches.", 1, true),
    "a correction repairs the stated quantity in the saved reading")
Check(correctedPractice:find("I caught Raw Brilliant Smallfish.", 1, true),
    "the independent published catch remains literal")

T.Section("the memoir tells the same exact equipment change once")
do
    local day = ns.DayStart(mock.now) + T.DAY
    local function CraftAndEquip(item, itemID, copy, wornCopy, wearAt, changedAt)
        local craft = ns.Workmanship.Add(journey, { kind = "craft", t = day + 100, quantity = 1,
            name = item, itemID = itemID, itemGUID = copy }, where)
        ns.Workmanship.Wear(journey, copy, 13, wearAt)
        local change = ns.Journey.Append(journey, "upgrades", { t = changedAt,
            name = item, itemID = itemID, itemGUID = wornCopy }, where)
        return craft, change
    end
    local craft, change = CraftAndEquip("Hearth Blade", 10001, "Item-1-0-A001", "Item-1-0-A001", day + 150, day + 150)
    CraftAndEquip("Faded Cloak", 10002, "Item-1-0-A002", "Item-1-0-A003", day + 200, day + 200)
    CraftAndEquip("Sunlit Blade", 10003, "Item-1-0-A004", "Item-1-0-A004", day + 250, day + 300)
    local laterCraftAt, laterWearAt = day + 400, day + T.DAY + 400
    ns.Workmanship.Add(journey, { kind = "craft", t = laterCraftAt, quantity = 1,
        name = "Copper Talisman", itemID = 10004, itemGUID = "Item-1-0-A005" }, where)
    ns.Workmanship.Wear(journey, "Item-1-0-A005", 13, laterWearAt)
    ns.Journey.Append(journey, "upgrades", { t = laterWearAt,
        name = "Copper Talisman", itemID = 10004, itemGUID = "Item-1-0-A005" }, where)
    mock.now = laterWearAt + 100
    ns.Journey.Touch()

    Check(Subject.Write(owner, memoir), "continue the published memoir with the evidence-equivalent and contrasting changes")
    local reading = Subject.Reading(owner, memoir)
    local copied = Subject.Copy(reading)
    local made, wore = copied:find("I made Hearth Blade.", 1, true), copied:find("I put on Hearth Blade.", 1, true)
    Check(made and wore and made < wore and not copied:find("I made Hearth Blade and put it on later.", 1, true),
        "Copy keeps the crafting and the exact equipment change without telling the same wear twice")
    Check(copied:find("I made Copper Talisman.", 1, true) and copied:find("I put on Copper Talisman.", 1, true)
        and not copied:find("I wore it on " .. ns.UI.Format.DayMonth(laterWearAt, laterCraftAt) .. ".", 1, true),
        "Copy gives a cross-date wear its own dated observation once")
    for _, item in ipairs({ "Faded Cloak", "Sunlit Blade" }) do
        Check(copied:find("I made " .. item .. " and put it on later.", 1, true)
            and copied:find("I put on " .. item .. ".", 1, true),
            "a different copy or a different observed time does not displace the craft's wear evidence")
    end
    local refs = {}
    for _, part in ipairs(reading.edition.parts) do
        for _, block in ipairs(part.blocks) do refs[block.source] = block end
    end
    local madeBlock, wornBlock = refs[ns.History.RefFor(owner, craft)], refs[ns.History.RefFor(owner, change)]
    Check(madeBlock and madeBlock.claimsComplete and #madeBlock.claims == 1
        and madeBlock.claims[1].predicate == "item.crafted", "crafting retains its original source proof")
    Check(wornBlock and wornBlock.claimsComplete and wornBlock.claims[1].predicate == "item.worn",
        "the separate equipment change is certified by its own source")

    ns.PublishedBook.InvalidateSource(owner, madeBlock.source, true)
    local afterCorrection = Subject.Copy(Subject.Reading(owner, memoir))
    Check(afterCorrection:find("I put on Hearth Blade.", 1, true) and not afterCorrection:find("I made Hearth Blade", 1, true),
        "erasing the craft leaves the independently supported published wear")
end

T.Section("the memoir recalls separately dated transfers of exact crafted copies")
local function ExactTransfers()
    ns.WipeData()
    local finish = ns.DayStart(mock.now) + 36000
    local old = finish - (ns.BufferDays() + 2) * T.DAY
    local recent = finish - 2 * T.DAY
    local route = ns.Journey.Begin(owner, old - T.DAY, 13, map)
    local function Stop(at)
        return { kind = "stop", from = at - 25, to = at + 120, seconds = 145, mapID = map,
            subZone = where.subZone, x = where.x, y = where.y, r = 20, levelFrom = 13, levelTo = 13,
            diaryRecordID = ns.NewJourneyID() }
    end
    route.segments = { Stop(old), Stop(recent) }
    local blade = "|Hitem:2848|h[Copper Blade]|h"
    local function Handoff(at, serial, name, outgoing, kept)
        local guid = ("Player-1-%08X"):format(0xf100 + serial)
        local copy = ("Item-1-0-%04X"):format(0xf200 + serial)
        ns.Characters.Observe(guid, { first = name })
        if kept then ns.Diary.Add(guid, { source = "test" }) end
        local craft = ns.Workmanship.Add(route, { kind = "craft", t = at - T.DAY, itemID = 2848,
            itemGUID = copy, link = blade, quantity = 1 }, where)
        local leg = { slot = 1, itemID = 2848, itemGUID = outgoing or copy, link = blade, count = 1 }
        local trade = ns.Interactions.Add(guid, "trade", { time = at, session = false, where = where,
            context = { tradeId = 500 + serial, given = { leg } } })
        ns.Workmanship.Transfer(route, copy, guid, trade, 1)
        return craft, trade, guid
    end
    local _, firstTrade, firstPerson = Handoff(old, 1, "Alder Moss")
    local secondCraft, secondTrade = Handoff(recent, 2, "Bram Ash", nil, true)
    secondTrade.context.given[2] = { slot = 2, itemID = 2848, itemGUID = "Item-1-0-FFEF", link = blade, count = 1 }
    local _, thirdTrade, thirdPerson = Handoff(recent + 10, 3, "Cora Reed", nil, true)
    Handoff(recent + 20, 4, "Dara Vale", "Item-1-0-FFFF")
    mock.now = finish
    ns.Journey.Touch()

    local function PlainTrade(name)
        return "I gave " .. name .. " the Copper Blade I’d made yesterday."
    end
    local firstWords = PlainTrade("Alder Moss")
    local secondWords = PlainTrade("Bram Ash")
    local thirdWords = PlainTrade("Cora Reed")
    local function Copy() return Subject.Copy(Subject.Reading(owner, memoir)) end
    Check(Subject.Write(owner, memoir), "publish the memoir through its normal writer")
    local copied = Copy()
    if os.getenv("DIARY_MEMOIR_COPY") then print(copied) end
    local a, b, c = copied:find(firstWords, 1, true), copied:find(secondWords, 1, true), copied:find(thirdWords, 1, true)
    Check(a and b and c and a < b and b < c,
        "Copy keeps the still-retained old handoff and two distinct same-product transfers in order: " .. copied)
    Check(copied:find("I traded with Dara Vale.", 1, true) and not copied:find("I gave Dara Vale", 1, true),
        "the identical link of a different copy supports only the ordinary trade")
    Check(not copied:find("I traded with Bram Ash.", 1, true) and not copied:find("I traded with Cora Reed.", 1, true),
        "the exact handoff supplies the trade's one account")
    local oldRef = ns.History.Ref(firstTrade, "interactions", firstPerson)
    local query = ns.History.Query(owner, { domain = "interactions", checkpoint = false })
    for _, row in ipairs(query.rows) do Check(row.ref ~= oldRef, "ordinary History keeps its existing age gate") end
    Check(not ns.History.Version(owner, oldRef), "the unkept receipt stays outside the durable archive")

    local function Evidence(trade)
        local leg = ns.History.TradeLineRef(trade, "given", 1)
        for _, line in ipairs(Subject.Lines(Subject.Reading(owner, memoir))) do
            if line.source == leg then return line.block end
        end
    end
    local proof = Evidence(secondTrade)
    Check(proof and proof.claimsComplete and proof.claims[2].predicate == "item.transferred",
        "the kept trade binds the exact receipt and separately supported origin")
    Check(ns.PublishedBook.SubjectGet(owner, "memoir").parts[1].blocks[1].text:find("I made Copper Blade.", 1, true),
        "the earlier craft is its own passage")

    ns.UI.ShowJournal(nil, "journey")
    local reader = ns.UI.JourneyPage()
    local diaryDate, diaryPiece = Diary.OutingAt(recent + 10)
    Check(diaryDate and diaryPiece, "the two later trades have a dated outing")
    local target = assert(ns.JourneyDays.OutingRef(diaryDate.outings[diaryPiece]))
    Check(not ns.PublishedBook.Get(owner, target), "the exact source can lead to an unsealed outing")
    local reveal, revealRow = reader.entries.Reveal
    reader.entries.Reveal = function(self, index)
        revealRow = reader.items[index]
        return reveal(self, index)
    end
    local function Jump(trade, words)
        local ref = ns.History.TradeLineRef(trade, "given", 1)
        Check(History.OpenMemoir() and Choose("reading:" .. ref), "click the exact Memoir transfer")
        Check(not History.View(), "a supported transfer opens the dated reader")
        Eq(reader.recap.entries[reader.open].day, ns.DayStart(trade.time), "open the transfer date")
        Check(revealRow and Diary.PlainOutingText(revealRow.text):find(words, 1, true),
            "reveal the paragraph carrying this exact receipt")
        local at, paragraph = revealRow.readAt, revealRow.readBlock
        Check(Diary.ReturnToOuting() and History.View(), "Back restores Memoir")
        return at, paragraph
    end
    Jump(firstTrade, firstWords)
    local secondAt, secondParagraph = Jump(secondTrade, secondWords)
    local thirdAt, thirdParagraph = Jump(thirdTrade, thirdWords)
    Check(secondAt == thirdAt and secondParagraph ~= thirdParagraph,
        "two similar transfers in one passage scroll to different paragraphs")

    local thirdRef = ns.History.TradeLineRef(thirdTrade, "given", 1)
    local keyToRestore = "reading:" .. thirdRef
    mock.pad.ui = true
    mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
    pad.Opened(ns.UI.JournalFrame())
    local scope = pad.Scope("memoryHistory")
    Check(scope.focus:Focus(keyToRestore, "pages"), "focus the source row with the controller")
    Press("PAD1")
    Check(pad.Menu.IsOpen() and pad.Top().focus:Current().element.text == "Read the source",
        "the existing item menu offers the exact source first")
    Press("PAD1")
    Check(not History.View(), "selecting Read the source opens the dated reader")
    Eq(pad.Scope("yourdiary").focus:Current().key, ("passage:%s:%s"):format(thirdAt, thirdParagraph),
        "controller focus lands on the exact prose row")
    Press("PAD2")
    Check(History.View() and scope.focus:Current().key == keyToRestore,
        "controller Back restores the source row in Memoir")
    mock.pad.ui = false
    mock.fire("GAME_PAD_ACTIVE_CHANGED", false)

    reader.entries.Reveal = reveal
    local sibling = ns.History.TradeLineRef(secondTrade, "given", 2)
    Check(ns.History.Resolve(owner, sibling) and not Subject.OpenSource(owner, sibling, memoir),
        "the sibling receipt cannot borrow the exact copy's target")
    local secondRef = ns.History.TradeLineRef(secondTrade, "given", 1)
    local destination = assert(Diary.SourceDestination(owner, secondRef, ns.History.Resolve(owner, secondRef)))
    local key = ns.StoryChapters.Key(diaryDate.outings[diaryPiece])
    local story = assert(secondParagraph:match("^story:(.+)$"))
    Check(ns.StoryChapters.Set(owner, key, "hide", story), "hide the exact story")
    Check(not Diary.OpenOutingDestination(destination), "a saved jump cannot reveal a story after it is hidden")
    Check(ns.StoryChapters.Set(owner, key, "restore", story), "restore the exact story")
    Check(Diary.OpenOutingDestination(destination), "the restored source opens again")
    local proposal = Diary.BookRewritePreview(reader, reader.recap.entries[reader.open])
    Check(proposal and Diary.BookRewriteAccept(proposal) and ns.PublishedBook.Get(owner, target),
        "publish the target through the dated reader's existing review")
    Check(Subject.OpenSource(owner, secondRef, memoir), "the exact source still opens its published paragraph")

    local nextTrade = finish + T.DAY / 2
    local _, nextReceipt = Handoff(nextTrade, 5, "Fenn Grove")
    mock.now = nextTrade + 1
    ns.Journey.Touch()
    Check(Subject.Reading(owner, memoir).writable and Subject.Write(owner, memoir),
        "continue the published memoir with a transfer whose craft is before its earlier horizon")
    local continued = Copy()
    local d, e = continued:find(thirdWords, 1, true), continued:find(PlainTrade("Fenn Grove"), 1, true)
    Check(d and e and d < e and not continued:find(thirdWords, d + 1, true),
        "the continuation appends the transfer once at its own date")

    firstTrade.context.given[1].itemGUID = "Item-1-0-eeee"
    ns.TouchSeen()
    local corrected = Copy()
    Check(not corrected:find(firstWords, 1, true) and corrected:find(secondWords, 1, true)
        and corrected:find("I made Copper Blade.", 1, true),
        "correcting an aged receipt removes just the unsupported link")
    ns.PublishedBook.InvalidateSource(owner, ns.History.TradeLineRef(secondTrade, "given", 1), true)
    local erased = Copy()
    Check(not erased:find(secondWords, 1, true) and erased:find(thirdWords, 1, true)
        and not ns.Upgrades.ItemStory(route, secondCraft).trade,
        "erasing the exact leg removes its linkage from both readers and preserves the independent transfer")
    Check(not Subject.OpenSource(owner, ns.History.TradeLineRef(secondTrade, "given", 1), memoir),
        "an erased exact receipt cannot jump to the remaining outing")
    ns.PublishedBook.InvalidateSource(owner, ns.History.Ref(nextReceipt, "interactions"), true)
    Check(not Copy():find(PlainTrade("Fenn Grove"), 1, true) and Copy():find(thirdWords, 1, true),
        "erasing the transaction removes its outgoing leg without touching a separate handoff")
    ns.Characters.Forget(thirdPerson)
    Check(not Copy():find(thirdWords, 1, true) and Copy():find("I made Copper Blade.", 1, true),
        "forgetting the recipient takes the named transfer out of published Copy and leaves the craft")
end
ExactTransfers()
