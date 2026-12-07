-- Trade (INT-1): a trade the client confirmed, a row on the person traded
-- with, saying what changed hands. Significant exchanges can also supply
-- a factual line in the player's outing from the same receipt.
--
--   Kind.lua     what a trade is to the diary: its row kind, its words and
--                icon on the timeline
--   Capture.lua  the trade window watched, and what is stored once the
--                client says the trade completed
--   Dev.lua      its part of /sd testdata: Tester's three trades (never
--                packaged)
--
-- Everything is registered into the core's and the UI's registries, so no
-- file outside this folder declares the trade row. Its own names are on
-- ns.Trade, made here, the first of its files the TOC loads.
--
-- What stays core, because it is the diary's substrate and not this
-- feature's detection:
--   - the timeline's activity "trade" (Core/Timeline.lua's RANK, Tally's
--     trade sums: items and money given and received over an episode) and
--     its headline words ("Traded", "N trades"; UI/Words/Timeline.lua), keyed
--     by activity, not by row kind;
--   - item quality (Timeline.TradeQuality, Timeline.UNCOMMON, TLN-5), which
--     the episodes read as well as this kind's `moment`;
--   - the "trade" art (UI/Style/Art.lua), the activity's icon too;
--   - the "trade" mark on Recently nearby's day (`dealt`; Core/Sightings.lua's
--     DEALT_RANK, UI/Journal/Nearby.lua's words);
--   - ns.Recent's "trade" (Core/Candidates.lua's RECENT_KINDS: the picker's
--     "you traded with them"), which Capture.lua sets through ns.Recent.Set;
--   - SD_TRADE_COMPLETED (guid, received, row), the message Capture.lua fires
--     as it stores a trade (Core/Events.lua), for whoever cares what was
--     received from whom; this feature does not know who listens.
--
-- This file: the kind, whole (Core/Rows.lua's spec in one call, words and
-- icon included).

local addonName, ns = ...

local Trade = {}
ns.Trade = Trade

--------------------------------------------------------------------------
-- The People row
--------------------------------------------------------------------------
--
-- Within arm's reach, so a live row is "last seen" too and opens a
-- together session with a diary entry; it counts as meeting them outside a
-- session, leaves the "trade" mark on Recently nearby's day, makes a person
-- matter, and is the timeline's "trade" activity. A trade is a moment of
-- its own when something of note changed hands.
--
-- Its words: "Traded: gave 10x [Linen Cloth]; got 5s", or "Traded" where
-- the window was empty.

local Items = ns.UI.TimelineText.Items
local L, Fmt = ns.L, ns.Fmt
local Text = ns.UI.JourneyText

local function ItemName(item)
    local link = item and item.link
    if type(link) ~= "string" or link == "" then return nil end
    return link:match("|h%[(.-)%]|h") or link:match("^%[(.-)%]$") or link
end

local priorWords = {
    craft = { L["They made it %s.##zone"], L["They made it on %s."] },
    quest = { L["They earned it as a quest reward %s.##zone"], L["They earned it as a quest reward on %s."] },
    vendor = { L["They bought it %s.##zone"], L["They bought it on %s."] },
    loot = { L["They found it %s.##zone"], L["They found it on %s."] },
    wear = { L["They wore it %s.##zone"], L["They wore it on %s."] },
    victory = { L["They were wearing it when a fight %s ended in victory.##zone"],
        L["They were wearing it when a fight ended in victory."] },
}

local creditedWords = {
    craft = { L["%1$s made it %2$s.##zone"], L["%1$s made it on %2$s."] },
    quest = { L["%1$s earned it as a quest reward %2$s.##zone"], L["%1$s earned it as a quest reward on %2$s."] },
    vendor = { L["%1$s bought it %2$s.##zone"], L["%1$s bought it on %2$s."] },
    loot = { L["%1$s found it %2$s.##zone"], L["%1$s found it on %2$s."] },
    wear = { L["%1$s wore it %2$s.##zone"], L["%1$s wore it on %2$s."] },
    victory = { L["%1$s was wearing it when a fight %2$s ended in victory.##zone"],
        L["%s was wearing it when a fight ended in victory."] },
}

