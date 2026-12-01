local _, ns = ...
local Memory, Fmt, L = ns.Memorable, ns.Fmt, ns.L
local Caps = ns.ProfessionCaps

Memory.Register("profession-cap", {
    resolve = function(owner, ref)
        for _, cap in ipairs(Caps.List(ns.Journey.For(owner))) do
            if cap.memorableID == ref.recordID and cap.skillLine == ref.skillLine and cap.rank == 300 and cap.name then
                return { title = Fmt(L["Mastery in %1$s"], cap.name),
                    context = L["Skill reached 300"], level = cap.level, permanent = true,
                    record = cap, recordedAt = cap.t, mapID = cap.mapID }
            end
        end
    end,
    qualify = function(_, ref)
        return { key = ref.skillLine .. ":300", family = "permanent", ttl = 300 }
    end,
})

function Caps.FinalizeMastery(journey, cap, skill)
    if cap.rank ~= 300 or skill.max ~= 300 or not cap.name then return end
    for _, earlier in ipairs(Caps.List(journey)) do
        if earlier == cap then break end
        if earlier.skillLine == cap.skillLine and earlier.rank == 300 then return end
    end
    cap.memorableID = Memory.NewRecordID(ns.ownGUID)
    Memory.Commit("profession-cap", {
        ownerGUID = ns.ownGUID, ref = { skillLine = cap.skillLine, recordID = cap.memorableID },
        occurredAt = cap.t, live = true, record = cap,
    })
end
