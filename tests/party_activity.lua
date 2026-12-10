local T = ...
local mock, F, Eq, Check = T.mock, T.F, T.Eq, T.Check
local ns = T.Boot()
local companion, remote = F.STRANGER.guid, F.PUG.guid
local at = mock.now
ns._test.SettleGroup()

local function Party(near, far)
    mock.groupSize = near and (far and 3 or 2) or 0
    mock.SetUnit("party1", near and F.STRANGER or nil)
    mock.SetUnit("party2", far)
    mock.fire("GROUP_ROSTER_UPDATE")
end

local function Kill(spawn, actor)
    local victim = ("Creature-0-1-2-3-123-%d"):format(spawn)
    mock.fire("PARTY_KILL", actor or ns.ownGUID, victim)
    return victim
end

local function Totals(guid, owner)
    return ns.Relationships.PartyActivity(guid or companion, owner or ns.ownGUID)
end

T.Section("readable party kills count once per creature and stay with their companions")
Kill(1)
Party(true, T.F.Like(F.PUG, { visible = false }))
Kill(1) -- A duplicate after grouping cannot change who was present.
Kill(2)
Kill(2)
Kill(3, companion) -- The party landed the kill even without a target token on its corpse.
Kill(4, remote)
Kill(5, F.GARRICK.guid)
mock.fire("PARTY_KILL", ns.ownGUID, mock.secret("Creature-0-1-2-3-123-6"))
mock.fire("PARTY_KILL", ns.ownGUID, F.GARRICK.guid)
mock.SetUnit("partypet1", { guid = "Pet-0-1-2-3-123-6" })
Kill(6, "Pet-0-1-2-3-123-6")
mock.now = at + T.DAY
Kill(7)
Eq(Totals().kills, 4, "only distinct, readable kills credited to the nearby party count")
Eq(Totals(remote).kills, 0, "a faraway member is not credited")
Eq(Totals(companion, F.GARRICK.guid).kills, 0, "a different diary owner receives no credit")
local days = 0
for _, row in ipairs(ns.Interactions.For(companion)) do
    if row.type == "group_kills" then days = days + 1 end
end
Eq(days, 2, "kills use one retained row per companion per day")

T.Section("quest hand-ins and dungeon wins use separate evidence")
mock.fire("QUEST_TURNED_IN", 214, 0, 0)
mock.fire("QUEST_TURNED_IN", 214, 0, 0)
mock.now = mock.now + 8
mock.fire("QUEST_TURNED_IN", 214, 0, 0)
Party(false)
mock.fire("QUEST_TURNED_IN", 215, 0, 0)
Eq(Totals().handIns, 2, "duplicate events collapse while later repeatable hand-ins count")
Eq(Totals().peerHandIns, 0, "grouping alone does not prove the companion handed it in")

Party(true, T.F.Like(F.PUG, { visible = false }))
mock.inInstance = true
mock.fire("ZONE_CHANGED_NEW_AREA")
mock.fire("ENCOUNTER_START", 104, "A Test Overseer")
mock.now = mock.now + 180
mock.fire("ENCOUNTER_END", 104, "A Test Overseer", 1, 5, 1)
mock.fire("QUEST_TURNED_IN", 215, 0, 0)
mock.inInstance = false
mock.fire("ZONE_CHANGED_NEW_AREA")
Check(ns.Instances.Close(mock.now), "the dungeon visit was retained")
Eq(Totals().dungeonVisits, 1, "the successful fight proves the party shared this dungeon visit")
Eq(Totals(remote).dungeonVisits, 0, "a remote roster member did not share the encounter")
Eq(Totals().handIns, 3, "a readable dungeon hand-in counts alongside outdoor hand-ins")

