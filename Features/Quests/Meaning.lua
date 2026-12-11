-- SPDX-License-Identifier: GPL-3.0-or-later
-- Confirmed hand-ins, including a recipient bound to that exact receipt.
-- Quest instructions, chains, rewards and companion roles stay in their writers.
local _, ns = ...
local M, L = ns.CompositionalMeaning, ns.L
local forms = { ["hand-in-at-recorded-place"] = true, ["recorded-quest-state"] = true,
    ["recorded-quest-milestone"] = true, ["hand-in-to-recorded-npc"] = true }
M.English.Register("quest.turn-in", { past = L["turned in %s"], ing = L["turning in %s"] })
M.English.Register("quest.hand-in", { past = L["handed in %1$s to %2$s"],
    ing = L["handing in %1$s to %2$s"], recipient = true })
M.Register("quest-hand-in", function(beat, scope)
    local q, claims = beat.quest, beat.claims
    if not q or not q.turnedIn or not q.handIn or q.reward or q.earlierStep or q.observedDelivery
        or q.finale or q.share or q.afterProgress or q.acceptanceDetail or beat.sharedOutcome or beat.questClimax
        or not claims or #claims ~= 1 or claims[1].predicate ~= "quest.turned-in"
        or not forms[claims[1].form] or #(claims[1].sources or {}) ~= 1 or #(beat.records or {}) ~= 1
        or #(beat.sources or {}) > 0 or #(beat.evidence or {}) > 0 then return end
    local r = q.handIn
    if r ~= beat.records[1] or claims[1].sources[1].record ~= r or not r.questID or not r.cycle
        or r.state ~= "turnedIn" or r.retryCount
        or q.companion or q.startedEarlier or q.witnesses or q.singleWitness
        or type(r.title) ~= "string" or r.title == "" or not r.diaryRecordID then return end
    local fields = { "diaryRecordID", "questID", "cycle", "state", "title", "t", "mapID", "subZone", "me" }
    local recipient
    if q.recipient or r.handInNpcID or r.handInNpcName then
        if not (M.Finite(r.handInNpcID) and r.handInNpcID > 0 and r.handInNpcID % 1 == 0
            and type(r.handInNpcName) == "string" and r.handInNpcName ~= ""
            and q.recipient == ns.UI.JourneyText.Written(r.handInNpcName)) then return end
        local bound = {}
        for _, field in ipairs(claims[1].sources[1].fields or {}) do bound[field] = true end
        if not (bound.handInNpcID and bound.handInNpcName) then return end
        recipient = { id = "npc:" .. r.handInNpcID, label = q.recipient }
        fields[#fields + 1], fields[#fields + 2] = "handInNpcID", "handInNpcName"
    end
    return { { id = "quest:" .. r.questID .. ":" .. r.cycle .. ":hand-in", predicate = "quest.turned-in",
        verb = recipient and "quest.hand-in" or "quest.turn-in", recipient = recipient,
        actor = r.me or scope.owner, startAt = r.t, at = r.t, knowledgeAt = r.observedAt,
        object = { id = "quest:" .. r.questID .. ":" .. r.cycle, label = r.title, mode = "quote" },
        aggregate = "set", role = "outcome", salience = 50, location = r,
        sources = { { record = r, fields = fields } },
        arguments = { quest = r.questID, cycle = r.cycle, npc = recipient and r.handInNpcID or nil } } }
end)
