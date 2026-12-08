local T = ...
local Check, Eq, Section = T.Check, T.Eq, T.Section
local ns = T.Boot()
local mock, guid = T.mock, T.F.STRANGER.guid
local me = ns.ownGUID
local now = mock.now
local Stories = ns.SharedStories
local Words = ns.UI.StoryText
ns.Characters.Observe(guid, { first = "Mira", surname = "Reed" })
ns.Diary.Add(guid, { quiet = true })

local function Story(item)
    return Words.For(item, guid)
end

local function Said(text, fragment)
    return text and text:find(fragment, 1, true) ~= nil
end

Section("verified sharing leads and nearby turn-ins stay in the ledger")
local function Row(kind, at, contextual, zone, session)
    return ns.Interactions.Add(guid, kind, { time = at, session = session or false,
        where = { zone = zone or "Elwynn Forest", mapID = 9001 }, context = contextual })
end
local function Child(row)
    return { kind = "row", row = row, time = row.time }
end
local mapID = 9001
mock.mapNames[mapID] = "Elwynn Forest"
local bag = Row("trade", now - 500, { tradeId = 31, received = { { link = "[Linen Bag]", count = 1 } } })
local camp = Row("campfire", now - 300, { nearby = true })
local turnIn = { questID = 321, title = "A Handful of Seeds", t = now - 400,
    zone = "Elwynn Forest", mapID = mapID, participants = { [guid] = "nearby" } }
local remote = { questID = 322, title = "A Distant Bell", t = now - 390,
    zone = "Elwynn Forest", mapID = mapID, participants = { [guid] = "grouped" } }
local group = ns.Sessions.New({ source = "group", startedAt = now - 450, endedAt = now - 250,
    questTurnIns = { remote, turnIn },
    participants = { [guid] = { since = now - 450, last = now - 250, seconds = 200, quests = { 321, 322 } } } })
local item = { kind = "session", time = group.startedAt, session = group,
    participant = group.participants[guid], all = { Child(camp), Child(bag) } }
Eq(Story(item), nil, "presence at turn-in and routine exchanges cannot start a shared story")
local j = ns.Journey.Begin(me, now - 3 * T.DAY, 12, mapID)
local share = ns.ChapterEvidence.Append(j, { kind = "partyQuest", state = "acceptedShare", t = now - 435,
    questID = 321, cycle = 1, title = turnIn.title, guid = guid }, { mapID = mapID })
