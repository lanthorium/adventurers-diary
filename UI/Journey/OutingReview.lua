-- The outing map keeps its overview until a visit or a moment is chosen.
local _, ns = ...
local Diary, Pad, Format = ns.UI.YourDiary, ns.UI.Pad, ns.UI.Format
local Route, Style, L, Fmt = Diary.RouteMap, ns.Style, ns.L, ns.Fmt

local titles = {
    road = L["Start of this road"], ["road-end"] = L["End of this road"],
    stop = L["Stop"], dungeon = L["Dungeon visit"],
    ["flight-depart"] = L["Flight departure"], ["flight-arrive"] = L["Flight arrival"],
    ["boat-depart"] = L["Boat departure"], ["boat-arrive"] = L["Boat arrival"],
}

local function Steps(page)
    local route = page.routeMap
    local visit = route.visits[route.index]
    local fromChapter = route.reviewFromChapter or not visit
    local outing = fromChapter and not (route.chapterOnly or route.phase) and route.day and route.day.outings[page.piece or 1]
    return Route.ReviewSteps(route.visits, route.index, outing or nil)
end

local function Current(page)
    local route = page.routeMap
    if not route then return end
    local steps = Steps(page)
    if route.reviewKey then
        for i, step in ipairs(steps) do
            if step.key == route.reviewKey then return step, i end
        end
        route.reviewKey = nil
    end
end

function Diary.StepRouteReview(delta)
    local page = Diary.page
    if not (page and page.routeMap) then return false end
    local _, index = Current(page)
    local step = Steps(page)[(index or 0) + delta]
    if not step then return false end
    return Diary.SelectRouteStep(step)
end

-- A map pin can also be chosen directly from the itinerary.
function Route.ReviewKeyForMoment(page, moment)
    for _, step in ipairs(Steps(page)) do
        if step.moment == moment then return step.key end
    end
end

local function Keyboard(frame, key)
    if InCombatLockdown and InCombatLockdown() then return end
    local active = not Pad.Input.Active() and Pad.Top() == Pad.Scope("yourdiary")
        and not (GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus())
        and not (IsControlKeyDown() or IsAltKeyDown() or IsShiftKeyDown())
    local used = false
    if active then
        if key == "RIGHT" or key == "LEFT" then
            used = Diary.StepRouteReview(key == "RIGHT" and 1 or -1)
        elseif key == "ENTER" or key == "NUMPADENTER" then
            if frame.source:IsShown() then used = Diary.OpenRouteReviewDestination(Diary.page, frame.step)
            elseif frame.start:IsShown() then frame.start:Click(); used = true end
        end
    end
    frame:SetPropagateKeyboardInput(not used)
end

local function EnableKeyboard(frame)
    local enabled = frame:IsVisible() and not (InCombatLockdown and InCombatLockdown())
    frame:EnableKeyboard(enabled)
    if enabled then frame:SetPropagateKeyboardInput(true) end
end

local function New(page)
    local frame = CreateFrame("Frame", nil, page.right)
    frame:SetWidth(ns.UI.Journal.BOOK.RIGHT_W - 2 * Diary.FOOT.inset)
    frame.summary = Style.Text(frame, Style.FONT.strong)
    frame.summary:SetPoint("TOPLEFT")
    frame.summary:SetWidth(frame:GetWidth())
    frame.summary:SetJustifyH("LEFT")
    frame.summary:SetWordWrap(true)
    local function Link(label, run, point)
        local link = Style.Link(frame, Style.FONT.body, run)
        link:SetText(label)
        link:SetPoint(point, frame, point)
        return link
    end
    frame.start = Link(L["Review outing"], function()
        if frame.step then Diary.FitOuting() else Diary.StepRouteReview(1) end
    end, "BOTTOMLEFT")
    frame.previous = Link(L["Previous moment"], function() Diary.StepRouteReview(-1) end, "BOTTOMLEFT")
    frame.next = Link(L["Next moment"], function() Diary.StepRouteReview(1) end, "BOTTOMRIGHT")
    frame.source = Link(L["Read diary passage"], function()
        Diary.OpenRouteReviewDestination(page, frame.step)
    end, "BOTTOM")
    frame:SetScript("OnKeyDown", Keyboard)
    local function CombatChanged() EnableKeyboard(frame) end
    ns.On("PLAYER_REGEN_DISABLED", CombatChanged)
    ns.On("PLAYER_REGEN_ENABLED", CombatChanged)
    page.routeReview = frame
    return frame
end

function Route.ShowReview(page)
    local steps = Steps(page)
    if #steps == 0 then return end
    local frame = page.routeReview or New(page)
    local step, index = Current(page)
    frame.step = step
    frame.start:SetText(step and L["Back to the map"] or L["Review outing"])
    frame.start:SetShown(not step or #steps == 1)
    frame.previous:SetShown(index ~= nil and index > 1)
    frame.next:SetShown(index ~= nil and index < #steps)
    frame.source:SetShown(not not (step and Diary.RouteReviewDestination(page, step)))
    frame.summary:SetShown(step ~= nil)
    local height = math.max(frame.start:GetHeight(), frame.next:GetHeight(), frame.source:GetHeight()) + 4
    if step then
        local title = step.moment and Route.MomentTitle(step.moment, page) or nil
        title = title or step.title or titles[step.kind] or L["Recorded moment"]
        local time = Format.At(step.t, page.now)
        if step.to and step.to > step.t then
            local ending = ns.DayStart(step.to) == ns.DayStart(step.t) and Format.Clock(step.to) or Format.At(step.to, page.now)
            time = Fmt(L["%1$s – %2$s"], time, ending)
        end
        local label = Fmt(L["%1$s, %2$s"], time, title)
        if #steps > 1 then label = Fmt(L["%1$d of %2$d — %3$s"], index, #steps, label) end
        if not step.x then label = label .. "\n" .. L["Location not recorded."]
        elseif step.gap then label = label .. "\n" .. L["The road before this point wasn't recorded."] end
        frame.summary:ClearAllPoints()
        if step.x then
            frame.summary:SetPoint("TOPLEFT")
            frame.summary:SetJustifyH("LEFT")
        else
            frame.summary:SetPoint("CENTER", page.right, "CENTER", 0, 20)
            frame.summary:SetJustifyH("CENTER")
        end
        frame.summary:SetText(label)
        if step.x then height = height + math.ceil(frame.summary:GetStringHeight()) + 5 end
    end
    frame:SetHeight(height)
    frame:Show()
    EnableKeyboard(frame)
    return step
end
