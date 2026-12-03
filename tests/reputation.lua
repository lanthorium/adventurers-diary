local T = ...
local Eq, Check, mock = T.Eq, T.Check, T.mock
local ns = T.Boot()
local me, map = ns.ownGUID, 1412
local start = os.time({ year = 2026, month = 11, day = 8, hour = 12 })
mock.now, mock.mapID = start, map
local j = ns.Journey.Begin(me, start, 10, map)
local oldReputation, oldGossip = C_Reputation, C_GossipInfo
local oldUnfriendly = FACTION_STANDING_LABEL3
local oldNeutral, oldFriendly, oldHonoured = FACTION_STANDING_LABEL4, FACTION_STANDING_LABEL5, FACTION_STANDING_LABEL6
FACTION_STANDING_LABEL3 = "Unfriendly"
FACTION_STANDING_LABEL4, FACTION_STANDING_LABEL5, FACTION_STANDING_LABEL6 = "Neutral", "Friendly", "Honoured"

local rows, factions, major, paragon, friendship = { 81, 92 }, {}, {}, {}, {}
local function Faction(id, reaction, title)
    local threshold = ({ [3] = -3000, [4] = 0, [5] = 3000, [6] = 9000, [7] = 21000, [8] = 42000 })[reaction]
    factions[id] = { factionID = id, name = title or "The River Wardens", reaction = reaction,
        currentStanding = threshold, currentReactionThreshold = threshold,
        nextReactionThreshold = reaction == 8 and threshold or threshold + 3000,
        isHeader = false, isCollapsed = false, isAccountWide = false }
    return factions[id]
end

C_Reputation = {
    GetNumFactions = function() return #rows end,
    GetFactionDataByIndex = function(i) return factions[rows[i]] end,
    GetFactionDataByID = function(id) return factions[id] end,
    IsMajorFaction = function(id) return major[id] == true end,
    IsFactionParagonForCurrentPlayer = function(id) return paragon[id] == true end,
}
C_GossipInfo = { GetFriendshipReputation = function(id) return friendship[id] end }

local function Refresh()
    mock.now = mock.now + 30
    mock.fire("UPDATE_FACTION")
    mock.RunTimers()
end
local function History() return j.reputationChanges or {} end

