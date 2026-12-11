-- Profession caps' words (JRN-29): a sentence each in the level's prose
-- (Text.RegisterLines, UI/Journey/Text/Prose.lua), the plates' caption words
-- (Text.RegisterCaption) and the stairs' tooltip (Mark.lua). Copy changes
-- go through the copywriter skill, as every player-read word does.

local addonName, ns = ...

local ProfessionCaps = ns.ProfessionCaps
local Text = ns.UI.JourneyText
local Capital, NUMBER = Text.Capital, Text.NUMBER
local L, Fmt = ns.L, ns.Fmt

-- The profession as the client called it, or "a profession" where it gave
-- no name.
local function Trade(cap)
    return cap.name and cap.name ~= "" and cap.name or L["a profession"]
end

-- The cap reached, as a number: "75"; "its cap" where the record has none,
-- after "at" (`reached` false) or after "reached" and "then" (true): a
-- translation's case may differ.
local function Rank(cap, reached)
    if cap.rank then return tostring(cap.rank) end
    return reached and L["its cap##reached"] or L["its cap##at"]
end

-- A cap in a few words, for a plate's caption: "First Aid at 75", "a
-- profession at 75".
function ProfessionCaps.Words(cap)
    return Fmt(L["%1$s at %2$s"], Trade(cap), Rank(cap))
end

-- A training milestone in the adventurer's account. When a second cap
-- follows immediately, the skill remains clear from the first sentence.
function ProfessionCaps.Sentence(cap, before)
    local name = cap.name and Text.Written(cap.name)
    if not name or name == "" then
        return cap.rank and Fmt(L["I reached a profession skill limit of %d."], cap.rank)
            or L["I reached a profession skill limit."]
    end
    if not cap.rank then return Fmt(L["I reached the limit of my training in %s."], name) end
    if before and before.name == cap.name and (before.skillLine or before.name) == (cap.skillLine or cap.name)
        and type(before.t) == "number" and type(cap.t) == "number" and before.t < cap.t
        and type(before.rank) == "number" and type(cap.rank) == "number" and before.rank < cap.rank then
        return Fmt(L["I later reached the new limit of %d."], cap.rank)
    end
    return Fmt(L["I reached the skill limit of %2$d in %1$s."], name, cap.rank)
end

