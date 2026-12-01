-- A small tool in the plate's ink. Each shape can still be told on flat
-- paper without depending on colour or the texture art available.
local _, ns = ...
local G = ns.Gathering

local function Draw(kit, x, y, skill)
    local ink, colour = kit.ink, kit.INK_STRONG
    if skill == "mining" then
        kit.Stroke(ink, x - 4, y + 5, x + 3, y - 4, 2, colour, 1)
        kit.Stroke(ink, x - 4, y - 5, x + 6, y - 2, 2, colour, 1)
    elseif skill == "herbalism" then
        kit.Stroke(ink, x - 4, y + 5, x + 4, y - 5, 1.5, colour, 1)
        kit.Stroke(ink, x - 5, y - 3, x - 1, y + 1, 3.2, colour, 1)
        kit.Stroke(ink, x + 1, y - 1, x + 6, y - 2, 3.2, colour, 1)
        kit.Dot(ink, x + 4, y - 5, 3.2, colour, 1)
    elseif skill == "skinning" then
        kit.Box(ink, x, y, 7, 7, colour, 1)
        for _, side in ipairs({ -1, 1 }) do
            kit.Stroke(ink, x + 3 * side, y - 2, x + 5.5 * side, y - 5, 2.4, colour, 1)
            kit.Stroke(ink, x + 3 * side, y + 2, x + 5.5 * side, y + 5, 2.4, colour, 1)
        end
    else
        kit.Dot(ink, x, y, 7, colour, 1)
    end
end

-- Deaths and close calls retain their map space. The gathering tool takes
-- a place of its own where those marks, or another gathering, already lie.
ns.UI.JourneyPlate.RegisterMark("gathering", {
    order = 69, cap = 8, count = "gathering", radius = 7, halo = 16, hover = 16,
    tip = function(moment, now) return G.Tip(moment.gather, now) end,
    action = function(list) return G.Card.Action(list) end,
    arg = function(list) return list[1].gather.skill end,
    draw = Draw,
})
