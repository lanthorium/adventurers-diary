-- Crafting and fishing records contain observed work. A recipe, a stack of
-- goods and an exact item instance answer different questions.
local _, ns = ...
local Journey = ns.Journey
local Work = {}
ns.Workmanship = Work

local LIST, GAP = "workmanship", 120
local FISHING_VISIT_GAP = 15 * 60
local fishingTail = setmetatable({}, { __mode = "k" })
local copies = setmetatable({}, { __mode = "k" })

function Work.List(j)
    return Journey.List(j, LIST)
end

function Work.SeparateFishing(j)
    fishingTail[j] = nil
end

-- Server timestamps have one-second precision. Assign order as a signal
-- arrives, before a chat receipt or recipe lookup waits to settle.
function Work.Observed(j)
    j.workmanshipOrder = (j.workmanshipOrder or 0) + 1
    return j.workmanshipOrder
end

local function Forget(j, guid)
    for _, record in ipairs(Work.List(j)) do
        if guid == nil or record.recipient == guid then record.recipient, record.tradeId, record.tradeSlot = nil, nil, nil end
        if guid == nil or record.patient == guid then record.patient = nil end
    end
    copies[j] = nil
end

Journey.RegisterList(LIST, {
    retain = true,
    forget = Forget,
    historyTrade = function(j, rec, owner) return Work.TransferSource(j, rec, owner) end,
    prune = function(j, now)
        local cutoff = ns.Cutoff(now)
        for _, rec in ipairs(Work.List(j)) do
            local at = rec.kind == "wornGift" and rec.t or rec.tradedAt
            if rec.recipient and (not at or at < cutoff) and not ns.Diary.IsDiary(rec.recipient) then
                rec.recipient, rec.tradeId, rec.tradeSlot = nil, nil, nil
                copies[j] = nil
            end
            if rec.patient and rec.t < cutoff and not ns.Diary.IsDiary(rec.patient) then rec.patient = nil end
        end
    end,
})

function Work.ItemID(link)
    return type(link) == "string" and tonumber(link:match("|Hitem:(%d+)")) or nil
end

function Work.Name(link)
    return type(link) == "string" and link:match("|h%[(.-)%]|h") or nil
end

function Work.RecipeOutputID(recipeID)
    local skill = C_TradeSkillUI
    if not (skill and ns.JourneyID(ns.Plain(recipeID))) then return end
    if skill.GetRecipeOutputItemData then
        local ok, output = pcall(skill.GetRecipeOutputItemData, recipeID)
        output = ok and ns.Plain(output)
        if type(output) == "table" then
            local id = ns.JourneyID(ns.Plain(output.itemID)) or ns.JourneyID(Work.ItemID(ns.Plain(output.hyperlink)))
            if id then return id end
        end
    end
    if skill.GetRecipeSchematic then
        local ok, schematic = pcall(skill.GetRecipeSchematic, recipeID, false)
        schematic = ok and ns.Plain(schematic)
        if type(schematic) == "table" then return ns.JourneyID(ns.Plain(schematic.outputItemID)) end
    end
end

function ns.UI.JourneyText.ItemLinks.RecipeOutput(record)
    return ns.JourneyID(ns.Plain(record.outputItemID)) or Work.RecipeOutputID(record.recipeID)
end

-- A new visit is spatially separate or separated in play. Use map yards
-- where both positions are known; a name alone can group only a short batch.
local function SamePlace(rec, where)
    if rec.mapID ~= where.mapID or rec.subZone ~= where.subZone then return false end
    if not rec.x or not where.x or not rec.y or not where.y then return true end
    local w, h = Journey.MapYards(rec.mapID)
    if not (w and h) then return rec.x == where.x and rec.y == where.y end
    local dx, dy = (rec.x - where.x) * w, (rec.y - where.y) * h
    return dx * dx + dy * dy <= 60 * 60
end

