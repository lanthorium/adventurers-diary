-- An explicit observation of the player's equipment, independent of the
-- upgrade detector and of the date of any outing it is attached to.
local _, ns = ...
local Kit, Memories = {}, ns.JournalMemories
ns.KitKeepsakes = Kit

local loading, world = false, 0
ns.On("PLAYER_LEAVING_WORLD", function() loading, world = true, world + 1 end)
ns.On("PLAYER_ENTERING_WORLD", function() loading, world = false, world + 1 end)

function Kit.Day(at)
    local clock = date("*t", at)
    return (time or os.time)({ year = clock.year, month = clock.month, day = clock.day, hour = 0 })
end

function Kit.Slots()
    return ns.Upgrades.SLOTS
end

local function Read(method, ...)
    if not method then return end
    local ok, value = pcall(method, ...)
    if not ok or ns.IsSecret(value) then return nil, true end
    return value
end

local function Player(owner)
    return ns.SafeGUID(Read(UnitGUID, "player")) == owner
end

local function ItemString(link)
    if type(link) ~= "string" or #link > 1024 then return end
    return link:match("|H(item:[%d:%-]+)|h") or link:match("^(item:[%d:%-]+)$")
end

local function Variant(itemString)
    local fields = {}
    for field in (itemString:sub(6) .. ":"):gmatch("([^:]*):") do fields[#fields + 1] = field end
    if #fields < 7 or (fields[7] ~= "" and not tonumber(fields[7])) then return end
    local bonus = fields[13] and fields[13] ~= "" and tonumber(fields[13])
    if fields[13] and fields[13] ~= "" and (not bonus or bonus < 0 or bonus > #fields - 13) then return end
    bonus = bonus or 0
    for i = 1, bonus do
        if not tonumber(fields[13 + i]) then return end
    end
    return ns.Upgrades.Key(itemString)
end

local function Clean(value, limit)
    value = ns.Plain(value)
    if type(value) ~= "string" then return end
    value = value:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        :gsub("|H[^|]*|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|A.-|a", "")
        :gsub("%c", " "):gsub("|", "")
    return ns.Diary.Clean(value, limit)
end

local function Worn(slot)
    local link, hidden = Read(GetInventoryItemLink, "player", slot)
    local itemString = ItemString(link)
    local linkID = itemString and ns.JourneyID(tonumber(itemString:match("^item:(%d+)")))
    local itemID, hiddenID = Read(GetInventoryItemID, "player", slot)
    local id = ns.JourneyID(itemID)
    local items = C_Item or {}
    local location = ItemLocation and Read(ItemLocation.CreateFromEquipmentSlot, ItemLocation, slot)
    local exists = location and Read(items.DoesItemExist, location)
    if exists == false then
        return { state = (linkID or id or hidden or hiddenID) and "unknown" or "empty" }
    end
    if not (exists == true or linkID or id) then return { state = "unknown" } end
    id = id or (location and ns.JourneyID(Read(items.GetItemID, location)))

    local guid = location and Memories.ItemRef(Read(items.GetItemGUID, location))
    if id and linkID and id ~= linkID then return { state = "partial" } end
    return {
        state = "partial",
        id = id or linkID,
        link = linkID and link or nil,
        variant = linkID and Variant(itemString) or nil,
        guid = guid,
    }
end

local function SameRead(a, b)
    return a.state == b.state and a.link == b.link and a.id == b.id and a.guid == b.guid
end

-- A tooltip from a previous item load can reach the same slot. Require the
-- exact item string (including modifiers the inventory key omits) and, when
-- supplied, the actual copy. Do not fetch a generic tooltip by item ID.
local function Tooltip(owner, slot, item)
    local api = C_TooltipInfo
    if not (api and item.link) then return end
    if not Player(owner) or not SameRead(item, Worn(slot)) then return end
    local data = Read(api.GetInventoryItem, "player", slot)
    local fromLink = not data or (type(data) == "table" and not ns.IsSecret(data.hyperlink) and data.hyperlink == nil)
    if fromLink then data = Read(api.GetHyperlink, item.link, nil, nil, true) end
    if type(data) ~= "table" or not Player(owner) or not SameRead(item, Worn(slot)) then return end
    if ns.IsSecret(data.guid) or ns.IsSecret(data.id) or ns.IsSecret(data.hyperlink) then return end
    if data.guid ~= nil and not (item.guid and Memories.ItemRef(data.guid) == item.guid) then return end
    if data.id ~= nil and data.id ~= item.id then return end
    if data.hyperlink ~= nil then
        if ItemString(data.hyperlink) ~= ItemString(item.link) then return end
    elseif not (fromLink and data.id == item.id) then return end

    local lines = ns.Plain(data.lines)
    if type(lines) ~= "table" then return end
    local words, omitted = {}, false
    local sellPrice = Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.SellPrice
    for i = 1, math.min(#lines, 64) do
        local line = ns.Plain(lines[i])
        if type(line) ~= "table" then
            omitted = true
        elseif not sellPrice or ns.Plain(line.type) ~= sellPrice then
            omitted = omitted or ns.IsSecret(line.leftText) or ns.IsSecret(line.rightText)
            local left, right = Clean(line.leftText, 512), Clean(line.rightText, 512)
            if left and right then words[#words + 1] = left .. "   " .. right
            elseif left or right then words[#words + 1] = left or right end
        end
    end
    if #words > 0 then
        local titleOnly = #words == 1 and words[1] == item.name
        return words, omitted or #lines > 64 or titleOnly
    end
end

local function OwnerKits(owner)
    local book = ns.history and ns.history.kitKeepsakes
    local own = type(book) == "table" and book[ns.SafeGUID(owner)]
    return type(own) == "table" and own or nil
end

function Kit.Get(owner, id)
    local own = OwnerKits(owner)
    return own and own[ns.JourneyID(id)]
end

function Kit.List(owner, day)
    local result = {}
    for _, kit in pairs(OwnerKits(owner) or {}) do
        if not day or day == kit.day then result[#result + 1] = kit end
    end
    table.sort(result, function(a, b)
        if a.at ~= b.at then return a.at > b.at end
        return a.id > b.id
    end)
    return result
end

function Kit.ForOuting(owner, day, ref, entryRef, aliases)
    local result = {}
    if not ns.JourneyID(ref) then return result end
    for _, kit in ipairs(Kit.List(owner)) do
        local linked = kit.association
        if linked and ((linked.entryRef and (linked.entryRef == entryRef or aliases and aliases[linked.entryRef]))
            or (not linked.entryRef and linked.day == day and linked.ref == ref)) then
            result[#result + 1] = kit
        end
    end
    return result
end

local function Association(value)
    if type(value) ~= "table" or not ns.JourneyID(value.day) or not ns.JourneyID(value.ref) then return end
    local key = Memories.OutingRowRef(value.ref, value.entryRef)
    return { day = value.day, ref = value.ref, entryRef = type(key) == "string" and key or nil }
end

function Kit.Capture(owner, association, victory, confirmedAt)
    owner = ns.SafeGUID(owner)
    if not (owner and owner == ns.ownGUID and ns.history and Player(owner)) or ns.dbReadOnly then return end
    local book, generation, zoneLoad, at = ns.db, ns.wipeGeneration, world, confirmedAt or ns.Now()
    local observed, requests, hasEvidence = {}, {}, false
    for _, slot in ipairs(Kit.Slots()) do
        observed[slot] = loading and { state = "unknown" } or Worn(slot)
        if observed[slot].state ~= "unknown" then hasEvidence = true end
    end
    if victory and not hasEvidence then return end
    for _, slot in ipairs(Kit.Slots()) do
        local item = observed[slot]
        if item.state == "partial" then
            local items = C_Item or {}
            local name = item.link and item.link:match("|h%[(.-)%]|h")
            item.name = Clean(name or (item.id and Read(items.GetItemNameByID, item.id)), 256)
            local icon = item.id and Read(items.GetItemIconByID, item.id)
            item.icon = ns.JourneyID(icon)
            local lines, omitted = Tooltip(owner, slot, item)
            item.lines = lines
            if item.variant and lines and not omitted then item.state = "readable" end
            if item.id and item.state == "partial" then requests[item.id] = true end
        end
    end
    if ns.db ~= book or ns.wipeGeneration ~= generation or world ~= zoneLoad
        or ns.ownGUID ~= owner or not Player(owner) then return end

    local id = ns.NewJourneyID()
    if not id then return end
    local kits = ns.history.kitKeepsakes or {}
    local own = kits[owner] or {}
    local kit = { id = id, at = at, day = Kit.Day(at), slots = observed, association = Association(association) }
    if victory then kit.victory = { visitID = victory.visitID, recordID = victory.recordID } end
    own[id], kits[owner], ns.history.kitKeepsakes = kit, own, kits
    ns.Touch()
    -- Warm the cache for another capture. A late response never rewrites an
    -- observation, even if the player is still wearing the same kit.
    for itemID in pairs(requests) do Read(C_Item and C_Item.RequestLoadItemDataByID, itemID) end
    return kit
end

function Kit.SetNote(owner, id, text)
    text = ns.Plain(text)
    if ns.dbReadOnly or owner ~= ns.ownGUID or type(text) ~= "string" then return false end
    local kit = Kit.Get(owner, id)
    if not kit then return false end
    text = ns.Diary.Clean(text, Memories.NOTE_BYTES)
    if text == kit.note then return false end
    kit.note = text
    ns.Touch()
    return true
end

function Kit.Remove(owner, id)
    if ns.dbReadOnly or owner ~= ns.ownGUID or not Kit.Get(owner, id) then return false end
    local own = OwnerKits(owner)
    own[id] = nil
    if not next(own) then ns.history.kitKeepsakes[owner] = nil end
    ns.Touch()
    return true
end

local function Difference(a, b)
    if a.state == "unknown" or b.state == "unknown" then return "unknown" end
    if a.state == "empty" then return b.state == "empty" and "empty" or "equipped" end
    if b.state == "empty" then return "removed" end
    if a.id and b.id and a.id ~= b.id then return "item" end
    if a.variant and b.variant and a.variant ~= b.variant then return "variant" end
    if a.guid and b.guid then return a.guid == b.guid and "same-copy" or "copy" end
    if a.variant and a.variant == b.variant then return "same-variant" end
    if a.id and a.id == b.id then return "same-type" end
    return "unknown"
end

function Kit.Compare(owner, firstID, secondID)
    local first, second = Kit.Get(owner, firstID), Kit.Get(owner, secondID)
    if not (first and second and first ~= second) then return end
    local result = {}
    for _, slot in ipairs(Kit.Slots()) do
        local a = first.slots[slot] or { state = "unknown" }
        local b = second.slots[slot] or { state = "unknown" }
        result[#result + 1] = { slot = slot, before = a, after = b, status = Difference(a, b) }
    end
    return result
end

local function Destination(owner, record, domain, kind, at)
    local ref = ns.History.Ref(record, domain)
    local row = ref and ns.History.Resolve(owner, ref)
    if row and not row.hidden and row.record == record then return { kind = kind, ref = ref, at = at } end
end

local function Encounter(owner, boss, through)
    if not (boss and boss.instanceID and type(boss.t) == "number" and boss.t <= through) then return end
    local found, ambiguous
    local visits = boss.visitID and { ns.history.instances[boss.visitID] } or ns.History.ContextRecords(owner).visits
    for _, visit in ipairs(visits) do
        if visit.me == owner and visit.instanceID == boss.instanceID then
            for _, pull in ipairs(visit.pulls or {}) do
                if pull.confirmedAt == boss.t and pull.name == boss.name and pull.startObserved and not pull.secret
                    and (pull.confirmation == "ENCOUNTER_END" or pull.confirmation == "BOSS_KILL")
                    and ns.Instances.PullOutcome(pull) == "success" then
                    if found then ambiguous = true end
                    found = visit
                end
            end
        end
    end
    if found and not ambiguous then return Destination(owner, found, "visits", "encounter", found.startedAt) end
end

function Kit.Source(owner, item, through, available)
    local Upgrades = ns.Upgrades
    local guid = item and Memories.ItemRef(item.guid)
    local j = guid and ns.Journey.For(owner)
    if not (j and ns.JourneyID(through)) or j.test then return end
    local story = j.gearStories and j.gearStories[guid]
    local origin = story and story.origin
    local quest = origin and origin.questRef and ns.History.Resolve(owner, origin.questRef)
    if quest and not quest.hidden and quest.domain == "questEpisodes" and quest.record.state == "turnedIn"
        and not quest.record.custom and quest.record.questID == origin.questID
        and quest.at <= through and type(origin.time) == "number" and origin.time <= through then
        local acquisition = { kind = "acquisition", ref = origin.questRef, at = quest.at }
        if not available or available(acquisition) then return acquisition end
    end
    for _, rec in ipairs(Upgrades.List(j)) do
        if rec.itemGUID == guid and not (rec.custom or rec.customOf or rec.inserted)
            and type(rec.t) == "number" and rec.t <= through then
            local trade = rec.tradeId and Upgrades.TradeStory(j, rec)
            trade = trade and trade.trade
            if trade and trade.time <= rec.t then
                local acquired = Destination(owner, trade, "interactions", "acquisition", trade.time)
                if acquired and (not available or available(acquired)) then return acquired end
            end
            local wear = Destination(owner, rec, "upgrades", "wear", rec.t)
            if wear and (not available or available(wear)) then return wear end
        end
    end
    local encounter = Encounter(owner, story and story.boss, through)
    if encounter and (not available or available(encounter)) then return encounter end
end
