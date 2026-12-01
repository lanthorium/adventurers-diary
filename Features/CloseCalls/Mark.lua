-- A close call's mark on Your Diary's plates (Plate.RegisterMark,
-- UI/Journey/Plate.lua), drawn on every plate and the full zone page
-- through the plate's kit.

local addonName, ns = ...

local CloseCalls = ns.CloseCalls
local Plates, L, Fmt = ns.UI.JourneyPlate, ns.L, ns.Fmt

-- A close call (JRN-25): the death's cross drawn in outline and never
-- filled in, the cross you nearly got. Ink round paper, as the hollow
-- lozenge of a first sighting is: a `stem` `w` wide and `h` tall, its middle
-- `y` below the mark's, and a `bar` `w` wide, its middle `y` off it, each
-- `line` px of ink round its paper. A little bigger than the death's solid
-- cross (8 px), so its paper reads at the book's size, but no heavier: the
-- death stays the darker mark. On a `dot` of paper, as the death's is.
-- (11 Oct, a rasterised render: at 12.4 px with 1.25 px of ink it
-- outweighed the death beside it.)
local CLOSE = { stem = { w = 3.8, h = 11, y = 0.5 }, bar = { w = 8.2, y = -1.9 }, line = 1.1, dot = 14 }
CloseCalls.MARK = CLOSE

-- Third of the registered marks (order 30, after the finales' 10 and the
-- caps' 20, before the luck's 40). No halo of the plate's: it lies on its
-- own dot of paper, as the death's cross does (kit.halo). Its marks are
-- kept (plate.closeMarks) for the creature that nearly got you, its card
-- in the margin: chosen with the killer's, after the marks (its pass,
-- Card.lua: plate.foe, or a witness's), so not here.
Plates.RegisterMark("close", {
    order = 30, cap = 20, count = "closeCalls",
    radius = CLOSE.stem.h / 2 + 1, halo = false, hover = CLOSE.dot,
    tip = function(m, now) return CloseCalls.Tip(m.call, now) end,
    -- Those on one spot told together (Text.lua's Tips).
    tips = function(list, now)
        local calls = {}
        for i, m in ipairs(list) do calls[i] = m.call end
        return CloseCalls.Tips(calls, now)
    end,
    keep = "closeMarks",
    -- The cross in ink, then its paper inside, so the outline runs round
    -- the crossing unbroken.
    draw = function(kit, x, y)
        local S, B, t = CLOSE.stem, CLOSE.bar, CLOSE.line
        local P, INK_STRONG = kit.P, kit.INK_STRONG
        kit.Cartouche(x, y, CLOSE.dot)
        kit.Box(kit.ink, x, y + S.y, S.w, S.h, INK_STRONG, 1)
        kit.Box(kit.ink, x, y + B.y, B.w, S.w, INK_STRONG, 1)
        kit.Box(kit.inner, x, y + S.y, S.w - 2 * t, S.h - 2 * t, P, 1)
        kit.Box(kit.inner, x, y + B.y, B.w - 2 * t, S.w - 2 * t, P, 1)
    end,
})

-- An observed fight is a Day map annotation. Give it separate ink from a
-- close call, which only appears after the player confirms it.
local function FightLabel(call, now)
    local when = Fmt(L["%1$s at %2$s"], ns.UI.Format.DayLabel(call.t, now), date("%H:%M:%S", call.t))
    if call.observedFight and call.name and call.name ~= "" then
        return Fmt(L["%1$s, %2$s"], call.name, when)
    end
    return when
end

local function MarkFight(call)
    ns.UI.YourDiary.CardSheet.Confirm("close", call, L["Mark as Close Call"])
end

-- Several fights near each other share an ink mark. Offer the same explicit
-- choice to mouse and pad so the action always goes to the intended fight.
local function ChooseFight(list)
    if #list == 1 then return MarkFight(list[1].call) end
    local function Generate(_, root)
        root:CreateTitle(L["Mark as Close Call"])
        for _, moment in ipairs(list) do
            local call = moment.call
            root:CreateButton(FightLabel(call), function() MarkFight(call) end)
        end
    end
    local book = ns.UI.JournalFrame()
    if ns.UI.Pad.Input.Active() then
        ns.UI.Pad.Menu.Open(book, Generate)
    else
        MenuUtil.CreateContextMenu(book, Generate)
    end
end

Plates.RegisterMark("fightcontext", {
    order = 77.6, cap = 12, count = "fightContext", radius = 7, hover = 18, halo = 14,
    draw = function(kit, x, y)
        Plates.SHAPE.fight(kit, x, y, 0.78)
    end,
    tips = function(list, now)
        local lines = {}
        for i, moment in ipairs(list) do lines[i] = FightLabel(moment.call, now) end
        return L["Combat"], lines
    end,
    action = function(list, opts)
        local page = ns.UI.YourDiary.page
        if not (opts.route and page and page.daily and page.routeMap) then return nil end
        return { label = L["Mark as Close Call"], hint = L["Click to mark as a close call."],
            press = function() ChooseFight(list) end }
    end,
})
