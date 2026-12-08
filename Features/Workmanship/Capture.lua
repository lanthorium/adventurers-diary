-- The Forever craft-result event says what was made. A begun recipe
-- supplies context only; it does not count as a completed craft. A
-- created-item chat receipt covers clients that don't yield a result.
local _, ns = ...
local Work, Journey = ns.Workmanship, ns.Journey
local CRAFT_WINDOW, ECHO_WINDOW, LATE_ECHO_WINDOW = 45, 2, 10
local begun, fish, fishLoot, equippedReady, loadingWorld
local craftAttempt = 0
local receipts, results = {}, {}
local seenSignals, learning, enchants, bandages = {}, {}, {}, {}

local function PlainTable(value)
    value = ns.Plain(value)
    return type(value) == "table" and value or nil
end

local function Positive(value)
    value = ns.Plain(value)
    return type(value) == "number" and value > 0 and value or nil
end

local function Word(value)
    value = ns.Plain(value)
    return type(value) == "string" and value ~= "" and value or nil
end

local function ItemGUID(value)
    value = Word(value)
    return value and value:match("^Item%-") and value or nil
end

local function Here()
    local where = ns.Where()
    local mapID, x, y = ns.ZoneWhere()
    where.mapID, where.x, where.y = mapID, x, y
    return where
end

local function Level()
    return Positive(UnitLevel("player"))
end

local function Reset(keepResults)
    begun, fish, fishLoot, bandages = nil, nil, nil, {}
    if keepResults then
        for id, ticket in pairs(learning) do
            if not ticket.confirmed then learning[id] = nil end
        end
    else
        craftAttempt = 0
        receipts, results, seenSignals, learning, enchants = {}, {}, {}, {}, {}
    end
end

-- Also forget pending observations if the route setting has been turned
-- off, or if the active route was replaced.
local route
local function Live()
    local j = Journey.Kept()
    if route ~= j then route = j; Reset() end
    return j
end

