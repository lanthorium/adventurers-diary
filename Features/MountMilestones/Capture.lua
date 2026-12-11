-- Riding is a change from the settled player spellbook. A specific learn
-- event can precede that change, while a class grant can take the spellbook
-- path. A collection first and a first ride need independent evidence.
local _, ns = ...
local Journey, Mounts = ns.Journey, ns.MountMilestones
-- The permanent Apprentice and Journeyman Riding spells in Forever skill
-- line 762. The spellbook supplies the names in the current client locale.
local RIDING = { [33388] = true, [33391] = true }
local MIN_RIDE_YARDS, SCAN_RETRY_SECONDS = 5, 15
local worldReady, baseline, priorRide, scanAt

local function Read(fn, ...)
    if not fn then return end
    local ok, value = pcall(fn, ...)
    if ok then return ns.Plain(value) end
end

local function Live()
    return worldReady and not ns.dbReadOnly and Journey.Kept() or nil
end

local function Known(spellID)
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
    if bank ~= nil then return Read(C_SpellBook and C_SpellBook.IsSpellKnown, spellID, bank) end
end

local function Listed(spellID)
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
    return bank ~= nil and Read(C_SpellBook and C_SpellBook.IsSpellInSpellBook, spellID, bank, false) == true
end

local function MountID(value)
    local id = ns.Plain(value)
    if type(id) == "number" and id > 0 and id < math.huge and id % 1 == 0 then return id end
end

local function MountInfo(api, id)
    local ok, name, _, _, active, _, _, _, _, _, _, collected, reportedID = pcall(api.GetMountInfoByID, id)
    if ok and ns.Plain(reportedID) == id then
        return ns.Plain(name), ns.Plain(active), ns.Plain(collected)
    end
end

-- Count only far enough to distinguish none, one, and more than one. An
-- unreadable catalogue cannot establish either an empty collection or a first.
local function Collection()
    local api = C_MountJournal
    local ids = api and api.GetMountInfoByID and Read(api.GetMountIDs)
    if type(ids) ~= "table" or #ids == 0 then return end

    local first, name
    for _, candidate in ipairs(ids) do
        local id = MountID(candidate)
        if not id then return end
        local mountName, _, collected = MountInfo(api, id)
        if type(collected) ~= "boolean" then return end
        if collected then
            if first and first ~= id then return 2 end
            first, name = id, mountName
        end
    end
    if first then return 1, first, ns.Diary.Clean(name, 160) end
    return 0
end

local function ResetRide()
    priorRide, scanAt = nil, nil
end

local function ResetWorld()
    worldReady, baseline = nil, nil
    ResetRide()
end

local function Baseline()
    local journey = Live()
    baseline = nil
    ResetRide()
    if not journey then return end
    baseline = { journey = journey, known = {}, pending = {} }
    for spellID in pairs(RIDING) do baseline.known[spellID] = Known(spellID) end
    baseline.emptyCollection = not Mounts.Record(journey, "collect") and Collection() == 0
end

local function ConfirmLesson(snapshot, spellID, tries)
    if baseline ~= snapshot or Live() ~= snapshot.journey then return end
    local ticket = snapshot.pending[spellID]
    if not ticket then return end
    local name = Read(C_Spell and C_Spell.GetSpellName, spellID)
    if Known(spellID) == true and (not ticket.needsListing or Listed(spellID))
        and type(name) == "string" and name ~= "" then
        if not Mounts.Record(snapshot.journey, "learn", spellID) then
            Journey.Append(snapshot.journey, Mounts.list, {
                t = ticket.t, kind = "learn", spellID = spellID, name = name, subZone = ticket.where.subZone,
            }, ticket.where)
        end
        snapshot.known[spellID], snapshot.pending[spellID] = true, nil
    elseif tries < 3 then
        ns.After(0.5, function() ConfirmLesson(snapshot, spellID, tries + 1) end)
    else
        snapshot.pending[spellID] = nil
    end
end

local function StartLesson(spellID, needsListing)
    baseline.pending[spellID] = { t = ns.Now(), where = ns.Where(), needsListing = needsListing }
    ConfirmLesson(baseline, spellID, 0)
end

local function Learned(_, spellID, _, guildPerk)
    spellID = ns.Plain(spellID)
    if not RIDING[spellID] or ns.Plain(guildPerk) ~= false or not baseline
        or baseline.journey ~= Live() or baseline.known[spellID] ~= false
        or baseline.pending[spellID] then return end
    StartLesson(spellID, false)
end

local function SpellbookChanged()
    if not baseline or baseline.journey ~= Live() then return end
    for spellID in pairs(RIDING) do
        if baseline.known[spellID] == false and not baseline.pending[spellID]
            and Known(spellID) == true and Listed(spellID) then
            StartLesson(spellID, true)
        end
    end
end

