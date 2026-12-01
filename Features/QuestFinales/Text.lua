-- Quest chain finales' words (JRN-28): a sentence each in the level's
-- prose (Text.RegisterLines, UI/Journey/Text/Prose.lua), the plates' caption
-- words (Text.RegisterCaption) and the tailpiece's tooltip (Mark.lua).
-- Copy changes go through the copywriter skill, as every player-read word
-- does.

local addonName, ns = ...

local QuestFinales = ns.QuestFinales
local Text = ns.UI.JourneyText
local Capital, MapName, Spoken = Text.Capital, Text.MapName, Text.Spoken
local NUMBER, WORDS = Text.NUMBER, Text.WORDS
local L, Fmt = ns.L, ns.Fmt

-- A quest's title as the diary quotes it: “Crown of the Earth”.
local function Quoted(title)
    return Fmt(L["“%s”"], title or L["a quest"])
end

-- A number of quests in words: "nine", "29".
local CHAIN_NUMBERS = {
    [13] = L["thirteen"], [14] = L["fourteen"], [16] = L["sixteen"], [17] = L["seventeen"],
    [18] = L["eighteen"], [19] = L["nineteen"],
}

local function Many(n)
    return WORDS[n] or CHAIN_NUMBERS[n] or tostring(n)
end

-- How long a chain took, as the prose says it: "three hours", "five
-- days", "three weeks", "two months".
local function Span(seconds)
    local days = seconds / ns.DAY
    if days < 1 then return Spoken(seconds) end
    local function Of(n, forms)
        n = math.max(1, math.floor(n + 0.5))
        return ns.Plural(n, forms, Many(n))
    end
    if days < 13.5 then return Of(days, L["a day|%s days##plural"]) end
    if days < 60 then return Of(days / 7, L["a week|%s weeks##plural"]) end
    return Of(days / 30, L["a month|%s months##plural"])
end

-- A finale in a few words, for a plate's caption: "the end of “Crown of
-- the Earth”".
function QuestFinales.Words(f)
    return Fmt(L["the end of %s"], Quoted(f.title))
end

local function ObservedStart(f)
    local start = f.started
    return start and start.t and f.t and start.t <= f.t and start or nil
end

-- A finale in a sentence: "The end of “Crown of the Earth”, a chain of
-- nine begun in Shadowglen five days before." Where it began is said only
-- where the diary saw it begin.
function QuestFinales.Sentence(f)
    local title = Quoted(f.title)
    local n = f.chainLength or 0
    local start = ObservedStart(f)
    if start then
        local zone = MapName(start.mapID)
        local span = Span(f.t - start.t)
        if n > 1 and zone then
            return Fmt(L["The end of %1$s, a chain of %2$s begun %3$s %4$s before.##zone"], title, Many(n),
                ns.ZoneIn(start.mapID, zone), span)
        end
        if n > 1 then return Fmt(L["The end of %1$s, a chain of %2$s begun %3$s before."], title, Many(n), span) end
        if n == 0 then
            return zone and Fmt(L["The end of %1$s. The chain began %2$s %3$s before.##zone"], title,
                ns.ZoneIn(start.mapID, zone), span)
                or Fmt(L["The end of %1$s. The chain began %2$s before."], title, span)
        end
        if zone then
            return Fmt(L["The end of %1$s, begun %2$s %3$s before.##zone"], title, ns.ZoneIn(start.mapID, zone), span)
        end
        return Fmt(L["The end of %1$s, begun %2$s before."], title, span)
    end
    if n > 1 then return Fmt(L["The end of %1$s, a chain of %2$s."], title, Many(n)) end
    return Fmt(L["The end of %s."], title)
end