T.Section("the companion's normal page draws the retained total")
ns.Diary.Add(companion, { quiet = true })
ns.Diary.Add(remote, { quiet = true })
ns.SetSetting("shareWithParty", true)
ns.UI.ShowJournal(companion, "people")
local clippings = AdventurersDiaryJournalFrame.profile.clippings
local strip = clippings.party
Check(strip and strip:IsShown(), "the party activity strip is visible")
Eq(strip:Heading(), "Together", "the statistics use the companion heading")
local function ActivityWords()
    local lines = {}
    for _, line in ipairs(strip:WhatLines()) do lines[#lines + 1] = line:GetText() end
    return table.concat(lines, "\n")
end
local words = ActivityWords()
Check(words:find("4 creatures killed", 1, true), "the creature count is visible")
Check(words:find("3 quests I handed in while we were grouped", 1, true), "the local hand-in count is visible")
Check(words:find("No quest hand-ins shared by " .. ns.Characters.FullName(companion) .. " yet", 1, true),
    "missing reports are explained without counting them as zero")
Check(words:find("1 dungeon run where we defeated a boss", 1, true), "the supported dungeon count is visible")
ns.SetSetting("shareWithParty", false)
ns.UI.RefreshJournal()
Check(ActivityWords():find("Quest hand-in sharing is off", 1, true), "the status updates when sharing is disabled")
ns.SetSetting("shareWithParty", true)
ns.UI.RefreshJournal()
_G.C_FriendList = { IsFriend = function(guid) return guid == companion end }
ns.SetSetting("shareWithFriends", false)
ns.UI.RefreshJournal()
Check(ActivityWords():find("Quest hand-in sharing is off", 1, true), "a friend uses their own audience")
ns.SetSetting("shareWithFriends", true)
ns.UI.RefreshJournal()
Check(ActivityWords():find("No quest hand-ins shared", 1, true), "resuming restores the active sharing status")
ns.SetSetting("shareWithParty", false)
local friendRows = { { guid = F.GARRICK.guid, name = ns.Characters.FullName(companion) } }
_G.C_FriendList = {
    IsFriend = function() return false end,
    GetNumFriends = function() return #friendRows end,
    GetFriendInfoByIndex = function(index) return friendRows[index] end,
}
ns.UI.RefreshJournal()
Check(ActivityWords():find("Quest hand-in sharing is off", 1, true), "a matching name alone gives no permission")
friendRows[2] = { guid = companion }
ns.UI.RefreshJournal()
Check(ActivityWords():find("No quest hand-ins shared", 1, true), "an exact friend-list entry enables sharing on the People page")
ns.SetSetting("shareWithParty", true)
ns.SetSetting("shareWithFriends", false)
ns.UI.RefreshJournal()
Check(ActivityWords():find("Quest hand-in sharing is off", 1, true), "a listed friend cannot fall back to party consent")
ns.SetSetting("shareWithFriends", true)
local x, y, w, h = unpack(strip.box)
Check(x + w <= clippings.frame:GetWidth() and y + h <= clippings.frame:GetHeight()
    and y > clippings.note.box[2] + clippings.note.box[4], "the strip fits below the note within the page")
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
local focus = ns.UI.Pad.Scope("people").focus
local target
for _, item in ipairs(focus.groups.page.items) do
    if item.strip == strip then target = item end
end
Check(target and focus:Focus(target.key, "page"), "the controller can move to the activity strip")
Eq(focus:Current().strip, strip, "the focused strip is the companion's party tally")

ns.UI.ShowJournal(remote, "people")
Check(strip:IsShown() and strip:WhatLines()[1]:GetText() == "3 quests I handed in while we were grouped",
    "a companion out of sight still gets hand-in stats while grouped")
ns.Characters.Observe(F.GARRICK.guid, { first = "Garrick" })
ns.Diary.Add(F.GARRICK.guid, { quiet = true })
ns.UI.ShowJournal(F.GARRICK.guid, "people")
Check(not strip:IsShown(), "switching to someone without recorded activity hides the strip")

T.Section("an open companion page refreshes after the party's next kill")
ns.UI.ShowJournal(companion, "people")
Kill(8)
mock.RunTimers()
Eq(strip:WhatLines()[1]:GetText(), "5 creatures killed", "the open page shows the updated total")

T.Section("restoring and forgetting use standard diary retention")
local journey = ns.Journey.Begin(ns.ownGUID, at, 8)
ns.ChapterEvidence.Append(journey, { kind = "partyQuestHandIn", guid = companion, me = ns.ownGUID,
    t = at + T.DAY, peerAt = at + T.DAY + 1, questID = 214, nearby = true, joint = true }, {})
for i = 1, 385 do
    ns.ChapterEvidence.Append(journey, { kind = "dialogue", npcID = i, t = mock.now + i }, {})
end
Eq(Totals().peerHandIns, 1, "older joint evidence contributes the companion's hand-in")
Eq(Totals().sharedQuests, 1, "ordinary chapter evidence does not evict a saved companion's shared quest")
ns.SaveDB()
mock.fire("ADDON_LOADED", ns.addonName)
mock.fire("PLAYER_LOGIN")
Party(true)
Kill(8)
Eq(Totals().kills, 5, "a duplicate after reload remains the same kill")
ns.Characters.Forget(companion)
Eq(Totals().kills, 0, "forgetting the companion removes their recorded kills")
Eq(Totals().handIns, 0, "forgetting also erases their hand-in attribution")
Eq(Totals().peerHandIns, 0, "forgetting removes retained hand-in reports")
Eq(Totals().sharedQuests, 0, "forgetting removes retained shared quest evidence")
Eq(Totals().dungeonVisits, 0, "forgetting removes their dungeon attribution")
