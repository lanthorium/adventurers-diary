-- Upgrades' words: the card's heading (how the item came), the slot's
-- phrase (the small note and the caption), the tooltips, the trader's words
-- on their margin note (Upgrades.PERSON), the caption's words and the
-- level's sentences. What is said where is the signed proposal's
-- (.claude/ui-proposal/upgrades.md, "Strings"). Copy changes go through
-- the copywriter skill, as every player-read word does.
--
-- No item level is ever said (the user, 15 Nov: "no ilvl").
--
-- Whole phrases, never glued from parts: a translation's article goes
-- with its noun.

local addonName, ns = ...

local Upgrades = ns.Upgrades
local Text = ns.UI.JourneyText
local Capital, Who, Day, Glue, Short, NUMBER = Text.Capital, Text.Who, Text.Day, Text.Glue, Text.Short, Text.NUMBER
local L, Fmt = ns.L, ns.Fmt

-- The item's name, out of its link.
local function ItemName(link)
    return type(link) == "string" and (link:match("|h%[(.-)%]|h") or link:match("%[(.-)%]")) or nil
end
Upgrades.ItemName = ItemName

-- What an upgrade's item is called, and what it took the place of.
local function Name(rec)
    return rec and ItemName(rec.link) or nil
end
Upgrades.Name = Name

local function WasName(rec)
    return rec and rec.was and ItemName(rec.was.link) or nil
end
Upgrades.WasName = WasName

-- Who supplied an upgrade in a trade, while the diary still knows them.
local function Trader(rec)
    return rec and Upgrades.TradeSourceKnown(rec) and ns.Characters.Get(rec.guid) and rec.guid or nil
end
Upgrades.Trader = Trader

--------------------------------------------------------------------------
-- The card's heading
--------------------------------------------------------------------------

-- How the item came, in the diary's hand, over the card. `short` is the
-- narrow form, tried where the full one does not fit. A trade names the
-- trader while the diary knows them. An unknown source is "newly worn". The diary
-- speaks to "you", so what the player made is "yourself", never "myself".
local HEADING = { loot = L["Looted"], quest = L["A quest's reward"], vendor = L["Bought"],
    craft = L["Made it yourself"], mail = L["Came by mail"] }
local HEADING_SHORT = { quest = L["From a quest"], craft = L["Made by hand"], mail = L["By mail"] }

function Upgrades.Heading(rec, short)
    if Upgrades.TradeSourceKnown(rec) then
        local name = Who(rec.guid)
        if not name then return L["From a trade"] end
        return short and Fmt(L["From %s"], name) or Capital(Fmt(L["traded by %s"], name))
    end
    return short and HEADING_SHORT[rec.from] or HEADING[rec.from] or L["Newly worn"]
end

--------------------------------------------------------------------------
-- The slot's phrase
--------------------------------------------------------------------------

-- What was put on, by its slot: the small note's line for one piece, and
-- the caption's word ("new gloves": the user, 15 Nov). The off hand and
-- the ranged slot say what the item is where the client tells. Each is
-- whole, its article with it: the trader's margin note says it after
-- "traded you" (PERSON, below).
local SLOT = {
    [1] = L["a new helm"], [2] = L["a new necklace"], [3] = L["new shoulders"], [5] = L["a new chest piece"],
    [6] = L["a new belt"], [7] = L["new leggings"], [8] = L["new boots"], [9] = L["new bracers"],
    [10] = L["new gloves"], [11] = L["a new ring"], [12] = L["a new ring"], [13] = L["a new trinket"],
    [14] = L["a new trinket"], [15] = L["a new cloak"], [16] = L["a new weapon"], [17] = L["a new off-hand piece"],
    [18] = L["a new ranged weapon"],
}
-- The client's numbers: Enum.ItemClass.Weapon and its wand.
local WEAPON, WAND = 2, 19

function Upgrades.Slot(rec)
    if (rec.slot == 17 or rec.slot == 18) and C_Item and C_Item.GetItemInfoInstant then
        local _, id = Upgrades.Key(rec.link)
        if id then
            local _, _, _, equipLoc, _, classID, subclassID = C_Item.GetItemInfoInstant(id)
            if rec.slot == 17 and equipLoc == "INVTYPE_SHIELD" then return L["a new shield"] end
            if rec.slot == 17 and classID == WEAPON then return L["a new off-hand weapon"] end
            if rec.slot == 18 and classID == WEAPON and subclassID == WAND then return L["a new wand"] end
            -- The ranged slot is a libram's, an idol's and a totem's too.
            if rec.slot == 18 and equipLoc == "INVTYPE_RELIC" then return L["a new relic"] end
        end
    end
    return SLOT[rec.slot] or L["a new piece"]
