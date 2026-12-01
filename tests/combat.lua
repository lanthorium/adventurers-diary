-- Your Diary's fights in more depth: the close calls (JRN-25), and how
-- many kills a quest's drops took (JRN-26), told as bad luck when they
-- took far too many.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()

local J, R, Combat = ns.Journey, ns.JourneyRecap, ns.Hunts
local SELF, STRANGER = F.SELF, F.STRANGER

local STRIDER1 = "Creature-0-4615-1-832-2955-00004B69A3"
local STRIDER2 = "Creature-0-4615-1-832-2955-00004B69A4"
local STRIDER3 = "Creature-0-4615-1-832-2955-00004B69A5"
local WOLF = "Creature-0-4615-1-832-2958-00004B6A01"
local CHIEF = "Creature-0-4615-1-832-3035-00004B6B01"
local MEAT = "|cffffffff|Hitem:4739::::::::5:::::|h[Plainstrider Meat]|h|r"
local SHELLS = "|cff9d9d9d|Hitem:5134::::::::5:::::|h[Cracked Egg Shells]|h|r"

-- The user's own loot lines (the client's enUS strings): what a hunt counts
-- as looted.
_G.LOOT_ITEM_SELF = "You receive loot: %s."
_G.LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
local function Looted(link, n)
    local text = "You receive loot: " .. link .. (n and ("x" .. n) or "") .. "."
    mock.fire("CHAT_MSG_LOOT", text, "x", "", "", "", "", 0, 0, "", 0, 1, F.SELF.guid)
end

local function Mob(guid, name, extra)
    local def = { guid = guid, name = { name }, isPlayer = false, hostile = true }
    for key, value in pairs(extra or {}) do def[key] = value end
    return def
end

