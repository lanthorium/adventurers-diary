-- The Map ribbon follows each day through its recorded zone visits.
local _, ns = ...
local J, Pad, Plate = ns.UI.Journal, ns.UI.Pad, ns.UI.JourneyPlate
local Diary, Format = ns.UI.YourDiary, ns.UI.Format
local Days, Recap, Route = ns.JourneyDays, ns.JourneyRecap, Diary.RouteMap
local Style, L, Fmt = ns.Style, ns.L, ns.Fmt
local Store = ns.Cartography.Store
local CONTENT, FONT = J.CONTENT, Style.FONT
local DATE_TOP, NAV_TOP, RULE_TOP, LIST_TOP = 63, 99, 125, 135
local LIST_W = CONTENT.LEFT_W + ns.UI.SCROLLBAR_WIDTH + 2
local ROW_TEXT = CONTENT.LEFT_W - 10
local RIGHT_H = CONTENT.FOOT - CONTENT.TOP
local FOOT = { inset = 12, bottom = 10, mapGap = 9, statusGap = 5 }
local FOOT_W = CONTENT.RIGHT_W - 2 * FOOT.inset
local HEADING_GAP = 10
local SLOT = {}
for key, value in pairs(Diary.FULL) do SLOT[key] = value end
SLOT.x, SLOT.y, SLOT.w, SLOT.t = 10, 41, CONTENT.RIGHT_W - 20, 0.5

local page

local function Zone(visit)
    return ns.MapName(visit.mapID) or Fmt(L["Map %s"], visit.mapID)
end

local function Visits(entry)
    entry.mapVisits = entry.mapVisits or Route.DayVisits(page.journey, entry, page.ctx)
    return entry.mapVisits
end

local function ActiveVisit()
    return page.visits[page.visitIndex]
end

local function Look()
    local look = page.plate and page.plate:IsShown() and page.plate.look
    return look and look.goal or page.view
end

local SelectVisit
local function MapSlot(separate)
    local hint = page.hint
    hint:SetText(separate or "")
    hint:SetShown(separate ~= nil)
    local top = RIGHT_H - FOOT.bottom - page.fit:GetHeight()
    if separate then top = top - FOOT.statusGap - math.ceil(hint:GetStringHeight()) end
    local height = top - FOOT.mapGap - SLOT.y
    if not page.slot or page.slot.h ~= height then
        page.fit:ClearAllPoints()
        page.fit:SetPoint("TOPLEFT", FOOT.inset, -top)
        page.world:ClearAllPoints()
        page.world:SetPoint("TOP", page.right, "TOP", 0, -top)
        page.read:ClearAllPoints()
        page.read:SetPoint("TOPRIGHT", -FOOT.inset, -top)
        local slot = {}
        for field, value in pairs(SLOT) do slot[field] = value end
        slot.h = height
        page.slot = slot
    end
    return page.slot
end

local function DrawPlate(view, centre)
    local visit = ActiveVisit()
    local count = #page.visits
    local overview = not page.detail and count > 1
        and Route.DrawAdventure(page, page.visits, page.visitIndex, MapSlot(), SelectVisit, page.day)
    local shared = overview or (page.detail and count > 1 and Route.Geography(page.visits, 1, count))
    local separate = count > 1 and not shared and L["These visits have no shared map."] or nil
    local fit = shared and L["Fit day"] or L["Fit visit"]
    if not visit or overview then
        if not visit then
            MapSlot()
            if page.adventure then page.adventure:Hide() end
        end
        if page.plate then page.plate:Hide() end
        page.view = nil
        return overview, fit, separate
    end
    if page.adventure then page.adventure:Hide() end
    local slot = MapSlot(separate)
    if not page.plate then
        page.plate = Plate(page.right, slot)
        page.plate.beforeHide = function(goal) page.view = goal or page.view end
    end
    Diary.DrawRoutePlate(page.plate, visit, slot, view, {
        selected = page.moment, centre = centre, now = page.now, fights = page.fights, witnesses = page.witnesses,
        markAction = function(moments)
            local active = page.moment
            local first
            for _, moment in ipairs(moments) do
                local item = page.momentRows[moment]
                if item then
                    if moment == active then return { press = item.action, key = item.key } end
                    first = first or item
                end
            end
            if first then return { press = first.action, key = first.key } end
        end,
    })
    page.view = nil
    return false, fit, separate
