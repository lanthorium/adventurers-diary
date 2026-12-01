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

local function Copy(at)
    ns.UI.ShowJournal(nil, "journey")
    Check(Diary.OpenOutingAt(at), "open the observed outing")
    local page = ns.UI.JourneyPage()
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