local function ConfirmCollection(snapshot, ticket, retries)
    if baseline ~= snapshot or ticket ~= snapshot.addition or snapshot.journey ~= Live() then return end
    local count, id, name = Collection()
    if count == 2 or (id and id ~= ticket.mountID) then
        snapshot.emptyCollection, snapshot.addition = false, nil
    elseif id and name then
        -- The collection is shared. The event has no actor or place.
        Journey.Append(snapshot.journey, Mounts.list, { t = ticket.t, kind = "collect", mountID = id, name = name }, {})
        snapshot.emptyCollection, snapshot.addition = false, nil
    elseif retries > 0 then
        ns.After(0.5, function() ConfirmCollection(snapshot, ticket, retries - 1) end)
    else
        snapshot.emptyCollection, snapshot.addition = false, nil
    end
end

local function MountAdded(_, mountID)
    local id = MountID(mountID)
    if not id or not baseline or not baseline.emptyCollection or baseline.journey ~= Live() then return end
    local pending = baseline.addition
    if pending then
        if pending.mountID ~= id then baseline.emptyCollection, baseline.addition = false, nil end
        return
    end
    local ticket = { t = ns.Now(), mountID = id }
    baseline.addition = ticket
    ConfirmCollection(baseline, ticket, 3)
end

local function ActiveName(api, id)
    local name, active = MountInfo(api, id)
    if active ~= true then return end
    return type(name) == "string" and name ~= "" and name or nil, true
end

local function ActiveMount(at)
    local api = C_MountJournal
    if not (api and api.GetMountInfoByID) then return end
    if priorRide then
        local name = ActiveName(api, priorRide.mountID)
        if name then return priorRide.mountID, name end
        scanAt = nil
    end
    if scanAt and at < scanAt then return end
    scanAt = at + SCAN_RETRY_SECONDS
    local ids = Read(api.GetMountIDs)
    if type(ids) ~= "table" then return end
    local found, activeName
    for _, candidate in ipairs(ids) do
        local id = MountID(candidate)
        if id then
            local name, active = ActiveName(api, id)
            if active then
                if found then return end
                found, activeName = id, name
            end
        end
    end
    if found then scanAt = nil end
    if activeName then return found, activeName end
end

local function RoadSample(_, journey, sample, replayed)
    -- Boat recovery can re-emit older positions using the current mount state.
    if replayed then return ResetRide() end
    if journey ~= Live() or Mounts.Record(journey, "ride") or Read(IsMounted) ~= true
        or (UnitInVehicle and Read(UnitInVehicle, "player") ~= false) then return ResetRide() end
    local mountID, name = ActiveMount(sample.t)
    if not mountID then priorRide = nil; return end
    local previous = priorRide
    priorRide = { mountID = mountID, sample = sample }
    if not previous or previous.mountID ~= mountID then return end

    local before, timing = previous.sample, Journey.T
    local elapsed = sample.t - before.t
    if before.inst ~= sample.inst or before.mapID ~= sample.mapID
        or elapsed <= 0 or elapsed > timing.roadSampleGap then return end
    local dx, dy = sample.wx - before.wx, sample.wy - before.wy
    local distanceSquared = dx * dx + dy * dy
    if distanceSquared < MIN_RIDE_YARDS ^ 2 or distanceSquared >= timing.teleport ^ 2 then return end

    Journey.Append(journey, Mounts.list, {
        t = sample.t, kind = "ride", mountID = mountID, name = name, subZone = sample.subZone,
    }, sample)
    ResetRide()
end

ns.On("PLAYER_ENTERING_WORLD", ResetWorld)
ns.On("PLAYER_LEAVING_WORLD", ResetWorld)
ns.On("PLAYER_LOGOUT", ResetWorld)
ns.On("SD_WORLD_SETTLED", function() worldReady = true; Baseline() end)
ns.On("SD_ROUTE_RESUMED", function()
    -- Enabling the route can create the journey after the setting changes.
    if not baseline then Baseline() end
end)
ns.On("SD_SETTING_CHANGED", function(_, key)
    if key == "keepRoute" then Baseline() end
end)
ns.On("SD_ROAD_PAUSE", ResetRide)
ns.On("PLAYER_MOUNT_DISPLAY_CHANGED", ResetRide)
ns.On("PLAYER_REGEN_DISABLED", ResetRide)
ns.On("SD_ROAD_SAMPLE", RoadSample)
ns.On("SPELLS_CHANGED", SpellbookChanged)
if not C_EventUtils or not C_EventUtils.IsEventValid or C_EventUtils.IsEventValid("NEW_MOUNT_ADDED") then
    ns.On("NEW_MOUNT_ADDED", MountAdded)
end
if not C_EventUtils or not C_EventUtils.IsEventValid or C_EventUtils.IsEventValid("LEARNED_SPELL_IN_SKILL_LINE") then
    ns.On("LEARNED_SPELL_IN_SKILL_LINE", Learned)
end
