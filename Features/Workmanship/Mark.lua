local _, ns = ...
local Work = ns.Workmanship

ns.UI.JourneyPlate.RegisterMark("workmanship", {
    order = 71, cap = 7, count = "workmanship", radius = 7, halo = 16, hover = 16,
    tip = function(moment, now) return Work.Tip(moment.work, now) end,
    tips = Work.Tips,
    action = function(moments)
        local records = {}
        for _, moment in ipairs(moments) do records[#records + 1] = moment.work end
        return ns.Upgrades.Story.Action(records)
    end,
    draw = function(kit, x, y)
        local ink, colour = kit.ink, kit.INK_STRONG
        kit.Box(ink, x, y - 3, 12, 3.5, colour, 1)
        kit.Box(ink, x, y + 0.5, 4.5, 5, colour, 1)
        kit.Box(ink, x, y + 4.5, 9, 2.5, colour, 1)
    end,
})
