-- Arrival stories drawn from the owner's saved diary. These are read at
-- the point of use, so missing data and later edits cannot pin a guess.
local _, ns = ...
local Upgrades, Journey = ns.Upgrades, ns.Journey
local Bridge, Dungeons = ns.QuestieBridge, ns.Dungeons

local function QuestRead(method, questID)
    if type(method) ~= "function" then return end
    local ok, value = pcall(method, questID)
    if ok then return ns.Plain(value) end
end

local function Recorded(rec)
    return rec and not (rec.custom or rec.customOf or rec.inserted)
end

local function Arrival(rec)
    return Recorded(rec) and type(rec.found) == "number" and rec.found > 0
        and type(rec.t) == "number" and rec.found <= rec.t
end

-- The client can settle the received item and dispatch the turn-in on
-- either side of a clock tick. Once two different eligible quests fit,
-- timing alone cannot name which supplied the reward.
local QUEST_RECEIPT_SLACK = 2
local function QuestTurnIn(j, eligible, receivedAt)
    local match, distance
    local function Consider(quest)
        if not eligible[quest.questID] or not (type(quest.t) == "number" and quest.t > 0 and quest.t < math.huge) then
            return true
        end
        local gap = math.abs(receivedAt - quest.t)
        if gap > QUEST_RECEIPT_SLACK then return true end
        if not Recorded(quest) or (match and match.questID ~= quest.questID) then return false end
        if not match or gap < distance or (gap == distance and not match.title and quest.title) then
            match, distance = quest, gap
        end
        return true
    end
    for _, finale in ipairs(j.finales or {}) do
        if not Consider(finale) then return nil, false end
    end
    for _, episode in ipairs(j.questEpisodes or {}) do
        if episode.state == "turnedIn" and not Consider(episode) then return nil, false end
    end
    return match, true
end

local function MatchQuest(j, rec, itemID)
    local quests, exclusive = Bridge.RewardSources(itemID)
    if not quests then return end
    local eligible, single, count = {}, nil, 0
    for _, id in pairs(quests) do
        if type(id) ~= "number" or id <= 0 or id % 1 ~= 0 then return end
        if not eligible[id] then eligible[id], single, count = true, id, count + 1 end
    end

    local exact, unambiguous = QuestTurnIn(j, eligible, rec.found)
    if not unambiguous then return end
    local questID = exact and exact.questID or (count == 1 and single)
    if not questID then return end
    local api = C_QuestLog or {}
    local done = QuestRead(api.IsQuestFlaggedCompleted, questID) == true
    if not exact and not done then return end
    local title = exact and exact.title or QuestRead(api.GetTitleForQuestID, questID)
    if type(title) ~= "string" or title == "" then title = Bridge.QuestName(questID) end
    if not title and not exact then return end
    local sole
    if count == 1 and exclusive and done then
        local gameRepeatable = QuestRead(api.IsRepeatableQuest, questID)
        local databaseRepeatable = Bridge.RepeatableQuest(questID)
        sole = gameRepeatable ~= true and databaseRepeatable ~= true
            and (gameRepeatable == false or databaseRepeatable == false)
    end
    return { kind = "quest", time = rec.found, title = title, inferred = not exact }, sole
end

-- A table identifies a possible boss. A nearby recorded kill in the
-- same run is needed to connect that boss to this receipt.
local function LootBoss(visit, itemID, at)
    local boss = Dungeons.LootBoss(visit.instanceID, itemID, true)
    if not boss or Dungeons.IsTrash(boss) then return end
    for _, pull in ipairs(visit.pulls or {}) do
        local killed = pull.confirmedAt or pull.stop
        if pull.killed == true and not pull.secret and type(killed) == "number"
            and killed <= at and at - killed <= 90
            and ((boss.id and pull.id == boss.id) or pull.name == boss.name) then return pull.name or boss.name end
    end
end