local function FixedReagents(get, id)
    if type(get) ~= "function" then return end
    local ok, schematic = pcall(get, id, false)
    schematic = ok and PlainTable(schematic)
    local ids = {}
    for _, slot in ipairs(schematic and PlainTable(schematic.reagentSlotSchematics) or {}) do
        slot = PlainTable(slot)
        if slot and not ns.IsSecret(slot.required) and not ns.IsSecret(slot.reagentType)
            and slot.required ~= false and (slot.reagentType == nil or slot.reagentType == 1)
            and (slot.required == true or ns.JourneyID(ns.Plain(slot.quantityRequired))) then
            local reagents = PlainTable(slot.reagents)
            local reagent = reagents and #reagents == 1 and PlainTable(reagents[1])
            local itemID = reagent and ns.JourneyID(ns.Plain(reagent.itemID))
            if itemID then ids[#ids + 1] = itemID end
        end
    end
    return ids[1] and ids or nil
end

local function Recipe(id, forCraft)
    local skill = C_TradeSkillUI
    if not (id and skill and skill.GetRecipeInfo) then return nil end
    local info = PlainTable(skill.GetRecipeInfo(id))
    if not info then return nil end
    local profession = skill.GetProfessionInfoByRecipeID and PlainTable(skill.GetProfessionInfoByRecipeID(id))
    return {
        id = id, name = Word(info.name), learned = ns.Plain(info.learned) == true,
        output = forCraft and Work.RecipeOutputID(id),
        reagentIDs = forCraft and FixedReagents(skill.GetRecipeSchematic, id) or nil,
        profession = profession and Word(profession.professionName),
        skillLine = profession and Positive(profession.professionID),
    }
end

-- A stale selection in the crafting window isn't evidence. Only use the
-- begun recipe while it could still be producing this particular item.
local function Context(itemID, now)
    if not begun or now - begun.t > CRAFT_WINDOW or (begun.stopped and now - begun.stopped > ECHO_WINDOW) then return end
    local recipe = begun.recipe
    if not (recipe and recipe.output and recipe.name and recipe.profession and recipe.skillLine) then
        local details = Recipe(begun.id, true)
        if not recipe then
            recipe = details
        elseif details and (not recipe.output or not details.output or details.output == recipe.output) then
            for _, key in ipairs({ "output", "name", "profession", "skillLine", "reagentIDs" }) do
                recipe[key] = recipe[key] or details[key]
            end
        end
    end
    if not recipe then return end
    begun.recipe = recipe
    if recipe.output == itemID then
        begun.t = now
        return recipe, begun
    end
end

local function Write(j, kind, receipt)
    local recipe = receipt.recipe
    return Work.Add(j, { t = receipt.t, level = receipt.level, kind = kind,
        observed = receipt.observed,
        itemID = receipt.itemID, name = Work.Name(receipt.link), link = receipt.link,
        quantity = receipt.quantity, quality = receipt.quality, itemGUID = receipt.itemGUID,
        recipeID = recipe and recipe.id, recipeName = recipe and recipe.name,
        profession = recipe and recipe.profession, skillLine = recipe and recipe.skillLine,
        reagentIDs = recipe and recipe.reagentIDs,
    }, receipt.where, receipt.batch)
end

local function Capture(link, itemID, quantity)
    return { link = link, itemID = itemID, quantity = quantity, t = ns.Now(), where = Here(), level = Level(),
        attempt = craftAttempt,
        quality = C_Item and C_Item.GetItemQualityByID and Positive(C_Item.GetItemQualityByID(itemID)) or nil }
end

local function Compatible(result, receipt)
    if result.attempt ~= receipt.attempt or result.itemID ~= receipt.itemID
        or (result.quality and receipt.quality and result.quality ~= receipt.quality) then return false end
    local original = result.link and result.link:match("|H(item:[^|]+)|h")
    local echoed = receipt.link and receipt.link:match("|H(item:[^|]+)|h")
    return not (original and echoed) or original == echoed
end

local function Spend(j, result, receipt)
    local matched = math.min(result.remaining, receipt.remaining)
    result.remaining, receipt.remaining = result.remaining - matched, receipt.remaining - matched
    if not result.link then
        result.link = receipt.link
        local record = result.record
        if record and not record.link then
            record.link, record.name = receipt.link, record.name or Work.Name(receipt.link)
            Journey.Revise(j, "workmanship", record)
        end
    end
end

-- Either channel can arrive first, and a prompt line can aggregate several
-- results or divide one. Each unit can corroborate the other channel once.
local function MatchPrompt(j, observed, isResult)
    local candidates = isResult and receipts or results
    local i, matched = 1, false
    while observed.remaining > 0 and i <= #candidates do
        local candidate = candidates[i]
        local result = isResult and observed or candidate
        local receipt = isResult and candidate or observed
        local elapsed = observed.t - candidate.t
        if elapsed >= 0 and elapsed <= ECHO_WINDOW and Compatible(result, receipt) then
            Spend(j, result, receipt)
            matched = true
            if candidate.remaining == 0 then table.remove(candidates, i) else i = i + 1 end
        else
            i = i + 1
        end
    end
    return matched
end

-- Neither a result operation ID nor a chat line ID is shared across the
-- channels. A late echo needs one compatible result within a witnessed
-- recipe attempt, without a place conflict, that can explain the whole line.
local function MatchLate(j, receipt)
    local candidate
    for i, result in ipairs(results) do
        local a, b = result.where, receipt.where
        if receipt.t - result.t > ECHO_WINDOW and result.recipe and Compatible(result, receipt)
            and (not (a.mapID and b.mapID) or a.mapID == b.mapID)
            and (not (a.subZone and b.subZone) or a.subZone == b.subZone) then
            if candidate then return end
            candidate = i
        end
    end
    local result = results[candidate]
    if result and result.remaining >= receipt.remaining then
        Spend(j, result, receipt)
        if result.remaining == 0 then table.remove(results, candidate) end
    end
end

local function WriteCraftReceipt(j, rec)
    rec.quantity = rec.remaining
    Write(j, "craft", rec)
end

local function FlushReceipts(j, now)
    local i = 1
    while i <= #receipts do
        local pending = receipts[i]
        if not now or now - pending.t > ECHO_WINDOW then
            table.remove(receipts, i)
            WriteCraftReceipt(j, pending)
        else
            i = i + 1
        end
    end
end

local function ObserveCraft(j, rec, isResult)
    -- Settle older independent observations before a later result can
    -- claim the first recorded product. Timers may run after the next event.
    FlushReceipts(j, rec.t)
    for i = #results, 1, -1 do
        if rec.t - results[i].t > LATE_ECHO_WINDOW then table.remove(results, i) end
    end
    rec.remaining = rec.quantity
    local matched = MatchPrompt(j, rec, isResult)
    if isResult then
        rec.record = Write(j, "craft", rec)
        if rec.record and rec.remaining > 0 then results[#results + 1] = rec end
        return
    end
    if not matched then MatchLate(j, rec) end
    if rec.remaining == 0 then return end
    rec.recipe, rec.batch = Context(rec.itemID, rec.t)
    rec.observed = Work.Observed(j)
    receipts[#receipts + 1] = rec
    ns.After(ECHO_WINDOW, function()
        if Live() ~= j then return end
        for i, pending in ipairs(receipts) do
            if pending == rec then
                table.remove(receipts, i)
                WriteCraftReceipt(j, rec)
                break
            end
        end
    end)
end

local function EnchantID(link)
    return link and Positive(tonumber(link:match("|Hitem:%d+:(%d+):")))
end

local function KeepEnchant(j, rec, guid)
    local enchant = EnchantID(rec.link)
    if not (guid and enchant and C_Item and C_Item.GetItemLinkByGUID) then return end
    enchants[guid] = rec
    local function Check(tries)
        if Live() ~= j or enchants[guid] ~= rec then return end
        if loadingWorld then rec.resume = Check; return end
        local existing = Word(C_Item.GetItemLinkByGUID(guid))
        if Work.ItemID(existing) == rec.itemID and EnchantID(existing) == enchant then
            enchants[guid] = nil
            rec.link, rec.itemGUID, rec.quantity = existing, guid, nil
            Write(j, "enchant", rec)
        elseif tries < 2 then
            ns.After(0.5, function() Check(tries + 1) end)
        else
            enchants[guid] = nil
        end
    end
    Check(0)
end

local function Seen(key, now)
    if not key then return false end
    for name, at in pairs(seenSignals) do
        if now - at > CRAFT_WINDOW then seenSignals[name] = nil end
    end
    if seenSignals[key] then return true end
    seenSignals[key] = now
    return false
end

local function SingleCopy(id)
    if not C_Item then return false end
    local maximum = C_Item.GetItemMaxStackSizeByID and Positive(C_Item.GetItemMaxStackSizeByID(id))
    if maximum then return maximum == 1 end
    return C_Item.IsEquippableItem and ns.Plain(C_Item.IsEquippableItem(id)) == true
end

local function Crafted(_, data)
    local j = Live()
    data = PlainTable(data)
    if not j or not data or ns.IsSecret(data.firstCraftReward) or ns.Plain(data.firstCraftReward) == true
        or ns.IsSecret(data.isEnchant) then return end
    local link = Word(data.hyperlink)
    local itemID = Positive(data.itemID) or Work.ItemID(link)
    if not itemID or (link and Work.ItemID(link) ~= itemID) then return end
    local guid = ItemGUID(data.itemGUID)
    local enchant = ns.Plain(data.isEnchant) == true
    local rec = Capture(link, itemID, Positive(data.quantity))
    local exactCopy = not enchant and guid and SingleCopy(itemID)
    -- A completed result with a physical non-stackable output identifies
    -- one piece even when the optional quantity is absent.
    if exactCopy and not ns.IsSecret(data.quantity) and data.quantity == nil and not EnchantID(link) then rec.quantity = 1 end
    if not (enchant or rec.quantity) then return end
    local operation = Positive(data.operationID)
    if Seen(operation and ("result:" .. operation .. ":" .. itemID .. ":" .. (guid or "")), rec.t) then return end
    rec.observed = Work.Observed(j)
    if enchant then KeepEnchant(j, rec, guid); return end
    rec.recipe, rec.batch = Context(itemID, rec.t)
    if exactCopy and rec.quantity == 1 then rec.itemGUID = guid end
    if rec.itemGUID and Work.CraftedCopy(j, rec.itemGUID) then return end
    ObserveCraft(j, rec, true)
end

local function Receipt(text, multiple, single)
    local args = ns.ReadString(multiple, text)
    if args then return args[1], Positive(tonumber(args[2])) end
    args = ns.ReadString(single, text)
    if args then return args[1], 1 end
end

local function Created(j, text, line)
    local link, quantity = Receipt(text, _G.LOOT_ITEM_CREATED_SELF_MULTIPLE, _G.LOOT_ITEM_CREATED_SELF)
    local itemID = Work.ItemID(link)
    if not itemID then return false end
    if not quantity then return true end
    local rec = Capture(link, itemID, quantity)
    if Seen(line and ("receipt:" .. line), rec.t) then return true end
    ObserveCraft(j, rec, false)
    return true
end

local function Optional(event, fn)
    if C_EventUtils and C_EventUtils.IsEventValid and ns.Plain(C_EventUtils.IsEventValid(event)) == false then return end
    ns.On(event, fn)
end

Optional("TRADE_SKILL_CRAFT_BEGIN", function(_, id)
    local j = Live()
    if j then FlushReceipts(j) end
    craftAttempt = craftAttempt + 1
    id = Positive(id)
    local now = ns.Now()
    if j and id and begun and not begun.stopped and begun.id == id and now - begun.t <= CRAFT_WINDOW then
        begun.t = now
        return
    end
    begun = j and id and { id = id, t = now, recipe = Recipe(id, true), rows = {} } or nil
end)
Optional("TRADE_SKILL_ITEM_CRAFTED_RESULT", Crafted)
local function StopCraft()
    if begun and not begun.stopped then begun.stopped = ns.Now() end
end
Optional("UPDATE_TRADESKILL_CAST_STOPPED", StopCraft)
ns.On("TRADE_SKILL_CLOSE", StopCraft)

local function Learned(id, confirmed)
    local j = Live()
    id = Positive(id)
    if not (j and id) then return end
    local ticket = learning[id]
    if ticket then ticket.confirmed = ticket.confirmed or confirmed; return end
    ticket = { t = ns.Now(), level = Level(), where = Here(), confirmed = confirmed, observed = Work.Observed(j) }
    learning[id] = ticket
    local function Check(tries)
        if Live() ~= j or learning[id] ~= ticket then return end
        if loadingWorld then ticket.resume = Check; return end
        local recipe = Recipe(id)
        local known = recipe and recipe.name and recipe.learned and (ticket.confirmed or recipe.skillLine)
        if known or (ticket.confirmed and tries >= 2) then
            learning[id] = nil
            local name = recipe and recipe.name or (C_Spell and C_Spell.GetSpellName and Word(C_Spell.GetSpellName(id)))
            Work.Add(j, { kind = "learn", t = ticket.t, level = ticket.level, recipeID = id,
                observed = ticket.observed, outputItemID = Work.RecipeOutputID(id),
                recipeName = name, name = name, profession = recipe and recipe.profession,
                skillLine = recipe and recipe.skillLine }, ticket.where)
        elseif tries < 2 then
            ns.After(0.5, function() Check(tries + 1) end)
        else
            learning[id] = nil
        end
    end
    Check(0)
end

Optional("NEW_RECIPE_LEARNED", function(_, id) Learned(id, true) end)
Optional("LEARNED_SPELL_IN_SKILL_LINE", function(_, id, _, guild)
    if ns.Plain(guild) == false then Learned(id, false) end
end)

-- Fishing requires a fishing channel and our own receipt for a cleared
-- slot. Pools can use a different object or omit the bobber GUID entirely.
local FISHING = { [7620] = true, [7731] = true, [7732] = true, [18248] = true, [131474] = true }
local BOBBER = 35591

ns.On("UNIT_SPELLCAST_CHANNEL_START", function(_, unit, cast, spell)
    if Word(unit) ~= "player" then return end
    local j = Live()
    spell, cast = Positive(spell), Word(cast)
    if j and cast and FISHING[spell] then
        fish = { cast = cast, t = ns.Now(), where = Here() }
    else
        fish = nil
    end
    if fishLoot and not fishLoot.closed then fishLoot = nil end
end)

ns.On("UNIT_SPELLCAST_CHANNEL_STOP", function(_, unit, cast)
    if Word(unit) == "player" and fish and fish.cast == Word(cast) then fish.stopped = ns.Now() end
end)

local function ResolveCatch(j, itemID)
    if not (fishLoot.verified or fishLoot.source) then return end
    local taken = fishLoot.taken[itemID] or 0
    for i = #fishLoot.pending, 1, -1 do
        local rec = fishLoot.pending[i]
        if ns.Now() - rec.t > ECHO_WINDOW then
            table.remove(fishLoot.pending, i)
        elseif rec.itemID == itemID and rec.quantity <= taken then
            taken = taken - rec.quantity
            table.remove(fishLoot.pending, i)
            fishLoot.matched[#fishLoot.matched + 1] = rec
        end
    end
    fishLoot.taken[itemID] = taken
    -- Reserve timely matches while READY is still provisional. OPENED can
    -- reject the whole window, even after both pickup signals have arrived.
    if fishLoot.verified and (fishLoot.opened or fishLoot.closed) and #fishLoot.matched > 0 then
        local matched = fishLoot.matched
        fishLoot.matched = {}
        for _, rec in ipairs(matched) do
            local kept = Write(j, "fish", rec)
            if kept then ns.Fire("SD_OWN_FISH_CAUGHT", j, rec.itemID, rec.t, rec.where) end
            Work.FishingReceipt(j, fishLoot.cast, kept)
        end
    end
end

local function FishingLoot(event, _, isFromItem)
    if fishLoot and fishLoot.closed then fishLoot = nil end
    if fishLoot and fishLoot.rejected then return end
    if ns.Plain(isFromItem) == true then fishLoot = nil; return end
    local j = Live()
    if not (j and fish and GetNumLootItems and GetLootSlotLink) then return end
    local now = ns.Now()
    if fishLoot then
        if now - fishLoot.t > 120 then return end
    elseif now - fish.t > 30 or (fish.stopped and now - fish.stopped > ECHO_WINDOW) then
        return
    end
    local verified = ns.Gathering.VerifiedFishingWindow()
    local opened = event == "LOOT_OPENED" or fishLoot and fishLoot.opened
    local slots, source = {}, fishLoot and fishLoot.source
    local numSlots = Positive(GetNumLootItems()) or 0
    local incomplete, hasOffer, hasPartialOffer = numSlots == 0, false, false
    for slot = 1, numSlots do
        local link = Word(GetLootSlotLink(slot))
        local itemID = Work.ItemID(link)
        local previous = fishLoot and fishLoot.slots[slot]
        if itemID or previous or not opened then
            if previous and previous.itemID and itemID and previous.itemID ~= itemID then
                fishLoot = { rejected = true }
                return
            end
            local raw, count, other
            if GetLootSourceInfo then raw, count, other = GetLootSourceInfo(slot) end
            local guid = Word(raw)
            local object = guid and tonumber(guid:match("^GameObject%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"))
            count = Positive(count)
            if (guid and not object) or ns.Plain(other) ~= nil or (source and guid and source ~= guid) then
                fishLoot = { rejected = true }
                return
            end
            if not count and GetLootSlotInfo then count = Positive(select(3, GetLootSlotInfo(slot))) end
            local unreadableSource = ns.IsSecret(other)
            if object == BOBBER and not unreadableSource then verified = true end
            source = guid or source
            -- An identified slot can still be waiting for its quantity.
            local knownSource = itemID and guid and not unreadableSource
            if itemID and count and (verified or not unreadableSource) then
                slots[slot] = { itemID = itemID, count = count }
                hasOffer = true
            elseif not opened or knownSource then
                slots[slot] = { itemID = itemID, knownSource = knownSource }
                incomplete = true
                hasPartialOffer = hasPartialOffer or knownSource
            end
        end
    end
    verified = verified or fishLoot and fishLoot.verified
    local provisional = not opened and verified and incomplete
    if not (fishLoot or provisional or hasOffer or hasPartialOffer) then return end
    fishLoot = fishLoot or { slots = {}, t = now, cast = fish.cast, where = fish.where, taken = {}, pending = {}, matched = {} }
    fishLoot.source, fishLoot.verified, fishLoot.provisional, fishLoot.opened = source, verified, provisional, opened
    -- OPENED can complete a provisional snapshot even after a slot cleared.
    -- Credit newly visible units only for the same verified item and source.
    for slot, item in pairs(slots) do
        local previous = fishLoot.slots[slot]
        if previous then
            previous.itemID = previous.itemID or item.itemID
            previous.knownSource = previous.knownSource or item.knownSource
            local extra = (item.count or 0) - (previous.count or 0)
            if extra > 0 and previous.cleared then
                local id = item.itemID
                fishLoot.taken[id] = (fishLoot.taken[id] or 0) + extra
            end
            if extra > 0 then previous.count = item.count end
        else
            fishLoot.slots[slot] = item
        end
    end
    for id in pairs(fishLoot.taken) do ResolveCatch(j, id) end
end
ns.On("LOOT_READY", FishingLoot)
ns.On("LOOT_OPENED", FishingLoot)
ns.On("LOOT_SLOT_CHANGED", function(event)
    if fishLoot and not fishLoot.closed then FishingLoot(event) end
end)

ns.On("LOOT_CLOSED", function()
    local j = Live()
    if not fishLoot or fishLoot.closed then return end
    -- Self loot lines can arrive just after the loot window closes.
    if fishLoot.verified then
        fishLoot.closed, fishLoot.provisional = ns.Now(), nil
        fish = nil
        if j then
            for id in pairs(fishLoot.taken) do ResolveCatch(j, id) end
        end
    else
        fishLoot = nil
    end
end)

local function FishLive()
    local now = ns.Now()
    return fishLoot and not fishLoot.rejected and (not fishLoot.closed or now - fishLoot.closed <= ECHO_WINDOW)
        and now - fishLoot.t <= 120
end

function Work.PendingFishingItem(itemID, source)
    if not (source and FishLive() and not fishLoot.verified and not fishLoot.closed and fishLoot.source == source) then
        return false
    end
    for _, slot in pairs(fishLoot.slots) do
        if slot.itemID == itemID then return true end
    end
    return false
end

ns.On("LOOT_SLOT_CLEARED", function(_, slot)
    local j = Live()
    slot = Positive(slot)
    local item = j and slot and FishLive() and not fishLoot.closed and fishLoot.slots[slot]
    if not item or item.cleared then return end
    item.cleared = true
    if not item.count then return end
    fishLoot.taken[item.itemID] = (fishLoot.taken[item.itemID] or 0) + item.count
    ResolveCatch(j, item.itemID)
end)

ns.OnChat("CHAT_MSG_LOOT", function(text, _, _, line)
    local j = Live()
    text = Word(text)
    if not j or not text or Created(j, text, Positive(line)) then return end
    if not FishLive() then return end
    local link, quantity = Receipt(text, _G.LOOT_ITEM_SELF_MULTIPLE, _G.LOOT_ITEM_SELF)
    local itemID = Work.ItemID(link)
    if not itemID or not quantity then return end
    local possible = fishLoot.taken[itemID] or 0
    local missing = fishLoot.provisional and fishLoot.verified and not next(fishLoot.slots)
    for _, item in pairs(fishLoot.slots) do
        if item.count then
            if item.itemID == itemID and not item.cleared then possible = possible + item.count end
        elseif not fishLoot.closed and (item.knownSource or fishLoot.provisional and fishLoot.verified)
            and (not item.itemID or item.itemID == itemID) then
            missing = true
        end
    end
    -- An incomplete slot with a known source can supply quantity after
    -- the receipt. Fishing verification and a cleared slot still gate writing.
    local provisional = possible <= 0 and missing
    if possible <= 0 and not provisional then return end
    local now = ns.Now()
    line = Positive(line)
    if line then
        if Seen("fishing-receipt:" .. line, now) then return end
    else
        -- A provisional aggregate can wait for more units, but it does not
        -- reserve units already available for a receipt that fits.
        local waiting = false
        for _, receipt in ipairs(fishLoot.pending) do
            if receipt.itemID == itemID and now - receipt.t <= ECHO_WINDOW then
                if receipt.quantity <= possible then possible = possible - receipt.quantity
                else waiting = true end
            end
        end
        if (possible <= 0 and not provisional) or (waiting and quantity > possible) then return end
    end
    local rec = Capture(link, itemID, quantity)
    rec.where = fishLoot.where
    fishLoot.pending[#fishLoot.pending + 1] = rec
    ResolveCatch(j, itemID)
end)

-- Only learn the effects of the known bandage items. The cast's target
-- name is useful as a check on a unit token, never as a global name search.
local BANDAGES = { 1251, 2581, 3530, 3531, 6450, 6451, 8544, 8545, 14529, 14530 }
local spells = {}
local function Bandage(spell)
    if not (spell and C_Item and C_Item.GetItemSpell) then return nil end
    if spells[spell] then return spells[spell] end
    for _, id in ipairs(BANDAGES) do
        local _, effect = C_Item.GetItemSpell(id)
        effect = Positive(effect)
        if effect then spells[effect] = id end
    end
    return spells[spell]
end

ns.On("UNIT_SPELLCAST_SENT", function(_, unit, target, cast, spell)
    if Word(unit) ~= "player" then return end
    local j = Live()
    spell, cast = Positive(spell), Word(cast)
    local itemID = j and cast and Bandage(spell)
    if not itemID then return end
    target = Word(target)
    local patient, unitToken, ambiguous
    for _, token in ipairs({ "target", "mouseover", "focus" }) do
        local guid = ns.SafeGUID(UnitGUID(token))
        local first, surname = ns.NameFromUnit(token)
        if guid and guid ~= ns.ownGUID and target and target == ns.JoinName(first, surname) then
            if patient and patient ~= guid then ambiguous = true end
            patient, unitToken = guid, token
        end
    end
    if patient and not ambiguous then ns.Characters.ObserveUnit(unitToken) end
    local pending = { itemID = itemID, patient = not ambiguous and patient or nil }
    bandages[cast] = pending
    ns.After(30, function()
        if bandages[cast] == pending then bandages[cast] = nil end
    end)
end)

local function EndBandage(_, unit, cast)
    cast = Word(cast)
    if Word(unit) == "player" and cast then bandages[cast] = nil end
end
ns.On("UNIT_SPELLCAST_FAILED", EndBandage)
ns.On("UNIT_SPELLCAST_INTERRUPTED", EndBandage)

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, cast)
    local j = Live()
    cast = Word(cast)
    local applied = j and Word(unit) == "player" and cast and bandages[cast]
    if not applied then return end
    bandages[cast] = nil
    local record = { kind = "apply", t = ns.Now(), level = Level(), itemID = applied.itemID,
        patient = applied.patient,
        name = C_Item and C_Item.GetItemNameByID and Word(C_Item.GetItemNameByID(applied.itemID)) or nil,
    }
    ns.CombatStories.Bandage(record)
    Work.Add(j, record, Here())
end)

ns.On("PLAYER_EQUIPMENT_CHANGED", function(_, slot, equipped)
    local j = Live()
    slot = Positive(slot)
    if not equippedReady or not j or not j.workmanship or not slot or ns.Plain(equipped) ~= true
        or not (C_Item and C_Item.GetItemGUID and ItemLocation and ItemLocation.CreateFromEquipmentSlot) then return end
    local location = ItemLocation:CreateFromEquipmentSlot(slot)
    if C_Item.DoesItemExist and ns.Plain(C_Item.DoesItemExist(location)) ~= true then return end
    local guid = ItemGUID(C_Item.GetItemGUID(location))
    if guid then Work.Wear(j, guid, Level(), ns.Now()) end
end)

ns.On("SD_TRADE_COMPLETED", function(_, partner, _, row, identities)
    local j = Live()
    if not j then return end
    Work.SeparateFishing(j)
    for slot, guid in pairs(identities or {}) do Work.Transfer(j, guid, partner, row, slot) end
end)

ns.On("PLAYER_LOGIN", function()
    ns.GearCapture.RegisterWearObserver(function(person)
        return Work.WantedGear(Journey.Kept(), person)
    end, function(person, copy, link)
        local j = Live()
        if j then Work.ObserveGiftWear(j, person, copy, link, Here(), Level()) end
    end)
end)

ns.On("PLAYER_LEAVING_WORLD", function()
    loadingWorld = true
    local j = Live()
    if j then Work.SeparateFishing(j) end
end)

local function Loading(keepResults)
    equippedReady = false
    Reset(keepResults)
end
local function ResumeChecks(pending)
    for _, observation in pairs(pending) do
        local resume = observation.resume
        observation.resume = nil
        if resume then resume(0) end
    end
end
ns.On("PLAYER_ENTERING_WORLD", function()
    -- Finished work still awaiting a receipt or exact item check belongs to
    -- the original route across loading. Other transient actions reset.
    loadingWorld = false
    Loading(Live() ~= nil)
    ResumeChecks(learning)
    ResumeChecks(enchants)
end)
ns.On("PLAYER_LOGOUT", function()
    local j = Live()
    if j then FlushReceipts(j) end
    loadingWorld = false
    Loading()
end)
ns.On("SD_WORLD_SETTLED", function() equippedReady = true end)
ns.On("SD_SETTING_CHANGED", function(_, key, value)
    if key == "keepRoute" and not value then Reset() end
end)