-- The level's caps in its prose, one sentence each.
function ProfessionCaps.Lines(e)
    local parts, before = {}, nil
    for _, cap in ipairs(e.skillCaps or {}) do
        parts[#parts + 1] = ProfessionCaps.Sentence(cap, before)
        before = cap
    end
    if #parts == 0 then return nil end
    return table.concat(parts, " ")
end

-- The mark's tooltip names the milestone and when it happened.
function ProfessionCaps.Tip(cap, now)
    local lines = cap.rank and { L["Skill limit reached"] } or {}
    lines[#lines + 1] = Text.Foot({ from = cap.t, levelFrom = cap.level }, now)
    return Capital(ProfessionCaps.Words(cap)), lines
end

-- Its paragraph in the level's prose: after the chains finished (50),
-- before the close calls and luck (70).
local function SkillThread(rec)
    return rec.skillLine and ("profession:" .. rec.skillLine)
end

Text.RegisterLines("skill-learned", { at = 61.5, lines = function() end,
    episodes = Text.RecordEpisodes("skillLearning", 57, function(record)
        local name = Text.Written(record.name)
        if name == "" then return end
        local words = Fmt(L["I learned %s."], name)
        return { text = words, title = name, thread = SkillThread(record), claims = {
            Text.Narrative.Claim("profession.learned", "recorded-profession-learn", record.t, words,
                { { record = record, fields = { "t", "skillLine", "name" } } }),
        } }
    end),
})

Text.RegisterLines("skill", { at = 60, lines = ProfessionCaps.Lines,
    episodes = Text.RecordEpisodes("skillCaps", 36, function(cap)
        return { text = ProfessionCaps.Sentence(cap), title = ProfessionCaps.Words(cap), thread = SkillThread(cap) }
    end) })

local function LimitSentence(rec)
    return Fmt(L["My skill limit in %1$s rose from %2$d to %3$d."], Text.Written(Trade(rec)), rec.before, rec.limit)
end

local function LimitClaim(record, words, unit)
    return Text.Narrative.Claim("profession.limit-raised", "recorded-profession-limit-change", record.t, words,
        { { record = record, fields = { "t", "skillLine", "name", "before", "limit" } } }, nil, unit)
end

Text.RegisterLines("skill-limit", { at = 61, lines = function(entry)
    local prose = {}
    for _, record in ipairs(entry.skillTraining or {}) do
        prose[#prose + 1] = LimitSentence(record)
    end
    if #prose > 0 then return table.concat(prose, " ") end
end, episodes = Text.RecordEpisodes("skillTraining", 34, function(rec, entry, journey)
    if not rec.before or not rec.limit then return end
    local beat = { text = LimitSentence(rec), title = Trade(rec), thread = SkillThread(rec) }
    beat.claims = { LimitClaim(rec, beat.text) }
    local caps = ProfessionCaps.List(journey)
    for i = #caps, 1, -1 do
        local cap = caps[i]
        if rec.skillLine and cap.skillLine == rec.skillLine and cap.t and cap.t < rec.t and cap.rank == rec.before
            and not (cap.custom or cap.inserted or cap.customOf) then
            beat.text = Fmt(L["I’d reached the limit of %1$d in %2$s and could now work towards %3$d."],
                cap.rank, Text.Written(Trade(rec)), rec.limit)
            beat.records, beat.priority = { rec, cap }, 42
            local unit = {}
            beat.claims = {
                Text.Narrative.Claim("profession.cap-reached", "recorded-profession-cap", cap.t, beat.text,
                    { { record = cap, fields = { "t", "skillLine", "rank" } } }, nil, unit),
                LimitClaim(rec, beat.text, unit),
            }
            if cap.t < entry.from then
                Text.LinkEarlier(beat, journey, "skillCaps", cap, rec.t, L["Read when you reached the old limit"])
            end
            break
        end
    end
    return beat
end) })

-- The caption's words: after the chains' ends, or leading where neither
-- finds nor finales do: "First Aid at 75"; one profession twice, "First
-- Aid at 75, then 150"; several, "two professions at their cap". Its lead
-- (`at` 40) comes after a chain's end (30), before a fight with strangers
-- (45); its tail (`at` 30) after the chains' ends (20), before the deaths
-- (40).
local function Capped(caps)
    local trades, seen = 0, {}
    for _, cap in ipairs(caps) do
        local key = cap.skillLine or cap.name or cap
        if not seen[key] then seen[key], trades = true, trades + 1 end
    end
    if trades > 1 then return ns.Plural(trades, L["%s profession at its cap|%s professions at their cap##plural"], NUMBER[trades] or tostring(trades)) end
    local text = ProfessionCaps.Words(caps[1])
    for k = 2, #caps do text = Fmt(L["%1$s, then %2$s"], text, Rank(caps[k], true)) end
    return text
end

Text.RegisterCaption("skill", {
    moment = "skill",
    take = function(m) return m.cap end,
    lead = { at = 40, say = function(caps) return Capital(Capped(caps)) end },
    tail = { at = 30, say = Capped },
})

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

-- The tooltip of a flight of stairs (Mark.lua's `tips`): every cap
-- reached on the spot told once together (9 Nov 2026; before, each cap's
-- ProfessionCaps.Tip was stacked under the last, its time again each
-- time). One profession: its caps in the order reached, as the caption
-- says them ("First Aid at 75, then 150"), how far the training goes at
-- the last, when and at what level. Several: "Two professions at their
-- cap", each profession's caps on a line of its own ("First Aid at 75,
-- then 150"; never run on with a middle dot, the copywriter skill), then
-- from when to when.
function ProfessionCaps.Tips(caps, now)
    caps = { unpack(caps) }
    table.sort(caps, function(a, b)
        if (a.t or 0) ~= (b.t or 0) then return (a.t or 0) < (b.t or 0) end
        return (tonumber(a.rank) or 0) < (tonumber(b.rank) or 0)
    end)
    local trades, by = {}, {}
    for _, cap in ipairs(caps) do
        local key = cap.skillLine or cap.name or cap
        if not by[key] then
            by[key] = {}
            trades[#trades + 1] = by[key]
        end
        table.insert(by[key], cap)
    end
    local lines = {}
    if #trades == 1 then
        if caps[#caps].rank then lines[1] = L["Skill limit reached"] end
        lines[#lines + 1] = Foot(caps, now)
        return Capital(Capped(caps)), lines
    end
    for _, list in ipairs(trades) do lines[#lines + 1] = Capital(Capped(list)) end
    lines[#lines + 1] = Foot(caps, now)
    return Capital(ns.Plural(#trades, L["%s profession at its cap|%s professions at their cap##plural"],
        NUMBER[#trades] or tostring(#trades))), lines
end
