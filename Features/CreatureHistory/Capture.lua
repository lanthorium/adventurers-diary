-- Kills use PARTY_KILL's exact victim. Drops use the item's source GUID
-- and quantity from the open loot window, with independent corpse evidence.
local _, ns = ...
local History = ns.CreatureHistory

local FindUnit = ns.CreatureNames.UnitForGUID
local BOSS_UNITS = { "boss1", "boss2", "boss3", "boss4", "boss5" }
local LOOT_WINDOW, RECEIPT_TAIL = 120, 2
local slotTypes = Enum and Enum.LootSlotType or {}
local ITEM_SLOT, MONEY_SLOT = slotTypes.Item or LOOT_SLOT_ITEM, slotTypes.Money or LOOT_SLOT_MONEY
local bossUnits = setmetatable({}, { __mode = "k" })
local lootWindow, seenLines, personalKills = nil, {}, {}
local combat, deathLevels = nil, setmetatable({}, { __mode = "k" })
local function ResetLoot()
    lootWindow, personalKills = nil, {}
    combat, deathLevels = nil, setmetatable({}, { __mode = "k" })
end
ns.RegisterStore("creature loot window", ResetLoot)

local function Solo()
    return IsInGroup and ns.Plain(IsInGroup()) == false
end

local function Enabled()
    return ns.ownGUID and ns.db and not ns.dbReadOnly
end

local function Name(value)
    local plain = ns.Plain(value)
    if type(plain) == "string" and plain ~= "" and plain ~= UNKNOWNOBJECT then return plain end
end

local function Creature(npcID, unit)
    return {
        npcID = npcID,
        name = (unit and Name(UnitName(unit))) or ns.CreatureNames.Of(ns.Journey.Mine(), npcID)
            or (ns.QuestieBridge and ns.QuestieBridge.NpcName(npcID)),
        rank = unit and UnitClassification and ns.Plain(UnitClassification(unit)) or nil,
    }
end

function History.FromUnit(unit, guid)
    if not Enabled() or type(guid) ~= "string" or guid:sub(1, 9) ~= "Creature-" then return end
    local npcID = ns.NpcID(guid)
    if not npcID or npcID == 0 then return end
    local creature = Creature(npcID, unit)
    creature.name = creature.name or (History.Get(npcID) or {}).name
    if creature.name and creature.name ~= UNKNOWN then return creature end
end

-- A readable non-player note candidate, with a stable key for the picker.
function ns.UnitNoteCandidate(unit, guid, why)
    local creature = History.FromUnit(unit, guid)
    if not creature then return end
    return { creature = creature, name = creature.name, why = why,
        inDiary = History.Note(creature.npcID) ~= nil }, creature.npcID
end

local services = { MERCHANT_SHOW = "merchantVisit", TRAINER_SHOW = "trainerVisit" }
for event, kind in pairs(services) do
    ns.On(event, function()
        local journey = Enabled() and ns.Journey.Kept()
        if not journey then return end
        local npc = History.FromUnit("npc", ns.Plain(UnitGUID("npc")))
        if not npc then return end
        ns.ChapterEvidence.Append(journey, {
            kind = kind, npcID = npc.npcID, giver = npc.name, t = ns.Now(),
        }, ns.Where())
    end)
end

local function Observation(kind, time, where, source, items, visit, owner)
    return { kind = kind, time = time, zone = where.zone, mapID = where.mapID, subZone = where.subZone,
        visitID = visit and visit.id, source = source, loot = items, me = owner or ns.ownGUID }
end

local function PlayerLevel()
    return ns.JourneyID(UnitLevel and ns.Plain(UnitLevel("player")))
end

