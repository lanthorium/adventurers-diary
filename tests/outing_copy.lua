local T = ...
local mock, Eq, Check = T.mock, T.Eq, T.Check
local ns = T.Boot()
local day = ns.DayStart(mock.now)
local start = day + 9 * 3600
local map = 1412
local journey = ns.Journey.Begin(ns.ownGUID, start, 10, map)
journey.segments = { { kind = "stop", from = start, to = start + 600, seconds = 600,
    mapID = map, subZone = "Red Rocks", x = 0.44, y = 0.54, r = 20, act = { questsIn = 1 },
    levelFrom = 10, levelTo = 10 } }
journey.sittings = ns.Sittings.Lines({ { from = start, to = start + 600,
    id = ns.NewJourneyID(), entryID = ns.NewJourneyID() } })
mock.now = start + 650
ns.Journey.Touch()
ns.UI.ShowJournal(nil, "journey")
Check(ns.UI.YourDiary.OpenOutingAt(start), "open the retained outing")
local page = ns.UI.JourneyPage()
local ref = ns.JournalMemories.OutingRef(page.recap.dates[day], page.piece)
Check(ns.JournalMemories.SetOutingNote(ns.ownGUID, day, ref, "The trail looked like |Q|."), "save a note")
ns.UI.RefreshJourneyPage(false)

local original = StaticPopup_Show
StaticPopup_Show = function(...)
    local dialog = original(...)
    dialog.EditBox = {
        SetMultiLine = function(self, on) self.multiline = on end,
        SetText = function(self, text) self.text = text end,
        SetFocus = function() end,
        HighlightText = function(self) self.selected = true end,
    }
    return dialog
end
local function CopyAction(key)
    for _, item in ipairs(page.items) do
        if item.memoryKey == (key or "copy-outing") then return item.action end
    end
end

Check(not CopyAction(), "the reader has no copy control")
page.dayHistory:Click()
page.archive.tools:Click()
for i, item in ipairs(page.items) do
    if item.memoryKey == "manage-page" then
        page.entries:Reveal(i)
        page.entries:RowOf(i):Click()
        break
    end