end

local function ChooseDate(index)
    local entry = page.dates[index]
    page.dateIndex, page.day = index, entry and entry.day
    page.visits, page.visitIndex = entry and Visits(entry) or {}, 1
    page.moment, page.view, page.detail = nil, nil, nil
end

local Draw, Browse

local function LayoutHeading(terrainAvailable)
    page.terrain:ForTerrain(terrainAvailable)
    local width = FOOT_W - page.key:GetWidth() - HEADING_GAP
    if page.terrain:IsShown() then width = width - page.terrain:GetWidth() - HEADING_GAP end
    page.zone:SetWidth(width)
end

local function MapKey(link)
    if not ActiveVisit() then return end
    local overview = page.adventure and page.adventure:IsShown()
    local map = overview and page.adventure or page.plate
    local paint = map and map.cartography
    local lines = {}
    local key = Route.Key(page.visits, page.visitIndex, overview, true)
    if key ~= "" then lines[#lines + 1] = key end
    if overview then lines[#lines + 1] = L["Times mark the start of each recorded visit."] end
    if overview and not page.browsing then lines[#lines + 1] = L["The visit list also opens zone maps."] end
    if overview and paint and paint.available then
        local Cartography = ns.UI.Cartography
        lines[#lines + 1] = Fmt(L["Shading shows places from this day (%s)."],
            Cartography.StyleName(Cartography.NativeStyle(Store.Preferred())))
    else
        lines[#lines + 1] = Diary.OutingCaption(paint and paint.available)
    end
    if not Pad.Input.Active() then lines[#lines + 1] = L["Scroll to zoom. Drag to move."] end
    return Style.TipList(link:GetText(), lines)
end

local function ShowDate(index)
    if not page.dates[index] then return end
    local browsing = page.browsing
    if index == page.dateIndex then
        if not browsing then return end
        Browse()
    else
        page.browsing, page.itineraryPos = nil, nil
        ChooseDate(index)
        Style.PlaySound("pageTurn")
        Draw(false)
    end
    local focus = Pad.Scope("journalMap").focus
    if browsing and Pad.pressing and focus then focus:Focus("date", "nav") end
end

SelectVisit = function(index, moment)
    local view = index == page.visitIndex and Look() or nil
    local keep = not page.browsing
    page.browsing, page.itineraryPos = nil, nil
    page.visitIndex, page.moment, page.detail = index, moment, true
    Draw(keep, view, moment ~= nil, moment or ActiveVisit())
end

local function Time(at)
    if date("%Y-%m-%d", at) ~= date("%Y-%m-%d", page.day) then return Format.At(at, page.now) end
    return Format.Clock(at)
end

local function Timed(at, label)
    return Fmt(L["%1$s, %2$s"], Time(at), label)
end

local function OpenReview(outing, step)
    if not (page.book == ns.db and page.owner == ns.ownGUID and page.generation == ns.wipeGeneration) then return end
    local ref = Days.OutingRef(outing)
    local at = step.t
    J.TurnTo("journey")
    local destination = Diary.OutingDestination(at)
    if destination and (ref and destination.outingRef == ref or not ref and destination.start == outing.from)
        and Diary.OpenOutingDestination(destination, true) and Diary.ToggleRouteMap() then
        local route = Diary.page.routeMap
        local own = route.day and route.day.outings[Diary.page.piece]
        local steps = Route.ReviewSteps(route.visits, route.index, not route.chapterOnly and own or nil)
        for _, observed in ipairs(steps) do
            if observed.key == step.key then
                route.reviewFromChapter = true
                Diary.SelectRouteStep(observed)
                return
            end
        end
        Diary.ToggleRouteMap()
    end
    J.TurnTo("map")
    ns.Print(L["This diary entry is no longer available."])
end

local function Rows(target)
    local rows, reveal = {}, nil
    page.momentRows = {}
    local function Add(key, label, indent, current, target, action, prompt)
        local font = indent and FONT.body or FONT.strong
        local width = ROW_TEXT - (indent or 0)
        page.measure:SetFontObject(font)
        page.measure:SetWidth(width)
        page.measure:SetText(label)
        local height = math.ceil(page.measure:GetStringHeight() or 0) + 14
        local item = { key = key, text = label, indent = indent or 0, current = current,
            height = math.max(30, height), font = font, action = action, prompt = prompt }
        rows[#rows + 1] = item
        if target then reveal = #rows end
        return item
    end
    local mapped = {}
    for i, visit in ipairs(page.visits) do
        mapped[visit.outing] = true
        local current = i == page.visitIndex
        local number = #page.visits > 1 and i
        Add(visit.key, Timed(visit.from, Route.VisitLabel(visit, number)), nil, current, visit == target,
            function() SelectVisit(i) end, L["Show this visit"])
        if current then
            local chosen
            for _, step in ipairs(Route.ReviewSteps(page.visits, i)) do
                if step.visitIndex == i then
                    chosen = chosen or step
                    if page.moment and step.moment == page.moment then chosen = step; break end
                end
            end
            if chosen then
                Add(visit.key .. ":review", L["Review outing"], 16, false, false,
                    function() OpenReview(visit.outing, chosen) end, L["Review outing"])
            end
            for k, moment in ipairs(visit.moments) do
                local title = Route.MomentTitle(moment, page)
                if title and title ~= "" then
                    local key = visit.key .. ":moment:" .. k
                    page.momentRows[moment] = Add(key, Timed(moment.t, title), 16, moment == page.moment,
                        moment == target, function() SelectVisit(i, moment) end, L["Show on the map"])
                end
            end
        end
    end
    local day = page.dates[page.dateIndex]
    for i, outing in ipairs(day and day.outings or {}) do
        if not mapped[outing] then
            local first = Route.ReviewSteps(page.visits, 1, outing)[1]
            if first then
                Add("review:" .. i, Timed(first.t, L["Review outing"]), nil, false, false,
                    function() OpenReview(outing, first) end, L["Review outing"])
            end
        end
    end
    if page.browsing then
        rows, reveal = {}, nil
        for i = #page.dates, 1, -1 do
            local entry = page.dates[i]
            Add("day:" .. entry.day, Format.DayLabel(entry.day, page.now), nil, i == page.dateIndex,
                i == page.dateIndex, function() ShowDate(i) end, L["Show this day"])
        end
    end
    return rows, reveal
end

Draw = function(keep, view, centre, reveal)
    local visit = ActiveVisit()
    local hasDate = page.dateIndex ~= nil
    local day = hasDate and Format.DayLabel(page.day, page.now)
    if hasDate then
        page.date:SetText(page.browsing and L["Back to the map"] or day)
        local width = math.min(CONTENT.LEFT_W, page.date.label:GetUnboundedStringWidth() + 2)
        page.date.label:SetWidth(width)
        page.date:SetWidth(width)
        page.rubric:SetText(day)
        page.date:SetHeight(math.max(21, page.date.label:GetStringHeight()))
        page.date:ClearAllPoints()
        page.date:SetPoint("TOPLEFT", CONTENT.LEFT_X, page.browsing and -NAV_TOP or -DATE_TOP)
    end
    page.date:SetShown(hasDate and #page.dates > 1)
    page.rubric:SetShown(hasDate and (#page.dates == 1 or page.browsing))
    page.earlier:SetShown(hasDate and not page.browsing and page.dateIndex > 1)
    page.later:SetShown(hasDate and not page.browsing and page.dateIndex < #page.dates)
    local rows, show = Rows(reveal)
    page.list:SetData(rows, keep)
    if show and (not page.browsing or not keep) then page.list:Reveal(show) end
    if not page.browsing and page.itineraryPos then
        page.list:SetPosition(page.itineraryPos)
        page.itineraryPos = nil
    end

    local overview, fit, separate = DrawPlate(view, centre)
    page.fit:SetText(fit)
    page.separate = separate
    local terrainAvailable = overview and page.adventure.terrainAvailable
        or (not overview and visit and page.plate.outingTerrainAvailable)
    LayoutHeading(terrainAvailable)
    page.zone:SetText(overview and day or visit and Timed(page.moment and page.moment.t or visit.from, Zone(visit)) or "")
    page.zone:SetShown(visit ~= nil)
    page.key:SetShown(visit ~= nil)
    page.fit:SetShown(visit ~= nil)
    page.read:SetShown(visit ~= nil)
    page.world:SetShown(visit ~= nil and ns.UI.OpenMap.Available())
    page.empty:SetShown(visit == nil)
    local empty = L["No route recorded for this day."]
    if not hasDate then
        empty = ns.JourneyCapture.On() and L["Your routes and the moments along them will appear here as you explore."]
            or L["No routes or map moments have been recorded yet."]
    end
    page.empty:SetText(empty)
    Pad.Refresh()
end

local function FitDay(keepView)
    if not page.separate then page.detail, page.moment = nil, nil end
    page.view = nil
    Draw(true)
    if not keepView and page.adventure and page.adventure:IsShown() then page.adventure:Fit() end
end

Browse = function()
    local view = Look()
    if not page.browsing then page.itineraryPos = page.list.pos end
    page.browsing = not page.browsing or nil
    Draw(false, view)
    local focus = Pad.Scope("journalMap").focus
    if Pad.pressing and focus and page.browsing then focus:Focus("day:" .. page.day, "itinerary") end
end

local function Refresh()
    local recap, ctx = Recap.For(ns.ownGUID)
    local journey = ns.Journey.Mine()
    local now = ns.Now()
    local changedBook = page.book ~= ns.db or page.owner ~= ns.ownGUID or page.generation ~= ns.wipeGeneration
        or page.journey ~= journey
    local prior, view = not changedBook and ActiveVisit(), not changedBook and Look()
    if changedBook or recap ~= page.recap then
        local day, moment, detail = page.day, page.moment, page.detail
        page.journey, page.recap, page.ctx = journey, recap, ctx
        page.book, page.owner, page.generation = ns.db, ns.ownGUID, ns.wipeGeneration
        page.fights, page.witnesses = ns.Journey.FightIndex(), ns.Journey.WitnessIndex()
        local index = recap and Days.Build(journey, ctx, recap)
        page.dates = {}
        local selected
        for _, entry in ipairs(index and index.entries or {}) do
            if #entry.outings > 0 then
                page.dates[#page.dates + 1] = entry
                if not changedBook and entry.day == day then selected = #page.dates end
            end
        end
        if not selected then
            for i = #page.dates, 1, -1 do
                if #Visits(page.dates[i]) > 0 then selected = i; break end
            end
        end
        if changedBook or not selected or #page.dates < 2 then page.browsing, page.itineraryPos = nil, nil end
        ChooseDate(selected or (#page.dates > 0 and #page.dates or nil))
        if prior and day == page.day then
            for i, visit in ipairs(page.visits) do
                if visit.mapID == prior.mapID and visit.from == prior.from and visit.outing.from == prior.outing.from then
                    page.visitIndex, page.moment = i, Route.MatchMoment(visit, moment)
                    page.detail = detail
                    break
                end
            end
        end
        if not prior or not ActiveVisit() or ActiveVisit().key ~= prior.key or day ~= page.day then view = nil end
    end
    page.now = now
    Draw(not changedBook, view)
end

local function ReadOuting()
    local visit = ActiveVisit()
    if not visit then return end
    local at = page.moment and page.moment.t or visit.from
    J.TurnTo("journey")
    local destination = Diary.OutingDestination(at, true)
    if destination then Diary.OpenOutingDestination(destination) end
end

local function BuildRow(list)
    local row = CreateFrame("Button", nil, list)
    row.selection = row:CreateTexture(nil, "BACKGROUND")
    row.selection:SetPoint("BOTTOMRIGHT", 0, 1)
    row.selection:SetColorTexture(unpack(Style.SELECTED))
    local hover = row:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(Style.INK[1], Style.INK[2], Style.INK[3], Style.HOVER_ALPHA)
    row.mark = row:CreateTexture(nil, "ARTWORK")
    row.mark:SetSize(2, 16)
    row.mark:SetColorTexture(unpack(Style.RUBRIC))
    row.words = Style.Text(row, FONT.strong)
    row.words:SetJustifyH("LEFT")
    row:SetScript("OnClick", function(self) if self.item then self.item.action() end end)
    return row
end

local function PaintRow(row, item)
    row.item = item
    row.selection:SetPoint("TOPLEFT", item.indent, 0)
    row.selection:SetShown(item.current)
    row.mark:ClearAllPoints()
    row.mark:SetPoint("TOPLEFT", item.indent, -6)
    row.mark:SetShown(item.current)
    row.words:ClearAllPoints()
    row.words:SetPoint("TOPLEFT", item.indent + 8, -6)
    row.words:SetWidth(ROW_TEXT - item.indent)
    row.words:SetFontObject(item.font)
    row.words:SetText(item.text)
    row.words:SetTextColor(unpack(item.current and Style.RUBRIC or Style.INK_STRONG))
end

local function Build(parent)
    local title = Style.Text(parent, FONT.page)
    title:SetPoint("TOPLEFT", CONTENT.LEFT_X, -CONTENT.TOP)
    title:SetText(L["Map"])
    title:Show()
    page = { parent = parent, title = title, dates = {}, visits = {} }
    Store.Subscribe(page, function()
        if ns.UI.JournalShowing("map") then Draw(true, Look()) end
    end)
    page.date = Style.Link(parent, FONT.strong, Browse)
    page.date.label:SetJustifyH("LEFT")
    page.rubric = Style.Text(parent, FONT.strong)
    page.rubric:SetPoint("TOPLEFT", CONTENT.LEFT_X, -DATE_TOP)
    page.rubric:SetWidth(CONTENT.LEFT_W)
    page.rubric:SetJustifyH("LEFT")
    page.earlier = Style.Link(parent, FONT.body, function() ShowDate(page.dateIndex - 1) end)
    page.earlier:SetPoint("TOPLEFT", CONTENT.LEFT_X, -NAV_TOP)
    page.earlier:SetText(L["Previous day"])
    page.later = Style.Link(parent, FONT.body, function() ShowDate(page.dateIndex + 1) end)
    page.later:SetPoint("TOPRIGHT", parent, "TOPLEFT", CONTENT.LEFT_X + CONTENT.LEFT_W - 2, -NAV_TOP)
    page.later:SetText(L["Next day"])
    local rule = Style.Rule(parent, CONTENT.LEFT_W)
    rule:SetPoint("TOPLEFT", CONTENT.LEFT_X, -RULE_TOP)
    local height = CONTENT.FOOT - LIST_TOP
    page.list = J.List(parent, 29, math.ceil(height / 29) + 2, BuildRow, PaintRow, LIST_W,
        "TOPLEFT", CONTENT.LEFT_X, -LIST_TOP)
    page.list:SetSmooth(height)
    page.measure = Style.Text(parent, FONT.body)
    page.measure:Hide()

    local right = CreateFrame("Frame", nil, parent)
    right:SetPoint("TOPLEFT", CONTENT.RIGHT_X, -CONTENT.TOP)
    right:SetSize(CONTENT.RIGHT_W, RIGHT_H)
    page.right = right
    page.zone = Style.Text(right, FONT.page)
    page.zone:SetPoint("LEFT", right, "TOPLEFT", FOOT.inset, -21)
    page.zone:SetWidth(FOOT_W)
    page.zone:SetJustifyH("LEFT")
    page.zone:SetMaxLines(1)
    page.key = Style.Link(right, FONT.small, function(self) self:GetScript("OnEnter")(self) end)
    page.key:SetPoint("RIGHT", right, "TOPRIGHT", -FOOT.inset, -21)
    page.key:SetText(L["Map key"])
    local enter, leave = page.key:GetScript("OnEnter"), page.key:GetScript("OnLeave")
    Style.Tooltip(page.key, MapKey, "ANCHOR_BOTTOMLEFT", function(self, over) (over and enter or leave)(self) end)
    page.terrain = Diary.OutingDetailLink(right, nil, function(exploration)
        if not ns.UI.JournalShowing("map") then return end
        local atlas = page.adventure
        if atlas and atlas:IsShown() then
            atlas:RefreshTerrain()
            LayoutHeading(atlas.terrainAvailable)
            Pad.Refresh()
            return
        end
        local view = Look()
        if view and (not exploration or view.f > Plate.FULLZOOM.native) then
            Draw(true, view)
        end
    end)
    page.terrain:SetPoint("RIGHT", page.key, "LEFT", -HEADING_GAP, 0)
    page.fit = Style.Link(right, FONT.body, function() FitDay() end)
    page.world = Style.Link(right, FONT.body, function()
        Route.ShowOnWorldMap("map", page.visits, page.visitIndex, function() return page.visits end, SelectVisit, true)
    end)
    page.world:SetText(L["Show on world map"])
    page.read = Style.Link(right, FONT.strong, ReadOuting)
    page.read:SetText(L["Read this outing"])
    page.hint = Style.Text(right, FONT.faded)
    page.hint:SetPoint("TOPLEFT", page.fit, "BOTTOMLEFT", 0, -FOOT.statusGap)
    page.hint:SetWidth(FOOT_W)
    page.hint:SetWordWrap(true)
    page.empty = Style.Text(right, FONT.body)
    page.empty:SetPoint("CENTER", 0, 42)
    page.empty:SetWidth(CONTENT.RIGHT_W - 112)
    page.empty:SetJustifyH("CENTER")
end

J.RegisterPage("map", {
    order = 15, ribbon = { colour = "teal", label = L["Map"] }, leaf = 2,
    build = Build, refresh = Refresh, title = function() return page.title end,
})

local function RefreshOpen()
    if ns.UI.JournalShowing("map") then Refresh() end
end
ns.On("SD_DIARY_CHANGED", RefreshOpen)
local repairQueued
ns.On("SD_DIARY_VIEW_INVALIDATED", function()
    if repairQueued or not ns.UI.JournalShowing("map") then return end
    local book = ns.db
    repairQueued = true
    ns.After(0, function()
        repairQueued = nil
        if ns.db == book then RefreshOpen() end
    end)
end)

-- Test access to the rendered spread.
function ns.UI.JournalMapPage() return page end

local function RevealRow(item)
    page.list:Reveal(item.index)
    local row = page.list:RowOf(item.index)
    item.frame, item.words = row, row and row.words
end

local scope = {
    layer = 20,
    parent = "journal",
    host = function() return J.journal end,
    active = function() return J.view == "map" end,
}

function scope.build(f)
    local journal = Pad.Scope("journal")
    if journal.held() then
        journal.build(f)
        f:Within("title")
        return
    end
    local visit = ActiveVisit()
    local mapGroup = visit and "marks" or nil
    f:Group("nav", { mode = "list", down = "itinerary", right = mapGroup })
    f:Group("itinerary", { mode = "list", up = "nav", right = mapGroup, reveal = RevealRow })
    local function Link(group, key, link, prompt)
        if link:IsShown() then f:Add(group, { key = key, frame = link, words = link.label, prompt = prompt }) end
    end
    Link("nav", "date", page.date, page.browsing and L["Back to the map"] or L["Choose a date"])
    Link("nav", "earlier", page.earlier, page.earlier:GetText())
    Link("nav", "later", page.later, page.later:GetText())
    for i, item in ipairs(page.list.data) do
        f:Add("itinerary", { key = item.key, index = i, press = item.action, prompt = item.prompt,
            available = function() return true end, enter = function() end, leave = function() end })
    end
    if not visit then return end
    local overview = page.adventure and page.adventure:IsShown()
    local plate = not overview and page.plate
    f:Group("marks", { mode = "spatial", left = "itinerary", up = "mapHeading", down = "actions" })
    f:Group("actions", { mode = "spatial", left = "itinerary", up = "marks" })
    for _, mark in ipairs(plate and plate:Marks() or {}) do
        local frame = mark.frame
        local mx, my = plate:MapAtCard(unpack(frame.padAt))
        if mx and plate:InView(mx, my) then
            local action = frame.action
            f:Add("marks", { key = action and action.key or mark.key, frame = frame,
                press = action and action.press, prompt = action and (action.hint or L["Show on the map"]) })
        end
    end
    local marks = #f.groups.marks.items > 0
    if not marks then
        f.groups.nav.opts.right, f.groups.itinerary.opts.right = "mapHeading", "mapHeading"
        f.groups.actions.opts.up = "mapHeading"
    end
    f:Group("mapHeading", { mode = "spatial", left = "itinerary", down = marks and "marks" or "actions" })
    Link("mapHeading", "terrain", page.terrain, page.terrain:GetText())
    Link("mapHeading", "map-key", page.key, page.key:GetText())
    if overview then
        Route.AdventureFocus(f, page, "itinerary", "actions", L["Show this visit"])
        if f.groups.adventure and #f.groups.adventure.items > 0 then
            f.groups.nav.opts.right, f.groups.itinerary.opts.right = "adventure", "adventure"
            f.groups.actions.opts.up = "adventure"
            f.groups.adventure.opts.up = "mapHeading"
            f.groups.mapHeading.opts.down = "adventure"
        end
    end
    Link("actions", "fit", page.fit, page.fit:GetText())
    Link("actions", "world", page.world, L["Show on world map"])
    Link("actions", "read", page.read, L["Read this outing"])
end

function scope.back()
    if not page.browsing and page.detail and not page.separate then
        if #page.visits > 1 then
            FitDay(true)
            if scope.focus then scope.focus:Focus("adventure:" .. page.visitIndex, "adventure") end
            return true
        end
    end
    if not page.browsing then return false end
    Browse()
    if scope.focus then scope.focus:Focus("date", "nav") end
    return true
end

local function Zoom(delta)
    if page.adventure and page.adventure:IsShown() then
        page.adventure:Zoom(delta)
        return true
    end
    local plate = ActiveVisit() and page.plate
    if not plate then return false end
    plate:ZoomAt(delta)
    return true
end

scope.keys = {
    PADLTRIGGER = function() return Zoom(-1) end,
    PADRTRIGGER = function() return Zoom(1) end,
}
for key in pairs(Pad.DIRS) do
    scope.keys[key] = function()
        local journal = Pad.Scope("journal")
        if not journal.held() then return false end
        journal.keys[key]()
        return true
    end
end

function scope.stick(_, stick, x, y, length, elapsed)
    if not ActiveVisit() or (stick ~= "Right" and stick ~= "Camera") then return false end
    if elapsed > 0 then
        local speed = 330 * length * elapsed
        local map = page.adventure and page.adventure:IsShown() and page.adventure or page.plate
        if map then map:Pan(x * speed, -y * speed) end
    end
    return true
end

function scope.legend()
    local current = scope.focus and scope.focus:Current()
    local prompts = {}
    if current and current.prompt then prompts[1] = { "PAD1", current.prompt, main = true } end
    if page.browsing then prompts[#prompts + 1] = { "PAD2", L["Back to the map"] } end
    if ActiveVisit() then
        prompts[#prompts + 1] = { { "PADLTRIGGER", "PADRTRIGGER" }, L["Zoom the map"] }
        prompts[#prompts + 1] = { "PADRSTICK", L["Move the map"] }
    end
    return prompts
end

Pad.RegisterScope("journalMap", scope)
