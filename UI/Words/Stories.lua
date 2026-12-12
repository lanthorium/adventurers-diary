-- The diary's prose reads a chosen incident at a time. The full timeline
-- remains available below it, including details that did not lead.
local _, ns = ...
local StoryText = {}
ns.UI.StoryText = StoryText

local L, Fmt = ns.L, ns.Fmt
local Format = ns.UI.Format

function StoryText.Place(source, english)
    local subZone = source and (source.subZone or source.context and source.context.subZone)
    if subZone and subZone ~= "" and subZone ~= source.zone then return ns.ZoneIn(nil, subZone, "in", english) end
    local zone = source and (source.zone or source.mapID and ns.MapName(source.mapID))
    if zone and zone ~= "" then return ns.ZoneIn(source.mapID, zone, "in", english) end
end
local Place = StoryText.Place

function StoryText.Name(guid)
    local name = ns.Characters.FullName(guid)
    local record = ns.Characters.Get(guid)
    ns.Locale.Says(name, record and record.sex)
    return name
end
local Mark = StoryText.Name

local function CraftedTrade(fact, name)
    local craft, trade = fact.craft, fact.source.context
    local exchanged = next(trade.received or {}) or (trade.moneyReceived or 0) > 0
    local place = ns.UI.JourneyText.Narrative.Place
    if date("%Y-%m-%d", craft.t) ~= date("%Y-%m-%d", fact.at) then
        local template = L["I’d made %1$s %2$s on %3$s.##zone"]
        local where = place(craft, template == "I’d made %1$s %2$s on %3$s.")
        local day = Format.DayMonth(craft.t, fact.at)
        local origin = where and Fmt(template, fact.object, where, day)
            or Fmt(L["I’d made %1$s on %2$s."], fact.object, day)
        return origin .. " " .. Fmt(exchanged and L["I traded it to %s."] or L["I gave it to %s."], name)
    end
    local template = exchanged and L["I traded %1$s the %2$s I’d made %3$s.##zone"]
        or L["I gave %1$s the %2$s I’d made %3$s.##zone"]
    local english = template == "I traded %1$s the %2$s I’d made %3$s." or template == "I gave %1$s the %2$s I’d made %3$s."
    local where = place(craft, english)
    return where and Fmt(template, name, fact.object, where)
        or Fmt(exchanged and L["I traded %1$s the %2$s I’d made."] or L["I gave %1$s the %2$s I’d made."], name, fact.object)
end

local function Exchange(fact, name)
    local object = fact.object
    if fact.count and fact.count > 1 then object = Fmt(L["%1$d × %2$s"], fact.count, object) end
    local where = Place(fact.place)
    if fact.direction == "received" then
        return where and Fmt(L["I received %1$s from %2$s %3$s.##zone"], object, name, where)
            or Fmt(L["I received %1$s from %2$s."], object, name)
    end
    return where and Fmt(L["I gave %1$s to %2$s %3$s.##zone"], object, name, where)
        or Fmt(L["I gave %1$s to %2$s."], object, name)
end

local function Trade(fact, name)
    if fact.craft then return CraftedTrade(fact, name) end
    local exchange = Exchange(fact, name)
    if not fact.wear then return exchange end
    local worn = fact.wear.t
    local second = date("%Y-%m-%d", worn) == date("%Y-%m-%d", fact.at) and Fmt(L["I wore %s that day."], fact.object)
        or Fmt(L["I wore %1$s on %2$s."], fact.object, Format.DayMonth(worn, fact.at))
    return exchange, second, worn
end

local function Quest(fact, name)
    local where = Place(fact.place)
    return where and Fmt(L["I turned in “%1$s” %3$s with %2$s nearby.##zone"], fact.object, name, where)
        or Fmt(L["I turned in “%1$s” with %2$s nearby."], fact.object, name)
end

local function Camp(fact, name)
    local where = Place(fact.place)
    return where and Fmt(L["I rested by a campfire %1$s, with %2$s nearby.##zone"], where, name)
        or Fmt(L["I rested by a campfire, with %s nearby."], name)
end

local function Rare(fact, name)
    if fact.role == "actor" then return Fmt(L["%1$s landed the killing blow on %2$s."], name, fact.object) end
    return Fmt(L["%1$s was nearby when %2$s fell."], name, fact.object)
end

