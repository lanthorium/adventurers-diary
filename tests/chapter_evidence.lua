local T = ...
local mock, F, Eq = T.mock, T.F, T.Eq
local shareHook
_G.QuestLogPushQuest = function() end
_G.hooksecurefunc = function(name, hook)
    if name == "QuestLogPushQuest" then shareHook = hook end
end

local ns = T.Boot()
local me, map = ns.ownGUID, 1412
local start = mock.now
mock.mapID = map
local journey = ns.Journey.Begin(me, start, 12, map)
local person = F.STRANGER.guid

local function Evidence()
    return ns.Journey.ChapterEvidence(journey)
end

local function Invite(guid)
    mock.fire("PARTY_INVITE_REQUEST", "Alda Reed", false, false, true, true, false, guid, false)
end

T.Section("incoming invitation identity and prior friendship")
_G.C_FriendList = {
    GetNumFriends = function() return 1 end,
    GetFriendInfoByIndex = function() return { guid = person, name = "Alda Reed" } end,
}
Invite(mock.secret(person))
Invite(nil)
Eq(#Evidence(), 0, "restricted and unrecognized invitations are left open")
Invite(person)
Invite(person)
Eq(#Evidence(), 1, "duplicate invitation was recorded once")
Eq(Evidence()[1].guid, person, "the incoming inviter has a verified identity")
Eq(Evidence()[1].me, me, "the invitation identifies the observing diary owner")
Eq(Evidence()[1].directContact, "in", "the delivered invitation is incoming direct contact")
Eq(Evidence()[1].friend, true, "friend was already listed at the invitation")
Eq(Evidence()[1].t, start, "the time is the actual invitation")
T.Check(Evidence()[1].diaryRecordID ~= nil, "the invitation has a durable source ID")
Eq(ns.Characters.FullName(person), "Alda Reed", "the display name is available without copying the friend list")
mock.now = start + 20
_G.C_FriendList.GetFriendInfoByIndex = function() return { guid = F.PUG.guid, name = "Alda Reed" } end
Invite(person)
Eq(Evidence()[2].friend, nil, "an equal friend name cannot establish current or earlier friendship")

T.Section("dialogue is independent of acceptance")
local quest = 90012
_G.GetQuestID = function() return quest end
_G.GetTitleText = function() return "A Spare Lantern" end
_G.GetObjectiveText = function() return "Take the lantern to the hillside." end
mock.SetUnit("questnpc", { guid = "Creature-0-0-0-0-90001-00000001",
    name = { "Keeper Finch" }, isPlayer = false })
mock.fire("QUEST_DETAIL")
Eq(Evidence()[3].kind, "dialogue", "opening a quest produced only a dialogue record")
Eq(Evidence()[3].npcID, 90001, "the giver was read from the quest's NPC token")
Eq(Evidence()[3].giver, "Keeper Finch", "the speaker was recorded")
Eq(Evidence()[3].objective, "Take the lantern to the hillside.", "the offered objective was recorded")
Eq(journey.questEpisodes, nil, "opening the offer does not create a quest cycle")
local Text = ns.UI.JourneyText
local function Outing(from, to)
    local e = ns.JourneyRecap.Gather(journey, from, to, { me = me, sessions = {}, notes = {}, visits = {} }, nil, true)
    e.kind = "day"
    return e
end
local context = Outing(start, mock.now + 1)
local plan = Text.PlanOuting(context, journey)
Eq(plan.episodes[context], nil, "an invitation and a quest dialogue stay out of the lead")
local details = table.concat(Text.OutingStory(context, mock.now, nil, plan).details, " ")
T.Check(details:find("Keeper Finch", 1, true) and details:find("invited me", 1, true),
    "the conversation and invitation remain readable in Details")

T.Section("visible positive party quest evidence and unambiguous share replies")
mock.groupSize = 2
mock.SetUnit("party1", F.Like(F.STRANGER, { name = { "Alda", "Reed" }, visible = false }))
local query = function() return true end
_G.C_QuestLog.IsUnitOnQuest = function(unit, id) return query(unit, id) end
mock.quests = { { questID = quest, title = "A Spare Lantern" },
    { questID = quest + 1, title = "A Second Lantern" } }
mock.fire("QUEST_ACCEPTED", quest)
Eq(#Evidence(), 3, "a remote party token does not supply a local joint quest")
mock.SetUnit("party1", F.Like(F.STRANGER, { name = { "Alda", "Reed" }, visible = true }))
query = function() return mock.secret(true) end
mock.fire("QUEST_PROGRESS")
Eq(#Evidence(), 3, "a restricted party log answer proves nothing")
query = function() return true end
mock.fire("QUEST_PROGRESS")
Eq(Evidence()[4].questID, quest, "the pre-turn-in screen supports the observed quest")
Eq(Evidence()[4].cycle, journey.questEpisodes[1].cycle, "party evidence retains the own quest cycle")
Eq(Evidence()[4].state, "held", "the positive sample establishes log membership")

_G.ERR_QUEST_PUSH_ACCEPTED_S = "%s accepted your quest."
shareHook(1)
shareHook(2)
mock.fire("CHAT_MSG_SYSTEM", "Alda Reed accepted your quest.")
Eq(#Evidence(), 4, "the share reply could refer to either quest")
mock.now = mock.now + 121
shareHook(1)
mock.fire("CHAT_MSG_SYSTEM", "Alda Reed accepted your quest.")
Eq(Evidence()[5].state, "acceptedShare", "the game confirmed acceptance of the single pending share")
Eq(Evidence()[5].questID, quest, "the reply refers to the observed share")
local sharing = Outing(mock.now, mock.now + 1)
local sharedStory = Text.PlanOuting(sharing, journey).episodes[sharing]
T.Check(sharedStory and sharedStory.records[1] == Evidence()[5],
    "the companion's confirmed acceptance can become its own story")
ns.Characters.Forget(person)
Eq(#Evidence(), 1, "forgetting the player removes the associated journey evidence")
Eq(Evidence()[1].kind, "dialogue", "an independent NPC conversation survives")

T.Section("Chronicle's dates, authorship, switch and deletion barrier")
local bridge = ns.ChronicleBridge
local api = {
    apiVersion = 4,
    ChapterOf = function() return "The Lantern Trail", 1, 2, nil, "lantern" end,
}
_G.LibStub = { GetLibrary = function(_, name) if name == "Chronicle-1.0" then return api end end }
_G.C_AddOns.IsAddOnLoaded = function(addon) return addon == "ForeverChronicle" end
local ownName = UnitName("player")
_G.ChronicleDB = {
    version = 1,
    quests = {
        [quest] = { id = quest, title = "A Spare Lantern", map = 1412, zone = "An earlier place",
            seen = start - 100, giver = { name = "Keeper Finch" } },
        [quest + 1] = { id = quest + 1, title = "A Second Lantern" },
        [quest + 2] = { id = quest + 2, title = "An Open Door", detail = "A lamp for your hand.",
            giver = { name = "Keeper Finch" }, zone = "The Foothills", subzone = "Windy Nook",
            seen = start - 42, by = { detail = { name = ownName } } },
    },
}
_G.ChronicleCharDB = {
    journal = { { id = quest, t = start - 20, zone = "The Foothills" }, { id = quest + 1 } },
    done = { [quest] = true, [quest + 1] = true },
    areaSeen = { ["area:The Foothills:Windy Nook"] = start - 50 },
    zoneSeen = { ["The Foothills"] = start - 1 },
}
T.Check(bridge.Available() and bridge.HasHistory(me), "installed compatible contract is recognized")
local history = bridge.History(me)
Eq(#history.dated, 2, "a rolling last-zone time does not supply a first visit")
Eq(history.dated[1].subZone, "Windy Nook", "place visit derives from the character's area record")
Eq(history.dated[2].zone, "The Foothills", "turn-in uses hand-in zone instead of giver's place")
Eq(history.dated[2].mapID, nil, "the giver's map is not a confirmed hand-in location")
Eq(history.dated[2].state, "turnedIn", "dated turn-in belongs to this character")
Eq(#history.undated, 2, "undated diagnostics include own attributable dialogue and a completion flag")
Eq(history.undated[1].kind, "dialogue", "known reader and giver are available as context")
Eq(history.undated[1].t, nil, "the account's row time does not date the conversation")
Eq(history.undated[2].state, "completed", "the completion flag is distinct from a turn-in")
Eq(bridge.Quest(me, quest).chapterID, "lantern", "chapter context is eligible for a completed quest")
Eq(bridge.Quest(me, quest + 2).chapterID, nil, "unearned chapter context is not returned")
Eq(bridge.History(person), nil, "Chronicle history is always scoped to the actual character")
history.dated[2].title = "Changed"
Eq(ChronicleDB.quests[quest].title, "A Spare Lantern", "normalized history shares no records with Chronicle")
ChronicleDB.quests[quest + 2].fromParty = "Alda Reed"
Eq(#bridge.History(me).undated, 1, "party-synced dialogue cannot establish the reader's own conversation")
ns.SetSetting("useChronicle", false)
Eq(bridge.History(me), nil, "the setting controls historical reading")
ns.SetSetting("useChronicle", true)
ns.db.meta.chronicleAfter = start - 25
Eq(#bridge.History(me).dated, 1, "a reset does not reimport earlier dated entries")
Eq(#bridge.History(me).undated, 0, "a reset does not reimport any undated entries")
ns.db.meta.chronicleAfter = start
Eq(bridge.HasHistory(me), false, "history from before a reset does not produce a blank dated page")
api.apiVersion = 0
Eq(bridge.Available(), false, "an incompatible API is ignored")

T.Section("a later party join recalls a verified deed by the same person")
local Check = T.Check
local helper = F.Like(F.PUG, { name = { "Tamsin", "Brook" } })
local namesake = F.Like(F.STRANGER, { name = helper.name })
local aidAt = ns.DayStart(mock.now) + 12 * 3600
local joinedAt = aidAt + T.DAY
local rejoinedAt = joinedAt + T.DAY
mock.SetUnit("target", helper)
ns.Characters.ObserveUnit("target")
mock.SetUnit("mouseover", namesake)
ns.Characters.ObserveUnit("mouseover")
mock.now = aidAt
local resurrection, deed = ns.Resurrections.Save(journey, helper.guid, true)
journey.sittings = ns.Sittings.Lines({
    { from = aidAt - 10, to = aidAt + 10 },
    { from = joinedAt - 10, to = joinedAt + 10 },
    { from = rejoinedAt - 10, to = rejoinedAt + 10 },
})
mock.now = joinedAt
local returnJoin = ns.Interactions.Add(helper.guid, "group_join", { session = false })
ns.Interactions.Add(namesake.guid, "group_join", { session = false })
mock.now = rejoinedAt
local laterJoin = ns.Interactions.Add(helper.guid, "group_join", { session = false })

local sight = Outing(joinedAt - 1, joinedAt + 1)
sight.partyJoins = { { guid = helper.guid, t = joinedAt }, { guid = namesake.guid, t = joinedAt } }
local returnPlan = Text.PlanOuting(sight, journey)
local moment = returnPlan.episodes[sight]
T.Check(moment and moment.records[1] == returnJoin, "the first exact join lifts the new encounter into Your Diary")
Eq(moment.relatedAt, resurrection.t, "the link points to the original act")
Eq(#returnPlan.stories[sight], 1, "a namesake's party join cannot pick up that deed")

local again = Outing(rejoinedAt - 1, rejoinedAt + 1)
again.partyJoins = { { guid = helper.guid, t = laterJoin.time } }
Eq(Text.PlanOuting(again, journey).episodes[again], nil, "the same deed cannot make every later party join a new callback")

Check(ns.Diary.Add(helper.guid, { quiet = true }), "the helper can be inked in later")
local together, earlier
for _, item in ipairs(ns.Timeline.For(helper.guid)) do
    if item.row == returnJoin then together = ns.UI.StoryText.For(item, helper.guid) end
    if item.row == deed then earlier = ns.Timeline.Anchor(item) end
end
Check(together and together.passage == moment.text, "Together Diary reads the same return")
Eq(together.encounterRef, moment.id, "both readers use the same occurrence for notes")
Check(together.earlier and ns.Timeline.SameAnchor(together.earlier.anchor, earlier),
    "Together Diary points to the exact earlier deed")
Check(moment.relatedAvailable(), "the earlier occurrence is still navigable")
mock.now = rejoinedAt + 20
journey.segments[#journey.segments + 1] = { kind = "stop", from = joinedAt - 10, to = joinedAt + 10,
    mapID = map, x = 0.4, y = 0.6, levelFrom = 12, levelTo = 12 }
ns.Journey.Touch()
ns.UI.ShowJournal(nil, "journey")
local diary = ns.UI.YourDiary
Check(diary.OpenOutingAt(joinedAt), "the later outing opens in the dated reader")
local earlierLink
for _, item in ipairs(ns.UI.JourneyPage().items) do
    if item.outingLink and item.outingLink:match("^earlier%-episode:") and item.text == ns.L["Read the earlier outing"] then
        earlierLink = item
        break
    end
end
Check(earlierLink and earlierLink.action(), "the visible link opens the recorded earlier outing")
local foundEarlier
for _, item in ipairs(ns.UI.JourneyPage().items) do
    if item.text and item.text:find("cast a resurrection spell", 1, true) then foundEarlier = true; break end
end
Check(foundEarlier, "the destination shows the preceding act of help")

ns.ForgetEverywhere(helper.guid)
Check(not moment.relatedAvailable(), "forgetting the helper invalidates the earlier link")

T.Section("combat aid can be recalled inside a later saved party session")
local companion = F.FRIEND.guid
ns.Characters.Observe(companion, { first = "Nora", surname = "Elm" })
ns.Diary.Add(companion, { quiet = true })
local combatAt = aidAt + 1
local fight = ns.CombatStories.Store({ journey = journey, started = combatAt - 5, ended = combatAt,
    result = "survived", where = { mapID = map } })
local combatDeed = ns.Interactions.Add(companion, ns.Witnesses.AID, { time = combatAt, session = false,
    context = { encounter = fight.diaryRecordID, started = fight.started, ended = combatAt,
        action = "heal", method = "meter", evidence = 1, healed = 50, substantial = true } })
local acceptedSession = { id = 23, me = me, startedAt = joinedAt, endedAt = joinedAt + 8, source = "group",
    participants = { [companion] = { since = joinedAt, last = joinedAt + 8, seconds = 8 } } }
ns.db.sessions[acceptedSession.id] = acceptedSession
local combatReturn = ns.Interactions.Add(companion, "group_join", { time = joinedAt, session = acceptedSession.id })
sight.partyJoins = { { guid = companion, t = joinedAt } }
moment = Text.PlanOuting(sight, journey).episodes[sight]
Check(moment and moment.records[1] == combatReturn and moment.relatedAt == combatAt,
    "the later dated story links to the proven aid in the identified fight")
together, earlier = nil, nil
for _, item in ipairs(ns.Timeline.For(companion)) do
    if item.session == acceptedSession then together = ns.UI.StoryText.For(item, companion) end
    if item.row == combatDeed then earlier = ns.Timeline.Anchor(item) end
end
Check(together and together.earlier and ns.Timeline.SameAnchor(together.earlier.anchor, earlier),
    "the party session opens the prior combat aid's exact row kind and occurrence")

T.Section("direct invitations survive churn only for deliberately kept people")
local EvidenceStore = ns.ChapterEvidence
local stranger = F.GARRICK.guid
local function LatestInvite(guid)
    local rows = Evidence()
    for i = #rows, 1, -1 do
        if rows[i].kind == "invite" and rows[i].guid == guid then return rows[i] end
    end
end
mock.now = mock.now + 60
local legacy = EvidenceStore.Append(journey, { kind = "invite", guid = companion, t = mock.now - 20 }, { mapID = map })
Invite(companion)
Invite(stranger)
local keptInvite, strangerInvite = LatestInvite(companion), LatestInvite(stranger)
Check(keptInvite and strangerInvite and keptInvite ~= legacy, "the delivered invite has its own source")
Eq(legacy.directContact, nil, "pre-existing observations retain their original meaning")
local book, chapterKey = ns.PublishedBook, "e:991"
local at = strangerInvite.t
local strangerRef = ("r:%.0f"):format(strangerInvite.diaryRecordID)
Check(book.Write(me, chapterKey, { title = "The road", through = at + 10, parts = {
    { from = at, to = at + 10, blocks = {
        { at = at, key = "invite", text = "Their invitation", support = { [strangerRef] = "support" }, people = {}, stories = {} },
        { at = at, key = "road", text = "An independent road", support = {}, people = {}, stories = {} },
    } },
} }), "an exact invite source can back a published passage")
mock.now = mock.now + 4 * T.DAY
ns.SetSetting("bufferDays", 2)
Eq(LatestInvite(stranger), nil, "shortening retention removes the stranger's delivered invitation")
Eq(LatestInvite(companion), keptInvite, "the chosen person's invitation still survives")
local surviving = book.Get(me, chapterKey).parts[1].blocks
Eq(#surviving, 1, "expiring the contact erases its exact published dependency")
Eq(surviving[1].key, "road", "an independent published block survives")
for n = 1, 400 do
    EvidenceStore.Append(journey, { kind = "dialogue", t = mock.now + n, questID = 110000 + n }, { mapID = map })
end
Eq(LatestInvite(companion), keptInvite, "the chosen person's direct invitation survives the rolling cap")
local retainedLegacy = false
for _, record in ipairs(Evidence()) do retainedLegacy = retainedLegacy or record == legacy end
Check(not retainedLegacy, "ordinary legacy evidence keeps its former cap")
ns.Diary.Remove(companion, "keep")
ns.SetSetting("bufferDays", 3)
Eq(LatestInvite(companion), nil, "removal makes the older record subject to stranger expiry")
Invite(stranger)
Check(LatestInvite(stranger), "a newly delivered invite is initially in the temporary buffer")
ns.Characters.Forget(stranger)
Eq(LatestInvite(stranger), nil, "explicit forget erases a direct invitation")
