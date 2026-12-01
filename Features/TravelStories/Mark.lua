-- Two short bends on the road. Their tooltip and the reading sheet share
-- the same factual account.
local _, ns = ...
local Travel, Plates, L = ns.TravelStories, ns.UI.JourneyPlate, ns.L

local function Road(kit, x, y)
    kit.Stroke(kit.ink, x - 5, y + 5, x - 1, y + 1, 1.6, kit.INK_STRONG, 1)
    kit.Stroke(kit.ink, x - 1, y + 1, x + 2, y + 1, 1.6, kit.INK_STRONG, 1)
    kit.Stroke(kit.ink, x + 2, y + 1, x + 5, y - 5, 1.6, kit.INK_STRONG, 1)
end

Plates.RegisterMark("travel", {
    order = 77, cap = 6, count = "travels", radius = 7, hover = 19, halo = 16,
    draw = Road,
    tip = function(moment, now) return Travel.Tip(moment.travel, now) end,
    action = function(list)
        if not list[1] or not list[1].travel then return nil end
        return { label = L["Read about the road"], hint = L["Click to read about the road."],
            press = function() Travel.Open(list[1].travel) end }
    end,
})

Plates.RegisterMark("travelcombat", {
    order = 77.5, cap = 6, count = "travelCombat", radius = 7, hover = 19, halo = 14, draw = Road,
    tip = function(moment, now) return Travel.Tip(moment.travel, now) end,
})

Plates.RegisterMark("travelnote", {
    order = 78, cap = 8, count = "travelnotes", radius = 7, hover = 19, halo = 16,
    draw = function(kit, x, y)
        if kit.Icon("note", x, y, 14) then return end
        Road(kit, x, y)
        kit.Dot(kit.inner, x + 5.5, y - 5.5, 3.8, kit.INK_STRONG, 1)
    end,
    tip = function(moment)
        local rec = moment.travelnote
        return L["A note on the road"], rec.description and { rec.description } or nil
    end,
    action = function(list)
        if not list[1] or not list[1].travelnote then return nil end
        return { label = L["Read your road note"], hint = L["Click to read your road note."],
            press = function() ns.UI.YourDiary.CardSheet.Edit("travelnote", list[1].travelnote) end }
    end,
})
