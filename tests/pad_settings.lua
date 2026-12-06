-- The settings with the pad (UI/Settings/Pad.lua; .claude/controller-plan.md,
-- step 3): the sections down the left, the open one's settings found on its
-- pane, switches, scales and numbers, faded settings passed over, back and
-- out with B, the title after a ribbon turn, and the book stepping aside
-- for Blizzard's popup.

local T = ...
local mock = T.mock
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()

local Pad = ns.UI.Pad
local J = ns.UI.Journal

-- Exercise the space a wrapped translation takes in each long settings pane.
local Text, CityName = ns.Style.Text, ns.CityName
local cityNames = {}
local cities = ns.SightingCapture.Cities()
for i, city in ipairs(cities) do cityNames[city.key] = "City " .. string.char(64 + i) end
ns.CityName = function(key) return cityNames[key] or CityName(key) end
local trailingHint = ns.Fmt(ns.L["Sightings count only while “%s” is on."], ns.L["Notice nearby players"])
local units = ns.L["lines"]
ns.Style.Text = function(...)
    local text = Text(...)
    local GetStringHeight = text.GetStringHeight
    function text:GetStringHeight()
        if self:GetText():find("The first time the diary is written", 1, true) == 1 then return 56 end
        if self:GetText() == "People you remove from the diary stay out." then return 90 end
        if self:GetText() == "City F" then return 42 end
        return GetStringHeight(self)
    end
    local GetStringWidth = text.GetStringWidth
    function text:GetStringWidth()
        if self:GetText() == units then return 50 end
        return GetStringWidth(self)
    end
    return text
end
ns.UI.ShowJournal()
ns.UI.SetJournalView("settings")
local book = ns.UI.JournalFrame()
local page = ns.UI.SettingsPage()
ns.Style.Text, ns.CityName = Text, CityName

-- In the client a frame starts shown; here every widget starts hidden.
local function ShowAll(frame)
    frame:Show()
    for _, child in ipairs({ frame:GetChildren() }) do ShowAll(child) end
end
Section("Interface scrolls to the last setting and keeps its place")
page:ShowSection("interface")
local pane = page.panes.interface
local last = page.showLanguageHint
local scroll, bar = pane:GetChildren()
local viewHeight = scroll.recorded.height
local lastBottom = -last.recorded.points[1].args[4] + last.height
Check(lastBottom > viewHeight, "fixture did not overflow the settings page")
Eq(scroll.child, last:GetParent(), "the overflowing setting is outside the scroll child")
Eq(pane.title:GetParent(), pane, "the title should stay fixed above the scroll area")
Check(bar:IsShown(), "the overflowing settings do not show a scrollbar")
scroll.scripts.OnMouseWheel(scroll, -1)
local scrolled = scroll:GetVerticalScroll()
Check(scrolled > 0, "the wheel did not scroll the page")
page:Refresh()
page:ShowSection("sounds")
page:ShowSection("interface")
Eq(scroll:GetVerticalScroll(), scrolled, "revisiting Interface lost its scroll position")
bar:SetValue(0)
local tooltips = page.tooltips
tooltips.scripts.OnMouseWheel(tooltips, -1)
Eq(scroll:GetVerticalScroll(), scrolled, "the wheel did not scroll over a checkbox")
bar:SetValue(select(2, bar:GetMinMaxValues()))
Check(lastBottom <= scroll:GetVerticalScroll() + viewHeight, "the scrollbar cannot reveal the full last setting")
bar:SetValue(0)
Eq(scroll:GetVerticalScroll(), 0, "the scrollbar did not return to the start")
page:ShowSection("recording")
Section("Recording stays inside the page and scrolls to its last hint")
local recording = page.panes.recording
local recordingScroll, recordingBar = recording:GetChildren()
Check(recordingScroll and recordingScroll.frameType == "ScrollFrame", "Recording needs a bounded scrolling body")
local tail
for _, widget in ipairs(mock.frames) do
    if widget:GetParent() == recordingScroll.child and widget:GetText() == trailingHint then tail = widget end
end
Check(tail ~= nil, "the last Recording hint belongs to the scroll body")
local tailBottom = -tail.recorded.points[1].args[4] + tail:GetStringHeight()
local recordingHeight = recordingScroll:GetHeight()
Check(tailBottom > recordingHeight and recordingBar:IsShown(), "the wrapped Recording fixture should overflow")
local rightEdge = recordingScroll.recorded.points[1].args[3] + recordingScroll:GetWidth()
    + recordingBar.recorded.points[1].args[3] + recordingBar:GetWidth()
