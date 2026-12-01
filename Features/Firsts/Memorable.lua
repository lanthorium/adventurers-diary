local _, ns = ...
local Firsts, Memory = ns.Firsts, ns.Memorable
local L = ns.L
local qualities = { uncommon = 2, rare = 3, epic = 4 }
local titles = { uncommon = L["Uncommon gear found"], rare = L["Rare gear found"], epic = L["Epic gear found"] }
local slots = {
    INVTYPE_HEAD = true, INVTYPE_NECK = true, INVTYPE_SHOULDER = true, INVTYPE_CLOAK = true,
    INVTYPE_CHEST = true, INVTYPE_ROBE = true, INVTYPE_WRIST = true, INVTYPE_HAND = true, INVTYPE_WAIST = true,
    INVTYPE_LEGS = true, INVTYPE_FEET = true, INVTYPE_FINGER = true, INVTYPE_TRINKET = true,
    INVTYPE_WEAPON = true, INVTYPE_2HWEAPON = true, INVTYPE_WEAPONMAINHAND = true, INVTYPE_WEAPONOFFHAND = true,
    INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true, INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true,
    INVTYPE_THROWN = true, INVTYPE_RELIC = true,
}

-- nil means the metadata may still arrive. Class and slot together rule
-- out recipes, bags and cosmetic items even if an equip location is set.
local function Equipment(item)
    if type(item.classID) ~= "number" or type(item.equipLoc) ~= "string" then return nil end
    if (item.classID == 2 or item.classID == 4) and type(item.subclassID) ~= "number" then return nil end
    return (item.classID == 2 or item.classID == 4) and slots[item.equipLoc] == true
        and not (item.classID == 2 and item.subclassID == 20)
        and not (item.classID == 4 and item.subclassID == 5)
end

local function Metadata(id)
    if not (C_Item and C_Item.GetItemInfoInstant) then return {} end
    local _, _, _, slot, _, class, subclass = C_Item.GetItemInfoInstant(id)
    return { equipLoc = ns.Plain(slot), classID = ns.Plain(class), subclassID = ns.Plain(subclass) }
end

local function ItemID(link)
    return tonumber(type(link) == "string" and link:match("item:(%d+)") or nil)
end

local function Record(owner, ref)
    local journey = ns.Journey.For(owner)
    local record = journey and journey.firsts and journey.firsts[ref.kind]
    if type(record) == "table" and record.t == ref.t and record.equipmentDiscovery then return record end
end

Memory.Register("equipment-quality", {
    resolve = function(owner, ref)
        local record = Record(owner, ref)
        local name = record and record.link and record.link:match("%[(.-)%]")
        if not name or name == "" then return nil end
        return { title = titles[ref.kind], context = name, level = record.level, record = record,
            recordedAt = record.t, mapID = record.mapID }
    end,
    qualify = function(_, ref)
        return { key = tostring(qualities[ref.kind]), family = "discovery", ttl = 90 }
    end,
})

function Firsts.ObserveEquipmentBaseline(journey, items)
    for _, item in ipairs(items) do
        if type(item.quality) == "number" and item.quality >= 2 and Equipment(item) then
            journey.firstsEquipmentBaseline = math.max(journey.firstsEquipmentBaseline or 0, item.quality)
        end
    end
end

local late = {}

local function Try(journey, record, kind, item)
    if ns.Journey.For(ns.ownGUID) ~= journey or journey.firsts[kind] ~= record then return false end
    local now = ns.Now()
    local quality = qualities[kind]
    if not quality or now < record.t or now - record.t >= 90 then return false end
    if (journey.firstsEquipmentBaseline or 0) > quality then return false end
    local equipment = Equipment(item)
    if equipment == nil then return nil, ItemID(record.link) end
    if not equipment then return false end
    for higher, rank in pairs(qualities) do
        local prior = journey.firsts[higher]
        if rank > quality and type(prior) == "table" and prior.t <= record.t then
            if prior.equipmentDiscovery then return false end
            local id = ItemID(prior.link)
            if id then
                local higherEquipment = Equipment(Metadata(id))
                if higherEquipment == nil then return nil, id end
                if higherEquipment then return false end
            end
        end
    end
    record.equipmentDiscovery = true
    ns.Journey.Touch()
    return Memory.Commit("equipment-quality", {
        ownerGUID = ns.ownGUID, ref = { kind = kind, t = record.t }, occurredAt = record.t, record = record,
        causeKey = ("item-first:%s:%d"):format(kind, record.t), live = true,
    })
end

local function Request(id)
    if id and C_Item and C_Item.RequestLoadItemDataByID then
        pcall(C_Item.RequestLoadItemDataByID, id)
    end
end

function Firsts.FinalizeEquipment(journey, record, kind, item)
    if not qualities[kind] then return end
    local considered, waitingFor = Try(journey, record, kind, item)
    if considered == nil and waitingFor then
        late[kind] = { journey = journey, record = record, id = item.itemID, waitingFor = waitingFor,
            expiresAt = GetTime() + 90 }
        Request(waitingFor)
    end
end

ns.On("ITEM_DATA_LOAD_RESULT", function(_, id, success)
    id, success = ns.Plain(id), ns.Plain(success)
    if success ~= true then return end
    for kind, request in pairs(late) do
        if GetTime() >= request.expiresAt then
            late[kind] = nil
        elseif request.waitingFor == id then
            local considered, waitingFor = Try(request.journey, request.record, kind, Metadata(request.id))
            if considered ~= nil or not waitingFor then
                late[kind] = nil
            elseif waitingFor ~= id then
                request.waitingFor = waitingFor
                Request(waitingFor)
            end
        end
    end
end)
ns.On("SD_MEMORABLE_INVALIDATED", function(_, _, all)
    if all then late = {} end
end)
