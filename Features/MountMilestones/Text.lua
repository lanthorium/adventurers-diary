local _, ns = ...
local Mounts = ns.MountMilestones
local Text = ns.UI.JourneyText
local L, Fmt = ns.L, ns.Fmt

Text.RegisterLines("mount-milestones", { at = 63, lines = function() end,
    episodes = Text.RecordEpisodes(Mounts.list, 57, function(record)
        local name = Text.Written(record.name)
        if name == "" then return end

        local words, predicate, fields
        if record.kind == "learn" then
            words = Fmt(L["I learned %s."], name)
            predicate, fields = "riding.learned", { "t", "kind", "spellID", "name" }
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
            predicate, fields = "riding.observed", { "t", "kind", "mountID", "name", "mapID", "subZone" }
        else
            return
        end

        return { text = words, title = name, claims = {
            Text.Narrative.Claim(predicate, record.kind, record.t, words, { { record = record, fields = fields } }),
        } }
    end),
})
