local _, ns = ...
local Work, Text, Format = ns.Workmanship, ns.UI.JourneyText, ns.UI.Format
local L, Fmt = ns.L, ns.Fmt

function Work.Title(rec, productOnly)
    local lookup = rec.itemID and C_Item and C_Item.GetItemNameByID
        and ns.Plain(C_Item.GetItemNameByID(rec.itemID))
    local name = rec.name or Work.Name(rec.link) or lookup or (not productOnly and rec.recipeName)
    return type(name) == "string" and name ~= "" and Text.Written(name) or nil
end

local function Quantity(rec, name)
    return name and rec.quantity and rec.quantity > 1 and Fmt(L["%1$d × %2$s"], rec.quantity, name) or name
end

local LEDGER_WORDS = {
    learn = L["You learned %s."], learnUnknown = L["You learned a new recipe."],
    enchant = L["You enchanted %s."], enchantUnknown = L["You enchanted a piece of gear."],
    bandage = L["You bandaged %s."], bandageUnknown = L["You used a bandage."],
    caught = L["You caught %s."], catchUnknown = L["You caught something here."],
    returned = L["You caught %s on a return visit."], stayed = L["You fished here again and caught %s."],
    made = L["You made %s."], makeUnknown = L["You made something here."],
}
local JOURNAL_WORDS = {
    learn = L["I learned %s."], learnUnknown = L["I learned a new recipe."],
    enchant = L["I enchanted %s."], enchantUnknown = L["I enchanted a piece of gear."],
    bandage = L["I bandaged %s."], bandageUnknown = L["I used a bandage."],
    caught = L["I caught %s."], catchUnknown = L["I caught something here."],
    returned = L["I caught %s on a return visit."], stayed = L["I fished here again and caught %s."],
    made = L["I made %s."], makeUnknown = L["I made something here."],
}

local function Words(rec, words)
    local name = Work.Title(rec)
    if rec.kind == "learn" then return name and Fmt(words.learn, name) or words.learnUnknown end
    if rec.kind == "enchant" then return name and Fmt(words.enchant, name) or words.enchantUnknown end
    if rec.kind == "apply" then
        local patient = rec.patient and ns.Characters.FullName(rec.patient)
        return patient and Fmt(words.bandage, patient) or words.bandageUnknown
    end
    local goods = Quantity(rec, name)
    if rec.kind == "fish" then
        if not goods then return words.catchUnknown end
        if rec.returned == "moved" then return Fmt(words.returned, goods) end
        if rec.returned then return Fmt(words.stayed, goods) end
        return Fmt(words.caught, goods)
    end
    return goods and Fmt(words.made, goods) or words.makeUnknown
end

local detailPredicates = { craft = "work.made", learn = "work.learned", enchant = "work.enchanted",
    fish = "work.caught", apply = "work.bandaged" }

local detailFields = { "kind", "t", "itemID", "itemGUID", "link", "name", "recipeID", "recipeName", "quantity", "patient", "quality" }
local function DetailSource(rec)
    return { record = rec, fields = detailFields }
end

local function DetailClaim(rec, words)
    local predicate = detailPredicates[rec.kind]
    if not predicate or rec.kind == "fish" and rec.returned then return end
    if rec.kind == "apply" and rec.patient and ns.Characters.FullName(rec.patient) then return end
    return Text.Narrative.Claim(predicate, "recorded-profession-action", rec.t, words,
        { DetailSource(rec) }, { item = rec.itemID, recipe = rec.recipeID, quantity = rec.quantity })
end

function Work.Words(rec)
    return Words(rec, LEDGER_WORDS)
end

local function Detail(rec)
    local name = Work.Title(rec)
    if rec.first and name and rec.kind == "fish" then return Fmt(L["Your first recorded catch of %s."], name) end
    if (rec.firstRecipe or rec.first) and rec.recipeID and rec.recipeName and rec.kind == "craft" then
        return Fmt(L["Your first recorded use of the %s recipe."], Text.Written(rec.recipeName))
    end
end

local function Kind(rec)
    if rec.profession then return Text.Written(rec.profession) end
    if rec.kind == "fish" then return L["Fishing"] end
    if rec.kind == "apply" then return L["First Aid"] end
    if rec.kind == "enchant" then return L["Enchanting"] end
    return L["Crafting"]
end

