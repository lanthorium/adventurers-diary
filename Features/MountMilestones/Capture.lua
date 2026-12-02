-- A Riding rank is learned only when a specific non-guild learning event
-- is followed by a known spell which was absent from the settled baseline.
-- A collection addition never identifies an actual ride. Use the uniquely
-- active named mount across two continuous, moving outdoor road samples.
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
end

local function ConfirmLesson(snapshot, spellID, tries)
    if baseline ~= snapshot or Live() ~= snapshot.journey then return end
    local ticket = snapshot.pending[spellID]
    if not ticket then return end
    local name = Read(C_Spell and C_Spell.GetSpellName, spellID)
    if Known(spellID) == true and type(name) == "string" and name ~= "" then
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

local function Learned(_, spellID, _, guildPerk)
    spellID = ns.Plain(spellID)
    if not RIDING[spellID] or ns.Plain(guildPerk) ~= false or not baseline
        or baseline.journey ~= Live() or baseline.known[spellID] ~= false
        or baseline.pending[spellID] then return end
    baseline.pending[spellID] = { t = ns.Now(), where = ns.Where() }
    ConfirmLesson(baseline, spellID, 0)
end

local function ActiveName(api, id)
    local ok, name, _, _, active, _, _, _, _, _, _, _, reportedID = pcall(api.GetMountInfoByID, id)
    if not ok or ns.Plain(active) ~= true or ns.Plain(reportedID) ~= id then return end
    name = ns.Plain(name)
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
        local id = ns.Plain(candidate)
        if type(id) == "number" and id > 0 and id < math.huge and id % 1 == 0 then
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
ns.On("SD_SETTING_CHANGED", function(_, key)
    if key == "keepRoute" then Baseline() end
end)
ns.On("SD_ROAD_PAUSE", ResetRide)
ns.On("PLAYER_MOUNT_DISPLAY_CHANGED", ResetRide)
ns.On("PLAYER_REGEN_DISABLED", ResetRide)
ns.On("SD_ROAD_SAMPLE", RoadSample)
if not C_EventUtils or not C_EventUtils.IsEventValid or C_EventUtils.IsEventValid("LEARNED_SPELL_IN_SKILL_LINE") then
    ns.On("LEARNED_SPELL_IN_SKILL_LINE", Learned)
end
