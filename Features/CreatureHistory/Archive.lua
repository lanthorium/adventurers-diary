-- Import dated evidence the diary already kept. Session rare kills can be
-- copied to several participants. Dungeon loot tables and rolls say nothing
-- about the corpse that actually dropped an item.
local addonName, ns = ...
local History = ns.CreatureHistory

local function Seed()
    if ns.dbReadOnly or ns.history.creatureHistory.seeded then return end
    for owner, route in pairs(ns.history.journey) do
        for _, death in ipairs(ns.Deaths.History(owner)) do
            if death.npcID then
                History.Record({ npcID = death.npcID, name = death.name }, {
                    kind = "death", time = death.t, mapID = death.mapID, zone = death.zone, me = owner,
                    subZone = death.subZone, visitID = death.visitID,
                    encounter = ("death:%s:%s"):format(owner, death.id),
                }, true)
            end
        end
        for i, rare in ipairs(ns.Journey.List(route, "ownRares")) do
            if rare.npcID then
                History.Record({ npcID = rare.npcID, name = rare.name, rank = rare.kind }, {
                    kind = "kill", time = rare.t, mapID = rare.mapID, me = owner,
                    encounter = ("rare:%s:%d"):format(owner, i),
                }, true)
            end
        end
    end
    for _, session in ipairs(ns.Sessions.All()) do
        local seen = {}
        for _, participant in pairs(session.participants or {}) do
            for _, rare in ipairs(participant.rares or {}) do
                if rare.npcID and type(rare.time) == "number" then
                    local key = ("session:%s:%s:%s"):format(session.id, rare.npcID, rare.time)
                    if not seen[key] then
                        seen[key] = true
                        History.Record({ npcID = rare.npcID, name = rare.name, rank = rare.kind },
                            { kind = "kill", time = rare.time, encounter = key, me = session.me }, true)
                    end
                end
            end
        end
    end
    for _, visit in ipairs(ns.Instances.All()) do
        for i, pull in ipairs(visit.pulls or {}) do History.Pull(visit, pull, i, nil, nil, true) end
    end
    for owner, route in pairs(ns.history.journey) do
        for _, fight in ipairs(ns.CloseCalls.List(route)) do History.Fight(fight, true, nil, owner) end
    end
    ns.history.creatureHistory.seeded = true
    ns.Fire("SD_CREATURE_HISTORY_CHANGED")
end

-- The existing stores prune at login. Read their individual records first.
ns.On("ADDON_LOADED", function(_, name)
    if name == addonName then Seed() end
end)