function QuestFinales.Reading(f, inSequence)
    local title = Quoted(Text.Written(f.title))
    local n, start = f.chainLength or 0, ObservedStart(f)
    local line = n > 1 and ns.Plural(n, L["I turned in %1$s, the last of %2$s quest.|I turned in %1$s, the last of %2$s quests.##plural"], title, Many(n))
        or Fmt(L["I turned in %s."], title)
    if inSequence and n > 1 then
        line = ns.Plural(n,
            L["With %1$s turned in, I’d finished a chain of %2$s quest.|With %1$s turned in, I’d finished a chain of %2$s quests.##plural"],
            title, Many(n))
    end
    local unit = {}
    local claims = { Text.Narrative.Claim("quest.turned-in", "recorded-finale", f.t, line,
        { { record = f, fields = { "questID", "title", "t" } } }, { quest = f.questID }, unit) }
    if n > 1 then
        claims[2] = Text.Narrative.Claim("quest.chain-completed", "verified-chain-length", f.t, line,
            { { record = f, fields = { "questID", "title", "t", "chainLength" } } },
            { quest = f.questID, length = n }, unit)
    end
    if start then
        local zone = MapName(start.mapID)
        local span = Span(f.t - start.t)
        local chain = n ~= 1
        local there = zone and (chain and L["I’d started the chain %1$s, %2$s earlier.##zone"]
            or L["I’d taken it on %1$s, %2$s earlier.##zone"])
        local opening = there and Fmt(there, ns.ZoneIn(start.mapID, zone), span)
            or Fmt(chain and L["I’d started the chain %s earlier."] or L["I’d taken it on %s earlier."], span)
        local fields = { "questID", "t", "chainLength", "started.t" }
        if zone then fields[#fields + 1] = "started.mapID" end
        claims[#claims + 1] = Text.Narrative.Claim("quest.accepted", "recorded-finale-beginning", start.t, opening,
            { { record = f, fields = fields } }, { quest = f.questID, chain = chain, map = zone and start.mapID })
        return line .. " " .. opening, claims
    end
    return line, claims
end

-- A saved length identifies the possible routes, but alternate routes can
-- share a length. A beat must occupy the same position in every candidate.
local function SharedSteps(finale)
    local chain = QuestFinales.CHAINS[finale.questID]
    local steps
    for _, route in ipairs(chain and chain.routes or {}) do
        if #route == finale.chainLength and route[#route] == finale.questID then
            if not steps then
                steps = {}
                for i, id in ipairs(route) do steps[id] = i end
            else
                for id, i in pairs(steps) do
                    if route[i] ~= id then steps[id] = nil end
                end
            end
        end
    end
    return steps
end

local function Available(record, hidden)
    if record.custom or record.customOf or record.inserted or not record.cycle then return false end
    local key = ("%s:%s"):format(record.questID, record.cycle)
    return not (hidden["quest:" .. key] or record.state == "objectivesMet" and hidden["quest-objectives:" .. key])
end

local function CountDetail(finale)
    local count = finale.chainLength or 0
    if count > 1 then return Fmt(L["A chain of %s"], ns.Plural(count, L["%d quest|%d quests##plural"])) end
end

local function SceneEvidence(finale, scope, journey, steps, hidden, separate, phase)
    local start = ObservedStart(finale)
    local from = start and start.t or scope.from
    local handIns, objectives, opening = {}, {}, nil
    for _, record in ipairs(ns.Journey.Range(journey, "questEpisodes", from, finale.t)) do
        local step = steps[record.questID]
        if step and step < finale.chainLength and Available(record, hidden) then
            if record.state == "turnedIn" then
                if record.t > from then handIns[record.questID] = handIns[record.questID] == nil and record end
            elseif step == 1 and start and record.t == start.t and record.state == "accepted" then
                opening = opening == nil and record
            elseif step > 1 and record.state == "objectivesMet" and record.t > from
                and not record.encounter and record.subZone and record.subZone ~= "" then
                local story = separate[record]
                if story == nil or story and story.phase == phase then objectives[#objectives + 1] = record end
            end
        end
    end
    local middle
    for i = #objectives, 1, -1 do
        local record = objectives[i]
        local handIn = handIns[record.questID]
        if record.title and handIn and handIn.cycle == record.cycle and record.t < handIn.t
            and (not opening or record.title ~= opening.title) and record.title ~= finale.title then
            middle = record
            break
        end
    end
    return opening or nil, middle, handIns
end

local function RealiseScene(scene, opening, middle, middleHandIn)
    local f, handIn, place, recipient = scene.finale, scene.handIn, scene.place, scene.recipient
    if not (opening and opening.title or middle or place or recipient) then return end
    local lines, claims = {}, {}
    local Claim = Text.Narrative.Claim
    if opening and opening.title then
        local title = Quoted(Text.Written(opening.title))
        local zone = MapName(opening.mapID)
        local line = zone and Fmt(L["I began with %1$s %2$s.##zone"], title, ns.ZoneIn(opening.mapID, zone))
            or Fmt(L["I began with %s."], title)
        lines[#lines + 1] = line
        local fields = { "questID", "cycle", "state", "title", "t" }
        if zone then fields[#fields + 1] = "mapID" end
        claims[#claims + 1] = Claim("quest.accepted", "recorded-chain-opening", opening.t, line, {
            { record = opening, fields = fields },
            { record = f, fields = { "questID", "chainLength", "started.t" } },
        }, { quest = opening.questID, map = zone and opening.mapID })
    end
    if middle then
        local at = Text.Narrative.Place(middle)
        if at then
            local line = Fmt(L["I finished the work for %1$s %2$s.##zone"], Quoted(Text.Written(middle.title)), at)
            lines[#lines + 1] = line
            claims[#claims + 1] = Claim("quest.objectives-met", "recorded-chain-milestone", middle.t, line, {
                { record = middle, fields = { "questID", "cycle", "state", "title", "t", "mapID", "subZone" } },
                { record = middleHandIn, fields = { "questID", "cycle", "state", "t" } },
                { record = f, fields = { "questID", "chainLength" } },
            }, { quest = middle.questID, cycle = middle.cycle, map = middle.mapID, subzone = middle.subZone })
        end
    end
    local title = Quoted(Text.Written(f.title))
    local line = recipient and Text.NamedQuestHandIn(handIn, title, place)
        or place and Fmt(L["I turned in %1$s %2$s.##zone"], title, place)
        or Fmt(L["I turned in %s."], title)
    local elapsed = opening and opening.title and opening.t < f.t and Span(f.t - opening.t)
    if elapsed then
        line = line .. " " .. Fmt(L["It had been %s since I began."], elapsed)
    end
    lines[#lines + 1] = line
    local sources = { { record = f, fields = { "questID", "title", "t" } } }
    if elapsed then sources[#sources + 1] = { record = opening, fields = { "questID", "cycle", "state", "t" } } end
    if handIn and (recipient or place) then
        local fields = { "questID", "cycle", "state", "t" }
        if recipient then fields[#fields + 1], fields[#fields + 2] = "handInNpcID", "handInNpcName" end
        if place then fields[#fields + 1], fields[#fields + 2] = "mapID", "subZone" end
        sources[#sources + 1] = { record = handIn, fields = fields }
    end
    claims[#claims + 1] = Claim("quest.turned-in", "recorded-chain-ending", f.t, line, sources,
        { quest = f.questID, map = place and handIn.mapID, npc = recipient and handIn.handInNpcID })
    return table.concat(lines, " "), claims
end

local function ExpandStories(scope, journey, phases, plan, hidden)
    if scope.kind ~= "day" or #(scope.finales or {}) == 0 then return end
    local owner = scope.me or ns.ownGUID
    local function Protected(story)
        return story.manuallyChosen or story.authored or ns.JournalMemories.GetEncounterNote(owner, story.id)
    end
    local exclude, separate = {}, {}
    for id in pairs(hidden) do exclude[id] = true end
    local saved = ns.db and ns.db.storyChoices and ns.db.storyChoices[owner]
    for _, choice in pairs(saved or {}) do
        for id in pairs(choice.hidden or {}) do exclude[id] = true end
    end
    for _, phase in ipairs(phases) do
        for _, story in ipairs(plan.stories[phase]) do
            local record = story.objectiveCompletion
            if record then
                separate[record] = separate[record] == nil and story.chainMilestone and not Protected(story) and story or false
            end
        end
    end
    local background = plan.background or { skip = {}, summaries = {} }
    for _, phase in ipairs(phases) do
        for _, story in ipairs(plan.stories[phase]) do
            local scene = story.finaleScene
            if scene then
                local opening, middle, handIns
                local steps = SharedSteps(scene.finale)
                if steps then
                    opening, middle, handIns = SceneEvidence(scene.finale, scope, journey, steps, exclude, separate, phase)
                end
                local line, claims = RealiseScene(scene, opening, middle, middle and handIns[middle.questID])
                if line then
                    story.text, story.claims, story.finaleStory = line, claims, true
                    local standalone = middle and separate[middle]
                    if standalone then background.skip[standalone] = true end
                    local count = CountDetail(scene.finale)
                    if count then
                        story.sources = story.sources or {}
                        story.sources[#story.sources + 1] = count
                    end
                    if scene.callback then
                        story.sources = story.sources or {}
                        story.sources[#story.sources + 1] = scene.callback
                    end
                end
                if handIns then
                    for _, part in ipairs(phases) do
                        for _, option in ipairs(plan.options[part]) do
                            local quest = option.quest
                            if quest and quest.turnedIn and handIns[quest.id] == quest.record
                                and not (quest.reward or quest.finale or quest.companion or quest.witnesses or option.actors
                                    or option.extraStory or Protected(option)) then
                                if option.chosen then
                                    background.skip[option] = true
                                elseif not plan.claimed[quest.record] then
                                    plan.claimed[quest.record], option.detail = true, true
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    if next(background.skip) then plan.background = background end
end

-- The level's finales in its prose, one sentence each.
function QuestFinales.Lines(e)
    local parts = {}
    for _, f in ipairs(e.finales or {}) do parts[#parts + 1] = QuestFinales.Sentence(f) end
    if #parts == 0 then return nil end
    return table.concat(parts, " ")
end

local function Details(f, now)
    local lines = { CountDetail(f) }
    local start = ObservedStart(f)
    if start then
        local zone = MapName(start.mapID)
        local at = ns.UI.Format.At(start.t, now)
        local unknownLength = not f.chainLength
        lines[#lines + 1] = zone and Fmt(unknownLength and L["Chain begun %1$s, %2$s##zone"]
            or L["Begun %1$s, %2$s##zone"], ns.ZoneIn(start.mapID, zone), at)
            or Fmt(unknownLength and L["Chain begun %s"] or L["Begun %s"], at)
    end
    return lines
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

-- Its mark's tooltip: the end of the quest, with any verified length and
-- observed beginning.
function QuestFinales.Tip(f, now)
    local lines = Details(f, now)
    lines[#lines + 1] = Foot({ f }, now)
    return Capital(QuestFinales.Words(f)), lines
end

-- The tooltip of a tailpiece (Mark.lua's `tips`): every chain that ended
-- on the spot told once together (9 Nov 2026; before, each finale's
-- QuestFinales.Tip was stacked under the last, its time again each time).
-- One: "The end of “Crown of the Earth”", how long the chain was, where
-- and when it began, when it ended and at what level. Several: "Two chains
-- finished", each chain once with its length ("“The Demon Seed”, a chain
-- of 7 quests"; more than three, their titles on one line), then from
-- when to when.
function QuestFinales.Tips(finales, now)
    if #finales == 1 then return QuestFinales.Tip(finales[1], now) end
    local lines = {}
    if #finales <= 3 then
        for _, f in ipairs(finales) do
            local n = f.chainLength or 0
            lines[#lines + 1] = n > 1
                and ns.Plural(n, L["%1$s, a chain of %2$d quest|%1$s, a chain of %2$d quests##plural"], Quoted(f.title), n)
                or Quoted(f.title)
        end
    else
        local titles = {}
        for i, f in ipairs(finales) do titles[i] = Quoted(f.title) end
        lines[1] = Text.List(titles)
    end
    lines[#lines + 1] = Foot(finales, now)
    return Capital(ns.Plural(#finales, L["%s chain finished|%s chains finished##plural"],
        NUMBER[#finales] or tostring(#finales))), lines
end

-- Its paragraph in the level's prose: the chains finished, a sentence
-- each, after the firsts found (40), before the profession caps (60).
Text.RegisterLines("finale", { at = 50, lines = QuestFinales.Lines, refinePlan = ExpandStories,
    episodes = Text.RecordEpisodes("finales", 51, function(finale)
        if finale.title then
            local text, claims = QuestFinales.Reading(finale)
            return { text = text, claims = claims, title = Text.Written(finale.title),
                sharedOutcome = finale, finaleScene = { finale = finale } }
        end
    end) })

-- The caption's words: after the finds, or leading where nothing above it
-- does ("The end of “Crown of the Earth”."); "two chains finished". Its
-- lead (`at` 30) comes after a first found (20), before a profession's
-- cap (40); its tail (`at` 20) after the finds (10), before the caps (30).
local function Ended(finales)
    return #finales == 1 and QuestFinales.Words(finales[1])
        or ns.Plural(#finales, L["%s chain finished|%s chains finished##plural"], NUMBER[#finales] or tostring(#finales))
end

Text.RegisterCaption("finale", {
    moment = "finale",
    take = function(m) return m.finale end,
    lead = { at = 30, say = function(finales) return Capital(Ended(finales)) end },
    tail = { at = 20, say = Ended },
})
