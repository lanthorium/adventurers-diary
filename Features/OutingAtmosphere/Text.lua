-- Conditions belong to a deed at the same observed place and time. They
-- never become a reason to create a scene or displace one in the outing.
local _, ns = ...
local Text, L, Fmt = ns.UI.JourneyText, ns.L, ns.Fmt
local Narrative, Atmosphere = Text.Narrative, ns.OutingAtmosphere

local LEVEL_CONDITIONS = {
    rain = { placed = L["I reached level %1$d %2$s in a downpour.##zone"],
        short = L["I reached level %d in a downpour."], later = L["A little later, I reached level %d in a downpour."] },
    dive = { placed = L["I was underwater %2$s when I reached level %1$d.##zone"],
        short = L["I reached level %d underwater."], later = L["A little later, I reached level %d underwater."] },
}

local function Anchor(story, record)
    if story.at < record.observedSince or story.at > record.t then return end
    for _, value in ipairs(story.records or {}) do
        local fact = Narrative.Source(value)
        if type(fact) == "table" and fact.mapID == record.mapID and fact.subZone == record.subZone then
            local clock = fact.t and "t" or fact.time and "time" or "at"
            if fact[clock] == story.at then return fact, clock end
        end
    end
end

local function ConditionClaim(story, record, anchor, clock, line, unit)
    return Narrative.Claim("outing.atmosphere", "observed-" .. record.kind, story.at, line, {
        { record = record, fields = { "kind", "observedSince", "t", "mapID", "subZone" } },
        { record = anchor, fields = { clock, "mapID", "subZone" } },
    }, nil, unit)
end

local function Context(story, record, anchor, clock)
    local milestone, wording = story.levelMilestone, LEVEL_CONDITIONS[record.kind]
    if milestone and wording then
        local line, unit = Fmt(wording.placed, milestone.level, milestone.place), {}
        local level = story.claims[1]
        story.text = line
        story.claims = { Narrative.Claim(level.predicate, level.form, level.at, line, level.sources, level.arguments, unit),
            ConditionClaim(story, record, anchor, clock, line, unit) }
        milestone.words, milestone.later = Fmt(wording.short, milestone.level), Fmt(wording.later, milestone.level)
        return
    end

    local before, line = story.atmosphereBefore
    if before then
        line = record.kind == "dive" and L["I was underwater."] or L["It was pouring."]
    elseif story.kind == "level-milestone" then
        line = record.kind == "dive" and L["I was underwater at the time."] or L["It was pouring at the time."]
    else
        line = record.kind == "dive" and L["I spent some time underwater."] or L["I was out in a downpour."]
    end
    local claim = ConditionClaim(story, record, anchor, clock, line)
    if story.outline then
        local outline = {}
        for i, unit in ipairs(story.outline) do outline[i] = unit end
        table.insert(outline, before and 1 or #outline + 1, { text = line, claims = { claim } })
        story.outline = outline
    else
        local claims = {}
        for i, entry in ipairs(story.claims or {}) do claims[i] = entry end
        table.insert(claims, before and 1 or #claims + 1, claim)
        story.text, story.claims = before and (line .. " " .. story.text) or (story.text .. " " .. line), claims
    end
end

local function AddContext(scope, journey, phases, plan)
    if not journey or scope.kind ~= "day" then return end
    local records = ns.Journey.Range(journey, Atmosphere.list, scope.from, scope.to)
    local selected, condition, evidence, evidenceClock
    for _, phase in ipairs(phases) do
        for _, story in ipairs(plan.stories[phase]) do
            if (story.outline or type(story.text) == "string" and story.text ~= "")
                and not (story.authored or story.fallback or story.events or story.compose or story.follow
                or plan.background and plan.background.skip[story])
                and (not selected or Narrative.Earlier(story, selected)) then
                for _, record in ipairs(records) do
                    local anchor, clock = Anchor(story, record)
                    if anchor then selected, condition, evidence, evidenceClock = story, record, anchor, clock; break end
                end
            end
        end
    end
    if selected then Context(selected, condition, evidence, evidenceClock) end
end

local WEATHER_NAMES = { rain = L["Rain"], snow = L["Snow"], sandstorm = L["Sandstorm"], other = L["Other weather"] }

local function DetailMoments(scope, owner, add)
    local journey = ns.Journey.For(owner)
    for _, record in ipairs(ns.Journey.Range(journey, Atmosphere.weatherList, scope.from, scope.to)) do
        local name, ref = WEATHER_NAMES[record.kind], ns.History.Ref(record)
        if name and ref then
            local place = Narrative.Place(record)
            local title = place and Fmt(L["%1$s %2$s##zone"], name, place) or name
            local words = Fmt(L["%1$s, %2$s"], ns.UI.Format.Clock(record.t), title)
            local claim = Narrative.Claim("outing.weather", "recorded-weather-detail", record.t, words,
                { { record = record, fields = { "kind", "t", "mapID", "subZone" } } })
            add({ encounter = { ref = ref, at = record.t, mapID = record.mapID }, words = words, claims = { claim },
                recordedDetail = true })
        end
    end
end

Text.RegisterLines("outing-atmosphere", {
    at = 90, lines = function() end, refinePlan = AddContext, detailMoments = DetailMoments,
})