Check(rightEdge <= recording:GetWidth(), "the scrollbar fits inside the parchment margin")
local start, limit = recordingBar:GetMinMaxValues()
recordingBar:SetValue(limit)
Check(tailBottom <= recordingScroll:GetVerticalScroll() + recordingHeight, "the last hint is reachable")
page:ShowSection("sounds")
page:ShowSection("recording")
Eq(recordingScroll:GetVerticalScroll(), limit, "reopening Recording preserves its offset")
recordingBar:SetValue(start)
local tall, nextRow = page.cities[cities[6].key], page.cities[cities[7].key]
Check(tall.height == 42, "the right-hand city should wrap")
local tallTop = -tall.recorded.points[1].args[4]
Check(-nextRow.recorded.points[1].args[4] >= tallTop + tall.height, "a taller right city cannot overlap the next row")
local numberRight = page.chatLines.box.recorded.points[1].args[3]
local unitLeft = page.chatLines.unit.recorded.points[1].args[3]
Check(numberRight + unitLeft + page.chatLines.unit:GetStringWidth() <= 0, "the translated number unit fits within the row")
ShowAll(page)
page:Refresh()   -- (one pane shown again, the open section's)

mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
local catcher = Pad.Catcher(book)

local function Press(key)
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end
local function At() return Pad.Top().focus:Current() end
local function Prompt()
    local first = Pad.Top().legend(Pad.Top())[1]
    return first and first[2]
end

local sections = {}
for _, s in ipairs(ns.UI.Settings.Sections()) do sections[#sections + 1] = s.key end

--------------------------------------------------------------------------
Section("the settings page has its own scope, on the sections")

page:ShowSection(sections[1])
Pad.Refresh()
Eq(Pad.Top().key, "settings", "the top scope")
Eq(At().key, "nav:" .. sections[1], "not on the open section's row")
Eq(Prompt(), "Go to the page", "a section row's prompt")

--------------------------------------------------------------------------
Section("landing on a section shows it")

Press("PADDDOWN")
Eq(At().key, "nav:" .. sections[2], "down: not the next section")
Eq(page:Section(), sections[2], "the section landed on not shown")
Press("PADDUP")
Eq(page:Section(), sections[1], "up: not shown")

--------------------------------------------------------------------------
Section("right goes into the settings, on the open section's first")

Press("PADDRIGHT")
Eq(At().group, "pane", "not in the settings")
Eq(At().key, sections[1] .. ":1", "not the open section's first setting")
Eq(At().frame, page.keepRoute, "the first setting of Recording")
Eq(At().kind, "switch", "its kind")

--------------------------------------------------------------------------
Section("A ticks a switch, and the prompt follows it")

local before = ns.Setting("keepRoute")
Eq(Prompt(), before and "Untick" or "Tick", "the prompt before")
Press("PAD1")
Eq(ns.Setting("keepRoute"), not before, "A did not switch it")
Eq(Prompt(), (not before) and "Untick" or "Tick", "the prompt after")
Press("PAD1")
Eq(ns.Setting("keepRoute"), before, "A again did not switch it back")

Press("PADDDOWN")
Check(page.shareWithPlayers and At().frame == page.shareWithPlayers, "down reaches sharing")
Press("PAD1")
Eq(ns.Setting("shareWithPlayers"), false, "A pauses all player sharing")
Eq(AdventurersDiaryDB.settings.shareWithPlayers, false, "the opt-out is saved for every character")
Eq(Prompt(), "Tick", "focus stays on the switch while sharing is paused")
Press("PADDDOWN")
Eq(At().frame, page.storeChat, "down skips all paused sharing controls")
Press("PADDUP")
Eq(At().frame, page.shareWithPlayers, "up returns to sharing")
Press("PAD1")
Eq(ns.Setting("shareWithPlayers"), true, "A resumes sharing")

Press("PADDDOWN")
Eq(At().frame, page.sharePartyQuestHandIns, "down reaches the quest hand-in sharing switch")
Eq(ns.Setting("sharePartyQuestHandIns"), true, "hand-in sharing is on by default")
Press("PAD1")
Eq(ns.Setting("sharePartyQuestHandIns"), false, "A opts out of sharing")
Press("PAD1")
Eq(ns.Setting("sharePartyQuestHandIns"), true, "A enables sharing again")

Press("PADDDOWN")
Eq(At().frame, page.sharePartyQuestObjectives, "down reaches objective completion sharing")
Eq(ns.Setting("sharePartyQuestObjectives"), false, "objective sharing requires its own opt-in")
Press("PAD1")
Eq(ns.Setting("sharePartyQuestObjectives"), true, "A opts into objective sharing")
Press("PADDUP")
Press("PADDUP")
Press("PAD1")
Eq(ns.Setting("sharePartyQuestObjectives"), true, "pausing preserves the character's objective preference")
Eq(ns.Setting("sharePartyQuestHandIns"), true, "pausing preserves the account's hand-in preference")
Press("PAD1")
Press("PADDDOWN")
Press("PADDDOWN")
Eq(At().frame, page.sharePartyQuestObjectives, "resuming makes both controls reachable again")
Press("PAD1")
Eq(ns.Setting("sharePartyQuestObjectives"), false, "A opts out of objective sharing")
Eq(ns.Setting("sharePartyQuestHandIns"), true, "objective sharing leaves the hand-in preference alone")

Press("PADDDOWN")
Eq(At().frame, page.shareTradeItemStories, "down reaches item story sharing")
Eq(ns.Setting("shareTradeItemStories"), false, "item story sharing is off by default")
Press("PAD1")
Eq(AdventurersDiaryDB.settings.shareTradeItemStories, true, "A enables item sharing for all characters")
Press("PADDDOWN")
Eq(At().frame, page.shareTradeItemHistoryOnward, "down reaches permission for later trades")
Eq(ns.Setting("shareTradeItemHistoryOnward"), false, "later trades need separate permission")
Press("PAD1")
Eq(AdventurersDiaryDB.settings.shareTradeItemHistoryOnward, true, "A grants onward permission for all characters")
Press("PADDUP")
Press("PADDUP")
Press("PADDUP")
Press("PADDUP")
Press("PAD1")
Eq(ns.Setting("shareTradeItemStories"), true, "pausing keeps the item sharing preference")
Eq(ns.Setting("shareTradeItemHistoryOnward"), true, "pausing keeps the onward sharing preference")
Press("PAD1")
Press("PADDDOWN")
Press("PADDDOWN")
Press("PADDDOWN")
Eq(At().frame, page.shareTradeItemStories, "resuming restores the item switch")
Press("PAD1")
Eq(ns.Setting("shareTradeItemStories"), false, "A opts out of item sharing")
Eq(ns.Setting("shareTradeItemHistoryOnward"), true, "disabling item sharing keeps the separate onward preference")

--------------------------------------------------------------------------
Section("a number counts with left and right; faded settings are passed over")

ns.SetSetting("storeChat", true)
ns.SetSetting("chatUnlimited", false)
page:Refresh()
Press("PADDDOWN")
Eq(At().frame, page.storeChat, "down: not the next switch")
Press("PADDDOWN")
Eq(At().frame, page.chatLines, "down: not the number")
Eq(At().kind, "number", "its kind")
local lines = ns.Setting("chatLines")
Press("PADDRIGHT")
Eq(ns.Setting("chatLines"), lines + 1, "right did not count up")
Eq(At().frame, page.chatLines, "right moved off the number")
Press("PADDLEFT")
Eq(ns.Setting("chatLines"), lines, "left did not count down")
Eq(Prompt(), "Less or more", "a number's prompt")

-- Chat off: the number and Unlimited fade, and down passes over them.
Press("PADDUP")
Press("PAD1")
Eq(ns.Setting("storeChat"), false, "chat not switched off")
Press("PADDDOWN")
Check(At().frame ~= page.chatLines and At().frame ~= page.chatUnlimited, "a faded setting landed on")
ns.SetSetting("storeChat", true)
page:Refresh()

--------------------------------------------------------------------------
Section("B comes back to the sections, then closes the book")

Press("PAD2")
Eq(At().group, "nav", "B did not come back to the sections")
Eq(At().key, "nav:" .. sections[1], "not back on the section it left")
Check(book:IsShown(), "B in the settings closed the book")
Press("PADDRIGHT")
Press("PADDLEFT")
Eq(At().group, "nav", "left did not come back to the sections")

--------------------------------------------------------------------------
Section("auto-add is reached in Recording, and A switches it")

-- Faded with sightings off would be wrong: the group rule works without them.
ns.SetSetting("detectSightings", false)
page:Refresh()
Press("PADDRIGHT")
local reached = false
for _ = 1, 40 do
    if At().frame == page.autoAdd then reached = true break end
    Press("PADDDOWN")
end
Check(reached, "the auto-add switch never landed on")
Eq(At().kind, "switch", "auto-add's kind")
local auto = ns.Setting("autoAdd")
Eq(Prompt(), auto and "Untick" or "Tick", "auto-add's prompt")
Press("PAD1")
Eq(ns.Setting("autoAdd"), not auto, "A did not switch auto-add")
Press("PADDDOWN")
Eq(At().frame, page.autoAddGroupMinutes.choice, "focus reaches the grouping rule")
Press("PAD1")
Eq(Pad.Top().key, "menu", "the grouping rule opens a controller menu")
Press("PADDDOWN")
Press("PAD1")
Eq(ns.Setting("autoAddGroupMinutes"), 10, "the group threshold can be changed with a controller")
Eq(At().frame, page.autoAddGroupMinutes.choice, "focus returns to the grouping rule")
Press("PADDDOWN")
Eq(At().frame, page.autoAddTradeCount.choice, "focus reaches the trade rule")
Press("PAD1")
Press("PADDDOWN")
Press("PAD1")
Eq(ns.Setting("autoAddTradeCount"), 2, "the trade rule can be enabled with a controller")
Press("PADDDOWN")
Eq(At().frame, page.autoAddSightings, "focus reaches the sightings rule")
Check(tailBottom <= recordingScroll:GetVerticalScroll() + recordingHeight, "the last control's hint follows controller focus")
Press("PADDUP")
Press("PADDUP")
Press("PADDUP")
Press("PAD1")
Eq(ns.Setting("autoAdd"), auto, "A again did not switch auto-add back")
ns.SetSetting("autoAddGroupMinutes", 5)
ns.SetSetting("autoAddTradeCount", 0)
ns.SetSetting("detectSightings", true)
page:Refresh()
Press("PAD2")
Eq(At().group, "nav", "B did not come back to the sections")

--------------------------------------------------------------------------
Section("a scale steps with left and right")

page:ShowSection("interface")
Pad.Refresh()
Eq(At().key, "nav:interface", "not on Interface")
Press("PAD1")
Eq(At().group, "pane", "A did not go into the settings")
for _ = 1, 20 do
    if At().frame == page.paperGrain then break end
    Press("PADDDOWN")
end
Eq(At().frame, page.paperGrain, "the scale never landed on")
Eq(At().kind, "slider", "its kind")
local grain = ns.Setting("paperGrain")
local up = grain < 200 and 1 or -1
Press(up == 1 and "PADDRIGHT" or "PADDLEFT")
Eq(ns.Setting("paperGrain"), grain + 25 * up, "a step did not move the scale by its step")
Eq(At().frame, page.paperGrain, "a step moved off the scale")
Press(up == 1 and "PADDLEFT" or "PADDRIGHT")
Eq(ns.Setting("paperGrain"), grain, "the step back")

Press("PADDDOWN")
Eq(At().frame, page.diaryScale, "Diary Size follows texture intensity on Interface")

--------------------------------------------------------------------------
Section("links are found and followed with A")

local found = false
for _ = 1, 20 do
    Press("PADDDOWN")
    if At().kind == "link" then found = true break end
end
Check(found, "no link found on Interface")
Eq(Prompt(), "Choose", "a link's prompt")
local clicked = 0
local link = At().frame
local was = link:GetScript("OnClick")
link:SetScript("OnClick", function() clicked = clicked + 1 end)
Press("PAD1")
Eq(clicked, 1, "A did not follow the link")
link:SetScript("OnClick", was)

--------------------------------------------------------------------------
Section("gamepad focus reveals the full last setting")

for _ = 1, 20 do
    if At().frame == last then break end
    Press("PADDDOWN")
end
Eq(At().frame, last, "the last Interface setting was not reachable")
Check(lastBottom <= scroll:GetVerticalScroll() + viewHeight, "focus left the last description below the page")
local languageHint = ns.Setting("showLanguageHint")
Press("PAD1")
Eq(ns.Setting("showLanguageHint"), not languageHint, "the last setting did not toggle")
for _ = 1, 20 do
    if At().frame == page.tooltips then break end
    Press("PADDUP")
end
Eq(At().frame, page.tooltips, "the first Interface setting was not reachable again")
Eq(scroll:GetVerticalScroll(), 0, "focus left the first section heading above the page")

--------------------------------------------------------------------------
Section("Developer and its weather preview are reachable by controller")

Press("PAD2")
for _ = 1, 12 do
    if At().key == "nav:developer" then break end
    Press("PADDDOWN")
end
Eq(At().key, "nav:developer", "focus reaches the Developer submenu from Interface")
Press("PAD1")
Check(page.weatherPreview and At().frame == page.weatherPreview.choice, "focus reaches the weather preview")
Press("PAD1")
Eq(Pad.Top().key, "menu", "the preview opens the controller menu")
Eq(At().element.text, "Live weather", "the live selection holds focus")
Press("PADDDOWN")
Press("PAD1")
Eq(page.weatherPreview.choice.label:GetText(), "Rain", "the controller starts a rain preview")
Eq(At().frame, page.weatherPreview.choice, "focus returns to the weather preview")
Press("PAD1")
Press("PADDDOWN")
Press("PADDDOWN")
Eq(At().element.text, "Surface swim", "the controller can reach the surface swim preview")
Press("PAD1")
Eq(page.weatherPreview.choice.label:GetText(), "Surface swim", "the controller starts a surface swim preview")
Press("PAD1")
Press("PADDDOWN")
Eq(At().element.text, "After a dive", "the controller can reach the dive preview")
Press("PAD1")
Eq(page.weatherPreview.choice.label:GetText(), "After a dive", "the controller starts a dive preview")
Eq(At().frame, page.weatherPreview.choice, "focus returns from the immersion previews")
Press("PADDDOWN")
Check(page.weatherPreviewSpeed and At().frame == page.weatherPreviewSpeed.choice, "focus reaches the preview speed")
Press("PAD1")
Eq(Pad.Top().key, "menu", "the speed control opens the controller menu")
Eq(At().element.text, "1×", "normal speed is selected by default")
Press("PADDDOWN")
Press("PAD1")
Eq(page.weatherPreviewSpeed.choice.label:GetText(), "2×", "the controller can change preview speed")
Eq(At().frame, page.weatherPreviewSpeed.choice, "focus returns to the speed control")

--------------------------------------------------------------------------
Section("every section's settings are reachable, none are read-only")

Press("PAD2")
for _, key in ipairs(sections) do
    page:ShowSection(key)
    Pad.Refresh()
    -- (About has no page of its own: turning to it opens Feedback)
    Eq(At().key, "nav:" .. (key == "about" and "feedback" or key), "not on " .. key)
end
for _, item in ipairs(Pad.Top().focus.groups.pane.items) do
    Check(not (item.frame and item.frame.readOnly), "a read-only box among the settings: " .. item.key)
end

--------------------------------------------------------------------------
Section("after a ribbon turn the title holds the box until the first D-pad press")

page:ShowSection("memory")
ns.UI.SetJournalView("people")
Press("PADRSHOULDER")
Press("PADRSHOULDER")
local ribbons = J.Ribbons()
if J.view ~= "settings" then
    -- (wherever the settings are among the ribbons: round to them)
    for _ = 1, #ribbons do
        if J.view == "settings" then break end
        Press("PADRSHOULDER")
    end
end
Eq(J.view, "settings", "never turned to the settings")
Eq(At().key, "title", "the title does not hold the box")
Eq(Prompt(), "Go to the sections", "the title's prompt")
Press("PADDDOWN")
Eq(At().key, "nav:memory", "the first press not on the open section")

--------------------------------------------------------------------------
Section("Blizzard's popup: the book's pad steps aside while it is up")

local dialog = StaticPopupDialogs["ADVENTURERS_DIARY_CONFIRM"]
Check(type(dialog.OnShow) == "function" and type(dialog.OnHide) == "function", "the popup does not tell the pad")
local popup = {}
dialog.OnShow(popup)
Check(Pad.Top() == nil, "a scope has the pad with the popup up")
Check(not catcher:IsGamePadButtonEnabled(), "the catcher takes buttons from the popup")
dialog.OnHide(popup)
Eq(Pad.Top() and Pad.Top().key, "settings", "the pad not back after the popup")
Check(catcher:IsGamePadButtonEnabled(), "the catcher not back after the popup")
Check(type(StaticPopupDialogs["ADVENTURERS_DIARY_REMOVE"].OnShow) == "function", "Remove's popup does not tell the pad")

--------------------------------------------------------------------------
Section("B on the sections closes the book")

Press("PAD2")
Check(not book:IsShown(), "B on the sections did not close the book")