local function DungeonLoot(rec, key, itemID)
    local owner = ns.ownGUID
    if not (owner and rec.soloOrigin == true) then return end
    local visit
    for _, run in pairs(ns.history.instances or {}) do
        if run.me == owner then
            for _, loot in ipairs(run.loot or {}) do
                if loot.guid == owner and loot.time == rec.found and Upgrades.Key(loot.item) == key then
                    if visit then return end
                    visit = run
                end
            end
        end
    end
    if not (visit and visit.name) then return end
    local wins = 0
    for _, roll in ipairs(visit.rolls or {}) do
        if roll.winner == owner and type(roll.time) == "number"
            and roll.time <= rec.found and rec.found - roll.time <= 60
            and Upgrades.Key(roll.item) == key then wins = wins + 1 end
    end
    return { kind = "dungeon", time = rec.found, title = visit.name, instanceID = visit.instanceID, won = wins == 1,
        boss = LootBoss(visit, itemID, rec.found) }
end

function Upgrades.Provenance(j, rec)
    if not (j and j == Journey.Mine() and not j.test and Arrival(rec)) then return end
    local key, itemID = Upgrades.Key(rec.link)
    if not itemID then return end
    if rec.from == "quest" then
        local source = MatchQuest(j, rec, itemID)
        -- Older capture classified some arrivals by the open reward
        -- window. Without a matching reward and turn-in, keep that hint.
        return source or { kind = "quest", time = rec.found, inferred = true }
    end
    if rec.from ~= "loot" then return end
    local source = DungeonLoot(rec, key, itemID)
    if source then return source end
    local segment = Journey.At(j, rec.found)
    if not (segment and (segment.kind == "stop" or segment.kind == "road" or segment.kind == "dungeon")) then return end
    local place = segment.subZone or segment.name
    local title = place or ns.MapName(segment.mapID)
    if title then return { kind = "loot", time = rec.found, title = title,
        mapID = not place and segment.mapID or nil, inferred = rec.soloOrigin ~= true } end
end

-- A single visible old entry for an item design. Any competing entry
-- or known physical identity disqualifies this contextual match.
function Upgrades.LegacyDiaryEntry(j, key)
    if not (j and j == Journey.Mine() and not j.test and key) then return end
    local now = ns.Now()
    local match
    for _, rec in ipairs(Upgrades.List(j)) do
        if (rec.key or Upgrades.Key(rec.link)) == key then
            if match or not Recorded(rec) or not (type(rec.t) == "number" and rec.t > 0 and rec.t <= now)
                or rec.itemGUID or rec.confirmedCopy then return end
            match = rec
        end
    end
    return match
end

-- A bind-on-pickup item checked by the tooltip may reuse a historical
-- match only when it came from a single, completed, one-time quest and the
-- diary recorded the matching turn-in.
function Upgrades.LegacyQuestCopy(j, key, itemID)
    local match = itemID and Upgrades.LegacyDiaryEntry(j, key)
    if not (Arrival(match) and match.from == "quest" and match.soloOrigin == true) then return end
    local source, sole = MatchQuest(j, match, itemID)
    if source and sole and not source.inferred then return match, source end
end

-- A player's confirmation is saved apart from captured identity so the
-- original history can still distinguish an observed copy from a link.
function Upgrades.LegacyRecord(j, rec)
    if not (j and j == Journey.Mine() and not j.test and Recorded(rec) and not rec.itemGUID
        and type(rec.t) == "number" and rec.t > 0 and Upgrades.Key(rec.link)) then return false end
    for _, item in ipairs(Upgrades.List(j)) do
        if item == rec then return true end
    end
    return false
end

function Upgrades.LinkableCopy(j, rec)
    if ns.dbReadOnly or not Upgrades.LegacyRecord(j, rec) or rec.confirmedCopy then return end
    local guid = Upgrades.UniqueEquippedCopy(Upgrades.Key(rec.link))
    if not guid then return end
    for _, item in ipairs(Upgrades.List(j)) do
        if item.itemGUID == guid or item.confirmedCopy == guid then return end
    end
    return guid
end

function Upgrades.LinkLegacyCopy(j, rec, guid)
    if not guid or Upgrades.LinkableCopy(j, rec) ~= guid then return false end
    rec.confirmedCopy = guid
    Journey.Touch()
    return true
end

function Upgrades.UnlinkLegacyCopy(j, rec)
    if ns.dbReadOnly or not Upgrades.LegacyRecord(j, rec) or not rec.confirmedCopy then return false end
    rec.confirmedCopy = nil
    Journey.Touch()
    return true
end