ns.On("PLAYER_REGEN_DISABLED", function()
    combat = nil
    if not Enabled() or not ns.Journey.Kept() or not Solo() or not IsInInstance or ns.Plain(IsInInstance()) ~= false
        or ns.Duelling() or ns.InBattleground() then return end
    local source = ns.Plain(UnitGUID("target"))
    if not ns.NpcID(source) or ns.Plain(UnitCanAttack("player", "target")) ~= true then return end
    local threat = UnitThreatSituation and ns.Plain(UnitThreatSituation("player", "target"))
    if type(threat) ~= "number" or threat <= 0 or not UnitIsUnit
        or ns.Plain(UnitIsUnit("targettarget", "player")) ~= true then return end
    local map = ns.Where().mapID
    if map then combat = { source = source, at = ns.Now(), map = map, owner = ns.ownGUID } end
end)

local function BreakCombat() combat = nil end
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "GROUP_ROSTER_UPDATE", "SD_DUEL_STARTED" }) do
    ns.On(event, BreakCombat)
end

ns.On("PARTY_KILL", function(_, attacker, victim)
    if not Enabled() then return end
    local rawAttacker = ns.Plain(attacker)
    local credit = ns.SafeGUID(rawAttacker)
    local mine = credit == ns.ownGUID or (rawAttacker and rawAttacker == ns.Plain(UnitGUID("pet")))
    local source = ns.Plain(victim)
    local npcID = ns.NpcID(source)
    if not npcID then return end
    local party = ns.Group.VisibleParty()
    local partyCredit = mine or (credit and party[credit] ~= nil)
    if not partyCredit and type(rawAttacker) == "string" and rawAttacker:match("^Pet%-") then
        for _, token in pairs(party) do
            if rawAttacker == ns.Plain(UnitGUID("partypet" .. token:sub(6))) then
                partyCredit = true
                break
            end
        end
    end
    local unit = FindUnit(source)
    if not partyCredit and not (credit and ns.Roster.Has(credit)
        and unit and ns.Plain(UnitIsVisible(unit)) == true) then return end
    local _, visit = ns.Instances.Inside()
    local now = ns.Now()
    local observation = Observation("kill", now, ns.Where(), source, nil, visit)
    observation.personal = mine and true or nil
    observation.partyKill = true
    observation.defeatedAt, observation.playerLevel = now, mine and PlayerLevel() or nil
    local row, firstSignal = History.Record(Creature(npcID, unit), observation)
    if combat then
        if source ~= combat.source or not mine or not Solo() or combat.map ~= observation.mapID
            or combat.owner ~= ns.ownGUID then
            combat = nil
        elseif firstSignal and row and now > combat.at then
            combat.row, combat.seconds = row, now - combat.at
        end
    end
    if firstSignal and mine and Solo() and row and not row.loot then
        for guid, kill in pairs(personalKills) do
            if now - kill.time > LOOT_WINDOW then personalKills[guid] = nil end
        end
        personalKills[source] = row
    end
    if firstSignal and partyCredit and next(party) then
        local day = ns.DayStart(now)
        for guid in pairs(party) do
            ns.Interactions.RecordPartyKill(guid, now, day)
            ns.Fire("SD_PARTY_ACTIVITY_CHANGED", guid)
        end
    end
end)

local function Sources(...)
    return { n = select("#", ...), ... }
end

-- Every slot must prove the same corpse. Known sources also spend their
-- first-window opportunity in a partial or mixed loot window.
local function SampleSource(sources, observed)
    local source
    local readable = sources.n > 0 and sources.n % 2 == 0
    for i = 1, sources.n, 2 do
        local guid = ns.Plain(sources[i])
        if ns.NpcID(guid) then
            observed[guid] = true
            source = guid
        else
            readable = false
        end
    end
    if readable and sources.n == 2 then return source, true end
    return nil, readable
end