local survived = {}
ns.On("SD_FIGHT_SURVIVED", function(_, record) survived[#survived + 1] = record end)

local function Fight(targets, opts)
    opts = opts or {}
    mock.inCombat = true
    mock.fire("PLAYER_REGEN_DISABLED")
    for _, def in ipairs(targets) do
        mock.SetUnit("target", def)
        mock.fire("PLAYER_TARGET_CHANGED")
    end
    mock.now = mock.now + 40
    if opts.duel then ns.Fire("SD_DUEL_FINISHED", STRANGER.guid, opts.duel) end
    mock.inCombat = false
    mock.SetUnit("target", nil)
    mock.fire("PLAYER_REGEN_ENABLED")
    if opts.afterCombat then opts.afterCombat() end
    mock.RunTimers()
end

mock.fire("PLAYER_ENTERING_WORLD", true, false)
mock.RunTimers()
local j = J.Mine()
Check(j, "setup: no route")

--------------------------------------------------------------------------
Section("mapped combat stays context until the player confirms it")

local Close = ns.CloseCalls
local ctx = { sessions = {}, notes = {}, visits = {} }
local start = mock.now
Fight({ Mob(STRIDER1, "Plainstrider") })
local call = Close.List(j)[1]
Check(call and survived[1] == call, "the fight needs no damage-meter reading")
Eq(call.t - call.seconds, start, "combat has its original start time")
Eq(call.mapID, mock.mapID, "combat keeps its observed end location")
Eq(call.pct, nil, "combat does not invent health")
Eq(call.name, nil, "merely selecting a creature made it an attacker")
Eq(j.names[2955][1], "Plainstrider", "the observed creature was not remembered for name lookup")
Check(Close.ContextOnly(call), "combat became an automatic close call")
Eq(Close.Lines(R.Gather(j, start, mock.now + 1, ctx)), nil, "an ordinary fight told a story")

local originalDebt = _G.UnitThreatSituation
local originalTarget = _G.UnitIsUnit
_G.UnitThreatSituation = function() return 3 end
_G.UnitIsUnit = function(unit, other) return unit == "targettarget" and other == "player" end
local endMap, endX, endY = ns.ZoneWhere()
local attackedAt = mock.now
Fight({ Mob(CHIEF, "Kolkar Chief", { classification = "elite", level = 14 }) }, {
    afterCombat = function() mock.position = { x = 0.7, y = 0.2 } end,
})
_G.UnitThreatSituation, _G.UnitIsUnit = originalDebt, originalTarget
local exact = Close.List(j)[2]
Check(exact and survived[2] == exact and exact.t - exact.seconds == attackedAt,
    "back-to-back fights retain separate combat windows")
Check(exact.mapID == endMap and exact.x == endX and exact.y == endY, "movement after combat relocated its mark")
Eq(exact.name, "Kolkar Chief", "the verified attacker did not come through")
Eq(exact.rank, "elite", "the verified rank did not come through")
Check(ns.Custom.Edit("close", exact, {}, true), "the player could not confirm the fight without entering health")
Check(not ns.Custom.Edit("close", exact, {}, true), "confirming twice duplicated the kept fight")
local authored = ns.Custom.Read(exact)
Check(authored.confirmed and authored.customOf == exact and authored.t == exact.t and authored.pct == nil,
    "confirming a fight lost its anchor or filled in its health")
Check(not Close.ContextOnly(authored), "the player's close call stayed context")

mock.dead = true
Fight({})
mock.dead = false
mock.inInstance, mock.instanceType = true, "pvp"
Fight({})
mock.inInstance, mock.instanceType = false, "party"
Fight({}, { duel = "lost" })
ns.Fire("SD_DUEL_STARTED", STRANGER.guid)
Fight({})
ns.Fire("SD_DUEL_FINISHED", STRANGER.guid, "fled")
ns.db.settings.keepRoute = false
Fight({})
ns.db.settings.keepRoute = true
Eq(#Close.List(j), 2, "a death, duel, battleground or paused route generated an outdoor survival record")
Eq(#survived, 2, "an excluded fight emitted a survival record")

--------------------------------------------------------------------------
Section("what an objective wants")

local function Parsed(text)
    local item, have, need = Combat.Parse(text)
    return ("%s|%s|%s"):format(tostring(item), tostring(have), tostring(need))
end
Eq(Parsed("Plainstrider Meat: 3/7"), "Plainstrider Meat|3|7", "the usual form")
Eq(Parsed("3/7 Plainstrider Meat"), "Plainstrider Meat|3|7", "the count first")
Eq(Parsed("Plainstrider Meat"), "Plainstrider Meat|nil|nil", "no count")

--------------------------------------------------------------------------
Section("a hunt: the kills a quest's drops took")

local MEAT_QUEST = { questID = 781, title = "Break Sharptusk!", objectives = {
    { text = "Plainstrider Meat: 0/2", type = "item", numFulfilled = 0, numRequired = 2, finished = false },
    { text = "Kolkar Chief slain: 0/1", type = "monster", numFulfilled = 0, numRequired = 1, finished = false },
} }
local HALF_DONE = { questID = 782, title = "Half Done", objectives = {
    { text = "Wolf Pelt: 1/5", type = "item", numFulfilled = 1, numRequired = 5, finished = false },
} }
mock.quests = { MEAT_QUEST, HALF_DONE }
mock.fire("QUEST_ACCEPTED", 781)
mock.RunTimers()
local hunt = ns.Hunts.Hunting(j, 781, 1)
Check(hunt, "the item objective is not being counted")
Eq(hunt.item, "Plainstrider Meat", "the item")
Eq(hunt.need, 2, "how many")
Eq(hunt.title, "Break Sharptusk!", "the quest")
Eq(ns.Hunts.Hunting(j, 781, 2), nil, "a kill objective is counted")
Eq(ns.Hunts.Hunting(j, 782, 1), nil, "a want already under way is counted from the middle")

-- Kills: the user's and their group's, every kind.
mock.groupSize = 2
mock.SetUnit("party1", STRANGER)
mock.fire("GROUP_ROSTER_UPDATE")
mock.SetUnit("target", Mob(STRIDER1, "Plainstrider"))
for _ = 1, 9 do mock.fire("PARTY_KILL", SELF.guid, STRIDER1) end
for _ = 1, 3 do mock.fire("PARTY_KILL", STRANGER.guid, STRIDER2) end
mock.fire("PARTY_KILL", SELF.guid, WOLF)
mock.fire("PARTY_KILL", "Player-4615-0BBBBBBB", STRIDER3)
Eq(hunt.kills[2955], 12, "the kills of the kind")
Eq(hunt.kills[2958], 1, "another kind's")
Eq(hunt.names[2955], "Plainstrider", "the kind's name off the target")

-- The loot window: the meat came off a Plainstrider (the probe's own loot).
mock.loot = { { link = MEAT, sources = { STRIDER1, 1 } }, { link = SHELLS, sources = { STRIDER1, 1 } } }
mock.fire("LOOT_OPENED")
Eq(hunt.from[2955], true, "the meat's source")
Eq(hunt.from[2958], nil, "a kind that dropped nothing")
Looted(MEAT)
Eq(hunt.looted, 1, "the meat looted")
Looted(SHELLS)
Eq(hunt.looted, 1, "another item counted as the meat")

MEAT_QUEST.objectives[1].numFulfilled = 1
MEAT_QUEST.objectives[1].text = "Plainstrider Meat: 1/2"
mock.fire("QUEST_LOG_UPDATE")
mock.RunTimers()
Check(ns.Hunts.Hunting(j, 781, 1), "a hunt ended with one of two")

mock.fire("PARTY_KILL", SELF.guid, STRIDER1)
Looted(MEAT)
MEAT_QUEST.objectives[1].numFulfilled = 2
MEAT_QUEST.objectives[1].finished = true
mock.fire("QUEST_LOG_UPDATE")
mock.RunTimers()
Eq(ns.Hunts.Hunting(j, 781, 1), nil, "the hunt did not end with both")
local done = ns.Hunts.List(j)[1]
Check(done, "the hunt kept nothing")
Eq(done.kills, 13, "kills of the kind that dropped it, the group's too")
Eq(done.need, 2, "how many it wanted")
Eq(done.npcID, 2955, "the kind")
Eq(done.name, "Plainstrider", "its name")
Eq(done.item, "Plainstrider Meat", "the item")
Eq(done.itemID, 4739, "the item's id, off its loot link, for its icon")
Eq(done.title, "Break Sharptusk!", "the quest")
Eq(done.mapID, mock.mapID, "where the last came")
Eq(ns.Hunts.BadLuck(j, done), true, "13 kills for 2 was not bad luck")

-- A quest abandoned gives its hunt up, once its turn-in had the chance.
local PELTS = { questID = 790, title = "Pelts", objectives = {
    { text = "Wolf Pelt: 0/4", type = "item", numFulfilled = 0, numRequired = 4, finished = false } } }
mock.quests = { PELTS }
mock.fire("QUEST_LOG_UPDATE")
mock.RunTimers()
Check(ns.Hunts.Hunting(j, 790, 1), "setup: pelts not counted")
mock.quests = {}
mock.fire("QUEST_REMOVED", 790)
Check(ns.Hunts.Hunting(j, 790, 1), "given up before the turn-in could come")
mock.RunTimers()
Eq(ns.Hunts.Hunting(j, 790, 1), nil, "an abandoned quest still counted")
Eq(#ns.Hunts.List(j), 1, "an abandoned quest kept a hunt")

-- Handed in before the log said it was met: the turn-in ends it.
mock.quests = { PELTS }
mock.fire("QUEST_LOG_UPDATE")
mock.RunTimers()
mock.loot = { { link = "|Hitem:7073|h[Wolf Pelt]|h", sources = { WOLF, 1 } } }
mock.fire("PARTY_KILL", SELF.guid, WOLF)
mock.fire("LOOT_OPENED")
Looted("|Hitem:7073|h[Wolf Pelt]|h", 4)
mock.quests = {}
mock.fire("QUEST_TURNED_IN", 790)
mock.fire("QUEST_REMOVED", 790)
mock.RunTimers()
Eq(#ns.Hunts.List(j), 2, "the turn-in did not end the hunt")
Eq(ns.Hunts.List(j)[2].kills, 1, "the pelts' kills")
Eq(ns.Hunts.BadLuck(j, ns.Hunts.List(j)[2]), false, "one kill for four was bad luck")

-- Items that never came off a creature keep nothing.
mock.quests = { PELTS }
mock.fire("QUEST_LOG_UPDATE")
mock.RunTimers()
mock.fire("PARTY_KILL", SELF.guid, WOLF)
mock.fire("QUEST_TURNED_IN", 790)
Eq(#ns.Hunts.List(j), 2, "a hunt with no source kept")

-- A crafted item whose name holds its raw material's: the hides looted
-- off the beasts are not the cured hides, so the beasts are no source,
-- and the crafting that met the want keeps nothing (6 Nov, in the client:
-- 43 Plainstriders and Zhevra for 2 Cured Light Hides).
local CURED = { questID = 791, title = "Beasts of Thunder Ridge", objectives = {
    { text = "Cured Light Hides: 0/2", type = "item", numFulfilled = 0, numRequired = 2, finished = false } } }
mock.quests = { CURED }
mock.fire("QUEST_LOG_UPDATE")
mock.RunTimers()
local cured = ns.Hunts.Hunting(j, 791, 1)
Check(cured, "setup: the cured hides not counted")
mock.loot = { { link = "|Hitem:783|h[Light Hide]|h", sources = { STRIDER1, 1 } } }
mock.fire("PARTY_KILL", SELF.guid, STRIDER1)
mock.fire("LOOT_OPENED")
Eq(cured.from[2955], nil, "a raw material's name inside the objective's made its creature a source")
mock.loot = { { link = "|Hitem:4231|h[Cured Light Hide]|h", sources = { WOLF, 1 } } }
mock.fire("PARTY_KILL", SELF.guid, WOLF)
mock.fire("LOOT_OPENED")
Eq(cured.from[2958], true, "the objective's plural did not match the item's name")
Eq(cured.itemID, nil, "a plural match took the item's id")
cured.from[2958] = nil
CURED.objectives[1].numFulfilled, CURED.objectives[1].finished = 2, true
mock.fire("QUEST_LOG_UPDATE")
mock.RunTimers()
mock.RunTimers() -- (crafted, never looted: it waits for a loot line first)
Eq(ns.Hunts.Hunting(j, 791, 1), nil, "the met want did not end the hunt")
Eq(#ns.Hunts.List(j), 2, "a crafted want kept a hunt")
mock.quests = {}
mock.fire("QUEST_REMOVED", 791)
mock.RunTimers()

-- Met with items that were not looted (20 Nov, in the client: 2 Turtle
-- Meat off 2 Snapjaws, the other 8 bought at the auction house and
-- mailed): no hunt, so no lucky card for 2 kills.
local TURTLE = "|cffffffff|Hitem:3712::::::::31:::::|h[Turtle Meat]|h|r"
local SNAPJAW = "Creature-0-4615-1-832-2408-00004B6C01"
local BISQUE = { questID = 7321, title = "Soothing Turtle Bisque", objectives = {
    { text = "Turtle Meat: 0/10", type = "item", numFulfilled = 0, numRequired = 10, finished = false } } }
mock.quests = { BISQUE }
mock.fire("QUEST_LOG_UPDATE")
mock.RunTimers()
local turtle = ns.Hunts.Hunting(j, 7321, 1)
Check(turtle, "setup: the turtle meat not counted")
Eq(turtle.looted, 0, "a new hunt's loot not counted from none")
mock.loot = { { link = TURTLE, sources = { SNAPJAW, 1 } } }
for _ = 1, 2 do
    mock.fire("PARTY_KILL", SELF.guid, SNAPJAW)
    mock.fire("LOOT_OPENED")
    Looted(TURTLE)
end
BISQUE.objectives[1].numFulfilled, BISQUE.objectives[1].text = 2, "Turtle Meat: 2/10"
mock.fire("QUEST_LOG_UPDATE")
mock.RunTimers()
-- The mail: no loot line, the log jumps to all ten.
BISQUE.objectives[1].numFulfilled, BISQUE.objectives[1].finished = 10, true
mock.fire("QUEST_LOG_UPDATE")
mock.RunTimers()
Check(ns.Hunts.Hunting(j, 7321, 1), "a want met short did not wait for a late loot line")
mock.RunTimers()
Eq(ns.Hunts.Hunting(j, 7321, 1), nil, "a want met by mail still counted")
Eq(#ns.Hunts.List(j), 2, "a hunt met by mail kept")

-- A loot line that comes just after the log is met still counts.
BISQUE.objectives[1].numFulfilled, BISQUE.objectives[1].finished = 0, false
mock.fire("QUEST_LOG_UPDATE")
mock.RunTimers()
turtle = ns.Hunts.Hunting(j, 7321, 1)
for _ = 1, 3 do mock.fire("PARTY_KILL", SELF.guid, SNAPJAW) end
mock.fire("LOOT_OPENED")
Looted(TURTLE, 9)
BISQUE.objectives[1].numFulfilled, BISQUE.objectives[1].finished = 10, true
mock.fire("QUEST_LOG_UPDATE")
mock.RunTimers()
Check(ns.Hunts.Hunting(j, 7321, 1), "a want met one short ended before its last loot line")
Looted(TURTLE)
mock.RunTimers()
Eq(ns.Hunts.Hunting(j, 7321, 1), nil, "the want met did not end the hunt")
Eq(#ns.Hunts.List(j), 3, "a hunt with its last loot line late kept nothing")
Eq(ns.Hunts.List(j)[3].kills, 3, "its kills")

-- A hunt begun before loot was counted is judged as before.
mock.quests = {}
mock.fire("QUEST_REMOVED", 7321)
mock.RunTimers()
j.hunting["7321:1"] = { questID = 7321, index = 1, item = "Turtle Meat", need = 10, since = mock.now,
    kills = { [2408] = 2 }, from = { [2408] = true }, names = {} }
mock.fire("QUEST_TURNED_IN", 7321)
Eq(#ns.Hunts.List(j), 4, "an old hunt with no loot count dropped")
table.remove(j.hunts)
table.remove(j.hunts)

-- By id where both are known: a hunt that knows its item (QuestieDB) takes
-- no other item by name, and takes its own under any name.
do
    local hunt = ns.Hunts.Begin(j, { questID = 792, index = 1, title = "Ids", item = "Cured Light Hides",
        need = 2, t = mock.now, itemID = 4231 })
    Eq(ns.Hunts.Same(hunt, "Cured Light Hide", 783), false, "another id matched by name")
    Eq(ns.Hunts.Same(hunt, "Cured Leather", 4231), true, "the hunt's id did not match under another name")
    Eq(ns.Hunts.Same(hunt, "Cured Light Hide", nil), true, "a link with no id did not match by name")
    Eq(ns.Hunts.Same(hunt, "Hides", nil), false, "a fragment at the end matched")
    Eq(ns.Hunts.Same(hunt, "Cured Light Hides", nil), true, "the same name did not match")
    ns.Hunts.Gone(j, 792)
end

-- A hunt open too long is given up at login.
mock.quests = { PELTS }
mock.fire("QUEST_LOG_UPDATE")
mock.RunTimers()
ns.Hunts.Hunting(j, 790, 1).since = mock.now - ns.Hunts.T.huntAge - 1
J.Prune(mock.now)
Eq(ns.Hunts.Hunting(j, 790, 1), nil, "a month-old hunt kept")

-- A creature's name from the hunts, where none was read lately (j.names)
-- and no QuestieDB says it: their list is registered `readNames` with a
-- reading of its own (Features/Hunts/Kind.lua), as CreatureNames.Of reads
-- them before they moved: the finished hunts oldest first (a list's
-- default is newest first), then the hunts under way.
do
    local names, hunts, hunting = j.names, j.hunts, j.hunting
    j.names = nil
    j.hunts = { { t = 1, npcID = 4901, name = "Plainstrider" }, { t = 2, npcID = 4901, name = "Elder Plainstrider" } }
    j.hunting = { ["1:1"] = { names = { [4902] = "Kolkar Marauder" } } }
    Eq(ns.CreatureNames.Of(j, 4901), "Plainstrider", "two hunts of one creature not read oldest first")
    Eq(ns.CreatureNames.Of(j, 4902), "Kolkar Marauder", "a hunt under way did not name its creature")
    Eq(ns.CreatureNames.Of(j, 4903), nil, "a creature no hunt kept named")
    j.names, j.hunts, j.hunting = names, hunts, hunting
end

--------------------------------------------------------------------------
Section("bad luck, against the character's usual")

local function Hunt(kills, need)
    return { kills = kills, need = need }
end
local k = { hunts = {} }
Eq(ns.Hunts.BadLuck(k, Hunt(9, 2)), false, "fewer than eight extra kills")
Eq(ns.Hunts.BadLuck(k, Hunt(10, 2)), true, "eight extra, five an item")
Eq(ns.Hunts.BadLuck(k, Hunt(20, 8)), false, "two and a half an item")
Eq(ns.Hunts.BadLuck(k, Hunt(24, 8)), true, "three an item")
-- A character whose drops always take long: twice its usual, or no luck.
for _ = 1, 5 do k.hunts[#k.hunts + 1] = Hunt(16, 4) end
Eq(ns.Hunts.UsualLuck(k), 4, "the usual")
Eq(ns.Hunts.BadLuck(k, Hunt(28, 4)), false, "under twice the usual")
Eq(ns.Hunts.BadLuck(k, Hunt(32, 4)), true, "twice the usual")

--------------------------------------------------------------------------
Section("on the plates")

local e = R.Gather(j, 0, mock.now + 1, ctx)
Eq(#e.closeCalls, 2, "the recap retained the combat observation and the player's close call")
Eq(#e.hunts, 1, "only the bad luck goes in")
local kinds = {}
for _, m in ipairs(R.Moments(j, e, ctx)) do kinds[m.kind] = (kinds[m.kind] or 0) + 1 end
Eq(kinds.close, 1, "the confirmed fight has a close-call mark")
Eq(kinds.fightcontext, 1, "the unconfirmed fight has a combat mark")
for _, m in ipairs(R.Moments(j, e, ctx, true)) do
    Check(m.kind ~= "fightcontext", "routine combat gets its own plate")
end
Eq(kinds.luck, 1, "bad-luck moments")
Eq(R.Rank({ kind = "close" }), R.RANK.death, "a close call ranks with a death")
Eq(R.Rank({ kind = "luck" }), R.RANK.death, "bad luck ranks with a death")

Section("the older meter records remain available and authored changes survive")

local finish = mock.now + 100
local coords = { mapID = endMap, x = endX, y = endY }
local function Old(t, took, pct, edits)
    return { t = t, seconds = 10, mapID = coords.mapID, x = coords.x, y = coords.y, took = took, pct = pct, custom = edits }
end
local invalid = Old(finish, 138, 1)
local plausible = Old(finish + 1, 95, 5)
plausible.name, plausible.foes, plausible.npcID = "Selected Strider", 3, 2955
local corrected = Old(finish + 2, 132, 1, { name = "Fen Stalker", pct = 3, description = "Ran for the road." })
local renamed = Old(finish + 3, 132, 1, { name = "Fen Runner" })
local hidden = Old(finish + 4, 132, 1, { hidden = true })
local gather = { closeCall = true, fightAt = plausible.t,
    encounter = { t = invalid.t, started = invalid.t - 10, closeCall = true, retreat = true },
    recovery = { t = plausible.t, started = plausible.t - 10, closeCall = true, returned = true } }
local oldRoute = { closeCalls = { invalid, plausible, corrected, renamed, hidden }, gathering = { gather } }
local old = { schema = 5, journey = { [ns.ownGUID] = oldRoute } }
ns._test.Migrate(old, 7, ns._test.DiarySteps)
Eq(#oldRoute.closeCalls, 5, "migration erased a recorded fight")
Eq(invalid.pct, nil, "migration kept a false percentage")
Eq(invalid.took, 138, "migration changed the saved meter result")
Eq(plausible.estimatedPct, 5, "the old estimate was lost from the record")
Check(not (gather.closeCall or gather.encounter.closeCall or gather.recovery.closeCall),
    "a legacy meter-based outcome escaped migration")
Check(gather.encounter.retreat and gather.recovery.returned, "migration discarded verified outcomes")
j.closeCalls, j.gathering = oldRoute.closeCalls, {}
local savedEntry = R.Gather(j, finish, finish + 10, ctx)
Eq(#savedEntry.closeCalls, 4, "the visible fights were deleted or the hidden fight was restored")
Check(Close.ContextOnly(savedEntry.closeCalls[1]) and Close.ContextOnly(savedEntry.closeCalls[2]),
    "an older meter result still earns a story")
Eq(savedEntry.closeCalls[3].pct, 3, "the authored percentage was not preserved")
Eq(savedEntry.closeCalls[3].description, "Ran for the road.", "the author's note was not preserved")
Eq(savedEntry.closeCalls[4].pct, nil, "editing a name inherited the original false percentage")
Eq(savedEntry.hidden[1].rec, hidden, "the user's hidden fight lost its restore action")
local visited = 0
R.VisitCards(j, function(_, spec) if spec.kind == "close" then visited = visited + 1 end end)
Eq(visited, 2, "search and dates promoted meter-only fights")


local closeSpec = ns.Custom.Spec("close")
local values = ns.Custom.Values(plausible)
closeSpec.values(values, plausible)
Check(not (values.pct or values.name or values.foes or values.npcID), "confirming promoted legacy meter details")
Check(ns.Custom.Edit("close", plausible, { description = "The ravine was close." }, true),
    "a meter-only fight could not be deliberately kept")
local kept = ns.Custom.Read(plausible)
Check(kept.confirmed and not (kept.pct or kept.name or kept.foes or kept.npcID),
    "saving without health or a creature promoted the old estimates")

Section("a quest hunt spanning a dungeon counts each readable corpse once")
do
    local H = ns.Hunts
    local Q = { questID = 985, title = "Bramble Caverns", objectives = {
        { text = "Silver Pendants: 0/3", type = "item", numFulfilled = 0, numRequired = 3 } } }
    local outdoor = "Creature-0-4615-1-832-815-0000000001"
    local mine = "Creature-0-4615-701-832-815-0000000002"
    local partner = "Creature-0-4615-701-832-815-0000000003"
    local noPendant = "Creature-0-4615-701-832-815-0000000004"
    local other = "Creature-0-4615-701-832-667-0000000005"
    local coins = "Creature-0-4615-701-832-815-0000000006"
    local pendant = "|Hitem:10021|h[Silver Pendant]|h"
    mock.now = finish + 100
    mock.quests = { Q }
    H.Scan()
    mock.fire("PARTY_KILL", SELF.guid, outdoor)
    local active = H.Hunting(j, Q.questID, 1)
    Check(active and not active.partial, "the outdoor part began with ordinary coverage")

    mock.inInstance, mock.instanceName, mock.instanceID = true, "Bramble Caverns", 701
    mock.fire("PLAYER_REGEN_DISABLED")
    mock.fire("PARTY_KILL", SELF.guid, mine)
    mock.fire("PARTY_KILL", mock.secret(STRANGER.guid), mock.secret(partner))
    mock.fire("PARTY_KILL", mock.secret(SELF.guid), mock.secret(noPendant))
    mock.loot = {
        { link = pendant, sources = { mine, 1, partner, 1, mock.secret(other), 1 } },
        { link = SHELLS, sources = { partner, 1, noPendant, 1, other, 1 } },
        { sources = { coins, 12 } },
    }
    mock.fire("LOOT_OPENED")
    mock.fire("LOOT_OPENED")
    mock.fire("PARTY_KILL", SELF.guid, partner)
    Eq(active.kills[815], 5, "readable loot added three eligible corpses, including one with only coins")
    Eq(active.kills[667], 1, "a source is counted as a corpse before the item's droppers are known")
    Looted(pendant, 3)
    mock.inInstance, mock.instanceName, mock.instanceID = false, nil, nil
    mock.fire("PARTY_KILL", SELF.guid, coins)
    Q.objectives[1].numFulfilled, Q.objectives[1].finished = 3, true
    H.Scan()

    local completed = H.List(j)[#H.List(j)]
    Eq(completed.questID, Q.questID, "the visit still contributed when the quest updated back outside")
    Eq(completed.kills, 5, "other creatures and a kill notice arriving outside did not inflate the count")
    Check(completed.partial and not completed.dungeonSources, "unfinished evidence does not store corpse IDs after completion")
    Eq(completed.expected, nil, "incomplete coverage cannot support a drop-rate comparison")
    Check(not H.GoodLuck(completed) and not H.BadLuck(j, completed), "a lower bound earned a luck card")
    local chapter = R.Gather(j, mock.now, mock.now + 1, ctx)
    Eq(chapter.partialHunts[1], completed, "the finished hunt is available to the reading view")

    mock.now = mock.now + 60
    Q.objectives[1].numFulfilled, Q.objectives[1].finished = 0, false
    H.Scan()
    mock.inInstance = true
    mock.loot = { { link = pendant, sources = { mock.secret(mine), 3 } } }
    mock.fire("LOOT_OPENED")
    Looted(pendant, 3)
    Q.objectives[1].numFulfilled, Q.objectives[1].finished = 3, true
    H.Scan()
    local unknown = H.List(j)[#H.List(j)]
    Check(unknown.partial and unknown.kills == 0 and not unknown.npcID, "looted items survive when no creature identity could be read")
    mock.inInstance, mock.loot, mock.quests = false, {}, {}
end

Section("old records ending during an observed dungeon no longer claim unusual luck")
do
    local at = mock.now + 30
    local legacy = { t = at, kills = 2, need = 3, item = "Silver Pendants", expected = 20 }
    local oldJourney = { hunts = { legacy }, segments = { { kind = "dungeon", from = at - 10, to = at + 10,
        instanceID = 701, name = "Bramble Caverns" } } }
    local entry = R.Gather(oldJourney, at, at + 1, ctx)
    Eq(entry.partialHunts[1], legacy, "the old entry keeps its observed count")
    Eq(#entry.fortunes, 0, "the old dungeon record did not keep its spurious luck")
    Eq(legacy.expected, 20, "the diary does not rewrite the historical record")

    oldJourney.hunting = { ["985:1"] = { questID = 985, index = 1, since = at - 20, kills = { [815] = 2 },
        from = { [815] = true }, names = {}, need = 3, looted = 3, item = "Silver Pendants" } }
    local resumed = ns.Hunts.Done(oldJourney, 985, 1, { t = at + 20 })
    Check(resumed.partial and resumed.kills == 2, "an old active hunt resumed outside retains the earlier dungeon gap")
end
