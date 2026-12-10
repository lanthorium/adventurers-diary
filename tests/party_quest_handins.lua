local T = ...
local mock, Eq, Check = T.mock, T.Eq, T.Check
local sent, restricted, failNext = {}, false, nil
_G.C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return 0 end,
    AreOutgoingAddonChatMessagesRestricted = function() return restricted end,
    SendAddonMessage = function(prefix, message, channel, target)
        if failNext and message:sub(1, 1) == failNext then
            failNext = nil
            return 1
        end
        sent[#sent + 1] = { prefix, message, channel, target }
        return 0
    end,
}

local ns = T.Boot()
local show = StaticPopup_Show
function _G.StaticPopup_Show(...)
    local dialog = show(...)
    dialog.EditBox = {
        SetMultiLine = function() end,
        SetText = function(self, text) self.text = text end,
        SetFocus = function() end,
        HighlightText = function() end,
    }
    return dialog
end
local at, map, quest = mock.now, 1412, 90012
local j = ns.Journey.Begin(ns.ownGUID, at, 12, map)
local function AddOuting(from, length)
    local sittings = ns.Sittings.List(j)
    sittings[#sittings + 1] = { from = from, to = from + length,
        id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
    j.sittings = ns.Sittings.Lines(sittings)
    j.segments[#j.segments + 1] = { kind = "stop", from = from, to = from + length, seconds = length,
        mapID = map, x = 0.44, y = 0.52, diaryRecordID = ns.NewJourneyID(), levelFrom = 12, levelTo = 12 }
    ns.Journey.Touch()
end
AddOuting(at, 55)
local sender = "Alda Reed"
local function Party(visible)
    mock.groupSize = 2
    mock.SetUnit("party1", T.F.Like(T.F.STRANGER, { name = { "Alda", "Reed" }, visible = visible }))
    mock.fire("GROUP_ROSTER_UPDATE")
end
Party(true)
mock.mapID = map
mock.quests = { { questID = quest, title = "A Spare Lantern" },
    { questID = quest + 4, title = "Another Lantern" } }
mock.fire("SD_WORLD_SETTLED")

local function Receive(message, channel, from)
    mock.fire("CHAT_MSG_ADDON", "SDQuest1", message, channel or "WHISPER", from or sender)
end

local function Report(token, id, when, where)
    Receive("Q|" .. token, "PARTY")
    Receive(("D|%d|%d|%d|%d"):format(token, id, when, where))
end

local function PartyTotals()
    return ns.Relationships.PartyActivity(T.F.STRANGER.guid, ns.ownGUID)
end

local function Evidence()
    local rows = {}
    for _, record in ipairs(ns.Journey.ChapterEvidence(j)) do
        if record.kind == "partyQuestHandIn" then rows[#rows + 1] = record end
    end
    return rows
end

local function Regroups()
    local rows = {}
    for _, record in ipairs(ns.Journey.ChapterEvidence(j)) do
        if record.kind == "questRegroup" then rows[#rows + 1] = record end
    end
    return rows
end

local worldX, partyX = 0, 0
local position = UnitPosition
_G.UnitPosition = function(unit)
    if unit == "player" then return 0, worldX, 0, 1 end
    if unit == "party1" and UnitExists(unit) then return 0, partyX, 0, 1 end
    return position(unit)
end

local function Road(when, own, companion, replayed)
    mock.now, worldX, partyX = when, own, companion
    ns.Fire("SD_ROAD_SAMPLE", j, { t = when, wx = own, wy = 0, inst = 1,
        mapID = map, subZone = "Red Rocks" }, replayed)
end

T.Section("nearby party hand-ins use targeted, permission-gated messages")
Eq(ns.Setting("shareWithParty"), false, "party sharing starts off")
ns.SetSetting("shareWithParty", true)
Road(at + 1, 0, 0)
Road(at + 4, 42, 0)
mock.now = at + 5
Report(42, quest, mock.now, map)
Eq(#Evidence(), 0, "a peer report alone cannot create an outing claim")
Eq(PartyTotals().peerHandIns or 0, 1, "a companion's hand-in is counted before a local match")
Eq(sent[#sent][2], "A|42", "the peer is granted a short-lived reply")
Eq(sent[#sent][3], "WHISPER", "the permission reply goes to the sender")
Road(at + 8, 0, 0)
local handInAt = at + 10
mock.now = handInAt
local journeyTurnIn = ns.JourneyCapture.QuestTurnedIn
ns.JourneyCapture.QuestTurnedIn = function(...)
    mock.now = handInAt + 1
    return journeyTurnIn(...)
end
mock.fire("QUEST_TURNED_IN", quest, 100, 0)
ns.JourneyCapture.QuestTurnedIn = journeyTurnIn
local request = sent[#sent]
local token = assert(request[2]:match("^Q|(%d+)$"))
Eq(request[3], "PARTY", "the party sees a request without quest, time or place")
local count = #sent
Receive("A|" .. token, "WHISPER", "Unknown Person")
Receive("A|" .. token, "WHISPER", "Alda-OtherRealm")
Eq(#sent, count, "an outsider cannot obtain the hand-in")
Receive("A|" .. token)
Eq(sent[#sent][2], ("D|%s|%d|%d|%d"):format(token, quest, handInAt, map), "only the bounded confirmed fact is sent")
Eq(sent[#sent][4], sender, "the payload goes to the granting party member")
Eq(#Evidence(), 1, "the earlier peer report matches the local cycle")
Eq(Evidence()[1].guid, T.F.STRANGER.guid, "the peer is resolved through the roster")
Eq(PartyTotals().handIns, 1, "one hand-in remains one after the clock advances during processing")
Eq(PartyTotals().sharedQuests or 0, 1, "both observed hand-ins complete a shared quest")
Eq(#Regroups(), 1, "the recorded hand-in preserves the independently observed return")
Eq(Regroups()[1].returnedAt, at + 8, "the return retains its actual observation time")
Receive(("D|42|%d|%d|%d"):format(quest, at + 5, map))
Eq(#Evidence(), 1, "duplicate delivery is harmless")

local function ReadOuting(current, eventAt)
    if not current then
        ns.UI.ShowJournal(nil, "journey")
        ns.UI.RefreshJourneyPage(false)
        Check(ns.UI.YourDiary.OpenOutingAt(eventAt or at + 10), "the hand-in is readable")
    end
    local page = ns.UI.JourneyPage()
    local lines = {}
    for _, row in ipairs(page.items) do
        if row.readBlock and row.readBlock:match("^story") then lines[#lines + 1] = row.text end
    end
    local action = assert(ns.UI.YourDiary.OutingCopyItem(page, page.recap.entries[page.open])).action
    action()
    return table.concat(lines, " "), mock.popups[#mock.popups].EditBox.text
end

local story, copy = ReadOuting()
local joint = "Alda Reed and I handed in “A Spare Lantern”"
local regrouped = "I doubled back and found Alda Reed at Red Rocks."
Check(story:find(joint, 1, true), "the diary credits both verified hand-ins: " .. story)
Check(copy:find(joint, 1, true), "Copy includes the same joint account: " .. copy)
local returnedAt = copy:find(regrouped, 1, true)
Check(returnedAt and returnedAt < copy:find(joint, 1, true), "the return gives the later hand-in a lead-in: " .. copy)

T.Section("reports with incompatible evidence and disabled sharing add no claims")
Report(43, quest + 1, mock.now, map)
Report(44, quest, mock.now, map + 1)
Report(45, quest, mock.now - 200, map)
Receive("D|46|90012|" .. mock.now .. "|1412")
Eq(#Evidence(), 1, "wrong quest, different map, stale and unrequested reports are not attached")
Eq(PartyTotals().peerHandIns, 3, "the different quest and map contribute valid reports without a shared story")
Receive("Q|47", "PARTY")
mock.groupSize = 0
mock.SetUnit("party1", nil)
mock.fire("GROUP_ROSTER_UPDATE")
Party(true)
Receive(("D|47|%d|%d|%d"):format(quest, mock.now, map))
Eq(#Evidence(), 1, "a leave and rejoin invalidates the old exchange")
ns.SetSetting("shareWithParty", false)
count = #sent
Report(48, quest, mock.now, map)
mock.fire("QUEST_TURNED_IN", quest + 1, 100, 0)
Eq(#sent, count, "opt-out disables both directions immediately")
Eq(#Evidence(), 1, "opting out preserves past evidence")
ns.SetSetting("shareWithParty", true)
restricted = true
Report(49, quest, mock.now, map)
mock.fire("QUEST_TURNED_IN", quest + 2, 100, 0)
Eq(#sent, count, "restricted messaging leaves the local writer usable")

T.Section("a later reported hand-in is attributed in Details")
restricted = false
mock.now = at + 18
mock.fire("QUEST_TURNED_IN", quest + 4, 100, 0)
mock.now = at + 48
Report(50, quest + 4, mock.now, map)
Eq(#Evidence(), 2, "a report outside the joint window can still support an attributed detail")
Eq(Evidence()[2].joint, false, "the later completion is not written as a joint hand-in")
Eq(PartyTotals().peerHandIns, 4, "the report and its story evidence count once each")
Eq(PartyTotals().sharedQuests, 3, "separate hand-ins of the same quest still count as shared")
ReadOuting()
local page = ns.UI.JourneyPage()
local function Expand()
    for _, row in ipairs(page.items) do
        if row.chapterKey == "outing-details" and row.action then row.action(); return true end
    end
end
Check(Expand(), "the outing offers Details")
story, copy = ReadOuting(true)
Check(not story:find("Alda Reed and I handed in “Another Lantern”", 1, true), "the later report stays out of joint prose")
Check(copy:find("Alda Reed reported handing in “Another Lantern”.", 1, true), "expanded Copy keeps explicit attribution: " .. copy)

T.Section("Memory removes received evidence after publication")
local ref = ("r:%d"):format(Evidence()[1].diaryRecordID)
local lateRef = ("r:%d"):format(Evidence()[2].diaryRecordID)
mock.now = at + 7200
ns.UI.YourDiary.BookText.Settle(mock.now)
story, copy = ReadOuting()
local routeKey = ns.JourneyDays.OutingRef(page.recap.entries[page.open].outings[page.piece])
local edition = routeKey and ns.PublishedBook.Get(ns.ownGUID, routeKey)
Check(edition, "the outing was published")
local supported
for _, part in ipairs(edition.parts) do
    for _, block in ipairs(part.blocks) do
        if block.support[ref] then supported = true end
    end
end
Check(supported, "the published joint paragraph depends on the imported source")
Check(copy:find(joint, 1, true), "the settled copy still contains the supported sentence")
local otherOwner = T.F.GARRICK.guid
local otherBookRow = ns.Interactions.Add(T.F.STRANGER.guid, "group_peer_quest", { session = false,
    context = { questID = quest, at = mock.now } })
otherBookRow.me = otherOwner
ns.UI.ShowSettings("memory")
ns.UI.SettingsPage().clearPartyQuests:Click()
Check(mock.AnswerPopup("accept"), "the confirmed Memory action deletes received facts")
Eq(#Evidence(), 0, "only imported hand-in records were removed")
Eq(PartyTotals().peerHandIns, 0, "erasing peer reports clears the companion's total")
Eq(ns.Relationships.PartyActivity(T.F.STRANGER.guid, otherOwner).peerHandIns, 1,
    "clearing this owner keeps another character's own received history")
Eq(PartyTotals().sharedQuests, 0, "erasing peer reports clears the shared total")
Eq(PartyTotals().handIns, 4, "locally observed turn-ins remain counted")
Check(ns.History.IsErased(ns.ownGUID, ref) and ns.History.IsErased(ns.ownGUID, lateRef), "imported revisions are erased")
Check(#j.questEpisodes >= 2, "local quest history survives the removal")
story, copy = ReadOuting()
if Expand() then story, copy = ReadOuting(true) end
Check(not copy:find(joint, 1, true), "Copy omits the erased joint sentence")
Check(not copy:find("Alda Reed reported handing in", 1, true), "Copy omits the erased attributed detail")
Check(copy:find(regrouped, 1, true), "erasing received reports keeps the independent local return")

T.Section("a local return needs observed separation and survives sharing off")
ns.SetSetting("shareWithParty", false)
local nextOuting = at + 7300
AddOuting(nextOuting, 60)
local otherQuest = quest + 10
mock.quests = { { questID = otherQuest, title = "A Third Lantern" } }
Road(nextOuting, 0, 0)
Road(nextOuting + 5, 42, 42)
Road(nextOuting + 10, 0, 0)
mock.now = nextOuting + 11
mock.fire("QUEST_TURNED_IN", otherQuest, 100, 0)
Eq(#Regroups(), 1, "walking away and back together is not regrouping")
Road(nextOuting + 15, 0, 0)
Party(false)
Road(nextOuting + 20, 42, 0)
Party(true)
Road(nextOuting + 25, 0, 0)
mock.now = nextOuting + 26
mock.fire("QUEST_TURNED_IN", otherQuest, 100, 0)
Eq(#Regroups(), 1, "an unreadable middle sample is not separation")
Road(nextOuting + 30, 0, 0)
Road(nextOuting + 35, 42, 0)
mock.groupSize = 0
mock.SetUnit("party1", nil)
mock.fire("GROUP_ROSTER_UPDATE")
Party(true)
Road(nextOuting + 40, 0, 0)
mock.now = nextOuting + 41
mock.fire("QUEST_TURNED_IN", otherQuest, 100, 0)
Eq(#Regroups(), 1, "leaving and rejoining clears the old separation")

Road(nextOuting + 42, 0, 0)
Road(nextOuting + 43, 42, 0, true)
Road(nextOuting + 44, 0, 0)
mock.now = nextOuting + 45
mock.fire("QUEST_TURNED_IN", otherQuest, 100, 0)
Eq(#Regroups(), 1, "a replayed travel sample cannot be compared with live unit tokens")

Road(nextOuting + 46, 0, 0)
Road(nextOuting + 50, 42, 0)
Road(nextOuting + 55, 0, 0)
Eq(#Regroups(), 1, "a return alone does not persist a new record")
mock.now = nextOuting + 56
mock.fire("QUEST_TURNED_IN", otherQuest, 100, 0)
Eq(#Regroups(), 2, "a confirmed local hand-in records the return with sharing disabled")
local localReturn = Regroups()[2]
Check(localReturn.x == nil and localReturn.y == nil, "the returned record contains no coordinate samples")
story, copy = ReadOuting(false, mock.now)
Check(copy:find(regrouped, 1, true), "the local return appears in Copy: " .. copy)
Check(not copy:find("Alda Reed and I handed in", 1, true), "regrouping alone does not credit a companion with the quest")

T.Section("party hand-ins are exchanged without route recording, sight or a matching quest")
ns.SetSetting("shareWithParty", true)
ns.SetSetting("keepRoute", false)
Party(false)
mock.inInstance = true
mock.now = mock.now + 60
local ownBefore = PartyTotals().handIns
mock.fire("QUEST_TURNED_IN", quest + 20, 100, 0)
local groupedToken = assert(sent[#sent][2]:match("^Q|(%d+)$"))
Eq(sent[#sent][3], "PARTY", "a grouped hand-in can be offered with the route off")
Receive("A|" .. groupedToken)
Eq(sent[#sent][2], ("D|%s|%d|%d|0"):format(groupedToken, quest + 20, mock.now),
    "statistics can be sent without a map to a grouped companion out of sight")
Report(71, quest + 21, mock.now, 0)
Report(72, quest + 21, mock.now, 0)
Eq(PartyTotals().handIns, ownBefore + 1, "own hand-ins count while grouped even out of sight")
Eq(PartyTotals().peerHandIns, 1, "an unmatched peer hand-in counts once across different tokens")
Eq(PartyTotals().sharedQuests, 0, "different quest IDs do not count as shared")
mock.now = mock.now + 5
Report(73, quest + 20, mock.now, 0)
Eq(PartyTotals().peerHandIns, 2, "a later completion of the same quest arrives independently")
Eq(PartyTotals().sharedQuests, 1, "the same quest ID can be confirmed on both sides without proximity")
Eq(#Evidence(), 0, "statistical reports without a map do not change the outing story")

ns.Diary.Add(T.F.STRANGER.guid, { quiet = true })
ns.UI.ShowJournal(T.F.STRANGER.guid, "people")
local partyStrip = AdventurersDiaryJournalFrame.profile.clippings.party
local summary = {}
for _, line in ipairs(partyStrip:WhatLines()) do summary[#summary + 1] = line:GetText() end
local visibleWords = table.concat(summary, " ")
Check(visibleWords:find("2 quests Alda Reed handed in", 1, true), "the diary credits the companion by name")
Check(visibleWords:find("1 quest we both handed in", 1, true), "the shared total is visible")

T.Section("party members can opt in to syncing a quest's objective completion")
local objectivePrefix = "SDQuestO1"
local function ObjectiveMessage(message, channel, from)
    mock.fire("CHAT_MSG_ADDON", objectivePrefix, message, channel or "WHISPER", from or sender)
end
local function ObjectiveReport(token, id, when, where)
    ObjectiveMessage("Q|" .. token, "PARTY")
    ObjectiveMessage(("D|%d|%d|%d|%d"):format(token, id, when, where))
end
local function ObjectiveEvidence()
    local rows = {}
    for _, record in ipairs(ns.Journey.ChapterEvidence(j)) do
        if record.kind == "partyQuestObjectives" then rows[#rows + 1] = record end
    end
    return rows
end
local function Objective(have)
    return { type = "item", text = ("Lantern Oil: %d/2"):format(have),
        numFulfilled = have, numRequired = 2, finished = have == 2 }
end
local objectiveQuest, objectiveStart = quest + 30, at + 7500
ns.SetSetting("keepRoute", true)
ns.SetSetting("shareWithParty", false)
mock.inInstance, mock.now = false, objectiveStart
Party(true)
AddOuting(objectiveStart, 75)
mock.quests = { { questID = objectiveQuest, title = "Oil for the Beacon", objectives = { Objective(1) } } }
ns.Fire("SD_WORLD_SETTLED")
mock.RunTimers()
count = #sent
ObjectiveReport(81, objectiveQuest, mock.now, map)
Eq(#sent, count, "the party audience must allow objective reports")
ns.SetSetting("shareWithParty", true)
mock.now = objectiveStart + 5
ObjectiveReport(82, objectiveQuest, mock.now, map)
Eq(sent[#sent][1], objectivePrefix, "objective sharing has its own protocol and consent")
Eq(sent[#sent][2], "A|82", "only the sending party member gets a short-lived grant")
Eq(#ObjectiveEvidence(), 0, "a report waits for the local completion before entering the same-quest story")

mock.now = objectiveStart + 10
mock.quests[1].objectives[1] = Objective(2)
mock.fire("QUEST_LOG_UPDATE")
mock.RunTimers()
local objectiveRequest = sent[#sent]
local objectiveToken = assert(objectiveRequest[2]:match("^Q|(%d+)$"), objectiveRequest[2])
Eq(objectiveRequest[1], objectivePrefix, "a confirmed objective completion offers sharing")
Eq(objectiveRequest[3], "PARTY", "the initial request carries only a token")
count = #sent
ObjectiveMessage("A|" .. objectiveToken, "WHISPER", "Unknown Person")
Receive("A|" .. objectiveToken)
Eq(#sent, count, "neither an outsider nor a hand-in acknowledgement can obtain an objective report")
ObjectiveMessage("A|" .. objectiveToken)
Eq(sent[#sent][2], ("D|%s|%d|%d|%d"):format(objectiveToken, objectiveQuest, mock.now, map),
    "the nearby peer gets a typed completion with the quest ID, second and map")
Eq(sent[#sent][4], sender, "quest data is sent only to the consenting member")
Eq(#ObjectiveEvidence(), 1, "the matching peer completion is attached to the local quest cycle")
Eq(PartyTotals().peerHandIns, 2, "objective reports do not count as hand-ins")
local peerRef = ("r:%d"):format(ObjectiveEvidence()[1].diaryRecordID)
story, copy = ReadOuting(false, mock.now)
local peerWords = "Alda Reed and I both finished our objectives for “Oil for the Beacon”."
Check(story:find(peerWords, 1, true) and copy:find(peerWords, 1, true),
    "the journal and Copy credit both recorded completions: " .. copy)
local function CompanionTooltip()
    return table.concat(mock.UnitTooltip(T.F.STRANGER.guid), "\n")
end
Check(CompanionTooltip():find("We quested together", 1, true),
    "the real capture path also supplies the companion tooltip's shared quest scene")
ObjectiveReport(83, objectiveQuest, mock.now, map)
Eq(#ObjectiveEvidence(), 1, "a second token cannot repeat a peer in the same quest cycle")

T.Section("a later peer report can enrich an objective completion recorded during combat")
local combatQuest, combatTitle = objectiveQuest + 1, "Oil for the Watchtower"
local otherPeer = "Bram Redfen"
mock.groupSize = 3
mock.SetUnit("party2", T.F.Like(T.F.FRIEND, { name = { "Bram", "Redfen" }, visible = true }))
mock.fire("GROUP_ROSTER_UPDATE")
mock.now = objectiveStart + 35
mock.quests = { { questID = combatQuest, title = combatTitle, objectives = { Objective(1) } } }
ns.Fire("SD_WORLD_SETTLED")
mock.RunTimers()
mock.now, mock.inCombat = objectiveStart + 39, true
mock.fire("PLAYER_REGEN_DISABLED")
mock.now = objectiveStart + 42
mock.quests[1].objectives[1] = Objective(2)
restricted, count = true, #sent
mock.fire("QUEST_LOG_UPDATE")
mock.RunTimers()
Eq(#sent, count, "the local completion sends nothing while addon messaging is restricted")
local combatAt = mock.now
mock.now, mock.inCombat = objectiveStart + 43, false
mock.fire("PLAYER_REGEN_ENABLED")
restricted = false
mock.RunTimers()
local deferred = assert(sent[#sent][2]:match("^Q|(%d+)$"), sent[#sent][2])
ObjectiveReport(84, combatQuest, mock.now, map + 1)
Eq(#ObjectiveEvidence(), 1, "another map cannot support the combat story")
mock.now = objectiveStart + 46
ObjectiveReport(85, combatQuest, mock.now, map)
Eq(#ObjectiveEvidence(), 2, "a nearby later report matches the earlier local completion")
local reciprocal = assert(sent[#sent][2]:match("^Q|(%d+)$"), sent[#sent][2])
Check(reciprocal ~= deferred, "a direct retry starts a fresh exchange with the peer")
Eq(sent[#sent][3], "WHISPER", "a reciprocal retry goes just to the peer who reported that quest")
count = #sent
ObjectiveMessage("A|" .. reciprocal, "WHISPER", otherPeer)
Eq(#sent, count, "a different party member cannot grant the direct retry")
ObjectiveMessage("A|" .. deferred, "WHISPER", otherPeer)
Eq(sent[#sent][2], ("D|%s|%d|%d|%d"):format(deferred, combatQuest, combatAt, map),
    "the earlier party request still accepts a valid reply in flight")
Eq(sent[#sent][4], otherPeer, "the earlier party reply is sent only to that member")
ObjectiveMessage("A|" .. reciprocal)
Eq(sent[#sent][2], ("D|%s|%d|%d|%d"):format(reciprocal, combatQuest, combatAt, map),
    "a deferred offer shares the original completion time once messaging returns")
local encounters = ns.CombatStories.List(j)
local fighter = T.F.STRANGER.guid
ns.Characters.Observe(T.F.FRIEND.guid, { first = "Bram", surname = "Redfen" })
ns.CombatStories.AddAid(encounters[#encounters], { { actor = fighter, recipient = T.F.FRIEND.guid, action = "heal",
    grouped = true, substantial = true, at = combatAt - 1 } })
local combatRef = ("r:%d"):format(ObjectiveEvidence()[2].diaryRecordID)
local combatWords = "Alda Reed and I both finished our objectives for “Oil for the Watchtower”."
local aidWords = "Alda Reed healed Bram Redfen."
story, copy = ReadOuting(false, combatAt)
Check(story:find(combatWords, 1, true) and copy:find(combatWords, 1, true),
    "the fight writer uses the synced result in the journal and Copy: " .. copy)
Check(not copy:find("I finished the objectives for “Oil for the Watchtower” during", 1, true),
    "the combat and quest writers tell the completion once")

mock.now = objectiveStart + 7200
ns.UI.YourDiary.BookText.Settle(mock.now)
story, copy = ReadOuting(false, combatAt)
Check(copy:find(combatWords, 1, true), "the published reading retains the verified peer result")
Check(copy:find(aidWords, 1, true), "the published reading also retains the independent fight")
ns.UI.ShowSettings("memory")
ns.UI.SettingsPage().clearPartyQuests:Click()
Check(mock.AnswerPopup("accept"), "received completions can be deleted from Memory")
Eq(#ObjectiveEvidence(), 0, "deletion removes received objective evidence")
Check(ns.History.IsErased(ns.ownGUID, peerRef) and ns.History.IsErased(ns.ownGUID, combatRef),
    "the imported revisions are erased")
Check(not CompanionTooltip():find("We quested together", 1, true),
    "clearing imported reports withdraws the tooltip's shared quest scene")
story, copy = ReadOuting(false, combatAt)
Check(not copy:find(combatWords, 1, true), "the erased peer claim disappears from published Copy")
Check(copy:find(aidWords, 1, true), "erasing the peer report preserves independent published fight wording")
local ownCompletion
for _, record in ipairs(j.questEpisodes or {}) do
    if record.questID == combatQuest and record.state == "objectivesMet" then ownCompletion = record end
end
Check(ownCompletion and ownCompletion.encounter, "the local quest and fight evidence survive deletion")

T.Section("a hand-in can recover from chat lockdown and a rejected report")
ns.SetSetting("shareWithParty", true)
ns.SetSetting("keepRoute", false)
mock.SetUnit("party2", nil)
Party(true)
mock.RunTimers()
local recoveryQuest = quest + 40
local recoveryAt = mock.now + 1
mock.now, restricted, count = recoveryAt, true, #sent
mock.fire("QUEST_TURNED_IN", recoveryQuest, 100, 0)
Eq(#sent, count, "the hand-in is recorded without talking through lockdown")
mock.now = recoveryAt + 4
mock.RunTimers()
Eq(#sent, count, "a timer during combat still respects lockdown")
mock.now, restricted = recoveryAt + 5, false
mock.fire("PLAYER_REGEN_ENABLED")
local pendingTimers = mock.timers
mock.timers = {}
for _, timer in ipairs(pendingTimers) do
    if timer.delay == 0.3 then timer.fn() else mock.timers[#mock.timers + 1] = timer end
end
local recoveredRequest = sent[count + 1]
local recoveredToken = recoveredRequest and recoveredRequest[2]:match("^Q|(%d+)$")
Check(recoveredToken, "reopening chat offers the deferred hand-in")
Eq(recoveredRequest[3], "PARTY", "the recovery request carries only a party token")
failNext = "D"
Receive("A|" .. recoveredToken)
Eq(#sent, count + 1, "a rejected private report leaves the peer eligible for a retry")
mock.now = recoveryAt + 8
mock.RunTimers()
Eq(#sent, count + 2, "one retry starts a new exchange for the undelivered report")
local retryToken = assert(sent[#sent][2]:match("^Q|(%d+)$"))
Check(retryToken ~= recoveredToken, "the retry uses a fresh token older peers can answer")
Receive("A|" .. retryToken)
Eq(sent[#sent][2], ("D|%s|%d|%d|0"):format(retryToken, recoveryQuest, recoveryAt),
    "recovery sends the observed quest and its original time privately")
count = #sent
Receive("A|" .. recoveredToken)
Receive("A|" .. retryToken)
mock.RunTimers()
Eq(#sent, count, "after the report is sent there is no further traffic for that peer")

T.Section("a failed send gets one timed retry and a departed party gets none")
mock.now, failNext, count = recoveryAt + 20, "Q", #sent
mock.fire("QUEST_TURNED_IN", recoveryQuest + 1, 100, 0)
Eq(#sent, count, "the first send was rejected locally")
mock.now = mock.now + 4
mock.RunTimers()
Eq(#sent, count + 1, "a failed local send is retried without another game event")
Check(sent[count + 1] and sent[count + 1][2]:match("^Q|%d+$"), "retry still only sends a bare token")

mock.now, restricted, count = recoveryAt + 40, true, #sent
mock.fire("QUEST_TURNED_IN", recoveryQuest + 2, 100, 0)
mock.groupSize = 0
mock.SetUnit("party1", nil)
mock.fire("GROUP_ROSTER_UPDATE")
Party(true)
mock.now, restricted = mock.now + 4, false
mock.fire("PLAYER_REGEN_ENABLED")
mock.RunTimers()
Eq(#sent, count, "leaving and rejoining cancels deferred offers even with the same companion")

mock.now, restricted = recoveryAt + 60, true
mock.fire("QUEST_TURNED_IN", recoveryQuest + 3, 100, 0)
ns.SetSetting("shareWithParty", false)
ns.SetSetting("shareWithParty", true)
mock.now, restricted = mock.now + 4, false
mock.fire("PLAYER_REGEN_ENABLED")
mock.RunTimers()
Eq(#sent, count, "opting out discards the queued report even if sharing comes back on")

mock.now, restricted = recoveryAt + 80, true
mock.fire("QUEST_TURNED_IN", recoveryQuest + 4, 100, 0)
mock.now, restricted = mock.now + 91, false
mock.fire("PLAYER_REGEN_ENABLED")
mock.RunTimers()
Eq(#sent, count, "a report expires before recovery after a long restriction")

mock.now, restricted = recoveryAt + 190, true
mock.fire("QUEST_TURNED_IN", recoveryQuest + 5, 100, 0)
mock.now = mock.now + 4
mock.RunTimers()
Eq(#sent, count, "the first retry does not send while chat is still locked")
mock.now, restricted = mock.now + 4, false
mock.RunTimers()
Eq(#sent, count + 1, "the offer recovers when chat unlocks without a combat event")
Check(sent[count + 1] and sent[count + 1][2]:match("^Q|%d+$"), "unlock starts the usual token exchange")

T.Section("duplicate and reordered traffic does not repeat a peer report")
local peerBefore = PartyTotals().peerHandIns or 0
count = #sent
Receive("Q|91", "PARTY")
Receive("Q|91", "PARTY")
Eq(#sent, count + 1, "immediate duplicates receive no additional grant")
mock.now = mock.now + 4
Receive("Q|92", "PARTY")
Eq(#sent, count + 2, "a fresh request gets its own grant")
local payload = ("|%d|%d|0"):format(recoveryQuest, mock.now)
Receive("D|92" .. payload)
Receive("D|91" .. payload)
Receive("D|92" .. payload)
Eq(PartyTotals().peerHandIns, peerBefore + 1, "duplicate reports count once across valid grants")

T.Section("a granted report survives a restriction on outgoing traffic")
mock.now = mock.now + 3
Receive("Q|93", "PARTY")
Eq(sent[#sent][2], "A|93", "the grant is sent before outgoing chat locks")
count = #sent
restricted = true
Receive(("D|93|%d|%d|0"):format(recoveryQuest + 1, mock.now))
Receive("Q|94", "PARTY")
Eq(PartyTotals().peerHandIns, peerBefore + 2, "an already granted report can still be received")
Eq(#sent, count, "no new grant is sent while outgoing chat is restricted")

T.Section("the friend opt-out stops both exchanges even while grouped and party sharing is on")
do
    restricted = false
    ns.SetSetting("keepRoute", true)
    mock.now = mock.now + 100
    mock.SetUnit("party1", T.F.Like(T.F.FRIEND, { name = { "Alda", "Reed" }, visible = true }))
    mock.fire("GROUP_ROSTER_UPDATE")
    _G.C_FriendList = { IsFriend = function(guid) return guid == T.F.FRIEND.guid end }
    local function FinishObjectives(id)
        mock.quests = { { questID = id, title = "Oil for a Friend", objectives = { Objective(1) } } }
        ns.Fire("SD_WORLD_SETTLED")
        mock.RunTimers()
        mock.now = mock.now + 1
        mock.quests[1].objectives[1] = Objective(2)
        mock.fire("QUEST_LOG_UPDATE")
        mock.RunTimers()
    end
    local function LastOffer(prefix)
        Eq(sent[#sent][1], prefix, "the expected exchange starts while sharing is on")
        return assert(sent[#sent][2]:match("^Q|(%d+)$"))
    end
    local firstQuest = quest + 50
    mock.fire("QUEST_TURNED_IN", firstQuest, 100, 0)
    local handInOffer = LastOffer("SDQuest1")
    FinishObjectives(firstQuest + 1)
    local objectiveOffer = LastOffer(objectivePrefix)
    Receive("Q|501", "PARTY")
    Eq(sent[#sent][2], "A|501", "the friend's hand-in is granted before opting out")
    ObjectiveMessage("Q|502", "PARTY")
    Eq(sent[#sent][2], "A|502", "the friend's objective report is granted before opting out")
    local objectivesBefore = #ObjectiveEvidence()
    local function FriendHandIns()
        return ns.Relationships.PartyActivity(T.F.FRIEND.guid, ns.ownGUID).peerHandIns
    end
    local handInsBefore = FriendHandIns()
    local handInReport = ("D|501|%d|%d|%d"):format(firstQuest, mock.now, map)
    local objectiveReport = ("D|502|%d|%d|%d"):format(firstQuest + 1, mock.now, map)

    ns.SetSetting("shareWithFriends", false)
    count = #sent
    Receive("A|" .. handInOffer)
    ObjectiveMessage("A|" .. objectiveOffer)
    Receive(handInReport)
    ObjectiveMessage(objectiveReport)
    Receive("Q|503", "PARTY")
    ObjectiveMessage("Q|504", "PARTY")
    mock.fire("QUEST_TURNED_IN", firstQuest + 2, 100, 0)
    FinishObjectives(firstQuest + 3)
    Eq(#sent, count, "neither exchange sends offers, grants, or reports while paused")
    Eq(FriendHandIns(), handInsBefore, "no hand-in arrives while paused")
    Eq(#ObjectiveEvidence(), objectivesBefore, "no joint objective report arrives while paused")

    ns.SetSetting("shareWithFriends", true)
    Receive("A|" .. handInOffer)
    ObjectiveMessage("A|" .. objectiveOffer)
    Receive(handInReport)
    ObjectiveMessage(objectiveReport)
    Eq(#sent, count, "re-enabling cannot revive old offers")
    Eq(FriendHandIns(), handInsBefore, "re-enabling cannot revive old hand-in grants")
    Eq(#ObjectiveEvidence(), objectivesBefore, "re-enabling cannot revive old objective grants")
    mock.fire("QUEST_TURNED_IN", firstQuest + 4, 100, 0)
    LastOffer("SDQuest1")
    FinishObjectives(firstQuest + 5)
    LastOffer(objectivePrefix)
    ns.SetSetting("shareWithParty", false)
    mock.groupSize = 3
    mock.SetUnit("party2", T.F.PUG)
    mock.fire("GROUP_ROSTER_UPDATE")
    _G.C_FriendList = {
        IsFriend = function() return false end,
        GetNumFriends = function() return 1 end,
        GetFriendInfoByIndex = function() return { guid = T.F.FRIEND.guid } end,
    }
    count = #sent
    mock.now = mock.now + 5
    mock.fire("QUEST_TURNED_IN", firstQuest + 6, 100, 0)
    Eq(#sent, count + 1, "only one audience in a mixed party is offered the hand-in")
    Eq(sent[#sent][3], "WHISPER", "an offer is not broadcast to the opted-out audience")
    Eq(sent[#sent][4], sender, "only the friend is offered sharing")
    Receive("Q|505", "WHISPER")
    Eq(sent[#sent][2], "A|505", "the recipient accepts a private request from an eligible friend")
    Receive(("D|505|%d|%d|%d"):format(firstQuest + 6, mock.now, map))
    Eq(FriendHandIns(), handInsBefore + 1, "the listed friend's hand-in is recorded")
    _G.C_FriendList = nil
end
