-- A read-only development window over the canonical history. The index
-- points to documents; it never asks a source to write a second account.
local _, ns = ...
local History, UI, Style, L, Fmt = ns.LifeHistory, ns.UI, ns.Style, ns.L, ns.Fmt
local Pad, Font, Format = UI.Pad, Style.FONT, UI.Format

local Reader = {}
History.Reader = Reader

local PANEL_WIDTH, PANEL_HEIGHT = 786, 610
local MARGIN, ROW, LEADING, GAP = 24, 36, 3, 10
local TEXT_SIZES = { small = 15, regular = 17, large = 21 }
local COLUMN_WIDTHS = { narrow = 444, wide = 580 }
local textSize, columnWidth = TEXT_SIZES.regular, COLUMN_WIDTHS.wide

local view, state, saved, Draw
local lenses = {
    { "date", L["Dates"] },
    { "adventure", L["Adventures"] },
    { "person", L["People"] },
    { "place", L["Places"] },
    { "keepsake", L["Keepsakes"] },
}

local function Text(parent, font)
    local text = Style.Text(parent, font)
    text:SetJustifyV("TOP")
    text:SetWordWrap(true)
    text:SetNonSpaceWrap(true)
    text:SetSpacing(LEADING)
    return text
end

local function Measure(words, font, width)
    local probe = view.measure
    probe:SetFontObject(font)
    probe:SetWidth(width)
    probe:SetText(words)
    return math.ceil(probe:GetStringHeight())
end

local function MeasurePrefix(row, limit)
    local words, short = Style.TextPrefix(row.text, limit)
    return Measure(words, row.font, row.width), short
end

-- Offset counts visible units in canonical block text, using the existing
-- text helper so multi-byte characters and client markup stay intact.
local function ReadAnchor()
    local screen = state and state.screen
    if not (screen and screen.document) then return nil end
    local row = view.list.data[view.list.offset + 1]
    local block = row and row.block
    if not (row and block) then return { documentId = screen.document.id } end
    local offset, lo, hi = 0, 1, #row.text
    local top = view.list.pos - row.top - row.bodyTop
    while top > 0 and lo <= hi do
        local mid = math.floor((lo + hi) / 2)
        local height, short = MeasurePrefix(row, mid)
        if height <= top and short then
            offset, lo = mid, mid + 1
        else
            hi = mid - 1
        end
    end
    return { documentId = screen.document.id, blockId = block.id, tokenOffset = offset, affinity = "before" }
end

function Reader.Anchor()
    return ReadAnchor()
end

local function Remain()
    local screen = state.screen
    if screen.document then
        screen.anchor = ReadAnchor()
        saved.anchors[screen.document.id] = screen.anchor
        saved.document = screen.document.id
    else
        screen.position = view.list.pos
    end
    local scope = Pad.Scope("lifeHistory")
    local current = scope.focus and scope.focus:Current()
    screen.focusGroup, screen.focusKey = current and current.group, current and current.key
end

