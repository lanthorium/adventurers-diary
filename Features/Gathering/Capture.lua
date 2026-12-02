-- Cast success proves the action. A source-scoped offer followed by a
-- receipt proves what came home. Keep combat and movement as independent
-- observations so the account can omit a detail the client withheld.
local _, ns = ...
local G, Journey = ns.Gathering, ns.Journey

local SPELLS = { [2575] = "mining", [2576] = "mining", [2366] = "herbalism", [8613] = "skinning" }
local BASE = { [2575] = "mining", [2366] = "herbalism", [8613] = "skinning" }
local CAST_TIMEOUT, LOOT_READY, LOOT_WAIT, LOOT_TAIL = 12, 3, 40, 2
local CONTEST_ERROR_WINDOW = 0.5
local FIGHT_WINDOW, NEAR, FOE_DISTANCE = 5, 24, 65
local AFTER_FIGHT, SAME_NODE_RETURN = 12, 120
local pending, last, loot, fight, kill = nil, nil, nil, nil, {}
local finished, deathLink = {}, nil
local worldLoot, fishingUntil, lootWindowOpen
local ownReceiptLines = {}
local harvestLoot
local contestAttempt
local recent, serial = {}, 0
local Attach, Sync, Leave, Save

local function Live()
    if ns.InBattleground() or (ns.Duelling and ns.Duelling()) then return nil end
    if IsInInstance and ns.Plain((IsInInstance())) == true then return nil end
    return Journey.Kept()
end

local function ReadText(value)
    value = ns.Plain(value)
    return type(value) == "string" and value ~= "" and value ~= UNKNOWN and value ~= UNKNOWNOBJECT and value or nil
end

local function ReadNumber(value)
    value = ns.Plain(value)
    return type(value) == "number" and value or nil
end

local function Skill(id)
    if SPELLS[id] then return SPELLS[id] end
    if not id then return nil end
    local nameOf = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
    if not nameOf then return nil end
    local name = ReadText(nameOf(id))
    if not name then return nil end
    for spell, kind in pairs(BASE) do
        if name == ReadText(nameOf(spell)) then return kind end
    end
end

local function Place()
    local mapID, x, y = ns.ZoneWhere()
    local wx, wy, world = ns.WorldWhere()
    if not mapID then
        local where = ns.Where()
        mapID = ns.ZoneOf(where.mapID)
    end
    return { mapID = mapID, x = x, y = y, wx = wx, wy = wy, world = world,
        subZone = ReadText(GetSubZoneText and GetSubZoneText()) }
end

local function SourceID(guid)
    return ns.NpcID(guid) or (guid and tonumber(guid:match("^GameObject%-%d+%-%d+%-%d+%-%d+%-(%d+)")))
end

local function Suitable(skill, guid)
    if not guid then return false end
    if skill == "skinning" then return ns.NpcID(guid) ~= nil end
    return guid:match("^GameObject%-") ~= nil and SourceID(guid) ~= nil
end

local function SourceAtCast(skill, subject, checkAmbiguity)
    -- With no cast target text, a skinning target/soft target can still
    -- supply a corpse. When text is present it must agree with the unit.
    local source, sourceName, ambiguous
    for _, unit in ipairs({ "softinteract", "target", "mouseover" }) do
        local guid = ReadText(UnitGUID(unit))
        if Suitable(skill, guid) then
            local name = ReadText(UnitName(unit))
            local fits = subject and subject == name or not subject and unit == "softinteract"
            if fits and (skill ~= "skinning" or ns.Plain(UnitIsDeadOrGhost(unit)) == true) then
                if not checkAmbiguity then return guid, name end
                ambiguous = ambiguous or (source and source ~= guid)
                if not source then source, sourceName = guid, name end
            end
        end
    end
    if skill ~= "skinning" and subject and C_TooltipInfo and C_TooltipInfo.GetWorldCursor then
        local data = ns.Plain(C_TooltipInfo.GetWorldCursor())
        local lines = type(data) == "table" and ns.Plain(data.lines)
        local line = type(lines) == "table" and ns.Plain(lines[1])
        if type(line) == "table" and ReadText(line.leftText) == subject then
            local guid = ReadText(data.guid) or ReadText(data.worldLootObjectGUID)
            if Suitable(skill, guid) then
                ambiguous = ambiguous or (source and source ~= guid)
                if not source then source, sourceName = guid, subject end
            end
        end
    end
    return source, sourceName, not ambiguous
end

local function Hostiles(radius, where)
    return ns.ObservedHostiles and ns.ObservedHostiles(radius, where.wx, where.wy, where.world) or {}
end

