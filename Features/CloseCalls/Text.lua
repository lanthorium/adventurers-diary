-- Close calls' words (JRN-25): a close call in the level's prose
-- (Text.RegisterLines, UI/Journey/Text/Prose.lua), the plates' caption words
-- (Text.RegisterCaption), the cross's tooltip (Mark.lua) and the card's:
-- its heading, its tag, its deed and its tooltip (Card.lua's SetFoe). A
-- creature's name in a sentence ("a Plainstrider", "Hogger") is the
-- core's Text.KillerName, the health left held together ("6% health")
-- its Text.Health. Copy changes go through the copywriter skill, as every
-- player-read word does.

local addonName, ns = ...

local CloseCalls = ns.CloseCalls
local Text = ns.UI.JourneyText
local Capital, Health, NUMBER, When = Text.Capital, Text.Health, Text.NUMBER, Text.When
local L, Fmt = ns.L, ns.Fmt

-- A close call's creature in a sentence: "a Plainstrider", "Hogger", "a
-- Plainstrider and two others" (it was one of `foes` targeted); nil when
-- no creature was.
local function CreatureName(call)
    local name = CloseCalls.CreatureFact(call, "name")
    return Text.KillerName({ name = name, rank = CloseCalls.CreatureFact(call, "rank"), bare = call.bare })
end

local function Foes(call)
    local name = CreatureName(call)
    if not name then return nil end
    local more = (CloseCalls.CreatureFact(call, "foes") or 1) - 1
    if more < 1 then return name end
    return Fmt(L["%1$s and %2$s"], name, ns.Plural(more, L["another|%s others##plural"], NUMBER[more] or tostring(more)))
end

function CloseCalls.Sentence(call)
    local foes = Foes(call)
    if CloseCalls.HealthPct(call) then
        return foes and Fmt(L["A close call with %1$s at %2$s."], foes, Health(call))
            or Fmt(L["A close call at %s."], Health(call))
    end
    return foes and Fmt(L["A close call with %s."], foes) or L["A close call."]
end

local function WithNote(words, call)
    return call.description and words .. " " .. Text.Written(call.description) or words
end

function CloseCalls.StoryNote(call)
    local edits = call.customOf and call.customOf.custom
    local foe = edits and edits.name and Foes(call)
    local words, pct = nil, CloseCalls.HealthPct(call)
    if foe then
        words = pct and Fmt(L["You marked the fight with %1$s as a close call at %2$s."], foe, Health(call))
            or Fmt(L["You marked the fight with %s as a close call."], foe)
    else
        words = pct and Fmt(L["You marked this fight as a close call at %s."], Health(call))
            or L["You marked this fight as a close call."]
    end
    return WithNote(words, call)
end

-- In the adventurer's own account, a note takes the lead. The measured
-- or chosen health and any named opponent still have a place in Details.
function CloseCalls.JournalStory(call)
    local note = call.description and Text.Written(call.description)
    local authored = (note and note ~= "") or call.confirmed or call.customOf or call.inserted
    local foe = CreatureName(call)
    local words
    if authored then
        words = note and note ~= "" and note or L["I marked this fight as a close call."]
    else
        words = foe and Fmt(L["I survived the fight against %s."], Text.Written(foe)) or L["I survived the fight."]
    end
    local foes = Foes(call)
    local sources, pct = {}, CloseCalls.HealthPct(call)
    if foes and (authored or foes ~= foe) then sources[#sources + 1] = Fmt(L["Against %s"], Text.Written(foes)) end
    if pct then sources[#sources + 1] = Fmt(L["Health noted at %s%%"], tostring(pct)) end
    return words, sources
end

-- A close call's creature's level and rank, as its card's tag says them
-- (Card.lua's SetFoe): "Lv 45 (Elite)", "Lv ?? (Boss)" (a skull, -1),
-- "Lv 12" for a common creature, the rank alone where no level was kept
-- ("Elite"); nil with neither. The fight's length is never told: it said
-- nothing (11 Oct).
local TAG = { elite = L["Elite"], rare = L["Rare"], rareelite = L["Rare Elite"], worldboss = L["Boss"] }

function CloseCalls.Tag(call)
    local level = call and CloseCalls.CreatureFact(call, "foeLevel")
    local lv = level == -1 and L["Lv ??"] or (type(level) == "number" and level > 0 and Fmt(L["Lv %d"], level)) or nil
    local rank = call and TAG[CloseCalls.CreatureFact(call, "rank")]
    if lv and rank then return Fmt(L["%1$s (%2$s)"], lv, rank) end
    return lv or rank
end

-- What a close call is called on the page: its card's heading in the
-- diary's hand (Card.lua's SetFoe), and its cross's tooltip's title, so
-- the card and the mark it points to read as one thing.
function CloseCalls.Heading()
    return L["A close call"]
end

-- A close call's cross on a plate, for its tooltip: every close call on
-- the spot together (Mark.lua's `tips`; 9 Nov 2026, as a fight's stain
-- tells its stops: two on one spot each said "A close call" and its own
-- time again). One: "A close call", its health and what with, the
-- creature's level and rank, then when and at what level (Deaths.Foot,
-- the ending the death-side marks share). Several: "Three close calls",
-- the lowest health of them, the creatures each once with how often
-- ("Against a Plainstrider twice and Hogger once"; FOES of them, then "and
-- others"), the creature's tag where they were all the one, then from
-- when to when. Four lines at most.
local FOES = 2

local function Against(calls)
    local by, names = {}, {}
    for _, call in ipairs(calls) do
        local name = CreatureName(call)
        if name then
            if not by[name] then
                by[name] = { name = name, n = 0, call = call }
                names[#names + 1] = by[name]
            end
            by[name].n = by[name].n + 1
        end
    end
    if #names == 0 then return nil end
    if #names == 1 then
        local one = names[1]
        if one.n == #calls then
            return (#calls == 2 and Fmt(L["Against %s both times"], one.name) or Fmt(L["Against %s each time"], one.name)), one.call
        end
        return Fmt(L["Against %1$s %2$s##times"], one.name, ns.UI.Format.Times(one.n)), one.call
    end
    local many = false
    for _, f in ipairs(names) do many = many or f.n > 1 end
    local parts = {}
    for i = 1, math.min(#names, FOES) do
        parts[i] = many and Fmt(L["%1$s %2$s##times"], names[i].name, ns.UI.Format.Times(names[i].n)) or names[i].name
    end
    if #names > FOES then
        local head = parts[1]
        for i = 2, #parts do head = Fmt(L["%1$s, %2$s##list"], head, parts[i]) end
        return Fmt(L["Against %s and others"], head)
    end
    return Fmt(L["Against %s"], Text.List(parts))
end

function CloseCalls.Tips(calls, now)
    local n = #calls
    if n == 1 then
        local call = calls[1]
        local foes = Foes(call)
        local lines = {}
        local pct = CloseCalls.HealthPct(call)
        if pct then lines[#lines + 1] = Fmt(L["Health noted at %s%%"], tostring(pct)) end
        if foes then lines[#lines + 1] = Fmt(L["Against %s"], foes) end
        if foes then lines[#lines + 1] = CloseCalls.Tag(call) end
        if call.description then lines[#lines + 1] = Text.Written(call.description) end
        lines[#lines + 1] = ns.Deaths.Foot(calls, now)
        return CloseCalls.Heading(), lines
    end
    local low = math.huge
    for _, call in ipairs(calls) do
        local pct = CloseCalls.HealthPct(call)
        if not pct then low = nil; break end
        low = math.min(low, pct)
    end
    local lines = {}
    if low and n > 0 then lines[1] = Fmt(L["Lowest health noted was %s%%"], tostring(low)) end
    local against, one = Against(calls)
    if against then lines[#lines + 1] = against end
    if one then lines[#lines + 1] = CloseCalls.Tag(one) end
    lines[#lines + 1] = ns.Deaths.Foot(calls, now)
    return Capital(ns.Plural(n, L["%s close call|%s close calls##plural"], NUMBER[n] or tostring(n))), lines
end

-- One close call's tooltip, as its mark tells it alone.
function CloseCalls.Tip(call, now)
    return CloseCalls.Tips({ call }, now)
end

-- The card of the creature that nearly got you (Card.lua's SetFoe):
-- under its chart, how many it was against, "fought against three"; ""
-- against one ("fought" alone says nothing). And its tooltip.
function CloseCalls.Deed(call)
    local foes = CloseCalls.CreatureFact(call, "foes") or 1
    if foes <= 1 then return "" end
    return Fmt(L["fought against %s"], NUMBER[foes] or tostring(foes))
end

function CloseCalls.FoeTip(call, now)
    local lines = { CloseCalls.Tag(call) }
    local pct = CloseCalls.HealthPct(call)
    if pct then lines[#lines + 1] = Fmt(L["Health noted at %s%%"], tostring(pct)) end
    local more = (CloseCalls.CreatureFact(call, "foes") or 1) - 1
    if more > 0 then
        lines[#lines + 1] = ns.Plural(more, L["One more was in the fight|%s more were in the fight##plural"],
            Capital(NUMBER[more] or tostring(more)))
    end
    if call.description then lines[#lines + 1] = Text.Written(call.description) end
    lines[#lines + 1] = When(call.t, call.level, now)
    return call.name, lines
end

--------------------------------------------------------------------------
-- In the level's prose (Text.RegisterLines)
--------------------------------------------------------------------------

-- The level's close calls in its prose: each close call, at most `most`,
-- the rest counted. Nil with none. They open the fights' paragraph
-- ("combat", the `run` it shares with the luck with a quest's drops,
-- which runs on after it: Features/Hunts/Text.lua's "hunts", 75).
local PROSE = { most = 2 }
local DISTINCTIVE = { rare = true, rareelite = true, worldboss = true }

local function Priority(call)
    if call.confirmed or call.inserted or call.customOf then return 58 end
    if CloseCalls.CreatureFact(call, "name") and DISTINCTIVE[CloseCalls.CreatureFact(call, "rank")] then return 52 end
    if CloseCalls.HealthPct(call) then return 50 end
    return 38
end

function CloseCalls.Lines(e)
    local parts, candidates = {}, {}
    for i, call in ipairs(e.closeCalls or {}) do
        if not CloseCalls.ContextOnly(call) and not CloseCalls.SameRecord(call, e.gatheringCloseCall)
            and not CloseCalls.SameRecord(call, e.travelCloseCall) then
            candidates[#candidates + 1] = { call = call, at = call.t or 0, order = i, priority = Priority(call) }
        end
    end
    table.sort(candidates, function(a, b)
        if a.priority ~= b.priority then return a.priority > b.priority end
        return Text.Narrative.Earlier(a, b)
    end)
    local more = math.max(0, #candidates - PROSE.most)
    for i = #candidates, PROSE.most + 1, -1 do candidates[i] = nil end
    table.sort(candidates, Text.Narrative.Earlier)
    for _, entry in ipairs(candidates) do parts[#parts + 1] = WithNote(CloseCalls.Sentence(entry.call), entry.call) end
    if more > 0 then
        parts[#parts + 1] = Fmt(L["And %s.##more"], ns.Plural(more,
            L["one more close call|%s more close calls##plural"], NUMBER[more] or tostring(more)))
    end
    if #parts == 0 then return nil end
    return table.concat(parts, " ")
end

-- After the professions' caps (60), first of the fights' paragraph.
Text.RegisterLines("close", { at = 70, run = "combat", lines = CloseCalls.Lines, episodes = function(e, _, add)
    for _, call in ipairs(e.closeCalls or {}) do
        if not CloseCalls.ContextOnly(call) and not call.inserted and not call.custom
            and not CloseCalls.SameRecord(call, e.gatheringCloseCall) and not CloseCalls.SameRecord(call, e.travelCloseCall) then
            local line, sources = CloseCalls.JournalStory(call)
            local priority = Priority(call)
            add(Text.Story({ text = line, at = call.t, title = CloseCalls.Heading(), records = { call },
                priority = priority, sources = sources, questInterlude = priority >= 50 }))
        end
    end
end })

--------------------------------------------------------------------------
-- On a plate (Text.RegisterCaption)
--------------------------------------------------------------------------

-- A close call: after the deaths, ", and a close call", or leading where
-- nothing above does. `said.close` (true): the card of the creature that
-- nearly got you is beside the plate (Card.lua's SetFoe), or a witness's
-- card names it, its health and fight charted there, so a close call
-- leading the words only names it ("A close call."); without, the
-- creature is named after the deaths too (", and a close call with a
-- Plainstrider"), as the killer is, and a lone close call leads whole
-- ("Got away from a Plainstrider with 6% health"). More are counted, "two
-- close calls". A killer's card and a close call's are two fights, so both
-- may be beside the plate, or either left off. It leads at 60 (after the
-- deaths, 50) and is told at 50 in the tail (after the deaths, 40).
local function Calls(calls, c)
    if #calls == 1 then
        local name = not c.said.close and CreatureName(calls[1])
        return name and Fmt(L["a close call with %s"], name) or L["a close call"]
    end
    return ns.Plural(#calls, L["%s close call|%s close calls##plural"], NUMBER[#calls] or tostring(#calls))
end

Text.RegisterCaption("close", {
    moment = "close",
    take = function(m) return m.call end,
    lead = { at = 60, say = function(calls, c)
        if #calls == 1 then return c.said.close and L["A close call"] or CloseCalls.Sentence(calls[1]):sub(1, -2) end
        return Capital(Calls(calls, c))
    end },
    tail = { at = 50, say = Calls },
})
