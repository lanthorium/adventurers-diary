-- The book's table of contents: the left leaf previews the selected day,
-- the wider leaf browses it. The reader moves only when a chapter opens.
local addonName, ns = ...
local Diary, Journal = ns.UI.YourDiary, ns.UI.Journal
local Data, Format = Diary.ArchiveData, ns.UI.Format
local Style, L, Fmt = ns.Style, ns.L, ns.Fmt
local CalendarTime = time or os.time
local FONT, CONTENT = Style.FONT, Journal.CONTENT
local STAMPS = Style.JOURNAL_ART.calendarStamps or {}
local Archive = {}
Diary.Archive = Archive

local WIDTH, HEIGHT = CONTENT.RIGHT_W, CONTENT.FOOT - CONTENT.TOP
-- Six rows of dates leave a clear line above the tools at the foot.
local GRID_TOP, GRID_STEP = 132, 55
local TODAY_W = 80
local CELL_W = math.floor(WIDTH / 7)
local STAMP_HEIGHT = 33
local YEAR_GAP = 4
local YEAR_W = math.floor((WIDTH - 2 * YEAR_GAP) / 3)
local ROW_H = 38
local DAY_FONT = Style.FontVariant(FONT.reading, 17)
local COUNT_FONT = Style.FontVariant(FONT.reading, 13)
local ROW_TITLE_FONT = Style.FontVariant(FONT.reading, 15)
local ARROW_FONT = Style.FontVariant(FONT.reading, 23)
local EXCERPT_FONT = Style.FontVariant(FONT.reading, 17)
local TITLE_FONT = Style.FontVariant(FONT.readingName, 32)
local RIBBON_FONT = Style.FontVariant(FONT.readingName, 17)
local SUMMARY_FONT = Style.FontVariant(FONT.reading, 14)
local PREVIEW_TOP, PREVIEW_W = 36, CONTENT.LEFT_W
local RIBBON_W, ART_H = 212, math.floor(PREVIEW_W * 170 / 512 + 0.5)
local NAVY, IVORY = { 0.13, 0.23, 0.36 }, { 1, 0.94, 0.81 }
local BRASS, BRASS_EDGE = { 0.76, 0.55, 0.27 }, { 0.31, 0.20, 0.11 }
local INK, FADED, RUBRIC = Style.INK_STRONG, Style.INK_FADED, Style.RUBRIC
local MODES = { "month", "list", "year" }
local MODE_WORDS = { month = L["Month"], list = L["List"], year = L["Year"] }

local function Stamp(year, month, day, hour)
    return CalendarTime({ year = year, month = month, day = day or 1, hour = hour or 12 })
end

local function SameMonth(a, b)
    return a.year == b.year and a.month == b.month
end

local function MonthNumber(when)
    return when.year * 12 + when.month - 1
end

