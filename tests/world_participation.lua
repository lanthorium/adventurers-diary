local T = ...
local mock, Eq, Check = T.mock, T.Eq, T.Check
local ns = T.Boot()
local Journey, Diary = ns.Journey, ns.UI.YourDiary
local start = ns.DayStart(mock.now) + T.DAY + 36000
mock.now, mock.mapID, mock.zone, mock.subZone = start, 1429, "Elwynn Forest", "Goldshire"
mock.position, mock.world = { x = .43, y = .63 }, { x = 420, y = 520 }
mock.fire("PLAYER_ENTERING_WORLD")
ns._test.JourneyTick()

local titles = { [95001] = "Faire Tokens", [95002] = "A Seasonal Errand", [95003] = "Fair Trade",
    [95004] = "Refreshments", [95005] = "Fair Tickets", [95006] = "An Ordinary Errand", [95007] = "Cards for the Faire" }
C_QuestLog.GetTitleForQuestID = function(id) return titles[id] end
local sorts = { [95001] = -364, [95002] = -22, [95003] = -364, [95004] = -364, [95005] = -364, [95007] = -364 }
local database = { RequireContract = function(version) return version == 3 end, Quest = {
    Get = function(id, field) if field == "zoneOrSort" then return sorts[id] end end,
} }
_G.LibQuestieDB = database

