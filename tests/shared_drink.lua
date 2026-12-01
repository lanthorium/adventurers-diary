local T = ...
local mock, F, Section, Check, Eq = T.mock, T.F, T.Section, T.Check, T.Eq

-- Client templates, with the item argument reordered in the other-player line.
_G.DRUNK_MESSAGE_ITEM_SELF2 = "You feel a little tipsy from the %s."
_G.DRUNK_MESSAGE_ITEM_OTHER2 = "After the %2$s, %1$s looks tipsy."
_G.DRUNK_MESSAGE_OTHER2 = "%s looks tipsy."
_G.DRUNK_MESSAGE_ITEM_OTHER1 = "%s looks sober after the %s."
_G.CheckInteractDistance = function(unit) return mock.units[unit] and mock.units[unit].close ~= false end
_G.GetUnitSpeed = function() return 0 end

local ns = T.Boot()
local me, start = ns.ownGUID, mock.now
local j = ns.Journey.Begin(me, start - 5, 12, 1412)
local alda = F.Like(F.STRANGER, { name = { "Alda", "Reed" } })
local mira = F.Like(F.FRIEND, { name = { "Mira", "Walker" } })
local selfLine = "You feel a little tipsy from the Mountain Ale."
local aldaLine = "After the Mountain Ale, Alda Reed looks tipsy."
local miraLine = "After the Mountain Ale, Mira Walker looks tipsy."

local function System(text, guid)
    mock.fire("CHAT_MSG_SYSTEM", text, "", "", "", "", "", 0, 0, "", 0, 1, guid)
end

local function Records() return ns.Journey.List(j, "sharedDrinks") end