end
local action = CopyAction()
Check(action, "the History management view offers the copy action")
action()
local popup = mock.popups[#mock.popups]
Eq(popup.which, "ADVENTURERS_DIARY_COPY_OUTING", "select the account in one native text field")
Check(popup.EditBox.multiline and popup.EditBox.selected, "the multiline account is selected")
Check(popup.EditBox.text:find("Red Rocks", 1, true), "the copied text includes the displayed account")
Check(popup.EditBox.text:find("The trail looked like |Q|.", 1, true), "literal author text stays readable")
Check(not popup.EditBox.text:find("|H", 1, true), "no link metadata is copied")

local letterAction = CopyAction("copy-outing-letter")
Check(letterAction, "History offers a letter draft for the selected outing")
letterAction()
local letter = mock.popups[#mock.popups]
local body = popup.EditBox.text:match("^.-\n\n(.*)$")
local dateline = ns.UI.Format.ShortDate(day, true) .. ", Red Rocks"
Eq(letter.EditBox.text, dateline .. "\n\nDear …,\n\n" .. body .. "\n\nUntil next time,",
    "the letter uses the same reading and author's note between an editable opening and closing")
Eq(letter.args[1], "Draft a letter from this outing", "the native popup reflects the chosen action")
Check(letter.EditBox.multiline and letter.EditBox.selected, "the native field selects the editable letter")

do
    local Pad = ns.UI.Pad
    mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
    mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
    local book = ns.UI.JournalFrame()
    Pad.Opened(book)
    local catcher = Pad.Catcher(book)
    Check(Pad.Scope("yourdiary").focus:Focus("memory:copy-outing-letter", "left"),
        "the controller can focus the letter action in History")
    mock.PadPress(catcher, "PAD1", true)
    mock.PadPress(catcher, "PAD1", false)
    local fromPad = mock.popups[#mock.popups]
    Check(fromPad ~= letter and fromPad.EditBox.text == letter.EditBox.text,
        "the controller opens the same letter draft")
    mock.pad.ui = false
    mock.fire("GAME_PAD_ACTIVE_CHANGED", false)
end

local before = #mock.popups
local previous = ns.JourneyDays.OutingRef(page.recap.entries[page.open].outings[page.piece])
journey.sittings = ns.Sittings.Lines({ { from = start, to = start + 600,
    id = ns.NewJourneyID(), entryID = ns.NewJourneyID() } })
ns.Journey.Touch()
ns.UI.RefreshJourneyPage(false)
Check(ns.UI.YourDiary.OpenOutingAt(start), "a replacement chapter begins at the same time")
Check(ns.JourneyDays.OutingRef(page.recap.entries[page.open].outings[page.piece]) ~= previous,
    "the replacement has a different canonical identity")
action()
letterAction()
Eq(#mock.popups, before, "the old Copy action cannot select a replacement chapter at the same time")
ns.WipeData()
action()
letterAction()
Eq(#mock.popups, before, "a stale action cannot reopen a wiped account")

T.Section("a quiet fire and two independent moments in complete Copy")
local quiet, busy = start + T.DAY, start + 2 * T.DAY
local westfall = { mapID = 1436, zone = "Westfall", subZone = "Sentinel Hill", x = 0.54, y = 0.51 }
mock.now = busy + 1700
ns.Characters.Observe(T.F.STRANGER.guid, { first = "Alder", surname = "Moss" })
ns.Characters.Observe(T.F.FRIEND.guid, { first = "Mira", surname = "Reed" })
local outing = ns.Journey.Begin(ns.ownGUID, quiet, 10, westfall.mapID)
local function Stop(at, seconds)
    return { kind = "stop", from = at, to = at + seconds, seconds = seconds, mapID = westfall.mapID,
        subZone = westfall.subZone, x = westfall.x, y = westfall.y, r = 20, levelFrom = 10, levelTo = 10 }
end
outing.segments = { Stop(quiet, 160), Stop(busy, 1680) }
outing.sittings = ns.Sittings.Lines({ { from = quiet, to = quiet + 160 }, { from = busy, to = busy + 1680 } })
local fire = ns.Campfire.Add(outing, quiet + 95, westfall)
ns.Campfire.Add(outing, busy + 95, westfall)
local opponent = T.F.STRANGER.guid
local prior = ns.Journey.Append(outing, "duels", { t = busy + 185, ended = busy + 209, guid = opponent,
    lost = 1, last = "lost", subZone = westfall.subZone }, westfall)
ns.Journey.Append(outing, "duels", { t = busy + 1265, ended = busy + 1289, guid = opponent,
    won = 1, last = "won", subZone = westfall.subZone }, westfall)
local link = "|Hitem:4496|h[Small Brown Pouch]|h"
local item = ns.Workmanship.Add(outing, { t = busy + 1470, kind = "craft", itemID = 4496, name = "Small Brown Pouch",
    quantity = 1, itemGUID = "Item-1-0-97", link = link }, westfall)
local recipient = T.F.FRIEND.guid
local trade = ns.Interactions.Add(recipient, "trade", { time = busy + 1535, where = westfall,
    context = { tradeId = 97, given = { { name = item.name, link = link, count = 1, slot = 1,
        itemGUID = item.itemGUID } } } })
ns.Workmanship.Transfer(outing, item.itemGUID, recipient, trade, 1)
ns.Journey.Touch()

local function CopyBody(at)
    ns.UI.ShowJournal(nil, "journey")
    ns.UI.RefreshJourneyPage(false)
    Check(ns.UI.YourDiary.OpenOutingAt(at), "open the test outing")
    local data = assert(ns.UI.YourDiary.OutingCopyItem(page, page.recap.entries[page.open]))
    data.action()
    return mock.popups[#mock.popups].EditBox.text:match("^.-\n\n(.*)$")
end

Eq(CopyBody(quiet), "I rested by a campfire at Sentinel Hill.", "a recorded fire carries the complete quiet reading")
fire.subZone = westfall.zone
ns.Journey.Touch()
Eq(CopyBody(quiet), "I rested by a campfire in Westfall.", "a repeated zone label keeps zone grammar")
local madeAndTraded = "I gave Mira Reed the Small Brown Pouch I’d made at Sentinel Hill."
Eq(CopyBody(busy), "I lost a duel to Alder and won the rematch.\n\n" .. madeAndTraded,
    "the automatic copy keeps the exact rematch and craft-to-trade as separate paragraphs")
do
    local index
    for i, row in ipairs(page.items) do
        if row.text == madeAndTraded then index = i; break end
    end
    Check(index, "find the item in the dated reading")
    page.entries:Reveal(index)
    local row = page.entries:RowOf(index)
    Check(row.text:GetText():find("|Hsditem:item:4496|h", 1, true), "the crafted pouch is linked in the actual diary row")
    row.scripts.OnHyperlinkEnter(row, "sditem:item:4496", "Small Brown Pouch")
    Eq(GameTooltip.link, "item:4496", "the tooltip opens the recorded item")
    row.scripts.OnHyperlinkLeave(row)

    local Pad, book = ns.UI.Pad, ns.UI.JournalFrame()
    mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
    mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
    Pad.Opened(book)
    local catcher = Pad.Catcher(book)
    local function Press(key) mock.PadPress(catcher, key, true); mock.PadPress(catcher, key, false) end
    local focus, key = Pad.Scope("yourdiary").focus, page.items[index].readKey
    Check(focus:Focus(key, "left"), "the controller can focus the item passage")
    GameTooltip.link = nil
    Press("PAD1")
    Eq(GameTooltip.link, "item:4496", "the controller opens the same item tooltip")
    Check(GameTooltip.shown, "the item tooltip remains open")
    Press("PAD2")
    Check(not GameTooltip.shown and focus:Current().key == key, "Back closes the tooltip and stays on the passage")
    mock.pad.ui = false
    mock.fire("GAME_PAD_ACTIVE_CHANGED", false)
end
ns.Campfire.Add(outing, busy + 1289, { mapID = westfall.mapID, zone = westfall.zone, subZone = "Saldean’s Farm" })
ns.Campfire.Add(outing, busy + 1350, westfall)
ns.Campfire.Add(outing, busy + 1410, westfall)
ns.Journey.Touch()
Eq(CopyBody(busy), "I lost a duel to Alder and won the rematch.\n\n"
    .. "I rested by a campfire at Sentinel Hill.\n\n" .. madeAndTraded,
    "only the first quiet rest between two distinct stories joins the account")
prior.lost = 2
ns.Journey.Touch()
Eq(CopyBody(busy), madeAndTraded, "an aggregate gives no reversal story and a rest before a lone story stays in Details")

T.Section("an exact-copy trade recalls the previous day and keeps an ordinary trade independent")
C_Item = setmetatable({ GetItemMaxStackSizeByID = function() return 1 end }, { __index = C_Item })
local madeDay, soldDay = start + 3 * T.DAY, start + 4 * T.DAY
outing.segments[#outing.segments + 1] = Stop(madeDay, 180)
outing.segments[#outing.segments + 1] = Stop(soldDay, 180)
outing.sittings = ns.Sittings.Lines({ { from = quiet, to = quiet + 160 }, { from = busy, to = busy + 1680 },
    { from = madeDay, to = madeDay + 180 }, { from = soldDay, to = soldDay + 180 } })
mock.now = soldDay + 185
local secondPouch = ns.Workmanship.Add(outing, { t = madeDay + 60, kind = "craft", itemID = 4496,
    recipeID = 6686, name = item.name, quantity = 1, itemGUID = "Item-1-0-98", link = link }, westfall)
ns.Journey.Touch()
local originalCraft = CopyBody(madeDay)
Eq(originalCraft, "I made a Small Brown Pouch at Sentinel Hill.", "the copy states the craft plainly")
local independent = ns.Interactions.Add(recipient, "trade", { time = soldDay + 60, where = westfall,
    context = { tradeId = 98, given = { { name = item.name, link = link, count = 1, slot = 1 } } } })
ns.Journey.Touch()
Eq(CopyBody(soldDay), "I gave a Small Brown Pouch to Mira Reed.", "an unlinked one-way transfer stands on its own")
independent.context.given[1].itemGUID = secondPouch.itemGUID
ns.Workmanship.Transfer(outing, secondPouch.itemGUID, recipient, independent, 1)
Eq(CopyBody(soldDay), "I gave Mira Reed the Small Brown Pouch I’d made yesterday.",
    "the actual linked copy gets one trade-led callback")
Eq(CopyBody(madeDay), originalCraft, "the subsequent transfer does not alter the prior dated copy")

T.Section("a dated account gives two directed deeds room on a busy questing day")
local packedDay = soldDay + T.DAY
mock.now = packedDay + 2840
local camp = Stop(packedDay, 1150)
camp.act = { combat = 35 }
local road = Stop(packedDay + 1150, 1650)
road.act = { questsIn = 3 }
outing.segments[#outing.segments + 1] = camp
outing.segments[#outing.segments + 1] = road
local sittings = ns.Sittings.List(outing)
sittings[#sittings + 1] = { from = packedDay, to = packedDay + 2800 }
outing.sittings = ns.Sittings.Lines(sittings)
local firstActor, secondActor, threatened = opponent, T.F.PUG.guid, recipient
ns.Characters.Observe(secondActor, { first = "Bram", surname = "Ash" })
local fight = ns.Journey.Append(outing, "combatEncounters", { t = packedDay + 120, started = packedDay + 120,
    ended = packedDay + 162, result = "left", subZone = westfall.subZone }, westfall)
local secondDeed = { action = "kill", actor = secondActor, recipient = threatened,
    name = "River Guard", rank = "elite", grouped = true, at = packedDay + 150 }
ns.CombatStories.AddAid(fight, {
    { action = "kill", recipient = threatened, name = "River Stalker", rank = "elite",
        grouped = true, at = packedDay + 125 },
    { action = "kill", actor = firstActor, recipient = threatened,
        name = "River Scout", rank = "elite", grouped = true, at = packedDay + 130 },
    { action = "kill", recipient = threatened, name = "River Lookout", rank = "elite",
        grouped = true, at = packedDay + 140 },
    secondDeed,
})
ns.Journey.Append(outing, "badPulls", { t = fight.ended, started = fight.started, outcome = "observed",
    encounter = fight.diaryRecordID, name = "River Scout", added = 1 }, westfall)
ns.Journey.Append(outing, "questEpisodes", { t = packedDay + 154, questID = 97001, cycle = 1,
    title = "Across the Reed Beds", state = "objectivesMet", encounter = fight.diaryRecordID }, westfall)
local handIns, retainedTurnIns = {}, {}
for i, title in ipairs({ "Across the Reed Beds", "The Ferryman", "River Stones", "Water from the Hill" }) do
    local at = i == 1 and packedDay + 200 or packedDay + 1300 + i * 20
    retainedTurnIns[i] = ns.Journey.Append(outing, "questEpisodes", { t = at, questID = 97000 + i, cycle = i,
        title = title, state = "turnedIn" }, westfall)
    handIns[#handIns + 1] = { t = at, questID = 97000 + i, participants = { [threatened] = "nearby" } }
end
ns.Sessions.New({ source = "group", startedAt = packedDay, endedAt = packedDay + 2500,
    participants = { [threatened] = { since = packedDay, last = packedDay + 2500, seconds = 2500 } },
    questTurnIns = handIns })
ns.Journey.Touch()
local focused = "I was fighting when a River Scout went for Mira Reed. Alder Moss brought it down. "
    .. "Later, Bram Ash brought down a River Guard when it went for Mira. "
    .. "I finished the objectives for “Across the Reed Beds” during that fight and turned it in later."
local grouped = "I handed in several other quests along the way."
Eq(CopyBody(packedDay), focused .. "\n\n" .. grouped,
    "main Copy tells both deeds and their quest, and groups routine hand-ins across passages")
retainedTurnIns[1].moneyReward = 850
ns.Journey.Revise(outing, "questEpisodes", retainedTurnIns[1])
Eq(CopyBody(packedDay), focused .. " My reward was 8s 50c.\n\n" .. grouped,
    "Copy keeps the fighters' credit and describes the player's reward in first person")
retainedTurnIns[1].moneyReward = nil
ns.Journey.Revise(outing, "questEpisodes", retainedTurnIns[1])
CopyBody(packedDay)
do
    local Diary, Pad = ns.UI.YourDiary, ns.UI.Pad
    local index, passage
    for i, item in ipairs(page.items) do
        if item.text and item.text:find("Across the Reed Beds", 1, true) then
            index, passage = i, item
            break
        end
    end
    Check(passage, "the outing prints the named quest")
    local note = page.items[index + 1]
    Check(not (note and note.chapterKey and note.chapterKey:match("^encounter%-note%-action:")),
        "the scene reads without a blank note prompt after it")
    local companion = {}
    Diary.HighlightMarginReading(companion, firstActor, {}, { { record = retainedTurnIns[1] } })
    page.entries:Reveal(index)
    local row = page.entries:RowOf(index)
    Check(row.readingMark:IsShown(), "the named companion's recorded quest marks the matching passage")
    Diary.HighlightMarginReading(companion, firstActor, {}, { { record = {} } })
    Check(not row.readingMark:IsShown(), "another source cannot mark the passage through the shared name alone")
    Diary.ClearMarginReading(companion)
    Check(row.text:GetText():find("|Hsdquest:97001|h", 1, true), "the printed quest title is a link")
    ns.Quests.RememberBrief(outing, 97001, "The ferryman waits beyond the reeds." .. (" Listen for the bell."):rep(32))
    row.scripts.OnHyperlinkEnter(row, "sdquest:97001")
    Check(GameTooltip.shown, "hovering the quest shows a tooltip")
    Eq(GameTooltip.text, "Across the Reed Beds", "the tooltip uses the linked quest's recorded title")
    local description = GameTooltip.lines[1][1]
    Check(description:find("^The ferryman waits beyond the reeds%.") and description:sub(-3) == "…",
        "a short excerpt gives context when no objectives were kept")
    Check(GameTooltip.lines[1][5], "long quest context wraps in the tooltip")
    Eq(#GameTooltip.lines, 1, "a description without objectives has no divider or heading")
    Check(not Diary.MemoryHistory.View(), "hover leaves the diary reading open")
    row.scripts.OnHyperlinkEnter(row, "sdquest:97002")
    Check(not GameTooltip.shown, "a quest link without support in this row cannot leave a tooltip")
    row.scripts.OnHyperlinkClick(row, "sdquest:97002")
    Check(not Diary.MemoryHistory.View(), "another quest ID cannot open from this passage")
    row.scripts.OnHyperlinkEnter(row, "sdquest:97001")
    row.scripts.OnHyperlinkClick(row, "sdquest:97001", "Across the Reed Beds")
    local history = Diary.MemoryHistory.View()
    Check(not GameTooltip.shown, "opening quest history puts away the hover tooltip")
    Eq(history and history.heading:GetText(), "Across the Reed Beds", "the link opens the recorded quest history")
    Check(history and #history.rows.data >= 1, "the quest sheet contains recorded activity")
    history.back:Click()
    Eq(page.items[index].readKey, passage.readKey, "closing history leaves the outing passage in place")

    mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
    mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
    local journal = ns.UI.JournalFrame()
    Pad.Opened(journal)
    local catcher = Pad.Catcher(journal)
    local function Press(key) mock.PadPress(catcher, key, true); mock.PadPress(catcher, key, false) end
    local focus = Pad.Scope("yourdiary").focus
    Check(focus:Focus(passage.readKey, "left"), "the controller can focus the linked quest passage")
    Press("PAD1")
    Eq(Pad.Top(), Pad.Scope("memoryHistory"), "A opens the same quest history")
    Press("PAD2")
    Eq(focus:Current().key, passage.readKey, "B returns to the quest passage")
    mock.pad.ui = false
    mock.fire("GAME_PAD_ACTIVE_CHANGED", false)
end
for _, row in ipairs(page.items) do
    if row.chapterKey == "outing-details" then row.action(); break end
end
Check(page.outingDetails ~= nil, "the focused account has details")
local expandedCopy = assert(ns.UI.YourDiary.OutingCopyItem(page, page.recap.entries[page.open]))
expandedCopy.action()
local expanded = mock.popups[#mock.popups].EditBox.text
Check(expanded:find("I brought down a River Lookout with Mira Reed in the party.", 1, true)
    and expanded:find("Mira Reed was nearby for the hand-in of “Across the Reed Beds”.", 1, true)
    and expanded:find("I turned in “Water from the Hill”.", 1, true), "expanded Copy keeps individual deeds and turn-ins")
for _, row in ipairs(page.items) do
    if row.chapterKey == "outing-details" then row.action(); break end
end
local originalHandInMap = retainedTurnIns[1].mapID
retainedTurnIns[1].mapID, retainedTurnIns[1].subZone = westfall.mapID, "Moonbrook"
ns.Journey.Touch()
local locatedOutcome = CopyBody(packedDay)
Check(locatedOutcome:find("turned it in at Moonbrook.", 1, true) and locatedOutcome:find("River Guard", 1, true),
    "the recorded hand-in location survives the linked fight account")
retainedTurnIns[1].mapID, retainedTurnIns[1].subZone = originalHandInMap, nil
ns.Journey.Touch()

secondDeed.recipient = firstActor
ns.Journey.Touch()
local separate = CopyBody(packedDay)
Check(not separate:find(grouped, 1, true)
    and not separate:find("Later, Bram Ash brought down a River Guard when it went for Mira.", 1, true),
    "different threatened people cannot trigger the combined account")

secondDeed.recipient = threatened
ns.CombatStories.AddAid(fight, { { actor = firstActor, recipient = threatened, action = "heal",
    substantial = true, at = packedDay + 128 } })
local withHealing = CopyBody(packedDay)
Check(withHealing:find("Alder Moss healed Mira Reed.", 1, true)
    and withHealing:find("Later, Bram Ash brought down a River Guard when it went for Mira.", 1, true)
    and withHealing:find(grouped, 1, true), "an earlier significant deed remains before the paired scene")

T.Section("routine hand-ins respect the place, witnesses, and attached writing")
retainedTurnIns[3].mapID, retainedTurnIns[3].subZone = westfall.mapID, "Moonbrook"
ns.Journey.Touch()
local differentPlace = CopyBody(packedDay)
Check(not differentPlace:find(grouped, 1, true) and differentPlace:find("River Stones", 1, true),
    "a distinct hand-in place breaks the routine run")
retainedTurnIns[3].subZone = nil
ns.Journey.Touch()
handIns[3].participants[threatened] = nil
ns.Touch()
local differentWitness = CopyBody(packedDay)
Check(not differentWitness:find(grouped, 1, true) and differentWitness:find("The Ferryman", 1, true)
    and differentWitness:find("Water from the Hill", 1, true), "changed participation breaks the routine run")
handIns[3].participants[threatened] = "nearby"
ns.Touch()
local noted = { at = retainedTurnIns[3].t, ref = "quest:97003:3" }
Check(ns.JournalMemories.SetEncounterNote(ns.ownGUID, noted, "The ferry bell was ringing."), "attach the player's words")
local withNote = CopyBody(packedDay)
Check(not withNote:find(grouped, 1, true) and withNote:find("River Stones", 1, true)
    and withNote:find("The ferry bell was ringing.", 1, true), "an authored hand-in stays visible in Copy")
do
    local function Details()
        for _, row in ipairs(page.items) do
            if row.chapterKey == "outing-details" then return row end
        end
    end
    local function Offers()
        local count, refs = 0, {}
        for _, row in ipairs(page.items) do
            if row.chapterKey and row.chapterKey:find("^encounter%-note%-action:") and row.action
                and row.text:find("Across the Reed Beds", 1, true) then
                count = count + 1
                refs[row.encounter.ref] = true
            end
        end
        return count, refs
    end
    if Details().text == ns.L["Hide details"] then Details().action() end
    Eq(Offers(), 0, "unwritten note prompts stay out of the prose")
    Eq(Details().text, ns.L["Notes and details"], "the entry tells the reader where to add a note")
    Details().action()
    local count, refs = Offers()
    local first = next(refs)
    Check(count == 2 and first and next(refs, first), "Details keeps both distinct note actions available")
    local deferred
    for _, row in ipairs(page.items) do
        if row.encounter and refs[row.encounter.ref] and row.action and row.text:match("^%d") then
            deferred = row.encounter
        end
    end
    Check(deferred, "the extra note action shows the encounter's recorded time")
    Details().action()
    Check(ns.UI.YourDiary.RevealReadingEncounter(deferred), "the exact deferred note can be followed")
    Check(Offers() == 2 and Details().text == ns.L["Hide details"], "following the deferred note opens its action in Details")
    Details().action()
end
ns.JournalMemories.SetEncounterNote(ns.ownGUID, noted, "")

for i, quest in ipairs({ { 97101, "A Bell for the Ferry" }, { 97102, "Storm Glass" }, { 97101, "A Bell for the Ferry" } }) do
    ns.ChapterEvidence.Append(outing, { kind = "partyQuest", state = "acceptedShare", t = packedDay + 2200 + i * 30,
        questID = quest[1], title = quest[2], guid = threatened }, westfall)
end
ns.Journey.Touch()
Check(CopyBody(packedDay):find("I shared “A Bell for the Ferry” and “Storm Glass” with Mira Reed, who took them on.", 1, true),
    "an acceptance observed twice does not erase the other named quest from the shared reading")

T.Section("a correction to observed company reaches settled Copy")
local companyDay = packedDay + T.DAY
local excursion = Stop(companyDay, 180)
excursion.diaryRecordID = ns.NewJourneyID()
outing.segments[#outing.segments + 1] = excursion
sittings[#sittings + 1] = { from = companyDay, to = companyDay + 180 }
outing.sittings = ns.Sittings.Lines(sittings)
local source = ns.Sessions.New({ source = "group", startedAt = companyDay, endedAt = companyDay + 180,
    participants = { [secondActor] = { since = companyDay, last = companyDay + 180, seconds = 180,
        near = { { companyDay + 10, companyDay + 150 } } } } })
mock.now = companyDay + 180 + ns.Sittings.GAP + 120
ns.Journey.Touch()
ns.UI.YourDiary.BookText.Settle(mock.now)
local account = CopyBody(companyDay)
Check(account:find("I spent some time with Bram Ash.", 1, true), "Copy prints the observed company")
local key = ns.JourneyDays.OutingRef(page.recap.entries[page.open].outings[page.piece])
local edition = assert(ns.PublishedBook.Get(ns.ownGUID, key), "the company outing is settled")
local supported
for _, part in ipairs(edition.parts) do
    for _, block in ipairs(part.blocks) do
        if block.key == "company" then supported = block.support["s:" .. source.id] ~= nil end
    end
end
Check(supported, "the company paragraph depends on its canonical session")
source.participants[secondActor].near = {}
ns.Touch()
local corrected = CopyBody(companyDay)
Check(not corrected:find("Bram Ash", 1, true) and corrected:find("Sentinel Hill", 1, true),
    "the contradicted company is removed while unrelated setting stays literal")

T.Section("expanded facts have their own archived claim versions and Copy invalidation")
local detailsDay = companyDay + T.DAY
local detailStop = Stop(detailsDay, 600)
detailStop.diaryRecordID = ns.NewJourneyID()
outing.segments[#outing.segments + 1] = detailStop
ns.Journey.RecordRevision(outing, detailStop, "route")
sittings[#sittings + 1] = { from = detailsDay, to = detailsDay + 600 }
outing.sittings = ns.Sittings.Lines(sittings)
local detailFire = ns.Campfire.Add(outing, detailsDay + 100, westfall)
ns.Journey.Append(outing, "questEpisodes", { t = detailsDay + 40, kind = "accepted", state = "accepted",
    questID = 17901, cycle = 1, title = "A Lantern in the Marsh", subZone = westfall.subZone }, westfall)
ns.Journey.Append(outing, "finales", { t = detailsDay + 360, title = "A Lantern in the Marsh",
    questID = 17901, n = 2, level = 10, subZone = westfall.subZone }, westfall)
mock.now = detailsDay + 600 + ns.Sittings.GAP + 120
ns.Journey.Touch()
ns.UI.YourDiary.BookText.Settle(mock.now)
local oldWords = "I rested by a campfire at Sentinel Hill."
local correctedWords = "I rested by a campfire in Westfall."
local collapsed = CopyBody(detailsDay)
local collapsedBox = mock.popups[#mock.popups].EditBox
Check(not collapsed:find(oldWords, 1, true) and not collapsed:find("\n\nDetails\n\n", 1, true),
    "ordinary Copy contains the account without the expanded facts or their heading")
local function FireRow()
    for _, row in ipairs(page.items) do
        if row.readBlock == "campfire" and not row.action then return row end
    end
end
local function Expand()
    if page.outingDetails then return end
    for _, row in ipairs(page.items) do
        if row.chapterKey == "outing-details" then row.action(); return end
    end
end
local function ReviseFire(subzone)
    detailFire.subZone = subzone
    ns.Journey.RecordRevision(outing, detailFire, "campfires")
    ns.Journey.Touch()
end

ReviseFire(westfall.zone)
Check(collapsedBox.text ~= "", "correcting a source present only in hidden Details keeps collapsed Copy open")
ReviseFire(westfall.subZone)
Expand()
local expandedFire = assert(FireRow(), "the expanded campfire row was not rendered")
local evidence = assert(expandedFire.detailEvidence, "the expanded campfire has no claim evidence")
Check(expandedFire.expandedDetail, "a certified campfire row is marked as expanded Details")
local claim = assert(evidence.claims[1])
local binding = assert(claim.sources[1])
Eq(evidence.text:sub(claim.first, claim.last), oldWords, "the claim spans this campfire sentence")
Eq(claim.predicate, "campfire.rested", "the detail declares the recorded action")
Check(evidence.claimsComplete and evidence.support[binding.ref], "the expanded fire is fully supported")
local originalFire = assert(ns.History.ResolveAt(ns.ownGUID, binding.ref, claim.knowledge))
Eq(originalFire.record.subZone, westfall.subZone, "the certificate opens the original observed place")
Eq(originalFire.knownFrom, binding.version, "the detail pins its exact observed version")
local expandedCopy = CopyBody(detailsDay)
local detailsStart = expandedCopy:find("\n\nDetails\n\n", 1, true)
local acceptanceAt = expandedCopy:find("I took on “A Lantern in the Marsh”.", 1, true)
local fireAt = expandedCopy:find(oldWords, 1, true)
Check(detailsStart and acceptanceAt and fireAt and detailsStart < acceptanceAt and acceptanceAt < fireAt,
    "expanded Copy labels its extra facts and puts the earlier quest acceptance before the later fire: " .. expandedCopy)
local expandedBox = mock.popups[#mock.popups].EditBox
ReviseFire(westfall.zone)
Eq(expandedBox.text, "", "correcting the displayed detail clears the already-open Copy")
local revisedCopy = CopyBody(detailsDay)
Check(revisedCopy:find(correctedWords, 1, true) and not revisedCopy:find(oldWords, 1, true),
    "fresh expanded Copy uses the corrected detail without the stale version")
local revisedFire = assert(FireRow(), "the corrected detail is missing")
local revised = assert(revisedFire.detailEvidence.claims[1])
Check(revised.sources[1].version ~= binding.version, "the revised sentence pins the new source version")
Eq(ns.History.ResolveAt(ns.ownGUID, binding.ref, claim.knowledge).record.subZone, westfall.subZone,
    "the earlier observation remains available at its own cutoff")

T.Section("a harvest and the fight that followed share one death in Copy")
mock.mapNames[westfall.mapID] = westfall.zone
local fieldDay = detailsDay + T.DAY
mock.now = fieldDay + 515
sittings[#sittings + 1] = { from = fieldDay, to = fieldDay + 510 }
outing.sittings = ns.Sittings.Lines(sittings)
local unknownFlight = { kind = "flight", from = fieldDay, to = fieldDay + 20,
    mapID1 = westfall.mapID, mapID2 = westfall.mapID, x1 = 0.3, y1 = 0.3, x2 = 0.5, y2 = 0.5 }
outing.segments[#outing.segments + 1] = unknownFlight
outing.segments[#outing.segments + 1] = Stop(fieldDay + 20, 490)
local function FatalFight(began, ended, name, spell)
    local encounter = ns.Journey.Append(outing, "combatEncounters",
        { t = began, started = began, ended = ended, result = "died" }, westfall)
    Eq(encounter.mapID, westfall.mapID, "the fatal fight has a recorded map")
    local death = ns.Deaths.RecordOwn(ended, westfall, "world", nil, nil, encounter.diaryRecordID)
    ns.Deaths.Confirm(death, { source = "recap", name = name or "Ridge Gnoll", spell = spell, npcID = 90199, attackers = 1 })
    return encounter
end
FatalFight(fieldDay + 45, fieldDay + 55)
local picked, began, ended = fieldDay + 85, fieldDay + 88, fieldDay + 96
FatalFight(began, ended)
ns.Journey.Append(outing, "travels", { t = ended, died = true, subZone = westfall.subZone,
    combatStarted = began, combatEnded = ended, combatMapID = westfall.mapID, returned = ended + 10 }, westfall)
local herb = ns.Journey.Append(outing, "gathering", {
    t = picked - 3, gatheredAt = picked, site = 4, skill = "herbalism", subject = "Briarthorn",
    outcome = "gathered", encounter = { mapID = westfall.mapID, started = began, t = ended,
        combatAfter = true, death = true, deathInFight = true, killer = "Ridge Gnoll" },
}, westfall)
ns.Journey.Touch()
local field = CopyBody(fieldDay)
if os.getenv("AD_GATHERING_SAMPLE") then io.write("FATAL FIGHT COPY\n", mock.popups[#mock.popups].EditBox.text, "\n\n") end
local harvest = field:find("I’d just finished picking Briarthorn when the fight began.", 1, true)
local firstDeath = field:find("Ridge Gnoll killed me at Sentinel Hill.", 1, true)
local laterDeath = firstDeath and field:find("Ridge Gnoll killed me at Sentinel Hill.", firstDeath + 1, true)
Check(firstDeath and harvest and firstDeath < harvest and laterDeath and harvest < laterDeath,
    "two distinct deaths bracket the herb pick, which leads directly into the fight: " .. field)
local _, tells = field:gsub("killed me", "")
Eq(tells, 2, "the two accounts of the same later death give it one consequence")
Check(not field:find("I took a flight.", 1, true), "unlocated travel does not interrupt the substantial scenes")
if page.outingDetails then ns.UI.YourDiary.ToggleOutingDetails(page.outingDetails) end
Expand()
local expandedField = CopyBody(fieldDay)
if os.getenv("AD_GATHERING_SAMPLE") then io.write("FATAL FIGHT EXPANDED\n", mock.popups[#mock.popups].EditBox.text, "\n\n") end
Check(expandedField:find("I took a flight.", 1, true), "the unlocated flight remains in Details")
Check(expandedField:find("I went back to the area later.", 1, true), "the separately observed return remains in Details")
Check(not expandedField:find("I died at Sentinel Hill.", 1, true), "route Details do not retell the fight's fatal outcome")
local harvestNote = { ref = "harvest-before-fight-note", at = picked + 1, mapID = westfall.mapID }
Check(ns.JournalMemories.SetEncounterNote(ns.ownGUID, harvestNote, "I put the Briarthorn away."),
    "a note can sit between the harvest and the fight")
local notedHarvest = CopyBody(fieldDay)
if os.getenv("AD_GATHERING_SAMPLE") then io.write("FATAL FIGHT WITH NOTE\n", mock.popups[#mock.popups].EditBox.text, "\n\n") end
local pickedAt = notedHarvest:find("I picked Briarthorn.", 1, true)
local noteAt = notedHarvest:find("I put the Briarthorn away.", 1, true)
local onsetAt = notedHarvest:find("A fight began.", 1, true)
Check(pickedAt and noteAt and onsetAt and pickedAt < noteAt and noteAt < onsetAt,
    "the note keeps the two actions in their original order: " .. notedHarvest)
ns.JournalMemories.SetEncounterNote(ns.ownGUID, harvestNote, "")
herb.encounter.started = herb.encounter.started + 1
herb.encounter.attacker = "A Ridge Scout"
ns.Journey.Touch()
local unlinked = ns.Gathering.Summary(herb)
Eq(unlinked, "You picked Briarthorn. Combat began just after you gathered. A Ridge Scout came after you. "
    .. "You were killed by Ridge Gnoll.",
    "without a matching fight, the harvest, attack and death still read in order")

T.Section("two consecutive fatal fights use their shared recorded landmark once")
local ruinsDay = fieldDay + T.DAY
mock.now = ruinsDay + 600
sittings[#sittings + 1] = { from = ruinsDay, to = mock.now }
outing.sittings = ns.Sittings.Lines(sittings)
outing.segments[#outing.segments + 1] = Stop(ruinsDay, 600)
local firstFight = FatalFight(ruinsDay + 25, ruinsDay + 30, "Ridge Gnoll")
local secondFight = FatalFight(ruinsDay + 441, ruinsDay + 450, "Ridge Mystic", "Lightning Bolt")
ns.Journey.Touch()
local disaster = "A Ridge Gnoll killed me at Sentinel Hill. I fell there again, this time to a Ridge Mystic’s Lightning Bolt."
local body = CopyBody(ruinsDay)
Check(body:find(disaster, 1, true), "the adjacent deaths share one passage with both recorded causes: " .. body)
local notes = ns.JournalMemories
Check(notes.SetEncounterNote(ns.ownGUID,
    { ref = "fight:" .. secondFight.diaryRecordID, at = secondFight.ended, mapID = westfall.mapID }, "I came back for my pack."),
    "the second fight keeps its own note target")
body = CopyBody(ruinsDay)
Check(not body:find(disaster, 1, true) and body:find("I came back for my pack.", 1, true),
    "a note keeps its original fight and breaks the pair")
Check(firstFight.diaryRecordID ~= secondFight.diaryRecordID, "the fights retain distinct identities")

T.Section("a long party fight reads as an encounter and keeps the blows in Details")
local partyDay = ruinsDay + T.DAY
mock.now = partyDay + 330
sittings[#sittings + 1] = { from = partyDay, to = partyDay + 300 }
outing.sittings = ns.Sittings.Lines(sittings)
outing.segments[#outing.segments + 1] = Stop(partyDay, 300)
local melee = ns.Journey.Append(outing, "combatEncounters",
    { t = partyDay + 10, started = partyDay + 10, ended = partyDay + 70, result = "left" }, westfall)
ns.CombatStories.AddAid(melee, {
    { action = "kill", recipient = threatened, name = "Ridge Scout", substantial = true, grouped = true, at = partyDay + 15 },
    { action = "kill", recipient = secondActor, name = "Ridge Hunter", substantial = true, grouped = true, at = partyDay + 20 },
    { action = "kill", actor = firstActor, recipient = secondActor, name = "Ridge Hexer",
        substantial = true, grouped = true, at = partyDay + 22 },
    { action = "kill", actor = secondActor, recipient = threatened, name = "Ridge Mystic",
        substantial = true, grouped = true, at = partyDay + 31 },
    { action = "kill", actor = secondActor, recipient = threatened, name = "Ridge Mystic",
        substantial = true, grouped = true, at = partyDay + 45 },
    { action = "kill", actor = firstActor, recipient = threatened, name = "Ridge Beastmaster",
        substantial = true, grouped = true, at = partyDay + 53 },
})
ns.Journey.Touch()
if page.outingDetails then ns.UI.YourDiary.ToggleOutingDetails(page.outingDetails) end
local crowded = CopyBody(partyDay)
Check(crowded:find("Ridge Beastmaster", 1, true) and not crowded:find("Ridge Mystic", 1, true)
    and not crowded:find("in the party", 1, true), "one credited action carries the quiet fight: " .. crowded)
Expand()
local fullFight = CopyBody(partyDay)
Check(fullFight:find("I brought down a Ridge Scout with Mira Reed in the party.", 1, true)
    and fullFight:find("Bram Ash killed a Ridge Mystic that had gone for Mira Reed.", 1, true)
    and fullFight:find("Alder Moss killed a Ridge Hexer that had gone for Bram Ash.", 1, true),
    "expanded Copy keeps the source attribution for the omitted actions")
if page.outingDetails then ns.UI.YourDiary.ToggleOutingDetails(page.outingDetails) end
ns.CombatStories.AddAid(melee, {
    { action = "heal", actor = firstActor, recipient = threatened, substantial = true, at = partyDay + 61 },
})
ns.Journey.Touch()
local withAid = CopyBody(partyDay)
Check(withAid:find("Alder Moss healed Mira Reed.", 1, true) and not withAid:find("Ridge Beastmaster", 1, true),
    "a distinct recorded action carries the fight instead of a representative kill")

T.Section("rested login and a road leading to a recorded hand-in")
ns.WipeData()
local login = partyDay + T.DAY
mock.now, mock.mapID, mock.zone, mock.subZone = login, 1431, "Duskwood", "Darkshire"
mock.mapNames[1431], mock.mapNames[1436] = "Duskwood", "Westfall"
mock.position, mock.resting = { x = 0.7, y = 0.45 }, true
ns.JourneyCapture.SetEnabled(true)
mock.fire("PLAYER_ENTERING_WORLD", true, false)
local trip = ns.Journey.Mine()
local logins = ns.Journey.List(trip, "restedLogins")
Eq(#logins, 1, "the initial login captures the resting place before the first route tick")
Eq(logins[1] and logins[1].subZone, "Darkshire", "the login keeps its local place")
mock.now = login + 5
mock.fire("PLAYER_ENTERING_WORLD", false, true)
mock.fire("PLAYER_ENTERING_WORLD", false, false)
Eq(#ns.Journey.List(trip, "restedLogins"), 1, "reload and loading screens do not add another login")
mock.resting = false
mock.fire("PLAYER_ENTERING_WORLD", true, false)
Eq(#ns.Journey.List(trip, "restedLogins"), 1, "an ordinary world login does not imply rest")
ns.JourneyCapture.SetEnabled(false)
mock.resting = true
mock.fire("PLAYER_ENTERING_WORLD", true, false)
Eq(#ns.Journey.List(trip, "restedLogins"), 1, "route capture respects the off setting")
Eq(CopyBody(login), "I began in Darkshire.",
    "logging in and leaving before the first route tick can still be read")

local arrived = login + 150
trip.sittings = ns.Sittings.Lines({ { from = login, to = login + 400 } })
trip.segments = { Stop(arrived, 250) }
mock.mapNames[1429] = "Elwynn Forest"
ns.Journey.Append(trip, "travels", { t = login + 90, from = login + 30,
    origin = { mapID = 1431, name = "Darkshire" },
    arrival = { mapID = 1429, name = "Elwynn Forest" }, subZone = "Elwynn Forest" }, { mapID = 1429 })
ns.Journey.Append(trip, "travels", { t = arrived, from = login + 90,
    origin = { mapID = 1429, name = "Elwynn Forest" },
    arrival = { mapID = 1436, name = "Sentinel Hill" }, subZone = "Sentinel Hill" }, westfall)
local handIn = ns.Journey.Append(trip, "questEpisodes", { t = arrived + 25, questID = 91231, cycle = 1,
    state = "turnedIn", title = "Supplies for the Watch", subZone = "Sentinel Hill",
    handInNpcID = 99221, handInNpcName = "Captain Reed" }, westfall)
mock.now = login + 420
ns.Journey.Touch()
local account = CopyBody(login)
Check(account:find("I began in Darkshire.", 1, true),
    "the rested place appears in native Copy: " .. account)
Check(account:find("I reached Westfall. I handed in “Supplies for the Watch” to Captain Reed at Sentinel Hill.", 1, true),
    "the main reading joins the arrival to the recorded activity: " .. account)
Check(not account:find("Elwynn Forest", 1, true),
    "an intervening crossing stays out of the main reading: " .. account)
ns.Journey.Append(trip, "restedLogins", { t = arrived + 60, zone = "Westfall", subZone = "Moonbrook" }, westfall)
local resumed = CopyBody(login)
local openingAt = resumed:find("I began in Darkshire.", 1, true)
local handInAt = resumed:find("I handed in “Supplies for the Watch”", 1, true)
local resumeAt = resumed:find("I started again in Moonbrook.", 1, true)
Check(openingAt and handInAt and resumeAt and openingAt < handInAt and handInAt < resumeAt,
    "a restart after the hand-in reads as a later moment, even in the same outing: " .. resumed)
table.remove(trip.restedLogins)
handIn.subZone = "Moonbrook"
ns.Journey.Touch()
account = CopyBody(login)
Check(account:find("Supplies for the Watch", 1, true) and not account:find("I reached Westfall.", 1, true),
    "activity elsewhere in the same zone cannot give a waypoint a purpose: " .. account)

T.Section("Details adds stop time and connects a road note to its existing account")
local quietDay = login + T.DAY
local quietTrip = ns.Journey.Begin(ns.ownGUID, quietDay, 12, westfall.mapID)
quietTrip.sittings = ns.Sittings.Lines({ { from = quietDay, to = quietDay + 600 } })
quietTrip.segments = { Stop(quietDay, 140), Stop(quietDay + 200, 160) }
local quietRoad = ns.Journey.Append(quietTrip, "travels", { t = quietDay + 333, from = quietDay + 323,
    origin = { mapID = 1436, name = "Sentinel Hill" }, arrival = { mapID = 1436, name = "Moonbrook" },
    subZone = "Moonbrook", firstArrival = true }, westfall)
mock.now = quietDay + 650
ns.Journey.Touch()
CopyBody(quietDay)
for _, row in ipairs(page.items) do
    if row.chapterKey == "outing-details" and page.outingDetails ~= row.detailScope then row.action(); break end
end
local copy = CopyBody(quietDay)
local _, occurrences = copy:gsub("I stopped at Sentinel Hill%.", "")
Eq(occurrences, 1, "the generic stop only appears in the main entry")
Check(copy:find("I spent a few minutes at Sentinel Hill.", 1, true), "Details adds the recorded stop time: " .. copy)
local roadRef = "travel:" .. quietRoad.diaryRecordID
local action
for _, row in ipairs(page.items) do
    Check(row.readKey ~= "encounter-detail:" .. roadRef, "a road with prose does not repeat its title")
    if row.chapterKey == "encounter-note-action:" .. roadRef then action = row end
end
Check(action and action.action and action.text:find("The road to Moonbrook", 1, true),
    "the covered road keeps a specific note action")

T.Section("multiple quest titles in one passage")
local questDay = quietDay + T.DAY
local quests = ns.Journey.Begin(ns.ownGUID, questDay, 12, westfall.mapID)
quests.sittings = ns.Sittings.Lines({ { from = questDay, to = questDay + 400 } })
quests.segments = { Stop(questDay, 400) }
local titles = { "A Basket of Apples", "“Little” Pears" }
ns.Quests.RememberBrief(quests, 97201, "A description that stays in Details.", "Bring a basket to the cook.",
    { { key = "Red Apple", need = 4 }, { key = "Empty Basket", need = 1 } })
for _, state in ipairs({ "objectivesMet", "turnedIn" }) do
    for i, title in ipairs(titles) do
        local at = questDay + (state == "objectivesMet" and 10 + i * 10 or 60 + i)
        ns.Journey.Append(quests, "questEpisodes", { questID = 97200 + i, cycle = i, title = title, t = at,
            state = state, mapID = westfall.mapID, subZone = westfall.subZone }, westfall)
    end
end
mock.now = questDay + 600
ns.Journey.Touch()
local questCopy = CopyBody(questDay)
local questScene = "At Sentinel Hill, my objectives for “A Basket of Apples” and ““Little” Pears” were complete. I turned both in."
Check(questCopy:find(questScene, 1, true), "one passage keeps the two completed quests and their hand-ins: " .. questCopy)
Check(questCopy:find("A Basket of Apples", 1, true) and questCopy:find("“Little” Pears", 1, true),
    "Copy keeps both titles, including a name with inner quotes")
local key
for i, item in ipairs(page.items) do
    if item.text and item.text:find("A Basket of Apples", 1, true) and item.text:find("“Little” Pears", 1, true) then
        key = item.readKey
        page.entries:Reveal(i)
        local row = page.entries:RowOf(i)
        local words = row.text:GetText()
        Check(words:find("|Hsdquest:97201|h", 1, true) and words:find("|Hsdquest:97202|h", 1, true),
            "each title has its own link in the same paragraph")
        row.scripts.OnHyperlinkEnter(row, "sdquest:97201")
        Eq(GameTooltip.text, titles[1], "the first quest has its own tooltip title")
        Eq(GameTooltip.lines[1][1], "Bring a basket to the cook.", "the saved summary is shown")
        Eq(GameTooltip.lines[2][1], " ", "a blank line separates the summary from the objectives")
        Eq(GameTooltip.lines[3][1], ns.L["Objectives"], "the objective list has a heading")
        Eq(GameTooltip.lines[4][1], "Red Apple (4 required)", "the tooltip shows the requirement, not live progress")
        Eq(GameTooltip.lines[5][1], "Empty Basket", "the objectives retain their recorded order")
        Eq(#GameTooltip.lines, 5, "the full description stays in Details")
        row.scripts.OnHyperlinkEnter(row, "sdquest:97202")
        Check(GameTooltip.shown, "a title-only legacy quest still has a tooltip")
        Eq(GameTooltip.text, titles[2], "moving between quests selects the new title")
        Eq(#GameTooltip.lines, 0, "the legacy quest does not inherit the other quest's objectives")
        ns.Quests.RememberBrief(quests, 97202, nil, nil, { { key = "Ripe Pear", need = 3 } })
        row.scripts.OnHyperlinkEnter(row, "sdquest:97202")
        Eq(GameTooltip.lines[1][1], ns.L["Objectives"], "without a summary the objective heading sits under the title")
        Eq(GameTooltip.lines[2][1], "Ripe Pear (3 required)", "the objective-only tooltip shows its own requirement")
        Eq(#GameTooltip.lines, 2, "an objective-only tooltip has no extra gap")
        row.scripts.OnHyperlinkLeave(row)
        Check(not GameTooltip.shown, "leaving the link clears the tooltip")
        row.scripts.OnHyperlinkEnter(row, "sdquest:97201")
        row.scripts.OnHide(row)
        Check(not GameTooltip.shown, "hiding the row clears the tooltip")
        break
    end
end
Check(key, "the quest outcomes are grouped into one passage: " .. questCopy)
local Pad, Diary = ns.UI.Pad, ns.UI.YourDiary
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
Pad.Opened(ns.UI.JournalFrame())
local catcher = Pad.Catcher(ns.UI.JournalFrame())
local function Press(key) mock.PadPress(catcher, key, true); mock.PadPress(catcher, key, false) end
local focus = Pad.Scope("yourdiary").focus
Check(focus:Focus(key, "left"), "the controller can focus the paragraph with two links")
Press("PAD1")
Eq(Pad.Top(), Pad.Scope("menu"), "A shows both quest choices")
Press("PADDDOWN")
Press("PAD1")
local history = Diary.MemoryHistory.View()
Eq(history and history.heading:GetText(), "“Little” Pears", "the second choice opens the second quest")
Eq(Pad.Top(), Pad.Scope("memoryHistory"), "the quest history takes controller focus")
Press("PAD2")
Eq(focus:Current().key, key, "closing the quest history restores focus to the paragraph")

T.Section("named hand-ins share their recorded place in native Copy")
do
    mock.pad.ui = false
    mock.fire("GAME_PAD_ACTIVE_CHANGED", false)
    ns.WipeData()
    local morning = start + 24 * T.DAY
    local afternoon = morning + 2 * 60 * 60
    local lake = { mapID = 1433, zone = "Redridge Mountains", subZone = "Lakeshire" }
    local corner = { mapID = 1433, zone = "Redridge Mountains", subZone = "Three Corners" }
    mock.mapNames[lake.mapID] = lake.zone
    mock.now = afternoon + 610
    local journey = ns.Journey.Begin(ns.ownGUID, morning, 20, lake.mapID)
    journey.sittings = ns.Sittings.Lines({
        { from = morning, to = morning + 180 }, { from = afternoon, to = afternoon + 600 },
    })
    journey.segments = {
        { kind = "stop", from = morning, to = morning + 180, mapID = lake.mapID, subZone = lake.subZone },
        { kind = "stop", from = afternoon, to = afternoon + 300, mapID = lake.mapID, subZone = lake.subZone },
        { kind = "stop", from = afternoon + 340, to = afternoon + 600, mapID = corner.mapID, subZone = corner.subZone },
    }
    local takenAt = morning + 30
    ns.Journey.Append(journey, "questEpisodes", { t = takenAt, questID = 99701, cycle = 1,
        state = "accepted", title = "Ink for the Watch", subZone = lake.subZone }, lake)
    local function HandIn(id, title, npc, at, where, acceptedAt)
        return ns.Journey.Append(journey, "questEpisodes", { t = at, questID = id, cycle = 1,
            state = "turnedIn", title = title, subZone = where.subZone, acceptedAt = acceptedAt,
            handInNpcID = id + 100, handInNpcName = npc }, where)
    end
    local first = HandIn(99701, "Ink for the Watch", "Foreman Reed", afternoon + 60, lake, takenAt)
    local second = HandIn(99702, "The Watchman’s Tally", "Guard Bell", afternoon + 140, lake)
    local unknown = HandIn(99703, "The Sealed Parcel", "Marta Flint", afternoon + 475, corner)
    first.moneyReward = 1200
    second.moneyReward = 235
    second.itemRewards = { { link = "|Hitem:4496|h[Small Brown Pouch]|h", quantity = 1 } }
    unknown.moneyReward = 0
    ns.Characters.Observe(secondActor, { first = "Bram", surname = "Ash" })
    ns.Sessions.New({ source = "group", startedAt = afternoon + 360, endedAt = afternoon + 550,
        participants = { [secondActor] = { since = afternoon + 360, last = afternoon + 550,
            seconds = 190, near = { { afternoon + 370, afternoon + 540 } } } } })
    ns.Journey.Touch()

    local combined = "At Lakeshire, I handed in “Ink for the Watch” to Foreman Reed and “The Watchman’s Tally” to Guard Bell."
    local account = CopyBody(afternoon)
    Check(account:find(combined, 1, true), "adjacent hand-ins keep both title and recipient pairings: " .. account)
    Check(not account:find("I received", 1, true),
        "ordinary receipts stay out of the combined errands: " .. account)
    Check(not account:find("For “The Sealed Parcel”, I received", 1, true) and not account:find("0c", 1, true),
        "Copy leaves the unknown or zero reward unstated: " .. account)
    Check(not account:find("earlier that day", 1, true), "the earlier acceptance stays out of the main paragraph")
    Check(account:find("I handed in “The Sealed Parcel” to Marta Flint at Three Corners.", 1, true),
        "a change of place begins its own account: " .. account)
    Check(account:find("I spent some time with Bram Ash.", 1, true),
        "company stands on its own: " .. account)
    for _, row in ipairs(page.items) do
        if row.chapterKey == "outing-details" and page.outingDetails ~= row.detailScope then row.action(); break end
    end
    local expanded = CopyBody(afternoon)
    Check(expanded:find("For “Ink for the Watch”, I received 12s.", 1, true)
        and expanded:find("For “The Watchman’s Tally”, I received 2s 35c and Small Brown Pouch.", 1, true),
        "expanded Copy keeps each verified reward with the right quest: " .. expanded)
    Check(expanded:find("I took on “Ink for the Watch” earlier that day.", 1, true),
        "expanded Copy retains the earlier acceptance")
    if page.outingDetails then ns.UI.YourDiary.ToggleOutingDetails(page.outingDetails) end
    second.subZone = "Stonewatch Keep"
    ns.Journey.Touch()
    account = CopyBody(afternoon)
    Check(not account:find(combined, 1, true)
        and account:find("I handed in “The Watchman’s Tally” to Guard Bell at Stonewatch Keep.", 1, true),
        "distinct recorded places keep their own turn-ins: " .. account)
    second.subZone = lake.subZone
    local note = "The guard counted it twice."
    Check(ns.JournalMemories.SetEncounterNote(ns.ownGUID, { at = second.t, ref = "quest:99702:1" }, note),
        "attach a note to the second hand-in")
    ns.Journey.Touch()
    account = CopyBody(afternoon)
    Check(not account:find(combined, 1, true)
        and account:find("I handed in “The Watchman’s Tally” to Guard Bell at Lakeshire.", 1, true)
        and account:find("My reward was 2s 35c and Small Brown Pouch.", 1, true)
        and account:find(note, 1, true), "the writer keeps a hand-in with a personal note separate: " .. account)
end

T.Section("ordinary city errands and an observed recipient")
do
    ns.WipeData()
    local at = start + 24 * T.DAY
    local city = { mapID = 1455, zone = "Ironforge", subZone = "Ironforge" }
    local chamber = { mapID = city.mapID, zone = city.zone, subZone = "The High Seat" }
    mock.mapNames[city.mapID], mock.now = city.zone, at + 610
    local j = ns.Journey.Begin(ns.ownGUID, at, 20, city.mapID)
    j.sittings = ns.Sittings.Lines({ { from = at, to = at + 600 } })
    local function Stop(from, to)
        return { kind = "stop", from = at + from, to = at + to, mapID = city.mapID }
    end
    j.segments = { Stop(0, 600) }
    local function HandIn(offset, id, title, npcID, name, where)
        return ns.Journey.Append(j, "questEpisodes", { t = at + offset, questID = id, cycle = 1,
            state = "turnedIn", title = title, subZone = where.subZone, handInNpcID = npcID,
            handInNpcName = name, moneyReward = 700 }, where)
    end
    HandIn(23, 99821, "Ledger for the Hall", 99121, "Bera Flint", city)
    HandIn(109, 99822, "The Guard's Report", 99122, "Rurik Coal", city)
    local sighting = ns.WorldMoments.Add(j, { t = at + 154, kind = "rare", npcID = 99123,
        name = "Keeper Doran", direct = true, directAtStart = true }, chamber)
    HandIn(156, 99823, "The Council's Reply", 99123, "Keeper Doran", chamber)
    local function Read()
        ns.Journey.Touch()
        return CopyBody(at)
    end
    local errands = "I handed in “Ledger for the Hall” to Bera Flint and “The Guard's Report” to Rurik Coal."
    local encounter = "I handed in “The Council's Reply” to Keeper Doran in The High Seat."
    local account = Read()
    Check(account:find(errands, 1, true), "a recorded city stop joins the ordinary errands: " .. account)
    Check(account:find(encounter, 1, true) and not account:find("I spotted", 1, true),
        "one interaction tells the encounter with the same recipient: " .. account)
    Check(not account:find("reward", 1, true), "the brief recipient encounter keeps its reward in Details: " .. account)
    for _, row in ipairs(page.items) do
        if row.chapterKey == "outing-details" and page.outingDetails ~= row.detailScope then row.action(); break end
    end
    local expanded = CopyBody(at)
    Check(expanded:find("For “The Council's Reply”, I received 7s.", 1, true)
        and not expanded:find("I spotted", 1, true),
        "expanded Copy names the quest for the detached receipt and tells the encounter once: " .. expanded)
    if page.outingDetails then ns.UI.YourDiary.ToggleOutingDetails(page.outingDetails) end
    sighting.npcID = 99124
    account = Read()
    Check(account:find("I spotted Keeper Doran", 1, true), "a matching name alone cannot absorb a sighting: " .. account)
    sighting.npcID = 99123
    sighting.fallenAt = sighting.t
    account = Read()
    Check(account:find("I was near its remains", 1, true),
        "a same-second remains observation still has its own story: " .. account)
    sighting.fallenAt = nil
    local anchor = { at = sighting.t, ref = "worldMoment:" .. sighting.diaryRecordID }
    local note = "The banners above the doors caught my eye."
    Check(ns.JournalMemories.SetEncounterNote(ns.ownGUID, anchor, note), "attach a note to the sighting")
    account = Read()
    Check(account:find("I spotted Keeper Doran", 1, true) and account:find(note, 1, true),
        "an authored note keeps its sighting context: " .. account)
    ns.JournalMemories.SetEncounterNote(ns.ownGUID, anchor, nil)
    j.segments = { Stop(0, 45), Stop(70, 154), Stop(155, 600) }
    account = Read()
    Check(not account:find(errands, 1, true) and account:find("I spotted Keeper Doran", 1, true),
        "separate recorded visits keep both errands and sightings independent: " .. account)
end

T.Section("the fatal outcome names the environmental cause the recap confirmed")
do
    ns.WipeData()
    local coast = { mapID = westfall.mapID, zone = westfall.zone, subZone = "Longshore" }
    local shoreDay = start + 25 * T.DAY
    local unknownDay, fireDay, quietDay = shoreDay + T.DAY, shoreDay + 2 * T.DAY, shoreDay + 3 * T.DAY
    mock.now = shoreDay
    local journey = ns.Journey.Begin(ns.ownGUID, shoreDay, 20, coast.mapID)
    ns.SetSetting("keepRoute", true)
    local outings = {}
    for _, at in ipairs({ shoreDay, unknownDay, fireDay, quietDay }) do
        outings[#outings + 1] = { from = at, to = at + 300 }
        journey.segments[#journey.segments + 1] = { kind = "stop", from = at, to = at + 300,
            mapID = coast.mapID, subZone = coast.subZone, seconds = 300 }
    end
    journey.sittings = ns.Sittings.Lines(outings)
    local function Record(at, cause, fight, quest)
        mock.now = at + 30
        local encounter = fight and ns.Journey.Append(journey, "combatEncounters", {
            t = at + 30, started = at + 30, ended = at + 75, result = "died",
        }, coast)
        if quest then
            mock.now = at + 55
            ns.Journey.Append(journey, "questEpisodes", { t = mock.now, questID = 99751, cycle = 1,
                state = "objectivesMet", title = quest, encounter = encounter.diaryRecordID }, coast)
        end
        mock.now = at + 75
        local death = assert(ns.Deaths.RecordOwn(mock.now, coast, "world", nil, nil, encounter and encounter.diaryRecordID))
        if cause then ns.Deaths.Confirm(death, { source = "recap", environment = cause }) end
    end
    Record(shoreDay, "Drowning", true, "Signals from the Shore")
    Record(unknownDay, nil, true)
    mock.now = unknownDay + 76
    local unlinked = assert(ns.Deaths.RecordOwn(mock.now, coast, "world"))
    ns.Deaths.Confirm(unlinked, { source = "recap", environment = "Drowning" })
    Record(fireDay, "Fire", true)
    Record(quietDay, "Falling", false)
    mock.now = quietDay + 330
    ns.Journey.Touch()

    local account = CopyBody(shoreDay)
    Check(account:find("“Signals from the Shore”", 1, true) and account:find("I drowned.", 1, true)
        and not account:find("didn’t survive", 1, true), "the recorded cause survives the quest and fight passage: " .. account)
    local unknown = CopyBody(unknownDay)
    Check(unknown:find("I died at Longshore.", 1, true) and not unknown:find("drowned", 1, true),
        "an unresolved death does not borrow a cause from a nearby, unlinked death: " .. unknown)
    local fire = CopyBody(fireDay)
    Check(fire:find("Fire killed me at Longshore.", 1, true),
        "a standalone fatal passage gives the cause and place without describing a blaze: " .. fire)
    local quiet = CopyBody(quietDay)
    Check(not quiet:find("I died in a fall.", 1, true), "an unrelated death does not lead a quiet outing: " .. quiet)
    Expand()
    local detail
    for _, row in ipairs(Diary.EntryItems(page.recap, page.now, page.fights)) do
        if row.expandedDetail and row.encounter and row.encounter.death then detail = row.text; break end
    end
    Eq(detail, ns.UI.Format.Clock(quietDay + 75) .. ", I died in a fall.", "Details keeps the fall and its time")
end

T.Section("a busy outing gives accumulated work and consequential scenes room in Copy")
do
    ns.WipeData()
    local day = start + 30 * T.DAY
    local coast = { mapID = westfall.mapID, zone = westfall.zone, subZone = "Longshore" }
    local quiet = day + T.DAY
    mock.now = day + 5000
    local route = ns.Journey.Begin(ns.ownGUID, day, 20, coast.mapID)
    route.sittings = ns.Sittings.Lines({
        { from = day, to = day + 5000 }, { from = quiet, to = quiet + 600 },
    })
    route.segments = {
        { kind = "stop", from = day, to = day + 2900, mapID = coast.mapID, subZone = coast.subZone, act = { resting = 2100 } },
        { kind = "stop", from = day + 2900, to = day + 5000, mapID = coast.mapID, subZone = coast.subZone, act = { combat = 900 } },
        { kind = "stop", from = quiet, to = quiet + 600, mapID = coast.mapID, subZone = coast.subZone },
    }

    local function Mine(at, site, count)
        return ns.Journey.Append(route, "gathering", { t = at, gatheredAt = at, site = site, skill = "mining",
            subject = "Copper Vein", outcome = "gathered", taps = 1,
            yield = count and { { itemID = 2770, name = "Copper Ore", count = count } } or nil }, coast)
    end
    local early = Mine(day + 780, 1, 10)
    for i = 2, 4 do Mine(day + i * 780, i, 10) end
    Mine(day + 3500, 5)
    local function Read(at)
        if page.outingDetails then Diary.ToggleOutingDetails(page.outingDetails) end
        ns.Journey.Touch()
        return CopyBody(at)
    end
    local before = Read(day)
    Check(not before:find("50", 1, true), "an unrecorded yield does not contribute ten ore")
    Mine(day + 3660, 6, 10)

    local opponent = T.F.STRANGER.guid
    ns.Characters.Observe(opponent, { first = "Alder", surname = "Moss" })
    ns.Journey.Append(route, "duels", { t = day + 3710, ended = day + 3720, guid = opponent,
        lost = 1, last = "lost" }, coast)
    ns.Journey.Append(route, "duels", { t = day + 3900, ended = day + 3910, guid = opponent,
        won = 1, last = "won" }, coast)
    local reading = Read(day)
    local ore = reading:find(ns.UI.JourneyText.Count(50, "Copper Ore"), 1, true)
    local duel = reading:find("won the rematch", 1, true)
    Check(ore and duel and ore < duel, "a supported mining result and the rematch read in order: " .. reading)
    Check(not reading:find("I mined Copper Vein.", 1, true),
        "the main account leaves individual veins to Details: " .. reading)
    Expand()
    local miningDetails = CopyBody(day)
    Check(miningDetails:find("Copper Vein", 1, true), "expanded Copy still gives the recorded vein")
    Eq(select(2, miningDetails:gsub("I came away with 10 × Copper Ore%.", "")), 5,
        "the accumulated story shows each receipt once, on the passage that recorded it")
    if page.outingDetails then Diary.ToggleOutingDetails(page.outingDetails) end

    mock.now = day + 5000 + ns.Sittings.GAP + 121
    Diary.BookText.Settle(mock.now)
    local edition, miningPart
    for _, published in pairs(ns.PublishedBook.Editions(ns.ownGUID) or {}) do
        for _, part in ipairs(published.parts) do
            for _, block in ipairs(part.blocks) do
                if block.text:find("Copper Ore", 1, true) then edition, miningPart = published, part end
            end
        end
    end
    Check(edition and miningPart.from > early.t and CopyBody(day):find("50", 1, true),
        "settled Copy retains the summary across passage boundaries")
    early.yield[1].count = 7
    ns.History.RecordRevision(ns.ownGUID, early, "gathering")
    local repaired = Read(day)
    Check(repaired:find(ns.UI.JourneyText.Count(47, "Copper Ore"), 1, true)
        and repaired:find("won the rematch", 1, true) and not repaired:find("50", 1, true),
        "correcting a receipt in an earlier passage repairs the total and keeps other scenes: " .. repaired)

    mock.now = quiet + 610
    ns.Campfire.Add(route, quiet + 90, coast)
    Mine(quiet + 130, 7, 10)
    local later = Read(quiet)
    Check(later:find("Copper Vein", 1, true) and not later:find("50", 1, true) and not later:find("\n\n", 1, true),
        "a quiet return keeps one observation without inheriting the previous yield: " .. later)
    Mine(quiet + 145, 8, 10)
    Read(quiet)
    Expand()
    local clock = ns.UI.Format.Clock(quiet + 130)
    local sameMinute = "I came away with 20 × Copper Ore from mining (10 at " .. clock .. " and 10 at " .. clock .. ")."
    Check(CopyBody(quiet):find(sameMinute, 1, true), "both receipts from the same minute contribute separately")

    ns.WipeData()
    local errands = quiet + T.DAY
    mock.now = errands + 5000
    route = ns.Journey.Begin(ns.ownGUID, errands, 20, coast.mapID)
    route.sittings = ns.Sittings.Lines({ { from = errands, to = errands + 4900 } })
    route.segments = { { kind = "stop", from = errands, to = errands + 4900, seconds = 4900,
        mapID = coast.mapID, subZone = coast.subZone, act = { questsIn = 12 } } }
    for i = 1, 12 do
        local place = { mapID = coast.mapID, zone = coast.zone, subZone = "Landing " .. i }
        ns.Journey.Append(route, "questEpisodes", { t = errands + i * 223, questID = 99400 + i, cycle = 1,
            state = "turnedIn", title = "Delivery " .. i, subZone = place.subZone,
            handInNpcID = 99240 + i, handInNpcName = "Guard Reed" }, place)
    end
    local note = "I kept the last seal. | Still intact."
    Check(ns.JournalMemories.SetEncounterNote(ns.ownGUID,
        { at = errands + 12 * 223, ref = "quest:99412:1", mapID = coast.mapID }, note), "save the note with its hand-in")
    local receipts = Read(errands + 12 * 223)
    Check(not receipts:find("Delivery 5", 1, true), "the routine receipts stay out of the main account: " .. receipts)
    Check(receipts:find("Delivery 12", 1, true) and receipts:find(note, 1, true),
        "the note stays verbatim with the hand-in it describes: " .. receipts)
    Expand()
    Check(CopyBody(errands + 12 * 223):find("Delivery 5", 1, true), "expanded Copy retains the omitted hand-in")
end

T.Section("independent scenes between a quest item and its hand-in")
do
    local site = { mapID = 1412, zone = "Mulgore", subZone = "Red Rocks" }
    local village = { mapID = 1412, zone = "Mulgore", subZone = "Bloodhoof Village" }
    local date = ns.DayStart(mock.now)
    local name, quest = "A Lantern for the Ford", 99501
    local item = "I collected the last Ford Bloom I needed for “A Lantern for the Ford” at Red Rocks."
    local handIn = "I turned in “" .. name .. "” at Bloodhoof Village."
    local joined = "I got the last Ford Bloom I needed at Red Rocks and turned the quest in at Bloodhoof Village."

    local function Replay(kind)
        if page.outingDetails then ns.UI.YourDiary.ToggleOutingDetails(page.outingDetails) end
        local busy = kind:sub(1, 5) == "busy "
        local reunion = kind == "reunion" or kind == "busy reunion"
        date = date + 5 * ns.DAY
        local at = date + 9 * 3600
        local finished = at + (busy and 2640 or 240)
        local first = reunion and at - 3 * ns.DAY or at
        local route = ns.Journey.Begin(ns.ownGUID, first, 20, site.mapID)
        local sittings = { { from = at, to = finished } }
        local person = T.F.STRANGER2.guid
        ns.Characters.Observe(person, { first = "Tessa", surname = "Willow" })
        if reunion then
            ns.Diary.Add(person, { source = "test" })
            table.insert(sittings, 1, { from = first + ns.DAY, to = first + ns.DAY + 120 })
            table.insert(sittings, 1, { from = first, to = first + 120 })
            for _, from in ipairs({ first, at + 130 }) do
                ns.Sessions.New({ me = ns.ownGUID, source = "group", startedAt = from, endedAt = from + 20,
                    participants = { [person] = { since = from, last = from + 20, seconds = 20 } } })
            end
        end
        route.sittings = ns.Sittings.Lines(sittings)
        route.segments = {
            { kind = "stop", from = at, to = at + 180, seconds = 180, mapID = site.mapID, subZone = site.subZone,
                levelFrom = 20, levelTo = 20, act = { questsIn = 1 } },
            { kind = "stop", from = at + 181, to = at + 240, seconds = 59, mapID = village.mapID,
                subZone = village.subZone, levelFrom = 20, levelTo = 20 },
        }
        mock.now, mock.mapID, mock.zone, mock.subZone = at + 20, site.mapID, site.zone, site.subZone
        local function Objective(have)
            return { { kind = "item", key = "Ford Bloom", have = have, need = 3, done = have == 3 } }
        end
        ns.Quests.Accept(route, quest, mock.now, name, Objective(2))
        mock.now = at + 90
        local completed = assert(ns.Quests.Observe(route, quest, mock.now, name, Objective(3)))
        if kind == "gift after combat" then
            local fight = ns.Journey.Append(route, "combatEncounters", { t = at + 70, started = at + 70,
                ended = at + 105, result = "left", subZone = site.subZone }, site)
            completed.encounter = fight.diaryRecordID
            ns.Journey.Revise(route, "questEpisodes", completed)
        end
        if kind == "close call" then
            ns.Journey.Append(route, "closeCalls", { t = at + 130, pct = 5, seconds = 25,
                name = "Prairie Wolf", npcID = 2958 }, site)
        elseif kind == "busy aid" then
            ns.Journey.Append(route, "combatEncounters", { t = at + 125, started = at + 125, ended = at + 135,
                result = "left", subZone = site.subZone,
                aids = { { at = at + 130, recipient = person, action = "heal", substantial = true } } }, site)
        elseif not reunion and kind ~= "busy loot" then
            ns.Interactions.Add(person, "trade", { time = kind == "after" and at + 225 or at + 130, where = site,
                context = { tradeId = at, moneyGiven = kind == "paid" and 125 or nil,
                    received = { { link = "|cff1eff00|Hitem:99502|h[Willow Staff]|h|r", count = 1, slot = 1 } } } })
        end
        for i = 1, 3 do
            ns.Journey.Append(route, "companionGathering", { t = at + 135 + i, guid = person,
                skill = "mining", itemID = 2771, name = "Tin Ore", count = 2, subZone = site.subZone }, site)
        end
        mock.now, mock.subZone = at + 198, village.subZone
        ns.Quests.TurnIn(route, quest, mock.now, name, 0, 0)
        if busy then
            for i = 1, 10 do
                local from = at + i * 240
                local place = { mapID = site.mapID, zone = site.zone, subZone = "Landing " .. i }
                route.segments[#route.segments + 1] = { kind = "stop", from = from, to = from + 240,
                    seconds = 240, mapID = place.mapID, subZone = place.subZone, levelFrom = 20, levelTo = 20,
                    act = i % 2 == 0 and { resting = 220 } or { combat = 220 } }
                if i % 2 == 0 then
                    ns.Journey.Append(route, "closeCalls", { t = from + 80, pct = 5, seconds = 25,
                        name = "Ridge Stalker " .. i, npcID = 99840 + i, rank = "rare", result = "survived" }, place)
                end
            end
        end
        mock.now = finished + 1
        ns.Journey.Touch()
        local main = CopyBody(at)
        local rows = {}
        for _, row in ipairs(page.items) do
            if row.text and row.readBlock and not row.action then
                rows[#rows + 1] = (row.text:gsub("|H.-|h(.-)|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
            end
        end
        Expand()
        return main, CopyBody(at), table.concat(rows, "\n\n")
    end

    for _, example in ipairs({ { "gift", "I received Willow Staff from Tessa Willow." },
        { "busy gift", "I received Willow Staff from Tessa Willow." },
        { "gift after combat", "I received Willow Staff from Tessa Willow." },
        { "reunion", "I grouped with Tessa Willow again after three\194\160days." },
        { "busy reunion", "I grouped with Tessa Willow again after three\194\160days." },
        { "close call", "I survived the fight against a Prairie Wolf." },
        { "busy aid", "I healed Tessa Willow." } }) do
        local main, expanded, reading = Replay(example[1])
        local passage = item .. "\n\n" .. example[2] .. "\n\nLater, " .. handIn
        Check(main:find(passage, 1, true), example[1] .. " has its own paragraph in recorded order: " .. main)
        Check(reading:find(passage, 1, true) and expanded:find(passage, 1, true),
            example[1] .. " has the same order in the journal and expanded Copy: " .. expanded)
        Check(not main:find("Tin Ore", 1, true) and expanded:find("Tin Ore", 1, true),
            "companion loot remains in Details: " .. expanded)
        if example[1] == "reunion" or example[1] == "busy reunion" then
            Eq(select(2, expanded:gsub("again after three", "")), 1, "expanded Copy tells the recorded reunion once")
        end
    end
    for _, kind in ipairs({ "busy loot", "paid", "after" }) do
        local main, expanded = Replay(kind)
        Check(main:find(joined, 1, true) and not main:find("Willow Staff", 1, true),
            kind .. " leaves the quest pickup and hand-in together: " .. main)
        if kind == "busy loot" then
            Check(not main:find("Tin Ore", 1, true) and expanded:find("Tin Ore", 1, true),
                "the routine loot is still available in Details: " .. expanded)
        else
            Check(expanded:find("Willow Staff", 1, true), kind .. " keeps the receipt in Details: " .. expanded)
        end
    end
end

T.Section("Copy uses the selected date of a shared chapter")
local function SharedChapterDates()
    ns.WipeData()
    local first = ns.DayStart(mock.now) + 5 * T.DAY + 9 * 3600
    local later = first + T.DAY + 2 * 3600
    local area = { mapID = 1413, zone = "The Barrens", subZone = "The Dry Hills", x = 0.41, y = 0.17 }
    mock.now = later + 650
    local story = ns.Journey.Begin(ns.ownGUID, first, 20, area.mapID)
    story.sittings = ns.Sittings.Lines({ { from = first, to = first + 600 }, { from = later, to = later + 600 } })
    story.segments = {
        { kind = "stop", from = first, to = first + 600, seconds = 600, mapID = area.mapID, subZone = area.subZone },
        { kind = "stop", from = later, to = later + 600, seconds = 600, mapID = area.mapID, subZone = area.subZone },
    }
    local id = 99798
    ns.Journey.Append(story, "questEpisodes", { t = first + 50, questID = id, cycle = 1,
        state = "progress", title = "A Letter for the Watch", objective = { index = 1, from = 0, to = 1, need = 2 } }, area)
    ns.Journey.Append(story, "questEpisodes", { t = later + 100, questID = id, cycle = 1,
        state = "turnedIn", title = "A Letter for the Watch", handInNpcID = 99799, handInNpcName = "Scout Ash" }, area)
    ns.Journey.Append(story, "gathering", { t = later + 200, gatheredAt = later + 203, zone = area.zone,
        subZone = area.subZone, skill = "mining", outcome = "gathered", subject = "Copper Vein",
        yield = { { itemID = 2770, name = "Copper Ore", count = 2 } } }, area)
    local firstNote, laterNote = "The wind bent the dry grass.", "A quieter walk back, past the | marks."
    ns.JournalMemories.SetEncounterNote(ns.ownGUID, { at = first + 60, ref = "test:dated-first", mapID = area.mapID }, firstNote)
    ns.JournalMemories.SetEncounterNote(ns.ownGUID, { at = later + 60, ref = "test:dated-later", mapID = area.mapID }, laterNote)
    ns.Journey.Touch()

    local function CopyAt(at, expanded, trace)
        ns.UI.ShowJournal(nil, "journey")
        ns.UI.RefreshJourneyPage(false)
        Check(ns.UI.YourDiary.OpenOutingAt(at), "open one date of the same chapter")
        local entry = page.recap.entries[page.open]
        local chapter = entry.outings[page.piece]
        Check(chapter.multiDate, "the story spans both dates")
        if expanded then
            for _, item in ipairs(ns.UI.YourDiary.EntryItems(page.recap, page.now, page.fights)) do
                if item.chapterKey == "outing-details" and page.outingDetails ~= item.detailScope then item.action(); break end
            end
        end
        local beforeCopy = #mock.popups
        assert(ns.UI.YourDiary.OutingCopyItem(page, entry, nil, trace)).action()
        Check(#mock.popups > beforeCopy, "copy the selected dated passage")
        if #mock.popups <= beforeCopy then return "" end
        return mock.popups[#mock.popups].EditBox.text
    end
    local earlier = CopyAt(first)
    local closing = CopyAt(later)
    Check(earlier:find(firstNote, 1, true) and not earlier:find(laterNote, 1, true)
        and not earlier:find("Scout Ash", 1, true), "earlier Copy keeps its own note and leaves the later hand-in to the later date")
    Check(closing:find(laterNote, 1, true) and closing:find("Scout Ash", 1, true)
        and not closing:find(firstNote, 1, true), "later Copy keeps the later note and hand-in")
    local laterDate = ns.UI.Format.ShortDate(ns.DayStart(later), true)
    Eq(closing:match("^.-\n"), laterDate .. "\n", "ordinary Copy heads the later passage with its selected date")
    local earlierDetails = CopyAt(first, true)
    local laterDetails = CopyAt(later, true)
    Eq(laterDetails:match("^.-\n"), laterDate .. ", " .. ns.UI.Format.Clock(later) .. "\n",
        "expanded Copy retains the selected session time")
    Check(earlierDetails:find("\n\nDetails\n\n", 1, true) and earlierDetails:find("I made progress", 1, true)
        and not earlierDetails:find("Scout Ash", 1, true), "earlier Details keep the earlier quest progress")
    Check(laterDetails:find("\n\nDetails\n\n", 1, true) and not laterDetails:find("I made progress", 1, true)
        and not laterDetails:find(firstNote, 1, true), "later Details leave earlier records and notes out")
    if page.outingDetails then ns.UI.YourDiary.ToggleOutingDetails(page.outingDetails) end

    local entry = page.recap.entries[page.open]
    local chapter = entry.outings[page.piece]
    local earlierDate = ns.JourneyDays.ChapterDate(page.recap.dates[ns.DayStart(first)], chapter)
    local laterDate = ns.JourneyDays.ChapterDate(entry, chapter)
    local firstText, laterText = "I crossed the hills before dawn.", "I found Scout Ash waiting by the road."
    local function Part(slice, line)
        return { from = slice.from, to = slice.to, blocks = {
            { at = slice.from + 40, text = line, key = "story", support = {}, people = {}, stories = {} },
        } }
    end
    local book, key = ns.PublishedBook, ns.JourneyDays.OutingRef(chapter)
    local prefix = { title = "Two walks through The Barrens", through = earlierDate.to,
        parts = { Part(earlierDate, firstText) } }
    Check(book.Write(ns.ownGUID, key, prefix), "seal only the earlier reading")
    local function ArchiveTo(at)
        page.dayHistory:Click()
        page.archive.modeButtons.list:Click()
        local list = page.archive.list
        for i, row in ipairs(list.data) do
            if row.day == ns.DayStart(at) then
                list:Reveal(i)
                list:RowOf(i):Click()
                local excerpt = page.archive.details.excerpt
                Eq(book.Get(ns.ownGUID, key), prefix, "preview keeps the saved prefix intact")
                page.archive.continue:Click()
                Eq(page.recap.entries[page.open].day, row.day, "continue opens the selected diary date")
                Eq(ns.JourneyDays.OutingRef(page.recap.entries[page.open].outings[page.piece]), key,
                    "either date opens the same chapter")
                return excerpt
            end
        end
    end
    local function CopyOpened(letter)
        local action = assert(ns.UI.YourDiary.OutingCopyItem(page, page.recap.entries[page.open], letter))
        action.action()
        return mock.popups[#mock.popups].EditBox.text
    end
    for _, at in ipairs({ first, later }) do
        local excerpt = ArchiveTo(at)
        Check(excerpt and excerpt:find(at == first and firstText or "Scout Ash", 1, true),
            "the archive previews prose from the selected date: " .. tostring(excerpt))
        local early, continuation
        for _, row in ipairs(page.items) do
            if row.text == firstText then early = row.text end
            if row.readBlock and row.text and row.text:find("Scout Ash", 1, true) then continuation = row.text end
        end
        Check(early and continuation, "the chapter still reads the literal prefix and live continuation together")
        local main = CopyOpened()
        local expected, other = at == first and early or continuation, at == first and continuation or early
        Eq(excerpt, expected, "the archive shows the same prose as the selected date in the reader")
        Check(expected and main:find(expected, 1, true) and other and not main:find(other, 1, true),
            "dated Copy keeps the displayed paragraph for the selected date")
        local ownNote, otherNote = at == first and firstNote or laterNote, at == first and laterNote or firstNote
        Check(main:find(ownNote, 1, true) and not main:find(otherNote, 1, true), "dated Copy keeps the player's exact words")
        for _, row in ipairs(page.items) do
            if row.chapterKey == "outing-details" then row.action(); break end
        end
        local details = CopyOpened()
        local ownDetail, otherDetail = at == first and "I made progress" or "Copper Ore", at == first and "Copper Ore" or "I made progress"
        Check(details:find("\n\nDetails\n\n", 1, true) and details:find(ownDetail, 1, true)
            and not details:find(otherDetail, 1, true), "expanded Copy keeps each date's Details: " .. details)
        local letter = CopyOpened(true)
        for _, words in ipairs({ early, continuation, firstNote, laterNote, "I made progress", "Copper Ore" }) do
            Check(letter:find(words, 1, true), "the letter keeps the whole chapter: " .. words)
        end
        if os.getenv("SD_DATED_READING_REPORT") then
            print("ARCHIVE\n" .. tostring(excerpt) .. "\nDATED COPY\n" .. main .. "\nDATED DETAILS\n" .. details
                .. "\nFULL LETTER\n" .. letter)
        end
        ns.UI.YourDiary.ToggleOutingDetails(page.outingDetails)
    end

    Check(book.Write(ns.ownGUID, key, {
        title = "Two walks through The Barrens",
        through = laterDate.to, parts = { Part(earlierDate, firstText), Part(laterDate, laterText) },
    }), "seal a literal paragraph for each date")
    local Decisions = dofile("Dev/Replay/Decisions.lua")
    local earlyTrace, lateTrace = Decisions.New(ns), Decisions.New(ns)
    local sealedEarlier, sealedLater = CopyAt(first, false, earlyTrace), CopyAt(later, false, lateTrace)
    Check(sealedEarlier:find(firstText, 1, true) and not sealedEarlier:find(laterText, 1, true),
        "the first date copies its sealed paragraph verbatim")
    Check(sealedLater:find(laterText, 1, true) and not sealedLater:find(firstText, 1, true),
        "the later date copies its sealed paragraph verbatim")
    local function SealedLines(trace)
        local lines = {}
        for _, line in ipairs(trace:Finish().lines) do
            if line.settled and line.copied then lines[#lines + 1] = line.text end
        end
        return table.concat(lines, "\n")
    end
    Eq(SealedLines(earlyTrace), firstText, "the early trace attributes only the sealed paragraph on its date")
    Eq(SealedLines(lateTrace), laterText, "the late trace attributes only the sealed paragraph on its date")
end
SharedChapterDates()

T.Section("a quiet quest and the route share one place in the reading")
do
    ns.WipeData()
    local at = ns.DayStart(mock.now) + 2 * T.DAY + 9 * 3600
    local site = { mapID = 1413, zone = "The Barrens", subZone = "The Dry Hills" }
    mock.now = at + 601
    local route = ns.Journey.Begin(ns.ownGUID, at, 20, site.mapID)
    route.sittings = ns.Sittings.Lines({ { from = at, to = at + 600 } })
    route.segments = { { kind = "stop", from = at, to = at + 600, seconds = 600,
        mapID = site.mapID, subZone = site.subZone } }
    ns.Journey.Append(route, "questEpisodes", { t = at + 120, questID = 99859, cycle = 1,
        state = "progress", title = "Search for the Watch", subZone = site.zone,
        objective = { index = 1, from = 0, to = 1, need = 3 } },
        { mapID = site.mapID, x = 0.41, y = 0.17 })
    ns.Journey.Touch()
    Eq(CopyBody(at), "I made progress on “Search for the Watch” at The Dry Hills.",
        "a recorded stop supplies a landmark when the quest only names the zone")

    ns.Journey.Append(route, "restedLogins", { t = at, zone = site.zone, subZone = site.subZone }, site)
    ns.Journey.Touch()
    Eq(CopyBody(at), "I began in The Dry Hills.\n\nI made progress on “Search for the Watch”.",
        "the earlier sentence has already supplied the quest's place")
end

T.Section("expanded Copy keeps an outdoor fight between the stops it separates")
do
    ns.WipeData()
    local at = ns.DayStart(mock.now) + 2 * T.DAY + 9 * 3600
    mock.now = at + 1341
    local route = ns.Journey.Begin(ns.ownGUID, at, 20, westfall.mapID)
    route.sittings = ns.Sittings.Lines({ { from = at, to = at + 1340 } })
    local before, after = Stop(at, 180), Stop(at + 440, 900)
    after.subZone = "Moonbrook"
    route.segments = { before, after }
    local opponent = T.F.STRANGER.guid
    ns.Characters.Observe(opponent, { first = "Alder", surname = "Moss" })
    local covered = assert(ns.Journey.Fight(route, "lost", opponent, at + 120, westfall))
    local coveredRow = assert(ns.Interactions.Add(opponent, "pvp_death", { hostile = true, time = covered.t }))
    coveredRow.fightMarkID = covered.diaryRecordID
    local beach = { mapID = westfall.mapID, subZone = "Longshore" }
    local fight = assert(ns.Journey.Fight(route, "won", opponent, at + 200, beach))
    local row = assert(ns.Interactions.Add(opponent, "pvp_kill", { hostile = true, time = fight.t }))
    row.fightMarkID = fight.diaryRecordID
    local match = assert(ns.Matches.New({ map = 489, mapName = "Warsong Gulch", faction = 0,
        level = 20, startedAt = at + 240, state = "noboard" }))
    ns.Matches.Complete(match, 0, 180, at + 420)
    ns.Journey.Touch()
    Check(CopyBody(at):find("My side won in Warsong Gulch.", 1, true), "the match result leads the outing")
    Expand()
    local copy = CopyBody(at)
    local stopped = copy:find("Sentinel Hill", 1, true)
    local coveredFight = copy:find("I lost to Alder Moss.", 1, true)
    local fought = copy:find("I beat Alder Moss at Longshore.", 1, true)
    local returned = copy:find("fifteen minutes at Moonbrook", 1, true)
    Check(stopped and coveredFight and fought and returned
        and stopped < coveredFight and coveredFight < fought and fought < returned,
        "expanded Copy puts the timed outdoor fight before the later stop: " .. copy)
end

T.Section("world PvP contacts and independent killing blows read in order")
do
    ns.WipeData()
    local function ExpandedCopy()
        for _ = 1, 2 do
            for _, item in ipairs(page.items) do
                if item.chapterKey == "outing-details" and page.outingDetails ~= item.detailScope then
                    item.action()
                    break
                end
            end
        end
        assert(ns.UI.YourDiary.OutingCopyItem(page, page.recap.entries[page.open])).action()
        return mock.popups[#mock.popups].EditBox.text
    end
    local at = ns.DayStart(mock.now) + 2 * T.DAY + 9 * 3600
    mock.now = at + 601
    local route = ns.Journey.Begin(ns.ownGUID, at, 20, westfall.mapID)
    route.sittings = ns.Sittings.Lines({ { from = at, to = at + 600,
        id = ns.NewJourneyID(), entryID = ns.NewJourneyID() } })
    route.segments = { Stop(at, 600) }
    local attacker, opponent = T.F.HOSTILE.guid, T.F.STRANGER.guid
    ns.Characters.Observe(attacker, { first = "Fenn", surname = "Alder" })
    ns.Characters.Observe(opponent, { first = "Holt", surname = "Rowan" })
    local originalContact = ns.Journey.Append(route, "pvpContacts", {
        t = at + 90, guid = attacker, incomingInterrupt = { at = at + 90, spellID = 8004 },
        healthAtPct = 22, survived = true, combatStartedAt = at + 75, combatEndedAt = at + 100,
    }, westfall)
    local fight = assert(ns.Journey.Fight(route, "won", opponent, at + 200, westfall))
    local row = assert(ns.Interactions.Add(opponent, "pvp_kill", { hostile = true, time = fight.t }))
    row.fightMarkID = fight.diaryRecordID
    ns.Journey.Touch()
    local main = CopyBody(at)
    Check(main:find("Fenn Alder interrupted my cast", 1, true), "the interrupted cast can lead the diary: " .. main)
    local expanded = ExpandedCopy()
    local first = expanded:find("Fenn Alder interrupted my cast", 1, true)
    local later = expanded:find("I beat Holt Rowan", 1, true)
    Check(first and later and first < later, "the attack and the later kill retain their actors and order: " .. expanded)
    Check(expanded:find("22%", 1, true), "expanded Copy attributes the sampled health to the interruption")
    Check(expanded:find("I was still alive when combat ended.", 1, true), "expanded Copy retains the observed survival: " .. expanded)
    if os.getenv("AD_PVP_SAMPLE") then io.write("MAIN COPY\n", main, "\nEXPANDED COPY\n", expanded, "\n") end

    local laterDay = at + T.DAY
    mock.now = laterDay + 601
    local laterSittings = ns.Sittings.List(route)
    laterSittings[#laterSittings + 1] = { from = laterDay, to = laterDay + 600,
        id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
    route.sittings = ns.Sittings.Lines(laterSittings)
    route.segments[#route.segments + 1] = Stop(laterDay, 600)
    ns.Journey.Append(route, "pvpContacts", {
        t = laterDay + 100, guid = attacker, damageTaken = 166, damageDealt = 100, survived = true,
        combatStartedAt = laterDay + 80, combatEndedAt = laterDay + 100, meterSession = 31,
    }, westfall)
    local helper = T.F.FRIEND.guid
    ns.Characters.Observe(helper, { first = "Mira", surname = "Reed" })
    ns.Interactions.Add(helper, ns.Witnesses.AID, { where = westfall, time = laterDay + 100,
        context = { evidence = 1, method = "meter", action = "heal", amount = 80, encounter = 12,
            started = laterDay + 80, ended = laterDay + 100, meterSession = 31 } })

    local win = assert(ns.Journey.Fight(route, "won", opponent, laterDay + 220, westfall))
    local loss = assert(ns.Journey.Fight(route, "lost", opponent, laterDay + 221, westfall))
    win.encounterID, loss.encounterID = 145, 145
    local killed = assert(ns.Interactions.Add(opponent, "pvp_kill", { hostile = true, time = win.t }))
    local died = assert(ns.Interactions.Add(opponent, "pvp_death", { hostile = true, time = loss.t }))
    killed.fightMarkID, died.fightMarkID = win.diaryRecordID, loss.diaryRecordID
    ns.Journey.RecordRevision(route, win, "marks")
    ns.Journey.RecordRevision(route, loss, "marks")
    ns.Journey.Touch()
    local follow = CopyBody(laterDay)
    Check(follow:find("I traded blows with Fenn Alder.", 1, true)
        and follow:find("They’d interrupted one of my casts before.", 1, true),
        "a later observed exchange adapts to the exact earlier encounter: " .. follow)
    Check(follow:find("Holt Rowan and I landed killing blows on each other", 1, true)
        and not follow:find("I beat Holt Rowan", 1, true),
        "the main account tells both confirmed outcomes in one turn: " .. follow)
    local full = ExpandedCopy()
    Check(full:find("I landed the killing blow on Holt Rowan.", 1, true)
        and full:find("Holt Rowan landed the killing blow on me.", 1, true),
        "the native expanded Copy retains both receipts: " .. full)
    local helped = full:find("Mira healed me.", 1, true)
    local dealt = full:find("I landed the killing blow on Holt Rowan.", 1, true)
    Check(helped and dealt and helped < dealt and not full:find("saved me", 1, true),
        "proven aid is credited without assuming rescue: " .. full)
    if os.getenv("AD_PVP_SAMPLE") then io.write("FOLLOW-UP COPY\n", follow, "\nEXPANDED FOLLOW-UP\n", full, "\n") end

    local third = laterDay + T.DAY
    mock.now = third + 601
    local thirdSittings = ns.Sittings.List(route)
    thirdSittings[#thirdSittings + 1] = { from = third, to = third + 600,
        id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
    route.sittings = ns.Sittings.Lines(thirdSittings)
    route.segments[#route.segments + 1] = Stop(third, 600)
    ns.Journey.Append(route, "pvpContacts", {
        t = third + 90, guid = attacker, incomingInterrupt = { at = third + 90 },
        outgoingInterrupt = { at = third + 93 }, combatStartedAt = third + 80, combatEndedAt = third + 100,
    }, westfall)
    local groupedWin = assert(ns.Journey.Fight(route, "won", opponent, third + 200, westfall))
    local groupedRow = assert(ns.Interactions.Add(opponent, "pvp_kill", {
        hostile = true, time = groupedWin.t, context = { by = helper },
    }))
    groupedRow.fightMarkID = groupedWin.diaryRecordID
    ns.Journey.Touch()
    local groupCopy = CopyBody(third)
    Check(groupCopy:find("Fenn Alder interrupted my cast. I interrupted theirs later.", 1, true),
        "timed actions can be told in the observed order: " .. groupCopy)
    Check(groupCopy:find("Mira Reed landed the killing blow.", 1, true)
        and not groupCopy:find("I beat Holt Rowan", 1, true),
        "the group result credits the player who landed the blow: " .. groupCopy)
    if os.getenv("AD_PVP_SAMPLE") then io.write("GROUP COPY\n", groupCopy, "\n") end

    ns.Diary.Add(attacker)
    ns.Diary.Add(opponent)
    mock.now = third + 600 + ns.Sittings.GAP + 120
    ns.Journey.Touch()
    ns.UI.YourDiary.BookText.Settle(mock.now)
    local sealed = CopyBody(at)
    local key = ns.JourneyDays.OutingRef(page.recap.entries[page.open].outings[page.piece])
    Check(ns.PublishedBook.Get(ns.ownGUID, key), "the PvP account settles through the normal diary")
    Check(sealed:find("Fenn Alder interrupted my cast while I was low on health.", 1, true),
        "the sealed reading retains the attributed observation: " .. sealed)
    originalContact.healthAtPct = nil
    ns.Journey.Revise(route, "pvpContacts", originalContact)
    local repaired = CopyBody(at)
    Check(repaired:find("Fenn Alder interrupted my cast.", 1, true)
        and repaired:find("I beat Holt Rowan", 1, true)
        and not repaired:find("low on health", 1, true),
        "the normal saved-edition repair removes the corrected health claim and preserves both actors: " .. repaired)
    if os.getenv("AD_PVP_SAMPLE") then io.write("REPAIRED COPY\n", repaired, "\n") end

    loss.encounterID = nil
    ns.Journey.RecordRevision(route, loss, "marks")
    ns.Journey.Touch()
    local separate = CopyBody(laterDay)
    Check(separate:find("I landed the killing blow on Holt Rowan.", 1, true)
        and separate:find("I lost to Holt Rowan.", 1, true)
        and not separate:find("killing blows on each other", 1, true),
        "when the common fight link breaks, repair keeps the independent confirmed victory: " .. separate)
end

T.Section("expanded Copy combines adjacent gathering receipts with their exact amounts")
do
    ns.WipeData()
    local at = ns.DayStart(mock.now) + 2 * T.DAY + 9 * 3600
    mock.now = at + 601
    local route = ns.Journey.Begin(ns.ownGUID, at, 20, westfall.mapID)
    route.sittings = ns.Sittings.Lines({ { from = at, to = at + 600 } })
    route.segments = { Stop(at, 600) }
    local function Mine(offset, quantity, site)
        return ns.Journey.Append(route, "gathering", {
            t = at + offset - 3, gatheredAt = at + offset, zone = westfall.zone, subZone = westfall.subZone,
            skill = "mining", outcome = "gathered", subject = "Copper Vein", site = site,
            yield = { { itemID = 2770, name = "Copper Ore", count = quantity } },
        }, westfall)
    end
    local first, second = Mine(62, 2, 1), Mine(124, 3, 2)
    first.yield[1].first = true
    ns.Journey.Revise(route, "gathering", first)
    if page.outingDetails then ns.UI.YourDiary.ToggleOutingDetails(page.outingDetails) end
    local main = CopyBody(at)
    Check(not main:find("Copper Ore", 1, true), "regular yields belong in Details")
    Expand()
    local words = "I came away with 5 × Copper Ore from mining (2 at 09:01 and 3 at 09:02)."
    local expanded = CopyBody(at)
    Check(expanded:find(words, 1, true), "one first-person summary keeps each exact receipt: " .. expanded)
    local group
    for _, row in ipairs(page.items) do
        if row.expandedDetail and row.text == words then group = row; break end
    end
    Check(group and group.detailAt == first.gatheredAt and group.itemLinks and group.itemLinks[1].id == 2770,
        "the group retains its chronological position and item link")
    local evidence = group.detailEvidence
    for _, record in ipairs({ first, second }) do
        local ref = ns.History.RefFor(ns.ownGUID, record)
        Check(ref and evidence.support[ref], "each original receipt supports the grouped reading")
        local source = ns.History.Resolve(ns.ownGUID, ref)
        Check(source and source.record == record, "the exact record remains independently reachable")
        local location = ns.UI.YourDiary.SourceDestination(ns.ownGUID, ref, source)
        Check(location and ns.UI.YourDiary.OpenOutingDestination(location), "each source still navigates to its outing")
    end
    first.yield[1].count = 4
    ns.Journey.Revise(route, "gathering", first)
    Expand()
    local corrected = CopyBody(at)
    Check(not corrected:find(words, 1, true) and corrected:find("7 × Copper Ore from mining (4 at 09:01 and 3 at 09:02).", 1, true),
        "revisiting expanded Details uses each receipt's current quantity")
    first.yield[1].count = 2
    ns.Journey.Revise(route, "gathering", first)

    second.duringCast = true
    ns.Journey.Revise(route, "gathering", second)
    local danger = CopyBody(at)
    Check(not danger:find(words, 1, true) and danger:find("3 × Copper Ore", 1, true),
        "a successful legacy harvest with combat overlap keeps its own receipt")
    second.duringCast = nil
    ns.Journey.Revise(route, "gathering", second)

    local note = { ref = "between-harvests", at = at + 95 }
    Check(ns.JournalMemories.SetEncounterNote(ns.ownGUID, note, "The rock was still warm."), "attach the player's words")
    local interrupted = CopyBody(at)
    Check(interrupted:find("The rock was still warm.", 1, true) and not interrupted:find(words, 1, true)
        and interrupted:find("09:01", 1, true) and interrupted:find("09:02", 1, true),
        "a personal note keeps the two original receipts distinct")
end

T.Section("a gathering incident composes in Copy and repairs its independent actions")
local function ReplayGatheringIncidents()
    ns.WipeData()
    local firstDay = ns.DayStart(mock.now) + T.DAY + 9 * 3600
    local secondDay, thirdDay = firstDay + T.DAY, firstDay + 2 * T.DAY
    local fourthDay = thirdDay + T.DAY
    mock.now = firstDay
    local route = ns.Journey.Begin(ns.ownGUID, firstDay, 20, westfall.mapID)
    local sittings = {}
    local function Outing(at, skill, subject, attacker, itemID, item, linked)
        sittings[#sittings + 1] = { from = at, to = at + 600 }
        route.segments[#route.segments + 1] = Stop(at, 600)
        return ns.Journey.Append(route, "gathering", {
            t = at + 60, gatheredAt = at + 64, skill = skill, subject = subject, outcome = "gathered", taps = 1,
            yield = { { itemID = itemID, name = item, count = 2 } },
            encounter = { started = at + 67, t = at + 80, mapID = westfall.mapID,
                combatAfter = linked, attacker = attacker, escape = true, retreat = true },
        }, westfall)
    end
    local vein = Outing(firstDay, "mining", "Copper Vein", "Brushfang", 2770, "Copper Ore", true)
    local herb = Outing(secondDay, "herbalism", "Silverleaf", "Duskmaw", 765, "Silverleaf", true)
    Outing(thirdDay, "herbalism", "Peacebloom", "Emberclaw", 2447, "Peacebloom", nil)
    local fatal = Outing(fourthDay, "herbalism", "Briarthorn", nil, 2450, "Briarthorn", true)
    fatal.encounter.escape, fatal.encounter.retreat = nil, nil
    fatal.encounter.death, fatal.encounter.deathInFight = true, true
    ns.Journey.Revise(route, "gathering", fatal)
    local function FatalEncounter(began, ended, foe)
        local fight = ns.Journey.Append(route, "combatEncounters",
            { t = began, started = began, ended = ended, result = "died" }, westfall)
        local death = ns.Deaths.RecordOwn(ended, westfall, "world", nil, nil, fight.diaryRecordID)
        ns.Deaths.Confirm(death, { source = "recap", name = foe, attackers = 1 })
    end
    FatalEncounter(fourthDay + 30, fourthDay + 45, "Ridge Gnoll")
    FatalEncounter(fatal.encounter.started, fatal.encounter.t, "Ridge Scout")
    route.sittings = ns.Sittings.Lines(sittings)
    local note = { ref = "gathering-incident-note", at = firstDay + 120 }
    local noteWords = "I’ll take the longer path next time."
    Check(ns.JournalMemories.SetEncounterNote(ns.ownGUID, note, noteWords), "keep the player's words after the incident")
    local function Read(at, label, details)
        if page.outingDetails then ns.UI.YourDiary.ToggleOutingDetails(page.outingDetails) end
        local words = CopyBody(at)
        if details then
            Expand()
            words = CopyBody(at)
        end
        if os.getenv("AD_GATHERING_SAMPLE") then
            io.write(label, "\n", mock.popups[#mock.popups].EditBox.text, "\n\n")
        end
        return words
    end
    mock.now = thirdDay + 602
    local mined = "I’d just finished mining the Copper Vein when the fight began."
    local picked = "I’d just finished picking Silverleaf when the fight began."
    local escapedBrushfang = "Brushfang came after me, but I got away."
    local escapedDuskmaw = "Duskmaw came after me, but I got away."
    local main = Read(firstDay, "MINING COPY")
    Check(main:find(mined .. " " .. escapedBrushfang, 1, true) and main:find(noteWords, 1, true),
        "the linked harvest, fight and escape read in one incident: " .. main)
    Check(not main:find("Copper Ore", 1, true), "the routine haul belongs in Details")
    local expanded = Read(firstDay, "MINING EXPANDED", true)
    Check(expanded:find("2 × Copper Ore", 1, true) and expanded:find(noteWords, 1, true),
        "expanded Copy keeps the exact receipt and authored note: " .. expanded)
    local nextDay = Read(secondDay, "HERBALISM COPY")
    Check(nextDay:find(picked .. " " .. escapedDuskmaw, 1, true),
        "the same rule works for another kind of gathering: " .. nextDay)
    Read(secondDay, "HERBALISM EXPANDED", true)
    local contrast = Read(thirdDay, "TIMING UNKNOWN COPY")
    Check(contrast:find("I picked Peacebloom.", 1, true) and contrast:find("Emberclaw came after me, but I got away.", 1, true)
        and not contrast:find("just finished", 1, true),
        "timestamps alone leave the harvest independent of the fight: " .. contrast)
    Read(thirdDay, "TIMING UNKNOWN EXPANDED", true)

    local between = { ref = "gathering-incident-between", at = herb.gatheredAt + 1 }
    local betweenWords = "I heard my pack buckle."
    Check(ns.JournalMemories.SetEncounterNote(ns.ownGUID, between, betweenWords), "anchor a note between the two actions")
    local split = Read(secondDay, "INTERRUPTED COPY")
    local harvestAt = split:find("I picked Silverleaf.", 1, true)
    local noteAt = split:find(betweenWords, 1, true)
    local onsetAt = split:find("A fight began.", 1, true)
    Check(harvestAt and noteAt and onsetAt and harvestAt < noteAt and noteAt < onsetAt
        and not split:find(picked, 1, true), "the scene leaves the note between harvest and fight: " .. split)
    ns.JournalMemories.SetEncounterNote(ns.ownGUID, between, "")

    local during = { ref = "gathering-incident-during", at = herb.encounter.started + 1 }
    Check(ns.JournalMemories.SetEncounterNote(ns.ownGUID, during, betweenWords), "anchor a note during the fight")
    local duringCopy = Read(secondDay, "DURING FIGHT COPY")
    local beginning = duringCopy:find(picked, 1, true)
    noteAt = duringCopy:find(betweenWords, 1, true)
    local outcomeAt = duringCopy:find(escapedDuskmaw, 1, true)
    Check(beginning and noteAt and outcomeAt and beginning < noteAt and noteAt < outcomeAt,
        "the note follows the linked opening and precedes the outcome: " .. duringCopy)
    ns.JournalMemories.SetEncounterNote(ns.ownGUID, during, "")

    mock.now = fourthDay + 600 + ns.Sittings.GAP + 120
    ns.UI.YourDiary.BookText.Settle(mock.now)
    local settled = Read(firstDay, "SETTLED MINING COPY")
    Check(settled:sub(-#main) == main, "the settled edition preserves the complete live prose and note")
    local key = ns.JourneyDays.OutingRef(page.recap.entries[page.open].outings[page.piece])
    local edition = assert(ns.PublishedBook.Get(ns.ownGUID, key), "the gathering outing is settled")
    local certified
    for _, part in ipairs(edition.parts) do
        for _, block in ipairs(part.blocks) do
            if block.text:find(mined, 1, true) then certified = block.claimsComplete end
        end
    end
    Check(certified, "both composed sentences have complete settled claim coverage")
    local settledContrast = Read(thirdDay, "SETTLED NEIGHBOUR COPY")

    vein.encounter.combatAfter = nil
    ns.Journey.Revise(route, "gathering", vein)
    local untied = Read(firstDay, "REPAIRED TIMING COPY")
    Check(untied:find("I mined Copper Vein.", 1, true) and untied:find("A fight began.", 1, true)
        and untied:find(escapedBrushfang, 1, true) and untied:find(noteWords, 1, true)
        and not untied:find(mined, 1, true), "removing only the timing link leaves the actions and note: " .. untied)

    herb.encounter.attacker = nil
    ns.Journey.Revise(route, "gathering", herb)
    local unnamed = Read(secondDay, "REPAIRED ATTACKER COPY")
    Check(unnamed:find(picked .. " I got away.", 1, true) and not unnamed:find("Duskmaw", 1, true),
        "removing the attacker keeps the confirmed harvest, timing and escape: " .. unnamed)

    herb.encounter.started = nil
    ns.Journey.Revise(route, "gathering", herb)
    local noOnset = Read(secondDay, "REPAIRED ONSET COPY")
    Check(noOnset:find("I picked Silverleaf.", 1, true) and noOnset:find("I got away.", 1, true)
        and not noOnset:find("fight began", 1, true), "removing onset leaves the independent harvest and escape: " .. noOnset)

    vein.encounter.escape = nil
    ns.Journey.Revise(route, "gathering", vein)
    local unresolved = Read(firstDay, "REPAIRED ESCAPE COPY")
    Check(unresolved:find("I mined Copper Vein.", 1, true) and unresolved:find("Brushfang came after me.", 1, true)
        and not unresolved:find("got away", 1, true), "removing escape leaves the pursuit and harvest: " .. unresolved)
    herb.outcome, herb.gatheredAt, herb.yield = nil, nil, nil
    ns.Journey.Revise(route, "gathering", herb)
    local noHarvest = Read(secondDay, "REPAIRED HARVEST COPY")
    Check(noHarvest:find("I got away.", 1, true) and not noHarvest:find("Silverleaf", 1, true),
        "removing the harvest keeps the recorded escape: " .. noHarvest)

    vein.encounter = nil
    ns.Journey.Revise(route, "gathering", vein)
    local noFight = Read(firstDay, "REPAIRED FIGHT COPY")
    Check(noFight:find("I mined Copper Vein.", 1, true) and noFight:find(noteWords, 1, true)
        and not noFight:find("fight began", 1, true) and not noFight:find("Brushfang", 1, true),
        "removing the encounter leaves the surviving harvest and note: " .. noFight)
    Eq(Read(thirdDay, "NEIGHBOUR AFTER REPAIR"), settledContrast, "independent repairs preserve the adjoining reading")

    local settledFatal = Read(fourthDay, "SETTLED FATAL FIGHT COPY")
    local fatalOpening = "I’d just finished picking Briarthorn when the fight began."
    local firstDeath = "Ridge Gnoll killed me at Sentinel Hill."
    local secondDeath = "Ridge Scout killed me at Sentinel Hill."
    local earlier, opening, later = settledFatal:find(firstDeath, 1, true), settledFatal:find(fatalOpening, 1, true),
        settledFatal:find(secondDeath, 1, true)
    Check(earlier and opening and later and earlier < opening and opening < later,
        "settled Copy places the harvest between its two separately confirmed deaths: " .. settledFatal)
    local fatalKey = ns.JourneyDays.OutingRef(page.recap.entries[page.open].outings[page.piece])
    local fatalEdition = assert(ns.PublishedBook.Get(ns.ownGUID, fatalKey), "the fatal outing is settled")
    local fatalCertified
    for _, part in ipairs(fatalEdition.parts) do
        for _, block in ipairs(part.blocks) do
            if block.text:find(fatalOpening, 1, true) then fatalCertified = block.claimsComplete end
        end
    end
    Check(fatalCertified, "the composed opening and independent death are certified together")

    fatal.encounter.combatAfter = nil
    ns.Journey.Revise(route, "gathering", fatal)
    local splitFatal = Read(fourthDay, "REPAIRED FATAL FIGHT TIMING COPY")
    earlier, opening, later = splitFatal:find(firstDeath, 1, true), splitFatal:find("I picked Briarthorn.", 1, true),
        splitFatal:find(secondDeath, 1, true)
    local onset = splitFatal:find("A fight began.", 1, true)
    local _, deathCount = splitFatal:gsub("killed me", "")
    Check(earlier and opening and onset and later and earlier < opening and opening < onset and onset < later
        and deathCount == 2 and not splitFatal:find(fatalOpening, 1, true),
        "removing the timing relation keeps both deaths and the separately recorded actions: " .. splitFatal)

    fatal.encounter.started = nil
    ns.Journey.Revise(route, "gathering", fatal)
    local noFatalOnset = Read(fourthDay, "REPAIRED FATAL FIGHT ONSET COPY")
    local _, survivingDeaths = noFatalOnset:gsub("killed me", "")
    Check(noFatalOnset:find("I picked Briarthorn.", 1, true) and survivingDeaths == 2
        and not noFatalOnset:find("fight began", 1, true),
        "removing the onset from the harvest's evidence leaves the independent combat outcomes: " .. noFatalOnset)
end
ReplayGatheringIncidents()

T.Section("an exact replacement of a tracked item keeps its place in dated Copy")
local function ReplayEquipmentReplacement()
    ns.WipeData()
    local first = ns.DayStart(mock.now) + T.DAY + 9 * 3600
    local nextDay, later = first + T.DAY, first + 2 * T.DAY
    mock.now = first
    local route = ns.Journey.Begin(ns.ownGUID, first, 20, westfall.mapID)
    route.segments = { Stop(first, 600), Stop(nextDay, 600), Stop(later, 600) }
    route.sittings = ns.Sittings.Lines({ { from = first, to = first + 600 },
        { from = nextDay, to = nextDay + 600 }, { from = later, to = later + 600 } })
    local prior, new, ordinary = "Item-1-0-A001", "Item-1-0-A002", "Item-1-0-A003"
    local blade = "|Hitem:2848|h[Copper Blade]|h"
    local sword = "|Hitem:1829|h[Steel Sword]|h"
    ns.Workmanship.Add(route, { kind = "craft", t = first + 30, itemID = 2848, itemGUID = prior,
        link = blade, name = "Copper Blade", quantity = 1 }, westfall)
    ns.Workmanship.Wear(route, prior, 20, first + 60)
    local visit = ns.Instances.New({ me = ns.ownGUID, name = "Test Quarry", instanceID = 900,
        startedAt = nextDay, endedAt = nextDay + 150, pulls = {
            { id = 1, name = "the overseer", start = nextDay + 10, stop = nextDay + 40, outcome = "failure" },
            { id = 1, name = "the overseer", start = nextDay + 70, stop = nextDay + 130, outcome = "success" },
        } })
    ns.History.RecordRevision(ns.ownGUID, visit, "visits")
    local change = ns.Journey.Append(route, "upgrades", { t = nextDay + 180, link = sword, itemGUID = new,
        key = ns.Upgrades.Key(sword), was = { link = blade, story = prior } }, westfall)
    local plain = "|Hitem:1818|h[Plain Sword]|h"
    ns.Journey.Append(route, "upgrades", { t = later + 30, link = plain, itemGUID = ordinary,
        key = ns.Upgrades.Key(plain), was = { link = sword } }, westfall)
    mock.now = later + 620
    ns.Journey.Touch()
    if page.outingDetails then ns.UI.YourDiary.ToggleOutingDetails(page.outingDetails) end
    local words = CopyBody(nextDay)
    local success = words:find("the encounter ended in victory", 1, true)
    local replacement = words:find("I replaced my Copper Blade with Steel Sword.", 1, true)
    Check(success and replacement and success < replacement,
        "the recorded replacement follows the encounter without claiming an unobserved provenance: " .. words)
    local ordinaryReading = CopyBody(later)
    Check(not ordinaryReading:find("Plain Sword", 1, true), "an unrelated equipment swap stays out of the main reading")
    Expand()
    Check(CopyBody(later):find("I replaced my Steel Sword with Plain Sword.", 1, true),
        "the routine swap remains in Details")

    mock.now = later + 700 + ns.Sittings.GAP
    ns.UI.YourDiary.BookText.Settle(mock.now)
    if page.outingDetails then ns.UI.YourDiary.ToggleOutingDetails(page.outingDetails) end
    local settled = CopyBody(nextDay)
    Check(settled:find("I replaced my Copper Blade with Steel Sword.", 1, true), "settled Copy keeps the exact replacement")
    change.was.link = "|Hitem:2848|h[Reforged Blade]|h"
    ns.Journey.Revise(route, "upgrades", change)
    local repaired = CopyBody(nextDay)
    Check(repaired:find("I replaced my Reforged Blade with Steel Sword.", 1, true)
        and repaired:find("the encounter ended in victory", 1, true)
        and not repaired:find("I replaced my Copper Blade", 1, true),
        "revising the replaced item's label leaves the separate encounter intact: " .. repaired)
    change.was = nil
    ns.Journey.Revise(route, "upgrades", change)
    local worn = CopyBody(nextDay)
    Check(worn:find("I put on Steel Sword.", 1, true)
        and worn:find("the encounter ended in victory", 1, true)
        and not worn:find("Reforged Blade", 1, true),
        "removing the previous-item evidence leaves the independent wear and encounter: " .. worn)
end
ReplayEquipmentReplacement()

T.Section("a later quest ending leaves earlier counted work on its own date")
local function ReplayDatedQuestAdvance()
    ns.WipeData()
    local day = ns.DayStart(mock.now) + T.DAY + 9 * 3600
    local middle, ending = day + T.DAY, day + 2 * T.DAY
    mock.now = day
    local j = ns.Journey.Begin(ns.ownGUID, day, 20, westfall.mapID)
    local visits = {}
    for _, at in ipairs({ day, middle, ending }) do
        visits[#visits + 1] = { from = at, to = at + 600 }
        j.segments[#j.segments + 1] = Stop(at, 600)
    end
    j.sittings = ns.Sittings.Lines(visits)
    local name, quest, ordinary = "The Missing Charts", 99810, 99811
    local function Step(id, title, at, state, objective)
        return ns.Journey.Append(j, "questEpisodes", { t = at, questID = id, cycle = id,
            state = state, title = title, acceptedAt = day + 10, objective = objective }, westfall)
    end
    local function ReadCount(id, at, before, have, first, label)
        local change = { index = 1, kind = "item", key = label, from = first, to = have, need = 3, done = have == 3 }
        if first then change.wasDone = first == 3 end
        return ns.Journey.Append(j, "questObjectiveObservations", { t = at, questID = id, cycle = id,
            from = before, changes = { change } }, westfall)
    end
    Step(quest, name, day + 10, "accepted")
    ReadCount(quest, day + 40, nil, 1, nil, "roll of charts")
    ns.Workmanship.Add(j, { kind = "craft", t = middle + 90, quantity = 1, itemID = 4496,
        itemGUID = "Item-1-0-ABCD", name = "Small Brown Pouch", profession = "Tailoring" }, westfall)
    ns.Workmanship.Wear(j, "Item-1-0-ABCD", 12, middle + 100)
    ReadCount(ordinary, middle + 110, nil, 1, nil, "twig")
    Step(ordinary, "Dry Kindling", middle + 120, "progress", { index = 1, from = 1, to = 2, need = 3 })
    ReadCount(ordinary, middle + 120, middle + 110, 2, 1, "twig")
    Step(quest, name, middle + 240, "progress", { index = 1, from = 1, to = 2, need = 3 })
    local observation = ReadCount(quest, middle + 240, day + 40, 2, 1, "roll of charts")
    Step(quest, name, ending + 110, "objectivesMet")
    ReadCount(quest, ending + 110, middle + 240, 3, 2, "roll of charts")
    Step(quest, name, ending + 215, "turnedIn")
    mock.now = ending + 660
    ns.Journey.Touch()
    if page.outingDetails then Diary.ToggleOutingDetails(page.outingDetails) end
    local progress = "I had two of the three rolls of charts I needed for “The Missing Charts”."
    local words = CopyBody(middle)
    local craft, work = words:find("Small Brown Pouch", 1, true), words:find(progress, 1, true)
    Check(craft and work and craft < work and not words:find("Dry Kindling", 1, true)
        and not words:find("turned it in", 1, true), "dated Copy keeps the verified advance after making the pouch: " .. words)
    Check(not CopyBody(day):find(progress, 1, true), "the earlier date leaves the subsequent progress in its own date")
    Check(not CopyBody(ending):find(progress, 1, true), "the later outcome leaves the progress in its own date")

    mock.now = ending + 600 + ns.Sittings.GAP + 120
    Diary.BookText.Settle(mock.now)
    words = CopyBody(middle)
    Check(words:find(progress, 1, true), "settlement keeps the counted progress on its own date")
    ns.History.EraseRevision(ns.ownGUID, ns.History.Ref(observation, "questObjectiveObservations"))
    ns.PublishedBook.InvalidateSource(ns.ownGUID, ns.History.Ref(observation, "questObjectiveObservations"))
    local repaired = CopyBody(middle)
    Check(repaired:find("Small Brown Pouch", 1, true) and not repaired:find(progress, 1, true),
        "removing the count evidence leaves the independent craft: " .. repaired)
end
ReplayDatedQuestAdvance()

T.Section("an open quest with observed work has a beginning in dated Copy")
local function ReplayUnfinishedQuest()
    ns.WipeData()
    local day = ns.DayStart(mock.now) + T.DAY + 9 * 3600
    mock.now = day
    local j = ns.Journey.Begin(ns.ownGUID, day, 20, westfall.mapID)
    j.segments[#j.segments + 1] = Stop(day, 600)
    j.sittings = ns.Sittings.Lines({ { from = day, to = day + 600 } })
    local id, name = 99812, "Shore Supplies"
    ns.Journey.Append(j, "questEpisodes", {
        t = day + 30, questID = id, cycle = id, state = "accepted", title = name,
    }, westfall)
    ns.Journey.Append(j, "questEpisodes", {
        t = day + 50, questID = id + 1, cycle = id + 1, state = "accepted", title = "The Unread Notice",
    }, westfall)
    ns.Journey.Append(j, "questObjectiveObservations", {
        t = day + 90, questID = id, cycle = id,
        changes = { { index = 1, kind = "item", key = "crate of supplies", to = 1, need = 2, done = false } },
    }, westfall)
    mock.now = day + 660
    ns.Journey.Touch()
    local words = CopyBody(day)
    Check(words:find("I took on “Shore Supplies”.", 1, true) and not words:find("turned in", 1, true)
        and not words:find("ready to turn in", 1, true) and not words:find("The Unread Notice", 1, true),
        "dated Copy keeps the named beginning without inventing the ending: " .. words)
end
ReplayUnfinishedQuest()
