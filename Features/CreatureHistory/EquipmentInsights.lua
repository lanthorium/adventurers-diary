-- This reading joins a confirmed upgrade to the exact acquired item copy.
-- Wear at two levels supplies observations rather than continuous wear.
local _, ns = ...
local History, L, Fmt = ns.CreatureHistory, ns.L, ns.Fmt

function History.EquipmentInsights(owner, id, encounters, checkpoint)
    local result = { sections = {} }
    if type(id) ~= "number" then return result end
    local corpses = {}
    for _, row in ipairs(encounters) do
        if checkpoint then checkpoint() end
        if row.source and type(row.personalLootSample) == "table" then corpses[row.source] = true end
    end
    if not next(corpses) then return result end
    local j = ns.Journey.For(owner)
    local stories = j and j.gearStories or {}
    local gains, rows = {}, {}
    local bestGain, longest
    for _, upgrade in ipairs(ns.Journey.List(j, "upgrades")) do
        if checkpoint then checkpoint() end
        local story = upgrade.itemGUID and stories[upgrade.itemGUID]
        local source = story and story.origin and story.origin.creatureSource
        local was = upgrade.was and upgrade.was.ilvl
        local ref = ns.History.Ref(upgrade, "upgrades")
        if corpses[source] and type(upgrade.ilvl) == "number" and type(was) == "number"
            and not (upgrade.hidden or upgrade.custom or upgrade.customOf or upgrade.inserted)
            and (not ref or not ns.History.IsErased(owner, ref)) then
            local gain = upgrade.ilvl - was
            if gain > 0 and gain > (gains[upgrade.itemGUID] or 0) then gains[upgrade.itemGUID] = gain end
        end
    end
    for key, story in pairs(stories) do
        if checkpoint then checkpoint() end
        local origin, wear = story.origin, story.wear
        local item = origin and origin.kind == "loot" and corpses[origin.creatureSource]
            and type(origin.link) == "string" and History.LootName(origin.link)
        if item then
            local detail, gain = {}, gains[key]
            if gain then detail[#detail + 1] = Fmt(L["Item level increased by %d"], gain) end
            local first, last = wear and wear.level, story.wearLastLevel
            if first and last and last > first then
                detail[#detail + 1] = Fmt(L["Seen worn at levels %1$d and %2$d"], first, last)
                local span = last - first
                if not longest or span > longest.span or (span == longest.span and key < longest.key) then
                    longest = { item = item, span = span, first = first, last = last, key = key }
                end
            elseif first then
                detail[#detail + 1] = Fmt(L["Seen worn at level %d"], first)
            end
            if gain and (not bestGain or gain > bestGain.gain or (gain == bestGain.gain and key < bestGain.key)) then
                bestGain = { item = item, gain = gain, key = key }
            end
            rows[#rows + 1] = { key = key, title = item, detail = #detail > 0 and table.concat(detail, "\n") or nil }
        end
    end
    if #rows == 0 then return result end
    table.sort(rows, function(a, b)
        local ga, gb = gains[a.key] or 0, gains[b.key] or 0
        if ga ~= gb then return ga > gb end
        if a.title ~= b.title then return a.title < b.title end
        return a.key < b.key
    end)
    result.sections[1] = { key = "creature-equipment", title = L["Equipment from these creatures"], rows = rows }
    if longest and longest.span >= 5 then
        result.line = Fmt(L["I found %1$s on one of these and wore it at levels %2$d and %3$d."],
            longest.item, longest.first, longest.last)
    elseif bestGain then
        result.line = Fmt(L["I found %1$s on one of these. It was %2$d item levels higher than what I wore before."],
            bestGain.item, bestGain.gain)
    end
    return result
end
