-- SPDX-License-Identifier: GPL-3.0-or-later
local _, ns = ...
local M, L = ns.CompositionalMeaning, ns.L
M.English.Register("level.reach", { past = L["reached level %s"], ing = L["reaching level %s"] })
M.Register("level-milestone", function(beat, scope)
    local m, c = beat.levelMilestone, beat.claims
    if not m or not c or #c ~= 1 or c[1].predicate ~= "character.leveled"
        or c[1].form ~= "recorded-level-milestone" or #c[1].sources ~= 1
        or #(beat.records or {}) ~= 1 or beat.records[1] ~= m.pin then return end
    local r = m.pin
    return { { id = "level:" .. tostring(m.level) .. ":" .. tostring(r.at), predicate = "character.leveled", verb = "level.reach",
        actor = r.me or scope.owner, startAt = r.at, at = r.at, knowledgeAt = r.observedAt,
        object = { id = "level:" .. tostring(m.level), label = tostring(m.level), quantity = m.level, mode = "number" },
        salient = true, role = "development", salience = 65, location = r,
        sources = { { record = r, fields = { "at", "$level", "mapID", "subZone", "me" } } }, arguments = { level = m.level } } }
end)
