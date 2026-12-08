-- Hunts' words (JRN-26 bad luck, EXT-3 good luck): a hunt in a few words,
-- its mark's tooltip (Mark.lua), the cards' words and tooltips
-- (HuntCard.lua, LuckyCard.lua, and S on a light plate's print), the
-- level's prose (Text.RegisterLines, UI/Journey/Text/Prose.lua) and the
-- plates' caption words (Text.RegisterCaption), for bad luck (`luck`) and
-- good (`fortune`). The shared words are the core's (UI/Journey/Text/Grammar.lua's
-- exports): a figure held to its noun (Text.Count), a creature's name for
-- more than one (Text.Plural), an item's (Text.ItemWord, Text.Items), counts
-- in words (Text.NUMBER, Text.WORDS) and a tooltip's last line
-- (Text.Foot). Copy changes go through the copywriter skill, as every
-- player-read word does.

local addonName, ns = ...

local Hunts = ns.Hunts
local Text = ns.UI.JourneyText
local Capital, Count, Counts, ItemWord, Items, NUMBER, Plural, WORDS =
    Text.Capital, Text.Count, Text.Counts, Text.ItemWord, Text.Items, Text.NUMBER, Text.Plural, Text.WORDS
local L, Fmt = ns.L, ns.Fmt

-- Kills of a creature with no name, counted: "31 kills".
local KILLS = L["%d kill|%d kills##plural"]

function Hunts.CreatureMemory(journey, hunt)
    -- Require a single readable dropper. A kill tally can show why a long
    -- hunt was memorable, even if an unreadable or pet kill was missed.
    if hunt.partial ~= false or hunt.byKind or not hunt.dropNPCID or hunt.dropNPCID ~= hunt.npcID
        or not (hunt.title and hunt.title ~= "" and hunt.item and hunt.item ~= "")
        or not (type(hunt.kills) == "number" and hunt.kills > 0 and type(hunt.need) == "number" and hunt.need > 0) then
        return
    end
    if not Hunts.BadLuck(journey, hunt) then return end
    local item = ItemWord(hunt.need, Text.Written(hunt.item))
    local quest, kills = Text.Written(hunt.title), Counts(hunt.kills, KILLS)
    return Fmt(L["After at least %3$s, I finally had the %1$s for “%2$s”."], item, quest, kills)
end

-- Whether a hunt's kills were of more kinds than one (EXT-2).
local function Kinds(hunt)
    local n = 0
    for _ in pairs(hunt.byKind or {}) do n = n + 1 end
    return n
end
Hunts.Kinds = Kinds

-- A named item uses the objective's words. Otherwise, say what was
-- collected as drops.
local function DropCount(hunt)
    return hunt.item and Items(hunt.need or 0, hunt.item)
        or Counts(hunt.need or 0, L["one drop|%d drops##plural"])
end

