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

local function PrintTooltip(label, reading)
    if os.getenv("AD_PERSON_TOOLTIP_SAMPLE") == "1" then print(label .. "\n" .. reading .. "\n") end
end

T.Section("the tooltip remembers the shared place behind a history of questing")
local tanarisFriend = "Player-1-0000A415"
ns.Characters.Observe(tanarisFriend, { first = "Tansy" })
for i, zone in ipairs({ "Tanaris", "Tanaris", "Un’Goro Crater" }) do
    ns.Interactions.Add(tanarisFriend, "group_quest", { time = t - (4 - i) * T.DAY,
        where = { zone = zone }, context = { questID = i, title = "A Bundle of Reed" } })
end
ns.Interactions.Add(tanarisFriend, "trade", { time = t - T.DAY,
    where = { zone = "Tanaris" }, context = { tradeId = 83 } })
local sand = Tooltip(tanarisFriend)
Has(sand, "I remember them from my quests in Tanaris. We traded there too.",
    "the repeated local quests and a separate trade share a place")
Check(not sand:find("A Bundle of Reed", 1, true), "a hand-in title never becomes tooltip prose")
Check(not sand:find("Un’Goro", 1, true), "a single more recent hand-in does not displace a shared setting")

T.Section("an established companion is remembered across outings")
local regularCompanion = "Player-1-0000A416"
ns.Characters.Observe(regularCompanion, { first = "Juniper" })
ns.Diary.Add(regularCompanion, { quiet = true, relationship = "Old friend", note = "Saved me a seat" })
for i, daysAgo in ipairs({ 25, 22, 18, 12, 9, 4, 1 }) do
    local at = t - daysAgo * T.DAY
    local zone = i <= 4 and "Tanaris" or "Feralas"
    ns.Interactions.Add(regularCompanion, "group_join", { time = at, where = { zone = zone }, session = false })
    ns.Interactions.Add(regularCompanion, "group_quest", { time = at + 100, where = { zone = zone },
        context = { questID = i, title = "A Bundle of Reed" } })
    ns.Interactions.Add(regularCompanion, "helped_you", { time = at + 200, where = { zone = zone },
        context = { evidence = 1, method = "party_kill", action = "kill" } })
    ns.Interactions.Add(regularCompanion, "campfire", { time = at + 300, where = { zone = zone },
        context = { nearby = true } })
end
for i, kind in ipairs({ "boat", "flight" }) do
    ns.Interactions.Add(regularCompanion, "shared_travel", { time = t - i, context = { kind = kind, source = i } })
