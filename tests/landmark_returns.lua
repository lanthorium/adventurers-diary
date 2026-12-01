local T = ...
local ns = T.Boot()
local mock, Eq, Check = T.mock, T.Eq, T.Check
local Journey, Diary = ns.Journey, ns.UI.YourDiary
local owner, companion = ns.ownGUID, T.F.FRIEND.guid
local first = ns.DayStart(mock.now) - 4 * T.DAY + 11 * 3600
local nextDay = first + T.DAY
local map, landmark = 1437, "Deepwater Tavern"
mock.mapNames[map], mock.mapNames[1436] = "Wetlands", "Westfall"
local where = { mapID = map, zone = "Wetlands", subZone = landmark, x = 0.1, y = 0.56 }
local line = "I came back to Deepwater Tavern, where I’d shared a drink with Mira Reed."

local showPopup = StaticPopup_Show
StaticPopup_Show = function(...)
    local dialog = showPopup(...)
    dialog.EditBox = {
        SetMultiLine = function() end,
        SetText = function(self, words) self.text = words end,
        SetFocus = function() end,
        HighlightText = function() end,
    }
    return dialog
end

local function Story(priorPlace, departed, returnMap, stranger)
    ns.UI.CloseJournal()
    mock.now = first - 60
    ns.WipeData()
    mock.now = first
    ns.Characters.Observe(companion, { first = "Mira", surname = "Reed" })
    if not stranger then ns.Diary.Add(companion, { quiet = true }) end
    local j = Journey.Begin(owner, first, 20, map)
    local function Stop(at, place, mapID)
        return { kind = "stop", from = at, to = at + 240, seconds = 240,
            mapID = mapID, subZone = place, x = where.x, y = where.y, r = 20,
            levelFrom = 20, levelTo = 20, diaryRecordID = Journey.NewID(j) }
    end
    local prior = Stop(first, landmark, map)
    local away = Stop(nextDay, departed and "Menethil Harbor" or landmark, map)
    local arrival = Stop(nextDay + 315, landmark, returnMap or map)
    j.segments = { prior, away, arrival }
    local function Sitting(from, to)
        return { from = from, to = to, id = Journey.NewID(j), entryID = Journey.NewID(j) }
    end
    local later = Sitting(nextDay, nextDay + 555)
    j.sittings = ns.Sittings.Lines({ Sitting(first, first + 240), later })
    mock.now = first + 110
    Journey.Append(j, "memorablePlaceVisits", { t = first + 10, placeID = "loc.11.deepwater-tavern",
        subZone = landmark, observedSince = first }, where)
    local drink = { t = first + 100, confirmedAt = first + 110, guid = companion, subZone = priorPlace }
    Journey.Append(j, "sharedDrinks", drink, where)
    mock.now = nextDay + 700
    Journey.Touch()
    ns.UI.ShowJournal(nil, "journey")
    ns.UI.RefreshJourneyPage(false)
    Check(Diary.OpenOutingAt(nextDay + 350), "open the recorded stop in the later outing")
    local page = ns.UI.JourneyPage()
    assert(Diary.OutingCopyItem(page, page.recap.entries[page.open])).action()
    local passage = mock.popups[#mock.popups].EditBox.text
    return passage, page, drink, later, away, arrival
end

T.Section("a recorded return recalls one named deed at the same landmark")
local text, page, drink, later, away, arrival = Story(landmark, true)
Check(text:find(line, 1, true), "Copy recalls the actual drink at the returned landmark: " .. text)
local _, count = text:gsub("shared a drink with Mira Reed", "")
Eq(count, 1, "the earlier deed is recalled once")
local related
for _, item in ipairs(page.items) do
    if item.outingLink and item.text == "Read the earlier visit" then related = item; break end
end
Check(related and related.action(), "the callback can open the earlier outing")

mock.now = later.to + ns.Sittings.GAP + 120
Diary.BookText.Settle(mock.now)
local edition = assert(ns.PublishedBook.Get(owner, ("e:%.0f"):format(later.entryID)), "the return outing was sealed")
local bound
for _, part in ipairs(edition.parts) do
    for _, block in ipairs(part.blocks) do
        for _, claim in ipairs(block.claims or {}) do
            if claim.predicate == "route.landmark-return" then bound = claim end
        end
    end
end
Check(bound and #bound.sources == 3, "the published callback certifies its evidence")
Eq(bound.sources[1].ref, ns.History.RefFor(owner, away), "the intervening stop certifies the departure")
Eq(bound.sources[2].ref, ns.History.RefFor(owner, arrival), "the current stop certifies the return")
Eq(bound.sources[3].ref, ns.History.RefFor(owner, drink), "the earlier exact drink certifies the memory")

T.Section("shared names and continuous stays are insufficient")
text = Story("Menethil Harbor", true)
Check(not text:find("shared a drink", 1, true), "a drink in another subzone is independent")
text = Story(landmark, false)
Check(not text:find("shared a drink", 1, true), "logging another stop at the same place does not prove a return")
text = Story(landmark, true, 1436)
Check(not text:find("shared a drink", 1, true), "a matching label on a different map is independent")
text = Story(landmark, true, map, true)
Check(not text:find("shared a drink", 1, true), "an unkept identity does not supply a lasting named callback")

StaticPopup_Show = showPopup