local function ObserveAround(a)
    local seen = Hostiles(NEAR, a)
    if #seen == 0 then return end
    a.activeThreat = math.max(a.activeThreat or 0, #seen)
    for _, foe in ipairs(seen) do
        if foe.level and foe.level > (a.highestFoe or 0) then
            a.highestFoe, a.foe = foe.level, foe.name
        end
    end
end

local function Attribute(a)
    local what = a.verifiedSource and kill[a.sourceGUID]
    a.killBy = nil
    if what and what.time <= a.t and a.t - what.time <= 10 * 60 and what.guid ~= ns.ownGUID
        and ns.Characters.Get(what.guid) then a.killBy = what.guid end
end

local function Start(j, cast, id, target)
    local skill = Skill(id)
    if not skill or not cast then return nil end
    local a = Place()
    a.j, a.t, a.skill, a.cast = j, ns.Now(), skill, cast
    a.level, a.subject = ReadNumber(UnitLevel("player")), ReadText(target)
    if (fight and fight.j == j) or (InCombatLockdown and ns.Plain(InCombatLockdown()) == true) then
        a.startedInCombat = true
    end
    local nodeSkill = skill == "mining" or skill == "herbalism"
    a.sourceGUID, a.sourceName, a.unambiguousSource = SourceAtCast(skill, a.subject, nodeSkill)
    a.subject = a.subject or a.sourceName
    a.sourceID = SourceID(a.sourceGUID)
    if a.level and a.mapID and C_Map and C_Map.GetMapLevels then
        local minimum, maximum = C_Map.GetMapLevels(a.mapID)
        minimum, maximum = ReadNumber(minimum), ReadNumber(maximum)
        if minimum and maximum and minimum > a.level and minimum <= maximum then a.early = minimum end
    end
    ObserveAround(a)
    if pending and not pending.record and pending.cast ~= cast and pending.j == j then
        if pending.departed then Leave(pending)
        elseif pending.fighting and pending.fighting.at and G.Nearby(pending, a) then Save(pending, "attempted") end
    end
    local previous = a.sourceGUID and recent[a.sourceGUID]
    if previous and previous.j == j then a.ownTap = previous.outcome == "gathered" or previous.ownTap end
    if previous and previous.j == j and G.Nearby(previous, a) then
        a.sameAs = previous.record
        a.previousExactReturns = previous.record.exactReturns
        if previous.departed then a.departedFrom, a.returnGUID = previous.record, a.sourceGUID end
    elseif last and last.j == j and last.departed then
        a.departedFrom = last.record
    end
    if fight and fight.j == j and G.Nearby(a, fight.anchor or fight.origin) then
        Attach(fight, a)
    elseif not a.startedInCombat then
        local prior = previous and previous.record == a.sameAs and previous
        if not prior and last and last.j == j and last.skill == a.skill and a.subject and last.subject == a.subject
            and not (last.sourceGUID and a.sourceGUID and last.sourceGUID ~= a.sourceGUID) and G.Nearby(last, a) then
            prior = last
        end
        local before = prior and prior.outcome ~= "gathered" and (prior.fighting or prior.after)
        a.recoveryReturned = before and prior.departed or nil
        if not (before and before.at and a.t >= before.at and a.t - before.at <= SAME_NODE_RETURN) then
            before, a.recoveryReturned = nil, nil
            for i = #finished, 1, -1 do
                local candidate = finished[i]
                if candidate.j == j and a.t >= candidate.at and a.t - candidate.at <= AFTER_FIGHT
                    and not candidate.death and G.Nearby(a, candidate.finish) then
                    before = candidate
                    break
                end
            end
        end
        if before then Attach(before, a, true) end
    end
    pending = a
    if loot and not loot.closed then loot = nil end
    return a
end

local function FlushReceipts(a)
    local kinds = 0
    for key, item in pairs(a.receipts or {}) do
        if item.total > 0 then kinds = kinds + 1 end
        if item.count > 0 then
            local first = G.Yield(a.j, a.record, key, item.name, item.link, item.count, item.quality)
            a.firstYield = a.firstYield or first
            item.count = 0
        end
    end
    if a.skill == "herbalism" and kinds > 1 and a.firstYield then
        a.record.secondary = true
        Journey.Touch()
    end
end

function Save(a, outcome, completed)
    if a.record then return end
    a.outcome, a.completed = outcome, completed or ns.Now()
    Sync(a)
    Attribute(a)
    a.record = G.Note(a.j, a, outcome, a.sourceGUID ~= nil and a.sourceGUID == a.returnGUID)
    if not last or a.t >= last.t then last = a end
    serial = serial + 1
    if a.sourceGUID and (not recent[a.sourceGUID] or a.t >= recent[a.sourceGUID].t) then
        a.serial, recent[a.sourceGUID] = serial, a
    end
    for guid, previous in pairs(recent) do
        if serial - previous.serial >= 32 then recent[guid] = nil end
    end
    if outcome == "gathered" then
        G.Species(a.j, a.record)
        FlushReceipts(a)
    end
end

-- The UI error has no cast ID. Require a matching failure on the last
-- local spell sent, with both receipts arriving together in either order.
local function ConfirmContest(a)
    if a.record and a.failedOn and a.nodeErrorOn and not a.ownTap
        and math.abs(a.failedOn - a.nodeErrorOn) <= CONTEST_ERROR_WINDOW then
        G.NoteContest(a.j, a.record, a.sourceGUID, a.failedAt, a.nodeError, a)
        contestAttempt = nil
    end
end

local function CastResult(event, unit, cast, spell, success)
    cast = ReadText(cast)
    if not (cast and ns.Plain(unit) == "player") then return end
    spell = ReadNumber(spell)
    if harvestLoot and harvestLoot.cast == cast then
        if success then harvestLoot.at = ns.Now() else harvestLoot = nil end
    elseif success and SPELLS[spell] then
        harvestLoot = { cast = cast, at = ns.Now(), source = SourceAtCast(SPELLS[spell]) }
    end
    local j = Live()
    if not j then return end
    local a = pending
    if not (a and a.j == j and a.cast == cast and ns.Now() - a.t <= CAST_TIMEOUT) then
        if not success or (last and last.cast == cast) then return end
        a = Start(j, cast, spell)
    end
    if not a then return end
    if a == contestAttempt then
        if success then
            contestAttempt = nil
        elseif event == "UNIT_SPELLCAST_FAILED" and Skill(spell) == a.skill then
            a.failedOn = a.failedOn or GetTime()
            a.failedAt = a.failedAt or ns.Now()
        end
    end
    if success then a.harvestFight = ns.CombatStories.Reference(ns.CombatStories.Current()) end
    if a.record then
        if success and a.outcome == "abandoned" then
            a.outcome, a.completed = "gathered", ns.Now()
            Sync(a)
            G.FinishAttempt(a.record, a)
            G.Species(a.j, a.record)
            FlushReceipts(a)
        end
        if a == contestAttempt then ConfirmContest(a) end
        return
    end
    ObserveAround(a)
    Save(a, success and "gathered" or event == "UNIT_SPELLCAST_INTERRUPTED" and "interrupted" or "attempted")
    if a == contestAttempt then ConfirmContest(a) end
end

ns.On("UNIT_SPELLCAST_SENT", function(_, unit, target, cast, spell)
    if ns.Plain(unit) ~= "player" then return end
    local j = Live()
    cast, spell = ReadText(cast), ReadNumber(spell)
    local attempt = j and Start(j, cast, spell, target)
    contestAttempt = attempt and attempt.sourceGUID and attempt.unambiguousSource
        and (attempt.skill == "mining" or attempt.skill == "herbalism") and attempt or nil
    local skill = attempt and attempt.skill or SPELLS[spell]
    if cast and skill then
        harvestLoot = { cast = cast, at = ns.Now(),
            source = attempt and attempt.sourceGUID or SourceAtCast(skill, ReadText(target)) }
    end
end)
local function CompanionPlace(guid)
    local unit = ns.Group.VisibleParty()[guid]
    if not unit or ns.AutoAdd.Declined(guid) then return end
    if C_FriendList and C_FriendList.IsIgnoredByGuid and ns.Plain(C_FriendList.IsIgnoredByGuid(guid)) == true then return end
    local mapID = ns.ZoneOf(ns.Where().mapID)
    if not mapID then return end
    if not ns.Characters.FullName(guid) then ns.Characters.ObserveUnit(unit) end
    return { mapID = mapID }
end

local function CompanionCast(unit, cast, spell)
    if type(unit) ~= "string" or not unit:match("^party[1-4]$") or ns.dbReadOnly then return end
    local j = Live()
    local skill = j and Skill(ReadNumber(spell))
    cast = ReadText(cast)
    if not (skill and cast) then return end
    local guid = ns.PlayerGUIDFromUnit(unit)
    -- The cast identifies an action we could see from our zone. It does
    -- not identify the companion's node or what went into their bags.
    local where = guid and CompanionPlace(guid)
    if where then G.NoteCompanion(j, { guid = guid, cast = cast, skill = skill }, where) end
end

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(event, unit, cast, spell)
    unit = ns.Plain(unit)
    if unit == "player" then
        CastResult(event, unit, cast, spell, true)
    else
        CompanionCast(unit, cast, spell)
    end
end)
ns.On("UNIT_SPELLCAST_FAILED", CastResult)
ns.On("UNIT_SPELLCAST_INTERRUPTED", CastResult)

