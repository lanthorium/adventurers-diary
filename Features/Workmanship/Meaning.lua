-- SPDX-License-Identifier: GPL-3.0-or-later
-- Plain receipts only. Exact-copy biographies, first uses, returned fishing,
-- notable catches and linked learning remain in the existing domain writer.
local _, ns = ...
local M, L = ns.CompositionalMeaning, ns.L
M.English.Register("work.make", { past = L["made %s"], ing = L["making %s"], sharedObjects = true })
M.English.Register("work.catch", { past = L["caught %s"], ing = L["catching %s"] })
M.English.Register("work.learn", { past = L["learned %s"], ing = L["learning %s"] })
local kinds = { craft = { "work.make", "work.made" }, fish = { "work.catch", "work.caught" }, learn = { "work.learn", "work.learned" } }
-- Verified against Workmanship/Text.lua's DetailClaim, BatchClaim and
-- LearnedClaim at the pinned revision. Ordinary FishingActivity is deliberately
-- not treated as an exact catch: its existing generic activity writer stays on.
local allowed = {
    craft = { ["recorded-profession-action"] = "work.made", ["recorded-craft-at-place"] = "work.made" },
    fish = { ["recorded-profession-action"] = "work.caught" },
    learn = { ["recorded-profession-action"] = "work.learned", ["recorded-recipe-learning"] = "recipe.learned" },
}
local fields = { "diaryRecordID", "kind", "t", "endedAt", "name", "link", "itemID", "itemGUID", "recipeID", "recipeName",
    "quantity", "quality", "mapID", "subZone", "zone", "me", "first", "firstRecipe", "returned" }
M.Register("workmanship", function(beat, scope)
    if #(beat.records or {}) ~= 1 or #(beat.evidence or {}) > 0 or beat.item then return end
    local r = beat.records[1]
    local kind = kinds[r.kind]
    if not kind or not r.diaryRecordID or r.itemGUID or r.returned or r.first or r.firstRecipe
        or r.fishingContest or r.fishingBest or (r.quality or 0) >= 3 then return end
    -- Do not replace an account whose claims encode more than this receipt.
    local claims, predicate = beat.claims, kind[2]
    if claims and #claims > 0 then
        local claim = claims[1]
        if #claims ~= 1 or allowed[r.kind][claim.form] ~= claim.predicate
            or claim.words ~= beat.text or #(claim.sources or {}) ~= 1
            or claim.sources[1].record ~= r or claim.sources[1].collection then return end
        predicate = claim.predicate
    elseif r.kind ~= "craft" or not beat.routineActivity then
        return
    end
    local title = ns.Workmanship and ns.Workmanship.Title(r, r.kind == "craft")
    local id = r.kind == "learn" and r.recipeID or r.itemID
    if not title or not id then return end
    local quantity = r.kind ~= "learn" and r.quantity or nil
    if r.kind ~= "learn" and not (M.Finite(quantity) and quantity > 0) then return end
    return { { id = "work:" .. r.diaryRecordID, predicate = predicate, verb = kind[1],
        actor = r.me or scope.owner, startAt = r.t, at = r.endedAt or r.t, knowledgeAt = r.observedAt,
        object = { id = r.kind .. ":" .. id, label = title, quantity = quantity },
        aggregate = r.kind == "learn" and "set" or "sum", role = "activity", salience = r.kind == "learn" and 45 or 25,
        location = r, sources = { { record = r, fields = fields } },
        arguments = { item = r.itemID, recipe = r.recipeID, quantity = quantity } } }
end)