function Work.Tip(rec, now)
    local lines = { Work.Words(rec) }
    lines[#lines + 1] = Detail(rec)
    lines[#lines + 1] = Text.Foot({ from = rec.t, to = rec.endedAt, levelFrom = rec.level }, now)
    return Kind(rec), lines
end

function Work.Tips(moments, now)
    if #moments == 1 then return Work.Tip(moments[1].work, now) end
    local lines = {}
    for i = 1, math.min(#moments, 5) do lines[i] = Work.Words(moments[i].work) end
    return L["Professions"], lines
end

local CAPTION = {
    craft = { L["Made %s"], L["Made something"] },
    learn = { L["Learned %s"], L["Learned a new recipe"] },
    enchant = { L["Enchanted %s"], L["Enchanted a piece of gear"] },
    fish = { L["Caught %s"], L["Caught something while fishing"] },
}

-- Name a deed before the duration of the stop. A handful of recipes can
-- share one sentence, with the rest of the work under the marks.
Text.RegisterCaption("workmanship", {
    moment = "workmanship",
    take = function(moment) return moment.work end,
    lead = { at = 115, say = function(records)
        local fallback
        for i, rec in ipairs(records) do
            local words = CAPTION[rec.kind]
            if words then
                local name = Work.Title(rec)
                if name then
                    if rec.kind == "learn" then
                        local recipes, seen = { name }, { [name] = true }
                        for nextIndex = i + 1, #records do
                            local other = records[nextIndex]
                            local recipe = other.kind == "learn" and Work.Title(other)
                            if recipe and not seen[recipe] then
                                recipes[#recipes + 1], seen[recipe] = recipe, true
                                if #recipes == 3 then break end
                            end
                        end
                        name = Format.List(recipes)
                    end
                    return Fmt(words[1], name)
                end
                fallback = fallback or words[2]
            end
        end
        return fallback
    end },
})

local function CraftPlace(rec, subzoneRole, english)
    local place = rec.subZone and rec.subZone ~= "" and rec.subZone or rec.zone
    if place and place ~= "" then
        local mapID
        if place == rec.zone then mapID = rec.mapID end
        return ns.ZoneIn(mapID, Text.Written(place), place ~= rec.zone and subzoneRole or nil, english)
    end
end

local function CraftOutcome(rec, at, name, recipient, earlier, woreBeforeTrade, oneWayTrade, transferPlace)
    if not recipient then
        local place = CraftPlace(rec, "at")
        if earlier then
            local day = Format.DayMonth(rec.t, at)
            return place and Fmt(L["I equipped %1$s, which I’d made %2$s on %3$s.##zone"], name, place, day)
                or Fmt(L["I equipped %1$s, which I’d made on %2$s."], name, day)
        end
        return place and Fmt(L["I equipped %1$s, which I’d made %2$s.##zone"], name, place)
            or Fmt(L["I equipped %s, which I’d made myself."], name)
    end
    if transferPlace then
        local place, where = CraftPlace(rec, "at"), Text.Capital(transferPlace)
        return place and Fmt(oneWayTrade and L["%1$s, I gave %2$s the %3$s I’d made %4$s.##zone"]
            or L["%1$s, I traded %2$s the %3$s I’d made %4$s.##zone"], where, recipient, name, place)
            or Fmt(oneWayTrade and L["%1$s, I gave %2$s the %3$s I’d made.##zone"]
                or L["%1$s, I traded %2$s the %3$s I’d made.##zone"], where, recipient, name)
    end
    if not woreBeforeTrade and rec.t < at and ns.Locale.Is("enUS") then
        local daysBack = Format.DaysBack(rec.t, at)
        if earlier and daysBack > 0 then
            if daysBack == 1 then
                return Fmt(oneWayTrade and L["I gave %1$s the %2$s I’d made yesterday."]
                    or L["I traded %1$s the %2$s I’d made yesterday."], recipient, name)
            end
            return Fmt(oneWayTrade and L["I gave %1$s the %2$s I’d made on %3$s."]
                or L["I traded %1$s the %2$s I’d made on %3$s."], recipient, name, Format.DayMonth(rec.t, at))
        end
        local place = CraftPlace(rec, "at")
        return place and Fmt(oneWayTrade and L["I gave %1$s the %2$s I’d made %3$s.##zone"]
            or L["I traded %1$s the %2$s I’d made %3$s.##zone"], recipient, name, place)
            or Fmt(oneWayTrade and L["I gave %1$s the %2$s I’d made."]
                or L["I traded %1$s the %2$s I’d made."], recipient, name)
    end
    local place = CraftPlace(rec)
    local origin
    if earlier then
        local day = Format.DayMonth(rec.t, at)
        origin = place and Fmt(L["I made %1$s %2$s on %3$s.##zone"], name, place, day)
            or Fmt(L["I made %1$s on %2$s."], name, day)
    else
        origin = place and Fmt(L["I made %1$s %2$s.##zone"], name, place) or Fmt(L["I made %s."], name)
    end
    local outcome
    if oneWayTrade then
        outcome = woreBeforeTrade and L["I wore the piece, then gave it to %s."] or L["I gave the piece to %s."]
    else
        outcome = woreBeforeTrade and L["I wore the piece, then traded it to %s."] or L["I traded the piece to %s."]
    end
    outcome = Fmt(outcome, recipient)
    return origin .. " " .. outcome, origin, outcome
end

local craftFields = { "kind", "t", "name", "link", "itemID", "itemGUID", "mapID", "subZone", "zone" }
local function CraftClaims(rec, words, at, trade, recipient, worn, origin, outcome, transferPlace)
    local ref = trade and ns.History.TradeLineRef(trade, "given", rec.tradeSlot)
    if trade and not ref then return end
    local claim, unit = Text.Narrative.Claim, {}
    local item = { item = rec.itemGUID }
    local claims = { claim("item.crafted", "crafted-copy-origin", rec.t, origin or words,
        { { record = rec, fields = craftFields } }, item, not origin and unit or nil) }
    if worn then
        claims[#claims + 1] = claim("item.worn", "recorded-wear-of-crafted-copy", rec.wear.t, outcome or words,
            { { record = rec, fields = { "itemGUID", "wear.t" } } }, item, unit)
    end
    if ref then
        local tradeFields = { "time", "$counterpart", "context.moneyReceived", "context.received" }
        if transferPlace then tradeFields[5], tradeFields[6], tradeFields[7] = "mapID", "subZone", "zone" end
        claims[#claims + 1] = claim("item.transferred", "settled-outgoing-crafted-copy", at, outcome or words, {
            { record = rec, fields = { "itemGUID", "recipient", "tradeId", "tradeSlot", "tradedAt" } },
            { ref = ref, fields = { "itemGUID", "link", "count", "slot" } },
            { record = trade, fields = tradeFields },
        }, { item = rec.itemGUID, recipient = recipient, slot = rec.tradeSlot }, unit)
    end
    return claims
end

function Work.TransferWords(rec, name, trade, person, earlier, worn, place)
    local who = ns.Characters.FullName(person)
    if not who then return end
    local words, origin, outcome = CraftOutcome(rec, trade.time, name, Text.Written(who), earlier, worn,
        Work.OneWayTransfer(trade), place)
    return words, CraftClaims(rec, words, trade.time, trade, person, worn, origin, outcome, place)
end

function ns.Journey.LISTS.workmanship.historyTradeWords(row)
    local History = ns.History
    local route = ns.Journey.For(row.owner)
    local craft = Work.CraftedCopy(route, row.record.itemGUID)
    if not craft then return end
    local craftRef = History.Ref(craft, "workmanship")
    local source = craftRef and History.Resolve(row.owner, craftRef)
    if not source or source.record ~= craft or source.hidden or source.visible then return end
    local trade, leg, ref = Work.ExactTransfer(route, craft, row.owner)
    if not trade or ref ~= row.ref or leg ~= row.record or row.at ~= trade.time
        or row.counterpart ~= craft.recipient then return end
    local name = Work.Title(craft, true)
    if not name then return end
    local earlier = ns.DayStart(craft.t) < ns.DayStart(row.at)
    local words, claims = Work.TransferWords(craft, name, trade, row.counterpart, earlier)
    for _, claim in ipairs(claims or {}) do
        for _, binding in ipairs(claim.sources) do
            if binding.record == craft then binding.ref = craftRef end
            if binding.record == trade then binding.ref = row.transaction end
        end
    end
    return words, row.counterpart, claims
end

-- Wear is stored on the crafted copy even for a previously empty slot.
-- Only claim a separate upgrade when it records that same copy and wear.
local function MatchingWear(j, work, at)
    for _, saved in ipairs(ns.Upgrades.List(j)) do
        if saved.itemGUID == work.itemGUID and saved.t == at then
            return saved, saved.custom or saved.inserted
        end
    end
end

local function FishingHighlight(rec, name)
    local contest = rec.fishingContest
    if contest then
        local words
        if contest.draw then
            words = L["The fishing contest ended in a draw."]
        elseif contest.place == 1 then
            words = contest.team and L["My team won the fishing contest."] or L["I won the fishing contest."]
        elseif contest.place == 2 then
            words = contest.team and L["My team came second in the fishing contest."]
                or L["I came second in the fishing contest."]
        elseif contest.place == 3 then
            words = contest.team and L["My team came third in the fishing contest."]
                or L["I came third in the fishing contest."]
        else
            words = Fmt(contest.team and L["My team finished the fishing contest in position %d."]
                or L["I finished the fishing contest in position %d."], contest.place)
        end
        return words, Text.Narrative.Claim("fishing.contest", "fishing-log-result", rec.t, words, {
            { record = rec, fields = { "t", "fishingContest.place", "fishingContest.team", "fishingContest.draw" } },
        }, { place = contest.place, team = contest.team, draw = contest.draw })
    end
    if rec.fishingBest and name then
        local where = CraftPlace(rec, "at")
        local words = where and Fmt(L["I landed my best %1$s yet %2$s.##zone"], name, where)
            or Fmt(L["I landed my best %s yet."], name)
        return words, Text.Narrative.Claim("fishing.personal-best", "fishing-log-best", rec.t, words, {
            { record = rec, fields = { "t", "itemID", "name", "link", "mapID", "zone", "subZone", "fishingBest" } },
        }, { item = rec.itemID })
    end
end

local function PluralCraftProduct(name)
    local head, rest = name:match("^(.-)( of .+)$")
    return head and Text.ItemWord(2, head) .. rest or Text.ItemWord(2, name)
end

function ns.Journey.LISTS.workmanship.memoirAmount(record, name)
    if ns.Locale.Is("enUS") then
        local plural = PluralCraftProduct(name)
        if plural ~= name then
            return Text.Count(Text.WORDS[record.quantity] or record.quantity, plural)
        end
    end
    return Quantity(record, name)
end

local function CraftGoods(name, quantity)
    if not ns.Locale.Is("enUS") then return name end
    local plural = PluralCraftProduct(name)
    return quantity > 1 and plural or (plural ~= name and Text.IndefiniteItem(name) or name)
end
ns.Journey.LISTS.workmanship.craftGoods = CraftGoods

local function StandaloneStory(rec, name, batch, dated)
    if rec.kind == "craft" and (rec.first or batch or dated and rec.itemGUID and rec.recipeID) then
        if batch then
            local place = CraftPlace(rec, "at")
            local goods = CraftGoods(name, rec.quantity)
            return place and Fmt(L["I made %1$s %2$s.##zone"], goods, place) or Fmt(JOURNAL_WORDS.made, goods)
        end
        if not ns.Locale.Is("enUS") then return Words(rec, JOURNAL_WORDS) end
        local goods = rec.itemGUID and Text.IndefiniteItem(name) or Quantity(rec, name)
        local place = CraftPlace(rec, "at")
        return place and Fmt(L["I made %1$s %2$s.##zone"], goods, place) or Fmt(JOURNAL_WORDS.made, goods)
    end
    if rec.kind == "fish" and (rec.returned or (rec.quality or 0) >= 3) then
        local goods = Quantity(rec, name)
        if rec.returned == "moved" then
            local words = L["I returned to the same waters and caught %1$s %2$s.##zone"]
            local english = words == "I returned to the same waters and caught %1$s %2$s."
            local place = CraftPlace(rec, "at", english)
            if place then return Fmt(words, goods, place) end
        elseif rec.returned then
            local place = CraftPlace(rec, "at")
            if place then return Fmt(L["I fished %2$s again and caught %1$s.##zone"], goods, place) end
        end
        return Words(rec, JOURNAL_WORDS)
    end
end

local function FirstCatch(rec, name)
    local where = CraftPlace(rec, "at")
    local words = where and Fmt(L["I caught my first recorded %1$s %2$s.##zone"], name, where)
        or Fmt(L["I caught my first recorded %s."], name)
    return words, Text.Narrative.Claim("fishing.catch", "first-recorded-catch", rec.t, words, {
        { record = rec, fields = { "kind", "t", "first", "itemID", "name", "link", "mapID", "zone", "subZone" } },
    }, { item = rec.itemID })
end

local function RecipePlace(rec)
    if rec.mapID and rec.zone and rec.zone ~= "" then return ns.ZoneIn(rec.mapID, Text.Written(rec.zone)) end
    return CraftPlace(rec, "at")
end

local function LearnedWords(names, place)
    return place and Fmt(L["I learned %1$s %2$s.##zone"], names, place) or Fmt(JOURNAL_WORDS.learn, names)
end

local function JoinRecipes(previous, following)
    local a, b = previous.records[1], following.records[1]
    return previous.recipePlace and previous.recipePlace == following.recipePlace and a.mapID == b.mapID
        and (a.mapID or a.zone == b.zone) and a.subZone == b.subZone and a.skillLine == b.skillLine
        and following.at - previous.at <= 120
end

local function LearnedClaim(record, words, where, unit)
    local fields = { "kind", "t", "recipeID", "recipeName", "name", "link", "itemID", "quantity" }
    if where then fields[9], fields[10], fields[11] = "mapID", "zone", "subZone" end
    return Text.Narrative.Claim("recipe.learned", "recorded-recipe-learning", record.t, words,
        { { record = record, fields = fields } }, { recipe = record.recipeID }, unit)
end

local function LearnedTogether(group)
    local names, seen, records = {}, {}, {}
    for _, beat in ipairs(group) do
        if not seen[beat.title] then
            names[#names + 1], seen[beat.title] = beat.title, true
            records[#records + 1] = beat.records[1]
        end
    end
    local where = group[1].recipePlace
    local words = LearnedWords(Format.List(names), where)
    local claims, unit = {}, {}
    for _, record in ipairs(records) do claims[#claims + 1] = LearnedClaim(record, words, where, unit) end
    return words, claims
end

local function FishingPlaceKey(rec)
    local place = rec.subZone and rec.subZone ~= "" and rec.subZone or rec.zone
    return tostring(rec.mapID) .. ":" .. (place or "")
end

local function FishingLeads(e, featured)
    local byPlace, ranks = {}, {}
    for _, rec in ipairs(e.workmanship or {}) do
        if rec.kind == "fish" and rec.t >= e.from and rec.t < e.to
            and not (rec.inserted or rec.custom or rec.customOf) then
            local place = FishingPlaceKey(rec)
            local distinctive = rec.first or rec.returned == "moved" or (rec.quality or 0) >= 3
            local rank = rec == featured and 3 or distinctive and 2 or 1
            if not ranks[place] or ranks[place] < rank then byPlace[place], ranks[place] = rec, rank end
        end
    end
    return byPlace
end

local function FishingActivity(rec)
    local where = CraftPlace(rec, "at")
    local words = where and Fmt(L["I fished %s.##zone"], where) or L["I fished."]
    return words, Text.Narrative.Claim("fishing.activity", "recorded-fishing", rec.t, words, {
        { record = rec, fields = { "kind", "t", "mapID", "zone", "subZone" } },
    })
end

local function CraftProfession(rec)
    return rec.skillLine or rec.profession or "craft"
end

local function BatchCompletions(rec)
    return rec.explicitBatch and (rec.crafts or 1) or 0
end

local function CraftLeads(e, linked)
    local leads = {}
    if e.kind ~= "day" then return leads end
    for _, rec in ipairs(e.workmanship or {}) do
        if rec.kind == "craft" and not rec.first and (rec.explicitBatch or rec.observed) and (rec.quantity or 0) > 0
            and rec.t >= e.from and rec.t < e.to and not (rec.inserted or rec.custom or rec.customOf or linked[rec])
            and Work.Title(rec, true) then
            local profession = CraftProfession(rec)
            local prior = leads[profession]
            if not prior or BatchCompletions(rec) > BatchCompletions(prior) then leads[profession] = rec end
        end
    end
    return leads
end

local function BatchClaim(rec, words, unit)
    local fields = { "kind", "t", "name", "link", "itemID", "quantity", "mapID", "subZone", "zone",
        "recipeID", "endedAt", "skillLine", "profession", "quality" }
    return Text.Narrative.Claim("work.made", "recorded-craft-at-place", rec.t, words, {
        { record = rec, fields = fields },
    }, { item = rec.itemID, quantity = rec.quantity }, unit)
end

local function CraftedTogether(group)
    local products, claims, unit = {}, {}, {}
    local routine = true
    for _, beat in ipairs(group) do
        routine = routine and beat.routineActivity
        local rec = beat.records[1]
        local plural = ns.Locale.Is("enUS") and PluralCraftProduct(beat.title) or beat.title
        products[#products + 1] = { name = beat.title, plural = plural, quantity = rec.quantity }
    end
    local spoken = true
    for _, product in ipairs(products) do
        if product.quantity > 10 or product.quantity > 1 and product.plural == product.name then
            spoken = false
            break
        end
    end
    local goods = {}
    for i, product in ipairs(products) do
        local n = product.quantity
        if routine then
            goods[i] = CraftGoods(product.name, n)
        elseif product.plural == product.name then
            goods[i] = Quantity(product, product.name)
        else
            local count = spoken and (n == 1 and L["one"] or Text.WORDS[n]) or n
            goods[i] = Text.Count(count, n == 1 and product.name or product.plural)
        end
    end
    local template = L["I made %1$s %2$s.##zone"]
    local english = template == "I made %1$s %2$s."
    local place = CraftPlace(group[1].records[1], "at", english)
    local words = Fmt(template, Format.List(goods, { english = english }), place)
    for _, beat in ipairs(group) do claims[#claims + 1] = BatchClaim(beat.records[1], words, unit) end
    return words, claims
end

local function AddCraftScene(beat, entry, journey, rec, previousWork)
    local place = CraftPlace(rec, "at")
    if not place then return end
    beat.craftPlace, beat.supporting, beat.compose = place, true, CraftedTogether
    beat.previousWork = previousWork
    beat.join = function(previous, following, group)
        local first, nextCraft = previous.records[1], following.records[1]
        local firstEnd, lastEnd = first.endedAt or previous.at, nextCraft.endedAt or following.at
        for _, member in ipairs(group or {}) do
            if member.records[1].itemID == nextCraft.itemID or member.title == following.title then return false end
        end
        return following.previousWork == first and previous.craftPlace == following.craftPlace
            and CraftProfession(first) == CraftProfession(nextCraft)
            and first.itemID ~= nextCraft.itemID and previous.title ~= following.title
            and firstEnd < following.at and following.at - firstEnd <= 120
            and not (previous.manuallyChosen or following.manuallyChosen)
            -- The receipts can name the district of a stop filed under the city.
            and Text.Narrative.RecordedStop(journey, first, previous.at, nextCraft, lastEnd, true)
            and #ns.JournalMemories.EncounterNotes(entry.me or ns.ownGUID, previous.at, lastEnd + 1) == 0
    end
end

local function GiftWearEpisode(e, j, rec)
    local owner = e.me or ns.ownGUID
    local craft, _, legRef = Work.GiftWearProof(j, rec, owner)
    if not craft then return end
    local person = ns.Characters.FullName(rec.recipient)
    local item = Work.Title(craft, true)
    if not (person and item) then return end
    local exact = rec.certainty == "exact"
    local words = Fmt(exact and L["I saw %1$s wearing the %2$s I’d made."]
        or L["I saw %1$s wearing something like the %2$s I’d made and given them."], Text.Written(person), item)
    local rule = exact and "observed-wear-of-transferred-craft" or "observed-wear-of-matching-gear"
    local claim = Text.Narrative.Claim("item.recipientWore", rule, rec.t, words, {
        { record = rec, fields = { "kind", "t", "recipient", "itemGUID", "craftGUID", "certainty", "itemID", "link" } },
        { record = craft, fields = craftFields },
        { ref = legRef, fields = { "itemGUID", "link", "count", "slot" } },
    }, { item = rec.craftGUID, recipient = rec.recipient, certainty = rec.certainty })
    local beat = { text = words, claims = { claim }, at = rec.t, item = craft, title = item,
        itemAction = ns.Upgrades.Story.Action, thread = "item:" .. rec.craftGUID, person = rec.recipient,
        records = { rec }, priority = 90 }
    if craft.t < e.from then Text.LinkEarlier(beat, j, "workmanship", craft, rec.t, L["Read when you made it"]) end
    return Text.Story(beat)
end

-- A change of place and a continuous last stop can give the day's ordinary
-- work an ending. Learning and completing other recipes are separate facts.
local function ClosingWork(e, j, learn, stop, trip)
    local owner = e.me or ns.ownGUID
    local sitting = ns.Sittings.At(j, learn.t)
    if not (sitting and stop and stop.kind == "stop" and stop.mapID == learn.mapID and stop.to >= sitting.to
        and stop.to < e.to and trip and (trip.kind == "flight" or trip.kind == "boat")
        and e.from <= trip.from and trip.to == stop.from and trip.mapID2 == stop.mapID
        and trip.mapID1 and trip.mapID1 ~= trip.mapID2 and learn.t - trip.to <= 5 * 60) then return end
    local destination = Text.TransportDestination(trip)
    if not destination then return end

    local lessons, lessonNames, products, byItem = {}, {}, {}, {}
    local crafts, lastAt, lastLearn, profession = {}, learn.t, learn.t, CraftProfession(learn)
    for _, rec in ipairs(e.workmanship) do
        local endAt = rec.endedAt or rec.t
        if rec.t >= learn.t and rec.t <= endAt and endAt <= sitting.to and rec.mapID == stop.mapID
            and not (rec.inserted or rec.custom or rec.customOf) and CraftProfession(rec) == profession then
            if rec.kind == "learn" and rec.recipeID and #crafts == 0 then
                local name = Work.Title(rec)
                if name and not lessonNames[name] then
                    lessons[#lessons + 1], lessonNames[name] = rec, true
                    lastLearn = math.max(lastLearn, rec.t)
                end
            elseif rec.kind == "craft" and rec.t > lastLearn and rec.itemID and (rec.quantity or 0) > 0
                and not (rec.itemGUID or (rec.quality or 0) >= 3) then
                local name = Work.Title(rec, true)
                if name then
                    local product = byItem[rec.itemID]
                    if not product then
                        product = { name = name, quantity = 0 }
                        products[#products + 1], byItem[rec.itemID] = product, product
                    end
                    product.quantity = product.quantity + rec.quantity
                    crafts[#crafts + 1], lastAt = rec, math.max(lastAt, endAt)
                end
            end
        end
    end
    if #lessons == 0 or #products == 0
        or #ns.JournalMemories.EncounterNotes(owner, trip.to, lastAt + 1) > 0 then return end

    local names, goods = {}, {}
    for i, lesson in ipairs(lessons) do names[i] = Work.Title(lesson) end
    for i, product in ipairs(products) do goods[i] = CraftGoods(product.name, product.quantity) end
    -- Arrival is earlier context for the lesson, including when a hand-in
    -- or the reader's passage boundary came between the landing and work.
    local trained = Fmt(trip.kind == "flight" and L["After flying %2$s, I learned %1$s.##zone"]
        or L["After taking the boat %2$s, I learned %1$s.##zone"], Format.List(names), destination)
    local made = Fmt(JOURNAL_WORDS.made, Format.List(goods))
    local function Write(handIn)
        local practice, opening = trained, trained
        if handIn then
            opening = Fmt(trip.kind == "flight" and L["After flying %2$s, I turned in “%1$s”.##zone"]
                or L["After taking the boat %2$s, I turned in “%1$s”.##zone"], handIn.title, destination)
            practice = LearnedWords(Format.List(names))
        end
        local learnedUnit, madeUnit = {}, {}
        local claims = { Text.TransportClaim(trip, trip.to, opening, learnedUnit) }
        if handIn then
            claims[2] = handIn.claim(opening, learnedUnit, true)
            claims[2].form = "hand-in-after-arrival-for-work"
            claims[2].arguments.contextFrom = trip.from
            learnedUnit = {}
        end
        for _, lesson in ipairs(lessons) do
            claims[#claims + 1] = LearnedClaim(lesson, practice, nil, learnedUnit)
        end
        for _, craft in ipairs(crafts) do claims[#claims + 1] = BatchClaim(craft, made, madeUnit) end
        return (handIn and opening .. " " or "") .. practice .. " " .. made, claims
    end
    local records, evidence = { unpack(lessons) }, { stop }
    records[#records + 1] = trip
    for _, craft in ipairs(crafts) do evidence[#evidence + 1] = craft end
    local words, claims = Write()
    return { text = words, title = names[1], at = learn.t, endAt = lastAt,
        mapID = learn.mapID, records = records, evidence = evidence, claims = claims, priority = 64, closingScene = stop,
        arrivalHandIn = { from = trip.to, write = Write } }
end

local function WorkEpisodes(e, j, add)
    if e.kind == "day" and j then
        local used, tried = {}, {}
        for _, rec in ipairs(e.workmanship or {}) do
            if rec.kind == "learn" and rec.t >= e.from and rec.t < e.to and (rec.skillLine or rec.profession)
                and rec.recipeID and Work.Title(rec) and not (rec.inserted or rec.custom or rec.customOf) then
                local stop, trip = ns.Journey.AdjacentAt(j, rec.t)
                if stop and not used[stop] then
                    local professions, profession = ns.ListFor(tried, stop), CraftProfession(rec)
                    if not professions[profession] then
                        professions[profession] = true
                        local ending = ClosingWork(e, j, rec, stop, trip)
                        if ending then
                            used[stop] = true
                            add(Text.Story(ending))
                        end
                    end
                end
            end
        end
    end
    local linked = {}
    -- The completed trade or first wear may fall on a later outing than
    -- the original craft, so read the bounded workmanship history.
    for _, rec in ipairs(j and j.workmanship or {}) do
        if rec.kind == "craft" and rec.itemGUID and not rec.custom then
            local wear, trade = rec.wear and rec.wear.t, rec.tradedAt
            local wore = wear and wear >= rec.t and wear >= e.from and wear < e.to
            local traded = trade and trade >= rec.t and trade >= e.from and trade < e.to
            local name = (wore or traded) and Work.Title(rec, true)
            if name then
                local upgrade, changed
                if wore then upgrade, changed = MatchingWear(j, rec, wear) end
                local story = traded and ns.Upgrades.ItemStory(j, rec)
                local person = story and story.person and ns.Characters.FullName(story.person)
                if person and story.trade and story.trade.time == trade then
                    local woreBeforeTrade = wore and not changed and wear < trade
                    local records = { rec, story.trade }
                    if woreBeforeTrade and upgrade then records[#records + 1] = upgrade end
                    local handoff = story.trade
                    local earlier = rec.t < e.from
                    local transferPlace = not (earlier or woreBeforeTrade) and rec.t < trade
                        and handoff.subZone and handoff.subZone ~= "" and handoff.subZone ~= rec.subZone
                        and Text.Narrative.Place(handoff) or nil
                    if transferPlace and transferPlace == CraftPlace(rec, "at") then transferPlace = nil end
                    local function Write()
                        return Work.TransferWords(rec, name, handoff, story.person, earlier, woreBeforeTrade, transferPlace)
                    end
                    add({ outline = { { write = Write } },
                        at = trade, item = rec, itemAction = ns.Upgrades.Story.Action, title = name,
                        thread = "item:" .. rec.itemGUID, person = story.person, records = records, priority = 95 })
                    linked[rec] = true
                end
                if wore and not changed then
                    local function Write()
                        local words = CraftOutcome(rec, wear, name, nil, rec.t < e.from)
                        return words, CraftClaims(rec, words, wear, nil, nil, true)
                    end
                    add({ outline = { { write = Write } }, at = wear, item = rec,
                        itemAction = ns.Upgrades.Story.Action, title = name, thread = "item:" .. rec.itemGUID,
                        records = { rec, upgrade }, priority = 85 })
                    linked[rec] = true
                end
            end
        end
    end
    local featured
    for _, rec in ipairs(e.workmanship or {}) do
        if rec.kind == "fish" and (rec.fishingContest or rec.fishingBest)
            and rec.t >= e.from and rec.t < e.to and not (rec.inserted or rec.custom or rec.customOf)
            and (not featured or not featured.fishingContest and rec.fishingContest) then
            featured = rec
        end
    end
    local fishing = e.kind == "day" and FishingLeads(e, featured)
    local crafts = CraftLeads(e, linked)
    for i, rec in ipairs(e.workmanship or {}) do
        local eligible = rec.t >= e.from and rec.t < e.to and not (rec.inserted or rec.custom or rec.customOf or linked[rec])
        if eligible and rec.kind == "wornGift" then
            local episode = GiftWearEpisode(e, j, rec)
            if episode then add(episode) end
        end
        local title = eligible and rec.kind ~= "wornGift" and Work.Title(rec, rec.kind == "craft")
        local learning = title and rec.kind == "learn" and rec.recipeID
        if learning then
            local place = RecipePlace(rec)
            local words = LearnedWords(title, place)
            add(Text.Story({ text = words, claims = { LearnedClaim(rec, words, place) }, at = rec.t, title = title, records = { rec },
                thread = "recipe:" .. rec.recipeID, priority = 50, recipePlace = place,
                join = JoinRecipes, compose = LearnedTogether }))
        end
        local highlight, fishingClaim
        if rec == featured then highlight, fishingClaim = FishingHighlight(rec, title) end
        local leadsFishing = eligible and fishing and rec.kind == "fish" and fishing[FishingPlaceKey(rec)] == rec
        local batch = rec.kind == "craft" and crafts[CraftProfession(rec)] == rec
        local repeatedBatch = batch and BatchCompletions(rec) > 1
        local learned = title and rec.kind == "craft" and rec.first and Work.Learned(j, rec.recipeID, rec.t, rec)
        local routineCraft = e.kind == "day" and rec.kind == "craft" and not (rec.itemGUID or learned)
            and (rec.quality or 0) < 3
        local sceneCraft = title and e.kind == "day" and rec.kind == "craft" and (rec.first or rec.explicitBatch or rec.observed)
            and (rec.skillLine or rec.profession) and rec.itemID and (rec.quantity or 0) > 0
            and not (rec.itemGUID or learned)
        local shortCraft = batch or routineCraft and rec.first and (rec.quantity or 0) > 0
        local enchant = title and e.kind == "day" and rec.kind == "enchant" and rec.itemGUID
        local text, firstCatchClaim
        if not highlight and title and rec.kind == "fish" and rec.first then text, firstCatchClaim = FirstCatch(rec, title) end
        text = text or highlight or (title and StandaloneStory(rec, title, shortCraft, e.kind == "day"))
            or (enchant and Words(rec, JOURNAL_WORDS))
        local ordinaryFishing = leadsFishing and not text
        local fishingActivity
        if ordinaryFishing or (leadsFishing and not (highlight or firstCatchClaim or rec.returned)) then
            local words
            words, fishingActivity = FishingActivity(rec)
            text = text and (words .. " " .. text) or words
        end
        local routine = not (text or learning) and title and (rec.kind == "craft" or Work.Important(rec))
        if routine then text = Words(rec, JOURNAL_WORDS) end
        if text then
            local records, priority = { rec }, highlight and (rec.fishingContest and 65 or 55)
                or (leadsFishing or repeatedBatch) and 50 or (enchant or batch) and 36 or 25
            local claims
            if learned and not (learned.custom or learned.inserted or learned.customOf) then
                records[#records + 1] = learned
                local goods = Quantity(rec, title)
                if learned.t < e.from then
                    priority = 39
                    text = Fmt(L["I made %1$s from the recipe I learned on %2$s."],
                        goods, Format.DayMonth(learned.t, rec.t))
                else
                    -- Tell the first use and its learning together before
                    -- a standalone learning can claim the same record.
                    priority = 51
                    text = Fmt(L["I made %s from my new recipe."], goods)
                end
                local unit = {}
                claims = { LearnedClaim(learned, text, nil, unit), BatchClaim(rec, text, unit) }
            end
            local thread = rec.itemGUID and ("item:" .. rec.itemGUID) or rec.recipeID and ("recipe:" .. rec.recipeID)
            local claim = fishingClaim or firstCatchClaim or fishingActivity or (shortCraft and BatchClaim(rec, text))
                or (enchant and DetailClaim(rec, text))
            local beat = { text = text, at = rec.t, title = highlight and rec.fishingContest and L["Fishing contest"]
                    or ordinaryFishing and L["Fishing"] or title,
                thread = thread, records = records,
                claims = claims or claim and { claim },
                priority = priority, detailsOnly = routine, routineActivity = routineCraft,
                automatic = not routine and (leadsFishing or highlight ~= nil or rec.kind ~= "fish"
                    or rec.first == true or rec.returned == "moved" or (rec.quality or 0) >= 3) }
            if sceneCraft then
                AddCraftScene(beat, e, j, rec, e.workmanship[i - 1])
                if beat.compose then
                    beat.supportingOnly = routine or nil
                    beat.detailsOnly = nil
                    beat.routineActivity = routine or routineCraft
                end
            end
            if beat.compose == CraftedTogether or ordinaryFishing or (shortCraft or rec.first and (rec.kind ~= "craft" or e.kind ~= "day"))
                and (rec.quantity or 0) > 1 then
                local words = Words(rec, JOURNAL_WORDS)
                beat.sources, beat.sourceClaims, beat.sourceRecords = { words }, { { DetailClaim(rec, words) } }, { rec }
            end
            if #records > 1 and learned.t < e.from then
                Text.LinkEarlier(beat, j, "workmanship", learned, rec.t, L["Read when you learned the recipe"])
            elseif rec.kind == "fish" and rec.returned then
                local prior = Work.EarlierCatch(j, rec, e.from)
                if prior then
                    Text.LinkEarlier(beat, j, "workmanship", prior, rec.t, L["Read the earlier fishing visit"])
                end
            end
            if not highlight and ns.WorldMoments.CoversFishingCatch(rec, e.worldMoments) then
                beat.detailsOnly, beat.automatic = true, nil
            end
            add(Text.Story(beat))
        end
    end
end

local function BriefWork(records, summary)
    local indices, used = {}, {}
    for i, rec in ipairs(records) do
        if Work.Important(rec) then
            indices[#indices + 1], used[i] = i, true
            if #indices >= 3 then return indices end
        end
    end
    for i, rec in ipairs(records) do
        if not used[i] and rec.kind ~= "wornGift" and (not summary or rec.kind ~= "apply") then
            indices[#indices + 1], used[i] = i, true
            if #indices >= 3 then break end
        end
    end
    return indices
end

local function StackProduct(rec)
    if rec.kind ~= "craft" or rec.itemGUID or rec.custom or rec.inserted or rec.customOf
        or type(rec.itemID) ~= "number" or rec.itemID < 1
        or type(rec.quantity) ~= "number" or rec.quantity < 1 or rec.quantity % 1 ~= 0 then return end
    local name = Work.Title(rec, true)
    if name then return rec.itemID .. ":" .. tostring(rec.quality) .. ":" .. name, name end
end

local function DatedWork(records)
    local rows, products = {}, {}
    for i, rec in ipairs(records) do
        if rec.kind ~= "wornGift" then
            local product, name = StackProduct(rec)
            local row = product and products[product]
            if row then
                row.records[#row.records + 1] = rec
                row.quantity = row.quantity + rec.quantity
            else
                row = { key = rec.diaryRecordID or "legacy-" .. i, records = { rec },
                    name = name, quantity = rec.quantity }
                rows[#rows + 1] = row
                if product then products[product] = row end
            end
        end
    end
    for _, row in ipairs(rows) do
        local first = row.records[1]
        if #row.records > 1 then
            local sources = {}
            for i, rec in ipairs(row.records) do sources[i] = DetailSource(rec) end
            row.text = Fmt(JOURNAL_WORDS.made, Quantity(row, row.name))
            row.claims = { Text.Narrative.Claim("work.made", "recorded-craft-total", first.t, row.text,
                sources, { item = first.itemID, quantity = row.quantity }) }
        else
            row.text = Words(first, JOURNAL_WORDS)
            row.claims = { DetailClaim(first, row.text) }
        end
    end
    if #rows > 0 then return rows end
end

Text.RegisterLines("workmanship", { at = 67, outing = false, episodes = WorkEpisodes, lines = function(e, _, _, summary)
    local records = e.workmanship or {}
    if e.kind == "day" and not summary then return DatedWork(records) end
    local indices = BriefWork(records, summary)
    local understood, claims = {}, {}
    for i, index in ipairs(indices) do
        local rec = records[index]
        local words = Words(rec, JOURNAL_WORDS)
        understood[i] = words
        claims[#claims + 1] = DetailClaim(rec, words)
    end
    return #understood > 0 and table.concat(understood, " ") or nil, nil, claims
end })

function Work.StoryWords(story)
    local rec, lines = story.work, {}
    local title = Work.Title(rec) or L["Item story"]
    local where = rec.subZone or rec.zone
    if rec.kind == "enchant" then
        lines[1] = where and Fmt(L["You enchanted it in %s."], Text.Written(where)) or L["You enchanted it."]
    elseif rec.kind == "craft" and not rec.itemGUID then
        local goods = Quantity(rec, Work.Title(rec))
        lines[1] = goods and where and Fmt(L["You made %1$s in %2$s."], goods, Text.Written(where)) or Work.Words(rec)
    else
        lines[1] = where and Fmt(L["You made it in %s."], Text.Written(where)) or L["You made it."]
    end
    if rec.level then lines[1] = lines[1] .. " " .. Fmt(L["You were level %d."], rec.level) end
    local learned = story.learned
    if learned then
        lines[#lines + 1] = learned.level and Fmt(L["You learned the recipe at level %d."], learned.level)
            or L["You learned this recipe earlier."]
    end
    if rec.wear then
        lines[#lines + 1] = rec.wear.level and Fmt(L["You first wore it at level %d."], rec.wear.level)
            or L["You put it on."]
    end
    local new = story.replacement
    if new then
        local name = ns.Upgrades.Name(new)
        lines[#lines + 1] = name and Fmt(L["You set it aside for %s."], name) or L["You set it aside for another piece."]
        if new.level then lines[#lines] = lines[#lines] .. " " .. Fmt(L["You were level %d."], new.level) end
    end
    if story.enchanted then lines[#lines + 1] = L["You also enchanted this piece."] end
    local recipient = story.person and ns.Characters.FullName(story.person)
    if recipient then
        lines[#lines + 1] = Fmt(story.oneWayTrade and L["You gave it to %s."] or L["You traded it to %s."], recipient)
    end
    return title, lines
end
