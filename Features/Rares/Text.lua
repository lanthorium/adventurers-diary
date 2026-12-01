-- A named kill in the player's own outing. The event credits the blow
-- but cannot say whether the player received help.
local _, ns = ...
local Text = ns.UI.JourneyText

Text.RegisterLines("own-rare", { at = 72,
    episodes = Text.RecordEpisodes("ownRares", 44, function(rare)
        if not rare.name then return end
        local name = Text.Written(rare.name)
        return { text = ns.Fmt(ns.L["I brought down %s."], name), title = name }
    end),
    lines = function(entry)
    local names, seen = {}, {}
    for _, rare in ipairs(entry.ownRares or {}) do
        if not seen[rare.name] then
            seen[rare.name] = true
            names[#names + 1] = Text.Written(rare.name)
        end
    end
    if #names > 0 then return ns.Fmt(ns.L["I brought down %s."], Text.List(names)) end
end })