end
local regularLines = mock.UnitTooltip(regularCompanion)
Eq(#regularLines, 4, "a long relationship has two short paragraphs below the player's note")
Has(regularLines[1], "Old friend", "the player's own relationship stays in the heading")
Eq(regularLines[2], "Saved me a seat", "the summary preserves the player's note")
Eq(regularLines[3], "We’ve kept grouping up over the weeks. I remember their company in Tanaris and Feralas.",
    "recurring company spans several places and weeks")
Eq(regularLines[4], "They’ve come to my aid in fights. I’ve rested by the fire with them nearby more than once.",
    "verified recurring help and campfire company outrank a recent ferry and flight")

T.Section("a busy spell and an old encounter do not establish regular company")
local recent = "Player-1-0000A417"
ns.Characters.Observe(recent, { first = "Cedar" })
for i, daysAgo in ipairs({ 40, 4, 3, 2, 1 }) do
    ns.Interactions.Add(recent, "group_join", { time = t - daysAgo * T.DAY, where = { zone = "Feralas" }, session = false })
    for j = 1, 4 do
        ns.Interactions.Add(recent, "trade", { time = t - daysAgo * T.DAY + j, where = { zone = "Feralas" },
            context = { tradeId = i * 10 + j } })
    end
    ns.Interactions.Add(recent, "campfire", { time = t - daysAgo * T.DAY + 10, where = { zone = "Feralas" },
        context = { nearby = true } })
    ns.Interactions.Add(recent, "helped_you", { time = t - daysAgo * T.DAY + 20, context = {} })
end
Has(Tooltip(recent), "I remember them from our trades in Feralas.", "ordinary memories still describe a brief busy spell")
Check(not Tooltip(recent):find("over the weeks", 1, true), "one older campfire does not turn a recent spell into weeks together")
Check(not Tooltip(recent):find("come to my aid", 1, true), "legacy sightings do not prove recurring combat aid")

T.Section("repeated confirmed dungeon visits tell a longer story even without party join rows")
local runs = "Player-1-0000A418"
ns.Characters.Observe(runs, { first = "Rowan" })
for i, name in ipairs({ "The Deadmines", "Shadowfang Keep", "Ragefire Chasm", "Blackfathom Deeps", "The Stockade" }) do
    local stop = t - (5 - i) * 5 * T.DAY
    ns.Instances.New({ instanceType = "party", instanceID = i + 900, name = name,
        startedAt = stop - 600, endedAt = stop,
        members = { { guid = runs, joined = stop - 600, sharedEncounterAt = stop - 20 } },
        pulls = { { name = "Test Guardian", start = stop - 60, stop = stop - 20, killed = true } },
    })
end
Has(Tooltip(runs), "Dungeon companion", "confirmed visits alone can establish a recurring relationship")
Has(Tooltip(runs), "We’ve been together for boss fights over the weeks, including in The Stockade.",
    "confirmed visits alone can describe a relationship across weeks")

T.Section("a newer pastime does not inherit the entire relationship's span")
local lateRuns = "Player-1-0000A419"
ns.Characters.Observe(lateRuns, { first = "Alder" })
for _, daysAgo in ipairs({ 100, 96, 75, 38, 20 }) do
    ns.Interactions.Add(lateRuns, "campfire", { time = t - daysAgo * T.DAY, context = { nearby = true } })
end
for i, daysAgo in ipairs({ 3, 2, 1 }) do
    local stop = t - daysAgo * T.DAY
    ns.Instances.New({ instanceType = "party", instanceID = i + 990, name = "Test Dungeon " .. i,
        startedAt = stop - 600, endedAt = stop,
        members = { { guid = lateRuns, joined = stop - 600, sharedEncounterAt = stop - 20 } },
        pulls = { { name = "Test Guardian", start = stop - 60, stop = stop - 20, killed = true } },
    })
end
Has(Tooltip(lateRuns), "I’ve had their company on outings across the months.", "duration belongs to the overall relationship")
Check(not Tooltip(lateRuns):find("boss fights over", 1, true), "recent dungeon visits do not span the months")

T.Section("opponents have their own history, and distinct matches can show a change of side")
local rival = "Player-1-0000A420"
ns.Characters.Observe(rival, { first = "Gorse" })
local function RivalMatch(daysAgo, side, place)
    local stop = t - daysAgo * T.DAY
    return ns.Matches.New({ faction = 0, mapName = place, startedAt = stop - 600, endedAt = stop,
        players = { ns.Matches.Pack({ guid = rival, side = side }) } })
end
for _, daysAgo in ipairs({ 25, 22, 18, 12, 9 }) do RivalMatch(daysAgo, 1, "Warsong Gulch") end
Has(Tooltip(rival), "Battleground opponent", "repeated recorded opponents earn a factual role")
Has(Tooltip(rival), "We’ve played on opposing sides over the weeks, including in Warsong Gulch.",
    "a sustained rivalry stands on its own")
local firstConflict = RivalMatch(4, 0, "Arathi Basin")
local secondConflict = RivalMatch(2, 0, "Arathi Basin")
Eq(Tooltip(rival), "We were on opposing sides in Warsong Gulch and on the same side in a later match in Arathi Basin.",
    "ordered matches support a recollection without assigning a stable battleground role")
ns.Diary.Add(rival, { quiet = true })
local rivalDetails = table.concat(ns.UI.PersonText.RelationshipDetails(ns.People.Stats(rival)), "\n")
Has(rivalDetails, "We were on the same side in 2 battleground matches.", "Details retain the exact teammate count")
Has(rivalDetails, "We were on opposing sides in 5 battleground matches.", "Details retain the exact opponent count")
ns.Matches.Remove(firstConflict.id)
ns.Matches.Remove(secondConflict.id)
Has(Tooltip(rival), "We’ve played on opposing sides over the weeks, including in Warsong Gulch.",
    "removing the conflicting matches restores the supported rivalry")

T.Section("recurring exchanges and duels can stand alone")
local merchant, spar = "Player-1-0000A421", "Player-1-0000A422"
ns.Characters.Observe(merchant, { first = "Elder" })
ns.Characters.Observe(spar, { first = "Elm" })
for i, daysAgo in ipairs({ 25, 22, 18, 12, 9 }) do
    local stamp = t - daysAgo * T.DAY
    ns.Interactions.Add(merchant, "trade", { time = stamp, where = { zone = "Tanaris" }, context = { tradeId = i } })
    ns.Interactions.Add(spar, "duel_series", { time = stamp, where = { zone = "Feralas" },
        context = { won = 1, theyFled = 1 } })
end
Eq(Tooltip(merchant), "Trading partner\nWe’ve kept trading over the weeks, including in Tanaris.",
    "trade history supports recurring exchange")
Eq(Tooltip(spar), "Duelling partner\nWe’ve kept meeting for duels over the weeks, including in Feralas.",
    "duel history supports sparring without assigning defeat to a retreat")

T.Section("inferred roles grow with company and follow a sustained change in activity")
local evolving = "Player-1-0000A425"
ns.Characters.Observe(evolving, { first = "Sorrel" })
ns.Diary.Add(evolving, { quiet = true, tags = { "friend" }, note = "Meet at the bridge" })
local function Heading() return mock.UnitTooltip(evolving)[1] end
for i, daysAgo in ipairs({ 160, 150, 108, 76, 46, 44 }) do
    ns.Interactions.Add(evolving, "group_quest", { time = t - daysAgo * T.DAY,
        where = { zone = "Feralas" }, context = { questID = i } })
end
Has(Heading(), "Questing buddy", "a long history of one activity is still specific")
local function CompanyRun(at)
    return ns.Instances.New({ instanceType = "party", instanceID = 34, name = "The Stockade",
        startedAt = at - 600, endedAt = at,
        members = { { guid = evolving, joined = at - 600, sharedEncounterAt = at - 20 } },
        pulls = { { name = "Test Keeper", start = at - 60, stop = at - 20, killed = true } },
    })
end
CompanyRun(t - 76 * T.DAY)
CompanyRun(t - 76 * T.DAY + 900)
Check(not Heading():lower():find("adventuring companion", 1, true), "one dungeon day does not widen the relationship")
local laterRun = CompanyRun(t - 44 * T.DAY + 300)
local seasoned = Heading()
Has(seasoned, "Long-time adventuring companion", "sustained questing and dungeons earn a broader role")
Check(not seasoned:lower():find("dungeon companion", 1, true), "the umbrella replaces overlapping labels")
Eq(mock.UnitTooltip(evolving)[2], "Meet at the bridge", "a change in inferred roles preserves the note")
Eq(ns.Diary.Get(evolving).tags[1], "friend", "the player's own tag is preserved")
mock.now = t + 60 * T.DAY
Eq(Heading(), seasoned, "a pause with no new evidence keeps the same relationship")
mock.now = t
ns.Instances.Remove(laterRun.id)
Check(not Heading():lower():find("adventuring companion", 1, true), "removing the supporting run reverses the grouping")
CompanyRun(t - 44 * T.DAY + 300)
local function NewTrade(daysAgo, id)
    ns.Interactions.Add(evolving, "trade", { time = t - daysAgo * T.DAY, context = { tradeId = id } })
end
NewTrade(200, 100)
for id = 1, 8 do NewTrade(9, id) end
Eq(Heading(), seasoned, "a busy day and one distant trade do not change the established relationship")
NewTrade(5, 9)
NewTrade(1, 10)
Has(Heading(), "Trading partner", "repeated recent trades can become the current role")
Check(not Heading():lower():find("adventuring companion", 1, true), "older company makes room for the new pattern")
local retained = table.concat(ns.UI.PersonText.RelationshipDetails(ns.People.Stats(evolving)), "\n")
Has(retained, "6 different quests", "Details still keeps the earlier quest count")
Has(retained, "3 dungeon runs", "Details still keeps the earlier dungeon count")
for i, daysAgo in ipairs({ 8, 4, 2 }) do
    ns.Interactions.Add(evolving, "group_quest", { time = t - daysAgo * T.DAY,
        where = { zone = "Feralas" }, context = { questID = i + 20 } })
end
Has(Heading(), "Questing buddy", "recent questing resumes without inheriting the older dungeon pattern")
Check(not Heading():lower():find("adventuring companion", 1, true), "stale dungeon days cannot widen the current role")
CompanyRun(t - 4 * T.DAY)
CompanyRun(t - 2 * T.DAY)
Has(Heading(), "Long-time adventuring companion", "two renewed activities restore the durable companion role")

local combatBuddy = "Player-1-0000A426"
ns.Characters.Observe(combatBuddy, { first = "Vetch" })
for _, daysAgo in ipairs({ 8, 4, 2 }) do
    ns.Interactions.Add(combatBuddy, "helped_you", { time = t - daysAgo * T.DAY, context = {} })
end
Check(not Tooltip(combatBuddy):find("Combat companion", 1, true), "unconfirmed help earns no combat role")
for _, daysAgo in ipairs({ 7, 3, 1 }) do
    ns.Interactions.Add(combatBuddy, "helped_you", { time = t - daysAgo * T.DAY,
        context = { evidence = 1, method = "party_kill", action = "kill" } })
end
Has(Tooltip(combatBuddy), "Combat companion", "confirmed aid across outings can stand on its own")

T.Section("open-world opponents require confirmed personal encounters")
local hostile = "Player-1-0000A423"
ns.Characters.Observe(hostile, { first = "Flint" })
for _, daysAgo in ipairs({ 25, 22, 18, 12, 9 }) do
    local stamp = t - daysAgo * T.DAY
    ns.Interactions.Add(hostile, "pvp_death", { time = stamp, context = { probable = true } })
    ns.Interactions.Add(hostile, "pvp_kill", { time = stamp + 1, context = { by = remote.guid } })
end
Check(not Tooltip(hostile):find("opponent", 1, true), "provisional deaths and group-only kills do not prove personal recurrence")
for _, daysAgo in ipairs({ 25, 22, 18, 12, 9 }) do
    ns.Interactions.Add(hostile, "pvp_death", { time = t - daysAgo * T.DAY + 2, context = {} })
end
ns.Interactions.Add(hostile, "pvp_kill", { time = t - 9 * T.DAY + 2, context = {} })
Eq(Tooltip(hostile), "Open-world opponent\nWe’ve crossed paths as opponents in the open world over the weeks.",
    "a sustained opposing relationship reads as a pattern without implying a personal victory")
ns.Diary.Add(hostile, { quiet = true })
local hostileDetails = table.concat(ns.UI.PersonText.RelationshipDetails(ns.People.Stats(hostile)), "\n")
Has(hostileDetails, "6 confirmed personal open-world PvP results",
    "Details exclude provisional and group-only rows but retain both outcomes in the same second")

T.Section("a feature can contribute its own dated relationship without editing the tooltip selector")
ns.Rows.Register("test_story_exchange", { relationship = function(row) return "test_story_exchange", row.context.id end })
ns.UI.RelationshipStory.RegisterThread("test_story_exchange", {
    role = function(history) if history.count >= 2 then return "Recipe correspondent" end end,
    write = function(thread, offer)
        offer("We’ve kept exchanging recipes over the weeks.", "test_story_exchange", 8, thread.last)
    end,
})
local reader = "Player-1-0000A424"
ns.Characters.Observe(reader, { first = "Mallow" })
local exchanges = {}
for i, daysAgo in ipairs({ 25, 22, 18, 12, 9 }) do
    exchanges[i] = ns.Interactions.Add(reader, "test_story_exchange", {
        time = t - daysAgo * T.DAY, context = { id = i } })
end
Eq(Tooltip(reader), "Recipe correspondent\nWe’ve kept exchanging recipes over the weeks.",
    "the feature's role and story join the normal tooltip")
ns.SharedStories.Register(function(item, person, owner, add)
    if person ~= reader then return end
    for _, row in ipairs(item.recollectionRows or {}) do
        if row.me == owner and row.type == "test_story_exchange" and row.context.recipe then
            add({ kind = "test_recipe_memory", relationship = "test_story_exchange",
                source = row, at = row.time, recollectionLead = true,
                contextOnly = not row.context.confirmed, recollectionWeight = 3,
                words = function() return "Mallow showed me how to make Spiced Bread." end })
        end
    end
end)
local uncertainRecipe = ns.Interactions.Add(reader, "test_story_exchange",
    { time = t - 60, context = { id = 6, recipe = 91 } })
Has(Tooltip(reader), "We’ve kept exchanging recipes over the weeks.",
    "an unconfirmed new contribution cannot take the lead")
ns.Interactions.Remove(reader, uncertainRecipe)
local recipe = ns.Interactions.Add(reader, "test_story_exchange",
    { time = t - 60, context = { id = 7, recipe = 91, confirmed = true } })
Eq(Tooltip(reader), "Recipe correspondent\nWe’ve kept exchanging recipes over the weeks.",
    "a confirmed moment does not duplicate its established pattern")
for _, row in ipairs(exchanges) do ns.Interactions.Remove(reader, row) end
Eq(Tooltip(reader), "Mallow showed me how to make Spiced Bread.",
    "an independent provider can supply a specific memory without an established pattern")
ns.Interactions.Remove(reader, recipe)
Eq(Tooltip(reader), "", "forgetting the source removes the specific memory")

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
Eq(Tooltip(), "We grouped up.", "one local hand-in supplies no questing story")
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
Eq(questing, "Questing buddy\nI remember them from my quests in Mulgore.",
    "an established role gets a place without claiming the companion did my quests")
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
Has(Tooltip(), "I was with them for the win against A Test Overseer.", "a confirmed visit recalls the named fight")
local last = Dungeon(t + 4 * 60 * 60)
local both = Tooltip()
Has(both, "Questing buddy and dungeon companion", "the same person can have more than one role")
Has(both, "I was with them for the win against A Test Overseer.\nI remember them from my quests in Mulgore.",
    "the named victory leads and the quest memory adds a separate subject")
Check(not Tooltip(remote.guid):lower():find("dungeon companion", 1, true), "a remote roster member earns no shared encounter credit")

ns.Diary.Add(guid, { quiet = true, tags = { "friend" }, note = "Saved me a seat" })
local native = { AddLine = GameTooltip.AddLine }
mock.UnitTooltip(guid)
ns.UI.OnUnitTooltip(native, { guid = guid })
Has(native.lines[1][1], "Questing buddy and dungeon companion", "the diary heading can carry the inferred roles")
Eq(native.lines[1][5], true, "the native tooltip may wrap the longer heading")
Eq(native.lines[3][5], true, "the remembered sentence can wrap in the unit tooltip")
ns.Diary.SetRelationship(guid, "Old friend")
local pinned = mock.UnitTooltip(guid)
Has(pinned[1], "Old friend", "the player's relationship stays in the heading")
Eq(pinned[2], "Saved me a seat", "the player's own note stays ahead of the generated evidence")
Eq(#pinned, 4, "the manual heading and note keep two distinct memories below them")
Has(pinned[3], "I was with them for the win against A Test Overseer.", "manual wording still has evidence below it")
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
PrintTooltip("GARRICK  roster only", regular)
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
Has(Tooltip(party), "I remember them from my quests in Mulgore.", "an earlier quest and a later repeat support a place")
C_QuestLog.GetTitleForQuestID = lookupTitle

T.Section("an older diary can establish a relationship from its own records")
local legacy = "Player-1-0000A408"
ns.Characters.Observe(legacy, { first = "Merrin" })
ns.Diary.Add(legacy, { quiet = true })
local function OlderOuting(id, at, role)
    local session = ns.Sessions.New({ source = "group", startedAt = at, endedAt = at + 600,
        participants = { [legacy] = { since = at, last = at + 600, seconds = 600,
            quests = { id }, zones = { "The Barrens" } } },
        questTurnIns = { { t = at + 500, questID = id, title = "A Message for the Crossroads", zone = "The Barrens",
            participants = { [legacy] = role } } },
    })
    ns.Interactions.Add(legacy, "group_join", { time = at, session = session.id })
end
OlderOuting(123458, t - 2 * T.DAY, "nearby")
OlderOuting(123459, t - T.DAY, "grouped")
Check(not Tooltip(legacy):find("Questing buddy", 1, true), "a grouped-only milestone establishes no nearby proof")
OlderOuting(123460, t - 3 * T.DAY, "nearby")
Has(Tooltip(legacy), "Questing buddy", "older group and nearby records can support the label together")
Has(Tooltip(legacy), "I remember them from my quests in The Barrens.", "the older nearby milestones support a place")

T.Section("a brief battleground history with conflicting sides leaves other memories intact")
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
Eq(crossed, "We traded in Mulgore.", "an unrelated memory still appears when battleground sides disagree")
ns.Matches.Remove(enemy.id)
Has(Tooltip(mixed), "We’ve played on the same side in Warsong Gulch more than once.",
    "the earlier set of matches replaces the removed one")
local laterMatch = Match(t - 50, 1)
local placeGrammar = ns.Locale.grammar.SUBZONES
local originalPlace = placeGrammar["Warsong Gulch"]
placeGrammar["Warsong Gulch"] = { ["in"] = "à Warsong Gulch" }
Eq(Tooltip(mixed), "In Warsong Gulch, we were on the same side in one match and on opposing sides in a later one.",
    "two matches on one day use the same grammar as their English fallback sentence")
placeGrammar["Warsong Gulch"] = originalPlace
ns.Matches.Remove(laterMatch.id)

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
Has(raiding, "I was with them for the win against A Test Guardian.", "the confirmed raid fight supplies the memory")
Has(raiding, "We’ve played on the same side in Warsong Gulch more than once.",
    "the other slot can recall a different kind of experience")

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
Has(bothDirections, "Ash brought me back to life.", "confirmed recovery still outranks a later cast")
Has(bothDirections, "I had a drink with Ash in Mulgore.", "an independent quiet memory can support the recovery")

local castOnly = "Player-1-0000B849"
ns.Characters.Observe(castOnly, { first = "Aster" })
ns.Interactions.Add(castOnly, "resurrection", { time = t - 220, context = { given = true } })
Eq(Tooltip(castOnly), "I cast a resurrection spell for Aster.",
    "a cast remains a fallback without claiming a resurrection on their behalf")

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
Eq(#mock.UnitTooltip(traveller), 3, "three roles have room for two independent memories")
Has(recurring, "I’ve had them for company on a ferry and in the air.", "recorded transport modes make a specific memory")
Has(recurring, "I remember our duels in Mulgore.", "placed duelling occasions describe a different part of the relationship")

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
Eq(Tooltip(peer), "", "even paired hand-ins do not supply a named moment or imply both did the work")
ns.ChapterEvidence.Append(journey, { kind = "partyQuestObjectives", me = ns.ownGUID, guid = peer, t = t - 300,
    questID = 123456, nearby = false, joint = true }, { zone = "Un’Goro Crater" })
Eq(Tooltip(peer), "", "an objective report without nearby proof is not a shared outing")
mock.mapNames[1412], mock.mapNames[1444], mock.mapNames[1446] = "Mulgore", "Feralas", "Tanaris"
mock.mapNames[90001] = "Mulgore"
local function OwnObjectives(at, id, zone, mapID)
    return ns.Journey.Append(journey, "questEpisodes", { state = "objectivesMet", title = "A Letter from the Mill",
        t = at, questID = id, cycle = 1, zone = zone }, { mapID = mapID })
end
OwnObjectives(t - 200, 123457, "Tanaris", 1446)
ns.ChapterEvidence.Append(journey, { kind = "partyQuestObjectives", me = ns.ownGUID, guid = peer, t = t - 200,
    questID = 123457, cycle = 1, nearby = true, joint = true }, { zone = "Tanaris", mapID = 1446 })
Eq(Tooltip(peer), "We quested together in Tanaris.", "matched objective evidence proves shared questing at a known place")
OwnObjectives(t - 100, 123458, "Feralas", 1444)
ns.ChapterEvidence.Append(journey, { kind = "partyQuestObjectives", me = ns.ownGUID, guid = peer, t = t - 100,
    questID = 123458, cycle = 1, nearby = true, joint = true }, { zone = "Feralas", mapID = 1444 })
local places = ns.Locale.grammar.PLACE
ns.Locale.grammar.PLACE = { ["in"] = "im %s" }
Eq(Tooltip(peer), "We quested together in Tanaris and Feralas.",
    "two proven questing places belong together with the English sentence's grammar")
ns.Locale.grammar.PLACE = places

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
Check(#mock.UnitTooltip(milestone) <= 2, "a busy history keeps the tooltip concise")
Check(mixedMilestones ~= "", "an evidenced milestone is shown")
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

T.Section("quiet recurring experiences describe a companion without a minimum relationship age")
local willow = "Player-1-0000A490"
local owner = ns.ownGUID
ns.Characters.Observe(willow, { first = "Willow" })
local function JointQuest(person, at, id, witness, mapID)
    mapID = mapID or 1412
    local step = OwnObjectives(at, id, "Mulgore", mapID)
    local report = ns.ChapterEvidence.Append(journey, { kind = "partyQuestObjectives", me = witness or owner,
        guid = person, t = at, questID = id, cycle = 1, joint = true, nearby = true }, { zone = "Mulgore", mapID = mapID })
    return step, report
end
for i = 1, 3 do
    local day = t - (5 - i) * T.DAY
    JointQuest(willow, day, 40000 + i)
    ns.Interactions.Add(willow, "helped_you", { time = day + 100, where = { zone = "Mulgore" },
        context = { evidence = 1, method = "party_kill", action = "kill", encounter = 80000 + i } })
    ns.Interactions.Add(willow, "campfire", { time = day + 200, where = { zone = "Mulgore" },
        context = { nearby = true } })
end
local quiet = Tooltip(willow)
PrintTooltip("WILLOW  repeated shared deeds", quiet)
Eq(quiet, "Combat companion\nWe’ve worked on quests together in Mulgore more than once.\n"
    .. "They’ve come to my aid in fights. I’ve rested by the fire with them nearby more than once.",
    "shared questing, directed aid and quiet campfire company describe the same companion")
ns.Interactions.Add(willow, "trade", { time = t - 10, where = { zone = "Mulgore" }, context = { tradeId = 999 } })
ns.Interactions.Add(willow, "helped_you", { time = t - 30, context = {
    evidence = 1, method = "party_kill", action = "kill", encounter = 80001,
} })
local bossAt = t - 80
ns.Instances.New({ instanceType = "party", instanceID = 901, name = "Test Dungeon", startedAt = bossAt - 300,
    endedAt = bossAt + 30, members = { { guid = willow, joined = bossAt - 300, sharedEncounterAt = bossAt } },
    pulls = { { name = "Test Guardian", start = bossAt - 40, stop = bossAt, killed = true } },
})
local celebration = ns.Sessions.New({ source = "group", startedAt = t - 70, endedAt = t - 40,
    participants = { [willow] = { since = t - 70, last = t - 40 } },
    levelUps = { { t = t - 60, level = 27, zone = "Mulgore", participants = { [willow] = "nearby" } } },
})
ns.Interactions.Add(willow, "group_join", { time = t - 70, session = celebration.id })
local laterCompany = Tooltip(willow)
PrintTooltip("WILLOW  after later trade, boss win and witnessed level", laterCompany)
Eq(laterCompany, quiet, "a trade, a boss win and a witnessed level do not displace characteristic company")

T.Section("separate diaries and observations do not make a recurrent shared experience")
local alder = "Player-1-0000A491"
ns.Characters.Observe(alder, { first = "Hazel" })
JointQuest(alder, t - 4 * T.DAY, 41001)
JointQuest(alder, t - 3 * T.DAY, 41001)
JointQuest(alder, t - 2 * T.DAY, 41002, F.GARRICK.guid)
Check(not Tooltip(alder):find("more than once", 1, true), "one quest attempt and another owner's report are insufficient")
ns.Interactions.Add(alder, "campfire", { time = t - 300, context = { nearby = true } })
ns.Interactions.Add(alder, "campfire", { time = t - 200, context = { nearby = true } })
Check(not Tooltip(alder):find("more than once", 1, true), "two receipts in one day do not establish recurring rest")
local yarrow = "Player-1-0000A492"
ns.Characters.Observe(yarrow, { first = "Yarrow" })
local old = JointQuest(yarrow, t - 8 * T.DAY, 42001)
local _, second = JointQuest(yarrow, t - 7 * T.DAY, 42002, nil, 90001)
Eq(Tooltip(yarrow), "We’ve worked on quests together more than once.",
    "identical map labels do not establish a repeated place")
ns.History.EraseRevision(owner, ns.History.Ref(old, "questEpisodes"))
Eq(Tooltip(yarrow), "We quested together in Mulgore.", "an erased own receipt leaves only the independent episode")
ns.History.EraseRevision(owner, ns.History.Ref(second, "chapterEvidence"))
Eq(Tooltip(yarrow), "", "an erased peer receipt withdraws the last joint claim")
local ash = "Player-1-0000A493"
ns.Characters.Observe(ash, { first = "Ash" })
local midnight = ns.DayStart(t - T.DAY)
JointQuest(ash, midnight - 60, 43001)
JointQuest(ash, midnight + 60, 43002)
ns.Sittings.Note(journey, midnight - 120)
ns.Sittings.Note(journey, midnight - 30)
Eq(Tooltip(ash), "We quested together in Mulgore.", "an overnight sitting may still extend past the last heartbeat")
ns.Sittings.Note(journey, midnight + 120)
Eq(Tooltip(ash), "We quested together in Mulgore.", "crossing midnight in one recorded sitting stays one experience")
ns.Diary.Add(willow, { quiet = true, note = "A seat by the fire.\nBring čaj." })
Check(not Tooltip(willow):find("A seat by the fire.", 1, true), "a multiline note is available in full in People")
Eq(ns.Diary.Get(willow).note, "A seat by the fire.\nBring čaj.", "the authored note remains verbatim")
ns.Fire("SD_CLEAR_PARTY_QUESTS")
Check(not Tooltip(willow):find("worked on quests together", 1, true), "removing quest proof withdraws that memory")
Has(Tooltip(willow), "They’ve come to my aid in fights.", "independent aid survives the correction")
ns.Characters.Forget(willow)
Eq(Tooltip(willow), "", "forgetting removes all of the subject's tooltip memories")

T.Section("unit tooltip reads a prepared snapshot without opening retained history")
local robin = "Player-1-0000A494"
ns.Characters.Observe(robin, { first = "Robin" })
local exchange = ns.Interactions.Add(robin, "trade", { time = t - 20, where = { zone = "Mulgore" } })
local reads, For = 0, ns.Relationships.For
ns.Relationships.For = function(guid, ...)
    if guid == robin then reads = reads + 1 end
    return For(guid, ...)
end
local shown = {}
ns.UI.OnUnitTooltip({ AddLine = function(_, line) shown[#shown + 1] = line end }, { guid = robin })
Eq(reads, 0, "a cold tooltip only queues preparation")
Eq(#shown, 0, "a cold tooltip has no unprepared recollection")
mock.SetUnit("target", F.Like(F.STRANGER, { guid = robin, name = { "Robin" }, fullName = { "Robin" } }))
mock.fire("PLAYER_TARGET_CHANGED")
mock.RunTooltipPreparation()
Eq(table.concat(mock.DrawUnitTooltip(robin), "\n"), "We traded in Mulgore.",
    "target preparation supplies the ordinary tooltip text on hover")
Eq(reads, 1, "subsequent hover uses the same prepared text")
local visible = {
    AddLine = function(self, line) self.lines[#self.lines + 1] = line end,
    IsObjectType = function(_, kind) return kind == "GameTooltip" end,
    IsShown = function(self) return not self.hidden end,
    GetPrimaryTooltipData = function(self) return self.data end,
    RebuildFromTooltipInfo = function(self) mock.DrawUnitTooltip(self.data.guid, self) end,
}
mock.DrawUnitTooltip(robin, visible)
Eq(visible.lines[1], "We traded in Mulgore.", "the open native tooltip starts with the prepared memory")
ns.Interactions.Remove(robin, exchange)
shown = {}
ns.UI.OnUnitTooltip({ AddLine = function(_, line) shown[#shown + 1] = line end }, { guid = robin })
Eq(#shown, 0, "a source removal makes the old text immediately ineligible")
mock.RunTooltipPreparation(1)
Eq(#visible.lines, 0, "the native rebuild removes erased text from the same visible unit")
visible.data = { guid = peer, type = Enum.TooltipDataType.Unit }
visible.lines = { "A different unit" }
mock.RunTooltipPreparation(1)
Eq(visible.lines[1], "A different unit", "pending work cannot redraw a reused tooltip")
ns.Relationships.For = For

T.Section("preparation progresses during ordinary route recording")
local swift = "Player-1-0000A496"
ns.Characters.Observe(swift, { first = "Swift" })
for i = 1, 180 do
    ns.Interactions.Add(swift, "trade", { time = t - i, where = { zone = "Mulgore" }, context = { tradeId = 2000 + i } })
end
mock.DrawUnitTooltip(swift)
local clockStep = mock.clockStep
mock.clockStep = 3
for i = 1, 70 do
    ns.History.RecordRevision(owner, { kind = "road", from = t + i, to = t + i + 1,
        diaryRecordID = ns.NewJourneyID() }, "route")
    mock.RunTooltipPreparation(1)
end
mock.clockStep = clockStep
Check(#mock.DrawUnitTooltip(swift) > 0, "route-only revisions cannot restart the same reading indefinitely")

T.Section("visible authored text can refresh while a reading is still pending")
ns.Diary.Add(swift, { quiet = true, note = "Meet by the gate" })
mock.DrawUnitTooltip(swift, visible)
Eq(visible.lines[2], "Meet by the gate", "the authored note is available on the cold draw")
ns.Diary.SetNote(swift, "Meet at the bridge")
local Rebuild = visible.RebuildFromTooltipInfo
visible.RebuildFromTooltipInfo = function() error("a temporary rebuild failure") end
mock.clockStep = 3
mock.RunTooltipPreparation(1)
Eq(visible.lines[2], "Meet by the gate", "the temporary failure is observable in the mock")
visible.RebuildFromTooltipInfo = Rebuild
mock.now = mock.now + 1
mock.RunTooltipPreparation(1)
mock.clockStep = clockStep
Eq(visible.lines[2], "Meet at the bridge", "the next permitted rebuild reads the current authored note")
visible.hidden = true

T.Section("an older archived shared deed can characterise an existing companion")
local rowan = "Player-1-0000A495"
ns.Characters.Observe(rowan, { first = "Rowan" })
ns.Diary.Add(rowan, { quiet = true })
local oldStep, oldReport = JointQuest(rowan, t - 60 * T.DAY, 44001)
local current = JointQuest(rowan, t - T.DAY, 44002)
local oldMatch = ns.Matches.New({ faction = 0, mapName = "Warsong Gulch",
    startedAt = t - 61 * T.DAY - 60, endedAt = t - 61 * T.DAY,
    players = { ns.Matches.Pack({ guid = rowan, side = 0 }) } })
ns.History.RecordRevision(owner, oldMatch, "matches")
local journal, seq = ns.HistoryRevisions.Snapshot(owner, ns.HistoryRevisions.Current(owner))
local archived = {}
local function ArchiveOnly(record, list)
    local ref = ns.History.Ref(record)
    local state, first, _, version = ns.HistoryRevisions.IntervalAt(journal, ref, seq)
    local digest = ns.HistoryArchive.Signature(state.record)
    archived[ref] = { [first] = { [digest] = state.record } }
    version.archive, state.record = digest, {}
    for i, candidate in ipairs(list) do
        if candidate == record then table.remove(list, i); break end
    end
end
ArchiveOnly(oldStep, journey.questEpisodes)
ArchiveOnly(oldReport, journey.chapterEvidence)
ArchiveOnly(oldMatch, {})
ns.history.matches[oldMatch.id] = nil
local archivedPayload = { format = 1, owners = { [owner] = { [journal.epoch] = archived } } }
local archiveName = ns.diaryShared and "AdventurersDiaryArchiveDB" or "AdventurersDiaryArchiveCharDB"
local previousLoaded, previousLoad = C_AddOns.IsAddOnLoaded, C_AddOns.LoadAddOn
local opened = false
C_AddOns.IsAddOnLoaded = function(name)
    if name == "AdventurersDiary_Archive" then return opened end
    return previousLoaded(name)
end
C_AddOns.LoadAddOn = function(name)
    if name ~= "AdventurersDiary_Archive" then return previousLoad(name) end
    opened, _G[archiveName] = true, archivedPayload
    return true
end
mock.DrawUnitTooltip(rowan)
Eq(opened, false, "the tooltip callback never opens the archive")
local battleground = "\nWe were on the same side in Warsong Gulch."
Eq(Tooltip(rowan), "|cffffd100Diary:|r in your diary\nWe’ve worked on quests together in Mulgore more than once."
    .. battleground, "archived quest and exact-side match evidence reach the normal tooltip")
Eq(opened, true, "background preparation loads the retained evidence when needed")
ns.History.EraseRevision(owner, ns.History.Ref(oldStep))
Eq(Tooltip(rowan), "|cffffd100Diary:|r in your diary\nWe quested together in Mulgore." .. battleground,
    "removing archived support preserves the independent live episode")
Eq(ns.History.IsErased(owner, ns.History.Ref(current)), false, "independent recent evidence remains")
local rivalMatch = ns.Matches.New({ faction = 0, mapName = "Warsong Gulch", startedAt = t - 60, endedAt = t - 1,
    players = { ns.Matches.Pack({ guid = rowan, side = 1 }) } })
ns.History.RecordRevision(owner, rivalMatch, "matches")
Eq(Tooltip(rowan), "|cffffd100Diary:|r in your diary\nWe quested together in Mulgore."
    .. "\nIn Warsong Gulch, we were on the same side in one match and on opposing sides in a later one.",
    "an earlier archived match and a distinct live match support a contrast")
ns.History.EraseRevision(owner, ns.History.Ref(rivalMatch, "matches"))
Check(Tooltip(rowan):find(battleground, 1, true), "an erased live match cannot influence the archived side")
C_AddOns.IsAddOnLoaded, C_AddOns.LoadAddOn = previousLoaded, previousLoad
_G[archiveName] = nil

T.Section("an exact item worn after a trade can illustrate an established relationship")
do
    local function EarlierTrade(person, id, link, received, equipped)
        local at = t - 45 * T.DAY
        ns.Interactions.Add(person, "trade", { time = at, session = false, where = { zone = "Tanaris" },
            context = { tradeId = id, received = { { link = link, itemGUID = received } } } })
        return ns.Journey.Append(journey, "upgrades", { from = "trade", guid = person, tradeId = id,
            itemGUID = equipped, t = at + T.DAY, link = link }, { mapID = 1446 })
    end

    local coat = "|cff1eff00|Hitem:80600|h[Valley Coat]|h|r"
    local wear = EarlierTrade(merchant, 810, coat, "Item-0000-810", "Item-0000-810")
    local coatMemory = Tooltip(merchant)
    PrintTooltip("ELDER  earlier trade and exact copy worn", coatMemory)
    ns.History.EraseRevision(owner, ns.History.Ref(wear, "upgrades"))
    local afterErasure = Tooltip(merchant)
    PrintTooltip("ELDER  after erasing wear evidence", afterErasure)

    ns.Diary.Add(spar, { quiet = true, relationship = "Old friend", note = "Meet at the bridge" })
    for i, daysAgo in ipairs({ 25, 22, 18, 12, 9 }) do
        ns.Interactions.Add(spar, "trade", { time = t - daysAgo * T.DAY, session = false,
            where = { zone = "Feralas" }, context = { tradeId = 820 + i } })
    end
    local sword = "|cff1eff00|Hitem:80609|h[Bronze Surveyor]|h|r"
    EarlierTrade(spar, 811, sword, "Item-0000-811", "Item-0000-812")
    local routine = Tooltip(spar)
    PrintTooltip("ELM  same item name, different copy worn", routine)
    EarlierTrade(spar, 812, sword, "Item-0000-813", "Item-0000-813")
    local lines = mock.UnitTooltip(spar)
    PrintTooltip("ELM  exact copy worn, with an independent duel history", table.concat(lines, "\n"))

    Has(coatMemory, "I equipped Valley Coat from our trade.",
        "a specific consequence represents the repeated trades despite its age")
    Check(not coatMemory:find("We’ve kept trading", 1, true), "one trade memory is enough")
    Eq(afterErasure, "Trading partner\nWe’ve kept trading over the weeks, including in Tanaris.",
        "erasing the wear evidence restores the independently supported pattern")
    Has(routine, "We’ve kept trading over the weeks, including in Feralas.",
        "wearing a different copy does not illustrate the relationship")
    Check(not routine:find("Bronze Surveyor", 1, true), "matching item names do not prove a linked outcome")
    Eq(lines[1], "|cffffd100Diary:|r Old friend", "the player's own relationship stays in the heading")
    Eq(lines[2], "Meet at the bridge", "the player's note remains verbatim")
    local memories = table.concat(lines, "\n", 3)
    Has(memories, "We’ve kept meeting for duels over the weeks, including in Feralas.",
        "the independent pattern still has space")
    Has(memories, "I equipped Bronze Surveyor from our trade.", "the exact item gives the trade history a specific cue")
    Check(not memories:find("We’ve kept trading", 1, true), "the new memory takes the trade pattern's place")
    Eq(#lines, 4, "the tooltip keeps its two-memory limit")

    EarlierTrade(merchant, 813, coat, nil, "Item-0000-814")
    local legacy = Tooltip(merchant)
    PrintTooltip("ELDER  receipt missing the copy identity", legacy)
    Eq(legacy, afterErasure, "a type-only receipt cannot replace the established trade pattern")
end
