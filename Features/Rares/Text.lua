-- A named kill in the player's own outing. The event credits the blow
-- but cannot say whether the player received help.
local _, ns = ...
local Text, L, Fmt = ns.UI.JourneyText, ns.L, ns.Fmt

local function Encounter(rare)
    local name = Text.Written(rare.name)
    if name == "" then return end
    local template = L["I landed the killing blow on %1$s %2$s.##zone"]
    local place = Text.Narrative.Place(rare, template == "I landed the killing blow on %1$s %2$s.")
    local words = place and Fmt(template, name, place) or Fmt(L["I landed the killing blow on %s."], name)
    local claim = Text.Narrative.Claim("combat.rare-kill", "recorded-personal-rare-kill", rare.t, words, {
        { record = rare, fields = { "t", "name", "npcID", "kind", "mapID", "subZone", "zone" } },
    })
    return words, name, { claim }
end

Text.RegisterLines("own-rare", { at = 72,
    episodes = Text.RecordEpisodes("ownRares", 44, function(rare)
        local words, name, claims = Encounter(rare)
        if words then return { text = words, title = name, claims = claims } end
    end),
    lines = function(entry)
        local rares = entry.ownRares or {}
        if #rares == 1 then
            local words, _, claims = Encounter(rares[1])
            return words, nil, claims
        end
        local names, seen = {}, {}
        for _, rare in ipairs(rares) do
            local name = Text.Written(rare.name)
            if name ~= "" and not seen[name] then
                seen[name] = true
                names[#names + 1] = name
            end
        end
        if #names > 0 then
            return Fmt(#names == 1 and L["I landed the killing blow on %s."] or L["I landed killing blows on %s."], Text.List(names))
        end
    end,
})