local function WorldLoot(_, _, fromItem)
    lootWindow = nil
    if not Enabled() or ns.Plain(fromItem) == true or not (GetNumLootItems and GetLootSourceInfo and GetLootSlotLink) then return end
    local harvest = ns.Gathering.HarvestLootSource()
    if harvest == true then return end
    local now, count = ns.Now(), ns.Plain(GetNumLootItems())
    if type(count) ~= "number" or count < 1 then personalKills = {}; return end
    for line, at in pairs(seenLines) do
        if now - at > LOOT_WINDOW then seenLines[line] = nil end
    end
    local _, visit = ns.Instances.Inside()
    local checked, batches = {}, {}
    local grouped = not Solo()
    local window = { slots = {}, opened = now, grouped = grouped }
    local sample = not grouped and ns.Plain(fromItem) == false and { slots = {} } or nil
    local observed, unknownSource = {}, false

    local function Batch(source)
        if checked[source] ~= nil then return checked[source] end
        checked[source] = false
        local npcID = ns.NpcID(source)
        if not npcID or source == harvest then return end
        local unit = FindUnit(source)
        local dead = unit and ns.Plain(UnitIsDeadOrGhost(unit))
        if dead == false then return end
        if dead ~= true
            and not History.Corpse(npcID, source, now, visit and visit.id, ns.ownGUID) then return end
        local batch = { creature = Creature(npcID, unit), source = source, items = {}, byLink = {} }
        checked[source] = batch
        batches[#batches + 1] = batch
        return batch
    end

    for slot = 1, count do
        local rawLink = GetLootSlotLink(slot)
        local link = ns.Plain(rawLink)
        local slotType = GetLootSlotType and ns.Plain(GetLootSlotType(slot))
        local sources = Sources(GetLootSourceInfo(slot))
        local source, readable = SampleSource(sources, observed)
        if not readable then unknownSource = true end
        if ns.IsSecret(rawLink) or (ITEM_SLOT and slotType == ITEM_SLOT and not link) then window.unreadable = true end
        local id = type(link) == "string" and tonumber(link:match("|Hitem:(%d+)"))
        if id then
            local icon, quest, restrictedQuest
            if GetLootSlotInfo then
                local texture, _, _, _, _, _, isQuestItem = GetLootSlotInfo(slot)
                icon, quest = ns.Plain(texture), ns.Plain(isQuestItem) == true or nil
                restrictedQuest = ns.IsSecret(isQuestItem)
            end
            if not icon and C_Item and C_Item.GetItemIconByID then icon = ns.Plain(C_Item.GetItemIconByID(id)) end
            local itemSlot = { link = link, quest = quest }
            if restrictedQuest then sample = nil end
            window.slots[slot] = itemSlot
            for i = 1, sources.n, 2 do
                local source, quantity = ns.Plain(sources[i]), ns.Plain(sources[i + 1])
                if type(source) == "string" and type(quantity) == "number" and quantity > 0 then
                    local batch = Batch(source)
                    if sources.n == 2 then itemSlot.batch, itemSlot.count = batch, quantity end
                    if batch then
                        local item = batch.byLink[link]
                        if item then
                            item.count = item.count + quantity
                        else
                            item = { link = link, icon = icon, count = quantity }
                            batch.byLink[link] = item
                            batch.items[#batch.items + 1] = item
                        end
                    end
                end
            end
        end
        if sample then
            local itemSlot = window.slots[slot]
            local money = not link and MONEY_SLOT ~= nil and slotType == MONEY_SLOT
            if not source or source == harvest or (sample.source and sample.source ~= source)
                or not (money or (itemSlot and itemSlot.batch and itemSlot.count)) then
                sample = nil
            else
                sample.source = source
                sample.slots[slot] = itemSlot or {}
            end
        end
    end
    local kill = sample and personalKills[sample.source]
    if kill and now - kill.time <= LOOT_WINDOW then
        sample.kill, sample.npcID = kill, ns.NpcID(sample.source)
        window.sample = sample
    end
    for source in pairs(observed) do personalKills[source] = nil end
    if unknownSource then personalKills = {} end
    if #batches == 0 and not window.sample then return end
    local where = ns.Where()
    for _, batch in ipairs(batches) do
        batch.row = History.Record(batch.creature, Observation("loot", now, where, batch.source, batch.items, visit))
    end
    if not window.unreadable and ns.Plain(fromItem) == false then lootWindow = window end
end

ns.On("LOOT_OPENED", WorldLoot)
ns.On("LOOT_READY", function()
    if lootWindow and lootWindow.closed then lootWindow = nil end
end)

local function LiveLoot(now)
    local window = lootWindow
    if not Enabled() or not window then return end
    if now - window.opened > LOOT_WINDOW or (window.closed and now - window.closed > RECEIPT_TAIL) then
        lootWindow = nil
        return
    end
    return window
end

local function FinishSample(window)
    local sample = window and window.sample
    if not sample or not window.closed or not Solo() then return end
    local expected = {}
    for _, slot in ipairs(sample.slots) do
        if not slot.cleared then return end
        if slot.link then
            if not slot.used or slot.receipt.recipient ~= ns.ownGUID or slot.batch.row ~= sample.kill then return end
            expected[slot.link] = (expected[slot.link] or 0) + slot.count
        end
    end
    -- Check the guarded credits actually reached this encounter. A matched
    -- chat line alone does not stand for a receipt rejected by history.
    local items = {}
    for _, receipt in ipairs(sample.kill.lootReceipts or {}) do
        if receipt.recipient ~= ns.ownGUID or expected[receipt.link] ~= receipt.count then return end
        expected[receipt.link] = nil
        items[#items + 1] = { link = receipt.link, count = receipt.count, quest = receipt.quest }
    end
    if next(expected) then return end
    window.sample = nil
    History.ConfirmPersonalLootSample(sample.npcID, sample.kill, items, window.opened)
end

local function Credit(window, slot)
    local receipt, batch = slot.receipt, slot.batch
    if not (receipt and slot.cleared and math.abs(receipt.at - slot.cleared) <= RECEIPT_TAIL) then return end
    slot.used = true
    History.CreditLoot(batch.creature.npcID, batch.row, slot.link, slot.count, receipt.recipient, slot.quest)
    FinishSample(window)
end

ns.On("LOOT_SLOT_CHANGED", function(_, index)
    local window = LiveLoot(ns.Now())
    index = ns.Plain(index)
    local slot = window and window.slots[index]
    local sample = window and window.sample
    if sample and not sample.slots[index] then window.sample = nil end
    if not slot then
        if sample and sample.slots[index] then
            local sources = Sources(GetLootSourceInfo(index))
            local slotType = GetLootSlotType and ns.Plain(GetLootSlotType(index))
            local raw = GetLootSlotLink(index)
            if ns.IsSecret(raw) or raw or (sources.n > 0 and (slotType ~= MONEY_SLOT or sources.n ~= 2
                or ns.Plain(sources[1]) ~= sample.source)) then window.sample = nil end
        end
        return
    end
    if slot.cleared and not sample then return end
    local raw = GetLootSlotLink(index)
    if ns.IsSecret(raw) then
        if slot.cleared then window.sample = nil else lootWindow = nil end
        return
    end
    if not raw then return end -- The cleared slot may already be empty.
    local sources = Sources(GetLootSourceInfo(index))
    if raw ~= slot.link or (slot.batch and (sources.n ~= 2
        or ns.Plain(sources[1]) ~= slot.batch.source or ns.Plain(sources[2]) ~= slot.count)) then
        if slot.cleared then window.sample = nil else lootWindow = nil end
    end
end)

ns.On("LOOT_SLOT_CLEARED", function(_, index)
    local now = ns.Now()
    local window = LiveLoot(now)
    if not window or window.closed then return end
    index = ns.Plain(index)
    local slot = window.slots[index]
    if not slot and window.sample then slot = window.sample.slots[index] end
    if not slot or slot.cleared then return end
    slot.cleared = now
    Credit(window, slot)
end)

ns.On("LOOT_CLOSED", function()
    if lootWindow and not lootWindow.closed then
        lootWindow.closed = ns.Now()
        FinishSample(lootWindow)
    end
end)
ns.On("GROUP_ROSTER_UPDATE", function()
    if not Solo() then
        personalKills = {}
        if lootWindow then lootWindow.sample = nil end
    end
end)
ns.On("PLAYER_LEAVING_WORLD", ResetLoot)
ns.On("ADDON_LOADED", function(_, name)
    if name == ns.addonName then ResetLoot(); seenLines = {} end
end)

local function NamedMember(name)
    local first, surname = ns.NormalizeName(name)
    if not first then return end
    local found
    for _, unit in ipairs(ns.Units.Group()) do
        local guid = ns.PlayerGUIDFromUnit(unit)
        local theirFirst, theirSurname = ns.NameFromUnit(unit)
        if first == theirFirst and (not surname or surname == theirSurname) then
            if not guid or (found and found ~= guid) then return end
            found = guid
        end
    end
    return found
end

local function LiveSlot(index, now)
    local window = LiveLoot(now)
    local slot = window and not window.closed and window.slots[ns.Plain(index)]
    if slot and slot.batch and slot.batch.row and not slot.cleared then return slot end
end

-- In a group a slot can disappear for someone else. Observe the player's
-- choice of slot before using their receipt as evidence for that creature.
if type(hooksecurefunc) == "function" and type(LootSlot) == "function" then
    hooksecurefunc("LootSlot", function(index)
        local now = ns.Now()
        local slot = LiveSlot(index, now)
        if slot and not slot.award and GetLootSlotInfo then
            local locked = ns.Plain(select(6, GetLootSlotInfo(index)))
            if locked == false then slot.selectedAt = now end
        end
    end)
end

-- An award on this client ties a candidate to a slot. The actual receipt and
-- slot clear are still required. A roll winner alone is neither of those.
if type(hooksecurefunc) == "function" and type(GiveMasterLoot) == "function"
    and type(GetMasterLootCandidate) == "function" then
    hooksecurefunc("GiveMasterLoot", function(index, candidate)
        local now = ns.Now()
        local slot = LiveSlot(index, now)
        index, candidate = ns.Plain(index), ns.Plain(candidate)
        if not slot or type(candidate) ~= "number" then return end
        local ok, name = pcall(GetMasterLootCandidate, index, candidate)
        slot.award = ok and NamedMember(name) or nil
        slot.awardAt = now
        slot.selectedAt = nil
    end)
end

ns.OnChat("CHAT_MSG_LOOT", function(text, _, guid, line)
    local now = ns.Now()
    local window = LiveLoot(now)
    line, text = ns.Plain(line), ns.Plain(text)
    if not window or type(line) ~= "number" or line <= 0 or seenLines[line] then return end
    local read = ns.ReadString
    local parts = read(LOOT_ITEM_SELF_MULTIPLE, text) or read(LOOT_ITEM_SELF, text)
    local recipient, link, count = ns.ownGUID
    if parts then
        if guid and guid ~= recipient then return end
        link, count = parts[1], tonumber(parts[2]) or 1
    else
        parts = read(LOOT_ITEM_MULTIPLE, text) or read(LOOT_ITEM, text)
        if not parts then return end
        recipient, link, count = NamedMember(parts[1]), parts[2], tonumber(parts[3]) or 1
        if not recipient or (guid and guid ~= ns.ownGUID and guid ~= recipient) then return end
    end
    seenLines[line] = now
    local matched
    for _, slot in pairs(window.slots) do
        if not slot.used and slot.link == link and (not slot.count or slot.count == count) then
            if matched then return end
            matched = slot
        end
    end
    if not (matched and matched.batch and matched.batch.row) or matched.receipt
        or (window.closed and not matched.cleared) then return end
    if recipient ~= ns.ownGUID then
        if matched.award ~= recipient or now - matched.awardAt > RECEIPT_TAIL then return end
    elseif matched.awardAt or (window.grouped or (IsInGroup and ns.Plain(IsInGroup()) ~= false))
        and (not matched.selectedAt or now - matched.selectedAt > RECEIPT_TAIL) then
        return
    end
    matched.receipt = { recipient = recipient, at = now }
    Credit(window, matched)
end)

ns.On("SD_YOU_DIED", function(_, death)
    BreakCombat()
    if Enabled() and type(death) == "table" then deathLevels[death] = PlayerLevel() end
end)

ns.On("SD_DEATH_RECAP", function(_, death, killer)
    if not Enabled() or not killer.npcID or killer.player then return end
    local _, visit = ns.Instances.Inside()
    local observation = Observation("death", death.time, death.where, nil, nil, visit)
    observation.playerLevel, deathLevels[death] = deathLevels[death], nil
    History.Record({ npcID = killer.npcID, name = killer.name, rank = killer.rank, displayID = killer.display },
        observation)
end)

function History.Fight(fight, quiet, contacts, owner, sample)
    if type(fight) ~= "table" or not fight.observedFight or type(fight.t) ~= "number" then return end
    if type(contacts) == "table" then
        local start = fight.t - (fight.seconds or 0)
        for source, creature in pairs(contacts) do
            local exact = sample and sample.source == source and sample or nil
            local corpse = exact and exact.row or History.Corpse(creature.npcID, source, fight.t, nil, owner or ns.ownGUID)
            if not corpse or (corpse.defeatedAt or corpse.time) < start then
                local observation = Observation("attempt", fight.t, fight, nil, nil, nil, owner)
                if exact then observation.survivalHealth, observation.survivalMaximum = exact.health, exact.maximum end
                History.Record(creature, observation, quiet)
            elseif exact then
                History.ConfirmCombatObservation(creature.npcID, corpse, exact.seconds, exact.health, exact.maximum)
            end
        end
    elseif fight.npcID then
        History.Record({ npcID = fight.npcID, name = fight.name, rank = fight.rank },
            Observation("attempt", fight.t, fight, nil, nil, nil, owner), quiet)
    end
end

ns.On("SD_FIGHT_SURVIVED", function(_, fight, contacts)
    local timed = combat
    BreakCombat()
    if not Enabled() then return end
    local sample
    if type(contacts) == "table" and fight.observedFight and type(fight.seconds) == "number" and fight.seconds > 0 then
        local source = next(contacts)
        if source and not next(contacts, source) then
            local health = UnitHealth and ns.Plain(UnitHealth("player"))
            local maximum = UnitHealthMax and ns.Plain(UnitHealthMax("player"))
            sample = { source = source }
            if type(health) == "number" and type(maximum) == "number" and health > 0 and health <= maximum then
                sample.health, sample.maximum = health, maximum
            end
            if timed and timed.source == source and timed.row and timed.owner == ns.ownGUID and Solo()
                and timed.map == fight.mapID and timed.at == fight.t - fight.seconds then
                sample.row, sample.seconds = timed.row, timed.seconds
            end
        end
    end
    History.Fight(fight, nil, contacts, nil, sample)
end)

-- The encounter name can describe several creatures. Bind it to an NPC only
-- when one live boss token names that same creature.
local function BossSource(creature, pull)
    if bossUnits[pull] or pull.stop then return bossUnits[pull] end
    local match
    for _, unit in ipairs(BOSS_UNITS) do
        local guid, name = ns.Plain(UnitGUID(unit)), Name(UnitName(unit))
        if ns.NpcID(guid) and name == creature.name then
            if match and match ~= guid then return end
            match = guid
        end
    end
    if match then bossUnits[pull] = match end
    return match
end

local function RecordedPull(_, visit, pull, defeat)
    if not Enabled() or not visit then return end
    if defeat then
        local creature = History.Boss(visit, defeat)
        if creature then
            History.Record(creature, { kind = "kill", time = defeat.time, zone = visit.name, visitID = visit.id, me = visit.me,
                encounter = ("defeat:%s:%d"):format(visit.id, defeat.afterPull) })
        end
        return
    end
    if not pull then return end
    local creature = History.Boss(visit, pull)
    if not creature then return end
    local source = BossSource(creature, pull)
    creature.npcID = ns.NpcID(source)
    for i = #visit.pulls, 1, -1 do
        if visit.pulls[i] == pull then
            History.Pull(visit, pull, i, creature, source)
            return
        end
    end
end

ns.On("SD_INSTANCE_PULL_RECORDED", RecordedPull)
ns.On("INSTANCE_ENCOUNTER_ENGAGE_UNIT", function()
    if not Enabled() then return end
    local _, visit = ns.Instances.Inside()
    if visit and visit.pull then RecordedPull(nil, visit, visit.pulls[visit.pull]) end
end)