local function Push(screen)
    Remain()
    state.stack[#state.stack + 1] = state.screen
    state.screen = screen
    Draw(true)
end

local function Back(anchor)
    local previous = table.remove(state.stack)
    if not previous then view:Hide(); return true end
    Remain()
    state.screen = previous
    if anchor then
        previous.anchor = anchor
        previous.focusGroup, previous.focusKey = "entry", anchor.blockId
    end
    Draw(true)
    return true
end

local function DateRange(document)
    local from = Format.DayMonth(document.from, ns.Now())
    if ns.DayStart(document.from) == ns.DayStart(document.to) then return from end
    return Fmt(L["%1$s – %2$s"], from, Format.DayMonth(document.to, ns.Now()))
end

local function OpenDocument(document)
    Push({ document = document, anchor = saved.anchors[document.id] })
end

local function Option(key, text, action)
    return { key = key, text = text, action = action }
end

local function OpenLens(kind, title)
    local rows = {}
    for _, choice in ipairs(History.Keys(state.book, kind)) do
        local key, label = choice.key, choice.label
        rows[#rows + 1] = Option(kind .. ":" .. tostring(key), label, function()
            local documents = History.Select(state.book, kind, key)
            if #documents == 1 then return OpenDocument(documents[1]) end
            local entries = {}
            for _, document in ipairs(documents) do
                local candidate = document
                entries[#entries + 1] = {
                    key = candidate.id, heading = candidate.title, text = DateRange(candidate),
                    action = function() OpenDocument(candidate) end,
                }
            end
            Push({ title = label, items = entries })
        end)
    end
    Push({ title = title, items = rows })
end

local function OpenIndex()
    local rows = {}
    for _, lens in ipairs(lenses) do
        local kind, title = lens[1], lens[2]
        rows[#rows + 1] = Option(kind, title, function() OpenLens(kind, title) end)
    end
    Push({ title = L["Index"], items = rows })
end

local function OpenContents()
    local document = state.screen.document
    local rows = {}
    for _, block in ipairs(document.blocks) do
        if block.heading then
            local id = block.id
            rows[#rows + 1] = Option(id, block.heading, function()
                Back({ documentId = document.id, blockId = id, tokenOffset = 0, affinity = "before" })
            end)
        end
    end
    Push({ title = L["Contents"], items = rows })
end

local function ReadingSettings()
    local rows = {}
    local function Add(key, label, current, action)
        rows[#rows + 1] = Option(key, current and Fmt(L["%s (current)"], label) or label, action)
    end
    local function Type(key, label)
        local size = TEXT_SIZES[key]
        Add(key, label, textSize == size, function() textSize = size; Back() end)
    end
    local function Width(key, label)
        local width = COLUMN_WIDTHS[key]
        Add(key, label, columnWidth == width, function() columnWidth = width; Back() end)
    end
    Type("small", L["Smaller text"])
    Type("regular", L["Standard text"])
    Type("large", L["Larger text"])
    Width("narrow", L["Narrow column"])
    Width("wide", L["Wide column"])
    Push({ title = L["Reading settings"], items = rows })
end

local function StoryRows(document)
    local rows = { { key = "title:" .. document.id, heading = document.title,
        text = DateRange(document), title = true } }
    for _, block in ipairs(document.blocks) do
        rows[#rows + 1] = { key = block.id, heading = block.heading, text = block.text, block = block }
    end
    return rows
end

local function SetRows(screen)
    local rows = screen.document and StoryRows(screen.document) or screen.items or {}
    if #rows == 0 then
        rows = { { key = "empty", text = L["There is nothing to read here yet."] } }
    end
    local width = math.min(screen.document and columnWidth or COLUMN_WIDTHS.narrow,
        view:GetWidth() - 2 * MARGIN - UI.SCROLLBAR_WIDTH - 2)
    view.list:ClearAllPoints()
    view.list:SetWidth(width + UI.SCROLLBAR_WIDTH + 2)
    view.list:SetPoint("TOP", view, "TOP", 0, -view.listTop)
    view.list:SetSmooth(math.max(1, view.layoutHeight - view.listTop - MARGIN))

    local top, target = 0, nil
    local anchor = screen.anchor
    for _, row in ipairs(rows) do
        row.width = width
        row.font = row.block and Style.FontVariant(Font.reading, textSize) or (row.heading and Font.secondary or Font.body)
        row.headingFont = row.title and Style.FontVariant(Font.strong, 25)
            or (row.block and Style.FontVariant(Font.headingRubricLarge, math.max(15, textSize - 1)) or Font.strong)
        local heading = row.heading and Measure(row.heading, row.headingFont, width)
        row.bodyTop = heading and heading + 5 or 0
        row.top = top
        local height = row.bodyTop + Measure(row.text, row.font, width)
        row.height = math.max(ROW, height + GAP + (row.title and GAP or 0))
        top = top + row.height
        if row.block and anchor and row.block.id == anchor.blockId then target = row end
    end
    view.list:SetData(rows)

    if target then
        local offset = anchor.tokenOffset or 0
        local position = target.top
        if offset > 0 then
            local prefixHeight = MeasurePrefix(target, offset + 1)
            local firstHeight = MeasurePrefix(target, 1)
            position = position + target.bodyTop + math.max(0, prefixHeight - firstHeight)
        end
        view.list:SetPosition(position)
    elseif not screen.document and screen.position then
        view.list:SetPosition(screen.position)
    end
end

local function MakeRow(list)
    local row = CreateFrame("Button", nil, list)
    row.heading = Text(row, Font.strong)
    row.text = Text(row, Font.reading)
    row.hover = row:CreateTexture(nil, "HIGHLIGHT")
    row.hover:SetAllPoints()
    row.hover:SetColorTexture(Style.INK[1], Style.INK[2], Style.INK[3], Style.HOVER_ALPHA)
    row:SetScript("OnClick", function(self)
        if self.item and self.item.action then self.item.action() end
    end)
    return row
end

local function FillRow(frame, row)
    frame.heading:ClearAllPoints()
    frame.heading:SetPoint("TOPLEFT")
    frame.heading:SetWidth(row.width)
    frame.heading:SetFontObject(row.headingFont)
    frame.heading:SetText(row.heading or "")
    frame.heading:SetShown(row.heading ~= nil)
    frame.text:ClearAllPoints()
    frame.text:SetPoint("TOPLEFT", 0, -row.bodyTop)
    frame.text:SetWidth(row.width)
    frame.text:SetFontObject(row.font)
    frame.text:SetText(row.text)
    frame.text:Show()
    frame.hover:SetShown(row.action ~= nil)
end

local function Control(name, label, action)
    local link = Style.Link(view, Font.body, action)
    link:SetText(label)
    link:SetHeight(28)
    link.naturalWidth = link:GetWidth()
    link.label:SetWordWrap(true)
    link.label:SetNonSpaceWrap(true)
    view[name] = link
    return link
end

local function Build()
    local panel = UI.Chrome.Panel("AdventurersDiaryLifeHistory", PANEL_WIDTH, PANEL_HEIGHT, nil, { bare = true })
    view, Reader.view = panel, panel
    view.close:Hide()
    view:SetClampedToScreen(true)
    Style.EntryPaper(view)
    ns.On("SD_PAPER_CHANGED", function() view:ApplyGrain() end)

    view.heading = Text(view, Font.strong)
    view.heading:SetPoint("TOPLEFT", MARGIN, -16)
    view.heading:Show()
    view.notice = Text(view, Font.secondary)
    view.notice:Show()
    view.measure = Text(view, Font.body)
    view.measure:Hide()

    Control("dismiss", L["Close"], function() view:Hide() end):SetPoint("TOPRIGHT", -MARGIN, -10)
    Control("back", L["Back"], function() Back() end)
    Control("index", L["Index"], OpenIndex)
    Control("contents", L["Contents"], OpenContents)
    Control("settings", L["Reading settings"], ReadingSettings)
    view.rule = view:CreateTexture(nil, "ARTWORK")
    view.rule:SetHeight(1)
    view.rule:SetColorTexture(Style.INK[1], Style.INK[2], Style.INK[3], Style.HAIRLINE)
    view.list = UI.VirtualList(view, ROW, math.ceil(PANEL_HEIGHT / ROW) + 2, MakeRow, FillRow)
    view.list:Show()
    UI.Scale.Register(view, PANEL_WIDTH, PANEL_HEIGHT)
    view:SetScript("OnHide", function()
        if state then Remain() end
        state = nil
        view.list:SetData({})
        view.heading:SetText("")
        view.notice:SetText("")
        view.measure:SetText("")
        local scope = Pad.Scope("lifeHistory")
        if scope.focus then scope.focus:Clear() end
        for _, row in ipairs(view.list.rows) do row.heading:SetText(""); row.text:SetText("") end
        Pad.Refresh()
    end)
end

local function Fit()
    local screenWidth, screenHeight = UIParent:GetWidth() or 0, UIParent:GetHeight() or 0
    local width = screenWidth > 0 and math.min(PANEL_WIDTH, math.max(300, math.floor(screenWidth * 0.94))) or PANEL_WIDTH
    local height = screenHeight > 0 and math.min(PANEL_HEIGHT, math.max(310, math.floor(screenHeight * 0.93))) or PANEL_HEIGHT
    view.layoutHeight = height
    view:SetSize(width, height)
    UI.Scale.Resize(view, width, height)
end

local function FitLink(link, available)
    local width = math.min(available, link.naturalWidth)
    link.label:SetWidth(width - 2)
    local height = math.max(28, link.label:GetStringHeight() + 12)
    link:SetSize(width, height)
    return width, height
end

local function Navigation(screen)
    local document = screen.document
    local hasContents = false
    for _, block in ipairs(document and document.blocks or {}) do
        if block.heading then hasContents = true; break end
    end
    local width = view:GetWidth() - 2 * MARGIN
    local closeWidth, closeHeight = FitLink(view.dismiss, math.floor(width / 3))
    view.heading:SetWidth(width - closeWidth - 12)
    view.heading:SetText(screen.title or L["Life history preview"])
    local notice = state.book.rejected and state.book.rejected > 0
        and L["This preview shows part of your history. Some records could not be read."]
        or L["This preview shows part of your recorded history."]
    local top = math.max(42, 24 + view.heading:GetStringHeight(), 12 + closeHeight)
    view.notice:ClearAllPoints()
    view.notice:SetPoint("TOPLEFT", MARGIN, -top)
    view.notice:SetWidth(width)
    view.notice:SetText(notice)
    view.notice:SetShown(screen.title == nil)
    if view.notice:IsShown() then top = top + view.notice:GetStringHeight() + 5 end

    local x, lineHeight = 0, 0
    view.controls = { { "dismiss", view.dismiss } }
    for _, option in ipairs({
        { "back", #state.stack > 0 },
        { "index", screen.title == nil and #state.book.documents > 0 },
        { "contents", hasContents },
        { "settings", document ~= nil },
    }) do
        local name, shown = option[1], option[2]
        local control = view[name]
        control:SetShown(shown)
        if shown then
            local linkWidth, linkHeight = FitLink(control, width)
            if x > 0 and x + linkWidth > width then x, top, lineHeight = 0, top + lineHeight + 2, 0 end
            lineHeight = math.max(lineHeight, linkHeight)
            control:ClearAllPoints()
            control:SetPoint("TOPLEFT", MARGIN + x, -top)
            view.controls[#view.controls + 1] = { name, control }
            x = x + linkWidth + 16
        end
    end
    if x > 0 then top = top + lineHeight + 2 end
    view.rule:ClearAllPoints()
    view.rule:SetPoint("TOP", view, "TOP", 0, -top)
    view.rule:SetWidth(width)
    view.listTop = top + 14
end

Draw = function(enter)
    local screen = state.screen
    Navigation(screen)
    SetRows(screen)
    local scope = Pad.Scope("lifeHistory")
    if enter and scope.focus then
        local group = screen.focusGroup or "entry"
        local row = view.list.data[view.list.offset + 1]
        scope.focus:Within(group)
        scope.focus:Remember(group, screen.focusKey or row and row.key)
    end
    Pad.Refresh()
end

function History.Open()
    local owner = ns.ownGUID
    if not owner or not ns.db then ns.Print(L["Your diary is not ready yet."]); return false end
    if not view then Build() end
    if state then Remain() end
    if not saved or saved.owner ~= owner or saved.db ~= ns.db or saved.generation ~= ns.wipeGeneration then
        saved = { owner = owner, db = ns.db, generation = ns.wipeGeneration, anchors = {} }
    end
    local book = History.Build(owner)
    local document, newest
    for _, entry in ipairs(book.documents) do
        if entry.id == saved.document then document = entry end
        if not newest or entry.to > newest.to then newest = entry end
    end
    document = document or newest
    state = { book = book, screen = { document = document, anchor = document and saved.anchors[document.id] }, stack = {} }
    Fit()
    view:Show()
    Draw()
    Pad.Opened(view)
    return true
end

-- Keep the whole of an oversized paragraph reachable without moving
-- focus to the next paragraph until its final lines have been shown.
local function ScrollParagraph(scope, direction)
    local item = scope.focus and scope.focus:Current()
    local list = view.list
    local row = item and item.group == "entry" and list.data[item.index]
    if not (row and row.block and row.height > list.smooth) then return false end
    local top, bottom = row.top, row.top + row.height - list.smooth
    local position = list.pos
    local page = math.max(ROW, list.smooth - 2 * ROW)
    if direction > 0 and position < bottom then
        list:SetPosition(math.min(bottom, math.max(position, top) + page))
    elseif direction < 0 and position > top then
        list:SetPosition(math.max(top, position - page))
    else
        return false
    end
    Pad.Refresh()
    return true
end

Pad.RegisterScope("lifeHistory", {
    host = function() return view end,
    active = function() return state and Pad.Owns(view) end,
    layer = 52,
    keys = {
        PADDDOWN = function(scope) return ScrollParagraph(scope, 1) end,
        PADDUP = function(scope) return ScrollParagraph(scope, -1) end,
    },
    build = function(focus)
        focus:Group("navigation", { mode = "spatial", down = "entry" })
        for _, control in ipairs(view.controls) do
            focus:Add("navigation", { key = control[1], frame = control[2], words = control[2].label })
        end
        focus:Group("entry", { mode = "list", up = "navigation", reveal = function(item)
            local current = view.list:RowOf(item.index)
            if not current then
                view.list:SetOffset(item.index - 1)
                current = view.list:RowOf(item.index)
            end
            item.frame = current
            item.words = current and (current.heading:IsShown() and current.heading or current.text)
        end })
        for i, row in ipairs(view.list.data) do
            local entry = { key = row.key, index = i, available = function() return true end, clip = view.list,
                press = row.action or function() return false end }
            if row.action then entry.choose = true end
            focus:Add("entry", entry)
        end
        local opening = Pad.Opening(view)
        if Reader.opening ~= opening then
            Reader.opening = opening
            focus:Within("navigation")
            focus:Remember("navigation", "index")
        elseif focus.group == "entry" then
            -- Reflowing while reading should not send the pad back to the first row.
            local row = view.list.data[view.list.offset + 1]
            local keep = focus.remembered.entry
            for _, item in ipairs(view.list.data) do if item.key == keep then return end end
            focus:Remember("entry", row and row.key)
        end
    end,
    back = function() return Back() end,
    legend = function(scope)
        local back = { "PAD2", #state.stack > 0 and L["Back"] or L["Close"] }
        local item = scope.focus and scope.focus:Current()
        if item and (item.choose or item.group == "navigation") then
            return { { "PAD1", L["Choose"], main = true }, back }
        end
        return { back }
    end,
})

local function Resize()
    if not state then return end
    Remain()
    Fit()
    Draw()
end
ns.On("DISPLAY_SIZE_CHANGED", Resize)
ns.On("UI_SCALE_CHANGED", Resize)

-- Hold only stable IDs and offsets after closing. A correction or erasure
-- must also take away any text still held in the development window.
local function Discard()
    if view and view:IsShown() then view:Hide() end
    saved = nil
end
ns.On("SD_DIARY_CHANGED", Discard)
ns.RegisterStore("development life history preview", Discard)

ns.Slash.Register("lifehistory", function() History.Open() end,
    L["open the life history preview"], { dev = true })
