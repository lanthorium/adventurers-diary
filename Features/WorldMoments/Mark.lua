-- A small eye marks where the character was when the moment was recorded.
-- It uses the plate's ordinary spacing, paper halo, and tooltip on both
-- the outing map and the full map. Nearby marks of this kind share a pin.
local _, ns = ...
local WorldMoments, L = ns.WorldMoments, ns.L

local function GroupTip(moments, now)
    if #moments == 1 then return WorldMoments.Tip(moments[1].worldMoment, now) end
    -- A long evening at one spot still has one pin. The itinerary can
    -- name every moment, while the pin leaves space for the map behind it.
    local lines, shown = {}, math.min(#moments, 4)
    for i = 1, shown do lines[i] = WorldMoments.Tip(moments[i].worldMoment, now) end
    local more = #moments - shown
    if more > 0 then lines[#lines + 1] = ns.Plural(more, L["and %d more|and %d more##plural"], more) end
    return L["Moments nearby"], lines
end

ns.UI.JourneyPlate.RegisterMark("worldMoment", {
    order = 79, cap = 12, count = "worldMoments", radius = 7, halo = 16, hover = 18,
    tip = function(moment, now) return WorldMoments.Tip(moment.worldMoment, now) end,
    tips = GroupTip,
    draw = function(kit, x, y)
        local ink, colour = kit.ink, kit.INK_STRONG
        kit.Stroke(ink, x - 6, y, x - 2, y - 3, 1.2, colour, 1)
        kit.Stroke(ink, x - 2, y - 3, x + 2, y - 3, 1.2, colour, 1)
        kit.Stroke(ink, x + 2, y - 3, x + 6, y, 1.2, colour, 1)
        kit.Stroke(ink, x - 6, y, x - 2, y + 3, 1.2, colour, 1)
        kit.Stroke(ink, x - 2, y + 3, x + 2, y + 3, 1.2, colour, 1)
        kit.Stroke(ink, x + 2, y + 3, x + 6, y, 1.2, colour, 1)
        kit.Dot(ink, x, y, 2.8, colour, 1)
    end,
})