local function MonthBounds(archive)
    local rows = archive.catalog.rows
    local today = MonthNumber(archive.today)
    return math.min(today, MonthNumber(rows[#rows] or archive.today)),
        math.max(today, MonthNumber(rows[1] or archive.today))
end

local function UpdateToday(archive)
    archive.now = ns.Now()
    local clock = date("*t", archive.now)
    local previous = archive.today
    archive.today = { year = clock.year, month = clock.month, dayOfMonth = clock.day,
        day = Stamp(clock.year, clock.month, clock.day, 0) }
    return previous and previous.day ~= archive.today.day
end

local function TodayPicked(archive)
    local state, today = archive.state, archive.today
    return state.mode == "month" and state.today and state.day == today.day and SameMonth(state, today)
end

local function Label(parent, font, align)
    local label = Style.Text(parent, font)
    label:SetJustifyH(align or "LEFT")
    label:SetWordWrap(false)
    return label
end

local function Fit(label, text, width)
    label:SetText(text)
    if label:GetUnboundedStringWidth() > width then
        label:SetText(Style.FitText(label, text, width, "…"))
    end
end

local function DateRibbon(parent)
    local ribbon = CreateFrame("Frame", nil, parent)
    ribbon:SetSize(RIBBON_W, 26)
    ribbon:SetPoint("TOP", 0, -1)
    for i, band in ipairs({ { 24, BRASS_EDGE }, { 22, BRASS }, { 18, NAVY } }) do
        local height, color = unpack(band)
        local bar = ribbon:CreateTexture(nil, "BACKGROUND", nil, i)
        bar:SetSize(RIBBON_W - 24, height)
        bar:SetPoint("CENTER")
        bar:SetColorTexture(color[1], color[2], color[3], 1)
        for _, edge in ipairs({ "LEFT", "RIGHT" }) do
            local tip = Style.Lozenge(ribbon, "BACKGROUND", height / math.sqrt(2), color, i)
            tip:SetPoint("CENTER", bar, edge)
        end
    end
    for _, x in ipairs({ 11 - RIBBON_W / 2, RIBBON_W / 2 - 11 }) do
        Style.Lozenge(ribbon, "ARTWORK", 9, BRASS_EDGE, 0):SetPoint("CENTER", x, 0)
        Style.Lozenge(ribbon, "ARTWORK", 7, BRASS, 1):SetPoint("CENTER", x, 0)
        Style.Lozenge(ribbon, "ARTWORK", 4, NAVY, 2):SetPoint("CENTER", x, 0)
    end
    local date = Label(ribbon, RIBBON_FONT, "CENTER")
    date:SetPoint("CENTER")
    date:SetTextColor(unpack(IVORY))
    return date
end

local function Rule(parent, y)
    local rule = Style.Rule(parent, parent:GetWidth())
    rule:SetPoint("TOPLEFT", 0, y)
end

local function Fill(button, layer)
    local texture = button:CreateTexture(nil, layer)
    texture:SetAllPoints()
    return texture
end

local function InkLine(parent, layer, colour, alpha)
    local line = parent:CreateTexture(nil, layer)
    if line.SetRoundLayoutToNearestPixel then line:SetRoundLayoutToNearestPixel(true) end
    line:SetColorTexture(colour[1], colour[2], colour[3], alpha)
    return line
end

local function BuildMonthGrid(parent)
    local grid = CreateFrame("Frame", nil, parent)
    grid:SetFrameLevel(parent:GetFrameLevel())
    grid:SetPoint("TOPLEFT", 0, -GRID_TOP)
    grid.weeks, grid.columns = {}, {}
    local header = InkLine(grid, "BACKGROUND", BRASS, 0.13)
    header:SetPoint("BOTTOMLEFT", grid, "TOPLEFT")
    header:SetSize(7 * CELL_W, 23)
    -- Let the ink wander a little while the date buttons stay aligned.
    local width = 7 * CELL_W
    for i = 0, 6 do
        local y = i * GRID_STEP
        local bend = i == 0 and 0.8 or (Style.Noise(i + 13) - 0.5) * 4.4
        local middle = width * (0.36 + Style.Noise(i + 71) * 0.27)
        grid.weeks[i + 1] = {
            Style.Stroke(grid, "BORDER", 0, y, middle, y + bend, BRASS_EDGE, 0.32, 1.05),
            Style.Stroke(grid, "BORDER", middle, y + bend, width, y, BRASS_EDGE, 0.28, 1.05),
        }
    end
    for i = 0, 7 do
        local line = InkLine(grid, "BORDER", BRASS_EDGE, 0.22)
        -- Put the last rule inside the page's usable margin.
        line:SetPoint("TOPLEFT", math.min(i * CELL_W, 7 * CELL_W - 1), 0)
        line:SetWidth(1)
        line:SetRotation((Style.Noise(i + 37) - 0.5) * 0.011)
        grid.columns[i + 1] = line
    end
    return grid
end

local function SizeMonthGrid(grid, weeks)
    local height = weeks * GRID_STEP + 1
    grid:SetSize(7 * CELL_W, height)
    for _, column in ipairs(grid.columns) do column:SetHeight(height) end
    for i, rule in ipairs(grid.weeks) do
        for _, line in ipairs(rule) do line:SetShown(i <= weeks + 1) end
    end
end

local function InkButton(parent, text, width, press, tip, font)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, 28)
    button.label = Label(button, font or FONT.strong, "CENTER")
    button.label:SetPoint("CENTER")
    Fit(button.label, text, width - 10)
    button.archiveLabel = tip or text
    button.tint = Fill(button, "BACKGROUND")
    local underline = InkLine(button, "ARTWORK", RUBRIC, 0.88)
    underline:SetPoint("BOTTOMLEFT", 7, 2)
    underline:SetPoint("BOTTOMRIGHT", -7, 2)
    underline:SetHeight(2)
    button:SetScript("OnClick", press)
    Style.Tooltip(button, tip or function(self)
        if self.label:GetText() ~= text then return text end
    end, "ANCHOR_TOP", function(self, over)
        self.over = over
        self:Paint()
    end)
    function button:Paint()
        local hot = self.over and not self.unavailable
        local color = self.current and RUBRIC or self.unavailable and FADED or INK
        self.label:SetTextColor(unpack(color))
        self.tint:SetColorTexture(BRASS[1], BRASS[2], BRASS[3], self.current and 0.16 or hot and 0.16 or 0.055)
        underline:SetShown(self.current == true)
    end
    button:Paint()
    button:Show()
    return button
end

local function Available(button, available)
    button.unavailable = not available
    button:EnableMouse(available)
    button:Paint()
end

local function PickDay(archive, row)
    archive.state.day = row.day
    archive.state.today = row == archive.today
    archive.state.year, archive.state.month = row.year, row.month
    archive:Render()
end

local function ChapterCount(n)
    return ns.Plural(n, L["%d chapter|%d chapters##plural"])
end

local function DayCount(n)
    return ns.Plural(n, L["%d day|%d days##plural"])
end

local function BuildCell(archive)
    local cell = CreateFrame("Button", nil, archive.right)
    cell.tint = Fill(cell, "BACKGROUND")
    local selection = CreateFrame("Frame", nil, cell)
    selection:SetPoint("TOPLEFT", 2, -2)
    selection:SetPoint("BOTTOMRIGHT", -2, 2)
    Style.Hairline(selection, "BORDER", nil, 0.95)
    for _, edge in ipairs({ "TOP", "BOTTOM" }) do
        local trim = InkLine(selection, "ARTWORK", IVORY, 0.93)
        local inset = edge == "TOP" and -1 or 1
        trim:SetPoint(edge .. "LEFT", 1, inset)
        trim:SetPoint(edge .. "RIGHT", -1, inset)
        trim:SetHeight(1)
    end
    cell.date = Label(cell, DAY_FONT); cell.date:SetPoint("TOPLEFT", 9, -5)
    cell.todayMark = InkLine(cell, "ARTWORK", RUBRIC, 1)
    cell.todayMark:SetSize(3, 15)
    cell.todayMark:SetPoint("TOPLEFT", 4, -7)
    cell.count = Label(cell, COUNT_FONT, "RIGHT"); cell.count:SetPoint("TOPRIGHT", -7, -7)
    cell.place = Label(cell, COUNT_FONT, "CENTER"); cell.place:SetPoint("BOTTOM", 0, 6)
    cell.icon = cell:CreateTexture(nil, "ARTWORK")
    cell.icon:SetPoint("BOTTOM", 0, 3)
    if cell.icon.SetBlockingLoadsRequested then cell.icon:SetBlockingLoadsRequested(true) end
    cell.savedMark = Style.Lozenge(cell, "ARTWORK", 5, RUBRIC)
    cell.savedMark:SetPoint("TOP", 0, -9)
    cell.yearRule = InkLine(cell, "BORDER", BRASS_EDGE, 0.32)
    cell.yearRule:SetPoint("BOTTOMLEFT", 4, 0)
    cell.yearRule:SetPoint("BOTTOMRIGHT", -4, 0)
    cell.yearRule:SetHeight(1)
    cell:SetScript("OnClick", function(self)
        if self.isToday then PickDay(archive, archive.today)
        elseif self.archiveRow then PickDay(archive, self.archiveRow)
        elseif self.archiveMonth and self.archiveKey then
            archive.state.mode, archive.state.month = "month", self.archiveMonth
            archive:Render()
        end
    end)
    Style.Tooltip(cell, function(self) return self.tip end, "ANCHOR_TOP", function(self, over)
        self.over = over
        self:Paint()
    end)
    function cell:Paint()
        local available = self.archiveKey ~= nil
        self.date:SetTextColor(unpack(self.isToday and RUBRIC or available and INK or FADED))
        self.count:SetTextColor(unpack(self.current and RUBRIC or BRASS_EDGE))
        self.place:SetTextColor(unpack(INK))
        local alpha = self.current and 0.53 or available and (self.over and 0.18 or 0.07) or 0
        self.tint:SetColorTexture(BRASS[1], BRASS[2], BRASS[3], alpha)
        selection:SetShown(self.current == true)
    end
    return cell
end

local function ShowCell(cell, x, y, w, h, key, current)
    cell:ClearAllPoints()
    cell:SetPoint("TOPLEFT", x, -y)
    cell:SetSize(w, h)
    cell.archiveKey, cell.current = key, current
    cell:EnableMouse(key ~= nil)
    cell:Paint()
    cell:Show()
end

local function BuildRow(list)
    local row = CreateFrame("Button", nil, list)
    row.tint = Fill(row, "BACKGROUND")
    row.title = Label(row, ROW_TITLE_FONT); row.title:SetPoint("TOPLEFT", 8, -5)
    row.subtitle = Label(row, FONT.small); row.subtitle:SetPoint("TOPLEFT", 8, -22)
    local rule = InkLine(row, "BORDER", BRASS_EDGE, 0.24)
    rule:SetPoint("BOTTOMLEFT", 7, 0)
    rule:SetPoint("BOTTOMRIGHT", -2, 0)
    rule:SetHeight(1)
    local bookmark = InkLine(row, "ARTWORK", RUBRIC, 0.9)
    bookmark:SetSize(2, 17)
    bookmark:SetPoint("LEFT", 0, 0)
    row:SetScript("OnClick", function(self) if self.item then self.item.press() end end)
    Style.Tooltip(row, function(self) return self.archiveLabel end, "ANCHOR_RIGHT", function(self, over)
        self.over = over
        self:Paint()
    end)
    function row:Paint()
        local current = self.item and self.item.current
        local r, g, b = unpack(current and RUBRIC or Style.INK)
        self.tint:SetColorTexture(r, g, b, current and 0.075 or self.over and 0.07 or 0)
        self.title:SetTextColor(unpack(current and RUBRIC or INK))
        self.subtitle:SetTextColor(unpack(FADED))
        bookmark:SetShown(current == true)
    end
    return row
end

local function UpdateRow(row, item)
    row.archiveKey, row.archiveLabel = item.archiveKey, item.archiveLabel
    Fit(row.title, item.title, item.width)
    Fit(row.subtitle, item.subtitle, item.width)
    row:Paint()
end

local function Picked(archive)
    local state, results = archive.state, archive.results
    local row = results.byDay[state.day]
    if state.mode == "list" then return row or results.rows[1] end
    if state.mode ~= "month" then return end
    if row and SameMonth(state, row) then return row end
    if TodayPicked(archive) then return end
    for _, candidate in ipairs(results.rows) do
        if SameMonth(state, candidate) then return candidate end
    end
end

local function RefreshCatalog(archive, index, checkpoint)
    local catalog = Data.Build(index, ns.ownGUID, archive.now, archive.catalog, checkpoint)
    if catalog ~= archive.catalog then archive.all = Data.Filter(catalog, "", false) end
    archive.catalog = catalog
    return catalog
end

local function RefreshFilter(archive, alignCalendar)
    local state = archive.state
    archive.results = state.query == "" and not state.saved and archive.all
        or Data.Filter(archive.catalog, state.query, state.saved)
    if alignCalendar then
        if not TodayPicked(archive) then
            local row = archive.results.byDay[state.day] or archive.results.rows[1]
            if row then state.year, state.month = row.year, row.month end
        end
        archive.list:SetOffset(0)
    end
end

local function Search(archive, value)
    if archive.settingSearch or archive.state.query == value then return end
    archive.state.query = value
    if not Data.Current(archive.catalog) then
        ns.UI.RefreshJourneyPage(false)
        return
    end
    RefreshFilter(archive, true)
    archive:Render()
end

local function ChangePeriod(archive, step)
    local state = archive.state
    if state.mode == "year" then
        local nextYear
        for _, year in ipairs(archive.all.years) do
            if step < 0 and year < state.year then nextYear = year; break end
            if step > 0 and year > state.year then nextYear = year end
        end
        local today = archive.today.year
        if (today - state.year) * step > 0 and (not nextYear or (nextYear - today) * step > 0) then return today end
        return nextYear
    end
    local first, last = MonthBounds(archive)
    local month = MonthNumber(state) + step
    if month >= first and month <= last then
        return math.floor(month / 12), month % 12 + 1
    end
end

local function FitPlace(label, text)
    local width = CELL_W - 10
    local lines = Style.WrapLines(label, text, width, true)
    local shown = math.min(#lines, 2)
    for i = 1, shown do
        label:SetText(lines[i])
        if label:GetUnboundedStringWidth() > width or (i == shown and #lines > shown) then
            lines[i] = Style.FitText(label, lines[i], width, "…")
        end
    end
    label:SetText(table.concat(lines, "\n", 1, shown))
end

local function Loaded(texture, path)
    local ok = texture:SetTexture(path)
    if path and ok ~= false and (not texture.IsObjectLoaded or texture:IsObjectLoaded()) then return true end
    if path then texture:SetTexture(nil) end
    return false
end

local function PaintStamp(cell, row)
    if not row then
        cell.icon:SetTexture(nil)
        cell.icon:Hide()
        cell.savedMark:Hide()
        return
    end
    local kind = row.saved and row.count == 0 and "memory" or row.kind
    local stamp = kind == "capital" and (row.stamp or STAMPS.capital) or STAMPS[kind]
    if kind == "location" then
        stamp = row.stamp or (not row.place and STAMPS.location) or nil
    end
    local icon = cell.icon
    local shown = Loaded(icon, stamp)
    icon:SetShown(shown)
    if shown then
        -- Destination stamps are baked with eight pixels of vertical margin.
        -- The generic symbols use more of the canvas, so give them a shallower crop.
        local trim = (stamp == row.stamp and 8 or 5) / 64
        icon:SetTexCoord(0, 1, trim, 1 - trim)
        icon:SetSize(STAMP_HEIGHT / (1 - 2 * trim), STAMP_HEIGHT)
    else
        FitPlace(cell.place, row.place or (row.saved and L["Saved memories"] or L["Entries"]))
    end
    cell.savedMark:SetShown(row.saved and (not shown or kind ~= "memory"))
end

local function MonthCells(archive)
    local state = archive.state
    local today = SameMonth(archive.today, state) and archive.today
    local first = Stamp(state.year, state.month)
    local offset = (date("*t", first).wday + 5) % 7
    local length = tonumber(date("%d", Stamp(state.year, state.month + 1, 0)))
    SizeMonthGrid(archive.monthGrid, math.ceil((offset + length) / 7))
    local dates = {}
    for _, row in ipairs(archive.results.rows) do
        if row.year == state.year and row.month == state.month then dates[row.dayOfMonth] = row end
    end
    for i, cell in ipairs(archive.grid) do
        local d = i - offset
        local row = dates[d]
        cell.archiveRow, cell.archiveMonth, cell.tip = row, nil, nil
        cell.isToday = today and today.dayOfMonth == d
        cell.todayMark:SetShown(cell.isToday == true)
        cell.yearRule:Hide()
        if d < 1 or d > length then cell:Hide()
        else
            local dayStamp = row and row.day or cell.isToday and today.day
            local key = dayStamp and "day:" .. dayStamp
            local current = key and archive.selectedKey == key
            cell.date:SetText(Format.Day(d))
            cell.count:SetText(row and row.count > 0 and tostring(row.count) or "")
            cell.place:SetText("")
            PaintStamp(cell, row)
            if dayStamp then
                local day = Format.DayMonth(dayStamp, archive.now)
                if cell.isToday then day = Fmt(L["%1$s — %2$s##archive relative date"], day, L["Today"]) end
                local place = row and row.place
                cell.archiveLabel = place and Fmt(L["%1$s, %2$s##archive date and place"], day, place) or day
                cell.tip = { { day } }
                if row then
                    if place then cell.tip[#cell.tip + 1] = { place } end
                    if row.count > 0 then cell.tip[#cell.tip + 1] = { ChapterCount(row.count) } end
                    if row.saved then cell.tip[#cell.tip + 1] = { L["Saved memories"] } end
                end
            end
            ShowCell(cell, (i - 1) % 7 * CELL_W, GRID_TOP + math.floor((i - 1) / 7) * GRID_STEP,
                CELL_W, GRID_STEP, key, current)
        end
    end
end

local function YearCells(archive)
    local state = archive.state
    local year = state.year
    local months = archive.results.months[year] or {}
    for i, cell in ipairs(archive.grid) do
        if i > 12 then cell:Hide()
        else
            local count = months[i]
            local name = Format.Month(Stamp(year, i))
            local isTodayMonth = year == archive.today.year and i == archive.today.month
            local key = (count or isTodayMonth) and ("month:" .. year .. ":" .. i)
            local current = key and i == state.month
            cell.archiveRow, cell.archiveMonth, cell.archiveLabel = nil, i, name
            cell.isToday = false
            cell.todayMark:Hide()
            cell.savedMark:Hide()
            cell.yearRule:Show()
            cell.tip = count and { { name }, { DayCount(count) } } or nil
            Fit(cell.date, name, YEAR_W - 10)
            cell.count:SetText("")
            cell.place:SetText(count and DayCount(count) or "")
            cell.icon:Hide()
            if current then archive.selectedKey = key end
            ShowCell(cell, (i - 1) % 3 * (YEAR_W + YEAR_GAP), 121 + math.floor((i - 1) / 3) * 80,
                YEAR_W, 74, key, current)
        end
    end
end

local function ListItems(archive)
    local items = {}
    for _, row in ipairs(archive.results.rows) do
        local day = Format.DayMonth(row.day, archive.now)
        items[#items + 1] = { archiveKey = "day:" .. row.day, day = row.day, title = day, subtitle = row.place or "",
            archiveLabel = row.place and Fmt(L["%1$s, %2$s##archive date and place"], day, row.place) or day,
            width = WIDTH - 34,
            current = row == archive.selected, press = function() PickDay(archive, row) end }
    end
    return items
end

local function DrawPreview(archive, row, details, bookmarked)
    archive.hero:SetShown(row ~= nil)
    local illustrated = Loaded(archive.placeArt, row and row.art)
    archive.placeArt:SetShown(illustrated)
    if not row then return PREVIEW_TOP end

    local date = Format.DayMonth(row.day, archive.now)
    local back = Format.DaysBack(row.day, archive.now)
    if back == 0 or back == 1 then
        date = Fmt(L["%1$s — %2$s##archive relative date"], date, Format.DayLabel(row.day, archive.now))
    end
    Fit(archive.date, date, RIBBON_W - 38)
    archive.destination:SetText(row.place or "")
    local n = details and #details.chapters or row.count
    local summary = n > 0 and ChapterCount(n) or ""
    if bookmarked then
        local lastOpened = Fmt(L["Last opened chapter %d"], bookmarked)
        summary = Fmt(L["%1$s — %2$s##archive chapter summary"], summary, lastOpened)
    end
    archive.chapterSummary:SetText(summary)
    local titleHeight = math.ceil(archive.destination:GetStringHeight())
    local summaryTop = 34 + titleHeight + (titleHeight > 0 and 5 or 0)
    archive.chapterSummary:ClearAllPoints()
    archive.chapterSummary:SetPoint("TOPLEFT", archive.hero, "TOPLEFT", 7, -summaryTop)
    local textBottom = summaryTop + math.ceil(archive.chapterSummary:GetStringHeight())
    local height = illustrated and math.max(136, textBottom + 44) or textBottom + 14
    archive.hero:SetHeight(height)
    if illustrated then
        local titleWidth = archive.destination:GetUnboundedStringWidth()
        archive.placeArt:SetAlpha(titleWidth > PREVIEW_W * 0.79 and 0.49 or 0.83)
    end
    return PREVIEW_TOP + height
end

local function Details(archive)
    local state, today = archive.state, archive.today
    local row = Picked(archive)
    archive.selected = row
    local todayPicked = TodayPicked(archive)
    archive.selectedKey = row and "day:" .. row.day or todayPicked and "day:" .. today.day or nil
    local preferred = row and archive.callbacks.preferred and archive.callbacks.preferred(row.entry)
    local bookmarked = row and Diary.ChapterIndex(row.entry, archive.bookmarks[row.day])
    local matches = row and archive.results.matches[row.day]
    local details = row and not matches and Data.Details(archive.page, archive.catalog, row, preferred)
    archive.matched = matches and matches[1].target
    archive.details = details
    local excerptTop = DrawPreview(archive, row, details, bookmarked) + 13
    local excerpt = details and details.excerpt
    local content = {}
    if excerpt and excerpt ~= "" then
        local lines = Style.WrapLines(archive.probe, excerpt, CONTENT.LEFT_W - 8)
        for i = 1, math.min(4, #lines) do content[i] = lines[i] end
        if #lines > 4 then content[4] = Style.FitText(archive.probe, content[4], CONTENT.LEFT_W - 8, "…") end
    end
    archive.excerpt:SetText(table.concat(content, "\n"))
    archive.excerpt:SetShown(#content > 0)
    archive.excerpt:ClearAllPoints()
    archive.excerpt:SetPoint("TOPLEFT", 0, -excerptTop)
    local chapterY = excerptTop + (#content > 0 and 21 * #content + 8 or 0)
    archive.chapters:ClearAllPoints()
    archive.chapters:SetPoint("TOPLEFT", 0, -chapterY)
    archive.chapters:SetNumRows(math.max(1, math.floor((HEIGHT - chapterY - 50) / ROW_H)))
    local items, shared = {}, {}
    for _, match in ipairs(matches or {}) do
        local hit = match.target
        local label = Data.MatchLabel(match, 120)
        local destination = Data.MatchDestination(archive.catalog, hit)
        local groupKey = destination and table.concat({ hit.at, destination.at, destination.outingRef or destination.start,
            destination.passageRef or "", hit.label }, "\0")
        local item = groupKey and shared[groupKey]
        if item then
            item.occurrences = item.occurrences + 1
            item.subtitle = Fmt(L["%1$s, %2$s"], Format.Clock(hit.at), Format.Times(item.occurrences))
        else
            item = { archiveKey = "match:" .. row.day .. ":" .. (groupKey or hit.key),
                title = label, archiveLabel = label, occurrences = 1,
                subtitle = hit.authored and L["Note"] or Format.Clock(hit.at),
                width = CONTENT.LEFT_W - 34, current = hit == archive.matched,
                press = function() archive:Open(nil, hit) end }
            if groupKey then shared[groupKey] = item end
            items[#items + 1] = item
        end
    end
    for _, chapter in ipairs(not matches and details and details.chapters or {}) do
        local link = chapter.continuation
        local key = chapter.key
        local subtitle = link and Fmt(L["Continued from %s"], Format.DayMonth(link.day, archive.now))
            or Fmt(L["Chapter %d"], chapter.index)
        items[#items + 1] = { archiveKey = key .. ":" .. row.day, title = chapter.title,
            archiveLabel = chapter.title, subtitle = subtitle,
            width = CONTENT.LEFT_W - 34, current = link and details.preferred == 0 and link == details.continuation
                or not link and chapter.index == details.preferred,
            press = function() archive:Open(link or chapter.index) end }
    end
    archive.chapters:SetData(items, archive.chapterDay == (row and row.day))
    archive.chapterDay = row and row.day
    archive.chapters:SetShown(#items > 0)
    archive.empty:SetShown(not row)
    if not row then
        local month = archive.all.months[state.year]
        local message
        if todayPicked and not archive.catalog.byDay[today.day] then message = L["No entry today."]
        elseif #archive.catalog.rows == 0 then message = L["Nothing has been written here yet."]
        elseif state.mode == "year" then message = L["Choose a month."]
        elseif state.mode == "month" and not (month and month[state.month]) then message = L["No entries this month."]
        else message = L["No entries match."] end
        archive.empty:SetText(message)
    end
    archive.continue:SetShown(row ~= nil)
    archive.tools:SetShown(archive.callbacks.tools ~= nil)
    archive.sources:SetShown(archive.page.ctx and archive.page.ctx.me == ns.ownGUID)
end

local function Build(page)
    local archive = { page = page, modeButtons = {}, weekdays = {}, grid = {} }
    local function Leaf(x, w)
        local leaf = CreateFrame("Frame", nil, page.parent)
        leaf:SetSize(w, HEIGHT)
        leaf:SetPoint("TOPLEFT", x, -CONTENT.TOP)
        leaf:Hide()
        return leaf
    end
    local left, right = Leaf(CONTENT.LEFT_X, CONTENT.LEFT_W), Leaf(CONTENT.RIGHT_X, WIDTH)
    archive.left, archive.right = left, right

    archive.back = InkButton(left, L["Back to the diary"], 156, function() archive.callbacks.back() end)
    archive.back:SetPoint("TOPLEFT")
    local hero = CreateFrame("Frame", nil, left)
    hero:SetWidth(PREVIEW_W)
    hero:SetPoint("TOPLEFT", 0, -PREVIEW_TOP)
    archive.hero = hero
    archive.date = DateRibbon(hero)
    archive.placeArt = hero:CreateTexture(nil, "BACKGROUND")
    archive.placeArt:SetPoint("BOTTOM", 0, 0)
    archive.placeArt:SetSize(PREVIEW_W, ART_H)
    archive.placeArt:SetTexCoord(0, 1, 43 / 256, 213 / 256)
    if archive.placeArt.SetBlockingLoadsRequested then archive.placeArt:SetBlockingLoadsRequested(true) end
    archive.destination = Label(hero, TITLE_FONT)
    archive.destination:SetPoint("TOPLEFT", 6, -34)
    archive.destination:SetWidth(PREVIEW_W - 12)
    archive.destination:SetWordWrap(true)
    archive.destination:SetMaxLines(2)
    archive.chapterSummary = Label(hero, SUMMARY_FONT)
    archive.chapterSummary:SetWidth(PREVIEW_W - 14)
    archive.chapterSummary:SetWordWrap(true)
    archive.chapterSummary:SetMaxLines(2)
    local divider = Style.Rule(hero, PREVIEW_W)
    divider:SetPoint("BOTTOM")
    Style.Lozenge(divider, "ARTWORK", 7, BRASS_EDGE, 1):SetPoint("CENTER")
    Style.Lozenge(divider, "ARTWORK", 4, Style.PAPER, 2):SetPoint("CENTER")
    archive.excerpt = Label(left, EXCERPT_FONT)
    archive.probe = Label(left, EXCERPT_FONT)
    archive.probe:Hide()
    archive.empty = Label(left, FONT.faded)
    archive.empty:SetPoint("TOPLEFT", 0, -53)
    archive.empty:SetWidth(CONTENT.LEFT_W)
    archive.empty:SetWordWrap(true)
    archive.chapters = Journal.List(left, ROW_H, 9, BuildRow, UpdateRow, CONTENT.LEFT_W)
    archive.continue = InkButton(left, L["Continue reading"], 150, function() archive:Open() end)
    archive.continue:SetPoint("BOTTOMLEFT", 0, 8)
    archive.tools = InkButton(right, L["Diary tools"], 133, function()
        if archive.callbacks.tools then archive.callbacks.tools() end
    end)
    archive.tools:SetPoint("BOTTOMRIGHT", 0, 8)
    archive.sources = InkButton(right, L["Documents and conversations"], WIDTH - 148, function()
        return Diary.Sources.OpenArchive(page)
    end)
    archive.sources:SetPoint("BOTTOMLEFT", 0, 8)

    for i, mode in ipairs(MODES) do
        local button = InkButton(right, MODE_WORDS[mode], 78, function()
            archive.state.mode = mode
            archive:Render()
        end)
        button:SetPoint("TOPLEFT", (i - 1) * 82, 0)
        archive.modeButtons[mode] = button
    end
    archive.saved = Style.Checkbox(right, 186, L["Saved memories"], function()
        return archive.state.saved
    end, function(value)
        archive.state.saved = value
        RefreshFilter(archive, true)
        archive:Render()
    end)
    archive.saved.archiveLabel = L["Saved memories"]
    archive.saved:SetPoint("TOPRIGHT", 0, -5)
    archive.saved:Show()
    Rule(right, -33)
    local searchTop = -39
    archive.search = Style.PageSearch(right, 0, searchTop, WIDTH - 46 - TODAY_W, L["Search dates, places, people, items or notes"],
        function(value) Search(archive, value) end, Style.STATIONERY.field)
    archive.search:SetMaxLetters(80)
    archive.search.holder:Show()
    archive.search:Show()
    archive.clear = InkButton(right, "×", 32, function()
        archive.search:SetText("")
        archive.search:UpdateHint()
        Search(archive, "")
    end, L["Clear search"])
    archive.clear:SetPoint("TOPRIGHT", -TODAY_W - 6, searchTop)
    archive.todayButton = InkButton(right, L["Today"], TODAY_W, function()
        if UpdateToday(archive) then
            RefreshCatalog(archive, archive.catalog.index)
            RefreshFilter(archive)
        end
        archive.state.mode = "month"
        PickDay(archive, archive.today)
    end)
    archive.todayButton:SetPoint("TOPRIGHT", 0, searchTop)
    archive.period = Label(right, FONT.readingName, "CENTER")
    archive.period:SetPoint("TOP", 0, -76)
    archive.previous = InkButton(right, "‹", 38, function() archive:Turn(-1) end, L["Earlier"], ARROW_FONT)
    archive.previous:SetPoint("TOPLEFT", 0, -77)
    archive.next = InkButton(right, "›", 38, function() archive:Turn(1) end, L["Later"], ARROW_FONT)
    archive.next:SetPoint("TOPRIGHT", 0, -77)
    archive.monthGrid = BuildMonthGrid(right)
    for i = 1, 7 do
        local label = Label(right, SUMMARY_FONT, "CENTER")
        label:SetWidth(CELL_W)
        label:SetPoint("TOPLEFT", (i - 1) * CELL_W, -113)
        label:SetText((Style.TextPrefix(Format.Weekday(Stamp(2024, 1, i)), 3)))
        archive.weekdays[i] = label
    end
    archive.list = Journal.List(right, ROW_H, 10, BuildRow, UpdateRow, WIDTH, "TOPLEFT", 0, -78)
    archive.dayRows, archive.chapterRows = archive.list.rows, archive.chapters.rows
    return archive
end

local function Open(archive, chapter, hit)
    local row = archive.selected
    if not row then return end
    if not Data.Current(archive.catalog) then
        ns.UI.RefreshJourneyPage(false)
        return
    end
    hit = hit or (chapter == nil and archive.matched)
    if hit then
        local destination = Data.MatchDestination(archive.catalog, hit)
        if destination then
            return Diary.FollowOutingLink(function()
                return Diary.OpenOutingDestination(destination, true)
            end, L["Back to entries"])
        end
        return Diary.OpenMemorySearchResult(archive.page, hit, L["Back to entries"])
    end
    if chapter == nil and archive.details.preferred == 0 then chapter = archive.details.continuation end
    archive.callbacks.open(row.index, chapter)
end

local function Turn(archive, step)
    local year, month = ChangePeriod(archive, step)
    if not year then return end
    archive.state.year = year
    if month then archive.state.month = month end
    archive:Render()
end

local function Render(archive)
    local state = archive.state
    GameTooltip:Hide()
    Details(archive)
    for _, mode in ipairs(MODES) do
        local button = archive.modeButtons[mode]
        button.current = mode == state.mode
        button:Paint()
    end
    archive.saved:Refresh()
    archive.clear:SetShown(state.query ~= "")
    local list, month = state.mode == "list", state.mode == "month"
    archive.monthGrid:SetShown(month)
    for _, label in ipairs(archive.weekdays) do label:SetShown(month) end
    archive.period:SetShown(not list)
    archive.previous:SetShown(not list)
    archive.next:SetShown(not list)
    archive.list:SetShown(list)
    if list then
        for _, cell in ipairs(archive.grid) do cell:Hide() end
        archive.list:SetData(ListItems(archive), true)
    else
        local title = month and Fmt(L["%1$s %2$d##month and year"], Format.Month(Stamp(state.year, state.month)), state.year)
            or tostring(state.year)
        Fit(archive.period, title, WIDTH - 100)
        Available(archive.previous, ChangePeriod(archive, -1) ~= nil)
        Available(archive.next, ChangePeriod(archive, 1) ~= nil)
        if month then MonthCells(archive) else YearCells(archive) end
    end
    ns.UI.Pad.Refresh()
end

local function PrepareShell(page, checkpoint)
    local archive = page.archive
    if not archive then
        if checkpoint then checkpoint(true) end
        archive = Build(page)
        archive.Open, archive.Turn, archive.Render = Open, Turn, Render
        page.archive = archive
    end
    for i = #archive.grid + 1, 42 do
        if checkpoint then checkpoint() end
        archive.grid[i] = BuildCell(archive)
    end
    return archive
end

function Archive.Prepare(page, index, seedDay, preferred, checkpoint, ctx)
    local archive = PrepareShell(page, checkpoint)
    if checkpoint then checkpoint(true) end
    UpdateToday(archive)
    local catalog = RefreshCatalog(archive, index, checkpoint)
    if checkpoint then checkpoint(true) end
    local first = catalog.byDay[seedDay] or catalog.rows[1]
    if first then Data.Details(page, catalog, first, preferred(first.entry), checkpoint, ctx) end
end

function Archive.Show(page, index, seedDay, callbacks)
    local archive = PrepareShell(page)
    archive.callbacks = callbacks
    UpdateToday(archive)
    archive.bookmarks = Diary.DateBookmarks()
    local catalog = RefreshCatalog(archive, index)
    local history = page.readHistory
    if not history.archiveState then
        local first = catalog.byDay[seedDay] or catalog.rows[1]
        local calendar = date("*t", first and first.day or archive.now)
        history.archiveState = { day = first and first.day, year = calendar.year, month = calendar.month,
            mode = "month", query = "", saved = false }
    end
    local changed = archive.state ~= history.archiveState
    archive.state = history.archiveState
    local firstMonth, lastMonth = MonthBounds(archive)
    local state = archive.state
    local month = MonthNumber(state)
    if month < firstMonth or month > lastMonth then
        local boundary = math.min(lastMonth, math.max(firstMonth, month))
        state.year, state.month = math.floor(boundary / 12), boundary % 12 + 1
    end
    if changed then
        archive.settingSearch = true
        archive.search:SetText(archive.state.query)
        archive.search:UpdateHint()
        archive.settingSearch = false
        archive.list:SetOffset(0)
    end
    RefreshFilter(archive)
    archive.left:Show()
    archive.right:Show()
    archive:Render()
end

function Archive.Hide(page)
    local archive = page.archive
    if not archive then return end
    if archive.search:HasFocus() then archive.search:ClearFocus() end
    archive.left:Hide()
    archive.right:Hide()
end
