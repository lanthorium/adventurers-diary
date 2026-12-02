local T = ...
local mock, Check, Eq, Section = T.mock, T.Check, T.Eq, T.Section

_G.LOOT_ITEM_SELF = "You receive loot: %s."
_G.LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
local ns = T.Boot()
mock.fire("PLAYER_ENTERING_WORLD")
mock.RunTimers()
local journey = ns.Journey.Mine()
local fishID, fish = 6289, "|cffffffff|Hitem:6289::::::::|h[Raw Longjaw Mud Snapper]|h|r"
local bobber = "GameObject-0-1-1412-9-35591-000000001"
local serial = 0
mock.subZone = "Stonewater Pier"

local function StartCast(log)
    serial = serial + 1
    local id = "Cast-fishing-" .. serial
    mock.fire("UNIT_SPELLCAST_CHANNEL_START", "player", id, 7620)
    if log then log:Fire("TFL_FISHING_CAST", serial, mock.now, id) end
    mock.fire("UNIT_SPELLCAST_CHANNEL_STOP", "player", id, 7620)
end

local function CastReady(log, source, count, item)
    StartCast(log)
    local sources = source == false and {} or { source or bobber, count or 1 }
    mock.loot = { { link = item or fish, sources = sources } }
    mock.fire("LOOT_READY", true)
end

local function Cast(log, source, count, openedCount)
    CastReady(log, source, count)
    if openedCount then mock.loot[1].sources[2] = openedCount end
    mock.fire("LOOT_OPENED", true, false)
end

local function LootLine(count, line, item)
    local text = "You receive loot: " .. (item or fish) .. (count and ("x" .. count) or "") .. "."
    mock.fire("CHAT_MSG_LOOT", text, "", nil, nil, nil, nil, nil, nil, nil, nil, line)
end

local function Loot(count)
    mock.fire("LOOT_SLOT_CLEARED", 1)
    mock.fire("LOOT_CLOSED")
    LootLine(count)
end

local function Step(seconds)
    mock.now = mock.now + seconds
    mock.RunTimers()
end

local function Read(records, from, to, flights)
    local outing = { kind = "day", at = from, from = from, to = to, seconds = to - from, workmanship = records,
        stops = {}, fights = {}, people = {}, flights = flights }
    local text = ns.UI.JourneyText
    local plan = text.PlanOuting(outing, journey)
    return table.concat(text.OutingStory(outing, to, nil, plan).lines, "\n")
end