-- A hunt in a few words: "31 Plainstriders for 7 Plainstrider Meat"; "31
-- kills" when the creature has no name or the total includes several kinds.
--
-- Parts: the kills and the items apart ("31 Plainstriders", "7
-- Plainstrider Meat"), for the sentences that say them in their own words.
local function Parts(hunt)
    local kills = hunt.kills or 0
    local items = DropCount(hunt)
    if not (hunt.name and hunt.name ~= "") or Kinds(hunt) > 1 then return Counts(kills, KILLS), items end
    local what = kills == 1 and hunt.name or Plural(hunt.name)
    return Count(kills, what), items
end

function Hunts.Words(hunt)
    return Fmt(L["%1$s for %2$s"], Parts(hunt))
end

-- How far a hunt was from what the drop rates said (EXT-2, EXT-3): "14
-- more kills than expected", "54 fewer kills than expected"; "" where nothing was
-- expected, or it came out even.
function Hunts.ExpectedWords(hunt)
    if not hunt.expected then return "" end
    local off = math.floor((hunt.kills or 0) - hunt.expected + 0.5)
    if off == 0 then return "" end
    return Counts(math.abs(off), off > 0 and L["%d more kills than expected|%d more kills than expected##plural"]
        or L["%d fewer kills than expected|%d fewer kills than expected##plural"])
end

-- The hunt with it: "31 Plainstriders for 7 Plainstrider Meat, 14 more
-- than expected".
function Hunts.Line(hunt)
    local expected = Hunts.ExpectedWords(hunt)
    if expected == "" then return Hunts.Words(hunt) end
    return Fmt(L["%1$s, %2$s"], Hunts.Words(hunt), expected)
end

-- A hunt's kinds, most killed first: { id, n, name }; empty with one kind.
local function SortedKinds(hunt)
    local kinds = {}
    if Kinds(hunt) <= 1 then return kinds end
    for npcID, k in pairs(hunt.byKind) do kinds[#kinds + 1] = { id = npcID, n = k.n or 0, name = k.name } end
    table.sort(kinds, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.id < b.id
    end)
    return kinds
end

-- `n` of a creature: "17 Sunscale Scytheclaws", "a kill" kept as "1 kill".
local function Killed(n, name)
    if not (name and name ~= "") then return Counts(n, KILLS) end
    return Count(n, n == 1 and name or Plural(name))
end

-- A tooltip's last line for everything under one mark, as the core says
-- it for every mark (Text.Foot, UI/Journey/Text/Tips.lua): when, from the
-- first to the last ("Today at 12:47", "Today from 12:47 to 13:20"), then
-- the level or levels ("Level 20", "Levels 19 to 20"). `list` is records
-- with `t` and `level`.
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

-- A quest's title as the diary quotes it: “Break Sharptusk!”.
local function Quoted(title)
    return Fmt(L["\226\128\156%s\226\128\157"], title)
end

-- The kills of `hunts` by kind, summed across them, most killed first: {
-- key, n, name } (name nil for kills of no named creature).
local function KindsOf(hunts)
    local by, list = {}, {}
    local function Add(key, n, name)
        local k = by[key]
        if not k then
            k = { key = tostring(key), n = 0, name = name }
            by[key] = k
            list[#list + 1] = k
        end
        k.n = k.n + (n or 0)
    end
    for _, hunt in ipairs(hunts) do
        if Kinds(hunt) > 0 then
            for npcID, k in pairs(hunt.byKind) do Add(k.name or npcID, k.n, k.name) end
        else
            local named = hunt.name and hunt.name ~= "" and hunt.name or nil
            Add(named or "", hunt.kills, named)
        end
    end
    table.sort(list, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.key < b.key
    end)
    return list
end

-- What was killed, each count with its creature and "Killed" said once
-- (12 Oct, the user: no number stands bare): "Killed 31 Plainstriders",
-- "Killed 20 Plainstriders and 11 Adult Plainstriders"; past HUNT_KINDS
-- kinds the rest together, "Killed 17 Scytheclaws, 9 Lashtails and 6
-- others"; kills of no named creature are "others" beside named ones, and
-- alone "31 kills". One kill: "Dropped by the first Hezrul Bloodmark".
local TIP_KINDS = 3

local function KilledLine(hunts, limit)
    limit = limit or TIP_KINDS
    local kinds = KindsOf(hunts)
    -- One kill, the first of them: no figure ("Killed 1 Hezrul Bloodmark"
    -- reads as a tally of one), as the prose says it (Hunts.Fortune).
    if #kinds == 1 and kinds[1].n == 1 and kinds[1].name then
        return Fmt(L["Dropped by the first %s"], kinds[1].name)
    end
    local named, rest = {}, 0
    for _, k in ipairs(kinds) do
        if k.name and #named < limit then named[#named + 1] = k else rest = rest + k.n end
    end
    if #named == 0 then return rest > 0 and Counts(rest, KILLS) or nil end
    -- Past the kinds named, the last one named joins the others.
    if rest > 0 and #named == limit and #kinds > limit then
        rest = rest + table.remove(named).n
    end
    local parts = {}
    for _, k in ipairs(named) do parts[#parts + 1] = Killed(k.n, k.name) end
    if rest > 0 then parts[#parts + 1] = Counts(rest, L["%d other|%d others##plural"]) end
    return Fmt(L["Killed %s"], Text.List(parts))
end

-- How far off the drop rates the kills came, all of them together: "14
-- more kills than expected", "54 fewer kills than expected"; nil unless
-- every hunt had its rates (a sum over some would not be the whole), or
-- where it came out even. `all`: of several hunts, "14 more kills than
-- expected in all".
local OFF = {
    more = L["%d more kills than expected|%d more kills than expected##plural"],
    fewer = L["%d fewer kills than expected|%d fewer kills than expected##plural"],
    moreAll = L["%d more kills than expected in all|%d more kills than expected in all##plural"],
    fewerAll = L["%d fewer kills than expected in all|%d fewer kills than expected in all##plural"],
}

local function OffLine(hunts, all)
    local off = 0
    for _, hunt in ipairs(hunts) do
        if not hunt.expected then return nil end
        off = off + (hunt.kills or 0) - hunt.expected
    end
    off = math.floor(off + 0.5)
    if off == 0 then return nil end
    return Counts(math.abs(off), OFF[(off > 0 and "more" or "fewer") .. (all and "All" or "")])
end

-- What a hunt was for, as a heading: "7 Plainstrider Meat", "Hezrul's
-- Head".
local function Wanted(hunt)
    local need, item = hunt.need or 0, hunt.item
    if not item then return need > 1 and Counts(need, L["%d drop|%d drops##plural"]) or L["a drop"] end
    return need > 1 and Count(need, ItemWord(need, item)) or item
end

-- A single hunt's tooltip: one account of the kills, with their luck, the
-- quest, and when. The item's own tooltip already supplies the item name.
function Hunts.CardTip(hunt, now, usual, itemShown)
    local hunts = { hunt }
    local lines = { KilledLine(hunts) }
    local luck = OffLine(hunts)
    local need = hunt.need or 0
    if itemShown and need > 1 then
        local drops = Counts(need, L["%d drop|%d drops##plural"])
        lines[#lines + 1] = luck and Fmt(L["%1$s, %2$s"], drops, luck) or drops
    else
        lines[#lines + 1] = luck
    end
    if hunt.title and hunt.title ~= "" then lines[#lines + 1] = Fmt(L["For %s"], Quoted(hunt.title)) end
    if not hunt.expected and usual then
        lines[#lines + 1] = Fmt(L["Usually %d each"], math.max(1, math.floor(usual + 0.5)))
    end
    lines[#lines + 1] = Foot(hunts, now)
    if itemShown then return nil, lines end
    return Capital(Wanted(hunt)), lines
end

function Hunts.Tip(hunt, now)
    return Hunts.CardTip(hunt, now)
end

-- The tooltip of a tally or a star (Mark.lua's `tips`): every hunt on the
-- mark told once together (9 Nov 2026, as a fight's stain tells its stops;
-- before, each hunt's Hunts.Tip was stacked under the last, its time
-- again each time). One hunt: what it was for, what was killed, how far
-- off the rates, the quest, when and at what level. Several: how many
-- ("Two slow hunts", `lucky`: "Two lucky hunts"), the kills summed by
-- kind, the items, how far off the rates in all, and from when to when.
-- Four lines at most.
function Hunts.Tips(hunts, now, lucky)
    if #hunts == 1 then
        return Hunts.Tip(hunts[1], now)
    end
    local lines = {}
    local function Add(line) if line then lines[#lines + 1] = line end end
    Add(KilledLine(hunts))
    local items, seen = {}, {}
    for _, hunt in ipairs(hunts) do
        local item = hunt.item or ""
        local at = seen[item]
        if at then
            items[at].need = items[at].need + (hunt.need or 0)
        else
            items[#items + 1] = { item = hunt.item, need = hunt.need or 0 }
            seen[item] = #items
        end
    end
    local wanted = {}
    for i, it in ipairs(items) do wanted[i] = Wanted(it) end
    Add(Fmt(L["For %s"], Text.List(wanted)))
    Add(OffLine(hunts, true))
    Add(Foot(hunts, now))
    local n = NUMBER[#hunts] or WORDS[#hunts] or tostring(#hunts)
    return Capital(ns.Plural(#hunts, lucky and L["%s lucky hunt|%s lucky hunts##plural"]
        or L["%s slow hunt|%s slow hunts##plural"], n)), lines
end

-- The hunt card (HuntCard.lua, JRN-26): bad luck written out in the
-- margin, its tally at length. Words for the card, the ledger's: figures,
-- "killed" said with each count so no number stands bare (12 Oct, the
-- user: "what does 36 mean?").
--
-- Its heading, in the hand: the item, as many as the quest wanted ("Intact
-- Raptor Horns", "Plainstrider Meat"; "Hezrul's Head" for one).
function Hunts.Item(hunt)
    return ItemWord(hunt.need or 0, hunt.item or "?")
end

-- The figure at the tally's end, in the hand: "26", then "killed".
Hunts.KILLED = L["killed"]

-- Under the stop rule, where the drop rates said it would end:
-- "expected 12" (to the whole kill, as Hunts.ExpectedWords rounds it). Good
-- luck's card always strikes something through, and a card the player wrote
-- may give no figure: it says only what they said, "expected more", and makes
-- no number up.
function Hunts.ExpectedLabel(hunt)
    if not hunt.expected then return L["expected more"] end
    return Fmt(L["expected %d"], math.floor((hunt.expected or 0) + 0.5))
end

-- The rows of a hunt without drop rates: its kills an item, "each", and
-- the character's usual, "usually"; past HuntCard's ROWS.most a figure
-- says it instead of strokes.
Hunts.EACH, Hunts.USUALLY = L["each"], L["usually"]

-- The lines under the tally, by kind, most killed first: with the drop
-- rates, "killed 17 Sunscale Scytheclaws", "killed 9 Sunscale Lashtails"
-- (one kind: its name alone, "Sunscale Scytheclaws", as the figure counts
-- them already); without, "killed 37 Defias Rogue Wizards for 6". Past
-- HUNT_KINDS kinds, the rest together, "killed 4 others". A short mixed
-- hunt shows the combined count or describes the tally as several types.
local HUNT_KINDS = 3

function Hunts.KillLines(hunt, short)
    local kills, need = hunt.kills or 0, hunt.need or 0
    local named = hunt.name and hunt.name ~= ""
    local kinds = SortedKinds(hunt)
    local rates = hunt.expected ~= nil
    -- "killed 17 Sunscale Scytheclaws"; the last line without the rates
    -- with "for 6" after it, held together (a no-break space), as a count is.
    local function Line(what, last)
        if last and not rates then return Fmt(L["killed %1$s for\194\160%2$d"], what, need) end
        return Fmt(L["killed %s"], what)
    end
    if #kinds > 1 and not short then
        local whats = {}
        local shown = #kinds <= HUNT_KINDS and #kinds or HUNT_KINDS - 1
        for i = 1, shown do whats[i] = Killed(kinds[i].n, kinds[i].name) end
        if shown < #kinds then
            local rest = 0
            for i = shown + 1, #kinds do rest = rest + kinds[i].n end
            whats[#whats + 1] = Counts(rest, L["%d other|%d others##plural"])
        end
        local lines = {}
        for i, what in ipairs(whats) do lines[i] = Line(what, i == #whats) end
        return lines
    end
    if #kinds > 1 then
        if rates then return { L["Several creature types"] } end
        return { Fmt(L["%1$s for %2$s"], Counts(kills, KILLS), Counts(need, L["%d drop|%d drops##plural"])) }
    end
    if rates then
        if not named then return {} end
        return { Plural(hunt.name) }
    end
    local what = Killed(kills, named and hunt.name or nil)
    if not named then what = tostring(kills) end
    return { Line(what, true) }
end

-- Prose recalls the objective. Rate estimates stay on the hunt's detail.
local function HuntGoal(hunt)
    return type(hunt.title) == "string" and hunt.title:find("%S") and hunt.title or nil
end

local function HuntLine(hunt, lucky)
    local kills, items = Parts(hunt)
    local title = HuntGoal(hunt)
    if title then
        return Fmt(lucky and L["It took only %1$s to collect %2$s for %3$s."]
            or L["It took %1$s to collect %2$s for %3$s."], kills, items, Quoted(title))
    end
    if lucky and hunt.kills == 1 and hunt.need == 1 and hunt.name and hunt.name ~= "" and Kinds(hunt) <= 1 then
        return Fmt(L["The first %1$s gave up its %2$s."], hunt.name, hunt.item or L["drop"])
    end
    return Fmt(lucky and L["It took only %1$s to get %2$s."] or L["It took %1$s to get %2$s."], kills, items)
end

function Hunts.Fortune(hunt)
    return HuntLine(hunt, true)
end

-- The lucky card (LuckyCard.lua, JRN-27): good luck in the margin, the
-- drop tables' "expected 58" printed and struck out, and taped over it
-- a smaller slip in the diary's hand saying what happened instead. The
-- printed words are Hunts.ExpectedLabel's, as the bad-luck card's.
--
-- How soon it dropped, in the hand: "after just four", "after four";
-- off one kill, "on the first"; past ten a figure with its noun, so no
-- figure stands bare (12 Oct, the user: "what does 36 mean?"), "after
-- just 14 kills". `just` carries the surprise where there is room for it.
-- Returns the words and the count's own words (for the underline at S).
local function SoonWords(hunt, just)
    local kills = hunt.kills or 0
    if kills <= 1 then return L["on the first"], L["first##on the first"] end
    local count = kills <= 10 and WORDS[kills] or Counts(kills, KILLS)
    return Fmt(just and L["after just %s"] or L["after %s"], count), count
end

-- The tag's lines for one of the card's forms (LuckyCard's FORMS): a list
-- of { text, under }, `under` the words the hand underlined in it.
--   XL      "dropped" / "after just four" (two lines, beside the struck words)
--   L       "dropped after just four"
--   M1      "dropped after four"
--   M2      "dropped" / "after four"
--   S       on a light plate's print: "after four", the count underlined
--   S-      the count alone, "four"; off one kill "the first"
-- One kill is "on the first" in every size but S-.
Hunts.LUCKY_DROPPED = L["dropped"]
local LUCKY_LINES = { XL = 2, L = 1, M1 = 1, M2 = 2, M2s = 2 }
local LUCKY_JUST = { XL = true, L = true }

function Hunts.LuckyTag(hunt, form)
    local soon, count = SoonWords(hunt, LUCKY_JUST[form])
    if form == "S" then return { { text = soon, under = count } } end
    if form == "S-" then
        if (hunt.kills or 0) <= 1 then return { { text = L["the first"], under = L["first##the first"] } } end
        return { { text = count, under = count } }
    end
    local D = Hunts.LUCKY_DROPPED
    if LUCKY_LINES[form] == 2 then return { { text = D, under = D }, { text = soon } } end
    return { { text = Fmt(L["%1$s %2$s##dropped when"], D, soon), under = D } }
end

-- Who dropped it, under the struck words at XL: "Kolkar Marauders", one
-- kill "Hezrul Bloodmark" (never "Hezrul Bloodmarks", as Hunts.KillLines
-- would say it), several kinds "Sunscale Scytheclaws and others". Nil
-- where the creature has no name.
function Hunts.LuckyKind(hunt)
    if not (hunt.name and hunt.name ~= "") then return nil end
    local name = (hunt.kills or 0) == 1 and hunt.name or Plural(hunt.name)
    return Kinds(hunt) > 1 and Fmt(L["%s and others"], name) or name
end

-- The caption's words while the luck is told on its print (the card's S,
-- which has no heading): the item and who dropped it, the numbers left to
-- the print. "7 Kolkar Booty Keys from Kolkar Marauders"; one item,
-- "Hezrul's Head from Hezrul Bloodmark"; nameless, the item alone.
function Hunts.LuckyCaption(hunt)
    local need, item = hunt.need or 0, hunt.item or L["a drop"]
    local what = need > 1 and Count(need, ItemWord(need, item)) or item
    local kind = Hunts.LuckyKind(hunt)
    return kind and Fmt(L["%1$s from %2$s"], what, kind) or what
end

local function JournalHunt(hunt, lucky)
    local kills, items = Parts(hunt)
    local title = HuntGoal(hunt)
    local mixed = Kinds(hunt) > 1
    if mixed and hunt.need == 1 and hunt.item and hunt.item ~= "" then
        local item = Text.Written(hunt.item)
        return title and Fmt(L["I found %1$s for %2$s."], item, Quoted(title)) or Fmt(L["I found %s."], item)
    end
    if not title and lucky and hunt.kills == 1 and hunt.need == 1
        and hunt.name and hunt.name ~= "" and not mixed then
        local item = hunt.item and hunt.item ~= "" and Text.Written(hunt.item) or L["a drop"]
        return Fmt(L["I collected %1$s. By then, one %2$s had fallen."], item, Text.Written(hunt.name))
    end
    local result = title and Fmt(L["I collected %1$s for %2$s."], items, Quoted(title))
        or Fmt(L["I collected %s."], items)
    if mixed then return result end
    local effort
    if hunt.name and hunt.name ~= "" and (hunt.kills or 0) > 0 then
        effort = Fmt(lucky and L["Only %s had fallen by then."] or L["By then, %s had fallen."], kills)
    else
        effort = Fmt(lucky and L["It took only %s."] or L["It took %s."], kills)
    end
    return result .. " " .. effort
end

-- Keep both outcomes in time order, with a short count when a long
-- outing contains more hunts than fit in the recap.
local COMBAT = { most = 2 }

function Hunts.Lines(e)
    local parts, outcomes, other = {}, {}, { slow = 0, lucky = 0 }
    for _, group in ipairs({ { e.hunts, "slow" }, { e.fortunes, "lucky" } }) do
        local candidates = {}
        for i, hunt in ipairs(group[1] or {}) do
            candidates[i] = { hunt = hunt, at = hunt.t or 0, order = i, goal = HuntGoal(hunt) ~= nil }
        end
        table.sort(candidates, function(a, b)
            if a.goal ~= b.goal then return a.goal end
            return Text.Narrative.Earlier(a, b)
        end)
        other[group[2]] = math.max(0, #candidates - COMBAT.most)
        for i = 1, math.min(#candidates, COMBAT.most) do
            local chosen = candidates[i]
            chosen.kind, chosen.order = group[2], #outcomes + 1
            outcomes[#outcomes + 1] = chosen
        end
    end
    table.sort(outcomes, Text.Narrative.Earlier)
    for _, outcome in ipairs(outcomes) do parts[#parts + 1] = JournalHunt(outcome.hunt, outcome.kind == "lucky") end
    if other.slow > 0 then
        parts[#parts + 1] = Fmt(L["And %s.##more"], ns.Plural(other.slow,
            L["one more slow hunt|%s more slow hunts##plural"], NUMBER[other.slow] or tostring(other.slow)))
    end
    if other.lucky > 0 then
        parts[#parts + 1] = Fmt(L["And %s.##more"], ns.Plural(other.lucky,
            L["one more lucky hunt|%s more lucky hunts##plural"], NUMBER[other.lucky] or tostring(other.lucky)))
    end
    if #parts > 0 then return table.concat(parts, " ") end
end

-- A complete named quarry gives the hunt a subject. Neither the tally
-- nor the predominant creature identifies the corpse the item came from.
local function HuntQuarry(hunt)
    if hunt.partial ~= false or not hunt.displayVerified or hunt.need ~= 1
        or not HuntGoal(hunt) or not hunt.item or hunt.item == "" then return end
    local names, seen = {}, {}
    for _, kind in ipairs(SortedKinds(hunt)) do
        if kind.n > 0 and kind.name and kind.name ~= "" and not seen[kind.name] then
            names[#names + 1], seen[kind.name] = Text.Written(Plural(kind.name)), true
            if #names == HUNT_KINDS then break end
        end
    end
    if #names < 2 then return end
    local words = Fmt(L["I hunted %s."], ns.UI.Format.List(names))
    return words, Text.Narrative.Claim("hunt.quarry", "recorded-quest-hunt", hunt.t, words, {
        { record = hunt, fields = { "t", "questID", "byKind", "partial", "displayVerified" } },
    }, { quest = hunt.questID })
end

local function HuntBeat(hunt, lucky, journey, owner)
    local text = JournalHunt(hunt, lucky)
    local sources
    if hunt.kills and Kinds(hunt) > 1 then
        sources = { KilledLine({ hunt }, math.huge),
            Fmt(L["Recorded %s of creatures that could drop it."], Counts(hunt.kills, KILLS)) }
    end
    local beat = { text = text, title = hunt.item and Text.Written(hunt.item), sources = sources,
        thread = hunt.questID and ("quest:" .. hunt.questID), priority = (sources or HuntGoal(hunt)) and 50 or nil }
    local quarry, quarryClaim = HuntQuarry(hunt)
    if quarry then
        local item = beat.title
        if ns.Locale.Is("enUS") and item:match("%a$") and ItemWord(2, item) ~= item then
            item = Text.IndefiniteItem(item)
        end
        local found = Fmt(L["I found %1$s for %2$s."], item, Quoted(hunt.title))
        beat.text, beat.huntScene = quarry .. " " .. found, true
        local completion = ns.Quests.HuntCompletion(journey, hunt)
        if completion and ns.Quests.ObservedQuestStep(owner, completion) then beat.huntCompletion = completion end
        beat.claims = { quarryClaim, Text.Narrative.Claim("hunt.item-found", "recorded-quest-hunt", hunt.t, found, {
            { record = hunt, fields = { "t", "questID", "title", "item", "itemID", "need", "partial" } },
        }, { quest = hunt.questID, item = hunt.itemID }) }
    end
    if journey and hunt.questID and hunt.title and hunt.title ~= "" and beat.title and beat.title ~= ""
        and type(hunt.need) == "number" and hunt.need > 0 then
        local completion, observation = ns.Quests.ItemCompletion(journey, hunt)
        if completion then
            local words = Text.LastQuestItem(beat.title, hunt.need)
                and Fmt(L["I found the last %s I needed."], beat.title)
                or Fmt(L["I found %1$s, the last thing I needed for %2$s."], beat.title, Quoted(hunt.title))
            beat.itemCompletion = { record = completion, text = words, claims = {
                Text.Narrative.Claim("quest.objectives-met", "recorded-final-item", completion.t, words, {
                    { record = hunt, fields = { "t", "questID", "item", "itemID", "need" } },
                    { record = observation, fields = { "t", "questID", "cycle", "changes" } },
                    { record = completion, fields = { "t", "questID", "cycle", "state", "title" } },
                }, { quest = completion.questID, cycle = completion.cycle, item = hunt.item }),
            } }
            if quarry then
                beat.itemCompletion.text = quarry .. " " .. words
                table.insert(beat.itemCompletion.claims, 1, quarryClaim)
            end
        end
    end
    return beat
end

local SlowHunts = Text.RecordEpisodes("hunts", 40, function(hunt, entry, journey)
    return HuntBeat(hunt, false, journey, entry.me or ns.ownGUID)
end)
local LuckyHunts = Text.RecordEpisodes("fortunes", 40, function(hunt, entry, journey)
    return HuntBeat(hunt, true, journey, entry.me or ns.ownGUID)
end)
Text.RegisterLines("hunts", { at = 75, run = "combat", lines = Hunts.Lines, episodes = function(e, j, add)
    SlowHunts(e, j, add)
    LuckyHunts(e, j, add)
end })

-- An incomplete hunt still has an outcome. Say how many drops the reader
-- collected, and qualify the kills without an estimate from the drop rates.
local function PartialLine(hunt)
    local kills = hunt.kills or 0
    if kills > 0 then
        return Fmt(L["I collected %1$s, with at least %2$s along the way."], DropCount(hunt), Counts(kills, KILLS))
    end
    return Fmt(L["I collected %s."], DropCount(hunt))
end

Text.RegisterLines("partial-hunt", {
    at = 76,
    outing = false,
    lines = function(e)
        local parts = {}
        for _, hunt in ipairs(e.partialHunts or {}) do parts[#parts + 1] = PartialLine(hunt) end
        return #parts > 0 and table.concat(parts, " ") or nil
    end,
    episodes = Text.RecordEpisodes("partialHunts", 49, function(hunt)
        return { text = PartialLine(hunt), title = hunt.item and Text.Written(hunt.item), automatic = false,
            thread = hunt.questID and ("quest:" .. hunt.questID) }
    end),
})

--------------------------------------------------------------------------
-- On a plate (Text.RegisterCaption)
--------------------------------------------------------------------------

-- Bad luck with a quest's drops (JRN-26): after the close calls, or
-- leading where nothing above does: "31 Plainstriders for 7 Plainstrider
-- Meat, 14 more than expected", "two slow hunts". `said.luck` is the hunt
-- whose card (HuntCard.lua) is beside the plate: its words are on the
-- card, so they leave the caption, and any other slow hunt is said as
-- before. `said.lucks` is the same for the cards the player changed or wrote,
-- a set, as there may be several.
do
    local function Hunted(hunts)
        return #hunts == 1 and Hunts.Line(hunts[1])
            or ns.Plural(#hunts, L["%s slow hunt|%s slow hunts##plural"], NUMBER[#hunts] or tostring(#hunts))
    end
    Text.RegisterCaption("luck", {
        moment = "luck",
        take = function(m, said)
            if m.hunt and m.hunt ~= said.luck and not (said.lucks and said.lucks[m.hunt]) then return m.hunt end
            return nil
        end,
        lead = { at = 70, say = function(hunts) return Capital(Hunted(hunts)) end },
        tail = { at = 60, say = Hunted },
    })
end

-- Good luck with a quest's drops (EXT-3), a list after the slow hunts: "4
-- Plainstriders for 7 Plainstrider Meat, 54 fewer than expected", "two
-- lucky hunts". `said.fortune` is { hunt, print }, the good luck told
-- beside the plate (LuckyCard.lua). On a margin card its words leave
-- the caption, and any other lucky hunt is counted, not told ("another
-- lucky hunt", "two more lucky hunts"): told whole, the second would make
-- the words longer because a card showed. On a light plate's print
-- (`print`: the card's S, no heading) the words name the item and who
-- dropped it, the print how it went (Hunts.LuckyCaption). Leading, it says
-- the first of these, and the rest in its place in the tail. `said.fortunes`,
-- a set, is the cards the player changed or wrote that are in the margin: they
-- say their own words, so these are not counted among the rest either.
do
    local function Lucky(fortunes, c)
        local lucky = c.said.fortune
        local told = lucky and lucky.hunt
        if not told then
            return { #fortunes == 1 and Hunts.Line(fortunes[1])
                or ns.Plural(#fortunes, L["%s lucky hunt|%s lucky hunts##plural"], NUMBER[#fortunes] or tostring(#fortunes)) }
        end
        local words, more = {}, 0
        for _, hunt in ipairs(fortunes) do
            if hunt ~= told then more = more + 1 end
        end
        if lucky.print then words[1] = Hunts.LuckyCaption(told) end
        if more > 0 then
            words[#words + 1] = ns.Plural(more, L["another lucky hunt|%s more lucky hunts##plural"],
                NUMBER[more] or tostring(more))
        end
        return words
    end
    Text.RegisterCaption("fortune", {
        moment = "fortune",
        take = function(m, said)
            if said.fortunes and said.fortunes[m.hunt] then return nil end
            return m.hunt
        end,
        lead = { at = 80, say = function(fortunes, c)
            local words = Lucky(fortunes, c)
            if #words == 0 then return nil end
            local rest = {}
            for k = 2, #words do rest[#rest + 1] = words[k] end
            return Capital(words[1]), rest
        end },
        tail = { at = 70, say = Lucky },
    })
end