local plan = Stories.Plan(item, guid)
Eq(#plan.beats, 1, "the verified quest share carries the passage")
Eq(plan.beats[1].source, share, "the share retains its source")
Eq(plan.details[1].source, bag, "the trade retains its source")
Eq(plan.details[2].source, turnIn, "the nearby turn-in remains context")
Eq(plan.details[3].source, camp, "the observed camp remains context")
Eq(Story(Child(bag)), nil, "a common unlinked exchange has only its ledger row")
Eq(Story(Child(camp)), nil, "campfire presence has only its ledger row")
local story = Story(item)
Eq(story.title, "“A Handful of Seeds”", "the shared quest leads")
Check(Said(story.passage, "I shared “A Handful of Seeds” with Mira Reed, who took it on."), "credit the accepted share")
Check(not Said(story.passage, "A Distant Bell") and not Said(story.passage, "nearby"), "proximity stays out of the passage")
item.all = { Child(bag), Child(camp) }
group.questTurnIns = { turnIn, remote }
Eq(Story(item).passage, story.passage, "array insertion does not change the choice or chronological order here")
local secondTurnIn = { questID = 323, title = "A Jar of Sap", t = now - 380, participants = { [guid] = "nearby" } }
group.questTurnIns[#group.questTurnIns + 1] = secondTurnIn
local expanded = Story(item)
Check(not Said(expanded.passage, "A Jar of Sap"), "the passage does not repeat the same kind of beat")
Check(Said(table.concat(expanded.details, " "), "A Jar of Sap"), "the other timed turn-in is available under details")
j.chapterEvidence = nil

Section("exact trade identity connects later wear without confusing another copy")
local coatLink = "|cff1eff00|Hitem:80600|h[Valley Coat]|h|r"
local first = Row("trade", ns.DayStart(now - 2 * T.DAY) + 12 * 3600, { tradeId = 33, received = { { link = coatLink } } })
local second = Row("trade", first.time + 30, { tradeId = 34, received = { { link = coatLink } } })
local wear = { from = "trade", guid = guid, tradeId = 34, itemGUID = "Item-0000-99",
    t = now - 100, link = coatLink }
j.upgrades = { wear }
ns.Journey.Touch()
Eq(Story(Child(first)), nil, "identical item name cannot lift the otherwise routine exchange")
local wearDate = ns.UI.Format.DayMonth(wear.t, second.time)
Check(Said(Story(Child(second)).passage, "I wore Valley Coat on " .. wearDate .. "."),
    "the later wear sentence names the exact item and its observed date")
Eq(Stories.Plan(Child(second), guid).lead.wear, wear, "the selected history retains the wear evidence")
local function CompanionTooltip()
    return table.concat(mock.UnitTooltip(guid), "\n")
end
Check(Said(CompanionTooltip(), "I equipped Valley Coat from our trade."),
    "the tooltip recalls the supported trade and later wear together")
wear.t = second.time + 60
Check(Said(Story(Child(second)).passage, "I wore Valley Coat that day."), "a same-day wear names the piece without another date")
wear.t = now - 100
wear.custom = { hidden = true }
ns.Journey.Touch()
Eq(Story(Child(second)), nil, "hidden wear does not resurface")
Check(not Said(CompanionTooltip(), "I equipped Valley Coat"), "a withdrawn source also removes the tooltip's linked memory")
local rareTrade = Row("trade", now - 95, { received = { { link = "|cff0070dd|Hitem:80601|h[Moonstone]|h|r" } } })
Check(Said(Story(Child(rareTrade)).passage, "I received Moonstone from Mira Reed"),
    "a one-way transfer names who handed over the item")
local tradeLines = ns.UI.Journal.TimelineLines({ Child(rareTrade) }, guid)
local linkedTrade
for _, line in ipairs(tradeLines) do
    if Said(line.text, "I received Moonstone from Mira Reed") then linkedTrade = line; break end
end
Check(linkedTrade and Said(linkedTrade.linked, "|Hsditem:item:80601|h"), "Together Diary links the item in a written transfer")
Check(not Said(linkedTrade.text, "|H"), "the shared reading keeps the plain wording")
local rareGift = Row("trade", now - 94, { given = { { link = "|cff0070dd|Hitem:80602|h[Sunstone]|h|r" } } })
Check(Said(Story(Child(rareGift)).passage, "I gave Sunstone to Mira Reed"),
    "the shared diary gives the other person credit only as the recipient")

Section("a crafted copy and its transfer read together")
local pouch = "|Hitem:4496|h[Small Brown Pouch]|h"
local craftDay = ns.DayStart(now - T.DAY) + 10 * 3600
local function CraftedTransfer(id, at, returned, silver)
    local copy = "Item-0000-" .. id
    ns.Workmanship.Add(j, { kind = "craft", t = craftDay, itemID = 4496, name = "Small Brown Pouch",
        link = pouch, itemGUID = copy, quantity = 1 }, { mapID = mapID, zone = "Elwynn Forest", subZone = "Willow Farm" })
    local row = Row("trade", at, { tradeId = id,
        given = { { link = pouch, count = 1, slot = 1, itemGUID = copy } }, received = returned, moneyReceived = silver })
    ns.Workmanship.Transfer(j, copy, guid, row, 1)
    return Story(Child(row)).passage
end
Eq(CraftedTransfer(36, craftDay + 90), "I gave Mira Reed the Small Brown Pouch I’d made at Willow Farm.",
    "the named recipient, exact copy and workshop share one sentence for a handoff")
Eq(CraftedTransfer(37, craftDay + 180, { { link = "[Linen Cloth]" } }),
    "I traded Mira Reed the Small Brown Pouch I’d made at Willow Farm.",
    "an actual exchange of items reads as a trade")
local laterTrade = craftDay + T.DAY
local madeOn = ns.UI.Format.DayMonth(craftDay, laterTrade)
Eq(CraftedTransfer(38, laterTrade, nil, 250),
    "I’d made Small Brown Pouch at Willow Farm on " .. madeOn .. ". I traded it to Mira Reed.",
    "a trade for money keeps an earlier craft's own place and date")

Section("first failed attempt and a later victory retain separate results")
local function Visit(at, outcome, withProof)
    local pull = { id = 71, name = "Ashwing", start = at + 20, stop = at + 70, signal = "encounter",
        outcome = outcome, secret = withProof == false or nil }
    local visit = { startedAt = at, endedAt = at + 100, name = "Bramble Caverns", me = me,
        members = { { guid = guid, joined = at } }, pulls = { pull } }
    return { kind = "visit", visit = visit, time = at, all = {} }, pull
end
local lost, failure = Visit(now - 3 * T.DAY, "failure")
local unclear = Visit(now - 2 * T.DAY, "failure", false)
local won = Visit(now - T.DAY, "success")
Check(Said(Story(lost).passage, "One attempt against Ashwing ended in defeat."), "an explicit failure is told")
local company = "I was in the same group as Mira Reed during the visit."
Eq(Story(unclear).passage, company, "a restricted outcome leaves just the recorded group in the passage")
unclear.visit.endedAt = nil
Eq(Story(unclear).passage, company, "an open visit also has only the known group to tell")
unclear.visit.endedAt = unclear.time + 100
local verifiedFight = Row("pvp_death", unclear.time + 10, {})
unclear.all = { Child(verifiedFight) }
Eq(Stories.Plan(unclear, guid).lead.source, verifiedFight, "an unknown dungeon result does not outrank a verified deed")
local fightWords = "Mira Reed killed me"
local mixedCompany = Story(unclear).passage
local companyAt, fightAt = mixedCompany:find(company, 1, true), mixedCompany:find(fightWords, 1, true)
Check(companyAt and fightAt and companyAt < fightAt,
    "the recorded group comes before a later deed: " .. mixedCompany)
unclear.visit.members[1].joined = unclear.time + 20
mixedCompany = Story(unclear).passage
companyAt, fightAt = mixedCompany:find(company, 1, true), mixedCompany:find(fightWords, 1, true)
Check(companyAt and fightAt and fightAt < companyAt,
    "a late roster observation doesn't put the group earlier: " .. mixedCompany)
local unknownMatch = { kind = "match", side = "with", time = unclear.time, all = unclear.all,
    match = { me = me, mapName = "Warsong Gulch", endedAt = unclear.time + 100 } }
Eq(Stories.Plan(unknownMatch, guid).lead.source, verifiedFight, "an unknown match result does not outrank a verified deed")
local mixedMatch = Story(unknownMatch).passage
local sideAt, deedAt = mixedMatch:find("I was on the same side as Mira Reed.", 1, true), mixedMatch:find(fightWords, 1, true)
Check(sideAt and deedAt and sideAt < deedAt, "the side is not treated as an outcome at the match's end: " .. mixedMatch)
won.previousAttempt = { pull = failure, visit = lost.visit }
local returnStory = Story(won)
Check(Said(returnStory.passage, "An earlier attempt against Ashwing had ended in defeat. This time the encounter ended in victory."), "the outcome explains the return")
Check(Said(returnStory.passage, "I was in the same group as Mira Reed") and not Said(returnStory.passage, "nearby"),
    "inferred group roster cannot prove that Mira was inside for the result")
Eq(returnStory.previous.visit, lost.visit, "the prior outcome refers to its real visit")
local visitTrade = Row("trade", won.time + 10, { tradeId = 35, received = { { link = "[Linen Bag]" } } })
local visitCamp = Row("campfire", won.time + 8, { nearby = true })
won.all = { Child(visitTrade), Child(visitCamp) }
local busy = Story(won)
Check(Said(busy.passage, "An earlier attempt against Ashwing had ended in defeat. This time the encounter ended in victory."),
    "other important facts cannot displace the outcome")
Check(Said(busy.passage, "I was in the same group as Mira Reed"), "the verified result retains the recorded role")

Section("a visit keeps a later distinct setback without assigning it to a group member")
local mixed, firstWin = Visit(now - 200, "success")
firstWin.stop = mixed.time + 35
local secondBoss = { id = 72, name = "The Bramble Keeper", start = mixed.time + 45, stop = mixed.time + 70,
    outcome = "failure", signal = "encounter" }
mixed.visit.pulls = { secondBoss, firstWin }
local mixedStory = Story(mixed)
local winAt = mixedStory.passage:find("Ashwing ended in victory", 1, true)
local failAt = mixedStory.passage:find("Later, the encounter with The Bramble Keeper ended in defeat.", 1, true)
Check(winAt and failAt and winAt < failAt, "the outcomes appear in their own order")
Check(Said(mixedStory.passage, "I was in the same group as Mira Reed") and not Said(mixedStory.passage, "nearby"),
    "the roster does not place Mira at either fight")
Eq(Stories.Plan(mixed, guid).beats[2].source, secondBoss, "the distinct result keeps its own evidence")
mixed.visit.members[1].left = secondBoss.start - 1
Check(not Said(Story(mixed).passage, secondBoss.name), "a result after known departure does not enter the shared account")
mixed.visit.members[1].left = nil
secondBoss.id = firstWin.id
Check(not Said(Story(mixed).passage, secondBoss.name), "a second outcome at the same encounter is not a distinct setback")
secondBoss.id, secondBoss.secret = 72, true
Check(not Said(Story(mixed).passage, secondBoss.name), "a restricted later outcome cannot become a defeat")

Section("open-world role and legacy proximity fallbacks")
local unhelped = Row("pvp_death", now - 120, { probable = true })
Eq(Story(Child(unhelped)), nil, "a target-based probable killer is not a story")
local defeated = Row("pvp_death", now - 100, {})
Check(Said(Story(Child(defeated)).passage, "Mira Reed killed me"), "the confirmed enemy is named as the actor")
local groupKill = Row("pvp_kill", now - 99, { by = "Player-9999-00009090" })
Eq(Story(Child(groupKill)).passage, "A member of my group landed the killing blow on Mira Reed.",
    "a missing party member name does not pass their credit to the narrator")
local legacy = Row("campfire", now - 123, {})
Eq(Story(Child(legacy)), nil, "old camp row cannot establish observed nearby presence")

Section("relationship presets change which confirmed deed leads without changing its facts")
local function Meeting(at)
    return ns.Sessions.New({ source = "nearby", startedAt = at, endedAt = at + 1200,
        participants = { [guid] = { since = at, last = at + 1200, seconds = 1200 } } })
end
local function Episode(session)
    for _, entry in ipairs(ns.Timeline.For(guid)) do
        if entry.session == session then return entry end
    end
    error("the People timeline did not read the recorded meeting")
end
local meeting = Meeting(now - 3 * T.DAY)
local at = meeting.startedAt
local personalWin = Row("pvp_kill", at + 60, {}, nil, meeting.id)
local personalLoss = Row("pvp_death", at + 360, {}, nil, meeting.id)
local heal = { encounter = 98765, evidence = 1, method = "meter", meterSession = 1,
    action = "heal", healed = 75, substantial = true }
local aid = Row(ns.Witnesses.AID, at + 900, heal, nil, meeting.id)
local mixed = Episode(meeting)
local function Rendered(episode)
    for _, line in ipairs(ns.UI.Journal.TimelineLines({ episode }, guid)) do
        if line.passage then return line.text end
    end
end
local function Reading(tag)
    if tag then ns.Diary.AddTag(guid, tag) end
    local plan, words = Stories.Plan(mixed, guid), Rendered(mixed)
    if tag then ns.Diary.RemoveTag(guid, tag) end
    return plan.lead.source, words
end
local neutralLead, neutralWords = Reading()
Eq(neutralLead, personalWin, "the unmarked reading uses the usual choice between fights")
for _, tag in ipairs({ "friend", "helper" }) do
    local lead, words = Reading(tag)
    Eq(lead, aid, tag .. " gives the recorded help more weight: " .. words)
    Eq(words, neutralWords, "the selected events still read in time order")
end
for _, tag in ipairs({ "foe", "avoid" }) do
    local lead, words = Reading(tag)
    Eq(lead, personalLoss, tag .. " recalls the confirmed loss: " .. words)
    Check(Said(words, "Mira Reed killed me") and Said(words, "Mira healed me."),
        "confirmed harm and help can both be true of the same person: " .. words)
end
ns.Diary.AddTag(guid, "friend")
local mixedLead, mixedWords = Reading("foe")
ns.Diary.RemoveTag(guid, "friend")
Eq(mixedLead, neutralLead, "conflicting presets use the neutral selection")
Eq(mixedWords, neutralWords, "conflicting presets use the neutral passage")

local exchange = Meeting(now - 2 * T.DAY)
Row("combat_aid_given", exchange.startedAt + 120, { encounter = 98764, action = "heal", substantial = true }, nil, exchange.id)
Row(ns.Witnesses.AID, exchange.startedAt + 900, heal, nil, exchange.id)
local reciprocal = Episode(exchange)
Eq(Rendered(reciprocal), "I healed Mira Reed.", "the earlier of two equal deeds ordinarily leads")
ns.Diary.AddTag(guid, "helper")
Eq(Rendered(reciprocal), "Mira healed me.", "a helper's own deed leads when we both offered aid")
Eq(Story(Child(unhelped)), nil, "a preset cannot turn an uncertain death into a story")
ns.Diary.RemoveTag(guid, "helper")

local profile = ns.Relationships.For(guid, me)
profile.rows = { personalWin, personalLoss, aid, unhelped }
profile.activities.campfire = nil
ns.Diary.AddTag(guid, "helper")
local recollections = ns.UI.RelationshipStory.Lines(guid, me, profile)
Eq(recollections[1], "Mira healed me.", "the short recollection remembers what the helper did")
ns.Diary.RemoveTag(guid, "helper")
ns.Diary.AddTag(guid, "avoid")
recollections = ns.UI.RelationshipStory.Lines(guid, me, profile)
Check(Said(recollections[1], "Mira Reed killed me"), "the short recollection focuses on confirmed harm")
ns.Diary.RemoveTag(guid, "avoid")

local quietStart = now - 175
j.segments = { { kind = "stop", from = quietStart, to = quietStart + 5, mapID = mapID,
    subZone = "Willow's Farm", x = 0.1, y = 0.1 } }
ns.Journey.Touch()
local quiet = { kind = "session", time = quietStart, session = group, all = {}, participant = {
    near = { { quietStart, quietStart + 5 } }, zones = { "Elwynn Forest" },
} }
group.questTurnIns = nil
Check(Said(Story(quiet).passage, "I crossed paths with Mira Reed in Willow's Farm."), "a quiet explicit observation can carry the passage")
quiet.participant.near = nil
Eq(Story(quiet), nil, "a legacy session cannot make a shared-place story")

Section("a level-up reads as time with a companion only inside their recorded group")
local levelStart = now - 225
local levels = ns.Sessions.New({ source = "group", startedAt = levelStart, endedAt = levelStart + 90,
    participants = { [guid] = { since = levelStart, last = levelStart + 90, seconds = 90 } },
    levelUps = {
        { level = 32, t = levelStart + 10, zone = "Elwynn Forest", subZone = "Willow's Farm",
            participants = { [guid] = "nearby" } },
        { level = 33, t = levelStart + 40, participants = { [guid] = "nearby" } },
        { level = 34, t = levelStart + 60, participants = { [guid] = "nearby" } },
    },
})
ns.Interactions.Add(guid, "group_join", { time = levelStart - 5, session = false })
ns.Interactions.Add(guid, "group_leave", { time = levelStart + 20, session = false })
ns.Interactions.Add(guid, "group_join", { time = levelStart + 50, session = levels.id })
local levelItem
for _, entry in ipairs(ns.Timeline.For(guid)) do
    if entry.session == levels then levelItem = entry; break end
end
local levelStory = Story(levelItem)
Eq(levelStory.passage, "I reached level 32 in Willow's Farm while Mira Reed and I were grouped.",
    "a join recorded before the companion was added to the diary still counts")
Eq(levelStory.details[1], "I reached level 33 with Mira Reed nearby.",
    "an observed former party member remains nearby company after leaving")
Eq(levelStory.details[2], "I reached level 34 while Mira Reed and I were grouped.",
    "a rejoin restores the companion wording even without a known place")

Section("a former adventurer narrates their own account")
local earlierOwner = T.F.GARRICK.guid
ns.OwnCharacters()[earlierOwner] = { first = "Rill", surname = "Ironmere" }
local anotherFight = Row("pvp_kill", now - 90, {})
anotherFight.me = earlierOwner
local alternate = Story(Child(anotherFight))
Eq(alternate.owner, earlierOwner, "the account still identifies the observing character")
Check(Said(alternate.passage, "From Rill Ironmere’s diary\nI landed the killing blow on Mira Reed"), "first person belongs to the account’s named author")

Section("a committed correction refreshes the open Together Diary")
verifiedFight.context.probable = true
ns.UI.ShowJournal(guid, "people")
local journal = ns.UI.Journal
local function VisibleAccount(fragment)
    for _, line in ipairs(journal.journal.profile.timeline.data) do
        if line.passage and Said(line.text, fragment) then return true end
    end
end

Check(VisibleAccount("Mira Reed killed me"), "the open page shows the recorded outcome")
Check(VisibleAccount("I reached level 32 in Willow's Farm while Mira Reed and I were grouped."),
    "the open Together Diary shows the grouped level-up wording")
defeated.context.probable = true
ns.Touch()
ns.Fire("SD_DIARY_VIEW_INVALIDATED", me)
mock.RunTimers()
Check(not VisibleAccount("Mira Reed killed me"), "the open page no longer credits the contradicted outcome")
Check(VisibleAccount("I landed the killing blow on Mira Reed"), "the other character's independent account survives")

ns.Characters.Forget(guid)
mock.RunTimers()
Eq(journal.selected, nil, "forgetting the selected person clears the open People reader")
Check(not journal.journal.profile:IsShown(), "the forgotten person's profile is put away")

Section("closely observed party level-ups share a passage")
local function Member(id, first, token, visible)
    local member = T.F.Like(T.F.STRANGER, { guid = ("Player-1-%08d"):format(id),
        name = { first }, fullName = { first }, level = 32, visible = visible })
    mock.SetUnit(token, member)
    return member
end
local alder = Member(810, "Alder", "party1", true)
local briar = Member(811, "Briar", "party2", true)
local reed = Member(812, "Reed", "party3", false)
local fern = Member(813, "Fern", "party4", true)
local function PartyLevel(member, token, level)
    mock.SetUnit(token, T.F.Like(member, { level = level }))
    mock.fire("UNIT_LEVEL", token)
end
ns.Characters.Observe(alder.guid, { first = "Alder", level = 32 })
ns.Diary.Add(alder.guid, { quiet = true })
mock.now = now + 3600
mock.groupSize = 5
mock.zone, mock.subZone = "Elwynn Forest", "Willow Farm"
ns._test.SettleGroup()
mock.fire("GROUP_ROSTER_UPDATE")
local outing = ns.Sessions.Current()
Check(outing and outing.source == "group", "the reader has a group session")

mock.now = mock.now + 10
PartyLevel(alder, "party1", 33)
mock.now = mock.now + 1
mock.fire("PLAYER_LEVEL_UP", 33)
PartyLevel(briar, "party2", 33)
PartyLevel(reed, "party3", 33)
ns.Characters.Observe(fern.guid, { level = 33 })

mock.now = mock.now + 10
mock.fire("PLAYER_LEVEL_UP", 34)
PartyLevel(alder, "party1", 34)
PartyLevel(briar, "party2", 34)
PartyLevel(fern, "party4", 33)

mock.now = mock.now + 10
PartyLevel(alder, "party1", 35)
PartyLevel(fern, "party4", 34)
mock.now = mock.now + 3
PartyLevel(alder, "party1", 36)

mock.now = mock.now + 10
PartyLevel(alder, "party1", 37)
ns.Characters.Observe(briar.guid, { level = 35 })
PartyLevel(briar, "party2", 35)
mock.fire("PLAYER_LEVEL_UP", 35)

mock.now = mock.now + 10
PartyLevel(alder, "party1", 38)
mock.now = mock.now + 1
PartyLevel(briar, "party2", 36)
mock.now = mock.now + 1
PartyLevel(fern, "party4", 35)

mock.now = mock.now + 10
PartyLevel(alder, "party1", 39)
PartyLevel(briar, "party2", 37)
PartyLevel(alder, "party1", 40)

mock.now = mock.now + 10
mock.subZone = ""
PartyLevel(alder, "party1", 41)
mock.subZone = "Willow Farm"
PartyLevel(briar, "party2", 38)
mock.subZone = "East Grove"
PartyLevel(fern, "party4", 36)

local function ReadLevels()
    for _, entry in ipairs(ns.Timeline.For(alder.guid)) do
        if entry.session == outing then return Words.For(entry, alder.guid) end
    end
end
local partyStory = ReadLevels()
Eq(partyStory.passage, "Alder, Briar and I reached level 33 together in Willow Farm.",
    "the same level is shared across both event orders and includes the uninked party member")
Eq(partyStory.details[1], "Alder, Briar and I reached level 34 together in Willow Farm.",
    "a later repeat signal for Fern's already recorded level adds no claim")
Eq(partyStory.details[2], "Alder reached level 35 and Fern reached level 34 at about the same time in Willow Farm.",
    "a closely observed party-only milestone gives each person their own level")
Eq(partyStory.details[3], "Alder reached level 36 in Willow Farm.", "a later rise stands on its own")
Eq(partyStory.details[4], "I reached level 35 in Willow Farm as Alder reached level 37 and Briar reached level 35.",
    "a same-second party signal corroborates an earlier reading and each number remains attributed")
Eq(partyStory.details[5], "Alder reached level 38 and Briar reached level 36 at about the same time in Willow Farm.",
    "an adjacent observation cannot extend the window to a third event")
Eq(partyStory.details[6], "Alder reached level 39 in Willow Farm.", "multiple rises by one actor in a second are ambiguous")
Eq(partyStory.details[7], "Alder reached level 40 in Willow Farm.", "each ambiguous rise retains its own level")
Eq(partyStory.details[8], "Alder reached level 41 and Briar reached level 38 at about the same time in Elwynn Forest.",
    "a broad location cannot join two otherwise incompatible landmarks")
Eq(#partyStory.details, 8, "the selected person's account does not report an unrelated standalone level-up")
ns.UI.ShowJournal(alder.guid, "people")
Check(VisibleAccount(partyStory.passage), "the shared milestone appears in the mocked Together Diary")
ns.Characters.Forget(briar.guid)
Eq(ReadLevels().passage, "Alder and I reached level 33 together in Willow Farm.",
    "forgetting a third party removes their contribution from the rendered story")

Section("recurring company has room alongside distinctive moments")
local companion = "Player-1-0000B817"
ns.Characters.Observe(companion, { first = "Robin", surname = "Ashford" })
ns.Diary.Add(companion, { quiet = true })
local victory = now - 11 * T.DAY
local visit = ns.Instances.New({ instanceType = "party", instanceID = 34, name = "The Stockade",
    startedAt = victory - 600, endedAt = victory + 50,
    pulls = { { start = victory - 100, stop = victory, name = "Test Overseer", killed = true } },
    members = { { guid = companion, joined = victory - 600, sharedEncounterAt = victory } },
})
local swordLink = "|cff1eff00|Hitem:80609|h[Bronze Surveyor]|h|r"
ns.Interactions.Add(companion, "trade", { time = now - 12 * T.DAY, session = false, where = { zone = "Tanaris" },
    context = { tradeId = 812, received = { { link = swordLink, itemGUID = "Item-0000-812" } } } })
local companionJourney = ns.Journey.For(me)
companionJourney.upgrades[#companionJourney.upgrades + 1] = {
    from = "trade", guid = companion, tradeId = 812, itemGUID = "Item-0000-812", t = now - T.DAY, link = swordLink,
}
ns.Journey.Touch()
local companionLines = mock.UnitTooltip(companion)
Eq(companionLines[2], "I was with them for the win against Test Overseer.",
    "a confirmed victory can lead over an equipment memory")
Eq(companionLines[3], "I equipped Bronze Surveyor from our trade.",
    "the shorter history still has room for a proven exchange")

local levelAt = now - 120
local where = { zone = "Feralas" }
local session = ns.Sessions.New({ source = "group", startedAt = levelAt - 300, endedAt = levelAt + 30,
    participants = { [companion] = { since = levelAt - 300, last = levelAt + 30, seconds = 330 } },
    levelUps = { { t = levelAt, level = 35, zone = where.zone, participants = { [companion] = "nearby" } } },
})
ns.Interactions.Add(companion, "group_join", { time = levelAt - 300, where = where, session = session.id })
ns.Interactions.Add(companion, "resurrection", { time = levelAt + 30, where = where, context = { given = true } })
companionLines = mock.UnitTooltip(companion)
Eq(companionLines[2], "I was with them for the win against Test Overseer.",
    "an earlier important result stays as the shared history grows")
Eq(companionLines[3], "I reached level 35 in Feralas with them nearby.",
    "a recent milestone displaces the older exchange without promoting an unconfirmed cast")
local grouping = "We’ve kept grouping up over the weeks. I remember their company in Feralas and Tanaris."
local days = { 27, 26, 23, 16, 15, 12 }
for i, daysAgo in ipairs(days) do
    local at = now - daysAgo * T.DAY
    local zone = i <= 3 and "Feralas" or "Tanaris"
    ns.Interactions.Add(companion, "group_join", { time = at, session = false, where = { zone = zone } })
    ns.Interactions.Add(companion, "group_quest", { time = at + 10, session = false, where = { zone = zone },
        context = { questID = 6300 + i } })
end
companionLines = mock.UnitTooltip(companion)
Eq(companionLines[2], grouping, "established company leads the tooltip")
Eq(companionLines[3], "I was with them for the win against Test Overseer.",
    "a specific memory can fill the second line when only one recurring pattern qualifies")

for _, daysAgo in ipairs(days) do
    local at = now - daysAgo * T.DAY
    ns.Interactions.Add(companion, "helped_you", { time = at + 200, where = where,
        context = { evidence = 1, method = "party_kill", action = "kill" } })
    ns.Interactions.Add(companion, "campfire", { time = at + 300, where = where, context = { nearby = true } })
end
companionLines = mock.UnitTooltip(companion)
Eq(companionLines[2], grouping, "grouping remains the opening of a richer history")
Eq(companionLines[3], "They’ve come to my aid in fights. I’ve rested by the fire with them nearby more than once.",
    "two supported patterns describe the relationship even after a recent highlight")
Eq(#companionLines, 3, "the heading and two independent memories fit in the tooltip")
ns.Instances.Remove(visit.id)
