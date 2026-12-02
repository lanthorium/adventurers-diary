-- Conditions belong to a deed at the same observed place and time. They
-- never become a reason to create a scene or displace one in the outing.
local _, ns = ...
local Text, L = ns.UI.JourneyText, ns.L
local Narrative, Atmosphere = Text.Narrative, ns.OutingAtmosphere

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

local function Context(story, record, anchor, clock)
    local line
    -- A single record can still describe several moments, as a rare
    -- sighting does when the same creature is found dead later.
    if story.kind == "level-milestone" then
        line = record.kind == "dive" and L["I was underwater at the time."] or L["It was pouring at the time."]
    else
        line = record.kind == "dive" and L["I spent some time underwater."] or L["I was out in a downpour."]
    end
    local claim = Narrative.Claim("outing.atmosphere", "observed-" .. record.kind, story.at, line, {
        { record = record, fields = { "kind", "observedSince", "t", "mapID", "subZone" } },
        { record = anchor, fields = { clock, "mapID", "subZone" } },
    })
    if story.outline then
        local outline = {}
        for i, unit in ipairs(story.outline) do outline[i] = unit end
        outline[#outline + 1] = { text = line, claims = { claim } }
        story.outline = outline
    else
        local claims = {}
        for i, entry in ipairs(story.claims or {}) do claims[i] = entry end
        claims[#claims + 1] = claim
        story.text, story.claims = story.text .. " " .. line, claims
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

Text.RegisterLines("outing-atmosphere", { at = 90, lines = function() end, refinePlan = AddContext })
