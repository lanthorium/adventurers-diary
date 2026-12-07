local T = ...
local ns = T.Boot()
local Eq, Check, Section = T.Eq, T.Check, T.Section
local Text = ns.UI.JourneyText
local start = T.mock.now

-- A single observation can be told as a dry detail or as the outcome it
-- belongs to. The production outing planner arbitrates both candidates.
Text.RegisterLines("interest-fixture", {
    at = 94, lines = function() end,
    episodes = function(entry, _, add)
        for _, beat in ipairs(entry.interestFixtures or {}) do
            local copy = {}
            for key, value in pairs(beat) do copy[key] = value end
            add(Text.Story(copy))
        end
    end,
})

local observed = { t = start }
local result = { t = start, outcome = "success" }
local at = start + 5
local rough = { id = "fixture:rough", text = "I spent some time at the gate.",
    at = at, priority = 53, records = { observed } }
local outcome = { id = "fixture:outcome", text = "I got the last cart through the gate.",
    at = at, priority = 50, records = { observed, result } }
local waves = { id = "fixture:waves", text = "More creatures joined the fight in two waves.",
    at = at, priority = 95, automatic = false, detail = true, records = { { t = at } } }
local scope = { from = start, to = start + 60, people = {}, fights = {}, seconds = 60,
    interestFixtures = { rough, outcome, waves } }

Section("a meaningful outcome earns the story and mechanical observations stay in Details")
local plan = Text.PlanOuting(scope)
Eq(plan.episodes[scope].id, outcome.id, "a connected outcome decides which telling of one record wins")
local reading = Text.OutingStory(scope, at, nil, plan)
Eq(reading.lines[1], outcome.text, "the adventurer's result is the automatic story")
Check(table.concat(reading.details, " "):find(waves.text, 1, true), "the score does not promote automatic-ineligible evidence")

Section("explicit story choices still take precedence")
local chosen = Text.PlanOuting(scope, nil, nil, { selected = { passage = waves.id } })
Eq(chosen.episodes[scope].id, waves.id, "the reader may keep a detail as the headline")
local hidden = Text.PlanOuting(scope, nil, nil, { hidden = { [waves.id] = true } })
Eq(hidden.episodes[scope].id, outcome.id, "hiding a detail does not affect an independent outcome")

Section("the same interest rule chooses among companion stories")
ns.SharedStories.Register(function(item, _, _, add)
    if not item.interestFixture then return end
    add({ kind = "encounter", at = at, priority = 63, source = observed })
    add({ kind = "encounter", at = at + 1, priority = 60, source = result, outcome = "success" })
    add({ kind = "surroundings", at = at, priority = 100, source = { t = at }, contextOnly = true })
end)
local shared = ns.SharedStories.Plan({ interestFixture = true, row = { me = ns.ownGUID } }, T.F.FRIEND.guid)
Eq(shared.lead.source, result, "the companion story also leads with the outcome")
Eq(#shared.details, 2, "the other observations remain available as details")

Section("a dense date budgets independent scenes even when all are meaningful")
local denseScope = { kind = "day", from = start, to = start + 80, people = {}, fights = {},
    seconds = 80, interestFixtures = {} }
for i = 1, 9 do
    local occurredAt = start + i * 5
    denseScope.interestFixtures[i] = { id = "fixture:dense:" .. i,
        text = "I confirmed the result at Gate " .. i .. ".", at = occurredAt,
        priority = i == 9 and 80 or 55, records = { { t = occurredAt, outcome = "success" } } }
end
local function ReadDense(preferences)
    local readAt = denseScope.to
    local dense = Text.PlanOuting(denseScope, nil, nil, preferences, readAt)
    return Text.OutingStory(denseScope, readAt, nil, dense)
end
local crowded = ReadDense()
local main = table.concat(crowded.lines, " ")
local details = table.concat(crowded.details, " ")
Check(#crowded.lines < #denseScope.interestFixtures, "independent outcomes compete for the dated reading budget")
Check(main:find("Gate 9.", 1, true), "the distinctive recorded outcome stays visible")
Check(main:find("Gate 1.", 1, true) < main:find("Gate 9.", 1, true), "selection preserves chronological reading order")
Check(not main:find("Gate 8.", 1, true) and details:find("Gate 8.", 1, true),
    "a deferred outcome remains in the same dated reading's Details")
local kept = ReadDense({ selected = { passage = "fixture:dense:8" } })
Check(table.concat(kept.lines, " "):find("Gate 8.", 1, true), "the reader can keep an independent outcome visible")

Section("one diary date keeps its budget across a continued overnight sitting")
local function ReadAround(boundary, splitSitting)
    local first, last = boundary - 60, boundary + 60
    local overnight = { kind = "day", from = first, to = last, people = {}, fights = {},
        seconds = 120, interestFixtures = {} }
    for i, beat in ipairs(denseScope.interestFixtures) do
        local occurredAt = first + i * 12
        overnight.interestFixtures[i] = { id = beat.id, text = beat.text, at = occurredAt,
            priority = beat.priority, records = { { t = occurredAt, outcome = "success" } } }
    end
    local sittings = splitSitting and { { from = first, to = boundary - 1 }, { from = boundary, to = last } }
        or { { from = first, to = last } }
    local overnightPlan = Text.PlanOuting(overnight, { sittings = ns.Sittings.Lines(sittings) }, nil, nil, last)
    return Text.OutingStory(overnight, last, nil, overnightPlan)
end
local midnight = os.time({ year = 2026, month = 11, day = 12, hour = 0 })
local overnightReading = ReadAround(midnight)
Eq(table.concat(overnightReading.lines, " "), main, "civil midnight cannot split the dated scene budget")
Check(table.concat(overnightReading.details, " "):find("Gate 8.", 1, true),
    "deferred overnight evidence remains in the same reading's Details")
local dayTurn = os.time({ year = 2026, month = 11, day = 12, hour = ns.JourneyRecap.DAY_TURNS })
local continued = ReadAround(dayTurn)
Eq(table.concat(continued.lines, " "), main, "a continued sitting keeps its original date even across dawn")
local split = ReadAround(dayTurn, true)
Eq(#split.lines, #denseScope.interestFixtures, "two diary dates retain independent scene budgets")