local function TurnIn(id)
    mock.now = mock.now + 5
    mock.fire("QUEST_TURNED_IN", id, 100, 0)
    ns._test.JourneyTick()
    local records = Journey.List(Journey.Mine(), "questEpisodes")
    return records[#records]
end

local showPopup = StaticPopup_Show
StaticPopup_Show = function(...)
    local dialog = showPopup(...)
    dialog.EditBox = {
        SetMultiLine = function() end,
        SetText = function(self, value) self.text = value end,
        SetFocus = function() end,
        HighlightText = function() end,
    }
    return dialog
end

local function Copy(at, expanded)
    ns.UI.ShowJournal(nil, "journey")
    Check(Diary.OpenOutingAt(at), "open the observed outing")
    local page = ns.UI.JourneyPage()
    if expanded then
        for _, row in ipairs(page.items) do
            if row.chapterKey == "outing-details" and page.outingDetails ~= row.detailScope then row.action(); break end
        end
    end
    local item = assert(Diary.OutingCopyItem(page, page.recap.entries[page.open]))
    item.action()
    local copied = mock.popups[#mock.popups].EditBox.text
    ns.UI.CloseJournal()
    return copied
end

T.Section("confirmed personal hand-in at a named public event")
local handIn = TurnIn(95001)
Eq(handIn.state, "turnedIn", "the personal hand-in is recorded")
Eq(handIn.eventQuestSort, -364, "the hand-in retains verifiable event classification")
mock.fire("QUEST_TURNED_IN", 95001, 100, 0)
Eq(#Journey.List(Journey.Mine(), "questEpisodes"), 1, "duplicate signals do not create an extra participation")
_G.LibQuestieDB = nil
local copied = Copy(handIn.t)
Check(copied:find("Darkmoon Faire", 1, true), "dated Copy uses the retained event association even without the provider")
local _, mentions = copied:gsub("Faire Tokens", "")
Eq(mentions, 1, "the event supplies context without repeating the hand-in")

local firstSitting = assert(ns.Sittings.At(Journey.Mine(), handIn.t))
local key = ("e:%.0f"):format(firstSitting.entryID)
mock.now = start + T.DAY
Diary.BookText.Settle(mock.now)
local settled = assert(ns.PublishedBook.Get(ns.ownGUID, key), "the observed outing settles")
local bound
for _, part in ipairs(settled.parts) do
    for _, block in ipairs(part.blocks) do
        for _, claim in ipairs(block.claims or {}) do
            if claim.predicate == "quest.event-hand-in" then bound = claim.sources[1] end
        end
    end
end
Check(bound, "the settled story attaches its claim to a historical version")
local revision = ns.History.ResolveAt(ns.ownGUID, bound.ref, bound.version)
Eq(revision.record.eventQuestSort, -364, "the bound quest version retains the verified classification")

T.Section("a broad category, a local announcement and acceptance by themselves prove no participation")
ns._test.JourneyTick()
_G.LibQuestieDB = database
mock.fire("QUEST_ACCEPTED", 95003)
mock.fire("CHAT_MSG_SYSTEM", "Realm announcement: The Darkmoon Faire has begun!")
local seasonal = TurnIn(95002)
Eq(seasonal.eventQuestSort, nil, "a shared seasonal sort cannot name the event")
local records = Journey.List(Journey.Mine(), "questEpisodes")
Eq(records[#records - 1].state, "accepted", "the event quest was observed only in the log")
Eq(records[#records - 1].eventQuestSort, nil, "an event quest acceptance cannot stand in for personal delivery")
copied = Copy(seasonal.t)
Check(not copied:find("for the Darkmoon Faire", 1, true), "event news cannot turn the unrelated hand-in into participation")

T.Section("metadata missing or unreadable at the time never becomes historical participation")
_G.LibQuestieDB = nil
local missing = TurnIn(95004)
Eq(missing.eventQuestSort, nil, "an absent provider leaves the normal hand-in")
_G.LibQuestieDB = database
sorts[95005] = mock.secret(-364)
Eq(TurnIn(95005).eventQuestSort, nil, "a restricted category leaves the normal hand-in")
Eq(TurnIn(95006).eventQuestSort, nil, "unclassified hand-ins stay ordinary")
Eq(missing.eventQuestSort, nil, "restoring metadata does not backfill past play")

T.Section("event association preserves the richer hand-in account")
mock.now = start + 2 * T.DAY
ns._test.JourneyTick()
_G.GetQuestID = function() return 95007 end
mock.SetUnit("questnpc", { guid = "Creature-0-1-1-1-95007-0000000001", isPlayer = false,
    name = { "Ledger Keeper" } })
mock.fire("QUEST_COMPLETE")
local named = TurnIn(95007)
Eq(named.eventQuestSort, -364, "the richer hand-in still captures its event classification")
Eq(named.handInNpcName, "Ledger Keeper", "the quest dialog corroborates the exact recipient")
copied = Copy(named.t)
Check(copied:find("Ledger Keeper", 1, true), "event classification preserves the certified recipient in Copy")
_, mentions = copied:gsub("Cards for the Faire", "")
Eq(mentions, 1, "the richer account tells the same hand-in once")

T.Section("fishing in the Extravaganza is personal and needs no opening announcement")
local angler = 8193
titles[angler], titles[8194] = "Master Angler", "Apprentice Angler"
local calendarBase = start + 3 * T.DAY + 12 * 3600 -- 14:00 realm time, 22:00 in the diary
C_DateAndTime = { GetCurrentCalendarTime = function()
    local elapsed = mock.now - calendarBase
    return { weekday = 1, hour = 14 + math.floor(elapsed / 3600) % 24, minute = math.floor(elapsed / 60) % 60 }
end }
C_QuestLog.IsQuestFlaggedCompleted = function() return false end
_G.LOOT_ITEM_SELF = "You receive loot: %s."
_G.IsFishingLoot = function() return true end
mock.mapID, mock.zone, mock.subZone = 1434, "Stranglethorn Vale", "The Wild Shore"
mock.mapNames[1434] = mock.zone
mock.now = calendarBase + 60
ns._test.JourneyTick()

local function Fish(id, name, take)
    mock.now = mock.now + 12
    local cast = "Cast-fishing-" .. mock.now
    local link = ("|cffffffff|Hitem:%d::::::::|h[%s]|h|r"):format(id, name)
    mock.fire("UNIT_SPELLCAST_CHANNEL_START", "player", cast, 7620)
    mock.fire("UNIT_SPELLCAST_CHANNEL_STOP", "player", cast, 7620)
    mock.loot = { { link = link, sources = { "GameObject-0-1-1434-9-180248-000000001", 1 } } }
    mock.fire("LOOT_READY", true)
    mock.fire("LOOT_OPENED", true, false)
    if take then mock.fire("LOOT_SLOT_CLEARED", 1) end
    mock.fire("LOOT_CLOSED")
    if take then mock.fire("CHAT_MSG_LOOT", "You receive loot: " .. link .. ".") end
    ns._test.JourneyTick()
    return cast
end

local function Contains(reading, phrase)
    return reading:find(phrase, 1, true) ~= nil
end

local function ResultCount()
    local count = 0
    for _, record in ipairs(Journey.Range(Journey.Mine(), "worldMoments", calendarBase, mock.now + 1)) do
        if record.kind == "fishingExtravaganza" and record.state == "closed" then count = count + 1 end
    end
    return count
end

local function Heading(at)
    ns.UI.ShowJournal(nil, "journey")
    Check(Diary.OpenOutingAt(at), "open the observed outing")
    local title
    for _, row in ipairs(ns.UI.JourneyPage().items) do
        if row.readKey == "chapter-heading" then title = row.text; break end
    end
    ns.UI.CloseJournal()
    return title
end

local function Review(label, at)
    if not os.getenv("AD_FISHING_READINGS") then return end
    print(label .. "\n" .. Copy(at) .. "\n\n" .. Copy(at, true))
end

Fish(19807, "Speckled Tastyfish", false)
Fish(6289, "Raw Longjaw Mud Snapper", true)
local herald = "Creature-0-1-1434-9-15077-000000001"
mock.fire("CHAT_MSG_MONSTER_YELL", "Let the Fishing Tournament... BEGIN!", "Riggle Bassbait",
    nil, nil, nil, nil, nil, nil, nil, nil, nil, herald)
local onlookerAt = mock.now
Check(not Contains(Copy(onlookerAt), "I fished in the Stranglethorn Fishing Extravaganza"),
    "an untaken fish, an ordinary catch and the herald's yell prove no personal participation")
Fish(19807, "Speckled Tastyfish", true)
local firstCatch = mock.now
Fish(19807, "Speckled Tastyfish", true)
copied = Copy(firstCatch)
Check(Contains(copied, "I caught two Speckled Tastyfish in the Stranglethorn Fishing Extravaganza"),
    "the main journal shows the number of confirmed tournament fish")
Check(not Contains(copied, "my first recorded Speckled Tastyfish"), "the count carries the fishing story without repeating the first fish")
_, mentions = copied:gsub("I caught two Speckled Tastyfish in the Stranglethorn Fishing Extravaganza", "")
Eq(mentions, 1, "native catches without an addon callback write one participation passage")
Eq(Heading(firstCatch), "Stranglethorn Fishing Extravaganza", "the confirmed catch opens a named chapter")
Check(not Contains(copied, "without a winning place"), "an ongoing tournament has no loss")

mock.fire("CHAT_MSG_MONSTER_YELL", "We have a winner!", "Riggle Bassbait",
    nil, nil, nil, nil, nil, nil, nil, nil, nil, herald)
TurnIn(8194)
Check(not Contains(Copy(firstCatch), "without a winning place"),
    "another winner and a separate fish hand-in do not decide the player's result")
mock.now = calendarBase + 2 * 3600 + 60
mock.RunTimers()
Check(not Contains(Copy(firstCatch), "without a winning place"), "the pool close does not end the hand-in window")
mock.now = calendarBase + 3 * 3600 + 60
local closedAt = mock.now
ns._test.JourneyTick()
mock.RunTimers()
copied = Copy(closedAt)
Check(Contains(copied, "without a winning place"), "the observed close settles a confirmed participant's non-win")
Check(ns.DayStart(firstCatch) ~= ns.DayStart(closedAt), "the fixture crosses a local diary date")
Check(not Contains(Copy(firstCatch), "without a winning place"), "a next-day result never appears in the previous date's Copy")
Eq(ResultCount(), 1, "the close leaves one result across repeated catches")
Review("EXTRAVAGANZA PARTICIPATION BEFORE CLOSE", firstCatch)
Review("EXTRAVAGANZA NON-WIN AT CLOSE", closedAt)

T.Section("Master Angler is a winning place even when there is no recorded catch or dialog")
calendarBase = calendarBase + 7 * T.DAY
mock.now = calendarBase + 90
ns._test.JourneyTick()
GetBuildInfo = function() return "1.60.1", "71139", "Dec 6 2026", 16001 end
local winning = TurnIn(angler)
mock.fire("QUEST_TURNED_IN", angler, 100, 0)
copied = Copy(winning.t)
_, mentions = copied:gsub("a winning place", "")
Eq(mentions, 1, "one personal hand-in yields one winning passage without an NPC dialog")
Eq(Heading(winning.t), "Stranglethorn Fishing Extravaganza", "a winning hand-in also opens a named chapter")
Review("EXTRAVAGANZA WIN", winning.t)
mock.now = calendarBase + 3 * 3600 + 60
mock.RunTimers()

T.Section("fishing stays in the diary even when the outcome is unavailable")
calendarBase = calendarBase + 7 * T.DAY
mock.now = calendarBase + 60
ns._test.JourneyTick()
C_QuestLog.IsQuestFlaggedCompleted = function() return mock.secret(false) end
Fish(19805, "Keefer's Angelfish", true)
local rareCatch = mock.now
mock.now = calendarBase + 3 * 3600 + 60
mock.RunTimers()
copied = Copy(rareCatch)
Check(Contains(copied, "I fished in the Stranglethorn Fishing Extravaganza"), "a confirmed rare tournament catch establishes participation")
Eq(ResultCount(), 0, "an unreadable completion result leaves participation open")
Check(Contains(Copy(mock.now), "I have no confirmed result for the Stranglethorn Fishing Extravaganza"),
    "an unreadable result is visible after the close")
Review("EXTRAVAGANZA OUTCOME UNKNOWN", rareCatch)
Review("EXTRAVAGANZA UNCONFIRMED RESULT", mock.now)

calendarBase = calendarBase + 7 * T.DAY
mock.now = calendarBase + 60
ns._test.JourneyTick()
C_QuestLog.IsQuestFlaggedCompleted = function() return false end
Fish(19807, "Speckled Tastyfish", true)
mock.fire("PLAYER_LOGOUT")
mock.now = calendarBase + 3 * 3600 + 60
mock.RunTimers()
Eq(ResultCount(), 0, "logging out before close leaves the result open")

calendarBase = calendarBase + 7 * T.DAY
mock.now = calendarBase + 60
ns._test.JourneyTick()
TurnIn(angler)
Fish(19807, "Speckled Tastyfish", true)
mock.now = calendarBase + 3 * 3600 + 60
mock.RunTimers()
Eq(ResultCount(), 0, "a confirmed winner can keep fishing without a loss")

T.Section("a delayed winning hand-in supersedes the timer's outcome")
calendarBase = calendarBase + 7 * T.DAY
mock.now = calendarBase + 60
ns._test.JourneyTick()
Fish(19807, "Speckled Tastyfish", true)
mock.now = calendarBase + 3 * 3600 + 60
mock.RunTimers()
Eq(ResultCount(), 1, "a provisional outcome exists before the late hand-in")
GetQuestID = function() return angler end
mock.SetUnit("questnpc", { guid = herald, isPlayer = false, name = { "Riggle Bassbait" } })
mock.fire("QUEST_COMPLETE")
local lateWin = TurnIn(angler)
copied = Copy(lateWin.t, true)
Eq(ResultCount(), 0, "the stronger winning signal supersedes the previous outcome")
_, mentions = copied:gsub("Riggle Bassbait", "")
Eq(mentions, 1, "the verified quest dialogue and win share one hand-in in expanded Copy")
Check(Contains(copied, "a winning place") and not Contains(copied, "without a winning place"),
    "the corrected reading includes only the winning outcome")

T.Section("the optional fishing journal can recover a dated tournament catch along the recorded route")
calendarBase = calendarBase + 7 * T.DAY
mock.now = calendarBase + 5400
local journey = Journey.Mine()
local route = journey.segments
route[#route + 1] = { kind = "stop", from = calendarBase + 30, to = calendarBase + 300, seconds = 270,
    mapID = 1434, subZone = "The Wild Shore", levelFrom = 25, levelTo = 25, x = .3, y = .4 }
local archivedAt = calendarBase + 120
ns.Sittings.Note(journey, calendarBase + 30)
ns.Sittings.Note(journey, calendarBase + 299)
Journey.Touch()
Diary.BookText.Settle(mock.now)
local covered
for key in pairs(ns.PublishedBook.Editions(ns.ownGUID)) do
    for _, part in ipairs(ns.PublishedBook.Get(ns.ownGUID, key).parts) do
        if part.from <= archivedAt and part.to > archivedAt then covered = true end
    end
end
Check(covered, "the catch time already belongs to a settled diary passage")
local journal = { [19807] = { firstCatch = { at = archivedAt, map = 1434 } } }
_G.TheFishingLog = { On = function() end, cdb = { profile = { journal = journal } } }
mock.fire("ADDON_LOADED", "TheFishingLog")
mock.fire("PLAYER_ENTERING_WORLD")
Eq(Heading(archivedAt), "Stranglethorn Fishing Extravaganza", "a retained personal catch recovers the chapter")
Check(Contains(Copy(archivedAt), "I fished in the Stranglethorn Fishing Extravaganza"),
    "a saved first catch without a total renders a participation-only passage")
Diary.BookText.Settle(mock.now)
journal[19807].c = 40
mock.fire("PLAYER_ENTERING_WORLD")
Check(Contains(Copy(archivedAt), "I caught 40 Speckled Tastyfish in the Stranglethorn Fishing Extravaganza"),
    "a recovered count improves the existing participation passage on reload")
copied = Copy(archivedAt, true)
_, mentions = copied:gsub("I caught 40 Speckled Tastyfish in the Stranglethorn Fishing Extravaganza", "")
Eq(mentions, 1, "recovery is idempotent and appears once in expanded Copy")
Check(not Contains(copied, "winning place"), "an archived catch supplies no outcome")
Review("EXTRAVAGANZA RECOVERED FROM A PERSONAL CATCH", archivedAt)

local observed = Journey.Range(Journey.Mine(), "worldMoments", archivedAt, archivedAt + 1)
Eq(#observed, 1, "the character keeps a single receipt for the recovered catch")
mock.fire("PLAYER_LOGOUT")
mock.now = calendarBase + 2 * 3600 + 300
mock.fire("PLAYER_ENTERING_WORLD")
mock.RunTimers()
Eq(ResultCount(), 0, "reloading after the pools close keeps waiting for the result")
mock.now = calendarBase + 3 * 3600 + 60
local recoveredClose = mock.now
ns._test.JourneyTick()
mock.RunTimers()
Eq(ResultCount(), 1, "the recovered outing now gets a result after the hand-in window")
Check(Contains(Copy(recoveredClose), "without a winning place"), "the recovered outing's result reaches Copy")
Review("EXTRAVAGANZA RESULT AFTER RELOAD", recoveredClose)
ns.Custom.Hide(observed[1])
mock.fire("PLAYER_ENTERING_WORLD")
Eq(#Journey.Range(Journey.Mine(), "worldMoments", archivedAt, archivedAt + 1), 1,
    "a hidden receipt cannot be reimported")

local noRoute = mock.now + 300
mock.now = noRoute + 60
journal[19803] = { c = 1, firstCatch = { at = noRoute, map = 1434 } }
mock.fire("PLAYER_ENTERING_WORLD")
Eq(#Journey.Range(Journey.Mine(), "worldMoments", noRoute, mock.now + 1), 0,
    "a catch without corroborating place coverage does not create an old diary entry")

T.Section("two catch sources share one total when the angler returns the following week")
calendarBase = calendarBase + 7 * T.DAY - 12 * 3600
mock.now = calendarBase + 60
ns._test.JourneyTick()
local events = {}
local log = { cdb = { profile = { journal = journal } }, On = function(_, event, fn) events[event] = fn end }
_G.TheFishingLog = log
mock.fire("ADDON_LOADED", "TheFishingLog")
local function LogCatch(serial, cast, count)
    events.TFL_FISHING_CAST(log, serial, mock.now, cast)
    journal[19807].c = count
    local caught = { itemID = 19807, test = false, at = mock.now, castSerial = serial, spot = { mapID = 1434 } }
    events.TFL_CATCH(log, caught)
    events.TFL_CATCH(log, caught)
end
local both = Fish(19807, "Speckled Tastyfish", true)
local nextWeekCatch = mock.now
LogCatch(1, both, 41)
Check(Contains(Copy(nextWeekCatch), "I caught one Speckled Tastyfish"), "the same native and journal catch counts once")
mock.now = mock.now + 12
LogCatch(2, "Cast-fishing-log-only", 42)
Check(Contains(Copy(nextWeekCatch), "I caught two Speckled Tastyfish"), "the next catch adds one without importing the earlier week")
mock.fire("PLAYER_LOGOUT")
mock.now = calendarBase + 4 * 3600 + 420
C_QuestLog.IsQuestFlaggedCompleted = function(id) return id == angler end
mock.fire("PLAYER_ENTERING_WORLD")
ns._test.JourneyTick()
mock.RunTimers()
copied = Copy(mock.now)
Check(Contains(copied, "I earned a winning place in the Stranglethorn Fishing Extravaganza"),
    "a same-Sunday login long after the close recovers a weekly win without the live hand-in")
Review("EXTRAVAGANZA WEEKLY COMPLETION AFTER LOGIN", mock.now)

T.Section("Jang's completed exchange can support a probable result when the weekly result is unreadable")
calendarBase = calendarBase + 7 * T.DAY
mock.now = calendarBase + 60
ns._test.JourneyTick()
C_QuestLog.IsQuestFlaggedCompleted = function() return mock.secret(false) end
for _ = 1, 40 do Fish(19807, "Speckled Tastyfish", true) end
local contestCatch = mock.now
local jang = { guid = "Creature-0-1-1434-9-15078-000000001", isPlayer = false, name = { "Jang" } }
local bag = { [19807] = 40 }
C_Item.GetItemCount = function(id) return bag[id] or 0 end
local function Shop(npc)
    mock.now = mock.now + 12
    ns._test.JourneyTick()
    mock.SetUnit("npc", npc)
    mock.fire("MERCHANT_SHOW")
end
local function Bags(fish, handful, sack)
    bag[19807], bag[276278], bag[276280] = fish, handful, sack
    mock.fire("BAG_UPDATE_DELAYED")
end

Shop({ guid = "Creature-0-1-1434-9-15079-000000001", isPlayer = false, name = { "Fishbot 5000" } })
Bags(39, 1, 0)
Check(not Contains(Copy(contestCatch), "to Jang for coins"), "another merchant cannot establish a Jang exchange")
mock.fire("MERCHANT_CLOSED")
Shop(jang)
Bags(39, 1, 0)
Check(not Contains(Copy(contestCatch), "to Jang for coins"), "opening Jang's merchant window is no exchange")
Bags(19, 1, 0)
Check(not Contains(Copy(contestCatch), "to Jang for coins"), "a fish debit alone cannot prove a coin purchase")
mock.fire("MERCHANT_CLOSED")
Bags(19, 1, 2)
mock.fire("BAG_UPDATE_DELAYED")
copied = Copy(contestCatch)
_, mentions = copied:gsub("I traded 20 Speckled Tastyfish to Jang for coins", "")
Eq(mentions, 1, "a matching item gain and debit record the exchange once, even after the merchant closes")
Check(not Contains(copied, "probably"), "a cash-out while the contest is open does not decide the result")
mock.now = calendarBase + 3 * 3600 + 60
ns._test.JourneyTick()
mock.RunTimers()
copied = Copy(mock.now)
Check(Contains(copied, "probably finished") and Contains(copied, "without a winning place"),
    "a confirmed cash-out supports a probable non-win when stronger evidence is unavailable")
Review("EXTRAVAGANZA CASH-OUT AND PROBABLE NON-WIN", mock.now)
local afterward = TurnIn(angler)
copied = Copy(afterward.t, true)
Check(Contains(copied, "earned a winning place") and not Contains(copied, "probably finished"),
    "a recorded winning turn-in supersedes the deduction")
Check(Contains(copied, "to Jang for coins"), "the winning record preserves the actual cash-out")

T.Section("buying a pouch with spare fish leaves the result unconfirmed")
calendarBase = calendarBase + 7 * T.DAY
mock.now = calendarBase + 60
ns._test.JourneyTick()
bag = { [19807] = 27, [274026] = 1 }
Shop(jang)
bag[274026] = 0
mock.fire("BAG_UPDATE_DELAYED")
Eq(#Journey.Range(Journey.Mine(), "worldMoments", calendarBase, mock.now + 1), 0,
    "spending an Extravagant Extravaganza Coin creates no payout record")
Bags(26, 1, 0)
Check(Contains(Copy(mock.now), "I traded one Speckled Tastyfish to Jang for coins"), "a payout is visible without a recorded catch")
mock.now = mock.now + 12
Bags(50, 1, 0)
Bags(49, 2, 0)
mock.fire("MERCHANT_CLOSED")
mock.now = calendarBase + 3 * 3600 + 60
ns._test.JourneyTick()
mock.RunTimers()
copied = Copy(mock.now)
Check(Contains(copied, "no confirmed result") and not Contains(copied, "probably finished"),
    "the latest purchase left enough for a winning hand-in even though the earlier one did not")
Review("EXTRAVAGANZA SPARE-FISH CASH-OUT", mock.now)