local function War(fact, name, owner)
    if fact.outcome == "failure" then
        local context = fact.source.context
        local spell = context and type(context.spell) == "string" and ns.UI.JourneyText.Written(context.spell)
        if spell and spell ~= "" then
            local template = L["%1$s killed me with %2$s %3$s.##zone"]
            local where = Place(fact.place, template == "%1$s killed me with %2$s %3$s.")
            return where and Fmt(template, name, spell, where)
                or Fmt(L["%1$s killed me with %2$s."], name, spell)
        end
        local template = L["%1$s killed me %2$s.##zone"]
        local where = Place(fact.place, template == "%1$s killed me %2$s.")
        return where and Fmt(template, name, where) or Fmt(L["%s killed me."], name)
    end
    if fact.actor == owner then
        local template = L["I landed the killing blow on %1$s %2$s.##zone"]
        local where = Place(fact.place, template == "I landed the killing blow on %1$s %2$s.")
        return where and Fmt(template, name, where) or Fmt(L["I landed the killing blow on %s."], name)
    end
    local actor = Mark(fact.actor)
    return actor and Fmt(L["%1$s landed the killing blow on %2$s."], actor, name)
        or Fmt(L["A member of my group landed the killing blow on %s."], name)
end

local function Defeat(fact)
    return ns.Plural(fact.attempts, L["One attempt against %2$s ended in defeat.|%1$d attempts against %2$s ended in defeat.##plural"],
        fact.attempts, fact.pull.name)
end

local function Setback(fact, _, _, written)
    if written and written[fact.previousVictory] then
        return Fmt(L["Later, the encounter with %s ended in defeat."], fact.pull.name)
    end
    return Defeat(fact)
end

local function Visit(fact, name)
    local group = Fmt(L["I was in the same group as %s during the visit."], name)
    local pull = fact.pull
    if fact.previous then
        return Fmt(L["An earlier attempt against %s had ended in defeat. This time the encounter ended in victory."],
            pull.name), group
    end
    if fact.outcome == "success" and fact.attempts > 0 then
        return ns.Plural(fact.attempts,
            L["After one failed attempt against %2$s, the encounter ended in victory.|After %1$d failed attempts against %2$s, the encounter ended in victory.##plural"],
            fact.attempts, pull.name), group
    end
    if fact.outcome == "success" and fact.role == "nearby" then
        return Fmt(L["I was there with %1$s nearby when the encounter with %2$s ended in victory."], name, pull.name)
    end
    if fact.formerBoss then return Fmt(L["My account of the visit includes a victory over %s."], fact.formerBoss), group end
    if fact.outcome == "success" then return Fmt(L["The encounter with %s ended in victory."], pull.name), group end
    if fact.outcome == "failure" then return Defeat(fact), group end
    return group
end

local function RecollectVisit(fact, name)
    if fact.role == "nearby" and fact.pull and fact.outcome == "success" then
        return Fmt(L["I was with them for the win against %s."], fact.pull.name)
    end
    return Visit(fact, name)
end

local function Match(fact, name)
    local meeting = fact.role == "with" and Fmt(L["I was on the same side as %s."], name)
        or Fmt(L["%s was on the other side."], name)
    if fact.outcome == "success" then return L["My side won the match."], meeting end
    if fact.outcome == "failure" then return L["My side lost the match."], meeting end
    if fact.outcome == "left" then return L["I left the battleground."], meeting end
    return meeting
end

local function Quiet(fact, name)
    local here, there = Place(fact.place), Place(fact.second)
    if not here then return end
    if there then return Fmt(L["I crossed paths with %1$s %2$s and again %3$s.##zone"], name, here, there) end
    return Fmt(L["I crossed paths with %1$s %2$s.##zone"], name, here)
end

local WRITERS = {
    trade = Trade, quest = Quest, camp = Camp, rare = Rare,
    pvp = War, visit = Visit, ["visit-setback"] = Setback, match = Match, place = Quiet,
}

local RECOLLECTION_WRITERS = { trade = Exchange, visit = RecollectVisit }

