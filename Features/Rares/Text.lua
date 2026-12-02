-- A named kill in the player's own outing. The event credits the blow
-- but cannot say whether the player received help.
local _, ns = ...
local Text, L, Fmt = ns.UI.JourneyText, ns.L, ns.Fmt

local function Encounter(rare)
    local name = Text.Written(rare.name)
    if name == "" then return end
    local place = Text.Narrative.Place(rare)
    local words = place and Fmt(L["I brought down %1$s %2$s.##zone"], name, place)
        or Fmt(L["I brought down %s."], name)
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
        if #names > 0 then return Fmt(L["I brought down %s."], Text.List(names)) end
    end,
})