Section("optional bridge and live personal bests")
Cast()
Loot()
local list = ns.Workmanship.List(journey)
Eq(#list, 1, "native fishing works with The Fishing Log absent")
local oldCatch = list[1]
local listeners = {}
local log = { me = "Test Angler", db = {}, cdb = { profile = { journal = { [fishID] = { b = 20 } } } } }
function log:On(event, fn)
    local listForEvent = listeners[event] or {}
    listeners[event] = listForEvent
    listForEvent[#listForEvent + 1] = fn
end
function log:Fire(event, ...)
    for _, fn in ipairs(listeners[event] or {}) do fn(self, ...) end
end
function log:IsMe(name) return name == self.me end
_G.TheFishingLog = log
mock.fire("ADDON_LOADED", "TheFishingLog")
mock.fire("ADDON_LOADED", "TheFishingLog")

local function Catch(overrides)
    local catch = { itemID = fishID, castSerial = serial, at = mock.now, spot = { key = "pier" },
        best = true, weight = 22, wasBest = 20, test = false }
    for key, value in pairs(overrides or {}) do catch[key] = value end
    log:Fire("TFL_CATCH", catch)
end

local function Has(words, phrase, reason) Check(words:find(phrase, 1, true) ~= nil, reason .. " | " .. words) end
local function Lacks(words, phrase, reason) Check(not words:find(phrase, 1, true), reason .. " | " .. words) end

Eq(#list, 1, "loading the bridge never imports fishing history")
Lacks(Read({ oldCatch }, oldCatch.t, oldCatch.t + 1), "my best", "past catches receive no inferred record")
Step(930)
Cast(log, nil, 2)
Catch()
Catch()
Loot(2)
Eq(#list, 2, "multiple Fishing Log awards never add a separate catch")
local first = list[2]
Eq(first.quantity, 2, "the native stack receipt alone sets quantity")
Has(Read({ first }, first.t, first.t + 1), "my best Raw Longjaw Mud Snapper", "a live best enriches the existing outing")
Eq(#(listeners.TFL_CATCH or {}), 1, "late loading registers a single listener")

Step(930)
Cast(log)
Loot()
local after = list[3]
Catch({ castSerial = serial - 1 })
Catch({ itemID = 6291 })
Catch({ test = true })
Lacks(Read({ after }, after.t, after.t + 1), "my best", "stale, mismatched and test callbacks do not claim a best")
Catch()
Has(Read({ after }, after.t, after.t + 1), "my best Raw Longjaw Mud Snapper", "a late callback updates the same catch")
Eq(after.quantity, 1, "a late award leaves the native catch count alone")

Step(930)
Cast(log, "Creature-0-1-1412-9-35591-000000001")
Catch()
Loot()
Eq(#list, 3, "a callback cannot turn non-fishing loot into an outing")
Step(930)
Cast(log)
Loot()
local unawarded = list[4]
Lacks(Read({ unawarded }, unawarded.t, unawarded.t + 1), "my best", "an unmatched award does not drift to the next cast")

Section("contests attach to a credited native catch")
local function StartMatch()
    local player = { count = 0, seq = 0, lastT = 0 }
    local match = { spot = "pier", startsAt = mock.now, endsAt = mock.now + 60, seq = 0,
        players = { [log.me] = player } }
    log.current = match
    return match, player
end

local function Credit(match, player)
    match.seq = match.seq + 1
    player.seq, player.count, player.lastT = match.seq, player.count + 1, mock.now
end

local function Finish(match, player, myScore, otherScore)
    match.finished = true
    local mine = { name = log.me, p = player, score = myScore, place = myScore >= otherScore and 1 or 2 }
    local other = { name = "River Friend", p = { count = otherScore > 0 and 1 or 0 },
        score = otherScore, place = otherScore >= myScore and 1 or 2 }
    local standings = myScore >= otherScore and { mine, other } or { other, mine }
    log:Fire("TFL_MATCH_FINISHED", match, standings)
end

Step(930)
local match, player = StartMatch()
Cast(log)
Credit(match, player)
Finish(match, player, 1, 0)
Catch({ best = false })
Loot()
local uncontested = list[5]
Lacks(Read({ uncontested }, uncontested.t, uncontested.t + 1), "fishing contest", "a walkover carries no placement")

Step(930)
match, player = StartMatch()
Cast(log)
Credit(match, player)
Finish(match, player, 20, 10)
Catch()
Loot()
local winner = list[6]
local winning = Read({ winner }, winner.t, winner.t + 1)
Has(winning, "I won the fishing contest", "a contest that finishes during the last catch uses its native receipt")
Lacks(winning, "my best", "the result leads when the same catch also improved the personal best")
Eq(winner.quantity, 1, "the result never creates a second catch")
Finish(match, player, 5, 10)
Eq(Read({ winner }, winner.t, winner.t + 1), winning, "the same contest callback cannot replace the result")

Step(930)
match, player = StartMatch()
Cast(log)
Credit(match, player)
Catch({ best = false })
Loot()
local placed = list[7]
Step(60)
Finish(match, player, 5, 10)
Has(Read({ placed }, placed.t, placed.t + 1), "I came second in the fishing contest",
    "a later result updates the outing that supplied the credited catch")
Eq(#list, 7, "finishing after fishing never creates a second outing")


Section("results stay with confirmed receipts despite incomplete fishing evidence")
Step(930)
match, player = StartMatch()
Cast(log)
Credit(match, player)
Catch({ best = false })
Loot()
local supported = list[8]
Step(10)
Cast(log, "Creature-0-1-1412-9-35591-000000001")
Credit(match, player)
Catch({ best = false })
Loot()
Finish(match, player, 20, 10)
Step(3)
Has(Read({ supported }, supported.t, supported.t + 1), "I won the fishing contest",
    "an earlier credited receipt anchors the result when the final catch has no native receipt")
Eq(#list, 8, "a result with partial coverage creates no catch")

Step(930)
match, player = StartMatch()
Cast(log)
Credit(match, player)
local scoredAt = mock.now
Step(1)
Finish(match, player, 20, 10)
Catch({ at = scoredAt, best = false })
Loot()
local rollover = list[9]
Has(Read({ rollover }, rollover.t, rollover.t + 1), "I won the fishing contest",
    "a server-second change during finishing still links the scored catch")

Step(930)
match, player = StartMatch()
Cast(log)
Credit(match, player)
Catch({ test = true })
Step(10)
Cast(log)
Credit(match, player)
Catch({ best = false })
Loot()
Finish(match, player, 30, 10)
local tainted = list[10]
Lacks(Read({ tainted }, tainted.t, tainted.t + 1), "fishing contest", "a simulated catch cannot help earn a result")

Has(Read({ after, winner }, after.t, winner.t + 1), "I won the fishing contest",
    "an outing with multiple eligible catches leads with its confirmed result")
Lacks(Read({ after, winner }, after.t, winner.t + 1), "my best",
    "one Fishing Log highlight carries the outing")



Section("manual pickup, overnight visits and team results")
Step(930)
Cast(log)
Catch()
Step(10)
Loot()
local delayed = list[#list]
Has(Read({ delayed }, delayed.t, delayed.t + 1), "my best Raw Longjaw Mud Snapper",
    "taking a fish several seconds after opening the same bobber still keeps its best")

local midnight = ns.DayStart(mock.now + ns.DAY)
Step(midnight - mock.now - 1)
Cast(log)
Loot()
local beforeMidnight = list[#list]
Step(2)
Cast(log)
Catch()
Loot()
local afterMidnight = list[#list]
Check(beforeMidnight ~= afterMidnight and beforeMidnight.quantity == 1 and afterMidnight.quantity == 1,
    "a batch of the same species cannot move a record back to yesterday")
Has(Read({ afterMidnight }, midnight, midnight + 10), "my best Raw Longjaw Mud Snapper",
    "the best belongs to the day it was caught")

Step(930)
match, player = StartMatch()
match.team, player.team = true, "The Pier"
function log:TeamStandings()
    return { { name = "The Pier", p = { count = 2 }, score = 20, place = 1 },
        { name = "The Far Bank", p = { count = 3 }, score = 15, place = 2 } }
end
Cast(log)
Credit(match, player)
Catch({ best = false })
Loot()
Finish(match, player, 5, 15)
local team = list[#list]
Has(Read({ team }, team.t, team.t + 1), "My team won the fishing contest",
    "a team result follows the team standings even if the individual score was lower")

Section("Copy uses the same fishing result as the journal")
ns.UI.ShowJournal(nil, "journey")
ns.UI.RefreshJourneyPage(false)
Check(ns.UI.YourDiary.OpenOutingAt(winner.t), "the fishing result has an existing outing to open")
local page = ns.UI.JourneyPage()
local copy = ns.UI.YourDiary.OutingCopyItem(page, page.recap.entries[page.open])
Check(copy, "the selected outing offers its native copy action")
local show = StaticPopup_Show
StaticPopup_Show = function(...)
    local dialog = show(...)
    dialog.EditBox = {
        SetMultiLine = function() end,
        SetText = function(self, text) self.text = text end,
        SetFocus = function() end,
        HighlightText = function() end,
    }
    return dialog
end
copy.action()
local copied = mock.popups[#mock.popups].EditBox.text
Has(copied, "I won the fishing contest", "copy includes the journal's confirmed result")
local _, copies = copied:gsub("I won the fishing contest", "")
Eq(copies, 1, "copy tells the result once")

Section("a verified fishing window need not expose the bobber GUID")
local before = #list
_G.IsFishingLoot = function() return true end
_G.GetLootSlotInfo = function() return nil, "Raw Longjaw Mud Snapper", 1 end
Step(10)
mock.subZone = "Reed Pool"
Cast(nil, "GameObject-0-1-1412-9-180662-000000001")
Loot()
Eq(#list, before + 1, "a fishing-pool object can supply a confirmed catch")
Step(10)
Cast(nil, "Creature-0-1-1412-9-35591-000000001")
Loot()
Eq(#list, before + 1, "an identified corpse still cannot supply a catch")
Step(10)
Cast(nil, "GameObject-0-1-1412-9-180662-000000001")
mock.fire("LOOT_OPENED", true, true)
Loot()
Eq(#list, before + 1, "an item container invalidates the fishing window")
Step(10)
mock.subZone = "Stony Bank"
Cast(nil, "GameObject-0-1-1412-9-180662-000000001")
mock.loot[1].sources = {}
mock.fire("LOOT_READY", true)
mock.fire("LOOT_OPENED", true, false)
Loot()
Eq(#list, before + 2, "the fishing flag and actual self-loot can confirm an unreadable source")
Step(10)
mock.subZone = "Rushes"
Cast(nil)
local unopened = "|cffffffff|Hitem:6291::::::::|h[Raw Brilliant Smallfish]|h|r"
mock.loot[2] = { link = unopened, sources = { bobber, 1 } }
mock.fire("LOOT_OPENED", true, false)
mock.fire("LOOT_SLOT_CLEARED", 2)
mock.fire("LOOT_CLOSED")
mock.fire("CHAT_MSG_LOOT", "You receive loot: " .. unopened .. ".")
Eq(#list, before + 3, "a taken slot first visible at LOOT_OPENED supplies its own catch")
Eq(list[#list].itemID, 6291, "the catch names the taken slot rather than the earlier partial view")
_G.IsFishingLoot, _G.GetLootSlotInfo = nil, nil

Section("the same fishing slot can report its full quantity when the window opens")
Step(10)
mock.subZone = "Rushes"
local caught = #list
Cast(nil, bobber, 1, 2)
mock.fire("LOOT_SLOT_CLEARED", 1)
mock.fire("LOOT_OPENED", true, false)
Loot(2)
Eq(#list, caught + 1, "an expanded slot and its own receipt supply a catch")
Eq(list[#list].quantity, 2, "the final slot quantity replaces the provisional count without rearming a cleared slot")
mock.fire("CHAT_MSG_LOOT", "You receive loot: " .. fish .. "x2.")
Eq(list[#list].quantity, 2, "replayed chat does not reuse cleared loot")

Step(10)
Cast()
mock.loot[1].link = unopened
mock.fire("LOOT_OPENED", true, false)
Loot()
Eq(#list, caught + 1, "a slot that changes item cannot credit a receipt for its old contents")
Eq(list[#list].quantity, 2, "a changed slot cannot change the prior catch by merging into it")

Section("a larger slot cannot fund a replayed fishing receipt")
for i, line in ipairs({ 601, mock.secret(602) }) do
    Step(10)
    mock.subZone = "Reed Pool " .. i
    Cast()
    LootLine(nil, line)
    LootLine(nil, line)
    mock.loot[1].sources[2] = 2
    mock.fire("LOOT_OPENED", true, false)
    mock.fire("LOOT_SLOT_CLEARED", 1)
    Eq(list[#list].quantity, 1, "a replay before the slot grew cannot spend its newly observed unit")
    LootLine(nil, 610 + i)
    mock.fire("LOOT_CLOSED")
    Eq(list[#list].quantity, 2, "a separately observed receipt can use the second unit")
end

Section("fishing reconciles independent loot events in either order")
local lootOrders = {
    { name = "clear", clear = true },
    { name = "receipt", receipt = true },
    { name = "unidentified receipt", receipt = true, anonymous = true },
    { name = "clear and receipt", clear = true, receipt = true },
}
for i, early in ipairs(lootOrders) do
    Step(10)
    mock.subZone = "Pine Pool " .. i
    local beforeCatch = #list
    local line = early.anonymous and mock.secret(630 + i) or 630 + i
    CastReady()
    if early.clear then mock.fire("LOOT_SLOT_CLEARED", 1) end
    if early.receipt then LootLine(2, line) end
    Eq(#list, beforeCatch, "a provisional snapshot cannot prove two units")
    mock.loot[1].sources[2] = 2
    mock.fire("LOOT_OPENED", true, false)
    if not early.receipt then LootLine(2, line) end
    if not early.clear then mock.fire("LOOT_SLOT_CLEARED", 1) end
    Eq(#list, beforeCatch + 1, "the fully verified catch survives the early " .. early.name)
    Eq(list[#list].quantity, 2, "the verified catch retains both units")
    mock.fire("LOOT_SLOT_CLEARED", 1)
    LootLine(2, line)
    mock.fire("LOOT_CLOSED")
    Eq(list[#list].quantity, 2, "neither clearing nor reporting a caught slot twice adds loot")
end

Step(10)
local beforeMismatch = #list
CastReady()
LootLine(2, 635)
mock.loot[1].link = unopened
mock.loot[1].sources[2] = 2
mock.fire("LOOT_OPENED", true, false)
mock.fire("LOOT_SLOT_CLEARED", 1)
mock.fire("LOOT_CLOSED")
Eq(#list, beforeMismatch, "a late slot showing a different item cannot confirm an early receipt")

Section("a provisional anonymous receipt cannot displace one that fits the slot")
Step(10)
mock.subZone = "Rushes"
local beforeFitting = #list
CastReady()
LootLine(2)
LootLine()
mock.fire("LOOT_OPENED", true, false)
mock.fire("LOOT_SLOT_CLEARED", 1)
mock.fire("LOOT_CLOSED")
Eq(#list, beforeFitting + 1, "the receipt matching the final slot confirms one catch")
Eq(list[#list].quantity, 1, "the oversized candidate never borrows a unit")

Section("a verified fishing pool supplies just one record for rare loot")
Step(10)
mock.subZone = "Rush Pool"
local rare = "|cff0070dd|Hitem:90081::::::::|h[Sunken Keepsake]|h|r"
local outside = #ns.Gathering.List(journey)
local beforeRare = #list
_G.IsFishingLoot = function() return true end
CastReady(nil, "GameObject-0-1-1412-9-180662-000000001", 1, rare)
mock.fire("LOOT_OPENED", true, false)
mock.fire("LOOT_SLOT_CLEARED", 1)
LootLine(nil, 620, rare)
mock.fire("LOOT_CLOSED")
_G.IsFishingLoot = nil
Eq(#list, beforeRare + 1, "the rare pickup is credited to fishing")
Eq(list[#list].itemID, 90081, "fishing keeps the actual rare item")
Eq(#ns.Gathering.List(journey), outside, "the same rare fishing receipt cannot become outdoor loot")
Step(10)
mock.subZone = "Sedge Pool"
local verified = true
_G.IsFishingLoot = function() return verified end
CastReady(nil, "GameObject-0-1-1412-9-180662-000000003", 1, rare)
mock.fire("LOOT_SLOT_CLEARED", 1)
LootLine(nil, 622, rare)
verified = false
mock.fire("LOOT_OPENED", true, false)
LootLine(nil, 622, rare)
mock.fire("LOOT_CLOSED")
_G.IsFishingLoot = nil
Eq(#list, beforeRare + 2, "an early verified pool pickup is retained once")
Eq(#ns.Gathering.List(journey), outside, "a later snapshot cannot reclassify the open fishing window as outdoor loot")
mock.loot = { { link = rare, sources = { "GameObject-0-1-1412-9-180662-000000002", 1 } } }
mock.fire("LOOT_READY", true)
mock.fire("LOOT_OPENED", true, false)
LootLine(nil, 621, rare)
mock.fire("LOOT_CLOSED")
Eq(#ns.Gathering.List(journey), outside + 1, "ordinary rare outdoor loot still has its own record")

Section("a verified fishing pool survives a temporary loss of the fishing flag")
Step(10)
mock.subZone = "Rushes"
local pool = "GameObject-0-1-1412-9-180662-000000008"
local beforeFlag = #list
verified = true
_G.IsFishingLoot = function() return verified end
CastReady(nil, pool, 1, rare)
verified = false
mock.loot[1].sources[2] = 2
mock.fire("LOOT_OPENED", true, false)
mock.fire("LOOT_SLOT_CLEARED", 1)
LootLine(2, 640, rare)
mock.fire("LOOT_CLOSED")
Eq(#list, beforeFlag + 1, "the already verified pool keeps its catch after the flag flickers")
Eq(list[#list].quantity, 2, "the matching pool still accepts the final slot count")
Eq(#ns.Gathering.List(journey), outside + 1, "the verified catch never appears as outdoor loot")

Section("a late fishing flag classifies an early receipt exactly once")
Step(10)
mock.subZone = "Reed Pool"
local beforeLate = #list
CastReady(nil, pool, 1, rare)
LootLine(nil, 641, rare)
Eq(#ns.Gathering.List(journey), outside + 1, "the ambiguous early receipt has no outdoor record yet")
Eq(#list, beforeLate, "the early receipt alone cannot verify a catch")
verified = true
mock.fire("LOOT_OPENED", true, false)
mock.fire("LOOT_SLOT_CLEARED", 1)
Eq(#list, beforeLate + 1, "verified fishing receives the receipt observed before the flag")
Eq(list[#list].itemID, 90081, "fishing keeps the item from the original receipt")
mock.fire("LOOT_CLOSED")
LootLine(nil, 641, rare)
Eq(list[#list].quantity, 1, "a replay after the window closes does not add a catch")
Eq(#ns.Gathering.List(journey), outside + 1, "the verified item has no second outdoor record")

Section("ordinary outdoor loot can settle after a nearby fishing cast")
Step(10)
verified = false
CastReady(nil, pool, 1, rare)
LootLine(nil, 642, rare)
mock.fire("LOOT_OPENED", true, false)
mock.fire("LOOT_SLOT_CLEARED", 1)
mock.fire("LOOT_CLOSED")
_G.IsFishingLoot = nil
Eq(#list, beforeLate + 1, "an unverified outdoor object does not become a catch")
Eq(#ns.Gathering.List(journey), outside + 2, "the early receipt still settles as ordinary loot")

Section("a late fishing flag recovers a pickup whose source was initially missing")
Step(10)
mock.subZone = "Stony Bank"
local beforeHiddenSource = #list
_G.IsFishingLoot = function() return verified end
_G.GetLootSlotInfo = function() return nil, "Sunken Keepsake", 1 end
CastReady(nil, false, nil, rare)
LootLine(nil, 643, rare)
Eq(#list, beforeHiddenSource, "a source-less slot has no catch before verification")
verified = true
mock.loot[1].sources = { pool, 1 }
mock.fire("LOOT_OPENED", true, false)
mock.fire("LOOT_SLOT_CLEARED", 1)
mock.fire("LOOT_CLOSED")
_G.IsFishingLoot, _G.GetLootSlotInfo = nil, nil
Eq(#list, beforeHiddenSource + 1, "the verified pool recovers the early source-less receipt")
Eq(list[#list].itemID, 90081, "fishing keeps the item identified in the provisional slot")
Eq(#ns.Gathering.List(journey), outside + 2, "the early source-less receipt creates no outdoor record")

Section("an unreadable neighboring slot does not discard an early rare fishing receipt")
Step(10)
mock.subZone = "Salt Quay"
local beforePartial = #list
verified = false
_G.IsFishingLoot = function() return verified end
StartCast()
mock.loot = { { link = rare, sources = { pool, 1 } }, { link = fish, sources = {} } }
mock.fire("LOOT_READY", true)
LootLine(nil, 644, rare)
Eq(#ns.Gathering.List(journey), outside + 2, "the readable slot stays provisional despite its unreadable neighbor")
verified = true
mock.loot[2].sources = { pool, 1 }
mock.fire("LOOT_OPENED", true, false)
mock.fire("LOOT_SLOT_CLEARED", 1)
mock.fire("LOOT_CLOSED")
Eq(#list, beforePartial + 1, "the now-verified pool records the early receipt")
LootLine(nil, 644, rare)
_G.IsFishingLoot = nil
Eq(#list, beforePartial + 1, "a replay creates no second catch")
Eq(list[#list].quantity, 1, "a replay does not add another unit to the catch")
Eq(#ns.Gathering.List(journey), outside + 2, "a replay cannot duplicate a catch as outdoor loot")

Section("ordinary confirmed fishing belongs in the chapter with its waters")
local at = mock.now
local function Ordinary(when, place, map)
    return { kind = "fish", t = when, itemID = fishID, link = fish, quantity = 1,
        quality = 1, subZone = place, mapID = map }
end
local quiet = { Ordinary(at, "Stonewater Pier", 1412), Ordinary(at + 10, "Stonewater Pier", 1412),
    Ordinary(at + 125, "Salt Quay", 1445) }
local reading = Read(quiet, at - 5, at + 145, { { from = at + 20, to = at + 100,
    kind = "flight", mapID1 = 1412, mapID2 = 1445 } })
Has(reading, "I fished at Stonewater Pier.", "the main passage names the first fishing stop")
Has(reading, "I fished at Salt Quay.", "the main passage names the later fishing stop")
Eq(select(2, reading:gsub("I fished at Stonewater Pier", "")), 1, "a run of catches gives one sentence at the same stop")
Lacks(Read({}, at, at + 1), "I fished", "travel without fishing evidence never supplies fishing prose")
quiet[2].first = true
reading = Read(quiet, at - 5, at + 145)
Has(reading, "I caught my first recorded Raw Longjaw Mud Snapper at Stonewater Pier.",
    "a first catch adds to the visit without displacing its place and activity")
Lacks(reading, "I fished at Stonewater Pier.", "the catch already establishes fishing at that pier")
Has(reading, "I fished at Salt Quay.", "the later stop still has its own story")

Section("a verified fishing window can receive loot before it exposes the item or count")
_G.IsFishingLoot = function() return true end
for i, missing in ipairs({ "link", "count" }) do
    Step(10)
    mock.subZone = i == 1 and "Willow Bank" or "South Pier"
    local beforeIncomplete = #list
    StartCast()
    mock.loot = { { link = rare, sources = { pool, 1 } } }
    if missing == "link" then mock.loot[1].link = mock.secret(rare)
    else mock.loot[1].sources[2] = mock.secret(1) end
    mock.fire("LOOT_READY", true)
    LootLine(nil, 645 + i, rare)
    Eq(#list, beforeIncomplete, "the incomplete snapshot proves no catch")
    if missing == "count" then
        mock.fire("LOOT_SLOT_CLEARED", 1)
        Eq(#list, beforeIncomplete, "clearing a slot with an unreadable count still proves no catch")
    end
    mock.loot = { { link = rare, sources = { pool, 1 } } }
    mock.fire("LOOT_OPENED", true, false)
    if missing == "link" then
        Eq(#list, beforeIncomplete, "the completed offer still needs a cleared slot")
        mock.fire("LOOT_SLOT_CLEARED", 1)
    end
    mock.fire("LOOT_CLOSED")
    Eq(#list, beforeIncomplete + 1, "the verified catch survives the initially unreadable " .. missing)
    Eq(list[#list].quantity, 1, "the catch uses only the cleared quantity")
end

Section("an incomplete fishing slot keeps its readable item and source")
Step(10)
mock.subZone = "Alder Bank"
local beforeConflict = #list
StartCast()
mock.loot = { { link = rare, sources = { pool, mock.secret(1) } } }
mock.fire("LOOT_READY", true)
LootLine(nil, 652)
mock.loot = { { link = fish, sources = { pool, 1 } } }
mock.fire("LOOT_OPENED", true, false)
mock.fire("LOOT_SLOT_CLEARED", 1)
mock.fire("LOOT_CLOSED")
Eq(#list, beforeConflict, "an unreadable count cannot erase a contradictory item")
Step(10)
StartCast()
mock.loot = { { link = mock.secret(rare), sources = { pool, 1 } } }
mock.fire("LOOT_READY", true)
LootLine(nil, 653, rare)
mock.loot = { { link = rare, sources = { "GameObject-0-1-1412-9-180662-000000009", 1 } } }
mock.fire("LOOT_OPENED", true, false)
mock.fire("LOOT_SLOT_CLEARED", 1)
mock.fire("LOOT_CLOSED")
Eq(#list, beforeConflict, "an unreadable link cannot erase a contradictory source")
Step(10)
StartCast()
mock.loot = { { link = mock.secret(rare), sources = { "Creature-0-1-1412-9-180662-000000009", 1 } } }
mock.fire("LOOT_READY", true)
LootLine(nil, 654, rare)
_G.GetLootSlotInfo = function() return nil, "Sunken Keepsake", 1 end
mock.loot = { { link = rare, sources = {} } }
mock.fire("LOOT_OPENED", true, false)
mock.fire("LOOT_SLOT_CLEARED", 1)
LootLine(nil, 654, rare)
mock.fire("LOOT_CLOSED")
Eq(#list, beforeConflict, "a later unreadable source cannot override a known corpse")
_G.GetLootSlotInfo = nil
Step(10)
CastReady(nil, pool, 1, rare)
mock.loot = { { link = mock.secret(rare), sources = { "GameObject-0-1-1412-9-180662-000000009", 1 } } }
mock.fire("LOOT_OPENED", true, false)
mock.fire("LOOT_SLOT_CLEARED", 1)
LootLine(nil, 655, rare)
mock.fire("LOOT_CLOSED")
Eq(#list, beforeConflict, "a later unreadable link cannot hide a contradictory source")
_G.IsFishingLoot = nil

Section("an unrelated chest can close during an eligible fishing cast")
Step(10)
mock.subZone = "Rushes"
local beforeChest, beforeBobber = #ns.Gathering.List(journey), #list
local activeCast = "Cast-fishing-around-chest"
mock.fire("UNIT_SPELLCAST_CHANNEL_START", "player", activeCast, 7620)
mock.loot = { { link = rare, sources = { pool, 1 } } }
mock.fire("LOOT_READY", true)
mock.fire("LOOT_OPENED", true, false)
LootLine(nil, 648, rare)
mock.fire("LOOT_CLOSED")
Eq(#ns.Gathering.List(journey), beforeChest + 1, "the chest keeps its outdoor loot")
mock.fire("UNIT_SPELLCAST_CHANNEL_STOP", "player", activeCast, 7620)
mock.loot = { { link = fish, sources = { bobber, 1 } } }
mock.fire("LOOT_OPENED", true, false)
mock.fire("LOOT_SLOT_CLEARED", 1)
LootLine(nil, 649)
mock.fire("LOOT_CLOSED")
Eq(#list, beforeBobber + 1, "the original cast can still land its verified catch")

Section("the next fishing cast preserves a verified closed window's receipt grace")
Step(10)
mock.subZone = "Heather Bank"
local beforeTail = #list
Cast()
mock.fire("LOOT_SLOT_CLEARED", 1)
mock.fire("LOOT_CLOSED")
Step(1)
mock.subZone = "East Pier"
StartCast()
LootLine(nil, 650)
Eq(#list, beforeTail + 1, "the first cast's late receipt is retained after the next cast starts")
Eq(list[#list].subZone, "Heather Bank", "the prior cast supplies the location")
mock.loot = { { link = fish, sources = { bobber, 1 } } }
mock.fire("LOOT_OPENED", true, false)
mock.fire("LOOT_SLOT_CLEARED", 1)
LootLine(nil, 650)
Eq(#list, beforeTail + 1, "a replay cannot fund the next cast")
LootLine(nil, 651)
mock.fire("LOOT_CLOSED")
Eq(#list, beforeTail + 2, "the new cast has its own catch")

Section("an early receipt and clear wait for the full fishing snapshot")
Step(10)
mock.subZone = "Stony Inlet"
local beforeEarlyClear = #list
CastReady()
LootLine(nil, 656)
mock.fire("LOOT_SLOT_CLEARED", 1)
Eq(#list, beforeEarlyClear, "READY does not commit the catch before OPENED can contradict it")
mock.loot[1].sources[1] = "Creature-0-1-1412-9-180662-000000010"
mock.fire("LOOT_OPENED", true, false)
mock.fire("LOOT_CLOSED")
Eq(#list, beforeEarlyClear, "a contradiction excludes the staged catch")

Section("a changed fishing slot cannot credit the old source")
Step(10)
Cast()
mock.loot[1].sources[1] = pool
mock.fire("LOOT_SLOT_CHANGED", 1)
LootLine(nil, 657)
mock.fire("LOOT_SLOT_CLEARED", 1)
mock.fire("LOOT_CLOSED")
Eq(#list, beforeEarlyClear, "an identified source change removes the original offer")

Section("a known bobber can hold an early receipt while its count is unreadable")
Step(10)
_G.IsFishingLoot = function() return mock.secret(true) end
CastReady(nil, bobber, mock.secret(1))
LootLine(nil, 658)
mock.loot[1].sources[2] = 1
mock.fire("LOOT_OPENED", true, false)
mock.fire("LOOT_SLOT_CLEARED", 1)
mock.fire("LOOT_CLOSED")
_G.IsFishingLoot = nil
Eq(#list, beforeEarlyClear + 1, "the exact bobber and cleared quantity verify the early receipt")
Eq(list[#list].quantity, 1, "the receipt is recorded once")

Section("a timely READY receipt survives a delayed matching open or close")
for i, event in ipairs({ "LOOT_OPENED", "LOOT_CLOSED" }) do
    Step(10)
    mock.subZone = i == 1 and "Alder Inlet" or "Willow Inlet"
    local beforeDelay = #list
    CastReady()
    LootLine(nil, 659 + i)
    mock.fire("LOOT_SLOT_CLEARED", 1)
    Step(3)
    mock.fire(event, true, false)
    if event == "LOOT_OPENED" then mock.fire("LOOT_CLOSED") end
    Eq(#list, beforeDelay + 1, "a timely receipt and clear survive waiting for " .. event)
end

Section("waiting for a final snapshot does not extend an unmatched receipt's grace")
Step(10)
local beforeExpired = #list
CastReady()
LootLine(2, 662)
mock.fire("LOOT_SLOT_CLEARED", 1)
Step(3)
mock.loot[1].sources[2] = 2
mock.fire("LOOT_OPENED", true, false)
mock.fire("LOOT_CLOSED")
Eq(#list, beforeExpired, "late quantity alone cannot revive an unmatched receipt")

Section("late pool verification keeps early evidence from a compatible slot")
for i, missingCount in ipairs({ true, false }) do
    Step(10)
    mock.subZone = missingCount and "Birch Inlet" or "Juniper Inlet"
    local beforePool = #list
    local fishingFlag = false
    _G.IsFishingLoot = function() return fishingFlag end
    CastReady(nil, pool, missingCount and mock.secret(1) or 1)
    LootLine(nil, 663 + i)
    if not missingCount then
        mock.fire("LOOT_SLOT_CLEARED", 1)
        Step(3)
    end
    Eq(#list, beforePool, "a compatible slot remains uncredited while fishing is unverified")
    fishingFlag = true
    mock.loot[1].sources[2] = 1
    mock.fire("LOOT_OPENED", true, false)
    if missingCount then mock.fire("LOOT_SLOT_CLEARED", 1) end
    mock.fire("LOOT_CLOSED")
    Eq(#list, beforePool + 1, "verification keeps the earlier evidence for the same pool")
    Eq(list[#list].quantity, 1, "a later verification records the receipt once")
end
_G.IsFishingLoot = nil

Section("a slot changing from an outdoor chest cannot credit the old chest")
local beforeChangedChest, beforeChangedCatch = #ns.Gathering.List(journey), #list
local fishingFlag = false
_G.IsFishingLoot = function() return fishingFlag end
mock.SetUnit("softinteract", { name = { "Sealed Chest" }, guid = pool })
for i, verifiedChange in ipairs({ true, false }) do
    Step(10)
    fishingFlag = false
    CastReady(nil, pool, 1, rare)
    mock.fire("LOOT_OPENED", true, false)
    fishingFlag = verifiedChange
    mock.loot[1].sources[1] = bobber
    if not verifiedChange then mock.loot[1].link = mock.secret(rare) end
    mock.fire("LOOT_SLOT_CHANGED", 1)
    LootLine(nil, 665 + i, rare)
    mock.fire("LOOT_SLOT_CLEARED", 1)
    mock.fire("LOOT_CLOSED")
    Eq(#ns.Gathering.List(journey), beforeChangedChest, "the old chest gets no receipt after a source change")
    Eq(#list, beforeChangedCatch, "a different source cannot credit the provisional fishing slot either")
end
Step(10)
CastReady(nil, pool, 1, rare)
mock.fire("LOOT_OPENED", true, false)
mock.fire("LOOT_SLOT_CHANGED", 1)
LootLine(nil, 668, rare)
mock.fire("LOOT_CLOSED")
Eq(#ns.Gathering.List(journey), beforeChangedChest + 1, "an unchanged chest still receives its verified outdoor loot")
_G.IsFishingLoot = nil
mock.SetUnit("softinteract", nil)

Section("an opened bobber can hold a receipt while its quantity is unreadable")
Step(10)
mock.subZone = "Hazel Inlet"
local beforeOpenQuantity = #list
CastReady(nil, bobber, mock.secret(1))
mock.fire("LOOT_OPENED", true, false)
LootLine(nil, 669)
Eq(#list, beforeOpenQuantity, "a receipt cannot set its own offered quantity")
mock.loot[1].sources[2] = 1
mock.fire("LOOT_SLOT_CHANGED", 1)
Eq(#list, beforeOpenQuantity, "the restored quantity still needs a cleared slot")
mock.fire("LOOT_SLOT_CLEARED", 1)
mock.fire("LOOT_CLOSED")
Eq(#list, beforeOpenQuantity + 1, "the open window records the early receipt after the slot clears")
Eq(list[#list].quantity, 1, "the restored slot supplies one catch")

Section("a slot update can verify a common pool catch")
Step(10)
mock.subZone = "Pine Inlet"
local beforeSlotFlag, beforePoolLoot = #list, #ns.Gathering.List(journey)
local lateFlag = mock.secret(true)
_G.IsFishingLoot = function() return lateFlag end
CastReady(nil, pool, 1)
mock.fire("LOOT_OPENED", true, false)
LootLine(nil, 670)
mock.fire("LOOT_SLOT_CLEARED", 1)
Eq(#list, beforeSlotFlag, "a common pool catch still needs native verification")
lateFlag = true
mock.fire("LOOT_SLOT_CHANGED", 1)
mock.fire("LOOT_CLOSED")
_G.IsFishingLoot = nil
Eq(#list, beforeSlotFlag + 1, "the flag on a slot change verifies the matching pool catch")
Eq(#ns.Gathering.List(journey), beforePoolLoot, "the common pool needed no outdoor offer")
