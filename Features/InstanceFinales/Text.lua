-- A matching earlier visit is a dated reference. The older account keeps
-- whatever result was actually recorded there.
local _, ns = ...
local Text, L, Fmt = ns.UI.JourneyText, ns.L, ns.Fmt

Text.RegisterLines("earlier-encounter", { at = 74, lines = function() end,
    episodes = function(entry, _, add)
        for _, visit in ipairs(entry.runs or {}) do
            local earlier, pull, attempt = ns.Instances.EarlierUnresolved(visit, entry.from, entry.to)
            if earlier and pull.name then
                add(Text.Story({ text = Fmt(L["I was there when the encounter with %s ended in victory."], Text.Written(pull.name)),
                    at = pull.confirmedAt, priority = 57, relatedAt = attempt,
                    relatedAvailable = function()
                        return ns.history.instances[earlier.id] == earlier and ns.history.instances[visit.id] == visit
                    end,
                    relatedLabel = Fmt(L["Read the earlier attempt on %s"],
                        ns.UI.Format.DayMonth(earlier.startedAt, visit.startedAt)) }))
            end
        end
    end })
