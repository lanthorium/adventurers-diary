local _, ns = ...
local WorldMoments, Plain = ns.WorldMoments, ns.Plain
local VIOLET_DUST, SAYGE = 1328348, 14822
local EGG = { [113768] = true, [113769] = true, [113770] = true, [113771] = true, [113772] = true }
local FAIR_MAP = { [1429] = true, [1412] = true }

-- A repeated notification can name the same cast, egg or conversation.
-- The native receipt is enough for the recorded action, not its rewards.
local function Remember(journey, where, record, window)
    if not where.mapID then return end
    local now = ns.Now()
    for _, prior in ipairs(WorldMoments.Recent(journey, now - window, now + 1)) do
        if prior.kind == record.kind and prior.receipt == record.receipt and prior.mapID == where.mapID then return end
    end
    record.t = now
    WorldMoments.Add(journey, record, where)
end

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, cast, spell)
    if Plain(unit) ~= "player" or Plain(spell) ~= VIOLET_DUST then return end
    local journey = WorldMoments.Live()
    if not journey then return end
    cast = Plain(cast)
    Remember(journey, WorldMoments.Where(), { kind = "violetDust", spellID = VIOLET_DUST,
        receipt = type(cast) == "string" and cast or nil }, 60)
end)

ns.On("GOSSIP_SHOW", function()
    local journey = WorldMoments.Live()
    if not journey then return end
    -- The interaction token can refer to a different NPC than the selected target.
    local actor = Plain(UnitGUID("npc"))
    if ns.NpcID(actor) ~= SAYGE then return end
    local where = WorldMoments.Where()
    if FAIR_MAP[where.mapID] then
        Remember(journey, where, { kind = "faireTalk", npcID = SAYGE, receipt = actor }, 20 * 60)
    end
end)

ns.On("LOOT_OPENED", function(_, _, fromItem)
    if Plain(fromItem) ~= false or not (GetNumLootItems and GetLootSourceInfo) then return end
    local journey = WorldMoments.Live()
    if not journey then return end
    local count = Plain(GetNumLootItems())
    if type(count) ~= "number" or count < 1 or count > 40 then return end
    -- A single readable source identifies the opened object. Mixed or
    -- unidentifiable loot windows cannot identify a personal egg opening.
    local source, objectID
    for slot = 1, count do
        local guid, _, extra = GetLootSourceInfo(slot)
        guid, extra = Plain(guid), Plain(extra, false)
        if type(guid) ~= "string" or extra ~= nil or (source and source ~= guid) then return end
        objectID = tonumber(guid:match("^GameObject%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"))
        if not EGG[objectID] then return end
        source = guid
    end
    if source then
        Remember(journey, WorldMoments.Where(), { kind = "noblegardenEgg", objectID = objectID, receipt = source }, 60)
    end
end)
