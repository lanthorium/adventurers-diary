-- The Creatures page keeps dated outcomes and items read from each corpse.
-- NPC IDs identify species. A dungeon encounter has its own ID and can name
-- a boss even when the client keeps the boss unit's identity secret.
local _, ns = ...
local History = {}
ns.CreatureHistory = History

local RANK = { normal = 1, elite = 2, rare = 3, rareelite = 4, worldboss = 5, boss = 5 }
local CORPSE_SECONDS = 30 * 60

local function Store()
    return ns.history and ns.history.creatureHistory
end

function History.Key(key)
    local store = Store()
    return store and store.bossNPC[key] or key
end

local function Insert(rows, row)
    local i = #rows + 1
    while i > 1 and rows[i - 1].time > row.time do i = i - 1 end
    table.insert(rows, i, row)
end

function History.List()
    local store, list = Store(), {}
    for _, profile in pairs(store and store.profiles or {}) do list[#list + 1] = profile end
    table.sort(list, function(a, b)
        local at, bt = a.encounters[#a.encounters].time, b.encounters[#b.encounters].time
        if at ~= bt then return at > bt end
        if (a.name or "") ~= (b.name or "") then return (a.name or "") < (b.name or "") end
        return tostring(a.key) < tostring(b.key)
    end)
    return list
end

function History.Owner(row)
    local visit = row.visitID and ns.history.instances[row.visitID]
    return ns.SafeGUID(row.me) or (visit and ns.SafeGUID(visit.me))
end

local function Changed(profile, row, owner, quiet)
    ns.History.RecordRevision(owner, row, "creatures", { scope = profile })
    ns.Touch()
    if not quiet then ns.Fire("SD_CREATURE_HISTORY_CHANGED", profile.key) end
end

function History.Corpse(npcID, source, at, visitID, owner)
    local store = Store()
    local profile = store and store.profiles[npcID]
    local rows = profile and profile.encounters or {}
    for i = #rows, 1, -1 do
        local row = rows[i]
        if row.time < at - CORPSE_SECONDS then break end
        if row.source == source and row.visitID == visitID and row.time <= at
            and (not owner or History.Owner(row) == owner) then return row end
    end
end

-- A receipt accounts for part of the same corpse's observed stock. Keep the
-- original sighting and its maximum quantity for old saves and reopened corpses.
function History.CreditLoot(npcID, row, link, count, recipient, quest)
    local store = Store()
    local owner = History.Owner(row)
    if not store or ns.dbReadOnly or owner ~= ns.ownGUID
        or History.Corpse(npcID, row.source, ns.Now(), row.visitID, owner) ~= row then return end

    local available = 0
    for _, item in ipairs(row.loot or {}) do
        if item.link == link then available = item.count or 1; break end
    end
    local matched
    for _, receipt in ipairs(row.lootReceipts or {}) do
        if receipt.link == link then
            available = available - receipt.count
            if receipt.recipient == recipient then matched = receipt end
        end
    end
    if count > available then return end
    if matched then
        matched.count = matched.count + count
        matched.quest = matched.quest or quest
    else
        row.lootReceipts = row.lootReceipts or {}
        row.lootReceipts[#row.lootReceipts + 1] = { link = link, count = count, recipient = recipient, quest = quest }
    end
    Changed(store.profiles[npcID], row, owner)
end

function History.Boss(visit, pull)
    local boss = ns.Dungeons.Boss(visit.instanceID, pull.id or pull.name)
    if ns.Dungeons.IsTrash(boss) then return end
    local name = pull.name or (boss and boss.name)
    local id = (boss and boss.id) or pull.id or name
    if not (name and id) then return end
    return {
        key = ("encounter:%s:%s"):format(visit.instanceID, id),
        name = name,
        rank = boss and ns.Dungeons.IsRare(visit.instanceID, boss.name) and "rare" or "boss",
        displayID = boss and boss.display,
        portrait = boss and boss.portrait,
    }
end

function History.Pull(visit, pull, index, creature, source, quiet)
    creature = creature or History.Boss(visit, pull)
    if not (creature and pull.start) then return end
    local killed = ns.Instances.PullOutcome(pull) == "success"
    History.Record(creature, {
        encounter = ("%s:%d"):format(visit.id, index), time = pull.start,
        kind = killed and "kill" or "attempt", source = killed and source or nil,
        corpseAt = pull.stop, visitID = visit.id, zone = visit.name, me = visit.me,
    }, quiet)
end

local function AddLoot(row, items)
    if not items or #items == 0 then return false end
    row.loot = row.loot or {}
    local byLink = {}
    for _, item in ipairs(row.loot) do byLink[item.link] = item end
    local changed = false
    for _, item in ipairs(items) do
        local saved = byLink[item.link]
        if not saved then
            row.loot[#row.loot + 1] = item
            byLink[item.link] = item
            changed = true
        elseif item.count > saved.count or (not saved.icon and item.icon) then
            -- Reopening a corpse can show fewer items after some were taken.
            saved.count, saved.icon = math.max(saved.count, item.count), saved.icon or item.icon
            changed = true
        end
    end
    return changed
end

-- Where a named pull and a readable boss token describe the same individual,
-- bring its earlier catalog-only rows into the species' history.
local function Profile(store, creature)
    local key = creature.npcID or store.bossNPC[creature.key] or creature.key
    if not key then return end
    local profile = store.profiles[key]
    if not profile then
        profile = { key = key, npcID = creature.npcID, encounters = {} }
        store.profiles[key] = profile
    end
    local changed = false
    local bossKey = creature.npcID and creature.key
    if bossKey and bossKey ~= key and not store.bossNPC[bossKey] then
        store.bossNPC[bossKey] = key
        local historical = store.profiles[bossKey]
        if historical then
            store.profiles[bossKey] = nil
            for _, row in ipairs(historical.encounters) do Insert(profile.encounters, row) end
            changed = true
        end
    end
    for _, field in ipairs({ "name", "displayID", "portrait" }) do
        if creature[field] and profile[field] ~= creature[field] then
            profile[field] = creature[field]
            changed = true
        end
    end
    if (RANK[creature.rank] or 0) > (RANK[profile.rank] or 0) then
        profile.rank = creature.rank
        changed = true
    end
    return profile, changed
end

function History.Record(creature, observation, quiet)
    local store = Store()
    if not store or ns.dbReadOnly or type(observation.time) ~= "number" then return end
    local profile, changed = Profile(store, creature)
    if not profile then return end
    local rows = profile.encounters
    local owner = History.Owner(observation)
    local corpse = observation.source and History.Corpse(profile.npcID, observation.source,
        observation.corpseAt or observation.time, observation.visitID, owner)
    local pull, pullIndex
    if observation.encounter then
        for i = #rows, 1, -1 do
            if rows[i].encounter == observation.encounter and History.Owner(rows[i]) == owner then
                pull, pullIndex = rows[i], i
                break
            end
        end
    end
    local row = corpse or pull
    -- A corpse can already be here through loot or a boss result. Count its
    -- first PARTY_KILL signal only, including across reloads.
    local firstPartyKill = observation.partyKill and not (row and row.partyKill)
    if row then
        if firstPartyKill then
            row.partyKill = true
            changed = true
        end
        if corpse and pull and corpse ~= pull then
            if owner and (pull.diaryRecordID or pull.mergedRecordIDs) then
                row.mergedRecordIDs = row.mergedRecordIDs or {}
                if pull.diaryRecordID then row.mergedRecordIDs[#row.mergedRecordIDs + 1] = pull.diaryRecordID end
                for _, id in ipairs(pull.mergedRecordIDs or {}) do
                    row.mergedRecordIDs[#row.mergedRecordIDs + 1] = id
                end
            end
            table.remove(rows, pullIndex)
            changed = true
        end
        if row.kind ~= "kill" and observation.kind == "kill" then
            row.kind = "kill"
            changed = true
        end
        if observation.personal and not row.personal then
            row.personal = true
            changed = true
        end
        row.source = observation.source or row.source
        row.encounter = observation.encounter or row.encounter
        changed = AddLoot(row, observation.loot) or changed
    else
        row = observation
        row.corpseAt = nil
        Insert(rows, row)
        changed = true
    end
    if owner and (row.me ~= owner or not ns.JourneyID(row.diaryRecordID)) then
        row.me, row.diaryRecordID = owner, ns.JourneyID(row.diaryRecordID) or ns.NewJourneyID()
        changed = true
    end
    if changed then Changed(profile, row, owner, quiet) end
    return row, firstPartyKill
end

ns.RegisterStore("creature history", function(guid)
    local store = Store()
    if not guid then
        wipe(store.profiles)
        wipe(store.bossNPC)
        store.seeded = true
        ns.Fire("SD_CREATURE_HISTORY_CHANGED")
        return
    end
    local changed
    for key, profile in pairs(store.profiles) do
        for i = #profile.encounters, 1, -1 do
            local row = profile.encounters[i]
            local owner = History.Owner(row)
            if owner == guid then
                table.remove(profile.encounters, i)
                changed = true
            elseif row.lootReceipts then
                local removed
                for j = #row.lootReceipts, 1, -1 do
                    if row.lootReceipts[j].recipient == guid then
                        table.remove(row.lootReceipts, j)
                        removed = true
                    end
                end
                if removed then
                    if #row.lootReceipts == 0 then row.lootReceipts = nil end
                    Changed(profile, row, owner, true)
                    changed = true
                end
            end
        end
        if #profile.encounters == 0 then store.profiles[key] = nil end
    end
    if changed then
        for key, npcID in pairs(store.bossNPC) do
            if not store.profiles[npcID] then store.bossNPC[key] = nil end
        end
        ns.Fire("SD_CREATURE_HISTORY_CHANGED")
    end
end)
