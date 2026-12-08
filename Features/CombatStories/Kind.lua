local _, ns = ...
local Journey = ns.Journey
local Stories = {}
ns.CombatStories = Stories

local LIST = "combatEncounters"

-- Keep the encounter's other facts when an actor is forgotten. The aid
-- clause names both participants, so removing either removes that clause.
local function Remove(j, discard, discardCaster)
    for _, encounter in ipairs(Journey.List(j, LIST)) do
        local aids = encounter.aids or {}
        for i = #aids, 1, -1 do
            local fact = aids[i]
            if discard(fact, encounter) then table.remove(aids, i) end
        end
        local uses = encounter.spellUses
        if uses then
            for actor in pairs(uses) do
                if discardCaster(actor, encounter) then uses[actor] = nil end
            end
            if not next(uses) then
                encounter.spellUses, encounter.spellUsesCapped = nil, nil
            end
        end
    end
end

Journey.RegisterList(LIST, {
    retain = true,
    forget = function(j, guid)
        Remove(j, function(fact) return not guid or fact.actor == guid or fact.recipient == guid end,
            function(actor) return not guid or actor == guid end)
    end,
    prune = function(j, now)
        local cutoff = ns.Cutoff(now)
        Remove(j, function(fact, encounter)
            return encounter.t < cutoff and
                ((fact.actor and not ns.Diary.IsDiary(fact.actor)) or
                    (fact.recipient and not ns.Diary.IsDiary(fact.recipient)))
        end, function(actor, encounter)
            return actor ~= "player" and encounter.t < cutoff and not ns.Diary.IsDiary(actor)
        end)
    end,
})

function Stories.List(j) return Journey.List(j, LIST) end

function Stories.Range(j, from, to) return Journey.Range(j, LIST, from, to) end

-- Several activity records remember the same fight by its observed span.
function Stories.MatchFatalSpan(fights, started, ended, mapID)
    if not (started and ended and mapID) then return end
    local match
    for _, fight in ipairs(fights or {}) do
        if ns.JourneyID(fight.diaryRecordID) and fight.result == "died"
            and fight.mapID == mapID and fight.started == started and fight.ended == ended then
            if match then return end
            match = fight
        end
    end
    return match
end

-- Recipient-specific records can earn the lead by scale, or by a
-- discrete verified action. The maximum is sampled from the client.
function Stories.SubstantialAid(action, amount, maximum)
    if type(amount) ~= "number" or not (amount > 0 and amount < math.huge) then return false end
    if action == "kill" or action == "dispel" then return true end
    return (action == "heal" or action == "absorb") and type(maximum) == "number"
        and maximum > 0 and maximum < math.huge and amount >= maximum / 4
end

function Stories.HasDetails(record)
    return record.spellUses ~= nil or record.combatTotals ~= nil
end

local function SealEvidence(record, fight)
    if fight.spellUses then
        record.spellUses, record.spellUsesCapped = fight.spellUses, fight.spellUsesCapped
    end
    if fight.combatTotals then record.combatTotals = fight.combatTotals end
    if Stories.HasDetails(record) then record.visitID, record.matchID = fight.visitID, fight.matchID end
end

function Stories.Store(fight)
    local record = {
        t = fight.started, started = fight.started, ended = fight.ended, result = fight.result,
        zone = fight.where.zone, subZone = fight.where.subZone, instanceID = fight.where.instanceID,
    }
    if fight.ended then SealEvidence(record, fight) end
    return Journey.Append(fight.journey, LIST, record, fight.where)
end

function Stories.Finish(fight)
    local record = fight.saved
    record.ended, record.result = fight.ended, fight.result
    SealEvidence(record, fight)
    if Stories.HasDetails(record) then Journey.Revise(fight.journey, LIST, record)
    else Journey.Touch() end
end

function Stories.AddAid(record, facts)
    if not facts or #facts == 0 then return end
    local aids = record.aids or {}
    record.aids = aids
    for _, fact in ipairs(facts) do
        if #aids >= 24 then break end
        aids[#aids + 1] = fact
    end
    Journey.Touch()
end

ns.JourneyRecap.RegisterMoment("combat-evidence", {
    order = 22, list = LIST, readingOnly = true, contextOnly = function() return true end,
    readingAnchor = Stories.HasDetails,
})
