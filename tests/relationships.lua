local T = ...
local mock, F = T.mock, T.F
local Check, Eq = T.Check, T.Eq
local ns = T.Boot()
local companion, remote = F.STRANGER, F.PUG
local guid = companion.guid
local t = 1792000000
mock.now = t
ns._test.SettleGroup()

local function Tooltip(person)
    return table.concat(mock.UnitTooltip(person or guid), "\n")
end

local function Has(value, expected, why)
    Check(value:find(expected, 1, true), why .. ": " .. value)
end

local function Party(near)
    remote.visible = false
    mock.groupSize = near and 3 or 0
    mock.SetUnit("party1", near and companion or nil)
    mock.SetUnit("party2", near and remote or nil)
    mock.fire("GROUP_ROSTER_UPDATE")
end

T.Section("the tooltip learns from questing without inking anyone in")
Party(true)
local lookupTitle = C_QuestLog.GetTitleForQuestID
C_QuestLog.GetTitleForQuestID = function(id)
    return id == 123456 and "A Letter from the Mill" or "A Bundle of Reed"
end
mock.fire("QUEST_TURNED_IN", 123456, 10, 0)
Has(Tooltip(), "I handed in “A Letter from the Mill” while we were grouped.", "one turn-in is a specific memory")
Eq(Tooltip(remote.guid), "We grouped up.", "a faraway party member did not share the quest turn-in")
mock.now = t + 45 * 60
mock.fire("QUEST_TURNED_IN", 123456, 10, 0)
Check(not Tooltip():find("Questing buddy", 1, true), "repeating one quest does not establish a pattern")
Party(false)
mock.now = t + 2 * 60 * 60
Party(true)
mock.fire("QUEST_TURNED_IN", 123457, 10, 0)
local questing = Tooltip()
Has(questing, "Questing buddy", "distinct quests over time establish a questing relationship")
Eq(questing, "Questing buddy\nI handed in “A Bundle of Reed” while we were grouped.",
    "an established role leaves room for one named quest instead of an aggregate")
Check(not ns.Diary.IsDiary(guid), "a relationship does not add an entry")

T.Section("dungeon history distinguishes grouping and confirmed encounters")
local function RosterVisit(owner, kind, at)
    return ns.Instances.New({ me = owner, instanceType = kind, instanceID = 34, name = "The Stockade",
        startedAt = at - 10, endedAt = at, members = { { guid = guid } } })
end

RosterVisit(F.GARRICK.guid, "party", t - 300)
local unrelatedRaid = RosterVisit(ns.ownGUID, "raid", t - 200)
local roster = RosterVisit(ns.ownGUID, "party", t - 100)
Check(not Tooltip():find("2 of my dungeon visits", 1, true), "own raids and another owner's runs do not count as dungeons")
ns.Instances.Remove(unrelatedRaid.id)
RosterVisit(ns.ownGUID, "party", t - 50)
Eq(Tooltip(), questing, "roster entries leave the more specific quest memory in place")
Check(not Tooltip():find("dungeon companion", 1, true), "rosters alone do not earn the label")
ns.Instances.Remove(roster.id)

local function Dungeon(at)
    mock.now = at
    mock.inInstance = true
    mock.fire("ZONE_CHANGED_NEW_AREA")
    mock.fire("ENCOUNTER_START", 104, "A Test Overseer")
    mock.now = at + 180
    remote.visible = true
    mock.fire("ENCOUNTER_END", 104, "A Test Overseer", 1, 5, 1)
    remote.visible = false
    mock.inInstance = false
    mock.fire("ZONE_CHANGED_NEW_AREA")
    return ns.Instances.Close(mock.now)
end

Dungeon(t + 3 * 60 * 60)
Check(not Tooltip():lower():find("dungeon companion", 1, true), "one observed dungeon is a memory, not a pattern")
Has(Tooltip(), "We were together for a boss fight in The Deadmines.", "a confirmed visit supplies a specific memory")
local last = Dungeon(t + 4 * 60 * 60)
local both = Tooltip()
Has(both, "Questing buddy and dungeon companion", "the same person can have more than one role")
Eq(both, "Questing buddy and dungeon companion\nWe were together for a boss fight in The Deadmines.",
    "two roles share one remembered boss fight")
Check(not Tooltip(remote.guid):lower():find("dungeon companion", 1, true), "a remote roster member earns no shared encounter credit")