local function PriorWords(event, receivedAt, author)
    if type(event) ~= "table" or not ns.JourneyID(event.time) or event.time > receivedAt then return end
    local templates = (author and creditedWords or priorWords)[event.kind]
    if not templates then return end
    if event.kind == "quest" and ns.JourneyID(event.questID) then
        local api = C_QuestLog
        local title = api and api.GetTitleForQuestID and ns.Plain(api.GetTitleForQuestID(event.questID))
        if type(title) == "string" and title ~= "" then
            if author then return Fmt(L["%1$s earned it for completing “%2$s”."], author, Text.Written(title)) end
            return Fmt(L["They earned it for completing “%s”."], Text.Written(title))
        end
    end
    local map = ns.JourneyID(event.mapID)
    local zone = map and ns.MapName(map)
    if zone then
        local where = ns.ZoneIn(map, zone)
        if where then return author and Fmt(templates[1], author, where) or Fmt(templates[1], where) end
    end
    if event.kind == "victory" then return author and Fmt(templates[2], author) or templates[2] end
    local day = ns.UI.Format.DayMonth(event.time, receivedAt)
    return author and Fmt(templates[2], author, day) or Fmt(templates[2], day)
end

local function HistoryField(leg)
    if type(leg.itemHistory) == "table" and #leg.itemHistory > 0 then return "itemHistory" end
    if type(leg.itemStory) == "table" and #leg.itemStory > 0 then return "itemStory" end
end