-- Let the tooltip choose across kinds of evidence. A quiet action can be a
-- memory even when the full diary would keep it in Details.
function StoryText.Recollections(item, guid, offer)
    local name = Mark(guid)
    if not name then return end
    local candidates, owner = ns.SharedStories.RecollectionCandidates(item, guid)
    for _, candidate in ipairs(candidates) do
        local fact = candidate.fact
        local writer = fact.recollectionWords or RECOLLECTION_WRITERS[fact.kind] or fact.words or WRITERS[fact.kind]
        if writer then
            local moment
            if candidate.lead then
                moment = math.max(80, fact.interestScore)
            elseif candidate.weight >= 4 and ns.StoryInterest.Automatic(fact) then
                moment = fact.interestScore
            end
            offer(function() return writer(fact, name, owner) end, candidate.family,
                candidate.weight, fact.at, fact.interestScore, nil, moment,
                candidate.lead and fact.recollectionPatternExample)
        end
    end
end

local function Title(lead)
    if lead.title then return lead.title end
    if lead.kind == "visit" then
        return lead.object and lead.object ~= "" and lead.object or L["An instance"]
    elseif lead.kind == "match" then
        return lead.object and lead.object ~= "" and lead.object or L["A battleground"]
    elseif lead.kind == "trade" then
        return lead.object
    elseif lead.kind == "quest" then return Fmt(L["“%s”"], lead.object)
    elseif lead.kind == "level" then return Fmt(L["Level %d"], lead.object)
    elseif lead.kind == "rare" then return lead.object
    elseif lead.kind == "pvp" then return L["A fight in the open world"]
    elseif lead.kind == "place" then return lead.object
    end
    return L["A pause by the fire"]
end

-- A chronological account of up to three sentences. Extra detail on a
-- beat may use the third when it does not displace a second incident.
function StoryText.For(item, guid)
    local plan = ns.SharedStories.Plan(item, guid)
    local name = plan and Mark(guid)
    if not name then return end
    local passage, spare, details, written = {}, {}, {}, {}
    local function Add(text, at, priority, index)
        return { text = text, at = at, priority = priority, index = index }
    end
    for i, fact in ipairs(plan.beats) do
        local writer = fact.words or WRITERS[fact.kind]
        local line, second, secondAt
        if writer then line, second, secondAt = writer(fact, name, plan.owner, written) end
        local at = fact.at
        if fact.pull then
            at = fact.pull.stop
        elseif fact.kind == "visit" and (fact.outcome == "open" or fact.outcome == "unknown") then
            if type(fact.member.joined) == "number" then at = fact.member.joined end
        elseif fact.kind == "visit" or fact.kind == "match" and fact.outcome ~= "unknown" then
            at = fact.source.endedAt or at
        end
        if line then
            passage[#passage + 1] = Add(line, at, fact.interestScore, i * 2)
            if fact.pull then written[fact.pull] = true end
        end
        if second then spare[#spare + 1] = Add(second, secondAt or fact.at, fact.interestScore, i * 2 - 1) end
    end
    table.sort(spare, function(a, b)
        if a.priority == b.priority then return a.index < b.index end
        return a.priority > b.priority
    end)
    for _, line in ipairs(spare) do
        local destination = #passage < 3 and passage or details
        destination[#destination + 1] = line
    end
    for i, fact in ipairs(plan.details) do
        -- Other row facts already appear in the underlying ledger.
        if fact.kind == "quest" or fact.kind == "level" or fact.kind == "rare" then
            local writer = fact.words or WRITERS[fact.kind]
            local line = writer and writer(fact, name, plan.owner)
            if line then details[#details + 1] = Add(line, fact.at, fact.interestScore, i + 10) end
        end
    end
    local function InTime(a, b)
        if a.at ~= b.at then return a.at < b.at end
        return a.index < b.index
    end
    table.sort(passage, InTime)
    table.sort(details, InTime)
    local outline = {}
    for i, line in ipairs(details) do outline[i] = { line } end
    local write = ns.UI.JourneyText.Narrative.Write
    local body = write({ passage })
    local account = body[1] or ""
    details = write(outline)
    if plan.owner and plan.owner ~= ns.ownGUID then
        local character = ns.OwnCharacters()[plan.owner]
        local narrator = character and ns.JoinName(character.first, character.surname)
            or ns.Characters.FullName(plan.owner)
        local credit = narrator and Fmt(L["From %s’s diary"], ns.UI.JourneyText.Written(narrator))
            or L["From another character’s diary"]
        account = credit .. "\n" .. account
    end
    return { title = Title(plan.lead), passage = account, owner = plan.owner, earlier = plan.earlier,
        previous = plan.lead.previous, details = details,
        encounterRef = plan.lead.encounterRef, encounterAt = plan.lead.encounterAt }
end
