local T = ...
local mock = T.mock
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()
local J, Pad = ns.UI.Journal, ns.UI.Pad
local History = ns.GearHistory

local wearer = "Player-0000-00129301"
local other = "Player-0000-00129302"
for guid, name in pairs({ [wearer] = "Brindle", [other] = "Pinefold" }) do
    ns.Characters.Observe(guid, { first = name, level = 42, faction = "Horde" })
    ns.Diary.Add(guid, { source = "test" })
end

local function Item(id, name)
    return { link = ("|cff1eff00|Hitem:%d:0:0:0|h[%s]|h|r"):format(id, name), icon = id + 5000 }
end
local old = { [16] = Item(155, "Old hammer") }
local newer = {}
for i = 1, 19 do newer[i] = Item(200 + i, "Travel gear " .. i) end
local latest = { [1] = Item(18, "New hat"), [16] = Item(19, "New hammer") }

Section("the latest found gear is on the page with the game's art and tooltip")
mock.now = 1795000000
History.Record(wearer, old)
mock.now = mock.now + 8000
History.Record(wearer, newer)
ns.UI.ShowJournal(wearer, "people")
local book = ns.UI.JournalFrame()
local profile = J.journal.profile
local gear = profile.gear
Check(gear and profile.timeline.data[2].clippings == gear, "the outfit is missing below the person's clippings")
Eq(#gear.visibleSlots, 19, "the outfit is not complete")
Eq(gear.index, 2, "the first view is not the latest outfit")
Check(gear.frame:GetHeight() <= profile.timeline:GetHeight(), "the outfit cannot fit on the page")
local a, b = gear.visibleSlots[10], gear.visibleSlots[11]
Check(a.x + a:GetWidth() <= gear.frame:GetWidth(), "the last icon in the first row overflows")
Check(a.y < b.y and a.x > b.x, "the icons do not wrap")
local first = gear.visibleSlots[1]
Eq(first.icon.recorded.calls.SetTexture[1], newer[1].icon, "the inspected native icon was not shown")
first:GetScript("OnEnter")(first)
Eq(GameTooltip.link, newer[1].link, "the game's item tooltip did not get the saved link")
Check(GameTooltip.shown, "the item tooltip did not show")
first:GetScript("OnLeave")(first)
Check(not GameTooltip.shown, "the tooltip stayed after leaving the item")
Check(gear.earlier:IsShown() and not gear.later:IsShown(), "the latest view has the wrong history actions")
local earlierY, laterY = gear.earlier.y, gear.later.y

Section("browsing history stays put as new gear is observed")
gear.earlier:Click()
Eq(gear.index, 1, "the earlier outfit did not open")
local pastDate = gear.date:GetText()
Eq(#gear.visibleSlots, 1, "gear from the newer outfit is still shown")
Eq(gear.visibleSlots[1].link, old[16].link, "the old outfit's hammer is missing")
Eq(gear.later.y, laterY, "the history controls moved when the number of item rows changed")
mock.now = mock.now + 8000
History.Record(wearer, latest)
Eq(gear.index, 1, "a new sighting changed the outfit being read")
Eq(gear.date:GetText(), pastDate, "the historic outfit's date changed")
gear.later:Click()
gear.later:Click()
Eq(gear.index, 3, "could not browse to the latest from the earlier outfit")
Eq(gear.visibleSlots[1].link, latest[1].link, "the latest observed hat was not shown")
Eq(gear.earlier.y, earlierY, "the earlier control moved when the number of item rows changed")
mock.now = mock.now + 3600
History.Record(wearer, latest)
Eq(gear.date:GetText(), ns.Fmt(ns.L["Seen wearing this %s"], ns.UI.Format.At(mock.now)),
    "reconfirming the latest outfit did not update the visible date")

Section("controller focus reaches icons and history links and leaves their story in place")
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
local catcher = Pad.Catcher(book)
local function Press(key)
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end
local focus = Pad.Scope("people").focus
Check(focus:Focus("gear", "page"), "the gear heading is missing from the person's page focus")
Press("PAD1")
Eq(focus:Current().group, "gear", "A did not enter the gear clipping")
Eq(GameTooltip.link, latest[1].link, "the focused icon did not show its tooltip")
Check(not focus:Current().frame:GetScript("OnClick"), "the item can be clicked")
Press("PAD1")
Eq(focus:Current().key, "slot:1", "A on an item moved the focus")
Press("PADDRIGHT")
Eq(GameTooltip.link, latest[16].link, "right did not show the next item's tooltip")
Press("PADDUP")
Eq(focus:Current().key, "earlier", "up did not reach the earlier action")
Press("PAD1")
Eq(gear.index, 2, "A did not turn to the earlier outfit")
Press("PAD1")
Eq(gear.index, 1, "A did not reach the oldest outfit")
Eq(focus:Current().key, "later", "at the oldest outfit there is no way back to later gear")
Press("PAD2")
Eq(focus:Current().key, "gear", "B did not return to the gear heading in their story")
Check(not GameTooltip.shown, "the item tooltip remained on the page")

mock.inCombat = true
mock.fire("PLAYER_REGEN_DISABLED")
Check(not catcher:IsShown(), "a gear controller catcher stayed up in combat")
mock.inCombat = false
mock.fire("PLAYER_REGEN_ENABLED")
ns.UI.SelectPerson(other)
local entry = profile.timeline.data[2]
Check(not (entry and entry.clippings == gear), "someone else's gear stayed on the new page")
Check(not focus:Focus("gear", "page"), "the pad can reach a gear heading without recorded gear")
ns.UI.SelectPerson(wearer)
Eq(gear.index, 3, "returning to the wearer did not show the latest")

Section("A new clipping preserves the part of the story being read")
ns.UI.SelectPerson(other)
for i = 1, 20 do
    ns.Notes.Add(other, "A note from the road " .. i, { time = mock.now - i * 3600 })
end
ns.UI.RefreshTimeline()
local list = profile.timeline
local position = list.data[1].height + 50
list:SetPosition(position)
Eq(list.pos, position, "the diary scrolled into this person's story")
History.Record(other, newer)
Eq(list.pos, position + list.data[2].height, "new gear above the story keeps the reader at the same spot")
