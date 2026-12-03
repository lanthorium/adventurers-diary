-- Previewed paper, native cue ownership and exact links using the real UI.
local T = ...
local mock = T.mock
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()
local UI = ns.UI
local Slip, Audio, Slot = UI.MemorableSlip, UI.MemorableAudio, UI.NotificationSlot

local beforeTime, beforePlay, beforeStop, beforeAfter = GetTime, PlaySound, StopSound, C_Timer.After
local now, timers, played, stopped = 100, {}, {}, {}
_G.GetTime = function() return now end
_G.PlaySound = function(kit, channel)
    played[#played + 1] = { kit, channel }
    return true, 79
end
_G.StopSound = function(handle) stopped[#stopped + 1] = handle end
C_Timer.After = function(delay, fn) timers[#timers + 1] = { at = now + delay, fn = fn } end

local function Advance(seconds)
    local ending = now + seconds
    while true do
        local nextIndex
        for i, timer in ipairs(timers) do
            if timer.at <= ending and (not nextIndex or timer.at < timers[nextIndex].at) then nextIndex = i end
        end
        if not nextIndex then break end
        local nextTimer = table.remove(timers, nextIndex)
        now = nextTimer.at
        nextTimer.fn()
    end
    now = ending
end

local view = { title = "A new pair of boots", context = "Ironbound Boots", details = "Kept after the market closed." }
local notice = { ownerGUID = ns.ownGUID, occurredAt = ns.Now(), ref = "boots", source = "test-boots" }

Section("the text is ready at first paint and the ink settles")
local ended = 0
local function Done()
    ended = ended + 1
    Slip.Hide()
end
local function Show(flat, mayPlay)
    Check(Slip.Show(notice, view, 7, flat, function() return mayPlay end, Done), "the paper was shown")
    return AdventurersDiaryFreshInkFrame
end
local frame = Show(false, true)
Eq(frame.title:GetText(), view.title, "title at first paint")
Eq(frame.context:GetText(), view.context, "context at first paint")
Check(frame.open:IsShown() and frame.dismiss:IsShown(), "immediate controls")
Eq(#played, 0, "silence at first paint")
Check(not frame.ink[1]:IsShown(), "ink starts clear")
Check(frame:GetScript("OnUpdate") ~= nil, "one entrance clock")

Advance(0.13)
Eq(#played, 1, "one sound at the beginning of the trace")
Eq(played[1][1], 3093, "the writing sound kit")
Eq(played[1][2], "SFX", "the effects channel")
Advance(0.36)
frame:GetScript("OnUpdate")(frame, 0.36)
Check(frame.ink[1]:IsShown() and not frame.ink[#frame.ink]:IsShown(), "part of the flourish is revealed")
Advance(0.50)
frame:GetScript("OnUpdate")(frame, 0.50)
Check(frame.ink[#frame.ink]:IsShown() and not frame:GetScript("OnUpdate"), "the final mark is static")

Advance(6.02)
Check(frame:GetScript("OnUpdate") ~= nil and frame:IsShown(), "the slip fades after seven seconds")
Advance(0.18)
frame:GetScript("OnUpdate")(frame, 0.18)
Eq(ended, 1, "the slip finished")
Eq(stopped[1], 79, "only the owned handle was stopped")

Section("flat paper stays static, defers dismissal on hover and keeps sound")
Show(true, true)
Check(frame.ink[#frame.ink]:IsShown() and not frame:GetScript("OnUpdate"), "flat first paint")
frame.mouseOver = true
frame.open:GetScript("OnEnter")(frame.open)
Advance(7.5)
Eq(#played, 2, "flat paper still plays the cue")
Check(frame:IsShown(), "hover pauses the timer")
frame.mouseOver = false
frame.open:GetScript("OnLeave")(frame.open)
Advance(1.49)
Check(frame:IsShown(), "the link retains reading time after leaving")
Advance(0.02)
Check(not frame:IsShown() and not frame:GetScript("OnUpdate"), "flat paper closes without a fade")

Show(true)
frame.mouseOver = true
frame.open:GetScript("OnEnter")(frame.open)
Advance(27.01)
Check(not frame:IsShown(), "a parked pointer cannot hold it indefinitely")
frame.mouseOver = false

Section("cancelled or unavailable sound is silent without a fallback")
local samples = #played
Show(false, true)
local oldEntrance = frame:GetScript("OnUpdate")
Advance(0.1)
Slip.Hide()
Advance(0.2)
Eq(#played, samples, "dismissal invalidates the 120 ms callback")
Show(true)
oldEntrance(frame, 0.3)
Check(frame.ink[#frame.ink]:IsShown() and not frame:GetScript("OnUpdate"), "a stale entrance cannot animate the next slip")
Slip.Hide()

local kit = SOUNDKIT.IG_WRITE_QUEST
SOUNDKIT.IG_WRITE_QUEST = nil
Audio.Begin(function() return true end)
Advance(0.13)
Eq(#played, samples, "the existing list-select fallback is untouched by Fresh Ink")
SOUNDKIT.IG_WRITE_QUEST = kit
Audio.Begin(function() return true end)
local delayedCue = table.remove(timers).fn
now = now + 0.81
delayedCue()
Eq(#played, samples, "a stalled frame never replays the scratch late")
_G.PlaySound = nil
Audio.Begin(function() return true end)
Advance(0.13)
Eq(#played, samples, "the native playback API is optional")
local stoppedCount = #stopped
_G.PlaySound = function() return false, 123 end
Audio.Begin(function() return true end)
Advance(0.13)
Audio.Cancel()
Eq(#stopped, stoppedCount, "a rejected sound never owns a handle")
_G.PlaySound = function() return true end
Audio.Begin(function() return true end)
Advance(0.13)
Audio.Cancel()
Eq(#stopped, stoppedCount, "an accepted sound without a handle stops nothing")

Section("the shared slot excludes reunion and Fresh Ink overlap")
Check(Slot.Take("memorable"), "Fresh Ink reserved the shared slot")
Check(not Slot.Take("reunion"), "a second slip could not reserve the slot")
Slot.Release("reunion")
Check(Slot.HeldBy("memorable"), "only the owner can release it")
Slot.Release("memorable")
Check(Slot.HeldBy(nil) and Slot.Take("reunion"), "the next card can now take the spot")
Slot.Release("reunion")

Section("the inline link stays on the current page until deliberately opened")
local stored = { [notice.ref] = view }
ns.Memorable.Register(notice.source, {
    resolve = function(owner, ref) return owner == ns.ownGUID and stored[ref] or nil end,
    qualify = function() return nil end,
})
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
Check(not UI.Pad.Owns(frame), "a passive slip never takes the pad")
UI.ShowSettings("memorable")
local journal = UI.JournalFrame()
local page = UI.SettingsPage()
local settingsBefore = page:Section()
local function ShowAll(widget)
    widget:Show()
    for _, child in ipairs({ widget:GetChildren() }) do ShowAll(child) end
end
ShowAll(page.panes.memorable)
Check(Slip.ShowInline(notice, view, 7, Slip.HideInline), "the in-book link is shown")
Eq(page:Section(), settingsBefore, "there is no automatic page turn")
Check(not frame:IsShown(), "the link never floats over the book")
local scope = UI.Pad.Top()
Check(scope and scope.focus.groups.memorable, "the link can be reached from the book")
Check(scope.focus:Current().key ~= "memorable", "the notice did not move controller focus")
local catcher = UI.Pad.Catcher(journal)
local function Press(host, key)
    mock.PadPress(host, key, true)
    mock.PadPress(host, key, false)
end
Press(catcher, "PADDRIGHT")
Press(catcher, "PADDRIGHT")
Eq(scope.focus:Current().key, "memorable", "the D-pad reaches the new View link")
Press(catcher, "PAD1")
Eq(UI.JournalView(), "journey", "the deliberate action opens Your Diary")
local recordScope = UI.Pad.Top()
Eq(recordScope and recordScope.key, "memorableEntry", "focus is on the saved read view")
local focus = recordScope.host()
Eq(focus.title:GetText(), view.title, "the exact resolved title")
Eq(focus.details:GetText(), view.details, "the exact saved details")
Press(UI.Pad.Catcher(focus), "PAD2")
Check(not focus:IsShown() and journal:IsShown(), "back dismisses the read view without closing the diary")

Check(UI.EntryLink.Open(notice), "a valid stored link remains usable")
stored[notice.ref] = nil
ns.Fire("SD_MEMORABLE_INVALIDATED")
Check(not focus:IsShown() and focus.context:GetText() == "", "a deleted source disappears from the read view")
Check(not UI.EntryLink.Open(notice), "a stale reference opens no substitute")
Check(not UI.EntryLink.Open({ preview = true }), "a preview has no saved destination")

Section("a selected plate marks the exact saved record, even with another level open")
local thenAt = mock.now - 900
T.F.SELF.level = 11
mock.SetUnit("player", T.F.SELF)
ns.db.journey[ns.ownGUID] = nil
local journey = ns.Journey.Begin(ns.ownGUID, thenAt, 10, 1412)
journey.segments[1] = { kind = "stop", from = thenAt, to = thenAt + 299, mapID = 1412,
    x = 0.4, y = 0.6, seconds = 299, levelFrom = 10, levelTo = 10 }
journey.segments[2] = { kind = "stop", from = thenAt + 300, to = thenAt + 600, mapID = 1412,
    x = 0.5, y = 0.7, seconds = 300, levelFrom = 11, levelTo = 11 }
journey.levels[11] = { at = thenAt + 300, mapID = 1412, x = 0.5, y = 0.7 }
local boots = { t = thenAt + 150, level = 10, x = 0.4, y = 0.6, mapID = 1412,
    link = "|cff0070dd|Hitem:2059::::::::10:::::|h[Ironbound Boots]|h|r", equipmentDiscovery = true }
journey.firsts = { rare = boots }
ns.Journey.Touch()
view.recordedAt, view.record, view.mapID = boots.t, boots, boots.mapID
stored[notice.ref] = view
ns.UI.RefreshJourneyPage()
local diaryPage = UI.JourneyPage()
Check(#diaryPage.recap.entries >= 2, "the character has a newer level to read")
UI.YourDiary.OpenLevel(#diaryPage.recap.entries)

Check(UI.EntryLink.Open(notice), "the record's link opens from a different level")
Eq(diaryPage.recap.entries[diaryPage.open].level, 10, "the stored time selects its level")
Check(not focus:IsShown(), "a selected record is shown in place")
local target = diaryPage.plates[1]:MarkForRecord(boots)
Check(target ~= nil, "the real plate renders the saved item mark")
local ruby
for _, child in ipairs({ target:GetChildren() }) do
    if child:IsShown() then ruby = child end
end
Check(ruby and ruby:GetParent() == target, "the static mark marks the item")
local copy = {}
for key, value in pairs(boots) do copy[key] = value end
Eq(diaryPage.plates[1]:MarkForRecord(copy), nil, "matching times and names do not identify another saved record")

UI.YourDiary.OpenLevel(#diaryPage.recap.entries)
Check(not ruby:IsShown(), "changing pages clears the mark before a button is reused")
view.record = copy
Check(UI.EntryLink.Open(notice), "a record outside the selected marks can still be read")
Check(focus:IsShown() and not ruby:IsShown(), "the focus sheet never marks another record")
Check(focus.when:GetText():find(UI.Format.Clock(boots.t), 1, true), "the fallback gives the saved time")

Section("a deliberate settings preview has a pad dismissal and no entry link")
Show(true)
local entryHeight = frame:GetHeight()
Slip.Hide()
Check(Slip.Show({ preview = true }, view, 7, true, function() return false end, Done), "preview is shown")
Check(not frame.open:IsShown(), "preview has no pretend entry link")
Check(frame:GetHeight() < entryHeight, "preview uses only the space needed for its text")
Eq(UI.Pad.Top().key, "memorablePreview", "preview opened by the player takes its own scope")
Press(UI.Pad.Catcher(frame), "PAD2")
Check(not frame:IsShown() and journal:IsShown(), "the preview closes without closing the book")

UI.ShowSettings("memorable")
local beforeFalling = IsFalling
_G.IsFalling = function() return false end
ns.Fire("SD_WORLD_SETTLED")
page.memorablePreview:Click("LeftButton")
Check(frame:IsShown() and Slot.HeldBy("memorable"), "the settings link opens and reserves the preview")
frame.dismiss:Click("LeftButton")
Check(Slot.HeldBy(nil), "the mouse close releases the notification slot")
Check(not frame:IsShown() and journal:IsShown(), "the mouse close leaves the book open")
_G.IsFalling = beforeFalling

local instantHeight = frame.context.GetStringHeight
frame.context.GetStringHeight = function() return 52 end
Show(true)
Check(frame:GetHeight() > entryHeight, "the paper grows for a wrapped location or item name")
frame.context.GetStringHeight = instantHeight
Slip.Hide()

C_Timer.After = beforeAfter
_G.GetTime, _G.PlaySound, _G.StopSound = beforeTime, beforePlay, beforeStop
