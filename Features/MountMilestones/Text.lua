local _, ns = ...
local Mounts = ns.MountMilestones
local Text = ns.UI.JourneyText
local L, Fmt = ns.L, ns.Fmt
local Narrative = Text.Narrative
local RIDING_SCENES = {
    ["learn learn"] = L["%1$s, I learned %2$s and %3$s.##riding scene"],
    ["learn ride"] = L["%1$s, I learned %2$s and rode %3$s.##riding scene"],
    ["ride learn"] = L["%1$s, I rode %2$s and learned %3$s.##riding scene"],
    ["learn learn ride"] = L["%1$s, I learned %2$s and %3$s, then rode %4$s.##riding scene"],
    ["learn ride learn"] = L["%1$s, I learned %2$s, rode %3$s and learned %4$s.##riding scene"],
    ["ride learn learn"] = L["%1$s, I rode %2$s, then learned %3$s and %4$s.##riding scene"],
}

local function RidingTogether(group)
    local kinds, names, claims = {}, {}, {}
    for i, beat in ipairs(group) do kinds[i], names[i] = beat.records[1].kind, beat.title end
    local template = RIDING_SCENES[table.concat(kinds, " ")]
    if not template then
        local lines = {}
        for i, beat in ipairs(group) do
            lines[i] = beat.text
            for _, claim in ipairs(beat.claims) do claims[#claims + 1] = claim end
        end
        return table.concat(lines, " "), claims
    end
    local words = Text.Capital(Fmt(template, group[1].ridingPlace, unpack(names)))
    local unit = {}
    for _, beat in ipairs(group) do
        local claim = beat.claims[1]
        claims[#claims + 1] = Narrative.Claim(claim.predicate, claim.form, claim.at, words, claim.sources, claim.arguments, unit)
    end
    return words, claims
end

Text.RegisterLines("mount-milestones", { at = 63, lines = function() end,
    episodes = Text.RecordEpisodes(Mounts.list, 57, function(record, entry)
        local name = Text.Written(record.name)
        if name == "" then return end

        local place = record.kind ~= "collect" and Narrative.Place(record)
        local words, predicate, fields
        if record.kind == "learn" then
            words = place and Fmt(L["I learned %1$s %2$s.##zone"], name, place) or Fmt(L["I learned %s."], name)
            predicate, fields = "riding.learned", { "t", "kind", "spellID", "name", "mapID", "subZone", "zone" }
        elseif record.kind == "collect" then
            words = Fmt(L["%s was the first mount in my collection."], name)
            predicate, fields = "riding.first-collection-mount", { "t", "kind", "mountID", "name" }
        elseif record.kind == "ride" then
            local zone, landmark = Text.MapName(record.mapID), record.subZone
            if landmark and landmark ~= "" and landmark ~= zone then
                local capital, city = ns.CapitalMap(record.mapID, landmark, zone)
                local template = capital and L["I rode %1$s in %2$s."] or L["I rode %1$s at %2$s."]
                words = Fmt(template, name, Text.Written(city or landmark))
            elseif zone and zone ~= "" then
                words = Fmt(L["I rode %1$s in %2$s."], name, Text.Written(zone))
            else
                words = Fmt(L["I rode %s."], name)
            end
            predicate, fields = "riding.observed", { "t", "kind", "mountID", "name", "mapID", "subZone", "zone" }
        else
            return
        end

        local beat = { text = words, title = name, claims = {
            Narrative.Claim(predicate, record.kind, record.t, words, { { record = record, fields = fields } }),
        } }
        if record.mapID and place then
            beat.ridingPlace, beat.compose = place, RidingTogether
            beat.join = function(previous, following)
                local a, b = previous.records[1], following.records[1]
                return previous.ridingPlace == following.ridingPlace and a.mapID == b.mapID and a.subZone == b.subZone
                    and a.t < b.t and b.t - a.t <= 90 and not (previous.manuallyChosen or following.manuallyChosen)
                    and #ns.JournalMemories.EncounterNotes(entry.me or ns.ownGUID, a.t, b.t + 1) == 0
            end
        end
        return beat
    end),
})