local function Rows(guid)
    local rows = {}
    for _, row in ipairs(ns.Interactions.For(guid) or {}) do
        if row.type == "shared_drink" then rows[#rows + 1] = row end
    end
    return rows
end

local function Later(seconds)
    mock.now = mock.now + seconds
end

mock.zone, mock.subZone, mock.mapID = "Mulgore", "Bloodhoof Village", 1412
mock.position = { x = 0.42, y = 0.36 }
mock.resting = true
mock.SetUnit("target", alda)
mock.SetUnit("nameplate1", mira)

Section("the drink belongs to players who actually drank")
System(selfLine)
Eq(#Records(), 0, "a solo drink does not count")
System("Alda Reed looks tipsy.")
System("Alda Reed looks sober after the Mountain Ale.")
mock.fire("CHAT_MSG_SAY", aldaLine, "Alda Reed")
Eq(#Records(), 0, "generic intoxication, sobering and player chat do not prove a drink")
Later(5)
System(aldaLine)
Eq(#Rows(alda.guid), 1, "the paired system messages produce a People timeline moment")
Eq(#Rows(mira.guid), 0, "nearby witnesses are not drinking companions")
Later(5)
System(miraLine, mira.guid)
System(aldaLine)
Eq(#Rows(alda.guid), 1, "repeated notices from the same stop do not add another row")
Eq(#Rows(mira.guid), 1, "a later participant belongs to the same round")
Check(not Rows(alda.guid)[1].excerpt, "the system message itself is not stored")
Check(ns.Diary.Add(alda.guid, { quiet = true }), "the drinking companion can be added later")
local timeline
for _, item in ipairs(ns.Timeline.For(alda.guid)) do
    if item.row and item.row.type == "shared_drink" then timeline = item; break end
end
Check(timeline, "the shared drink appears in the People timeline")
local together = ns.UI.StoryText.For(timeline, alda.guid)
Check(together and together.passage:find("Alda Reed", 1, true), "Together Diary tells the shared moment")
local miraStory = ns.UI.StoryText.For({ row = Rows(mira.guid)[1] }, mira.guid)
Eq(miraStory.encounterRef, together.encounterRef, "both companions link to the same gathering")
Check(ns.JournalMemories.SetEncounterNote(me, { ref = miraStory.encounterRef, at = miraStory.encounterAt,
    mapID = 1412 }, "We stayed until last orders."), "a note can be written from the second companion's page")

Section("the journal and Copy name the same companions once")
Later(90)
ns.UI.ShowJournal(nil, "journey")
ns.UI.RefreshJourneyPage(false)
local diary = ns.UI.YourDiary
Check(diary.OpenOutingAt(start + 5), "the drink has a dated outing even without route travel")
local page = ns.UI.JourneyPage()
local entry = page.recap.entries[page.open]
local words = "I had a drink with Alda Reed and Mira Walker in Bloodhoof Village."
local function HasWords(value) return value and diary.PlainOutingText(value):find(words, 1, true) end
local seen = 0
for _, item in ipairs(diary.EntryItems(page.recap, page.now, page.fights)) do
    if HasWords(item.text) then seen = seen + 1 end
end
Eq(seen, 1, "the book places the shared drink once")
local original = StaticPopup_Show
_G.StaticPopup_Show = function(...)
    local dialog = original(...)
    dialog.EditBox = { SetMultiLine = function() end, SetFocus = function() end, HighlightText = function() end,
        SetText = function(self, value) self.text = value end }
    return dialog
end
assert(diary.OutingCopyItem(page, entry)).action()
Check(HasWords(mock.popups[#mock.popups].EditBox.text), "Copy includes the same journal wording")
Check(mock.popups[#mock.popups].EditBox.text:find("We stayed until last orders.", 1, true),
    "the shared note appears in Copy")

Section("a new stop needs fresh confirmation and nearby unambiguous company")
Later(600)
local before = #Records()
mock.SetUnit("target", nil)
mock.SetUnit("party1", F.Like(alda, { close = false }))
System(aldaLine, alda.guid)
System(selfLine)
Eq(#Records(), before, "a far party member cannot share the moment")
mock.SetUnit("party1", nil)
mock.SetUnit("target", alda)
mock.SetUnit("focus", F.Like(F.PUG, { name = { "Alda", "Reed" }, close = false }))
System(aldaLine)
Eq(#Records(), before, "an ambiguous name cannot supply a companion")
mock.SetUnit("focus", nil)
System(aldaLine, mira.guid)
System(mock.secret(aldaLine))
Eq(#Records(), before, "mismatched sender GUID and restricted messages are ignored")
mock.fire("PLAYER_STARTED_MOVING")
System(aldaLine)
Eq(#Records(), before, "moving breaks a pending pair")
Later(90)
System(selfLine)
Eq(#Records(), before, "the expired companion is not carried into a new round")
mock.resting = false
System(aldaLine)
Eq(#Records(), before, "a pass outside a rest area does not count")
mock.resting = true
System(aldaLine)
System(selfLine)
Eq(#Rows(alda.guid), 2, "a later stop records a new shared drink even with the same person")

Section("proximity is checked again when the player's drink completes the pair")
Later(600)
mock.fire("PLAYER_UPDATE_RESTING")
before = #Records()
System(aldaLine)
mock.SetUnit("target", F.Like(alda, { close = false }))
System(selfLine)
Eq(#Records(), before, "a drinker who left is not named")
mock.SetUnit("target", alda)
ns.SetSetting("keepRoute", false)
System(aldaLine)
System(selfLine)
Eq(#Records(), before, "a stopped route does not retain a gathering")
Eq(#Rows(alda.guid), 2, "a stopped route does not leave a stray People row")
ns.SetSetting("keepRoute", true)

Section("the window follows each person's most recent evidence")
mock.fire("PLAYER_UPDATE_RESTING")
System(aldaLine)
Later(55)
System(miraLine)
Later(10)
System(selfLine)
Eq(#Records(), before + 1, "the still-fresh drink was paired")
Eq(Records()[#Records()].guid, mira.guid, "a stale drink nearby was left out")
Later(600)
mock.fire("PLAYER_UPDATE_RESTING")
System(selfLine)
Later(55)
System(selfLine)
Later(10)
System(aldaLine)
Eq(#Rows(alda.guid), 3, "a fresh second drink by the player can pair")

Section("forgetting a companion removes that companion's evidence")
ns.ForgetEverywhere(alda.guid)
Eq(#Rows(alda.guid), 0, "the companion's timeline rows are gone")
for _, record in ipairs(Records()) do Check(record.guid ~= alda.guid, "the companion's diary evidence is gone") end
Eq(#Rows(mira.guid), 2, "forgetting one companion preserves the other")
ns.UI.RefreshJourneyPage(false)
Check(diary.OpenOutingAt(start + 5), "the other companion still has a dated gathering")
page = ns.UI.JourneyPage()
assert(diary.OutingCopyItem(page, page.recap.entries[page.open])).action()
local remaining = mock.popups[#mock.popups].EditBox.text
Check(not remaining:find("Alda Reed", 1, true), "Copy drops the forgotten companion")
Check(remaining:find("I had a drink with Mira Walker", 1, true), "Copy keeps the remaining companion")
Check(remaining:find("We stayed until last orders.", 1, true), "the gathering keeps its authored note")