local NODE_ERRORS = {
    ERR_CHEST_IN_USE = "busy",
    SPELL_FAILED_CHEST_IN_USE = "busy",
    ERR_OBJECT_IS_BUSY = "busy",
    ERR_LOOT_GONE = "depleted",
}

ns.On("UI_ERROR_MESSAGE", function(_, id, message)
    local a = contestAttempt
    if not (a and a.j == Live() and ns.Now() - a.t <= CAST_TIMEOUT) then return end
    id, message = ReadNumber(id), ReadText(message)
    local name = id and GetGameMessageInfo and ReadText(GetGameMessageInfo(id))
    local reason = NODE_ERRORS[name]
    -- Some spell failures arrive as text. Compare the client's localized
    -- globals directly so the match also works outside English.
    if not reason and message then
        for key, value in pairs(NODE_ERRORS) do
            if message == ReadText(_G[key]) then reason = value; break end
        end
    end
    if reason then
        a.nodeError, a.nodeErrorOn = reason, GetTime()
        ConfirmContest(a)
    end
end)

-- Harvesting can open a second loot window on a dead creature. Keep that
-- distinction even where the route's gathering notes are paused.
function G.HarvestLootSource()
    if harvestLoot and ns.Now() - harvestLoot.at <= CAST_TIMEOUT then return harvestLoot.source or true end
