-- SPDX-License-Identifier: GPL-3.0-or-later
-- Only ordinary, individually confirmed harvests. Exceptional gathering keeps
-- the mature encounter/recovery/competition writer in Text.lua.
local _, ns = ...
local M, L = ns.CompositionalMeaning, ns.L
M.English.Register("gather.mine", { past = L["mined %s"], ing = L["mining %s"] })
M.English.Register("gather.pick", { past = L["picked %s"], ing = L["picking %s"] })
-- A skinning subject may be a proper creature name; without noun-class/rank
-- information, retain the established domain wording rather than guess an article.
local verbs = { mining = "gather.mine", herbalism = "gather.pick" }
local fields = { "diaryRecordID", "t", "gatheredAt", "skill", "outcome", "subject", "mapID", "subZone", "zone",
    "yield", "encounter", "recovery", "duringCombat", "me", "site", "firstBeast", "leftBehind", "contests" }
M.Register("gathering", function(beat, scope)
    if not beat.backgroundGathering or not beat.routineActivity or #(beat.records or {}) ~= 1
        or #(beat.evidence or {}) > 0 or #(beat.sources or {}) > 0 or #(beat.claims or {}) > 0 then return end
    local r = beat.records[1]
    if not r.diaryRecordID or not verbs[r.skill] or r.outcome ~= "gathered" or r.encounter or r.recovery
        or r.duringCombat or r.firstBeast or r.leftBehind or r.contests or r.returns
        or type(r.subject) ~= "string" or r.subject == "" or not r.site then return end
    for _, item in ipairs(r.yield or {}) do
        if item.first or (ns.Gathering and ns.Gathering.NotableYield and ns.Gathering.NotableYield(r, item)) then return end
    end
    return { { id = "gather:" .. r.diaryRecordID, predicate = "gathering.harvested", verb = verbs[r.skill],
        actor = r.me or scope.owner, startAt = r.t, at = r.gatheredAt, knowledgeAt = r.observedAt,
        object = { id = r.skill .. ":" .. r.subject, label = r.subject, mode = r.skill == "mining" and "indefinite" or nil },
        aggregate = r.skill == "herbalism" and "set" or nil, role = "background", salience = 20,
        location = r, sources = { { record = r, fields = fields } }, arguments = { skill = r.skill } } }
end)
