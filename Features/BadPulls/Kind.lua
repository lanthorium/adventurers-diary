-- Encounters that grew dangerous after more than one creature engaged,
-- and substantial retreats with a directly observed pursuer.
-- Unit GUIDs are used only to count observations during the fight.
local _, ns = ...
local Pulls, Journey = {}, ns.Journey
ns.BadPulls = Pulls

local LIST = "badPulls"
Journey.RegisterList(LIST, { cap = 120 })

local function Confirmation(j, rec)
    local call = ns.CloseCalls.Match(j, rec.started, rec.t, rec.mapID)
    if call and call.confirmed then return call end
end

function Pulls.Record(j, rec, where)
    if rec.outcome == "observed" and not Pulls.Noteworthy(rec) then
        local count, first = 0, nil
        local list = Pulls.List(j)
        for i, saved in ipairs(list) do
            if saved.outcome == "observed" and not Pulls.Noteworthy(saved) and not Confirmation(j, saved) then
                count, first = count + 1, first or i
            end
        end
        -- Comparatively quiet fights kept for later confirmation cannot
        -- fill the entire story history by themselves.
        if count >= 24 then table.remove(list, first) end
    end
    return Journey.Append(j, LIST, rec, where)
end

function Pulls.Noteworthy(rec)
    return (rec.waves or 0) >= 2 or rec.fear ~= nil
end

function Pulls.List(j)
    return Journey.List(j, LIST)
end

-- A fight with unreadable health can acquire a near-death outcome when
-- the player marks the corresponding fight as a Close Call. The reasons
-- the enemies counted still come from the original observations.
local function Gather(j, a, b, entry)
    for _, rec in ipairs(Pulls.List(j)) do
        if rec.t >= a and rec.t < b then
            if rec.outcome ~= "observed" then
                entry.badPulls[#entry.badPulls + 1] = rec
            else
                local call = Confirmation(j, rec)
                if call then
                    local resolved = { customOf = rec }
                    for key, value in pairs(rec) do resolved[key] = value end
                    resolved.outcome, resolved.confirmed = "survived", true
                    entry.badPulls[#entry.badPulls + 1] = resolved
                elseif Pulls.Noteworthy(rec) then
                    entry.badPulls[#entry.badPulls + 1] = rec
                end
            end
        end
    end
end

ns.JourneyRecap.RegisterMoment("bad-pull", {
    order = 23, list = LIST, entry = LIST, readingOnly = true,
    contextOnly = function(rec) return rec.outcome == "observed" and not Pulls.Noteworthy(rec) end,
    gather = Gather,
    searchTerms = function(rec, add)
        add(rec.name)
        add(rec.opponent)
        add(rec.pursuit and rec.pursuit.name)
        add(rec.fear and rec.fear.name)
        for _, condition in ipairs(rec.pursuit and rec.pursuit.conditions or rec.conditions or {}) do
            add(condition.spell)
        end
    end,
})