T.Section("standard personal standing changes with a known baseline")
Faction(81, 4)
Faction(92, 5, "The Lantern Watch")
mock.fire("PLAYER_ENTERING_WORLD")
mock.RunTimers()
Eq(#History(), 0, "initial readings are baselines")
rows = { 92, 81 }
Refresh()
Eq(#History(), 0, "reordering faction rows preserves their identities")
factions[81].currentStanding = 2000
Refresh()
Eq(#History(), 0, "points inside one tier do not add a milestone")
mock.now = mock.now + 30
mock.fire("UPDATE_FACTION")
mock.fire("UPDATE_FACTION")
Faction(81, 5)
mock.RunTimers()
Eq(#History(), 1, "two refresh cues coalesce to one observed later tier")
local first = History()[1]
Eq(first.factionID, 81, "the changed faction has its stable ID")
Eq(first.before, 4, "source tier retained")
Eq(first.after, 5, "destination tier retained")
Check(first.observedSince < first.t, "the fact keeps its observation interval")
Refresh()
Eq(#History(), 1, "an unchanged tier is not recorded twice")

T.Section("search and read the known change")
local ctx = ns.JourneyRecap.Context(me, mock.now)
local index = ns.JourneyDays.Build(j, ctx, { zones = {} })
local result = ns.JournalMemories.Find(index, me, "river wardens")[1]
Eq(result.clue, first.title, "the public faction title is searchable")
Eq(result.at, first.t, "the title points to the observation")
local entry = ns.JourneyRecap.Gather(j, start, mock.now + 1, ctx)
local text = table.concat(ns.UI.JourneyText.Lines(entry, mock.now), " ")
Check(text:find("My standing with The River Wardens rose from Neutral to Friendly.", 1, true),
    "the diary describes both known tiers")
FACTION_STANDING_LABEL4 = nil
local partial = table.concat(ns.UI.JourneyText.Lines(entry, mock.now), " ")
Check(partial:find("My standing with The River Wardens rose to Friendly.", 1, true),
    "a readable new standing keeps the observed direction when the old label is unavailable")
FACTION_STANDING_LABEL5 = nil
local unnamed = table.concat(ns.UI.JourneyText.Lines(entry, mock.now), " ")
Check(unnamed:find("My standing with The River Wardens improved.", 1, true),
    "both unreadable labels leave the observed direction available")
FACTION_STANDING_LABEL4 = "Neutral"
local oldOnly = table.concat(ns.UI.JourneyText.Lines(entry, mock.now), " ")
Check(oldOnly:find("My standing with The River Wardens rose above Neutral.", 1, true),
    "the former standing can place the rise when the new label is unavailable")
FACTION_STANDING_LABEL4, FACTION_STANDING_LABEL5 = "Neutral", "Friendly"
first.before = 99
local invalidTier = table.concat(ns.UI.JourneyText.Lines(entry, mock.now), " ")
Check(invalidTier:find("I was now Friendly with The River Wardens.", 1, true),
    "an invalid saved starting tier cannot establish a decrease: " .. invalidTier)
first.before = 4
Check(not text:find("first time", 1, true), "the wording never asserts a personal first")

T.Section("missing, unreadable and special rows")
Faction(81, 6).isCollapsed = true
Refresh()
Faction(81, 6)
Refresh()
Eq(#History(), 1, "opening a previously collapsed faction takes a baseline")
Faction(81, 7).isHeader = true
Refresh()
Faction(81, 7)
Refresh()
Eq(#History(), 1, "a header cannot bridge successive readings")
Faction(81, 6).currentStanding = mock.secret(9000)
Refresh()
Faction(81, 6)
Refresh()
Eq(#History(), 1, "a restricted counter breaks the comparison")
Faction(81, 5).currentStanding = 6000
Refresh()
Faction(81, 5)
Refresh()
Eq(#History(), 1, "a contradictory threshold is not a verified tier")
Faction(81, 3)
Refresh()
Eq(History()[2].after, 3, "an ordinary decrease is also a recorded change")
local decline = History()[2]
local afterDecline = ns.JourneyRecap.Gather(j, decline.t, decline.t + 1, ctx)
local reading = table.concat(ns.UI.JourneyText.Lines(afterDecline, mock.now), " ")
Check(reading:find("My standing with The River Wardens fell from Friendly to Unfriendly.", 1, true),
    "a loss of standing reads in its recorded direction")
FACTION_STANDING_LABEL5 = nil
local knownLoss = table.concat(ns.UI.JourneyText.Lines(afterDecline, mock.now), " ")
Check(knownLoss:find("My standing with The River Wardens fell to Unfriendly.", 1, true),
    "a decrease can name the known destination when the old label is unavailable")
FACTION_STANDING_LABEL3 = nil
local unnamedLoss = table.concat(ns.UI.JourneyText.Lines(afterDecline, mock.now), " ")
Check(unnamedLoss:find("My standing with The River Wardens fell.", 1, true),
    "a loss stays clear with neither label available")
FACTION_STANDING_LABEL5 = "Friendly"
local oldOnlyLoss = table.concat(ns.UI.JourneyText.Lines(afterDecline, mock.now), " ")
Check(oldOnlyLoss:find("My standing with The River Wardens fell below Friendly.", 1, true),
    "a decrease can name the known starting tier when the destination label is unavailable")
FACTION_STANDING_LABEL3, FACTION_STANDING_LABEL5 = "Unfriendly", "Friendly"
rows = {}
Refresh()
rows = { 81, 92 }
Faction(81, 4)
Refresh()
Eq(#History(), 2, "the return after an empty list reads a baseline")

Faction(81, 6).isAccountWide = true
Faction(92, 6, "The Lantern Watch")
major[92] = true
Refresh()
Eq(#History(), 2, "account-wide and major faction changes do not become personal tier claims")
Faction(81, 7)
major[92] = nil
paragon[81] = true
friendship[92] = { friendshipFactionID = 92 }
Refresh()
Eq(#History(), 2, "special standings use no standard tier claim")
paragon[81], friendship[92] = nil, nil
Faction(81, 7)
Faction(92, 6, "The Lantern Watch")
Refresh()
Eq(#History(), 2, "becoming readable only establishes the new baseline")

T.Section("simultaneous readings and capture boundaries")
Faction(81, 8)
Faction(92, 7, "The Lantern Watch")
Refresh()
Eq(#History(), 4, "two verified factions changed independently")
Eq(History()[3].factionID, 81, "same-read changes have a stable order")
Eq(History()[4].factionID, 92, "no first-quest or single-grant attribution is needed")

mock.fire("UPDATE_FACTION")
mock.fire("PLAYER_LEAVING_WORLD")
Faction(81, 7)
mock.RunTimers()
Eq(#History(), 4, "the previous world's queued read cannot run during loading")
mock.fire("PLAYER_ENTERING_WORLD")
mock.RunTimers()
Eq(#History(), 4, "the new world starts a fresh baseline")
Faction(81, 6)
Refresh()
Eq(#History(), 5, "valid standing changes resume after loading")
ns.SetSetting("keepRoute", false)
Faction(81, 5)
Refresh()
ns.SetSetting("keepRoute", true)
Eq(#History(), 5, "enabling capture creates a baseline without claiming the gap")
Faction(81, 4)
Refresh()
Eq(#History(), 6, "capture resumes from the enabled baseline")

for i = 1, 130 do
    Faction(81, i % 2 == 0 and 4 or 5)
    Refresh()
end
Eq(#History(), 128, "the newest bounded faction milestones are retained")
Check(History()[1].t > first.t, "old unedited standing rows are pruned")
T.Section("record the game's point gains and losses between standing tiers")
local oldIncreased, oldDecreased = FACTION_STANDING_INCREASED, FACTION_STANDING_DECREASED
FACTION_STANDING_INCREASED = "Reputation with %s increased by %d."
FACTION_STANDING_DECREASED = "%2$d reputation lost with %1$s."
local function Receipt(text, line)
    mock.fire("CHAT_MSG_COMBAT_FACTION_CHANGE", text, "", nil, nil, nil, nil, nil, nil, nil, nil, line)
end
local function Points() return j.reputationPoints or {} end
local receiptsFrom = mock.now + 1
mock.now = receiptsFrom
Receipt("Reputation with The River Wardens increased by 20.", 171)
Receipt("10 reputation lost with The Lantern Watch.", 172)
Receipt("Reputation with The River Wardens increased by 20.", 171)
Receipt("Reputation with The River Wardens increased by 20.", 173)
Receipt("Reputation with The Dune Riders increased by 5.", 0)
Receipt("Reputation with The Dune Riders increased by 5.", 0)
Receipt(mock.secret("Reputation with The River Wardens increased by 80."), 174)
Receipt("A player says reputation increased by 70.", 175)
Receipt("Reputation with The River Wardens increased by 0.", 176)
factions[81].currentStanding = 3040
Refresh()

Eq(#Points(), 5, "capture both directions once per identified game message, including unreadable faction sheets")
Eq(Points()[1].delta, 20, "a gain saves the actual point amount")
Eq(Points()[1].factionID, 81, "an exact match to a known faction saves its ID")
Eq(Points()[1].t, receiptsFrom, "the time belongs to the game message")
Eq(Points()[2].delta, -10, "a loss preserves its sign and supports reordered locale arguments")
Eq(Points()[4].title, "The Dune Riders", "a faction outside the pane remains identifiable by name")
Eq(Points()[4].factionID, nil, "a hidden faction does not receive a guessed ID")
Check(History()[#History()].t < receiptsFrom, "same-tier grants do not manufacture a tier milestone")

local outingFrom = receiptsFrom - 1
j.segments = { { kind = "stop", from = outingFrom, to = mock.now, seconds = mock.now - outingFrom,
    mapID = map, subZone = "Red Rocks", x = 0.44, y = 0.54, r = 20, levelFrom = 10, levelTo = 10 } }
j.sittings = ns.Sittings.Lines({ { from = outingFrom, to = mock.now } })
ns.Journey.Touch()
local diary = ns.UI.YourDiary
ns.UI.ShowJournal(nil, "journey")
Check(diary.OpenOutingAt(receiptsFrom), "open the outing containing the faction receipts")
local page = ns.UI.JourneyPage()
local gain, loss = "I gained 20 reputation with The River Wardens.", "I lost 10 reputation with The Lantern Watch."
local function Find(lines, words)
    for _, row in ipairs(lines) do
        if row.text == words then return row end
    end
end
Check(not Find(page.items, gain), "routine points stay in Details")
local toggle = Find(page.items, ns.L["Notes and details"])
Check(toggle, "the outing offers Details for the receipts")
toggle.action()
local shownGain, shownLoss = Find(page.items, gain), Find(page.items, loss)
Check(shownGain and shownGain.expandedDetail, "the outing Details show gains")
Check(shownLoss and shownLoss.expandedDetail, "the outing Details show losses")
Eq(shownGain.detailAt, receiptsFrom, "the ledger keeps the gain's exact time")
Eq(shownLoss.detailAt, receiptsFrom, "the ledger keeps the loss's exact time")
local mapScope = ns.JourneyRecap.Gather(j, outingFrom, mock.now, ns.JourneyRecap.Context(me, mock.now))
local mapText = table.concat(ns.UI.JourneyText.Lines(mapScope, mock.now, {}, true), " ")
Check(not mapText:find(gain, 1, true), "a full-map account is not filled with routine point receipts")
local pointsIndex = ns.JourneyDays.Build(j, ns.JourneyRecap.Context(me, mock.now), { zones = {} })
Eq(ns.JournalMemories.Find(pointsIndex, me, "dune riders")[1].clue, "The Dune Riders", "faction receipts are searchable by name")

local factionHistory
for _, row in ipairs(diary.SubjectHistory.Index(me).rows) do
    if row.subject.kind == "faction" and row.subject.id == 92 then factionHistory = row; break end
end
Check(factionHistory and factionHistory.words == "The Lantern Watch", "the faction is named in Histories even with earlier tier records")
local reading = diary.SubjectHistory.Reading(me, factionHistory.subject)
local sawLoss
for _, row in ipairs(reading.rows) do
    if row.at == receiptsFrom and row.words == loss then sawLoss = true; break end
end
Check(sawLoss, "the named faction history includes the recorded loss")
toggle.action()

ns.SetSetting("keepRoute", false)
Receipt("Reputation with The River Wardens increased by 20.", 177)
ns.SetSetting("keepRoute", true)
mock.fire("PLAYER_LEAVING_WORLD")
Receipt("Reputation with The River Wardens increased by 20.", 178)
Eq(#Points(), 5, "no receipts during loading or when route capture is off")
mock.fire("PLAYER_ENTERING_WORLD")
Receipt("Reputation with The River Wardens increased by 20.", 178)
Eq(#Points(), 6, "an explicit receipt can arrive before the standing baseline settles")
Eq(Points()[6].factionID, nil, "an early receipt waits for no faction pane data")
FACTION_STANDING_INCREASED, FACTION_STANDING_DECREASED = oldIncreased, oldDecreased

T.Section("read linked and interrupted standing changes in the dated diary")
local root = ((arg[0] or ""):match("^(.*)[/\\]") or "tests") .. "/.."
local Copy = dofile(root .. "/tests/fixtures/WetlandsCopy.lua").Copy
local rankDay = ns.DayStart(mock.now) + ns.DAY + 12 * 3600
local function StandingOuting(at, lastTier, interrupted, expanded, repeated)
    local title = "The River Wardens"
    local function Change(offset, before, after)
        ns.Reputation.Record(j, { reaction = before, at = at + offset - 10 },
            { id = 81, title = title, reaction = after, at = at + offset })
    end
    Change(20, 4, 5)
    if repeated then
        Change(35, 5, 4)
        Change(55, 4, 5)
    end
    if lastTier then Change(80, 5, lastTier) end
    if repeated then
        ns.Journey.Append(j, ns.Reputation.points, { t = at + 105, title = title, factionID = 81, delta = 20 })
    end
    if interrupted then j.levels[11] = { at = at + 50 } end
    j.segments[#j.segments + 1] = { kind = "stop", from = at, to = at + 120, seconds = 120, mapID = map,
        subZone = "Red Rocks", x = 0.44, y = 0.54, r = 30, levelFrom = 10, levelTo = interrupted and 11 or 10 }
    j.sittings = ns.Sittings.Lines({ { from = at, to = at + 120 } })
    mock.now = at + 120
    ns.Journey.Touch()
    local words, current = Copy(ns, at, expanded == true)
    if expanded then
        for _, item in ipairs(current.items) do
            if item.chapterKey == "outing-details" then item.action(); break end
        end
    end
    return words
end
local adjacent = StandingOuting(rankDay, 6)
Check(adjacent:find("My standing with The River Wardens rose from Neutral to Friendly. Later I was Honoured.", 1, true),
    "successive rises in the same standing read together: " .. adjacent)
local reversed = StandingOuting(rankDay + ns.DAY, 3, false, true)
local fall = "My standing with The River Wardens fell from Friendly to Unfriendly."
local reversalAt, reversalEnd = reversed:find(fall, 1, true)
Check(reversed:find("My standing with The River Wardens rose from Neutral to Friendly.", 1, true)
    and reversalAt and not reversed:find(fall, reversalEnd + 1, true),
    "a reversal keeps its own wording once in the expanded diary: " .. reversed)
local interrupted = StandingOuting(rankDay + 2 * ns.DAY, 6, true)
Check(interrupted:find("Friendly.\n\nI reached level 11.\n\nMy standing with The River Wardens rose from Friendly to Honoured.", 1, true),
    "an intervening milestone keeps the two changes separate: " .. interrupted)
local repeated = StandingOuting(rankDay + 3 * ns.DAY, 6, false, true, true)
local lostStanding = repeated:find("My standing with The River Wardens fell from Friendly to Neutral.", 1, true)
local regainedStanding = repeated:find("My standing with The River Wardens rose from Friendly to Honoured.", 1, true)
local points = repeated:find("I gained 20 reputation with The River Wardens.", 1, true)
Check(not repeated:find("Later I was Honoured.", 1, true) and lostStanding and regainedStanding
    and lostStanding < regainedStanding,
    "a skipped reversal and recovery cannot make distant changes look adjacent: " .. repeated)
Check(regainedStanding and points and regainedStanding < points,
    "standing changes and point receipts retain their order in Details: " .. repeated)
FACTION_STANDING_LABEL4 = nil
local partialCopy = StandingOuting(rankDay + 4 * ns.DAY, nil, false, true)
Check(partialCopy:find("My standing with The River Wardens rose to Friendly.", 1, true),
    "expanded Copy names the available tier and keeps the direction: " .. partialCopy)

C_Reputation, C_GossipInfo = oldReputation, oldGossip
FACTION_STANDING_LABEL3 = oldUnfriendly
FACTION_STANDING_LABEL4, FACTION_STANDING_LABEL5, FACTION_STANDING_LABEL6 = oldNeutral, oldFriendly, oldHonoured
