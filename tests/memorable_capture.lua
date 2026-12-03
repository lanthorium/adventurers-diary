local T = ...
local mock, Eq, Check, Section = T.mock, T.Eq, T.Check, T.Section

AdventurersDiaryCharDB = { schema = 2, settings = { toasts = false, nearbyToasts = false } }
local ns = T.Boot()
local Memory, Journey = ns.Memorable, ns.Journey
local notices = {}
ns.On("SD_MEMORY_COMMITTED", function(_, notice) notices[#notices + 1] = notice end)

local function Item(slot, id, name, quality, metadata)
    mock.bags[0][slot] = { link = ("|Hitem:%d|h[%s]|h"):format(id, name), quality = quality }
    mock.itemInfo[id] = metadata
end
local function Skill(slot, name, rank, max, line)
    mock.professions[slot] = { name = name, rank = rank, max = max, line = line }
end
local gear = { classID = 4, subclassID = 2, equipLoc = "INVTYPE_SHOULDER" }
local function Advance(seconds)
    mock.now = mock.now + seconds
    mock.RunTimers()
end

Section("initial preferences and baselines")
Eq(ns.Setting("memorableEntries"), false, "two explicit reunion opt-outs carry over")
Eq(ns.Setting("memorableReadTime"), 7, "the default time")
Item(1, 103, "Old blue clasp", 3, gear)
Skill(1, "Mining", 300, 300, 186)
mock.fire("PLAYER_ENTERING_WORLD")
Advance(3)
local journal = Journey.Mine()
Eq(journal.firsts.rare, false, "existing gear becomes a baseline")
Eq(#notices, 0, "login did not qualify previously owned gear or capped skill")
Eq(journal.skillCaps, nil, "holding the cap created no record")
ns.SetSetting("memorableEntries", true)

Section("backwards equipment and material remain in the diary without a notice")
Item(2, 102, "New green shoulders", 2, gear)
mock.fire("BAG_UPDATE_DELAYED")
Check(journal.firsts.uncommon, "original generic milestone is still kept")
Eq(#notices, 0, "lower gear after the baseline stayed quiet")
Item(3, 106, "Epic crafting thread", 4, { classID = 7, subclassID = 5, equipLoc = "" })
mock.fire("BAG_UPDATE_DELAYED")
Check(journal.firsts.epic, "material still consumes the generic epic first")
Eq(#notices, 0, "material remained quiet")
Item(4, 104, "Epic armor", 4, gear)
mock.fire("BAG_UPDATE_DELAYED")
Eq(#notices, 0, "later gear did not reinterpret the generic material first")

Section("late metadata and a genuine equipment first")
journal.firsts.epic = nil
Item(3, 105, "A new epic", 4)
local instant = C_Item.GetItemInfoInstant
C_Item.GetItemInfoInstant = function(id)
    if id == 105 and not mock.itemInfo[id] then return nil end
    return instant(id)
end
mock.bags[0][4] = nil
mock.fire("BAG_UPDATE_DELAYED")
Check(journal.firsts.epic, "occurrence saved before metadata arrival")
Eq(#notices, 0, "unknown metadata deferred consideration")
mock.itemInfo[105] = gear
mock.fire("ITEM_DATA_LOAD_RESULT", 105, true)
mock.fire("ITEM_DATA_LOAD_RESULT", 105, true)
C_Item.GetItemInfoInstant = instant
Eq(#notices, 1, "late metadata produced one claim")
Eq(Memory.Resolve(notices[1]).context, "A new epic", "reference opens the saved item")
Eq(notices[1].occurredAt, journal.firsts.epic.t, "claim kept the original capture time")

Section("mastery after a live skill-up and curated quest chapter")
Skill(2, "First Aid", 299, 300, 129)
mock.fire("SKILL_LINES_CHANGED")
Advance(1)
Skill(2, "First Aid", 300, 300, 129)
mock.fire("CHAT_MSG_SKILL")
mock.fire("SKILL_LINES_CHANGED")
Advance(1)
Eq(#notices, 2, "reaching 300 live claimed once")
Eq(Memory.Resolve(notices[2]).title, "Mastery in First Aid", "saved profession and cap are resolvable")
mock.fire("QUEST_TURNED_IN", 55)
Eq(#notices, 2, "a finale with no observed opening stayed quiet")
mock.fire("QUEST_ACCEPTED", 40)
mock.fire("QUEST_TURNED_IN", 46)
mock.fire("QUEST_TURNED_IN", 59)
Eq(#notices, 3, "shared quest branches give one chapter")
Eq(Memory.Resolve(notices[3]).context, "Bounty on Murlocs", "explicit curated finale named")
mock.fire("SKILL_LINES_CHANGED")
Advance(1)
Eq(#notices, 3, "still being at 300 remained quiet")

Section("routine captures do not claim notices")
for i = 1, 100 do
    if i % 4 == 0 then
        mock.fire("QUEST_TURNED_IN", 190000 + i)
    elseif i % 4 == 1 then
        mock.fire("BAG_UPDATE_DELAYED")
    elseif i % 4 == 2 then
        ns.Fire("SD_FIGHT_SURVIVED", { t = mock.now, seconds = 15, pressure = 0.99 })
    else
        ns.Fire("SD_TRADE_COMPLETED", T.F.STRANGER.guid, {})
    end
end
Eq(#notices, 3, "100 ordinary and inferred events did not claim anything")

Section("an inferred kill or a missed start never qualifies")
mock.inInstance, mock.instanceID, mock.instanceName = true, 36, "Deadmines"
ns._test.InstancesCheck()
local visit = ns.Instances.Current()
visit.bossesKilled[1] = "Edwin VanCleef"
visit.inferred = { ["Edwin VanCleef"] = true }
Eq(#notices, 3, "loot inference created no claim")
mock.fire("ENCOUNTER_END", 2747, "Edwin VanCleef", 1, 5, 1)
Eq(#notices, 3, "explicit end without a matching live start stayed quiet")
Advance(10)
mock.fire("ENCOUNTER_START", 2746, "Mr. Smite")
mock.fire("ENCOUNTER_END", 2746, "Mr. Smite", 1, 5, 1)
Eq(#notices, 3, "an intermediate kill stayed quiet")
Advance(10)
mock.fire("ENCOUNTER_START", 2747, "Edwin VanCleef")
Advance(2)
mock.fire("ENCOUNTER_END", 2747, "Edwin VanCleef", 1, 5, 1)
mock.fire("BOSS_KILL", 2747, "Edwin VanCleef")
Eq(#notices, 4, "paired encounter events claimed one finale")
local boss = visit.pulls[#visit.pulls]
Eq(boss.memorableID, notices[4].ref.recordID, "stable identity on the live pull")
table.insert(visit.pulls, 1, { name = "Another boss" })
Eq(Memory.Resolve(notices[4]).record, boss, "pull list position is not its identity")
Eq(boss.confirmation, "ENCOUNTER_END", "first explicit confirmation is kept")
Check(boss.startObserved, "matching live start is kept")
Eq(Memory.Resolve(notices[4]).visitID, visit.id, "exact saved visit")
ns.Instances.Remove(visit.id)
Eq(Memory.Resolve(notices[4]), nil, "deleted visit immediately loses its destination")

Section("disabled presentation still captures; failures do not roll back capture")
ns.SetSetting("memorableEntries", false)
ns.On("SD_MEMORY_COMMITTED", function() error("fixture presentation failure") end)
mock.fire("QUEST_ACCEPTED", 66)
mock.fire("QUEST_TURNED_IN", 98)
Eq(#notices, 5, "the claim and capture are independent of UI state")
Eq(Memory.Resolve(notices[5]).context, "The Legend of Stalvan", "saved record remains after a UI error")
ns.SetSetting("memorableEntries", true)
Eq(#notices, 5, "reenabling does not republish historical claims")

Section("shared diary claims belong to the character who made the record")
local other = T.F.GARRICK.guid
local owner = ns.ownGUID
local record = { [owner] = {}, [other] = {} }
Memory.Register("fixture-shared", {
    resolve = function(guid, ref)
        if record[guid] and ref == "same-id" then return { title = guid, context = "Fixture", record = record[guid] } end
    end,
    qualify = function() return { key = "same-id", family = "permanent", ttl = 300 } end,
})
local function Claim(guid, claimedRecord)
    return Memory.Commit("fixture-shared", {
        ownerGUID = guid, ref = "same-id", occurredAt = mock.now, live = true, record = claimedRecord or record[guid],
    })
end
Check(not Claim(owner, {}), "a reconstruction does not prove a saved record")
local ok, first = Claim(owner)
Check(ok, "first owner may claim")
Check(not Claim(other), "active character cannot claim as another")
ns.ownGUID = other
local secondOK, second = Claim(other)
Check(secondOK, "second character may claim the same semantic ID")
Eq(Memory.Resolve(first).title, owner, "first ref uses its own record")
Eq(Memory.Resolve(second).title, other, "second ref uses its own record")
ns.ownGUID = owner
Check(not Claim(owner), "per-owner receipt consumes duplicates")