local function Copies(j)
    local list = j and j[LIST]
    if type(list) ~= "table" then return end
    local index = copies[j]
    if not index or index.list ~= list or #list < index.through or list[index.through] ~= index.last then
        index = { list = list, through = 0, any = {}, crafted = {}, gifts = {}, pending = {}, sightings = {} }
        copies[j] = index
    end
    for i = index.through + 1, #list do
        local rec = list[i]
        if rec and rec.kind == "wornGift" and rec.craftGUID then
            index.sightings[rec.craftGUID] = rec
        elseif rec and rec.itemGUID and (rec.kind == "craft" or rec.kind == "enchant") then
            index.any[rec.itemGUID] = rec
            if rec.kind == "craft" then
                index.crafted[rec.itemGUID] = rec
                if rec.itemID and rec.recipient and rec.tradeSlot then
                    local sameItem = ns.ListFor(ns.ListFor(index.gifts, rec.recipient), rec.itemID)
                    sameItem[#sameItem + 1] = rec
                    if not rec.wornGiftAt then ns.ListFor(index.pending, rec.recipient)[rec.itemID] = true end
                end
            end
        end
    end
    index.through, index.last = #list, list[#list]
    return index
end

function Work.Copy(j, guid)
    local index = guid and Copies(j)
    return index and index.any[guid]
end

function Work.CraftedCopy(j, guid)
    local index = guid and Copies(j)
    return index and index.crafted[guid]
end

function Work.WantedGear(j, person)
    local index = Copies(j)
    if not person then return index and next(index.pending) ~= nil end
    return index and index.pending[person] or nil
end

function Work.Wear(j, guid, level, at)
    local rec = Work.CraftedCopy(j, guid)
    if rec and not rec.wear and at >= rec.t then
        rec.wear = { t = at, level = level }
        Journey.Revise(j, LIST, rec)
    end
end

function Work.Transfer(j, guid, partner, row, slot)
    local rec = Work.CraftedCopy(j, guid)
    partner = ns.SafeGUID(partner)
    if not (rec and partner and row and row.context and row.context.tradeId and not rec.tradedAt) then return end
    for _, item in ipairs(row.context.given or {}) do
        if item.slot == slot and item.count == 1 and item.itemGUID == guid then
            rec.recipient, rec.tradeId, rec.tradeSlot, rec.tradedAt = partner, row.context.tradeId, slot, row.time
            copies[j] = nil
            Journey.Revise(j, LIST, rec)
            break
        end
    end
end

local function SameFishingPlace(rec, where)
    return rec.x and rec.y and where.x and where.y and SamePlace(rec, where)
end

function Work.EarlierCatch(j, current, before)
    local list = Work.List(j)
    for i = #list, 1, -1 do
        local rec = list[i]
        if rec.kind == "fish" and (rec.endedAt or rec.t) < before
            and not (rec.custom or rec.inserted or rec.customOf) and SameFishingPlace(rec, current) then
            return rec
        end
    end
end

local function FishingVisit(list, new, where)
    local previous
    for i = #list, 1, -1 do
        local rec = list[i]
        if rec.kind == "fish" then
            previous = previous or rec
            if SameFishingPlace(rec, where) then
                if rec ~= previous and previous.x and previous.y and not SamePlace(previous, where) then
                    new.returned = "moved"
                elseif new.t - rec.endedAt >= FISHING_VISIT_GAP then
                    new.returned = "later"
                end
                break
            end
        end
    end
end

local function FirstCraft(j, seen, rec, list)
    local product = rec.itemID and ("product:" .. rec.itemID)
    local anonymous = rec.itemID and ("craft:" .. rec.itemID)
    local recipe = rec.recipeID and ("recipe:" .. rec.recipeID)
    local productSeen = seen[product] or seen[anonymous]
    local recipeSeen = seen[recipe]
    local delayed = rec.observed and rec.observed < (j.workmanshipOrder or 0)
    local laterProduct, laterRecipe
    if delayed or (product and not productSeen) or (recipe and not recipeSeen) then
        -- Historical saves may only have one of the keys. Read the actual
        -- retained observations. A staged receipt may also settle after a
        -- later, independent result that initially held either first.
        for i = #list, 1, -1 do
            local old = list[i]
            if old.kind == "craft" and not (old.inserted or old.customOf) then
                local later = delayed and old.observed and old.observed > rec.observed
                if product and old.itemID == rec.itemID then
                    productSeen = true
                    if later and old.firstProduct then laterProduct = old end
                end
                if recipe and old.recipeID == rec.recipeID then
                    recipeSeen = true
                    if later and old.firstRecipe then laterRecipe = old end
                end
                if (not product or (productSeen and (not delayed or laterProduct)))
                    and (not recipe or (recipeSeen and (not delayed or laterRecipe))) then break end
            end
        end
    end
    rec.firstProduct = product and (not productSeen or laterProduct ~= nil) or nil
    rec.firstRecipe = recipe and (not recipeSeen or laterRecipe ~= nil) or nil
    if laterProduct then
        laterProduct.firstProduct = nil
        if not (recipe and laterProduct.recipeID) then laterProduct.first = nil end
    end
    if laterRecipe then laterRecipe.firstRecipe, laterRecipe.first = nil, nil end
    if laterProduct then Journey.Revise(j, LIST, laterProduct) end
    if laterRecipe and laterRecipe ~= laterProduct then Journey.Revise(j, LIST, laterRecipe) end
    -- Keep the established story selection policy while recording both
    -- facts. A recipe appearing after anonymous work is not a new product.
    rec.first = (recipe and rec.firstRecipe and not seen[anonymous] or not recipe and rec.firstProduct) or nil
    local key = recipe or anonymous
    if key then seen[key] = true end
    if product then seen[product] = true end
end

local function FirstWork(j, rec, list)
    local seen = j.workmanshipSeen or {}
    j.workmanshipSeen = seen
    if rec.kind == "craft" then FirstCraft(j, seen, rec, list); return end
    if not rec.itemID then return end
    local key = "fish:" .. rec.itemID
    rec.first = not seen[key] or nil
    seen[key] = true
end

function Work.Add(j, rec, where, batch)
    if not (j and type(rec.t) == "number") then return end
    where = where or {}
    rec.subZone, rec.zone = where.subZone, where.zone
    rec.endedAt = rec.t
    local kind = rec.kind
    if kind == "craft" and rec.itemGUID and Work.CraftedCopy(j, rec.itemGUID) then return end
    local list = Work.List(j)
    if kind == "craft" or kind == "fish" then FirstWork(j, rec, list) end
    if kind == "fish" then FishingVisit(list, rec, where) end
    local last = list[#list]
    local product
    if kind == "craft" then
        if batch then
            product = tostring(rec.itemID) .. ":" .. tostring(rec.quality)
            last = batch.rows[product]
            rec.explicitBatch = true
        elseif last and last.explicitBatch then
            last = nil
        end
    end
    if kind == "learn" then
        for _, old in ipairs(list) do
            if old.kind == "learn" and old.recipeID == rec.recipeID then
                local changed
                for _, key in ipairs({ "profession", "skillLine", "recipeName", "name", "outputItemID" }) do
                    if not old[key] and rec[key] then old[key], changed = rec[key], true end
                end
                if changed then Journey.Revise(j, LIST, old) end
                return old
            end
        end
    elseif kind == "craft" or kind == "fish" then
        if last and last.kind == kind and last.itemID == rec.itemID and last.recipeID == rec.recipeID
            and not (last.itemGUID or rec.itemGUID or last.quality ~= rec.quality)
            and (kind ~= "fish" or last == fishingTail[j])
            and not rec.returned and rec.quantity and last.quantity
            and (batch or (rec.t >= last.endedAt and rec.t - last.endedAt <= GAP))
            and (kind ~= "fish" or ns.DayStart(last.t) == ns.DayStart(rec.t))
            and SamePlace(last, where) then
            last.quantity = last.quantity + rec.quantity
            if kind == "craft" then
                last.first = last.first or rec.first
                last.firstProduct = last.firstProduct or rec.firstProduct
                last.firstRecipe = last.firstRecipe or rec.firstRecipe
                last.reagentIDs = last.reagentIDs or rec.reagentIDs
            end
            if rec.t < last.t or (rec.t == last.t and rec.observed and last.observed and rec.observed < last.observed) then
                Journey.Retime(j, LIST, last, rec.t)
                last.level, last.observed = rec.level, rec.observed
            end
            last.endedAt = math.max(last.endedAt, rec.t)
            last.crafts = (last.crafts or 1) + (rec.crafts or 1)
            Journey.Revise(j, LIST, last)
            return last
        end
    end
    local kept = Journey.Append(j, LIST, rec, where)
    if product and not rec.itemGUID then batch.rows[product] = kept end
    if kind == "fish" then fishingTail[j] = kept end
    return kept
end

function Work.FishingHighlight(j, rec, best, contest)
    if rec.kind ~= "fish" or rec.custom or rec.inserted or rec.customOf then return end
    if best and not rec.fishingBest then
        rec.fishingBest = true
    elseif contest and not rec.fishingContest then
        rec.fishingContest = contest
    else
        return
    end
    Journey.Revise(j, LIST, rec)
    return true
end

function Work.Learned(j, recipeID, before, work)
    if not recipeID then return end
    local afterWork = false
    for _, rec in ipairs(Work.List(j)) do
        if rec == work then afterWork = true end
        if rec.kind == "learn" and rec.recipeID == recipeID then
            local earlier = not afterWork
            if work and work.observed and rec.observed then earlier = rec.observed < work.observed end
            if rec.t < before or (rec.t == before and earlier) then return rec end
        end
    end
end

-- A successful cast records the bandage use. Its effect is unknown.
local function BandageUse(rec)
    return rec.kind == "apply"
end

function Work.Important(rec)
    if BandageUse(rec) or rec.kind == "wornGift" then return false end
    return rec.first or rec.returned or rec.fishingBest or rec.fishingContest
        or (rec.crafts or 0) > 1 or rec.kind == "learn"
        or rec.kind == "enchant"
        or (rec.kind == "craft" and (rec.quantity or 0) > 1)
        or rec.itemGUID ~= nil or (rec.kind == "fish" and (rec.quality or 0) >= 2)
end

local function TradeRow(j, item, owner)
    if not (item.recipient and item.tradeId) then return end
    owner = owner or (j == Journey.Mine() and ns.ownGUID)
    local trade
    for _, row in ipairs(ns.Interactions.For(item.recipient) or {}) do
        if row.me == owner and row.type == "trade" and row.context and row.context.tradeId == item.tradeId then
            if trade then return end
            trade = row
        end
    end
    return trade
end

-- Keep the linked transaction resolvable while its raw receipt is present,
-- including when a correction changed what was in the recorded slot.
function Work.TransferSource(j, craft, owner)
    if craft.kind ~= "craft" or not craft.itemGUID or not ns.JourneyID(craft.tradeSlot)
        or type(craft.t) ~= "number" or type(craft.tradedAt) ~= "number" or craft.tradedAt < craft.t
        or craft.custom or craft.customOf or craft.inserted then return end
    return TradeRow(j, craft, owner), craft.tradeSlot
end

function Work.ExactTransfer(j, craft, owner)
    owner = owner or (j == Journey.Mine() and ns.ownGUID)
    if not owner then return end
    local trade, slot = Work.TransferSource(j, craft, owner)
    local ref = trade and ns.History.TradeLineRef(trade, "given", slot)
    if not ref or trade.time ~= craft.tradedAt or ns.History.IsErased(owner, ref)
        or ns.History.IsErased(owner, ns.History.Ref(craft, LIST)) then return end
    local given, outgoing = nil, trade.context.given
    for _, leg in ipairs(type(outgoing) == "table" and outgoing or {}) do
        if type(leg) == "table" and leg.slot == slot then
            if given or leg.count ~= 1 or leg.itemGUID ~= craft.itemGUID then return end
            given = leg
        end
    end
    if given then return trade, given, ref end
end

function Work.OneWayTransfer(trade)
    local context = trade and trade.context
    return context and not next(context.received or {}) and (context.moneyReceived or 0) == 0
end

local function MatchingLink(leg, link)
    local key = leg and ns.GearHistory.LinkKey(leg.link)
    return key and key == ns.GearHistory.LinkKey(link)
end

function Work.GiftWearProof(j, sight, owner)
    if sight.custom or sight.customOf or sight.inserted or ns.History.IsErased(owner, ns.History.Ref(sight, LIST)) then return end
    local craft = sight.recipient and Work.CraftedCopy(j, sight.craftGUID)
    if not (craft and craft.recipient == sight.recipient and craft.itemID == sight.itemID and craft.tradeSlot
        and not (craft.custom or craft.customOf or craft.inserted)
        and craft.tradedAt and sight.t > craft.tradedAt) then return end
    local trade, leg, ref = Work.ExactTransfer(j, craft, owner)
    if not ref then return end
    if sight.certainty == "exact" then
        if sight.itemGUID ~= craft.itemGUID then return end
    elseif sight.certainty ~= "matching" or not MatchingLink(leg, sight.link) then
        return
    end
    return craft, trade, ref
end

-- Without a readable equipped copy ID, a link can prove only that the
-- item is a matching variant. Keep that weaker observation tied to one
-- unambiguous hand-off, even when earlier gifts have already been seen.
local function MatchingGift(j, person, itemID, link)
    local index = Copies(j)
    local gifts = index and index.gifts[person]
    local match
    for _, craft in ipairs(gifts and gifts[itemID] or {}) do
        local _, leg = Work.ExactTransfer(j, craft, ns.ownGUID)
        if MatchingLink(leg, link) then
            if match then return end
            match = craft.itemGUID
        end
    end
    return match
end

function Work.ObserveGiftWear(j, person, itemGUID, link, where, level)
    local itemID = Work.ItemID(link)
    local sight = { kind = "wornGift", t = ns.Now(), level = level, recipient = person,
        itemGUID = itemGUID, craftGUID = itemGUID or MatchingGift(j, person, itemID, link),
        certainty = itemGUID and "exact" or "matching", itemID = itemID, link = link, name = Work.Name(link) }
    local craft = Work.GiftWearProof(j, sight, ns.ownGUID)
    if not craft or craft.wornGiftAt then return end
    local record = Work.Add(j, sight, where)
    if record then
        craft.wornGiftAt = record.t
        copies[j] = nil
        Journey.Revise(j, LIST, craft)
    end
end

local function ItemStory(j, rec, previous)
    if not (j and rec) then return end
    rec = rec.customOf or rec
    if not previous and rec.kind == "craft" and not rec.itemGUID and rec.quantity then
        return { item = rec, work = rec, words = Work.StoryWords,
            learned = Work.Learned(j, rec.recipeID, rec.t, rec) }
    end
    local id, work
    if previous then
        id = rec.was and rec.was.story
    elseif rec.kind == "craft" or rec.kind == "enchant" then
        id, work = rec.itemGUID, rec
    else
        id = rec.itemGUID
    end
    if not id then return end
    work = work or Work.CraftedCopy(j, id) or Work.Copy(j, id)
    if not work or (rec.t < work.t and (previous or work.kind ~= "enchant")) then return end
    local replacement = previous and rec or nil
    local worn = work.wear and work.wear.t
    if not replacement then
        for _, other in ipairs(ns.Upgrades.List(j)) do
            if other.t >= (worn or work.t) and other.was and other.was.story == id then
                replacement = other
                break
            end
        end
    end
    local latest = Work.Copy(j, id)
    local trade
    if work.tradeSlot then trade = Work.ExactTransfer(j, work)
    else trade = TradeRow(j, work) end
    local index = work.wornGiftAt and Copies(j)
    local sight = index and index.sightings[id]
    local seenWearing = sight and Work.GiftWearProof(j, sight, ns.ownGUID) and sight or nil
    return { item = work, work = work, replacement = replacement, words = Work.StoryWords,
        enchanted = work.kind == "craft" and latest and latest.kind == "enchant" and latest.t >= work.t,
        learned = Work.Learned(j, work.recipeID, work.t, work), trade = trade, person = trade and work.recipient,
        oneWayTrade = Work.OneWayTransfer(trade), seenWearing = seenWearing }
end

ns.Upgrades.RegisterStorySource({ resolve = ItemStory, tracks = Work.Copy })

ns.JourneyRecap.RegisterMoment("workmanship", {
    order = 65, list = LIST, field = "work", rank = 4, light = true, outingActivity = true,
    contextOnly = function(rec) return BandageUse(rec) or (rec.kind == "wornGift" and not rec.recipient) end,
    chapterEvidence = function(rec)
        if rec.kind == "craft" or rec.kind == "enchant" or rec.kind == "fish" then
            local name = rec.profession or (rec.kind == "fish" and ns.L["Fishing"])
            return { kind = "profession", key = "profession:" .. (rec.profession or rec.kind),
                id = rec.diaryRecordID or rec.t, name = name }
        end
    end,
    moment = function(j, rec, own)
        if not Work.Important(rec) then return nil end
        local mapID, x, y = own(j, rec.mapID, rec.x, rec.y, rec.t)
        return { kind = "workmanship", t = rec.t, work = rec }, mapID, x, y
    end,
    searchItem = true,
    searchTerms = function(rec, add)
        add(rec.profession)
        if rec.recipeName and rec.name ~= rec.recipeName then add(rec.recipeName) end
    end,
})