ns.Diary.Add(guid, { quiet = true, tags = { "friend" }, note = "Saved me a seat" })
local native = { AddLine = GameTooltip.AddLine }
ns.UI.OnUnitTooltip(native, { guid = guid })
Has(native.lines[1][1], "Questing buddy and dungeon companion", "the diary heading can carry the inferred roles")
Eq(native.lines[1][5], true, "the native tooltip may wrap the longer heading")
Eq(native.lines[3][5], true, "the remembered sentence can wrap in the unit tooltip")
ns.Diary.SetRelationship(guid, "Old friend")
local pinned = mock.UnitTooltip(guid)
Has(pinned[1], "Old friend", "the player's relationship stays in the heading")
Eq(pinned[2], "Saved me a seat", "the player's own note stays ahead of the generated evidence")
Eq(#pinned, 3, "the manual heading and note have just one memory below them")
Eq(pinned[3], "We were together for a boss fight in The Deadmines.", "manual wording still has evidence below it")
ns.Instances.Remove(last.id)
ns.Diary.SetRelationship(guid, nil)
Check(not Tooltip():find("dungeon companion", 1, true), "forgetting a run updates the inferred relationship")
ns.SetSetting("tooltips", false)
Eq(#mock.UnitTooltip(guid), 0, "the tooltip setting also hides generated relationship notes")

T.Section("frequent grouping is remembered even without quest or dungeon proof")
ns.SetSetting("tooltips", true)
local party = F.GARRICK.guid
for _, day in ipairs({ 1, 1, 2, 3 }) do
    ns.Interactions.Add(party, "group_join", { time = t - day * T.DAY, session = false })
end
local regular = Tooltip(party)
Has(regular, "Regular party companion", "repeated grouping earns a neutral label")
Eq(regular, "Regular party companion\nWe grouped up.", "a bare group join is the only supported memory")

T.Section("another outing can strengthen earlier quest evidence")
Party(false)
mock.groupSize = 2
mock.SetUnit("party1", F.GARRICK)
mock.fire("GROUP_ROSTER_UPDATE")
mock.now = t + 6 * 60 * 60
mock.fire("QUEST_TURNED_IN", 123456, 10, 0)
mock.fire("QUEST_TURNED_IN", 123457, 10, 0)
Check(not Tooltip(party):find("Questing buddy", 1, true), "a batch of turn-ins does not establish a pattern")
mock.now = t + 8 * 60 * 60
mock.fire("QUEST_TURNED_IN", 123456, 10, 0)
Has(Tooltip(party), "Questing buddy", "later evidence can establish a pattern without inventing a third quest")
Has(Tooltip(party), "I handed in “A Letter from the Mill” while we were grouped.", "the latest recorded hand-in is remembered")
C_QuestLog.GetTitleForQuestID = lookupTitle

T.Section("an older diary can establish a relationship from its own records")
local legacy = "Player-1-0000A408"
ns.Characters.Observe(legacy, { first = "Merrin" })
ns.Diary.Add(legacy, { quiet = true })
local function OlderOuting(id, at, role)
    local session = ns.Sessions.New({ source = "group", startedAt = at, endedAt = at + 600,
        participants = { [legacy] = { since = at, last = at + 600, seconds = 600,
            quests = { id }, zones = { "The Barrens" } } },
        questTurnIns = { { t = at + 500, questID = id, title = "A Message for the Crossroads",
            participants = { [legacy] = role } } },
    })
    ns.Interactions.Add(legacy, "group_join", { time = at, session = session.id })
end
OlderOuting(123458, t - 2 * T.DAY, "nearby")
OlderOuting(123459, t - T.DAY, "grouped")
Check(not Tooltip(legacy):find("Questing buddy", 1, true), "a grouped-only milestone establishes no nearby proof")
OlderOuting(123460, t - 3 * T.DAY, "nearby")
Has(Tooltip(legacy), "Questing buddy", "older group and nearby records can support the label together")
Has(Tooltip(legacy), "I handed in “A Message for the Crossroads” while we were grouped.", "the older nearby milestones support a memory")

T.Section("mixed histories keep distinct activities and both sides of a rivalry")
local mixed = "Player-1-0000A409"
ns.Characters.Observe(mixed, { first = "Linden" })
local function Match(at, side, owner, name)
    return ns.Matches.New({ me = owner, mapName = name or "Warsong Gulch", faction = 0, startedAt = at - 600, endedAt = at,
        players = { ns.Matches.Pack({ guid = mixed, side = side }), ns.Matches.Pack({ guid = mixed, side = side }) } })
end
Match(t - 800, 0)
Match(t - 700, 0)
local enemy = Match(t - 600, 1, nil, "Arathi Basin")
Match(t - 500, 1, F.GARRICK.guid)
Match(t - 400, nil)
local conflict = Match(t - 300, 0)
conflict.players[#conflict.players + 1] = ns.Matches.Pack({ guid = mixed, side = 1 })
ns.Interactions.Add(mixed, "trade", { time = t - 500, where = { zone = "Mulgore" } })
local crossed = Tooltip(mixed)
Has(crossed, "Battleground teammate", "repeated same-side matches support a role")
Eq(crossed, "Battleground teammate\nWe were on opposing sides in Arathi Basin.",
    "the latest valid match keeps its own map and side")
ns.Matches.Remove(enemy.id)
Has(Tooltip(mixed), "We were on the same side in Warsong Gulch.", "the earlier recorded match replaces the removed one")

local function Raid(at, present)
    ns.Instances.New({ instanceType = "raid", instanceID = 409, name = "Molten Core",
        startedAt = at - 600, endedAt = at,
        members = { { guid = mixed, joined = at - 600, sharedEncounterAt = present and at - 10 or nil } },
        pulls = { { name = "A Test Guardian", start = at - 75, stop = at - 10, killed = true } },
    })
end
Raid(t - 1100, false)
Raid(t - 1000, true)
Check(not Tooltip(mixed):find("Raid companion", 1, true), "roster-only raids do not establish shared boss encounters")
Raid(t - 900, true)
local raiding = Tooltip(mixed)
Has(raiding, "Raid companion and battleground teammate", "unrelated roles can be composed without a fixed pair")
Eq(#mock.UnitTooltip(mixed), 2, "raid and battleground records supply one recent memory")

T.Section("independent stories are selected across features")
local social = "Player-1-0000A410"
ns.Characters.Observe(social, { first = "Ash" })
ns.Interactions.Add(social, "shared_travel", { time = t - 305, context = { kind = "boat" } })
ns.Interactions.Add(social, "shared_drink", { time = t - 300, where = { zone = "Mulgore" } })
ns.Interactions.Add(social, "resurrection", { time = t - 250, context = { recovered = true, recoveredAt = t - 240 } })
local memories = Tooltip(social)
Has(memories, "Ash brought me back to life.", "resurrection credit follows the confirmed outcome")
ns.Interactions.Add(social, "resurrection", { time = t - 220, context = { given = true } })
ns.Interactions.Add(social, "resurrection", { time = t - 200, context = {} })
local bothDirections = Tooltip(social)
Eq(bothDirections, "I cast a resurrection spell for Ash.", "a recorded cast does not claim a recovery on Ash's behalf")

T.Section("different kinds of repeated activity combine from their own records")
local traveller = "Player-1-0000A411"
ns.Characters.Observe(traveller, { first = "Kestrel" })
for i, mode in ipairs({ "boat", "flight" }) do
    local at = t - i * T.DAY
    ns.Interactions.Add(traveller, "shared_travel", { time = at, context = { kind = mode, source = i } })
    ns.Interactions.Add(traveller, "duel_series", { time = at, context = { won = 3 } })
    ns.Interactions.Add(traveller, "trade", { time = at, context = { tradeId = i } })
end
ns.Interactions.Add(traveller, "shared_travel", { time = t - 150, context = { kind = "boat", source = 1 } })
local recurring = Tooltip(traveller)
Has(recurring, "Travel companion, duelling partner and trading partner", "three independently supported roles can appear together")
Eq(#mock.UnitTooltip(traveller), 2, "three roles still have just one remembered moment")

T.Section("the person's Details retain the exact totals below the relationship summary")
for i, id in ipairs({ 123456, 123457, 123456 }) do
    ns.Interactions.Add(traveller, "group_quest", { time = t - i * T.DAY,
        context = { questID = id, title = "A Letter from the Mill" } })
end
ns.Diary.Add(traveller, { quiet = true })
ns.UI.ShowJournal(traveller, "people")
local journal = ns.UI.Journal
local list = journal.journal.profile.timeline
local function StatsToggle()
    for i, line in ipairs(list.data) do
        if line.actionKey == "relationship-details" then return line, i end
    end
end
local function DetailWords()
    local lines = {}
    for _, line in ipairs(list.data) do lines[#lines + 1] = line.text or "" end
    return table.concat(lines, "\n")
end
local details, index = StatsToggle()
Check(details and details.text == "Show details", "the person's exact totals can be opened")
Check(not DetailWords():find("We traded 2 times.", 1, true), "the totals are folded initially")
list:Reveal(index)
local row = list:RowOf(index)
row:GetScript("OnMouseUp")(row, "LeftButton")
local exact = DetailWords()
Has(exact, "I handed in 2 different quests while we were grouped.", "Details count distinct quests despite a repeat hand-in")
Has(exact, "We shared part of 2 journeys.", "copied travel evidence only counts once in Details")
Has(exact, "We duelled on 2 separate occasions.", "each recorded series counts as one occasion")
Has(exact, "We traded 2 times.", "the exact trade count is in Details")
for i, line in ipairs(list.data) do
    if line.text == "We traded 2 times." then
        list:Reveal(i)
        Eq(list:RowOf(i).text:GetText(), line.text, "the expanded trade count is drawn on the person page")
        break
    end
end
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
local focus = ns.UI.Pad.Scope("people").focus
local target
for _, item in ipairs(focus.groups.page.items) do
    if item.line and item.line.actionKey == "relationship-details" then target = item end
end
Check(target and focus:Focus(target.key, "page"), "Details can be focused by the controller")
focus:Current().press()
Eq(StatsToggle().text, "Show details", "the controller folds the Details")
Eq(focus:Current().key, target.key, "focus stays on the toggle after folding")

T.Section("route evidence supplies attributed shared quests")
local peer = "Player-1-0000A412"
ns.Characters.Observe(peer, { first = "Sorrel" })
local journey = ns.Journey.Begin(ns.ownGUID, t - 600, 12, 1412)
ns.ChapterEvidence.Append(journey, { kind = "partyQuestHandIn", me = ns.ownGUID, guid = peer, t = t - 500,
    title = "A Message for the Crossroads", nearby = true, joint = true }, {})
ns.ChapterEvidence.Append(journey, { kind = "partyQuestHandIn", me = ns.ownGUID, guid = peer, t = t - 300,
    title = "A Report from Far Away", nearby = false, joint = true }, {})
Has(Tooltip(peer), "We turned in “A Message for the Crossroads” together.", "the route's paired proof gives both characters credit")
Check(not Tooltip(peer):find("Far Away", 1, true), "a report without nearby proof cannot become a shared hand-in")

T.Section("shared milestones, a worn gift and a witness use their own evidence")
local milestone = "Player-1-0000A413"
ns.Characters.Observe(milestone, { first = "Birch" })
local at, where = t - 300, { zone = "Mulgore" }
local session = ns.Sessions.New({ source = "group", startedAt = at - 100, endedAt = at + 10,
    participants = { [milestone] = { since = at - 100, last = at + 10, seconds = 110, zones = { where.zone } } },
    levelUps = { { t = at, level = 33, zone = where.zone, participants = { [milestone] = "nearby" } } },
})
ns.Interactions.Add(milestone, "group_join", { time = at - 100, session = session.id })
ns.Interactions.Add(milestone, "level_up", { time = at, session = session.id, where = where,
    context = { from = 32, level = 33, partyLevel = true } })
ns.Interactions.Add(milestone, "gift_worn", { time = at + 20, context = { link = "|Hitem:999|h[Woven Sash]|h" } })
ns.Interactions.Add(milestone, "watched_death", { time = at + 30,
    context = { evidence = 1, method = "target_streak", action = "witness" } })
local mixedMilestones = Tooltip(milestone)
Eq(#mock.UnitTooltip(milestone), 1, "distinct forms of evidence give one moment")
Check(mixedMilestones ~= "", "one of the evidenced milestones is shown")
ns.Interactions.Add(peer, "watched_death", { time = at + 30, context = {} })
Check(not Tooltip(peer):find("I fell", 1, true), "an unverified witness does not supply a memory")

T.Section("reciprocal contact can supplement another activity")
local correspondent = "Player-1-0000A414"
ns.Characters.Observe(correspondent, { first = "Aster" })
ns.Interactions.Add(correspondent, "trade", { time = t - 1000, where = { zone = "Mulgore" } })
ns.Interactions.Add(correspondent, "whisper_in", { time = t - 999, excerpt = "A private greeting" })
Check(not Tooltip(correspondent):find("whispered", 1, true), "a one-way greeting stays a fallback")
ns.Interactions.Add(correspondent, "whisper_out", { time = t - 990 })
local correspondence = Tooltip(correspondent)
Eq(correspondence, "We traded in Mulgore.", "individual whispers stay a fallback behind a concrete trade")
Check(not correspondence:find("private", 1, true), "message contents stay out of the tooltip")
