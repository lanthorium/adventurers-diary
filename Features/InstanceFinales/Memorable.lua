-- Encounter IDs from the bundled Forever dungeon catalog. A named
-- finale is explicit, since the order of map markers can include optional
-- bosses and can change independently of what counts as a finale.
local _, ns = ...
local Memory, Dungeons = ns.Memorable, ns.Dungeons
local L, Fmt = ns.L, ns.Fmt

local InstanceFinales = {}
ns.InstanceFinales = InstanceFinales

InstanceFinales.encounters = {
    [33] = { [2755] = true }, -- Archmage Arugal
    [34] = { [2760] = true }, -- Bazil Thredd
    [36] = { [2747] = true }, -- Edwin VanCleef
    [43] = { [592] = true }, -- Mutanus
    [47] = { [2778] = true }, -- Charlga Razorflank
    [48] = { [2767] = true, [2891] = true, [2910] = true }, -- Aku'mai
    [70] = { [554] = true }, -- Archaedas
    [90] = { [2772] = true, [2940] = true }, -- Mekgineer Thermaplugg
    [109] = { [493] = true, [2959] = true, [3584] = true }, -- Shade of Eranikus
    [129] = { [2785] = true }, -- Amnennar
    [189] = { [2779] = true, [447] = true, [448] = true, [450] = true }, -- Scarlet Monastery wings
    [209] = { [600] = true }, -- Chief Ukorz Sandscalp
    [229] = { [275] = true, [3069] = true }, -- Lower and Upper Blackrock Spire
    [230] = { [2790] = true }, -- Emperor Dagran Thaurissan
    [249] = { [1084] = true }, -- Onyxia
    [289] = { [2801] = true }, -- Darkmaster Gandling
    [309] = { [793] = true }, -- Hakkar
    [329] = { [478] = true, [484] = true }, -- Stratholme wings
    [349] = { [429] = true }, -- Princess Theradras
    [389] = { [2735] = true }, -- Bazzalan
    [409] = { [672] = true }, -- Ragnaros
    [429] = { [346] = true, [361] = true, [368] = true }, -- Dire Maul wings
    [469] = { [617] = true }, -- Nefarian
    [509] = { [723] = true }, -- Ossirian
    [531] = { [717] = true }, -- C'Thun
    [533] = { [1114] = true }, -- Kel'Thuzad
}

local function Finale(visit, pull)
    if not pull or not pull.startObserved or not pull.killed or not pull.name
        or (pull.confirmation ~= "ENCOUNTER_END" and pull.confirmation ~= "BOSS_KILL") then return end
    local ids = InstanceFinales.encounters[visit.instanceID]
    if not ids or not ids[pull.id] then return end
    local boss = Dungeons.Boss(visit.instanceID, pull.id)
    if not boss then return end
    local wing = Dungeons.WingOf(visit.instanceID, boss.name)
    if Dungeons.Wings(visit.instanceID) and not wing then return end
    local name = wing and Dungeons.Name(visit.instanceID, wing) or visit.name or Dungeons.Name(visit.instanceID)
    return visit.instanceID .. ":" .. (wing or 0), name
end

local function Source(owner, ref)
    local visit = ns.history.instances[ref.visitID]
    if not visit or visit.me ~= owner then return end
    for _, pull in ipairs(visit.pulls or {}) do
        if pull.memorableID == ref.recordID then return visit, pull end
    end
end

Memory.Register("finale-victory", {
    resolve = function(owner, ref)
        local visit, pull = Source(owner, ref)
        local key, name
        if visit then key, name = Finale(visit, pull) end
        if not key or not name then return end
        return { title = Fmt(L["A first victory in %1$s"], name), context = pull.name, visitID = visit.id,
            record = pull, recordedAt = pull.confirmedAt }
    end,
    qualify = function(owner, ref)
        local visit, pull = Source(owner, ref)
        local key = Finale(visit, pull)
        for _, previous in pairs(ns.history.instances) do
            if previous.me == owner and previous.instanceID == visit.instanceID then
                for _, earlier in ipairs(previous.pulls or {}) do
                    if earlier ~= pull and earlier.stop and earlier.stop <= pull.stop
                        and Finale(previous, earlier) == key then return end
                end
            end
        end
        return { key = key, family = "chapter", ttl = 180 }
    end,
    onClaim = function(owner, ref, view)
        local visit = ns.history.instances[ref.visitID]
        if visit.instanceType == "party" and ns.Journey.Kept() then
            ns.KitKeepsakes.Capture(owner, nil, ref, view.recordedAt)
        end
    end,
})

ns.On("SD_CONFIRMED_ENCOUNTER", function(_, visit, pull, causeKey)
    if not Finale(visit, pull) then return end
    Memory.Commit("finale-victory", {
        ownerGUID = visit.me, ref = { visitID = visit.id, recordID = pull.memorableID }, record = pull,
        occurredAt = pull.confirmedAt, causeKey = causeKey, live = true,
    })
end)
