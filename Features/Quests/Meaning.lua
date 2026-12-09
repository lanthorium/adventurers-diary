-- SPDX-License-Identifier: GPL-3.0-or-later
-- A plain, confirmed hand-in only. This does not reinterpret quest instructions
-- as actions, or replace a linked chain, recipient, reward or authored passage.
local _, ns = ...
local M, L = ns.CompositionalMeaning, ns.L
local forms = { ["hand-in-at-recorded-place"] = true, ["recorded-quest-state"] = true,
    ["recorded-quest-milestone"] = true }
M.English.Register("quest.turn-in", { past = L["turned in %s"], ing = L["turning in %s"] })
M.Register("quest-hand-in", function(beat, scope)
    local q, claims = beat.quest, beat.claims
    if not q or not q.turnedIn or not q.handIn or q.recipient or q.reward or q.earlierStep or q.observedDelivery
        or q.finale or q.share or q.afterProgress or q.acceptanceDetail or beat.sharedOutcome or beat.questClimax
        or not claims or #claims ~= 1 or claims[1].predicate ~= "quest.turned-in"
        or not forms[claims[1].form] or #(claims[1].sources or {}) ~= 1 or #(beat.records or {}) ~= 1
        or #(beat.sources or {}) > 0 or #(beat.evidence or {}) > 0 then return end
    local r = q.handIn
    if r ~= beat.records[1] or claims[1].sources[1].record ~= r or not r.questID or not r.cycle
        or r.state ~= "turnedIn" or r.retryCount or r.handInNpcID or r.handInNpcName
        or q.companion or q.startedEarlier or q.witnesses or q.singleWitness
        or type(r.title) ~= "string" or r.title == "" or not r.diaryRecordID then return end
    return { { id = "quest:" .. r.questID .. ":" .. r.cycle .. ":hand-in", predicate = "quest.turned-in", verb = "quest.turn-in",
        actor = r.me or scope.owner, startAt = r.t, at = r.t, knowledgeAt = r.observedAt,
        object = { id = "quest:" .. r.questID .. ":" .. r.cycle, label = r.title, mode = "quote" },
        aggregate = "set", role = "outcome", salience = 50, location = r,
        sources = { { record = r, fields = { "diaryRecordID", "questID", "cycle", "state", "title", "t", "mapID", "subZone", "me" } } },
        arguments = { quest = r.questID, cycle = r.cycle } } }
end)