end

ns.On("PLAYER_ENTERING_WORLD", function() harvestLoot = nil end)

local function SlotQuality(slot)
    return GetLootSlotInfo and ReadNumber(select(5, GetLootSlotInfo(slot)))
end

local function ItemQuality(id, link, quality)
    quality = quality or ns.Timeline.Quality(link)
    if quality ~= nil then return quality end
    if C_Item and C_Item.GetItemQualityByID then return ReadNumber(C_Item.GetItemQualityByID(id)) end
end

local function ReconcileHarvest(a, id, item)
    if not (a.opened or a.closed) then return end
    local offer = a.offers[id]
    if not offer then return end
    local amount = math.min(offer.count, item.received) - item.total
    if amount <= 0 then return end
    item.total, item.count = item.total + amount, item.count + amount
    item.quality = item.quality or offer.quality
    if not a.verifiedSource then
        a.verifiedSource = true
        Attribute(a)
        if a.record and a.killBy then G.Context(a.record, a) end
    end
    return true
end

local function ReconcileHarvestReceipts(a)
    local changed
    for id, item in pairs(a.receipts) do
        changed = ReconcileHarvest(a, id, item) or changed
    end
    if changed and a.record then FlushReceipts(a) end
end

local function Snapshot(opened)
    local a = pending
    if not (a and a.sourceGUID and Live() == a.j and GetNumLootItems and GetLootSourceInfo and GetLootSlotLink) then return end
    local now = ns.Now()
    if a.closed or a.lootInvalid or (a.outcome and a.outcome ~= "gathered") then return end
    if loot == a then
        if now - a.ready > LOOT_WAIT then return end
    elseif a.completed then
        if now - a.completed > LOOT_READY then return end
    elseif now - a.t > CAST_TIMEOUT then
        return
    end
    -- READY can show only part of the window. Hold early receipts until
    -- OPENED can confirm or contradict their source.
    local slots, unrelated = a.lootSlots or {}, a.unrelatedLoot or {}
    a.lootSlots, a.unrelatedLoot = slots, unrelated
    local offered, unreadable, incomplete = {}, {}, {}
    for slot = 1, ReadNumber(GetNumLootItems()) or 0 do
        local sources = { GetLootSourceInfo(slot) }
        local link = ReadText(GetLootSlotLink(slot))
        local itemID = link and tonumber(link:match("item:(%d+)"))
        local previous = slots[slot]
        local id = itemID or previous and previous.id
        if id then
            local amount, countMissing = 0, false
            if previous and previous.id ~= id then
                unrelated[previous.id], unrelated[id] = true, true
            end
            if #sources == 0 and not previous then unreadable[id] = true end
            for i = 1, #sources, 2 do
                local guid, n = ReadText(sources[i]), ReadNumber(sources[i + 1])
                if guid and guid ~= a.sourceGUID then unrelated[id] = true
                elseif not (guid and n and n > 0) then
                    unreadable[id] = true
                    if guid and not n then incomplete[id], countMissing = true, true end
                else amount = amount + n end
            end
            if itemID and amount > 0 and not (unreadable[id] or unrelated[id]) then
                amount = previous and math.max(previous.count or 0, amount) or amount
                slots[slot] = { id = id, count = amount, quality = SlotQuality(slot) or (previous and previous.quality) }
            elseif itemID and countMissing and not (previous or unrelated[id]) then
                slots[slot] = { id = id }
            end
        end
    end
    for _, slot in pairs(slots) do
        local id = slot.id
        if not unrelated[id] then
            if not slot.count then
                incomplete[id] = true
            elseif not unreadable[id] then
                local item = offered[id] or { count = 0 }
                item.count, item.quality = item.count + slot.count, item.quality or slot.quality
                offered[id] = item
            end
        end
    end
    a.offers, a.incompleteLoot, a.opened = offered, incomplete, a.opened or opened
    if not a.receipts then a.receipts, a.ready = {}, now end
    loot = a
    if a.opened then ReconcileHarvestReceipts(a) end
end

-- Ordinary outdoor looting does not have a spellcast to anchor it. Take
-- the items from an observed creature or chest window and wait for the
-- player's own receipt. Gathering owns its matched offers. Fishing owns
-- the bobber and verified fishing windows, including pools.
local function OutdoorSource(guid, gatheringSource)
    return guid ~= gatheringSource and (ns.NpcID(guid) or (Suitable("mining", guid) and SourceID(guid) ~= 35591))
end

local function OutdoorOffer(slot, gatheringSource)
    local sources = { GetLootSourceInfo(slot) }
    local count, source = 0, nil
    for i = 1, #sources, 2 do
        local guid, n = ReadText(sources[i]), ReadNumber(sources[i + 1])
        if not (n and n > 0 and OutdoorSource(guid, gatheringSource)) then return end
        if source ~= nil and source ~= guid then source = false else source = guid end
        count = count + n
    end
    if count > 0 then return count, source or nil end
