-- A matching earlier visit is a dated reference. The older account keeps
-- whatever result was actually recorded there.
local _, ns = ...
local Text, L, Fmt = ns.UI.JourneyText, ns.L, ns.Fmt

function Text.InstanceRetryVictory(visit, pull, earlier, attempt)
    local boss, name = Text.Written(pull.name), Text.Written(visit.name)
    local place = name ~= "" and ns.DungeonIn(visit.instanceID, name, "to")
    local words = place and Fmt(L["I returned %1$s and was there for the victory over %2$s.##zone"], place, boss)
        or Fmt(L["I was there for the victory over %s."], boss)
    local claim = Text.EncounterClaim(visit, pull, "success", words, "victory-on-return")
    if claim and place then
        local fields = { "instanceID", "difficultyID", "instanceType", "wing", "startedAt", "endedAt" }
        claim.sources[#claim.sources + 1] = { record = earlier, fields = fields }
        claim.sources[#claim.sources + 1] = { record = visit,
            fields = { "name", "instanceID", "difficultyID", "instanceType", "wing", "startedAt" } }
        claim.sources[#claim.sources + 1] = { record = earlier, collection = "pulls",
            match = { id = pull.id, start = attempt }, fields = { "outcome", "killed", "stop", "secret" } }
    end
    return words, claim and { claim }
end

Text.RegisterLines("earlier-encounter", { at = 74, lines = function() end,
    episodes = function(entry, _, add)
        for _, visit in ipairs(entry.runs or {}) do
            local earlier, pull, attempt = ns.Instances.EarlierUnresolved(visit, entry.from, entry.to)
            if earlier and pull.name then
                local words, claims = Text.InstanceRetryVictory(visit, pull, earlier, attempt)
                add(Text.Story({ text = words, claims = claims, records = { pull }, title = Text.Written(pull.name),
                    at = pull.confirmedAt, priority = 57, relatedAt = attempt,
                    relatedAvailable = function()
                        return ns.history.instances[earlier.id] == earlier and ns.history.instances[visit.id] == visit
                    end,
                    relatedLabel = Fmt(L["Read the earlier attempt on %s"],
                        ns.UI.Format.DayMonth(earlier.startedAt, visit.startedAt)) }))
            end
        end
    end })
