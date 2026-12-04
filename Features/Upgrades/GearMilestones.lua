-- An encounter records which physical copies were equipped when it ended.
local _, ns = ...
local Journey = ns.Journey

local function EquippedGUID(slot)
    local location = ItemLocation:CreateFromEquipmentSlot(slot)
    if C_Item.DoesItemExist and ns.Plain(C_Item.DoesItemExist(location)) ~= true then return end
    local ok, guid = pcall(C_Item.GetItemGUID, location)
    guid = ok and ns.Plain(guid)
    if type(guid) == "string" and guid:match("^Item%-") then return guid end
end

ns.On("SD_CONFIRMED_ENCOUNTER", function(_, visit, pull)
    if ns.dbReadOnly or not pull.name or visit.me ~= ns.ownGUID
        or not (C_Item and C_Item.GetItemGUID and ItemLocation and ItemLocation.CreateFromEquipmentSlot) then return end
    local j = Journey.Kept()
    if not j then return end

    local changed
    for _, slot in ipairs(ns.Upgrades.SLOTS) do
        local guid = EquippedGUID(slot)
        if guid then
            j.gearStories = j.gearStories or {}
            local story = j.gearStories[guid] or {}
            if not story.boss then
                story.boss = { name = pull.name, visitID = visit.id, instanceID = visit.instanceID, instanceName = visit.name,
                    t = pull.confirmedAt }
                j.gearStories[guid] = story
                changed = true
            end
        end
    end
    if changed then Journey.Touch() end
end)
