local _, ns = ...
local Memory, L = ns.Memorable, ns.L
local Finales = ns.QuestFinales

-- Equivalent faction, class and branching finales in the curated catalog
-- share one notification identity. Their saved quest IDs stay intact.
local canonical = {
    [59] = 46, [214] = 166, [1788] = 1785, [2968] = 2964, [4281] = 4267,
    [4511] = 4510, [5238] = 5237, [5511] = 5505, [6382] = 873, [7497] = 7493,
    [7648] = 7647,
}
for questID = 9000, 9014 do canonical[questID] = 8999 end

Memory.Register("quest-finale", {
    resolve = function(owner, ref)
        for _, finale in ipairs(Finales.List(ns.Journey.For(owner))) do
            if finale.questID == ref.questID and finale.t == ref.t and finale.started and finale.started.t <= finale.t then
                return { title = L["A chapter comes to a close"], context = finale.title, level = finale.level,
                    record = finale, recordedAt = finale.t, mapID = finale.mapID }
            end
        end
    end,
    qualify = function(owner, ref)
        local key = canonical[ref.questID] or ref.questID
        for _, earlier in ipairs(Finales.List(ns.Journey.For(owner))) do
            if earlier.questID ~= ref.questID and (canonical[earlier.questID] or earlier.questID) == key
                and earlier.t <= ref.t and earlier.started and earlier.started.t <= earlier.t then return end
        end
        return { key = tostring(key), family = "chapter", ttl = 180 }
    end,
})

function Finales.FinalizeChapter(finale)
    if not finale.started then return end
    Memory.Commit("quest-finale", {
        ownerGUID = ns.ownGUID, ref = { questID = finale.questID, t = finale.t },
        occurredAt = finale.t, live = true, record = finale,
    })
end