end

-- The small note's line for two pieces or more on a plate.
function Upgrades.Pieces(n)
    return ns.Plural(n, L["a new piece|%s new pieces##plural"], NUMBER[n] or tostring(n))
end

--------------------------------------------------------------------------
-- Tooltips
--------------------------------------------------------------------------

-- How it came, for a list, in the words a first found's tooltip says it;
-- nil where nothing said.
local HOW = { loot = L["looted"], quest = L["a quest's reward"], vendor = L["bought"], craft = L["made by hand"],
    mail = L["by mail"] }

function Upgrades.How(rec)
    if Upgrades.TradeSourceKnown(rec) then
        local name = Who(rec.guid)
        return name and Fmt(L["traded by %s"], name) or L["from a trade"]
    end
    return HOW[rec.from]
end

local function Joined(parts, n)
    local list = {}
    for i = 1, n do
        if parts[i] then list[#list + 1] = parts[i] end
    end
    return ns.UI.TimelineText.Join(list)
end

-- One upgrade's mark: the slot's phrase, and under it the item, how it
-- came, the level and the day ("Wolfskin Bracers, a quest's reward, at
-- level 11, yesterday").
function Upgrades.Tip(m, now)
    local rec = m.upgrade or m
    return Capital(Upgrades.Slot(rec)), Joined({ Name(rec), Upgrades.How(rec),
        rec.level and Fmt(L["at level %d"], rec.level) or nil, Day(rec.t, now) }, 4)
end

-- A tooltip's last line for everything under one mark, as the core says
-- it for every mark (Text.Foot).
local function Foot(list, now)
    local a = {}
    for _, r in ipairs(list) do
        if r.t then a.from, a.to = math.min(a.from or r.t, r.t), math.max(a.to or r.t, r.t) end
        if r.level then
            a.levelFrom, a.levelTo = math.min(a.levelFrom or r.level, r.level), math.max(a.levelTo or r.level, r.level)
        end
    end
    return Text.Foot(a, now)
end

-- Every upgrade on one mark, told once together: the slot's phrase (or
-- how many), a line an item, then when and at what level. `bare` leaves
-- the item's name out where its own tooltip names it.
function Upgrades.Tips(list, now, bare)
    local recs, lines = {}, {}
    for _, m in ipairs(list) do recs[#recs + 1] = m.upgrade or m end
    for _, rec in ipairs(recs) do
        local name, how = not (bare and #recs == 1) and Name(rec) or nil, Upgrades.How(rec)
        if name and how then
            lines[#lines + 1] = Fmt(L["%1$s, %2$s"], name, how)
        elseif name or how then
            lines[#lines + 1] = name or Capital(how)
        end
    end
    lines[#lines + 1] = Foot(recs, now)
    local title = #recs == 1 and Upgrades.Slot(recs[1]) or Upgrades.Pieces(#recs)
    return Capital(title), lines
end

-- The line under the new item's own tooltip: how it came, the level, the
-- day, and what it took the place of ("From Brannoc, at level 14,
-- yesterday, in place of Ragged Leather Bracers").
function Upgrades.TipLine(rec, now)
    local line = Joined({ Upgrades.How(rec), rec.level and Fmt(L["at level %d"], rec.level) or nil,
        Day(rec.t, now) }, 3)
    local was = WasName(rec)
    if was then line = Fmt(L["%1$s, in place of %2$s"], line, was) end
    return Capital(line)
end

-- The line under the old item's own tooltip.
function Upgrades.WasLine(rec, now)
    return rec.level and Fmt(L["Worn until level %d"], rec.level) or L["Worn before"]
end

-- The story is about the traded item, wherever it is opened. The level at
-- the trade and the level at first wear describe different moments.
function Upgrades.StoryWords(story)
    local item, level = story.gift, story.receivedLevel
    local name = Who(Trader(item))
    local lines = {}
    if name then
        lines[1] = level and Fmt(L["%1$s traded you this at level %2$d."], name, level)
            or Fmt(L["%s traded you this."], name)
    else
        lines[1] = level and Fmt(L["You received this in a trade at level %d."], level)
            or L["You received this in a trade."]
    end
    if item.level and item.level ~= level then
        lines[#lines + 1] = Fmt(L["You put it on at level %d."], item.level)
    end
    local replacement = story.replacement
    if replacement then
        local nextItem = Name(replacement)
        if nextItem and replacement.level then
            lines[#lines + 1] = Fmt(L["At level %1$d, you set it aside for %2$s."], replacement.level, nextItem)
        elseif nextItem then
            lines[#lines + 1] = Fmt(L["You set it aside for %s."], nextItem)
        elseif replacement.level then
            lines[#lines + 1] = Fmt(L["You set it aside at level %d."], replacement.level)
        else
            lines[#lines + 1] = L["You set it aside later."]
        end
    end
    return Name(item) or L["Item from a trade"], lines
end

function Upgrades.OutingWords(story, now)
    local item = story.item
    local function When(at)
        local day = Day(at, now)
        if story.found == story.worn then
            return Fmt(L["%1$s at %2$s##date"], day, ns.UI.Format.Clock(at))
        end
        return day
    end
    return story.name or Capital(L["a new piece"]), {
        Fmt(L["It was in your bags on %s."], When(item.found)),
        Fmt(L["You first wore it on %s."], When(item.t)),
    }
end

--------------------------------------------------------------------------
-- The trader's margin note
--------------------------------------------------------------------------

-- A worn item from a trade is its trader's moment too (Kind.lua's
-- `person`): "traded you new gloves". The slot's phrase is held together
-- by no-break spaces, as the note's other phrases are.
Upgrades.PERSON = {
    tier = 1,
    say = function(m)
        return Fmt(L["traded you %s"], Glue(Upgrades.Slot(m.upgrade or m)))
    end,
}

--------------------------------------------------------------------------
-- The caption's words
--------------------------------------------------------------------------

-- One upgrade in a plate's caption, and whether its trader is named, here
-- or on the card. With its card beside the plate (`c.said.upgrade`: the
-- moments or records whose card is drawn) the slot's phrase is enough;
-- left off, the item is named. A piece whose trader the card does not name
-- (it is left off) names them, where the diary knows them and no margin
-- note of theirs is beside the plate ("new bracers", "new bracers:
-- Wolfskin Bracers", "new bracers from Brannoc": a first found's joins).
function Upgrades.Caption(m, c)
    local rec = m.upgrade or m
    local slot = Upgrades.Slot(rec)
    local shown = c.said.upgrade or {}
    if shown[m] or shown[rec] then return slot, m.gift == true end
    local trader = Trader(rec)
    if trader and c.named[trader] then return slot, true end
    local short = trader and ns.Diary.IsDiary(trader) and Short(trader)
    if short then return Fmt(L["%1$s from %2$s"], slot, short), true end
    local name = Name(rec)
    return name and Fmt(L["%1$s: %2$s"], slot, name) or slot, false
end

-- The filler pieces in a caption's tail, counted and never named.
function Upgrades.CaptionPieces(n)
    return ns.Plural(n, L["a new piece of gear|%s new pieces of gear##plural"], NUMBER[n] or tostring(n))
end

--------------------------------------------------------------------------
-- The level's entry
--------------------------------------------------------------------------

-- The leading upgrade in a sentence: the item, and what it took the place
-- of. `first`: the item is also a first found of the entry, whose
-- paragraph (just before this one) has named it and said how it came, so
-- this only says it went on.
--
-- An item's name takes no article and no pronoun after it: the diary
-- cannot tell "the Wolfskin Bracers ... them" from "the Tattered Cloak ...
-- it", and "the" sits badly before a name that is someone's ("Thornspike's
-- Hood"). The old item is "your ..." and the new one is said bare.
--
-- An upgrade always took the place of something of its kind (Kind.lua,
-- since 16 Nov); nil, so nothing is said of it, only where that item's
-- name does not read from its link.
function Upgrades.Sentence(rec, first)
    local name, was = Name(rec) or L["a new piece"], WasName(rec)
    if not was then return nil end
    if first then return Fmt(L["My %s made way for it."], was) end
    local trader = Who(Trader(rec))
    if trader then return Fmt(L["I replaced my %1$s with %2$s from a trade with %3$s."], was, name, trader) end
    return Fmt(L["I replaced my %1$s with %2$s."], was, name)
end

-- The other pieces, counted and never named. `alone`: the entry has no
-- leading upgrade, so this is all that is said ("You put on two new
-- pieces of gear."); after the leading one, "Two more pieces of gear went
-- on besides.", which does not say "you put on" twice running.
function Upgrades.More(n, alone)
    local number = NUMBER[n] or tostring(n)
    if alone then
        return Capital(ns.Plural(n,
            L["I put on a new piece of gear.|I put on %s new pieces of gear.##plural"], number))
    end
    return Capital(ns.Plural(n,
        L["I put on one other piece of gear.|I put on %s other pieces of gear.##plural"], number))
end

-- The entry's paragraph, or nil: the leading upgrade's sentence, then the
-- pieces counted. Whether the leading item is a first found of the same
-- entry is read off the firsts' own entry field (e.finds, each { kind,
-- rec }) by the item's key: the one thing here that looks at another
-- feature's, one way and at call time, so the two paragraphs do not name
-- one item twice.
function Upgrades.Lines(e)
    local lead, pieces = e.upgrades and e.upgrades[1], #(e[Upgrades.PIECES] or {})
    local lines = {}
    if lead then
        local first = false
        for _, f in ipairs(e.finds or {}) do
            first = first or (f.rec ~= nil and Upgrades.Key(f.rec.link) == lead.key)
        end
        lines[#lines + 1] = Upgrades.Sentence(lead, first)
    end
    if pieces > 0 then lines[#lines + 1] = Upgrades.More(pieces, not lead) end
    if #lines == 0 then return nil end
    return table.concat(lines, " ")
end

--------------------------------------------------------------------------
-- Registered: the level's prose, the plates' caption words
--------------------------------------------------------------------------

-- The upgrades' paragraph, straight after the firsts found (40) and
-- before a chain's finales (50): what was found, then what was put on.
local function ReceivedStory(name, source)
    if not source or source.inferred then return end
    if source.kind == "quest" and source.title then
        return Fmt(L["I received %1$s for “%2$s”."], name, Text.Written(source.title))
    end
    if source.boss then
        local words = source.won and L["I won %1$s after %2$s fell."] or L["I looted %1$s after %2$s fell."]
        return Fmt(words, name, Text.Written(source.boss))
    end
    if source.won and source.title then
        return Fmt(L["I won %1$s %2$s.##zone"], name, ns.DungeonIn(source.instanceID, Text.Written(source.title)))
    end
end

local book = ns.PublishedBook
book.RegisterErasureRepair("recorded-wear-with-trade-origin", function(owner, _, block, erased)
    local worn, receipt = block.claims[1], block.claims[2]
    local trade = worn.arguments.trade
    if worn.predicate ~= "item.worn" or worn.first ~= 1 or worn.last ~= #block.text or #worn.sources ~= 1
        or #block.claims > 2 or #block.stories > 1 or not (trade and block.support[trade] and erased(trade)) then return end
    if receipt and (receipt.predicate ~= "item.received" or receipt.form ~= "recorded-receipt-of-exact-copy"
        or receipt.first ~= worn.first or receipt.last ~= worn.last) then return end
    local binding = worn.sources[1]
    if erased(binding.ref) or book.SourceSignature(owner)(binding.ref, binding) ~= binding.digest then return end
    local source = ns.History.Resolve(owner, binding.ref)
    local name = source and Name(source.record)
    if not name then return end
    local words = Fmt(L["I put on %s."], name)
    local retained = {}
    for key, value in pairs(worn) do retained[key] = value end
    retained.last, retained.form = #words, "recorded-wear-of-exact-copy"
    retained.arguments = { item = worn.arguments.item, owner = owner }
    local support = book.Dependencies(owner, { binding.ref })
    return { { text = words, at = worn.at, support = support, people = {},
        stories = block.stories, claims = { retained }, claimsComplete = true } }
end)

local function WearEpisodes(e, j, add)
    for _, list in ipairs({ e.upgrades or {}, e[Upgrades.PIECES] or {} }) do
        for _, rec in ipairs(list) do
            local name = Name(rec)
            if name and not (rec.custom or rec.customOf or rec.inserted) and rec.t >= e.from and rec.t < e.to then
                local line, person, priority, receipt, claims
                local sources, sourceClaims, sourceRecords
                local automatic = true
                local function Worn(words, form)
                    local exact = rec.itemGUID
                    return Text.Narrative.Claim("item.worn", form or (exact and "recorded-wear-of-exact-copy" or "recorded-equipment-change"),
                        rec.t, words, { { record = rec, fields = { "t", "itemGUID", "link" } } },
                        { item = exact or rec.key })
                end
                if rec.from == "trade" then
                    local worn = Fmt(L["I put on %s."], name)
                    line, claims = worn, { Worn(worn) }
                    local story = rec.tradeId and rec.itemGUID and Upgrades.TradeStory(j, rec)
                    local trade = story and story.trade
                    local tradeRef = trade and ns.History.Ref(trade, "interactions")
                    local owner = e.me or ns.ownGUID
                    local trader = trade and not (tradeRef and ns.History.IsErased(owner, tradeRef)) and rec.guid
                    local who = trader and ns.Characters.FullName(trader)
                    if who and trade.time <= rec.t then
                        receipt, person, priority = trade, trader, 90
                        local context, received = trade.context
                        local paid = next(context.given or {}) or (context.moneyGiven or 0) > 0
                        who = Text.Written(who)
                        if trade.time < e.from then
                            received = Fmt(paid and L["I’d traded for it with %1$s on %2$s."] or L["I’d received it from %1$s on %2$s."],
                                who, ns.UI.Format.DayMonth(trade.time, rec.t))
                        else
                            received = Fmt(paid and L["I’d traded for it with %s."] or L["I’d received it from %s."], who)
                        end
                        line = worn .. " " .. received
                        claims[2] = Text.Narrative.Claim("item.received", "recorded-receipt-of-exact-copy", trade.time, received, {
                            { record = rec, fields = { "t", "itemGUID", "link", "from", "guid", "tradeId", "tradeTypeOnly" } },
                            { record = trade, fields = { "$counterpart", "time", "context.tradeId", "context.received.*.link",
                                "context.received.*.count", "context.received.*.itemGUID", "context.given.*.link", "context.moneyGiven" } },
                        }, { item = rec.itemGUID, person = trader })
                        -- Keep the receipt and wear as independent facts even when
                        -- provenance identifies the item in one sentence. A note
                        -- between the actions keeps the older separate account.
                        if #ns.JournalMemories.EncounterNotes(owner, trade.time, rec.t + 1) == 0 then
                            local recorded, unit = claims[2], {}
                            local detail = Fmt(paid and L["I traded for %1$s with %2$s on %3$s."]
                                or L["I received %1$s from %2$s on %3$s."],
                                name, who, ns.UI.Format.DayMonth(trade.time, rec.t))
                            sources, sourceRecords = { detail }, { trade }
                            sourceClaims = { { Text.Narrative.Claim(recorded.predicate, recorded.form,
                                recorded.at, detail, recorded.sources, recorded.arguments) } }
                            line = Fmt(paid and L["I equipped %1$s from my trade with %2$s."]
                                or L["I equipped %1$s, which I’d received from %2$s."], name, who)
                            claims[1] = Worn(line, "recorded-wear-with-trade-origin")
                            claims[1].arguments.trade = tradeRef
                            claims[1].unit = unit
                            claims[2] = Text.Narrative.Claim(recorded.predicate, recorded.form,
                                recorded.at, line, recorded.sources, recorded.arguments, unit)
                        end
                    end
                elseif rec.soloOrigin and Upgrades.Story.OutingOrigin(rec) then
                    local origin = ReceivedStory(name, Upgrades.Provenance(j, rec))
                    local gained = (Upgrades.Gain(rec) or 0) > 0
                    automatic = not not origin or gained or (rec.quality or 0) >= 3
                    priority = automatic and 75 or 30
                    if origin then
                        local worn = L["I wore the piece."]
                        line, claims = origin .. " " .. worn, { Worn(worn) }
                    elseif gained then
                        line = Upgrades.Sentence(rec)
                    end
                    if not line then
                        local worn = Fmt(L["I put on %s."], name)
                        local bags = Fmt(L["It was in my bags on %s."], ns.UI.Format.DayMonth(rec.found, rec.t))
                        line, claims = worn .. " " .. bags, { Worn(worn), Text.Narrative.Claim(
                            "item.observed-in-bags", "recorded-copy-in-bags", rec.found, bags, {
                                { record = rec, fields = { "t", "found", "itemGUID", "link" } },
                            }, { item = rec.itemGUID }) }
                    end
                elseif rec.kind ~= "enchant" and rec.itemGUID then
                    local was = WasName(rec)
                    if was and was ~= name and rec.was.story and rec.was.story ~= rec.itemGUID then
                        line = Fmt(L["I replaced my %1$s with %2$s."], Text.Written(was), Text.Written(name))
                        priority = 55
                        local wear, unit = Worn(line), {}
                        wear.unit = unit
                        claims = { wear, Text.Narrative.Claim("item.replaced", "recorded-replacement-of-tracked-copy",
                            rec.t, line, { { record = rec, fields = { "t", "link", "itemGUID", "was.link", "was.story" } } },
                            { item = rec.itemGUID, previous = rec.was.story }, unit) }
                    elseif e.repairSupport and e.repairSupport[ns.History.Ref(rec)] then
                        line = Fmt(L["I put on %s."], name)
                        priority, claims = 55, { Worn(line) }
                    end
                end
                if line then
                    add(Text.Story({ text = line, at = rec.t, item = rec, person = person,
                        itemAction = Upgrades.Story.Action, automatic = automatic,
                        records = { rec, receipt }, claims = claims, title = name,
                        sources = sources, sourceClaims = sourceClaims, sourceRecords = sourceRecords,
                        separateFromArrival = sources ~= nil,
                        thread = rec.itemGUID and ("item:" .. rec.itemGUID), priority = priority }))
                end
            end
        end
    end
end

Text.RegisterLines("upgrade", { at = 45, lines = Upgrades.Lines, outing = false, episodes = WearEpisodes })

-- "A first found wins" (the user, 15 Nov): an upgrade whose item is a
-- first found on the same plate is left to the first's words, as its card
-- is left to the first's card (Card.lua). Read off the caption's own list
-- of the plate's finds (c.lists.find, each a moment with its record's
-- link), by the item's key: one way, as the words are written.
local function Told(rec, c)
    for _, f in ipairs(c.lists.find or {}) do
        local link = type(f) == "table" and (f.find or f).link
        if link and Upgrades.Key(link) == rec.key then return true end
    end
    return false
end

-- The moments of `list` no first found tells.
local function Own(list, c)
    local own = {}
    for _, m in ipairs(list) do
        if not Told(m.upgrade or m, c) then own[#own + 1] = m end
    end
    return own
end

-- The leading upgrade (Upgrades.Caption): `said.upgrade` is the records
-- whose card is beside the plate (Card.lua's margin note), so the words
-- say the slot alone there and name the item where the card had no room.
-- It leads straight after a first found (20), and is second in the tail
-- (15, after a first's 10): ", a first bag, new bracers, and two deaths".
Text.RegisterCaption("upgrade", {
    moment = "upgrade",
    lead = { at = 25, say = function(list, c)
        local own = Own(list, c)
        if #own == 0 then return nil end
        local words = {}
        for _, m in ipairs(own) do words[#words + 1] = (Upgrades.Caption(m, c)) end
        return Capital(Text.List(words))
    end },
    tail = { at = 15, say = function(list, c)
        local words = {}
        for _, m in ipairs(Own(list, c)) do words[#words + 1] = (Upgrades.Caption(m, c)) end
        return #words > 0 and words or nil
    end },
})

-- The other pieces, counted (Upgrades.CaptionPieces), and only where
-- their small note found no room (`said.piece`, Card.lua's): filler, in
-- the tail alone, after a duel's words (85) and before a campfire's (90),
-- the margin's order. Where saying it would run the words past their foot
-- the page leaves it out (plate.pieceTold false).
Text.RegisterCaption("piece", {
    moment = "piece",
    tail = { at = 87, say = function(list, c)
        if not c.said.piece then return nil end
        local own = Own(list, c)
        return #own > 0 and Upgrades.CaptionPieces(#own) or nil
    end },
})
