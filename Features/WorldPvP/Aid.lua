local _, ns = ...
local WorldPvP = ns.WorldPvP

local function Zone(map)
    if type(map) == "number" then return ns.ZoneOf(map) or map end
end

-- A heal, absorb or dispel may be attributed to the same combat window
-- only when both sides agree on the native meter session and its scope.
-- This does not say which opponent's damage the aid addressed.
function WorldPvP.EncounterAid(record, owner, index)
    local started, ended, session = record.combatStartedAt, record.combatEndedAt, record.meterSession
    local zone = Zone(record.mapID)
    if not (zone and ns.SafeGUID(owner) and type(session) == "number"
        and type(started) == "number" and type(ended) == "number" and started <= ended) then return end

    local witnesses = ns.Witnesses
    local best
    for _, witness in ipairs(index or {}) do
        local row, guid = witness.row, ns.SafeGUID(witness.guid)
        local context = row and row.context
        if guid and guid ~= record.guid and guid ~= owner and witness.t == ended and row and row.time == ended
            and row.me == owner and (row.type == witnesses.AID or row.type == witnesses.HELPED)
            and Zone(row.mapID) == zone and witnesses.Proven(context)
            and context.method == "meter" and context.meterSession == session
            and context.started == started and context.ended == ended
            and type(context.amount) == "number" and context.amount > 0 and context.amount < math.huge
            and (not best or guid < best.guid) then
            best = witness
        end
    end
    return best
end

function WorldPvP.AidContact(entry, witness)
    if not entry.combatAid or not entry[WorldPvP.contacts] then return end
    local exact = { witness }
    for _, record in ipairs(entry[WorldPvP.contacts]) do
        if WorldPvP.EncounterAid(record, entry.me or ns.ownGUID, exact) then return record end
    end
end