end

local function RecheckOutdoorSlot(window, index)
    local previous = window.slots[index]
    if not previous then return end
    local link = ReadText(GetLootSlotLink(index))
    local id = link and tonumber(link:match("item:(%d+)"))
    local changed = id and id ~= previous.id
    local sources = { GetLootSourceInfo(index) }
    for i = 1, #sources, 2 do
        local guid = ReadText(sources[i])
        if guid and (not OutdoorSource(guid, window.gatheringSource) or previous.source and previous.source ~= guid) then
            changed = true
            break
        end
    end
    if changed then window.offers[previous.id], window.receipts[previous.id] = nil, nil end
end

local function SaveWorldPickup(window, id, item)
    local offer = window.offers[id]
    local source = offer.source or false
    local record = window.records[source] or G.Loot(window.j, window, offer.name)
    window.records[source] = record
    G.Yield(window.j, record, id, item.name, item.link, item.count, item.quality)
    item.count = 0
end

local function FlushWorldPickups(window, j)
    if window.j ~= j then return end
    for id, item in pairs(window.receipts) do
        if item.count > 0 then SaveWorldPickup(window, id, item) end
    end
end

local function SnapshotWorld(opened)
    local j, now = Live(), ns.Now()
    if not (j and GetNumLootItems and GetLootSourceInfo and GetLootSlotLink) then return end
    if worldLoot and not worldLoot.closed and now - worldLoot.ready <= LOOT_WAIT then
        if opened then
            for index in pairs(worldLoot.slots) do RecheckOutdoorSlot(worldLoot, index) end
            worldLoot.opened = true
            if not worldLoot.deferred then FlushWorldPickups(worldLoot, j) end
        end
        return
    end
    worldLoot = nil
    local active = pending and pending.j == j and not pending.closed
        and (not pending.outcome or pending.outcome == "gathered")
        and now - (pending.completed or pending.t) <= (pending.completed and LOOT_READY or CAST_TIMEOUT)
    local gatheringSource = active and pending.sourceGUID or nil
    local offers, ambiguous, slots = {}, {}, {}
    for slot = 1, ReadNumber(GetNumLootItems()) or 0 do
        local link = ReadText(GetLootSlotLink(slot))
        local id = link and tonumber(link:match("item:(%d+)"))
        if id and not (loot and not loot.closed and loot.offers[id]) then
            local count, source = OutdoorOffer(slot, gatheringSource)
            if count then
                local quality = ItemQuality(id, link, SlotQuality(slot))
                if quality == nil or G.RareQuality(quality) then
                    slots[slot] = { id = id, source = source }
                    local offer = offers[id] or { count = 0, source = source, quality = quality }
                    if offer.source ~= source then offer.source = nil end
                    offer.count = offer.count + count
                    offers[id] = offer
                end
            else
                -- A receipt names an item, not the loot slot it came from.
                ambiguous[id] = true
            end
        end
    end
    for id in pairs(ambiguous) do offers[id] = nil end
    if not next(offers) then return end
    local at = Place()
    at.j, at.t, at.level = j, now, ReadNumber(UnitLevel("player"))
    at.ready, at.offers, at.receipts, at.records = now, offers, {}, {}
    at.slots, at.gatheringSource = slots, gatheringSource
    at.opened = opened
    for _, unit in ipairs({ "softinteract", "target", "mouseover" }) do
        local source = ReadText(UnitGUID(unit))
        if source then
            for _, offer in pairs(offers) do
                if offer.source == source then offer.name = offer.name or ReadText(UnitName(unit)) end
            end
        end
    end
    worldLoot = at
end

function G.VerifiedFishingWindow()
    return fishingUntil ~= nil and ns.Now() <= fishingUntil
end

local function DiscardProvisionalLoot()
    if not loot or next(loot.lootSlots) then return end
    -- This window had no exact harvest offer. Discard its evidence without
    -- closing the cast, which may still have its own window to come.
    loot.lootSlots, loot.unrelatedLoot, loot.offers, loot.receipts = nil, nil, nil, nil
    loot.ready, loot.opened, loot.incompleteLoot = nil, nil, nil
    loot = nil
end

local function ObserveFishingFlag()
    if IsFishingLoot and ns.Plain(IsFishingLoot()) == true then fishingUntil = ns.Now() + LOOT_WAIT end
    return G.VerifiedFishingWindow()
end

local function RejectOutdoorAndHarvestLoot()
    DiscardProvisionalLoot()
    if pending and pending == loot then pending.lootInvalid = true end
    loot, worldLoot = nil, nil
end

