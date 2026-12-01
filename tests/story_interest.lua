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
