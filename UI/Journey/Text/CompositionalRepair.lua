-- SPDX-License-Identifier: GPL-3.0-or-later
-- Narrow a new-format publication after explicit source erasure. This is not a
-- fresh history search: every surviving claim must match its old field digest.
local _, ns = ...
local M = ns.CompositionalMeaning

function M.ForgetBlock(owner, part, block, erased)
    local Book = ns.PublishedBook
    if not Book or not block.claimsComplete or type(block.claims) ~= "table"
        or #block.claims == 0 or #block.claims > M.limits.assertions
        or not (ns.Locale and ns.Locale.Is("enUS")) then return end
    local resolve, signature = ns.History.Resolver(owner), Book.SourceSignature(owner)
    local facts, stop, refs, seen, byRecord, retainedStories = {}, nil, {}, {}, {}, {}
    local function Keep(ref, record)
        if not seen[ref] then refs[#refs + 1], seen[ref] = ref, true end
        byRecord[record] = ref
    end
    for _, claim in ipairs(block.claims) do
        local a = claim.arguments
        if not a or (a.cmVersion ~= 1 and a.cmVersion ~= 2) or a.owner ~= owner or a.actor ~= owner
            or not M.English.verbs[a.cmVerb] then return end
        if a.cmVersion == 1 and (a.cmRecipientID or a.cmRecipientLabel) then return end
        local removed = false
        for _, binding in ipairs(claim.sources or {}) do if erased(binding.ref) then removed = true; break end end
        if not removed then
            local sources, localStop = {}, nil
            for _, binding in ipairs(claim.sources) do
                if signature(binding.ref, binding) ~= binding.digest then return end
                local source = resolve(binding.ref)
                if not source or not source.record then return end
                local r = source.record
                if r.kind == "stop" and r.mapID == a.map and r.subZone == a.subzone
                    and r.from <= a.cmStart and claim.at < r.to then
                    if localStop or stop and stop ~= r then return end
                    localStop, stop = r, r
                else
                    sources[#sources + 1] = { record = r, ref = binding.ref, fields = binding.fields,
                        collection = binding.collection, match = binding.match }
                end
                Keep(binding.ref, r)
            end
            if not localStop or #sources == 0 then return end
            local fact = { id = a.cmID, predicate = claim.predicate, verb = a.cmVerb, actor = owner,
                startAt = a.cmStart, at = claim.at, object = { id = a.cmObject, label = a.cmLabel, quantity = a.cmQuantity, mode = a.cmMode },
                aggregate = a.cmAggregate, salient = a.cmSalient, salience = a.cmSalience, role = a.cmRole,
                recipient = a.cmVersion == 2 and { id = a.cmRecipientID, label = a.cmRecipientLabel } or nil,
                sources = sources, location = { mapID = a.map, subZone = a.subzone }, arguments = M.Copy(a),
                beat = { id = a.cmBeat } }
            if not M.Valid(fact, { owner = owner, from = part.from, to = part.to, knowledgeAt = part.to }) then return end
            facts[#facts + 1] = fact
            if a.cmBeat then retainedStories[a.cmBeat] = true end
        end
    end
    if #facts == 0 then return {} end
    -- Preserve the order of the certified reading; no sorting by current data.
    for i = 2, #facts do if facts[i].startAt < facts[i - 1].at then return end end
    local plan = M.Plan(facts, stop)
    if not plan then return end
    local text, descriptions = M.Realize(plan, stop)
    local support, people = Book.Dependencies(owner, refs)
    local claims, complete = Book.Claims(owner, text, descriptions, support,
        function(record) return byRecord[record] end, resolve, part.to)
    if not complete then return end
    local stories = {}
    for key, value in pairs(block.stories or {}) do
        if retainedStories[key] then stories[key] = value
        elseif type(key) == "number" and retainedStories[value] then stories[#stories + 1] = value end
    end
    -- Deliberately do not copy arbitrary old metadata: it may name the erased
    -- subject. The publishing core restores the stable block key on replacement.
    return { { text = text, key = block.key, at = facts[1].startAt, support = support,
        people = people, stories = stories, claims = claims, claimsComplete = true,
        route = block.route } }
end