local function OpenLoot(event, _, fromItem)
    if loot and loot.closed then loot = nil end
    local opened = event == "LOOT_OPENED"
    if opened and G.HarvestLootSource() then harvestLoot.open = true end
    local fromContainer = opened and ns.Plain(fromItem) == true
    lootWindowOpen = not fromContainer
    -- READY and OPENED describe the same window. A later unreadable or
    -- false flag does not turn verified fishing loot into outdoor loot.
    if fromContainer then
        fishingUntil = nil
    end
    if fromContainer or ObserveFishingFlag() then
        RejectOutdoorAndHarvestLoot()
        return
    end
    Snapshot(opened)
    SnapshotWorld(opened)
end

ns.On("LOOT_READY", OpenLoot)
ns.On("LOOT_OPENED", OpenLoot)
ns.On("LOOT_SLOT_CHANGED", function(_, index)
    if not lootWindowOpen then return end
    if ObserveFishingFlag() then
        RejectOutdoorAndHarvestLoot()
        return
    end
    if loot and loot == pending and not loot.closed then Snapshot(false) end
    index = ReadNumber(index)
    if worldLoot and not worldLoot.closed and index then RecheckOutdoorSlot(worldLoot, index) end
end)
ns.On("LOOT_CLOSED", function()
    local now = ns.Now()
    fishingUntil, lootWindowOpen = nil, nil
    if harvestLoot and harvestLoot.open then harvestLoot = nil end
    DiscardProvisionalLoot()
    if loot and not loot.closed then
        loot.closed = now
        if loot.j == Live() then ReconcileHarvestReceipts(loot) end
    end
    if worldLoot then
        FlushWorldPickups(worldLoot, Live())
        worldLoot.closed, worldLoot.deferred = now, nil
    end
end)

local function LiveLoot(a, j, now)
    return a and a.j == j and now - a.ready <= LOOT_WAIT
        and (not a.closed or now - a.closed <= LOOT_TAIL)
        and (not a.outcome or a.outcome == "gathered")
end

local function HasOffer(a, j, id, now)
    return LiveLoot(a, j, now) and a.offers[id]
end

local function AcceptOwnReceipt(line, now)
    if not line then return true end
    local prior = ownReceiptLines[line]
    if prior and now - prior <= LOOT_WAIT + LOOT_TAIL then return false end
    for id, at in pairs(ownReceiptLines) do
        if now - at > LOOT_WAIT + LOOT_TAIL then ownReceiptLines[id] = nil end
    end
    ownReceiptLines[line] = now
    return true
end

-- Raw ore item IDs are independent of the client's language. Bars and
-- other metal reagents share the broader item subclass.
local ORE = {
    [2770] = true, [2771] = true, [2772] = true, [2775] = true, [2776] = true,
    [3858] = true, [7911] = true, [10620] = true, [11370] = true,
}

local function CompanionOre(text, guid, line)
    line = ReadNumber(line)
    if not line then return end
    local j = not ns.dbReadOnly and Live()
    if not j then return end
    text = ReadText(text)
    local parts = ns.ReadString(LOOT_ITEM_MULTIPLE, text) or ns.ReadString(LOOT_ITEM, text)
    local link = parts and parts[2]
    local id = link and tonumber(link:match("|Hitem:(%d+)"))
    if not ORE[id] then return end
    local name = ReadText(link:match("|h%[(.-)%]|h"))
    local count = tonumber(parts[3]) or 1
    if not name or count < 1 or count == math.huge then return end
    local where = CompanionPlace(guid)
    if not where then return end
    G.NoteCompanion(j, { guid = guid, skill = "mining", itemID = id, name = name, count = count,
        line = line, subZone = ReadText(GetSubZoneText and GetSubZoneText()) }, where)
end

ns.OnChat("CHAT_MSG_LOOT", function(text, _, player, line)
    if player and player ~= ns.ownGUID then return CompanionOre(text, player, line) end
    if not (loot or worldLoot) then return end
    local now, j = ns.Now(), Live()
    if not j then return end
    text = ReadText(text)
    local parts = ns.ReadString(LOOT_ITEM_SELF_MULTIPLE, text) or ns.ReadString(LOOT_ITEM_SELF, text)
    local link = parts and parts[1]
    local id = link and tonumber(link:match("item:(%d+)"))
    if not id then return end
    line = ReadNumber(line)
    local a
    local active = LiveLoot(loot, j, now)
    local possible = active and not (loot.closed or loot.unrelatedLoot[id])
    if active and (loot.offers[id] or possible and loot.incompleteLoot[id]) then
        a = loot
    elseif HasOffer(worldLoot, j, id, now) then
        a = worldLoot
    elseif possible and not loot.opened then
        a = loot
    end
    if not a then return end
    local wanted = a.offers[id]
    local quality = ItemQuality(id, link, wanted and wanted.quality)
    if a == worldLoot and not G.RareQuality(quality) then return end
    local item = a.receipts[id] or { total = 0, count = 0, link = link, name = link:match("|h%[(.-)%]|h") }
    item.quality = item.quality or quality
    local quantity = tonumber(parts[2]) or 1
    if quantity <= 0 or quantity == math.huge then return end
    if a ~= worldLoot then
        -- A self-loot line can arrive before OPENED completes the source
        -- snapshot. Preserve its count but credit only the matched offer.
        if not line then
            -- With no readable ID, keep one provisional receipt until its
            -- slot appears, or accept a receipt against known capacity.
            if item.received and (not wanted or item.received >= wanted.count) then return end
        end
        if not AcceptOwnReceipt(line, now) then return end
        item.received = (item.received or 0) + quantity
        a.receipts[id] = item
        if ReconcileHarvest(a, id, item) and a.record then FlushReceipts(a) end
        return
    end
    local amount = math.min(wanted.count - item.total, quantity)
    if amount <= 0 or not AcceptOwnReceipt(line, now) then return end
    item.total, item.count = item.total + amount, item.count + amount
    a.receipts[id] = item
    -- If the same slot might still prove to be fishing loot, settle this
    -- receipt only if the window closes without that classification.
    a.deferred = a.deferred or ns.Workmanship.PendingFishingItem(id, wanted.source)
    if (a.opened or a.closed) and not a.deferred then SaveWorldPickup(a, id, item) end
end)