local function AddHistoryWords(words, leg, field, receivedAt, giver)
    local function AddFacts(facts, before, author)
        local start = #words
        for _, event in ipairs(facts) do
            local previous = PriorWords(event, before, #words == start and author or nil)
            if previous then words[#words + 1] = previous end
        end
    end
    if field == "itemStory" then
        AddFacts(leg.itemStory, receivedAt)
        return
    end
    for _, chapter in ipairs(leg.itemHistory) do
        if type(chapter) == "table" and ns.JourneyID(chapter.time) and chapter.time <= receivedAt
            and type(chapter.author) == "string" and chapter.author ~= "" and type(chapter.facts) == "table" then
            if #chapter.facts > 0 then
                AddFacts(chapter.facts, chapter.time, Text.Written(chapter.author))
            elseif chapter.author ~= giver or chapter.time < receivedAt then
                words[#words + 1] = Fmt(L["%s passed it on."], Text.Written(chapter.author))
            end
        end
    end
end

local function ItemHistories(row, guid, selected)
    local name = ns.Characters.FullName(guid)
    if not (name and ns.JourneyID(row.time)) then return end
    local lines = {}
    for _, leg in ipairs(row.context and row.context.received or {}) do
        local ref = ns.History.TradeLineRef(row, "received", leg.slot)
        local item = ItemName(leg)
        local field = HistoryField(leg)
        if field and ref and item and leg.count == 1 and (not selected or selected == leg) then
            local words = { Fmt(L["I received %1$s from %2$s, along with its history."], Text.Written(item), Text.Written(name)) }
            AddHistoryWords(words, leg, field, row.time, name)
            if #words > 1 then
                local text = table.concat(words, " ")
                local claim = Text.Narrative.Claim("item.history-shared", "received-trade-history", row.time, text, {
                    { ref = ref, fields = { "$counterpart", "$transaction", "$kind", "slot", "link", "count", field } },
                }, { counterpart = guid, transaction = row.context.tradeId, slot = leg.slot })
                lines[#lines + 1] = { key = ref, text = text, claims = { claim } }
            end
        end
    end
    return #lines > 0 and lines or nil
end

-- The search result names just the item the reader remembers. Direction
-- is from the other person's side, as their name heads the result.
local function SearchClues(row)
    local c, lines = row.context or {}, {}
    local function Side(items, wording)
        for _, item in ipairs(items or {}) do
            local name = ItemName(item)
            if name then
                local count = item.count
                local what = count and count > 1 and Fmt(L["%1$d × %2$s"], count, name) or name
                lines[#lines + 1] = Fmt(wording, what)
            end
        end
    end
    Side(c.received, L["Gave you %s"])
    Side(c.given, L["You gave them %s"])
    return lines
end

ns.Rows.Register("trade", { proximity = true, plate = 7, opens = true, meeting = true, dealt = "trade", matters = true,
    activity = "trade", storyOpening = true, pastEncounter = function() return true end,
    anchorID = function(row) return row.context and row.context.tradeId end,
    searchClues = SearchClues,
    itemHistories = ItemHistories,
    moment = function(row) return ns.Timeline.TradeQuality(row) >= ns.Timeline.UNCOMMON end,
    text = function(row)
        local c = row.context or {}
        local format = ns.UI.Format
        local given = c.given and #c.given > 0 and Items(c.given)
        local received = c.received and #c.received > 0 and Items(c.received)
        local paid = (c.moneyGiven or 0) > 0 and format.Money(c.moneyGiven)
        local collected = (c.moneyReceived or 0) > 0 and format.Money(c.moneyReceived)
        if (given or paid) and not (received or collected) then
            return Fmt(format.You(row.me, L["{You} gave %s"]), format.List({ given or paid, given and paid or nil }))
        elseif (received or collected) and not (given or paid) then
            return Fmt(format.You(row.me, L["{You} received %s"]), format.List({ received or collected, received and collected or nil }))
        end
        local parts = {}
        if given then parts[#parts + 1] = Fmt(L["gave %s"], given) end
        if paid then parts[#parts + 1] = Fmt(L["gave %s"], paid) end
        if received then parts[#parts + 1] = Fmt(L["got %s"], received) end
        if collected then parts[#parts + 1] = Fmt(L["got %s"], collected) end
        if #parts == 0 then return L["Traded"] end
        return Fmt(L["Traded: %s"], ns.UI.TimelineText.Join(parts, L["%1$s; %2$s"]))
    end,
    icon = "trade" })

-- Derived from the completed interaction rows each time the source
-- changes. No receipt or partner is copied to the route's saved data.
local snapshots = setmetatable({}, { __mode = "k" })

local function SingleItemTransfer(context, items, other)
    if items and #items == 1 and items[1].count == 1 and not next(other or {})
        and (context.moneyGiven or 0) == 0 and (context.moneyReceived or 0) == 0 then
        return ItemName(items[1]) ~= nil
    end
end

local function ConfirmedTrades(ctx)
    local cached = snapshots[ctx]
    if cached and cached.version == ns.dataVersion then return cached.rows end
    local rows = {}
    for guid, interactions in pairs(ctx.interactions or {}) do
        for _, row in ipairs(interactions) do
            local c = row.context
            if row.me == ctx.me and row.type == "trade" and c and type(c.tradeId) == "number" then
                local quality = ns.Timeline.TradeQuality(row)
                local outgoing = SingleItemTransfer(c, c.given, c.received)
                -- A single outgoing item can lead a quiet day even at ordinary quality.
                local standalone = quality < 3 and outgoing == true
                local hasHistory
                for _, leg in ipairs(c.received or {}) do
                    if HistoryField(leg) then hasHistory = true; break end
                end
                if quality >= ns.Timeline.UNCOMMON or standalone or hasHistory then
                    local gift = quality >= ns.Timeline.UNCOMMON
                        and (outgoing or SingleItemTransfer(c, c.received, c.given))
                    rows[#rows + 1] = { row = row, guid = guid, quality = quality, standalone = standalone,
                        gift = gift, outgoing = outgoing }
                end
            end
        end
    end
    table.sort(rows, function(a, b)
        if a.row.time ~= b.row.time then return a.row.time < b.row.time end
        return a.row.context.tradeId < b.row.context.tradeId
    end)
    snapshots[ctx] = { rows = rows, version = ns.dataVersion }
    return rows
end

ns.JourneyRecap.RegisterMoment("local-trade", { order = 49, entry = "confirmedTrades", readingOnly = true,
    gather = function(_, first, last, entry, ctx)
        if not ctx.me then return end
        for _, trade in ipairs(ConfirmedTrades(ctx)) do
            if trade.row.time >= last then break end
            if trade.row.time >= first then entry.confirmedTrades[#entry.confirmedTrades + 1] = trade end
        end
    end })

local function TradedSide(items, money)
    local parts = {}
    for _, item in ipairs(items or {}) do
        local name = ItemName(item)
        if name then
            name = ns.UI.JourneyText.Written(name)
            parts[#parts + 1] = type(item.count) == "number" and item.count > 1 and Fmt(L["%1$d × %2$s"], item.count, name)
                or name
        end
    end
    if type(money) == "number" and money > 0 then parts[#parts + 1] = ns.UI.Format.Money(money) end
    return ns.UI.Format.List(parts)
end

function Trade.ReceiptStory(given, received, partner)
    if given and received then
        return partner and Fmt(L["I gave %1$s %2$s for %3$s."], partner, given, received)
            or Fmt(L["I traded %1$s for %2$s."], given, received)
    elseif received then
        return partner and Fmt(L["I received %1$s from %2$s."], received, partner)
            or Fmt(L["I received %s in a trade."], received)
    elseif given then
        return partner and Fmt(L["I gave %1$s to %2$s."], given, partner) or Fmt(L["I gave %s in a trade."], given)
    end
end

local function TradeStory(trade, standalone)
    local c = trade.row.context
    local given, received = TradedSide(c.given, c.moneyGiven), TradedSide(c.received, c.moneyReceived)
    local name = ns.Characters.FullName(trade.guid)
    local partner = name and ns.UI.JourneyText.Written(name)
    if given and not received and standalone and ns.Locale.Is("enUS") then
        local id = tonumber(c.given[1].link:match("|Hitem:(%d+)"))
        local max = id and C_Item and C_Item.GetItemMaxStackSizeByID
            and ns.Plain(C_Item.GetItemMaxStackSizeByID(id))
        if max == 1 then given = ns.UI.JourneyText.IndefiniteItem(given) end
    end
    return Trade.ReceiptStory(given, received, partner)
end

ns.UI.JourneyText.RegisterLines("local-trade", { at = 48, outing = false,
    lines = function(entry)
        for _, trade in ipairs(entry.confirmedTrades or {}) do
            local standalone = entry.kind == "day" and trade.standalone
            if standalone or trade.quality >= ns.Timeline.UNCOMMON then return TradeStory(trade, standalone) end
        end
    end,
    episodes = function(entry, journey, add)
        for _, trade in ipairs(entry.confirmedTrades or {}) do
            local row = trade.row
            local standalone = entry.kind == "day" and trade.standalone
            local text = (standalone or trade.quality >= ns.Timeline.UNCOMMON) and TradeStory(trade, standalone)
            if text then
                local gift = entry.kind == "day" and trade.gift and ns.Characters.FullName(trade.guid) ~= nil
                local ref, title = ns.History.Ref(row, "interactions"), L["A trade"]
                local claim = ref and ns.UI.JourneyText.Narrative.Claim("trade.completed", "confirmed-trade-caption", row.time, title,
                    { { ref = ref, fields = { "$kind", "time", "context.tradeId" } } }, { trade = row.context.tradeId })
                local recipient = trade.outgoing and ns.Characters.FullName(trade.guid) and trade.guid
                local withGesture = recipient and ns.SharedPlay.GestureAfter(entry, journey, recipient, row, row.time)
                local giftClaim = withGesture and ref and Text.Narrative.Claim("trade.gave", "confirmed-outgoing-gift", row.time,
                    text, { { ref = ref, fields = { "$counterpart", "time", "mapID", "subZone", "context.tradeId",
                        "context.given", "context.received", "context.moneyGiven", "context.moneyReceived" } } })
                add(ns.UI.JourneyText.Story({ id = "trade:" .. row.context.tradeId, text = text, at = row.time, title = title, titleClaims = { claim },
                    person = trade.guid, records = { row }, priority = giftClaim and 54 or 43, questInterlude = gift,
                    gestureRecipient = giftClaim and recipient, claims = giftClaim and { giftClaim },
                    automatic = trade.quality >= 3 or standalone }))
            end
        end
    end,
})

Text.RegisterLines("received-item-history", { at = 48.1, onlyInDetails = true, lines = function(entry, _, _, _, original)
    local lines = {}
    for _, trade in ipairs((original or entry).confirmedTrades or {}) do
        for _, line in ipairs(ItemHistories(trade.row, trade.guid) or {}) do lines[#lines + 1] = line end
    end
    return #lines > 0 and lines or nil
end })