ns.On("PARTY_KILL", function(_, attacker, victim)
    victim, attacker = ReadText(victim), ns.SafeGUID(attacker)
    if fight and fight.attacker and victim == fight.attacker.guid then fight.killed = true end
    if not Live() or not ns.NpcID(victim) or not (attacker == ns.ownGUID or (attacker and ns.Roster.Has(attacker))) then return end
    local now = ns.Now()
    local size = 0
    for guid, info in pairs(kill) do
        if now - info.time > 10 * 60 then kill[guid] = nil else size = size + 1 end
    end
    if size < 200 then kill[victim] = { guid = attacker, time = now } end
end)

-- A nearby hostile belongs to the fight only with readable threat and
-- the player as its current target. Facing a nearby creature is not proof.
local function Attacker(origin)
    if not (UnitThreatSituation and UnitIsUnit) then return end
    for _, foe in ipairs(Hostiles(NEAR, origin)) do
        if foe.unit and ns.Plain(UnitIsUnit(foe.unit .. "target", "player")) == true then
            local threat = ReadNumber(UnitThreatSituation("player", foe.unit))
            if threat and threat >= 2 then return foe end
        end
    end
end

-- Verify an actual path away while combat continues. Break the proof on a
-- missing sample, loading screen, taxi or position jump.
local function Movement(f, point, now)
    local previous = f.point
    if not (previous.wx and previous.wy and point.wx and point.wy and previous.world ~= nil
        and previous.world == point.world and previous.mapID and previous.mapID == point.mapID)
        or now - f.sampledAt > 3 or (UnitOnTaxi and ns.Plain(UnitOnTaxi("player")) == true) then
        f.broken = true
    else
        local distance = (point.wx - previous.wx) ^ 2 + (point.wy - previous.wy) ^ 2
        if distance > (42 * math.max(1, now - f.sampledAt)) ^ 2 then f.broken = true end
        if distance >= 4 and now > f.sampledAt then f.moves = f.moves + 1 end
    end
    f.point, f.sampledAt = point, now
end

local function SampleFight(f)
    if fight ~= f or f.broken or Live() ~= f.j or ns.Now() - f.started > 120 then return end
    local here = Place()
    Movement(f, here, ns.Now())
    if not f.attacker and G.Nearby(f.anchor, here) then f.attacker = Attacker(here) end
    if C_Timer and C_Timer.After then C_Timer.After(1, function() SampleFight(f) end) end
end

function Sync(a)
    local f = a.fighting
    if f then
        a.encounter = { started = f.started, t = f.at, combatAfter = a.combatAfter, duringCombat = a.startedInCombat,
            duringCast = a.outcome == "gathered" and not a.startedInCombat and not a.combatAfter
                and f.started >= a.t and f.started <= a.completed or nil,
            attacker = f.attacker and f.attacker.name, escape = f.escape, retreat = f.retreat,
            death = f.death, deathInFight = f.death and not f.noFight or nil, killer = f.killer,
            mapID = f.endMapID }
    end
    local previous = a.after
    if previous and a.outcome == "gathered" then
        a.recovery = { t = previous.at, started = previous.started, mapID = previous.endMapID, death = previous.death,
            retreat = previous.retreat, returned = a.recoveryReturned, sameVein = a.skill == "mining" and a.returnGUID ~= nil }
    end
    if a.record then G.Context(a.record, a) end
end

function Attach(f, a, after)
    if after then
        a.after = f
    else
        f.attempts[#f.attempts + 1] = a
        a.fighting = f
        if not f.anchor then
            local here = Place()
            f.anchor, f.point, f.sampledAt = a, here, ns.Now()
            if fight == f then SampleFight(f) end
        end
    end
    Sync(a)
end

function Leave(a, observedAt)
    a.departed = true
    if a.outcome == "gathered" or (observedAt and observedAt - a.t > SAME_NODE_RETURN) then return end
    a.leftBehind = true
    if a.record then Sync(a) else Save(a, "abandoned") end
end

local function CurrentAttempt(j, here, now)
    local a = pending
    if not a or (a.record and now - a.completed > FIGHT_WINDOW) then a = last end
    if a and a.j == j and not a.fighting and not a.departed and now >= a.t
        and now - (a.completed or a.t) <= (a.record and FIGHT_WINDOW or CAST_TIMEOUT)
        and G.Nearby(a, here) then return a end
end

local function UpdateFight(f)
    for _, a in ipairs(f.attempts) do Sync(a) end
end

ns.On("PLAYER_REGEN_DISABLED", function()
    local j, now = Live(), ns.Now()
    if not j then return end
    local here = Place()
    fight = { j = j, started = now, origin = here, moves = 0, attacker = Attacker(here), attempts = {} }
    local a = CurrentAttempt(j, here, now)
    if a then
        a.combatAfter = a.outcome == "gathered" or nil
        ObserveAround(a)
        Attach(fight, a)
    end
end)

ns.On("SD_YOU_DIED", function(_, death)
    local j, here = Live(), Place()
    local f = fight
    fight = nil
    if not j or (f and f.j ~= j) then return end
    if not f then f = { j = j, started = death.time, attempts = {}, noFight = true } end
    if not f.anchor then
        local a = CurrentAttempt(j, here, death.time)
        if a then Attach(f, a) end
    end
    if not f.anchor then return end
    f.death, f.at, f.endMapID = true, death.time, here.mapID
    deathLink = { death = death, fight = f }
    for _, a in ipairs(f.attempts) do
        if not a.record then Save(a, "attempted") end
    end
    UpdateFight(f)
end)

ns.On("SD_DEATH_RECAP", function(_, death, killer)
    local link = deathLink
    if not (link and link.death == death and Live() == link.fight.j) then return end
    deathLink = nil
    if killer and killer.npcID and ReadText(killer.name) then
        link.fight.killer = killer.name
        UpdateFight(link.fight)
    end
end)

ns.On("PLAYER_REGEN_ENABLED", function()
    local f = fight
    local dead = ns.Plain(UnitIsDeadOrGhost("player"))
    -- The combat flag can drop before Deaths reports what happened.
    if f and Live() == f.j and dead == true and not ns.Feigning("player") then return end
    fight = nil
    if not (f and Live() == f.j) or dead ~= false then return end
    local here, now = Place(), ns.Now()
    f.at, f.finish, f.endMapID = now, here, here.mapID
    if f.anchor then
        Movement(f, here, now)
        f.retreat = not f.broken and f.moves >= 2 and G.Away(f.anchor, here) or nil
        if f.retreat and f.attacker and not f.killed then
            for _, foe in ipairs(Hostiles(FOE_DISTANCE, here)) do
                if foe.guid == f.attacker.guid then f.escape = true; break end
            end
        end
        if f.retreat then for _, a in ipairs(f.attempts) do Leave(a) end end
    end
    finished[#finished + 1] = f
    if #finished > 12 then table.remove(finished, 1) end
    UpdateFight(f)
    local captured = finished
    for _, a in ipairs(f.attempts) do
        if not a.record then
            ns.After(math.max(0, a.t + CAST_TIMEOUT + 1 - now), function()
                if finished == captured and not a.record and Live() == a.j then Save(a, "attempted") end
            end)
        end
    end
end)

ns.On("SD_ROAD_SAMPLE", function(_, j, sample)
    local point = { mapID = sample.mapID, x = sample.x, y = sample.y, wx = sample.wx, wy = sample.wy, world = sample.inst }
    if pending and pending.j == j and not pending.departed and sample.t - pending.t <= CAST_TIMEOUT
        and G.Away(pending, point) then Leave(pending) end
    if last and last.j == j and not last.departed and G.Away(last, point) then Leave(last, sample.t) end
    for _, a in pairs(recent) do
        if a.j == j and not a.departed and G.Away(a, point) then Leave(a, sample.t) end
    end
end)

local function Reset()
    pending, last, loot, fight, kill = nil, nil, nil, nil, {}
    finished, deathLink = {}, nil
    worldLoot, contestAttempt, fishingUntil, lootWindowOpen = nil, nil, nil, nil
    ownReceiptLines = {}
    recent, serial = {}, 0
end
ns.On("PLAYER_ENTERING_WORLD", Reset)
ns.On("SD_DUEL_FINISHED", function() fight = nil end)
ns.On("SD_SETTING_CHANGED", function(_, key, value) if key == "keepRoute" and not value then Reset() end end)
ns.RegisterStore("gatheringKills", function(guid)
    for source, detail in pairs(kill) do
        if guid == nil or detail.guid == guid then kill[source] = nil end
    end
    local function Forget(a)
        if guid == nil or a.killBy == guid then a.killBy = nil end
    end
    for _, a in pairs({ pending = pending, last = last }) do Forget(a) end
    for _, a in pairs(recent) do Forget(a) end
    for _, f in pairs({ active = fight, death = deathLink and deathLink.fight, unpack(finished) }) do
        for _, a in ipairs(f.attempts) do Forget(a) end
    end
end)
